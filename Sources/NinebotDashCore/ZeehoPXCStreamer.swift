// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import CoreMedia
import CoreVideo
import Darwin
import Foundation
import VideoToolbox

/// Non-blocking POSIX TCP socket with `dup()` descriptor safety, `poll()` cancellation, and
/// `IP_BOUND_IF` interface pinning so dual-homed iOS (cellular + offline dashboard Wi-Fi) never misroutes traffic.
public final class ZeehoTCPSocket: @unchecked Sendable {
    private let lock = NSLock()
    private let writerLock = NSLock()
    private let operations = DispatchGroup()
    private var descriptor: Int32

    private init(_ descriptor: Int32) {
        self.descriptor = descriptor
    }

    deinit {
        close()
    }

    public var localPort: UInt16 {
        get throws {
            let fd = try duplicate()
            defer { release(fd) }
            var addr = sockaddr_in()
            var len = socklen_t(MemoryLayout<sockaddr_in>.size)
            let rc = withUnsafeMutablePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.getsockname(fd, $0, &len)
                }
            }
            guard rc == 0 else { throw ZeehoPXCError.system("读取 TCP 本地端口", errno) }
            return UInt16(bigEndian: addr.sin_port)
        }
    }

    public static func create() throws -> ZeehoTCPSocket {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ZeehoPXCError.system("创建 TCP Socket", errno) }
        let sock = ZeehoTCPSocket(fd)
        do {
            try configure(fd)
            return sock
        } catch {
            sock.close()
            throw error
        }
    }

    public func listen(localIP: String, port: UInt16) throws {
        let fd = try duplicate()
        defer { release(fd) }
        var reuse: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        Self.pinInterface(fd, localIP: localIP)
        try Self.bind(fd, ip: localIP, port: port)
        guard Darwin.listen(fd, 4) == 0 else {
            throw ZeehoPXCError.system("监听 TCP \(port)", errno)
        }
    }

    public func connect(localIP: String, remoteIP: String, port: UInt16, timeout: TimeInterval = 3.0) throws {
        let fd = try duplicate()
        defer { release(fd) }
        Self.pinInterface(fd, localIP: localIP)
        try Self.bind(fd, ip: localIP, port: 0)
        var addr = try Self.makeAddress(ip: remoteIP, port: port)
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if rc != 0 {
            guard errno == EINPROGRESS else {
                throw ZeehoPXCError.system("连接 \(remoteIP):\(port)", errno)
            }
            try wait(fd, events: Int16(POLLOUT), deadline: Self.now + timeout, operation: "连接 \(remoteIP):\(port)")
            var soErr: Int32 = 0
            var errLen = socklen_t(MemoryLayout<Int32>.size)
            guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &soErr, &errLen) == 0 else {
                throw ZeehoPXCError.system("读取 TCP 状态", errno)
            }
            guard soErr == 0 else {
                throw ZeehoPXCError.system("连接 \(remoteIP):\(port)", soErr)
            }
        }
    }

    public func accept(expectedRemoteIP: String?) throws -> ZeehoTCPSocket {
        let fd = try duplicate()
        defer { release(fd) }
        let expectedAddr = try expectedRemoteIP.map { try Self.makeAddress(ip: $0, port: 0) }
        while true {
            try wait(fd, events: Int16(POLLIN), deadline: nil, operation: "等待极核仪表回连")
            var peer = sockaddr_in()
            var len = socklen_t(MemoryLayout<sockaddr_in>.size)
            let accepted = withUnsafeMutablePointer(to: &peer) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.accept(fd, $0, &len)
                }
            }
            if accepted < 0 {
                if errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR { continue }
                throw ZeehoPXCError.system("接受 TCP 连接", errno)
            }
            if let expectedAddr {
                guard peer.sin_family == sa_family_t(AF_INET),
                      peer.sin_addr.s_addr == expectedAddr.sin_addr.s_addr else {
                    Darwin.close(accepted)
                    continue
                }
            }
            let client = ZeehoTCPSocket(accepted)
            do {
                try Self.configure(accepted)
                return client
            } catch {
                client.close()
                throw error
            }
        }
    }

    public func readExactly(_ count: Int, timeout: TimeInterval? = 10.0, waitForFirstByte: Bool = false) throws -> Data {
        guard count >= 0, count <= ZeehoPXCProtocol.maxVideoFrameBytes else {
            throw ZeehoPXCError.protocolFailure("TCP 读取长度异常 (\(count))")
        }
        if count == 0 { return Data() }
        let fd = try duplicate()
        defer { release(fd) }
        var deadline = waitForFirstByte ? nil : timeout.map { Self.now + $0 }
        var data = Data(count: count)
        var offset = 0
        while offset < count {
            try wait(fd, events: Int16(POLLIN), deadline: deadline, operation: "接收极核仪表数据")
            let received = data.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return Darwin.recv(fd, base.advanced(by: offset), count - offset, 0)
            }
            if received > 0 {
                if offset == 0 && waitForFirstByte {
                    deadline = timeout.map { Self.now + $0 }
                }
                offset += received
            } else if received == 0 {
                throw ZeehoPXCError.closed
            } else if errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR {
                throw ZeehoPXCError.system("接收 TCP", errno)
            }
        }
        return data
    }

    public func write(_ data: Data, timeout: TimeInterval = 5.0) throws {
        writerLock.lock()
        defer { writerLock.unlock() }
        let fd = try duplicate()
        defer { release(fd) }
        let deadline = Self.now + timeout
        var offset = 0
        while offset < data.count {
            try wait(fd, events: Int16(POLLOUT), deadline: deadline, operation: "发送极核仪表数据")
            let sent = data.withUnsafeBytes { raw -> Int in
                guard let base = raw.baseAddress else { return -1 }
                return Darwin.send(fd, base.advanced(by: offset), data.count - offset, 0)
            }
            if sent > 0 {
                offset += sent
            } else if sent == 0 {
                throw ZeehoPXCError.closed
            } else if errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR {
                throw ZeehoPXCError.system("发送 TCP", errno)
            }
        }
    }

    public func close() {
        lock.lock()
        let fd = descriptor
        descriptor = -1
        lock.unlock()
        if fd >= 0 {
            _ = Darwin.shutdown(fd, SHUT_RDWR)
            Darwin.close(fd)
        }
        // Wait for all active dup'd operations to exit (poll wakes <= 50ms) so ports can be rebound immediately.
        operations.wait()
    }

    private func duplicate() throws -> Int32 {
        lock.lock()
        defer { lock.unlock() }
        guard descriptor >= 0 else { throw ZeehoPXCError.closed }
        let copy = dup(descriptor)
        guard copy >= 0 else { throw ZeehoPXCError.system("复制 TCP 描述符", errno) }
        operations.enter()
        return copy
    }

    private func release(_ fd: Int32) {
        Darwin.close(fd)
        operations.leave()
    }

    private func wait(_ fd: Int32, events: Int16, deadline: TimeInterval?, operation: String) throws {
        while true {
            let isClosed = lock.withLock { descriptor < 0 }
            if isClosed { throw ZeehoPXCError.closed }
            let remaining = deadline.map { $0 - Self.now } ?? 0.05
            guard remaining > 0 else { throw ZeehoPXCError.timeout(operation) }
            var pfd = pollfd(fd: fd, events: events, revents: 0)
            let timeoutMs = Int32(max(1, min(50, remaining * 1_000.0)))
            let rc = Darwin.poll(&pfd, 1, timeoutMs)
            if rc > 0 {
                if (pfd.revents & Int16(POLLNVAL)) != 0 { throw ZeehoPXCError.closed }
                return
            }
            if rc < 0 && errno != EINTR {
                throw ZeehoPXCError.system(operation, errno)
            }
        }
    }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private static func configure(_ fd: Int32) throws {
        let flags = fcntl(fd, F_GETFL, 0)
        guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else {
            throw ZeehoPXCError.system("设置 TCP 非阻塞", errno)
        }
        var one: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        _ = setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, socklen_t(MemoryLayout<Int32>.size))
    }

    private static func pinInterface(_ fd: Int32, localIP: String) {
        guard !localIP.isEmpty, localIP != "0.0.0.0", !localIP.hasPrefix("127.") else { return }
        if let ifIdx = interfaceIndex(forIPv4: localIP) {
            var idx = ifIdx
            _ = setsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &idx, socklen_t(MemoryLayout<UInt32>.size))
        }
    }

    private static func interfaceIndex(forIPv4 ip: String) -> UInt32? {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let head = first else { return nil }
        defer { freeifaddrs(head) }
        var cur: UnsafeMutablePointer<ifaddrs>? = head
        while let entry = cur {
            defer { cur = entry.pointee.ifa_next }
            guard let addr = entry.pointee.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_INET),
                  (entry.pointee.ifa_flags & UInt32(IFF_UP)) != 0,
                  (entry.pointee.ifa_flags & UInt32(IFF_LOOPBACK)) == 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0,
               String(cString: host) == ip {
                let idx = if_nametoindex(entry.pointee.ifa_name)
                if idx > 0 { return idx }
            }
        }
        return nil
    }

    private static func bind(_ fd: Int32, ip: String, port: UInt16) throws {
        var addr = try makeAddress(ip: ip, port: port)
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard rc == 0 else {
            let err = errno
            if err == EADDRINUSE && port != 0 {
                throw ZeehoPXCError.portInUse(port)
            }
            throw ZeehoPXCError.system("绑定 \(ip):\(port)", err)
        }
    }

    private static func makeAddress(ip: String, port: UInt16) throws -> sockaddr_in {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        guard inet_pton(AF_INET, ip, &addr.sin_addr) == 1 else {
            throw ZeehoPXCError.protocolFailure("无效的 IPv4 地址：\(ip)")
        }
        return addr
    }
}

/// Manages one ZEEHO PXC / MotoPlay reverse-TCP projection session (announcement + control + auxiliary + pull video).
public final class ZeehoPXCConnection: @unchecked Sendable {
    public struct NegotiatedSession: Equatable, Sendable {
        public let targetIP: String
        public let mediaSize: ZeehoFrameSize
        public let huName: String
    }

    private let localIP: String
    private var targetIP: String
    private let ports: ZeehoPXCPorts
    private let phone: ZeehoPhoneInfo
    private let identityProvider: () throws -> ZeehoPXCIdentity
    private let autoDiscoverOnSubnet: Bool
    private let log: (String) -> Void

    private let condition = NSCondition()
    private var resources: [ZeehoTCPSocket] = []
    private var timers: [DispatchSourceTimer] = []
    private var closed = false
    private var closeComplete = false
    private var failure: Error?
    private var identity: ZeehoPXCIdentity?
    private var huName: String = ""
    private var huid: String?
    private var signedHUID: Data?
    private var videoSocket: ZeehoTCPSocket?
    private var reverseControlSocket: ZeehoTCPSocket?
    private var sentH264Prefix = false
    private var mediaStarted = false
    private var mediaSize: ZeehoFrameSize?

    public init(
        localIP: String,
        targetIP: String,
        ports: ZeehoPXCPorts = .ios,
        phone: ZeehoPhoneInfo = .current(),
        identityProvider: @escaping () throws -> ZeehoPXCIdentity = ZeehoPXCIdentity.loadOrGenerate,
        autoDiscoverOnSubnet: Bool = true,
        log: @escaping (String) -> Void
    ) {
        self.localIP = localIP
        self.targetIP = targetIP.trimmingCharacters(in: .whitespacesAndNewlines)
        self.ports = ports
        self.phone = phone
        self.identityProvider = identityProvider
        self.autoDiscoverOnSubnet = autoDiscoverOnSubnet
        self.log = log
    }

    @discardableResult
    public func start() throws -> NegotiatedSession {
        let loaded = try identityProvider()
        condition.lock()
        identity = loaded
        condition.unlock()

        // 1. Resolve & connect TCP 10930 announcement socket (direct first, auto-discover on Wi-Fi subnet if needed).
        let (resolvedIP, announcement) = try connectAnnouncement()
        defer { announcement.close() }
        targetIP = resolvedIP

        try checkHealth()

        // 2. Open all three reverse-connect listeners BEFORE writing the 0x70000010 announcement.
        var listeners: [(UInt16, ZeehoTCPSocket)] = []
        for port in [ports.control, ports.auxiliary, ports.video] {
            let server = try tracked(ZeehoTCPSocket.create())
            try server.listen(localIP: localIP, port: port)
            listeners.append((port, server))
        }
        for (port, server) in listeners {
            DispatchQueue.global(qos: .userInitiated).async { [self] in
                acceptLoop(server, port: port)
            }
        }
        log("极核 TCP 已监听 \(localIP):\(ports.control)/\(ports.auxiliary)/\(ports.video)，正在向 \(targetIP):\(ports.announcement) 协商")

        // 3. Announce iOS client on TCP 10930.
        let announcePayload = try ZeehoPXCProtocol.encodeJSON([
            "phoneType": "iOS",
            "packageName": phone.packageName
        ])
        try announcement.write(ZeehoPXCProtocol.encodeControl(0x7000_0010, payload: announcePayload))
        let reply = try ZeehoPXCProtocol.readControl { try announcement.readExactly($0, timeout: 3.0) }
        guard reply.command == 0x7000_0011,
              (try ZeehoPXCProtocol.decodeJSONObject(reply.payload)["status"] as? Bool) == true else {
            throw ZeehoPXCError.protocolFailure("极核仪表未接受 iOS 投屏请求")
        }

        // 4. Wait for control RSA identity + auxiliary 0x10/0x70 media start + reverse control 0x20000/0x20590 + video connect.
        let deadline = Date().addingTimeInterval(20.0)
        condition.lock()
        defer { condition.unlock() }
        while !closed && failure == nil && (signedHUID == nil || videoSocket == nil || !mediaStarted || reverseControlSocket == nil) {
            if !condition.wait(until: deadline) {
                throw ZeehoPXCError.timeout("媒体会话未就绪，请关闭官方极核 App 并在仪表端开启投屏后重试")
            }
        }
        try checkLocked()
        guard let negotiatedSize = mediaSize else {
            throw ZeehoPXCError.protocolFailure("仪表已启动媒体但未协商画面尺寸")
        }
        if !targetIP.hasPrefix("127.") {
            UserDefaults.standard.set(targetIP, forKey: ZeehoPXCDiscovery.savedAddressKey)
        }
        log("极核 PXC 握手完成：仪表=\(huName) (\(targetIP))，协商输出 \(negotiatedSize)，等待逐帧拉流")
        return NegotiatedSession(targetIP: targetIP, mediaSize: negotiatedSize, huName: huName)
    }

    public func waitForH264Request(timeout: TimeInterval = 5.0) throws -> TimeInterval {
        let sock = try activeVideoSocket()
        let started = ProcessInfo.processInfo.systemUptime
        let request: ZeehoPXCProtocol.AuxiliaryFrame
        do {
            request = try ZeehoPXCProtocol.readAuxiliary { try sock.readExactly($0, timeout: timeout) }
        } catch {
            throw terminalError(or: ZeehoPXCError.channel("等待极核视频拉帧请求", error))
        }
        guard request.command == 0x0072, request.payload.isEmpty else {
            throw ZeehoPXCError.protocolFailure(
                String(format: "视频通道收到 0x%04x (%dB)，预期空载荷 0x0072", Int(request.command), request.payload.count)
            )
        }
        return ProcessInfo.processInfo.systemUptime - started
    }

    public func sendH264(_ annexB: Data) throws -> TimeInterval {
        let sock = try activeVideoSocket()
        let packet = try ZeehoPXCProtocol.encodeH264Frame(annexB, includePrefix: !sentH264Prefix)
        let started = ProcessInfo.processInfo.systemUptime
        do {
            try sock.write(packet, timeout: 5.0)
            sentH264Prefix = true
            return ProcessInfo.processInfo.systemUptime - started
        } catch {
            throw terminalError(or: ZeehoPXCError.channel("发送极核 H.264 帧", error))
        }
    }

    public func checkHealth() throws {
        condition.lock()
        defer { condition.unlock() }
        try checkLocked()
    }

    public func close() {
        condition.lock()
        if closed {
            while !closeComplete { condition.wait() }
            condition.unlock()
            return
        }
        closed = true
        let sockets = resources
        let activeTimers = timers
        let reverse = (failure == nil) ? reverseControlSocket : nil
        resources.removeAll()
        timers.removeAll()
        condition.broadcast()
        condition.unlock()

        activeTimers.forEach { $0.cancel() }
        if let reverse {
            do {
                try sendMirrorControl(reverse, start: false, identifier: UInt32.max, timeout: 0.25)
                log("极核已发送停止投屏通知 (0x20590 control=0)")
            } catch {
                // Best effort during shutdown
            }
        }
        sockets.forEach { $0.close() }

        condition.lock()
        closeComplete = true
        condition.broadcast()
        condition.unlock()
    }

    // MARK: - Discovery & Announcement

    private func connectAnnouncement() throws -> (String, ZeehoTCPSocket) {
        let isLoopback = targetIP.hasPrefix("127.") || localIP.hasPrefix("127.")
        let mask = isLoopback ? nil : ZeehoPXCDiscovery.netmask(forLocalIP: localIP)

        // Direct connect path first if explicit target IP is valid and (loopback, autoDiscover off, or on same subnet).
        if !targetIP.isEmpty, ZeehoPXCDiscovery.ipv4Number(targetIP) != nil, (isLoopback || targetIP != localIP) {
            let sameSubnetOrForced = isLoopback || !autoDiscoverOnSubnet || (mask.map { ZeehoPXCDiscovery.isSameSubnet(localIP, targetIP, netmask: $0) } ?? true)
            if sameSubnetOrForced {
                do {
                    let sock = try tracked(ZeehoTCPSocket.create())
                    do {
                        let directTimeout: TimeInterval = (isLoopback || !autoDiscoverOnSubnet) ? 3.0 : 1.0
                        try sock.connect(localIP: localIP, remoteIP: targetIP, port: ports.announcement, timeout: directTimeout)
                        return (targetIP, sock)
                    } catch {
                        sock.close()
                        if isLoopback || !autoDiscoverOnSubnet {
                            throw error
                        }
                        log("极核直连 \(targetIP):\(ports.announcement) 未响应，自动扫描当前 Wi-Fi 子网…")
                    }
                } catch {
                    if isLoopback || !autoDiscoverOnSubnet {
                        throw error
                    }
                }
            } else {
                log("配置地址 \(targetIP) 与当前 Wi-Fi (\(localIP)) 不在同网段，自动扫描当前 Wi-Fi 子网…")
            }
        } else if !autoDiscoverOnSubnet {
            throw ZeehoPXCError.protocolFailure("请填写有效的极核仪表 IP 地址")
        }

        guard let subnetMask = mask else {
            throw ZeehoPXCError.protocolFailure("无法读取当前 Wi-Fi 子网，请确认手机已连接极核仪表 Wi-Fi")
        }

        let previous = UserDefaults.standard.string(forKey: ZeehoPXCDiscovery.savedAddressKey)
        let candidates = ZeehoPXCDiscovery.candidates(
            localIP: localIP,
            netmask: subnetMask,
            preferredIP: targetIP.isEmpty ? nil : targetIP,
            previousIP: previous
        )
        guard !candidates.isEmpty else {
            throw ZeehoPXCError.protocolFailure("当前 Wi-Fi 子网无可用扫描地址 (\(localIP)/\(subnetMask))")
        }

        log("极核正在自动查找仪表 IP（本机 \(localIP)，扫描 TCP \(ports.announcement)）")
        for start in stride(from: 0, to: candidates.count, by: 16) {
            try checkHealth()
            let batch = Array(candidates[start..<min(start + 16, candidates.count)])
            let collector = DiscoveryCollector()
            let group = DispatchGroup()
            for candidate in batch {
                group.enter()
                DispatchQueue.global(qos: .userInitiated).async { [self] in
                    defer { group.leave() }
                    var sock: ZeehoTCPSocket?
                    do {
                        try checkHealth()
                        let s = try tracked(ZeehoTCPSocket.create())
                        sock = s
                        try s.connect(localIP: localIP, remoteIP: candidate, port: ports.announcement, timeout: 0.4)
                        try checkHealth()
                        collector.add(address: candidate, socket: s)
                    } catch {
                        sock?.close()
                    }
                }
            }
            group.wait()
            let found = collector.takeAll()
            do {
                try checkHealth()
            } catch {
                found.forEach { $0.socket.close() }
                throw error
            }
            for candidate in batch {
                if let match = found.first(where: { $0.address == candidate }) {
                    found.filter { $0.address != candidate }.forEach { $0.socket.close() }
                    log("极核自动发现仪表 IP：\(match.address):\(ports.announcement)")
                    return (match.address, match.socket)
                }
            }
        }
        throw ZeehoPXCError.timeout("自动查找未发现极核仪表（本机 \(localIP)），请确认已连上极核 Wi-Fi 并开启仪表投屏")
    }

    // MARK: - Reverse-Connect Listeners & Handlers

    private func acceptLoop(_ server: ZeehoTCPSocket, port: UInt16) {
        do {
            while true {
                let client = try tracked(server.accept(expectedRemoteIP: targetIP))
                log("极核 TCP \(port) 已回连")
                if port == ports.video {
                    condition.lock()
                    if videoSocket == nil && !closed {
                        videoSocket = client
                        condition.broadcast()
                    } else {
                        client.close()
                    }
                    condition.unlock()
                } else {
                    DispatchQueue.global(qos: .userInitiated).async { [self] in
                        do {
                            if port == ports.auxiliary {
                                try handleAuxiliary(client)
                            } else {
                                try handleControl(client)
                            }
                        } catch {
                            let label = (port == ports.auxiliary) ? "媒体控制 TCP \(port)" : "会话控制 TCP \(port)"
                            fail(ZeehoPXCError.channel(label, error))
                        }
                    }
                }
            }
        } catch {
            fail(error)
        }
    }

    private func handleControl(_ socket: ZeehoTCPSocket) throws {
        var reverseStarted = false
        var loggedUnsupported = false

        while true {
            var waitingFirstByte = true
            let request = try ZeehoPXCProtocol.readControl { count in
                defer { waitingFirstByte = false }
                return try socket.readExactly(count, timeout: 10.0, waitForFirstByte: waitingFirstByte)
            }
            var replyPayload = Data()
            switch request.command {
            case 0x10000, 0x20000, 0x10740, 0x10040, 0x7000_0000, 0x10690, 0x10780, 0x103e0:
                break
            case 0x10010:
                let obj = try ZeehoPXCProtocol.decodeJSONObject(request.payload)
                guard let name = obj["HUName"] as? String, !name.isEmpty, name.utf8.count <= 128,
                      let remoteHuid = obj["HUID"] as? String, !remoteHuid.isEmpty else {
                    throw ZeehoPXCError.protocolFailure("极核仪表设备信息缺少 HUName 或 HUID")
                }
                if name == "TL-DASH-V2" {
                    throw ZeehoPXCError.protocolFailure("目标仪表为台铃 TL-DASH-V2，非极核协议")
                }
                let idObj = condition.withLock { self.identity }
                guard let idObj else { throw ZeehoPXCError.closed }
                let sig = try idObj.signHUID(remoteHuid)
                let pubKey = try idObj.publicKeySPKIDER()
                replyPayload = try ZeehoPXCProtocol.encodeJSON([
                    "pxcVersion": "1.0.2",
                    "phoneUUID": idObj.phoneID,
                    "phoneBrand": "iPhone",
                    "phoneModel": phone.model,
                    "phoneOsVersion": phone.systemVersion,
                    "phoneOs": "iOS",
                    "package": phone.packageName,
                    "versionCode": phone.versionCode,
                    "token": 0,
                    "pubkey": pubKey.base64EncodedString(),
                    "encryptedHUID": sig.base64EncodedString(),
                    "bluetoothName": "",
                    "supportH264IFrame": true,
                    "supportFunction": 128,
                    "mirrorRequestReconnect": true
                ])
                try sendControlReply(socket, request: request, payload: replyPayload)
                condition.lock()
                self.huName = name
                self.huid = remoteHuid
                self.signedHUID = sig
                condition.broadcast()
                condition.unlock()
                log("极核仪表报告 HUName=\(name)，已回应本机 RSA-2048 身份")
                continue
            case 0x10450:
                let unixMs = Int64(Date().timeIntervalSince1970 * 1_000.0)
                let tzOffsetMs = Int64(TimeZone.current.secondsFromGMT()) * 1_000
                replyPayload = try ZeehoPXCProtocol.encodeJSON([
                    "time": unixMs,
                    "currentTime": unixMs + tzOffsetMs,
                    "currentTimeZone": TimeZone.current.identifier
                ])
            case 0x8000_0010:
                if !loggedUnsupported {
                    loggedUnsupported = true
                    log("极核仪表回应不支持某项可选控制指令，继续媒体协商")
                }
                continue
            case 0x0, 0x20021, 0x20031, 0x204c1, 0x20491, 0x20051, 0x20591, 0x205a1, 0x7000_0001:
                continue
            default:
                if let ack = try ZeehoPXCProtocol.extensionAckReply(for: request) {
                    try socket.write(ack)
                    continue
                }
                continue
            }

            try sendControlReply(socket, request: request, payload: replyPayload)

            if request.command == 0x20000 && !reverseStarted {
                reverseStarted = true
                try sendControlJSON(socket, command: 0x204c0, identifier: 1, object: ["state": 0, "msg": ""])
                try sendControlJSON(socket, command: 0x20020, identifier: 2, object: phone.displayObject(mode: 2))
                try sendControlJSON(socket, command: 0x20030, identifier: 3, object: phone.displayObject(mode: 1))
                try socket.write(ZeehoPXCProtocol.encodeControl(0x20050, identifier: 4))
                try sendControlJSON(socket, command: 0x205a0, identifier: 5, object: ["isMaskVisible": false])
                try startZeehoMirror(socket)
                startHeartbeat(socket)
            }
        }
    }

    private func handleAuxiliary(_ socket: ZeehoTCPSocket) throws {
        while true {
            var waitingFirstByte = true
            let request = try ZeehoPXCProtocol.readAuxiliary { count in
                defer { waitingFirstByte = false }
                return try socket.readExactly(count, timeout: 10.0, waitForFirstByte: waitingFirstByte)
            }
            var payload = Data()
            let responseCmd: UInt16
            switch request.command {
            case 0x10:
                guard request.payload.count >= 32 else {
                    throw ZeehoPXCError.protocolFailure("媒体配置载荷不足 32 字节")
                }
                let reported = ZeehoFrameSize(
                    width: Int(ZeehoPXCProtocol.uint16LE(request.payload, 0)),
                    height: Int(ZeehoPXCProtocol.uint16LE(request.payload, 2))
                )
                guard let negotiated = ZeehoFrameSize.negotiateSixTwoInch(reported: reported) else {
                    throw ZeehoPXCError.protocolFailure("极核仪表不支持上报尺寸：\(reported)")
                }
                let deadline = Date().addingTimeInterval(5.0)
                condition.lock()
                while signedHUID == nil && !closed {
                    if !condition.wait(until: deadline) { break }
                }
                let sig = signedHUID
                let curHuid = huid
                let curId = identity
                condition.unlock()
                guard let sig, let curHuid, let curId,
                      let echoed = Data(base64Encoded: request.payload.dropFirst(32), options: .ignoreUnknownCharacters),
                      echoed == sig else {
                    throw ZeehoPXCError.protocolFailure("媒体通道身份回显不匹配")
                }
                try curId.verifyHUIDSignature(echoed, huid: curHuid)
                condition.lock()
                if mediaStarted, let existing = mediaSize, existing != negotiated {
                    condition.unlock()
                    throw ZeehoPXCError.protocolFailure("仪表尺寸已变更为 \(negotiated)，正在重连重建编码器")
                }
                mediaSize = negotiated
                condition.unlock()
                payload = ZeehoPXCProtocol.encodeMediaConfiguration(size: negotiated)
                responseCmd = 0x11
                log("极核媒体身份校验通过：仪表上报 \(reported) -> 回应 H.264 / \(negotiated)")
            case 0x70:
                let ready = condition.withLock { mediaSize != nil }
                guard ready else {
                    throw ZeehoPXCError.protocolFailure("仪表在媒体配置完成前请求启动")
                }
                try socket.write(ZeehoPXCProtocol.encodeAuxiliary(0x71, token: request.token))
                condition.lock()
                mediaStarted = true
                condition.broadcast()
                condition.unlock()
                continue
            case 0x40:
                responseCmd = 0x41
            case 0x30:
                responseCmd = 0x31
                ZeehoPXCProtocol.appendLE(&payload, UInt32(5002))
                ZeehoPXCProtocol.appendLE(&payload, UInt32(1))
            case 0x60:
                responseCmd = 0x61
                payload = try ZeehoPXCProtocol.encodeJSON(["supportFunction": 0])
            case 0x20:
                continue
            default:
                responseCmd = 0x7f02
            }
            try socket.write(ZeehoPXCProtocol.encodeAuxiliary(responseCmd, token: request.token, payload: payload))
        }
    }

    private func sendControlReply(_ socket: ZeehoTCPSocket, request: ZeehoPXCProtocol.ControlFrame, payload: Data) throws {
        try socket.write(ZeehoPXCProtocol.encodeControl(request.command &+ 1, identifier: request.identifier, payload: payload))
    }

    private func sendControlJSON(_ socket: ZeehoTCPSocket, command: UInt32, identifier: UInt32, object: [String: Any]) throws {
        try socket.write(ZeehoPXCProtocol.encodeControl(command, identifier: identifier, payload: ZeehoPXCProtocol.encodeJSON(object)))
    }

    private func startZeehoMirror(_ socket: ZeehoTCPSocket) throws {
        condition.lock()
        defer { condition.unlock() }
        try checkLocked()
        guard reverseControlSocket == nil else { return }
        try sendMirrorControl(socket, start: true, identifier: 6, timeout: 0.5)
        reverseControlSocket = socket
        log("极核已发送开始投屏通知 (0x20590 control=1)")
        condition.broadcast()
    }

    private func sendMirrorControl(_ socket: ZeehoTCPSocket, start: Bool, identifier: UInt32, timeout: TimeInterval) throws {
        let payload = try ZeehoPXCProtocol.encodeJSON(["control": start ? 1 : 0])
        try socket.write(ZeehoPXCProtocol.encodeControl(0x20590, identifier: identifier, payload: payload), timeout: timeout)
    }

    private func startHeartbeat(_ socket: ZeehoTCPSocket) {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "NinebotDash.zeeho.keepalive"))
        var identifier: UInt32 = 7
        timer.schedule(deadline: .now() + 2.0, repeating: 2.0)
        timer.setEventHandler { [weak self, weak socket] in
            guard let self, let socket else { return }
            do {
                try socket.write(ZeehoPXCProtocol.encodeControl(0x7000_0000, identifier: identifier))
                identifier &+= 1
            } catch {
                self.fail(ZeehoPXCError.channel("极核会话保活", error))
            }
        }
        condition.lock()
        let stopped = closed
        if !stopped { timers.append(timer) }
        timer.resume()
        if stopped { timer.cancel() }
        condition.unlock()
    }

    private func activeVideoSocket() throws -> ZeehoTCPSocket {
        condition.lock()
        defer { condition.unlock() }
        try checkLocked()
        guard let videoSocket else { throw ZeehoPXCError.closed }
        return videoSocket
    }

    private func tracked(_ socket: ZeehoTCPSocket) throws -> ZeehoTCPSocket {
        condition.lock()
        defer { condition.unlock() }
        if closed {
            socket.close()
            throw ZeehoPXCError.closed
        }
        resources.append(socket)
        return socket
    }

    private func checkLocked() throws {
        if let failure { throw failure }
        if closed { throw ZeehoPXCError.closed }
    }

    private func terminalError(or fallback: Error) -> Error {
        do { try checkHealth() } catch { return error }
        return fallback
    }

    private func fail(_ error: Error) {
        condition.lock()
        let shouldFail = !closed && failure == nil
        if shouldFail { failure = error }
        condition.unlock()
        if shouldFail { close() }
    }

    private final class DiscoveryCollector: @unchecked Sendable {
        private let lock = NSLock()
        private var found: [(address: String, socket: ZeehoTCPSocket)] = []

        func add(address: String, socket: ZeehoTCPSocket) {
            lock.lock()
            found.append((address, socket))
            lock.unlock()
        }

        func takeAll() -> [(address: String, socket: ZeehoTCPSocket)] {
            lock.lock()
            let copy = found
            found.removeAll()
            lock.unlock()
            return copy
        }
    }
}

private extension NSCondition {
    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try body()
    }
}

/// Pull-mode H.264 streamer for ZEEHO 6.2-inch TFT dashboards over PXC / MotoPlay reverse TCP.
/// Integrates cleanly under `NinebotStreamer` so iOS `DashboardController` and preview CLI work identically.
public final class ZeehoPXCStreamer: @unchecked Sendable {
    private let stateLock = NSLock()
    private let frameCondition = NSCondition()
    private let wakeCondition = NSCondition()
    private let frameScaler = NinebotFrameScaler()

    private var generation: UInt64 = 0
    private var activeFrameOwnerGeneration: UInt64 = 0
    private var frameSessionSequence: UInt64 = 0
    private var activeFrameSessionGeneration: UInt64 = 0
    private var active = false
    private var activeModel: NinebotDashboardModel = .zeehoSixTwoInch
    private var targetFps: Int = 25
    private var bitrateOverride: Int? = nil
    private var encoderNeedsRebuild = false
    private var latestFrame: CVPixelBuffer?
    private var latestFrameSerial: UInt64 = 0
    private var latestFrameGeneration: UInt64 = 0
    private var activeConnection: ZeehoPXCConnection?
    private var currentStats = NinebotStreamStats()
    private var _acceptsVideoFrames = false

    public var onStats: ((NinebotStreamStats) -> Void)?
    public var onLog: ((String) -> Void)?
    public var onVideoDemandChanged: ((Bool) -> Void)?

    public init() {}

    deinit {
        stop()
    }

    public var stats: NinebotStreamStats {
        stateLock.withLock { currentStats }
    }

    public var acceptsVideoFrames: Bool {
        stateLock.withLock { _acceptsVideoFrames }
    }

    public func start(
        targetIP: String,
        localIP: String? = nil,
        model: NinebotDashboardModel = .zeehoSixTwoInch,
        fps: Int = 25,
        bitrate: Int? = nil,
        ports: ZeehoPXCPorts = .ios
    ) {
        let clampedFps = max(8, min(model.maxFps, fps))
        let cleanedIP = targetIP.trimmingCharacters(in: .whitespacesAndNewlines)

        let prevConn: ZeehoPXCConnection?
        let myGen: UInt64
        let demandChanged: Bool
        stateLock.lock()
        generation &+= 1
        myGen = generation
        active = true
        activeModel = model
        targetFps = clampedFps
        bitrateOverride = bitrate
        encoderNeedsRebuild = false
        prevConn = activeConnection
        activeConnection = nil
        demandChanged = _acceptsVideoFrames != false
        _acceptsVideoFrames = false
        let initialBitrate = bitrate ?? model.recommendedBitrate(forFps: clampedFps)
        currentStats = NinebotStreamStats(
            isRunning: true,
            isConnected: false,
            statusText: "正在连接\(model.shortActionTitle)…",
            dashboardModel: model,
            activeBitrateKbps: initialBitrate / 1000,
            targetIP: cleanedIP.isEmpty ? "自动查找" : cleanedIP,
            localIP: localIP ?? LocalNetworkAddress.wifiIPv4() ?? "auto"
        )
        stateLock.unlock()

        prevConn?.close()
        frameCondition.lock()
        if myGen > activeFrameOwnerGeneration {
            activeFrameOwnerGeneration = myGen
            activeFrameSessionGeneration = 0
            latestFrame = nil
            latestFrameGeneration = 0
        }
        frameCondition.broadcast()
        frameCondition.unlock()
        wakeWaiters()
        if demandChanged {
            notifyVideoDemand(false)
        }
        publishStats()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.runSessionLoop(
                generation: myGen,
                configuredTargetIP: cleanedIP,
                explicitLocalIP: localIP,
                model: model,
                ports: ports
            )
        }
    }

    public func updateFps(_ fps: Int, bitrate: Int? = nil) {
        let updated: (Int, Int)? = stateLock.withLock {
            guard active else { return nil }
            let clamped = max(8, min(activeModel.maxFps, fps))
            guard targetFps != clamped || bitrateOverride != bitrate else { return nil }
            targetFps = clamped
            bitrateOverride = bitrate
            encoderNeedsRebuild = true
            let bps = bitrate ?? activeModel.recommendedBitrate(forFps: clamped)
            currentStats.activeBitrateKbps = bps / 1000
            return (clamped, bps)
        }
        if let (newFps, newBps) = updated {
            emitLog("极核推流参数已实时更新：\(newFps) FPS，目标码率 \(newBps / 1000) kbps")
            publishStats()
        }
    }

    public func submitFrame(_ pixelBuffer: CVPixelBuffer) {
        frameCondition.lock()
        let sessionGen = activeFrameSessionGeneration
        guard sessionGen != 0 else {
            frameCondition.unlock()
            return
        }
        latestFrame = pixelBuffer
        latestFrameGeneration = sessionGen
        latestFrameSerial &+= 1
        frameCondition.signal()
        frameCondition.unlock()
    }

    public func retryNow() {
        let conn = stateLock.withLock { activeConnection }
        conn?.close()
        wakeWaiters()
    }

    public func stop() {
        let conn: ZeehoPXCConnection?
        let demandChanged: Bool
        let stopGen: UInt64
        stateLock.lock()
        generation &+= 1
        stopGen = generation
        let wasActive = active
        active = false
        demandChanged = _acceptsVideoFrames != false
        _acceptsVideoFrames = false
        conn = activeConnection
        activeConnection = nil
        currentStats.isRunning = false
        currentStats.isConnected = false
        currentStats.currentFps = 0
        currentStats.currentKbps = 0
        currentStats.currentRttMs = 0
        currentStats.portConflictDetected = false
        currentStats.portConflictMessage = nil
        if !currentStats.statusText.hasPrefix("推流失败") {
            currentStats.statusText = "已停止"
        }
        stateLock.unlock()

        frameCondition.lock()
        if stopGen > activeFrameOwnerGeneration {
            activeFrameOwnerGeneration = stopGen
            activeFrameSessionGeneration = 0
            latestFrame = nil
            latestFrameGeneration = 0
        }
        frameCondition.broadcast()
        frameCondition.unlock()

        conn?.close()
        wakeWaiters()
        if demandChanged {
            notifyVideoDemand(false)
        }
        if wasActive {
            publishStats()
        }
    }

    // MARK: - Worker Loop

    private func isCurrent(_ gen: UInt64) -> Bool {
        stateLock.withLock { active && generation == gen }
    }

    private func wakeWaiters() {
        wakeCondition.lock()
        wakeCondition.broadcast()
        wakeCondition.unlock()
        frameCondition.lock()
        frameCondition.broadcast()
        frameCondition.unlock()
    }

    private func waitRetryDelay(_ seconds: TimeInterval, generation gen: UInt64) {
        let deadline = Date().addingTimeInterval(seconds)
        wakeCondition.lock()
        while isCurrent(gen) && Date() < deadline {
            _ = wakeCondition.wait(until: deadline)
        }
        wakeCondition.unlock()
    }

    private func runSessionLoop(
        generation gen: UInt64,
        configuredTargetIP: String,
        explicitLocalIP: String?,
        model: NinebotDashboardModel,
        ports: ZeehoPXCPorts
    ) {
        let phone = ZeehoPhoneInfo.current(width: model.width, height: model.height)
        var attempt = 0

        while isCurrent(gen) {
            attempt += 1
            let isLoopbackTarget = configuredTargetIP.hasPrefix("127.")
            let resolvedLocal = explicitLocalIP ?? (isLoopbackTarget ? "127.0.0.1" : LocalNetworkAddress.wifiIPv4())
            guard let localIP = resolvedLocal, !localIP.isEmpty else {
                updateStatus(
                    generation: gen,
                    isConnected: false,
                    statusText: "未检测到 Wi-Fi 连接 · 等待连上极核仪表 Wi-Fi…",
                    localIP: "未连接",
                    portConflict: false,
                    portConflictMsg: nil
                )
                if attempt == 1 || attempt % 6 == 0 {
                    emitLog("极核投屏等待 Wi-Fi (en0) 就绪：请确认手机已自动连上极核仪表 Wi-Fi")
                }
                waitRetryDelay(1.5, generation: gen)
                continue
            }

            updateStatus(
                generation: gen,
                isConnected: false,
                statusText: attempt == 1 ? "正在连接\(model.shortActionTitle)…" : "正在重新连接极核仪表（第 \(attempt) 次）…",
                localIP: localIP,
                portConflict: false,
                portConflictMsg: nil
            )

            let connection = ZeehoPXCConnection(
                localIP: localIP,
                targetIP: configuredTargetIP,
                ports: ports,
                phone: phone,
                autoDiscoverOnSubnet: !configuredTargetIP.hasPrefix("127."),
                log: { [weak self] msg in self?.emitLog(msg) }
            )
            stateLock.withLock {
                if active && generation == gen {
                    activeConnection = connection
                }
            }
            guard isCurrent(gen) else {
                connection.close()
                return
            }

            do {
                let negotiated = try connection.start()
                guard isCurrent(gen) else {
                    connection.close()
                    return
                }
                attempt = 0
                try streamFrames(
                    connection: connection,
                    negotiated: negotiated,
                    localIP: localIP,
                    model: model,
                    generation: gen
                )
            } catch {
                connection.close()
                guard isCurrent(gen) else { return }
                let isPortConflict = (error as? ZeehoPXCError)?.isPortInUse == true
                let conflictMsg = isPortConflict ? error.localizedDescription : nil
                emitLog("极核投屏会话中断：\(error.localizedDescription)")
                updateStatus(
                    generation: gen,
                    isConnected: false,
                    statusText: isPortConflict ? "投屏端口被占用 · 请关闭官方极核 App" : "极核未就绪：\(error.localizedDescription)",
                    localIP: localIP,
                    portConflict: isPortConflict,
                    portConflictMsg: conflictMsg
                )
                waitRetryDelay(isPortConflict ? 3.0 : 2.5, generation: gen)
            }

            connection.close()
            stateLock.withLock {
                if activeConnection === connection {
                    activeConnection = nil
                }
            }
        }
    }

    private func streamFrames(
        connection: ZeehoPXCConnection,
        negotiated: ZeehoPXCConnection.NegotiatedSession,
        localIP: String,
        model: NinebotDashboardModel,
        generation gen: UInt64
    ) throws {
        let size = negotiated.mediaSize
        let pixelScale = max(1.0, Double(size.width * size.height) / Double(ZeehoFrameSize.standard62.width * ZeehoFrameSize.standard62.height))

        var encoder: NinebotH264Encoder?
        var latestEncoded: Result<EncodedH264Frame, Error>?
        let encodeResultLock = NSLock()
        defer { encoder?.invalidate() }

        let sessionStart = ProcessInfo.processInfo.systemUptime
        var statsWindowStart = sessionStart
        var windowFrames: UInt64 = 0
        var windowBytes: UInt64 = 0
        var windowRttSumMs: Double = 0
        var lastSummaryLog = sessionStart
        var lastKeyframeTime = -Double.infinity
        var nextFrameDeadline = sessionStart
        var sentFirstFrame = false
        var hasPendingPullRequest = false
        var pendingPullWait: TimeInterval = 0
        let sessionGen: UInt64 = frameCondition.withLock {
            // Never clear or clobber a newer start()'s frame ingress if this worker is already superseded.
            guard activeFrameOwnerGeneration == gen else { return 0 }
            frameSessionSequence &+= 1
            activeFrameSessionGeneration = 0
            latestFrame = nil
            latestFrameGeneration = 0
            return frameSessionSequence
        }
        guard sessionGen != 0, isCurrent(gen) else { return }

        stateLock.withLock {
            guard active && generation == gen else { return }
            currentStats.isConnected = true
            currentStats.targetIP = negotiated.targetIP
            currentStats.localIP = localIP
            currentStats.portConflictDetected = false
            currentStats.portConflictMessage = nil
            currentStats.statusText = "极核已连接 (\(size)) · 等待仪表拉帧…"
        }
        publishStats()
        defer {
            // Atomically close frame ingress and clear buffered frame under frameCondition BEFORE
            // clearing _acceptsVideoFrames so no late submitFrame can leak across TCP reconnects.
            frameCondition.lock()
            if activeFrameSessionGeneration == sessionGen {
                activeFrameSessionGeneration = 0
            }
            if latestFrameGeneration == sessionGen {
                latestFrame = nil
                latestFrameGeneration = 0
            }
            frameCondition.broadcast()
            frameCondition.unlock()
            let demandCleared: Bool = stateLock.withLock {
                guard generation == gen, _acceptsVideoFrames else { return false }
                _acceptsVideoFrames = false
                return true
            }
            if demandCleared {
                notifyVideoDemand(false)
            }
        }

        while isCurrent(gen) {
            try connection.checkHealth()

            // Fixed-phase pacing to configured target FPS (12/15/20/25/30/60 FPS) after first pull.
            if sentFirstFrame && !hasPendingPullRequest {
                let nowBeforePull = ProcessInfo.processInfo.systemUptime
                let remaining = nextFrameDeadline - nowBeforePull
                if remaining > 0.0005 {
                    let sleepTime = remaining > 0.003 ? min(remaining - 0.001, 0.025) : remaining
                    Thread.sleep(forTimeInterval: sleepTime)
                    continue
                }
            }

            // Wait for the instrument's 0x0072 frame pull request BEFORE activating upstream rendering,
            // so a dashboard that handshook without entering the projection screen incurs 0 render cost.
            // Preserve a received pull request across waitForLatestFrame timeouts so a slow wake-up
            // never drops the dashboard's pending 0x0072 request.
            if !hasPendingPullRequest {
                pendingPullWait = try connection.waitForH264Request(timeout: 5.0)
                guard isCurrent(gen) else { break }
                hasPendingPullRequest = true
                frameCondition.withLock {
                    if activeFrameOwnerGeneration == gen && isCurrent(gen) {
                        activeFrameSessionGeneration = sessionGen
                    }
                }
                let demandActivated: Bool = stateLock.withLock {
                    guard active && generation == gen, !_acceptsVideoFrames else { return false }
                    _acceptsVideoFrames = true
                    return true
                }
                if demandActivated {
                    notifyVideoDemand(true)
                }
            }
            let pullWait = pendingPullWait

            // Grab or wait for a fresh same-session rendered pixel buffer (latest-frame-wins).
            guard let freshestBuffer = waitForLatestFrame(generation: gen, sessionGen: sessionGen, connection: connection) else {
                continue
            }
            guard isCurrent(gen) else { break }
            let now = ProcessInfo.processInfo.systemUptime
            let (curFps, curOverride, needsRebuild) = stateLock.withLock { () -> (Int, Int?, Bool) in
                defer { encoderNeedsRebuild = false }
                return (targetFps, bitrateOverride, encoderNeedsRebuild)
            }
            let frameInterval = 1.0 / Double(max(1, curFps))
            if nextFrameDeadline + frameInterval < now - frameInterval {
                nextFrameDeadline = now + frameInterval
            } else {
                nextFrameDeadline += frameInterval
            }

            let baseBps = curOverride ?? model.recommendedBitrate(forFps: curFps)
            let scaledBps = min(24_000_000, max(600_000, Int((Double(baseBps) * pixelScale).rounded())))

            if needsRebuild || encoder == nil {
                encoder?.invalidate()
                encoder = nil
            }

            let inputBuffer: CVPixelBuffer
            if CVPixelBufferGetWidth(freshestBuffer) == size.width && CVPixelBufferGetHeight(freshestBuffer) == size.height {
                inputBuffer = freshestBuffer
            } else if let scaled = frameScaler.scalePixelBuffer(freshestBuffer, toWidth: size.width, height: size.height) {
                inputBuffer = scaled
            } else {
                inputBuffer = freshestBuffer
            }

            let forceIDR = !sentFirstFrame || !lastKeyframeTime.isFinite || (now - lastKeyframeTime) >= 1.0

            // Every consumed 0x0072 pull request MUST receive a matching H.264 frame so the instrument
            // never stalls waiting for a reply. Retry with a fresh encoder + keyframe if VT drops/resets.
            var encodedFrame: EncodedH264Frame?
            for encodeAttempt in 0..<4 where isCurrent(gen) && encodedFrame == nil {
                let attemptForceIDR = forceIDR || encodeAttempt > 0
                if encoder == nil {
                    encoder = try NinebotH264Encoder(
                        width: size.width,
                        height: size.height,
                        fps: curFps,
                        bitrate: scaledBps,
                        profileLevel: kVTProfileLevel_H264_Baseline_AutoLevel,
                        fullRangeYUV: true,
                        prioritizeSpeed: true,
                        keyframeIntervalSec: 1.0
                    ) { result in
                        encodeResultLock.withLock { latestEncoded = result }
                    }
                    lastKeyframeTime = -.infinity
                    stateLock.withLock { currentStats.activeBitrateKbps = scaledBps / 1000 }
                }
                guard let activeEncoder = encoder else { break }
                do {
                    try activeEncoder.encode(
                        inputBuffer,
                        pts: CMTime(seconds: max(0, ProcessInfo.processInfo.systemUptime - sessionStart), preferredTimescale: 1_000_000),
                        forceKeyframe: attemptForceIDR,
                        frameDurationSec: nil
                    )
                    activeEncoder.flush()
                    let encodedResult = encodeResultLock.withLock { () -> Result<EncodedH264Frame, Error>? in
                        defer { latestEncoded = nil }
                        return latestEncoded
                    }
                    if let unwrapped = try encodedResult?.get() {
                        encodedFrame = unwrapped
                    }
                } catch NinebotEncoderError.frameDropped {
                    if encodeAttempt >= 1 {
                        encoder?.invalidate()
                        encoder = nil
                    }
                    Thread.sleep(forTimeInterval: 0.01)
                } catch {
                    encoder?.invalidate()
                    encoder = nil
                    lastKeyframeTime = -.infinity
                    emitLog("极核 H.264 编码恢复：\(error.localizedDescription)")
                    Thread.sleep(forTimeInterval: 0.02)
                }
            }
            guard isCurrent(gen) else { break }
            guard let encodedFrame else {
                throw ZeehoPXCError.timeout("H.264 编码器未能产出有效帧")
            }

            let writeTime = try connection.sendH264(encodedFrame.annexB)
            if encodedFrame.isKeyframe {
                lastKeyframeTime = now
            }

            let frameBytes = UInt64(encodedFrame.annexB.count + (sentFirstFrame ? 4 : 12))
            if !sentFirstFrame {
                sentFirstFrame = true
                let hasSPS = AnnexBConverter.containsNALType(7, in: encodedFrame.annexB)
                let hasPPS = AnnexBConverter.containsNALType(8, in: encodedFrame.annexB)
                emitLog("极核首帧 H.264 已发出：\(size) @ 目标 \(curFps) FPS，\(scaledBps / 1000) kbps，\(encodedFrame.annexB.count)B (SPS=\(hasSPS), PPS=\(hasPPS))")
            }

            windowFrames += 1
            windowBytes += frameBytes
            windowRttSumMs += (pullWait + writeTime) * 1000.0
            hasPendingPullRequest = false
            let elapsed = now - statsWindowStart
            let shouldRefresh = elapsed >= 1.0 || windowFrames == 1
            var summaryLine: String?

            stateLock.withLock {
                guard active && generation == gen else { return }
                currentStats.isConnected = true
                currentStats.framesSent += 1
                currentStats.packetsSent += 1
                currentStats.bytesSent += frameBytes
                currentStats.activeBitrateKbps = scaledBps / 1000
                currentStats.statusText = "极核 \(size) · 正在推流 (\(curFps) FPS)"
                if elapsed >= 1.0 {
                    currentStats.currentFps = Double(windowFrames) / elapsed
                    currentStats.currentKbps = (Double(windowBytes) * 8.0 / 1000.0) / elapsed
                    currentStats.currentRttMs = windowRttSumMs / Double(max(1, windowFrames))
                    statsWindowStart = now
                    windowFrames = 0
                    windowBytes = 0
                    windowRttSumMs = 0
                    if now - lastSummaryLog >= 30.0 {
                        lastSummaryLog = now
                        summaryLine = String(
                            format: "推流统计[极核 %@]：%.1f / %d FPS | %.0f kbps (目标%dk) | 拉帧+写入 %.1fms | 累计 %llu 帧 (%llu KB)",
                            size.description,
                            currentStats.currentFps,
                            curFps,
                            currentStats.currentKbps,
                            currentStats.activeBitrateKbps,
                            currentStats.currentRttMs,
                            currentStats.framesSent,
                            currentStats.bytesSent / 1024
                        )
                    }
                }
            }
            if let summaryLine { emitLog(summaryLine) }
            if shouldRefresh { publishStats() }
        }
    }

    private func waitForLatestFrame(generation gen: UInt64, sessionGen: UInt64, connection: ZeehoPXCConnection) -> CVPixelBuffer? {
        let deadline = Date().addingTimeInterval(2.0)
        while isCurrent(gen) && Date() < deadline {
            frameCondition.lock()
            if latestFrameGeneration == sessionGen, let existing = latestFrame {
                frameCondition.unlock()
                return existing
            }
            _ = frameCondition.wait(until: min(deadline, Date().addingTimeInterval(0.2)))
            let found = (latestFrameGeneration == sessionGen) ? latestFrame : nil
            frameCondition.unlock()
            if let found { return found }
            if (try? connection.checkHealth()) == nil { return nil }
        }
        return nil
    }

    private func updateStatus(
        generation gen: UInt64,
        isConnected: Bool,
        statusText: String,
        localIP: String,
        portConflict: Bool,
        portConflictMsg: String?
    ) {
        let (changed, demandUpdate): (Bool, Bool?) = stateLock.withLock {
            guard active && generation == gen else { return (false, nil) }
            var demandCleared: Bool?
            if !isConnected && _acceptsVideoFrames {
                _acceptsVideoFrames = false
                demandCleared = false
            }
            currentStats.isConnected = isConnected
            currentStats.statusText = statusText
            currentStats.localIP = localIP
            currentStats.portConflictDetected = portConflict
            currentStats.portConflictMessage = portConflictMsg
            if !isConnected {
                currentStats.currentFps = 0
                currentStats.currentKbps = 0
                currentStats.currentRttMs = 0
            }
            return (true, demandCleared)
        }
        if let nextDemand = demandUpdate {
            notifyVideoDemand(nextDemand)
        }
        if changed { publishStats() }
    }

    private func notifyVideoDemand(_ accepts: Bool) {
        DispatchQueue.main.async { [weak self] in
            self?.onVideoDemandChanged?(accepts)
        }
    }

    private func publishStats() {
        let snap = stats
        DispatchQueue.main.async { [weak self] in
            self?.onStats?(snap)
        }
    }

    private func emitLog(_ message: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onLog?(message)
        }
    }
}
