// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation
import Network

public struct PreviewStatusPayload: Codable, Sendable {
    public var theme: String
    public var demoMode: Bool
    public var demoNavEnabled: Bool
    public var demoTirePressureEnabled: Bool
    public var demoNitroState: String
    public var nitroColor: String
    public var nitroActive: Bool
    public var speedKmh: Double
    public var maxSpeedKmh: Double
    public var tripDistanceKm: Double
    public var leanAngleDeg: Double
    public var vehiclePowerWatts: Double?
    public var vehicleBatteryPercent: Int?
    public var vehicleBatteryVoltage: Double?
    public var batterySource: String
    public var batteryEstimated: Bool
    public var vehicleRangeKm: Double?
    public var frontTireBar: Double?
    public var rearTireBar: Double?
    public var frontTireTempC: Double?
    public var rearTireTempC: Double?
    public var vehicleGearLabel: String?
    public var vehicleGearRaw: Int?
    public var vehicleGearSource: String
    public var bleConnected: Bool
    public var telemetrySource: String
    public var ninebotRunning: Bool
    public var ninebotConnected: Bool
    public var ninebotStatus: String
    public var ninebotTargetIP: String
    public var currentFps: Double
    public var currentKbps: Double
    public var framesSent: UInt64
    public var localIP: String
    public var httpPort: UInt16

    public init(
        theme: String,
        demoMode: Bool,
        demoNavEnabled: Bool = false,
        demoTirePressureEnabled: Bool = true,
        demoNitroState: String = "auto",
        nitroColor: String = "purple",
        nitroActive: Bool = false,
        speedKmh: Double,
        maxSpeedKmh: Double,
        tripDistanceKm: Double,
        leanAngleDeg: Double = 0,
        vehiclePowerWatts: Double? = nil,
        vehicleBatteryPercent: Int? = nil,
        vehicleBatteryVoltage: Double? = nil,
        batterySource: String = "none",
        batteryEstimated: Bool = false,
        vehicleRangeKm: Double? = nil,
        frontTireBar: Double? = nil,
        rearTireBar: Double? = nil,
        frontTireTempC: Double? = nil,
        rearTireTempC: Double? = nil,
        vehicleGearLabel: String? = nil,
        vehicleGearRaw: Int? = nil,
        vehicleGearSource: String = "none",
        bleConnected: Bool = false,
        telemetrySource: String = "demo",
        ninebotRunning: Bool,
        ninebotConnected: Bool,
        ninebotStatus: String,
        ninebotTargetIP: String,
        currentFps: Double,
        currentKbps: Double,
        framesSent: UInt64,
        localIP: String,
        httpPort: UInt16
    ) {
        self.theme = theme
        self.demoMode = demoMode
        self.demoNavEnabled = demoNavEnabled
        self.demoTirePressureEnabled = demoTirePressureEnabled
        self.demoNitroState = demoNitroState
        self.nitroColor = nitroColor
        self.nitroActive = nitroActive
        self.speedKmh = speedKmh
        self.maxSpeedKmh = maxSpeedKmh
        self.tripDistanceKm = tripDistanceKm
        self.leanAngleDeg = leanAngleDeg
        self.vehiclePowerWatts = vehiclePowerWatts
        self.vehicleBatteryPercent = vehicleBatteryPercent
        self.vehicleBatteryVoltage = vehicleBatteryVoltage
        self.batterySource = batterySource
        self.batteryEstimated = batteryEstimated
        self.vehicleRangeKm = vehicleRangeKm
        self.frontTireBar = frontTireBar
        self.rearTireBar = rearTireBar
        self.frontTireTempC = frontTireTempC
        self.rearTireTempC = rearTireTempC
        self.vehicleGearLabel = vehicleGearLabel
        self.vehicleGearRaw = vehicleGearRaw
        self.vehicleGearSource = vehicleGearSource
        self.bleConnected = bleConnected
        self.telemetrySource = telemetrySource
        self.ninebotRunning = ninebotRunning
        self.ninebotConnected = ninebotConnected
        self.ninebotStatus = ninebotStatus
        self.ninebotTargetIP = ninebotTargetIP
        self.currentFps = currentFps
        self.currentKbps = currentKbps
        self.framesSent = framesSent
        self.localIP = localIP
        self.httpPort = httpPort
    }
}

/// Lightweight local HTTP server (Network.framework) providing:
/// - `GET /`         Interactive web dashboard preview & remote controls
/// - `GET /stream`   Live MJPEG stream of the exact 848x480 rendered frames
/// - `GET /frame.jpg` Latest 848x480 JPEG snapshot
/// - `GET /api/status` JSON telemetry & streaming metrics
/// - `POST/GET /api/theme?name=cyber|track|daylight|motosport|hyper|blade|kinetik|cockpit|navhud|warp`
/// - `POST/GET /api/demo?enabled=0|1`
/// - `POST/GET /api/action?name=zero_lean|reset_trip`
public final class HTTPPreviewServer {
    private let queue = DispatchQueue(label: "NinebotDash.http", qos: .utility)
    private let lock = NSLock()

    private static let maxStreamClients = 6

    private var listener: NWListener?
    private var serverGeneration: UInt64 = 0
    private var streamClients: [UUID: StreamClient] = [:]
    private var stallSweepTimer: DispatchSourceTimer?
    private var activeStreamClientCount: Int = 0
    private var jpegCachePrimed: Bool = false
    private var statusCachePrimed: Bool = false
    private var pendingBroadcastJPEG: Data?
    private var broadcastScheduled: Bool = false
    private var latestJPEG: Data?
    private var latestStatus = PreviewStatusPayload(
        theme: DashboardTheme.cyberSport.rawValue,
        demoMode: false,
        speedKmh: 0,
        maxSpeedKmh: 0,
        tripDistanceKm: 0,
        leanAngleDeg: 0,
        ninebotRunning: false,
        ninebotConnected: false,
        ninebotStatus: "未启动",
        ninebotTargetIP: "192.168.1.1",
        currentFps: 0,
        currentKbps: 0,
        framesSent: 0,
        localIP: "127.0.0.1",
        httpPort: 9888
    )

    public private(set) var port: UInt16 = 9888
    public private(set) var isRunning: Bool = false

    public var hasActiveStreamClients: Bool {
        lock.withLock { activeStreamClientCount > 0 }
    }

    public var onSelectTheme: ((DashboardTheme) -> Void)?
    public var onSetDemoMode: ((Bool) -> Void)?
    public var onAction: ((String) -> Void)?
    public var onRequestLogs: (() -> String)?
    public var onRequestSnapshot: (() -> Data?)?
    public var onRequestStatus: (() -> PreviewStatusPayload?)?
    public var onStreamClientCountChanged: ((Int) -> Void)?
    public var onLog: ((String) -> Void)?
    public var onReady: ((UInt16) -> Void)?

    private final class StreamClient {
        let id: UUID
        let connection: NWConnection
        var inFlight = false
        var inFlightSince: TimeInterval = 0

        init(id: UUID, connection: NWConnection) {
            self.id = id
            self.connection = connection
        }
    }

    public init() {}

    deinit {
        stop()
    }

    public func start(port: UInt16 = 9888) {
        stop()
        queue.async { [weak self] in
            self?.startOnQueue(port: port)
        }
    }

    public func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.serverGeneration &+= 1
            self.stallSweepTimer?.cancel()
            self.stallSweepTimer = nil
            self.listener?.cancel()
            self.listener = nil
            for client in self.streamClients.values {
                client.connection.cancel()
            }
            self.streamClients.removeAll()
            self.lock.withLock {
                self.jpegCachePrimed = false
                self.statusCachePrimed = false
                self.pendingBroadcastJPEG = nil
                self.broadcastScheduled = false
            }
            self.syncStreamClientCountOnQueue()
            self.isRunning = false
        }
    }

    public func updateFrame(jpeg: Data, status: PreviewStatusPayload) {
        let shouldDispatch: Bool = lock.withLock {
            latestJPEG = jpeg
            latestStatus = status
            if activeStreamClientCount > 0 {
                jpegCachePrimed = true
                statusCachePrimed = true
                pendingBroadcastJPEG = jpeg
                if !broadcastScheduled {
                    broadcastScheduled = true
                    return true
                }
            }
            return false
        }
        if shouldDispatch {
            queue.async { [weak self] in
                self?.drainPendingBroadcastOnQueue()
            }
        }
    }

    public func updateStatus(_ status: PreviewStatusPayload) {
        lock.withLock {
            latestStatus = status
            if activeStreamClientCount > 0 {
                statusCachePrimed = true
            }
        }
    }

    private func drainPendingBroadcastOnQueue() {
        let jpeg: Data? = lock.withLock {
            let next = pendingBroadcastJPEG
            pendingBroadcastJPEG = nil
            broadcastScheduled = false
            return next
        }
        guard let jpeg else { return }
        broadcastFrameOnQueue(jpeg)
    }

    private func startOnQueue(port requestedPort: UInt16) {
        serverGeneration &+= 1
        let expectedGen = serverGeneration
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let nwPort = NWEndpoint.Port(rawValue: requestedPort) ?? .any
            let listener = try NWListener(using: params, on: nwPort)
            self.listener = listener

            listener.stateUpdateHandler = { [weak self] state in
                guard let self, self.serverGeneration == expectedGen else { return }
                switch state {
                case .ready:
                    let actualPort = listener.port?.rawValue ?? requestedPort
                    self.port = actualPort
                    self.isRunning = true
                    self.emitLog("HTTP 预览服务已就绪：http://\(LocalNetworkAddress.preferredIPv4()):\(actualPort)")
                    DispatchQueue.main.async { [weak self] in
                        self?.onReady?(actualPort)
                    }
                case .failed(let error):
                    self.isRunning = false
                    self.emitLog("HTTP 预览服务失败：\(error.localizedDescription)")
                default:
                    break
                }
            }

            listener.newConnectionHandler = { [weak self] connection in
                guard let self, self.serverGeneration == expectedGen else {
                    connection.cancel()
                    return
                }
                self.handleConnection(connection, generation: expectedGen)
            }
            listener.start(queue: queue)
        } catch {
            emitLog("无法启动 HTTP 预览服务：\(error.localizedDescription)")
        }
    }

    private func handleConnection(_ connection: NWConnection, generation: UInt64) {
        connection.start(queue: queue)
        receiveRequest(connection, buffer: Data(), generation: generation)
    }

    private func receiveRequest(_ connection: NWConnection, buffer: Data, generation: UInt64) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if error != nil || self.serverGeneration != generation {
                connection.cancel()
                return
            }
            var accum = buffer
            if let data { accum.append(data) }

            if let headerEnd = accum.range(of: Data("\r\n\r\n".utf8)) {
                let headerData = accum[..<headerEnd.lowerBound]
                let headerStr = String(data: headerData, encoding: .utf8) ?? ""
                self.route(headerStr, on: connection, generation: generation)
                return
            }

            if isComplete || accum.count > 16384 {
                connection.cancel()
                return
            }
            self.receiveRequest(connection, buffer: accum, generation: generation)
        }
    }

    private func route(_ rawHeader: String, on connection: NWConnection, generation: UInt64) {
        let firstLine = rawHeader.components(separatedBy: "\r\n").first ?? ""
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2 else {
            sendResponse(connection, status: "400 Bad Request", contentType: "text/plain", body: Data("Bad Request".utf8))
            return
        }
        let target = String(parts[1])
        let comps = URLComponents(string: "http://localhost" + target)
        let path = comps?.path ?? "/"
        let query = Dictionary(
            (comps?.queryItems ?? []).compactMap { item -> (String, String)? in
                guard let val = item.value else { return nil }
                return (item.name, val)
            },
            uniquingKeysWith: { _, latest in latest }
        )

        switch path {
        case "/", "/index.html":
            let html = Data(Self.makeViewerHTML(allowThemeSwitch: onSelectTheme != nil).utf8)
            sendResponse(connection, status: "200 OK", contentType: "text/html; charset=utf-8", body: html)

        case "/frame.jpg", "/snapshot.jpg":
            let (useStreamCache, cached) = lock.withLock { (activeStreamClientCount > 0 && jpegCachePrimed, latestJPEG) }
            let jpeg: Data?
            if useStreamCache, let cached {
                jpeg = cached
            } else if let onDemand = onRequestSnapshot?() {
                jpeg = onDemand
            } else {
                jpeg = cached
            }
            if let jpeg {
                sendResponse(connection, status: "200 OK", contentType: "image/jpeg", body: jpeg)
            } else {
                sendResponse(connection, status: "503 Service Unavailable", contentType: "text/plain; charset=utf-8",
                             body: Data("No frame rendered yet".utf8))
            }

        case "/stream":
            startMJPEGStream(on: connection, generation: generation)

        case "/api/status":
            let useStreamCache = lock.withLock { activeStreamClientCount > 0 && statusCachePrimed }
            let payload: PreviewStatusPayload
            if useStreamCache {
                payload = lock.withLock { latestStatus }
            } else {
                payload = onRequestStatus?() ?? lock.withLock { latestStatus }
            }
            let encoded = (try? JSONEncoder().encode(payload)) ?? Data("{}".utf8)
            sendResponse(connection, status: "200 OK", contentType: "application/json; charset=utf-8", body: encoded)

        case "/api/logs":
            let text = onRequestLogs?() ?? "暂无日志\n"
            sendResponse(connection, status: "200 OK", contentType: "text/plain; charset=utf-8", body: Data(text.utf8))

        case "/logs.txt":
            let text = onRequestLogs?() ?? "暂无日志\n"
            sendResponse(
                connection,
                status: "200 OK",
                contentType: "text/plain; charset=utf-8",
                body: Data(text.utf8),
                extraHeaders: ["Content-Disposition: attachment; filename=\"NinebotDash-logs.txt\""]
            )

        case "/api/theme":
            guard onSelectTheme != nil else {
                sendResponse(connection, status: "403 Forbidden", contentType: "application/json",
                             body: Data("{\"ok\":false,\"error\":\"theme switching is only allowed in app\"}".utf8))
                return
            }
            if let name = query["name"], let theme = DashboardTheme.fromSaved(name) {
                DispatchQueue.main.async { [weak self] in
                    self?.onSelectTheme?(theme)
                }
                sendResponse(connection, status: "200 OK", contentType: "application/json",
                             body: Data("{\"ok\":true,\"theme\":\"\(theme.rawValue)\"}".utf8))
            } else {
                sendResponse(connection, status: "400 Bad Request", contentType: "application/json",
                             body: Data("{\"ok\":false,\"error\":\"invalid theme\"}".utf8))
            }

        case "/api/demo":
            let enabled = (query["enabled"] == "1" || query["enabled"] == "true")
            DispatchQueue.main.async { [weak self] in
                self?.onSetDemoMode?(enabled)
            }
            sendResponse(connection, status: "200 OK", contentType: "application/json",
                         body: Data("{\"ok\":true,\"demoMode\":\(enabled)}".utf8))

        case "/api/action":
            if let action = query["name"], !action.isEmpty {
                DispatchQueue.main.async { [weak self] in
                    self?.onAction?(action)
                }
                sendResponse(connection, status: "200 OK", contentType: "application/json",
                             body: Data("{\"ok\":true,\"action\":\"\(action)\"}".utf8))
            } else {
                sendResponse(connection, status: "400 Bad Request", contentType: "application/json",
                             body: Data("{\"ok\":false}".utf8))
            }

        default:
            sendResponse(connection, status: "404 Not Found", contentType: "text/plain", body: Data("Not Found".utf8))
        }
    }

    private func sendResponse(
        _ connection: NWConnection,
        status: String,
        contentType: String,
        body: Data,
        extraHeaders: [String] = []
    ) {
        var lines = [
            "HTTP/1.1 \(status)",
            "Content-Type: \(contentType)",
            "Content-Length: \(body.count)",
            "Cache-Control: no-store, no-cache, must-revalidate",
            "Access-Control-Allow-Origin: *",
            "Connection: close"
        ]
        lines.append(contentsOf: extraHeaders)
        let header = lines.joined(separator: "\r\n") + "\r\n\r\n"
        var packet = Data(header.utf8)
        packet.append(body)
        connection.send(content: packet, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func syncStreamClientCountOnQueue() {
        let count = streamClients.count
        if count == 0 {
            stallSweepTimer?.cancel()
            stallSweepTimer = nil
        } else if stallSweepTimer == nil {
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + .seconds(2), repeating: .seconds(2), leeway: .milliseconds(250))
            timer.setEventHandler { [weak self] in
                self?.evictStalledStreamClientsOnQueue(now: ProcessInfo.processInfo.systemUptime)
            }
            stallSweepTimer = timer
            timer.resume()
        }
        let changed: Bool = lock.withLock {
            let prev = activeStreamClientCount
            activeStreamClientCount = count
            if count == 0 {
                jpegCachePrimed = false
                statusCachePrimed = false
                pendingBroadcastJPEG = nil
            }
            return prev != count
        }
        if changed {
            DispatchQueue.main.async { [weak self] in
                self?.onStreamClientCountChanged?(count)
            }
        }
    }

    private func evictStalledStreamClientsOnQueue(now: TimeInterval) {
        guard !streamClients.isEmpty else { return }
        var stalledIDs: [UUID] = []
        for client in streamClients.values where client.inFlight && client.inFlightSince > 0 && (now - client.inFlightSince) >= 4.5 {
            stalledIDs.append(client.id)
        }
        if !stalledIDs.isEmpty {
            for id in stalledIDs {
                streamClients.removeValue(forKey: id)?.connection.cancel()
            }
            syncStreamClientCountOnQueue()
        }
    }

    private func monitorStreamClientDisconnect(_ connection: NWConnection, clientID: UUID) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 256) { [weak self] _, _, isComplete, error in
            guard let self else { return }
            if isComplete || error != nil {
                if let removed = self.streamClients.removeValue(forKey: clientID) {
                    removed.connection.cancel()
                    self.syncStreamClientCountOnQueue()
                }
                return
            }
            if self.streamClients[clientID] != nil {
                self.monitorStreamClientDisconnect(connection, clientID: clientID)
            }
        }
    }

    private func startMJPEGStream(on connection: NWConnection, generation: UInt64) {
        guard serverGeneration == generation && isRunning else {
            connection.cancel()
            return
        }
        guard streamClients.count < Self.maxStreamClients else {
            sendResponse(
                connection,
                status: "503 Service Unavailable",
                contentType: "text/plain; charset=utf-8",
                body: Data("Too many stream clients".utf8)
            )
            return
        }
        let id = UUID()
        let client = StreamClient(id: id, connection: connection)
        streamClients[id] = client
        syncStreamClientCountOnQueue()

        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            if case .failed = state {
                self.streamClients.removeValue(forKey: id)
                self.syncStreamClientCountOnQueue()
            } else if case .cancelled = state {
                self.streamClients.removeValue(forKey: id)
                self.syncStreamClientCountOnQueue()
            }
        }
        monitorStreamClientDisconnect(connection, clientID: id)

        let header = """
        HTTP/1.1 200 OK\r
        Content-Type: multipart/x-mixed-replace; boundary=ninebotframe\r
        Cache-Control: no-store, no-cache, must-revalidate\r
        Pragma: no-cache\r
        Connection: keep-alive\r
        \r\n
        """
        client.inFlight = true
        client.inFlightSince = ProcessInfo.processInfo.systemUptime
        connection.send(content: Data(header.utf8), completion: .contentProcessed { [weak self, weak client] error in
            guard let self, let client else { return }
            if error != nil {
                self.streamClients.removeValue(forKey: id)
                self.syncStreamClientCountOnQueue()
                connection.cancel()
                return
            }
            client.inFlight = false
            let (isPrimed, cached) = self.lock.withLock { (self.jpegCachePrimed, self.latestJPEG) }
            let firstFrame: Data?
            if isPrimed, let cached {
                firstFrame = cached
            } else if let fresh = self.onRequestSnapshot?() {
                firstFrame = fresh
            } else {
                firstFrame = cached
            }
            if let jpeg = firstFrame, self.streamClients[id] != nil {
                self.sendFrameChunk(jpeg, to: client)
            }
        })
    }

    private func broadcastFrameOnQueue(_ jpeg: Data) {
        guard !streamClients.isEmpty else { return }
        let now = ProcessInfo.processInfo.systemUptime
        evictStalledStreamClientsOnQueue(now: now)
        for client in streamClients.values where !client.inFlight {
            sendFrameChunk(jpeg, to: client)
        }
    }

    private func sendFrameChunk(_ jpeg: Data, to client: StreamClient) {
        client.inFlight = true
        client.inFlightSince = ProcessInfo.processInfo.systemUptime
        let partHeader = "--ninebotframe\r\nContent-Type: image/jpeg\r\nContent-Length: \(jpeg.count)\r\n\r\n"
        var chunk = Data(capacity: partHeader.utf8.count + jpeg.count + 2)
        chunk.append(contentsOf: partHeader.utf8)
        chunk.append(jpeg)
        chunk.append(contentsOf: "\r\n".utf8)

        let clientID = client.id
        client.connection.send(content: chunk, completion: .contentProcessed { [weak self, weak client] error in
            guard let self else { return }
            if error != nil {
                self.streamClients.removeValue(forKey: clientID)?.connection.cancel()
                self.syncStreamClientCountOnQueue()
                return
            }
            client?.inFlight = false
        })
    }

    private func emitLog(_ msg: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onLog?(msg)
        }
    }

    private static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func makeViewerHTML(allowThemeSwitch: Bool) -> String {
        func buttonHTML(_ t: DashboardTheme) -> String {
            let tip = escapeHTML("\(t.tier.displayName) · 作者：\(t.author) · \(t.compatibility.compactScreensSummary)")
            let badge = t.isCommunity ? " [社区]" : ""
            return "<button id=\"btn-\(t.rawValue)\" title=\"\(tip)\" onclick=\"setTheme('\(t.rawValue)')\">\(escapeHTML(t.displayName))\(badge)</button>"
        }
        let officialButtons = DashboardTheme.officialThemes.map(buttonHTML).joined(separator: "\n          ")
        let communityButtons = DashboardTheme.communityThemes.map(buttonHTML).joined(separator: "\n          ")
        let themeButtonsHTML: String
        if !allowThemeSwitch {
            themeButtonsHTML = "<span style=\"color:var(--muted);font-size:12px;\">主题切换仅支持在 App 内操作</span>"
        } else if communityButtons.isEmpty {
            themeButtonsHTML = officialButtons
        } else {
            themeButtonsHTML = officialButtons + "\n          <span style=\"color:var(--muted);font-size:12px;margin:0 4px;\">| 社区：</span>\n          " + communityButtons
        }
        let themeIdsJS = DashboardTheme.allCases.map { "'\($0.rawValue)'" }.joined(separator: ", ")
        return """
    <!DOCTYPE html>
    <html lang="zh-CN">
    <head>
      <meta charset="UTF-8" />
      <meta name="viewport" content="width=device-width, initial-scale=1.0" />
      <title>NinebotDash · 九号 5 寸仪表实时预览</title>
      <style>
        :root {
          --bg: #080c14;
          --panel: #111827;
          --border: rgba(148, 163, 184, 0.2);
          --text: #f1f5f9;
          --muted: #94a3b8;
          --accent: #0ea5e9;
          --green: #10b981;
          --amber: #f59e0b;
        }
        * { box-sizing: border-box; }
        body {
          margin: 0;
          padding: 20px;
          background: radial-gradient(circle at top, #13203b 0%, var(--bg) 55%);
          color: var(--text);
          font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", "PingFang SC", sans-serif;
          min-height: 100vh;
          display: flex;
          flex-direction: column;
          align-items: center;
          gap: 18px;
        }
        .header {
          width: 100%;
          max-width: 920px;
          display: flex;
          flex-wrap: wrap;
          justify-content: space-between;
          align-items: center;
          gap: 12px;
        }
        .title h1 {
          margin: 0;
          font-size: 20px;
          letter-spacing: 0.4px;
        }
        .title p {
          margin: 4px 0 0;
          font-size: 13px;
          color: var(--muted);
        }
        .badge {
          display: inline-flex;
          align-items: center;
          gap: 8px;
          padding: 8px 14px;
          border-radius: 999px;
          background: rgba(255, 255, 255, 0.06);
          border: 1px solid var(--border);
          font-size: 13px;
          font-weight: 600;
        }
        .dot {
          width: 9px;
          height: 9px;
          border-radius: 50%;
          background: var(--amber);
        }
        .dot.ok { background: var(--green); box-shadow: 0 0 10px var(--green); }
        .bezel {
          width: 100%;
          max-width: 900px;
          padding: 18px;
          border-radius: 26px;
          background: linear-gradient(145deg, #1e293b, #0b1120);
          border: 1px solid rgba(255, 255, 255, 0.12);
          box-shadow: 0 24px 60px rgba(0, 0, 0, 0.55);
        }
        .screen {
          position: relative;
          width: 100%;
          aspect-ratio: 848 / 480;
          border-radius: 14px;
          overflow: hidden;
          background: #000;
          border: 2px solid #020617;
        }
        .screen img {
          width: 100%;
          height: 100%;
          display: block;
          object-fit: contain;
        }
        .controls {
          width: 100%;
          max-width: 900px;
          display: flex;
          flex-wrap: wrap;
          gap: 10px;
          justify-content: space-between;
          align-items: center;
          padding: 14px 16px;
          border-radius: 16px;
          background: var(--panel);
          border: 1px solid var(--border);
        }
        .group {
          display: flex;
          flex-wrap: wrap;
          gap: 8px;
          align-items: center;
        }
        button, a.btn {
          appearance: none;
          border: 1px solid var(--border);
          background: rgba(255, 255, 255, 0.05);
          color: var(--text);
          padding: 8px 14px;
          border-radius: 10px;
          font-size: 13px;
          font-weight: 600;
          cursor: pointer;
          text-decoration: none;
          transition: all 0.15s ease;
        }
        button:hover, a.btn:hover {
          background: rgba(14, 165, 233, 0.18);
          border-color: rgba(14, 165, 233, 0.6);
        }
        button.active {
          background: var(--accent);
          border-color: var(--accent);
          color: #031525;
        }
        button.nitro-on {
          background: linear-gradient(135deg, #9333ea, #d946ef);
          border-color: #e879f9;
          color: #ffffff;
          box-shadow: 0 0 14px rgba(217, 70, 239, 0.45);
        }
        .stats {
          width: 100%;
          max-width: 900px;
          display: grid;
          grid-template-columns: repeat(auto-fit, minmax(150px, 1fr));
          gap: 10px;
        }
        .stat {
          padding: 12px 14px;
          border-radius: 14px;
          background: var(--panel);
          border: 1px solid var(--border);
        }
        .stat .k { font-size: 12px; color: var(--muted); }
        .stat .v { font-size: 18px; font-weight: 700; margin-top: 4px; font-variant-numeric: tabular-nums; }
        .log-panel {
          width: 100%;
          max-width: 900px;
          padding: 14px 16px;
          border-radius: 16px;
          background: var(--panel);
          border: 1px solid var(--border);
        }
        .log-head {
          display: flex;
          justify-content: space-between;
          align-items: center;
          gap: 10px;
          margin-bottom: 10px;
        }
        .log-box {
          margin: 0;
          padding: 12px;
          border-radius: 10px;
          background: #05080f;
          border: 1px solid rgba(148, 163, 184, 0.16);
          color: #cbd5e1;
          font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
          font-size: 12px;
          line-height: 1.5;
          max-height: 240px;
          overflow: auto;
          white-space: pre-wrap;
          word-break: break-all;
        }
      </style>
    </head>
    <body>
      <div class="header">
        <div class="title">
          <h1>NinebotDash · 九号 5 寸仪表实时预览</h1>
          <p>原生 848×480 渲染画面 · HTTP MJPEG 实时预览 + UDP 5012/5013 H.264 投屏</p>
        </div>
        <div class="badge">
          <span id="statusDot" class="dot"></span>
          <span id="statusText">连接中…</span>
        </div>
      </div>

      <div class="bezel">
        <div class="screen">
          <img id="liveImg" src="/stream" alt="Ninebot 5-inch Live Dashboard" />
        </div>
      </div>

      <div class="controls">
        <div class="group">
          \(themeButtonsHTML)
        </div>
        <div class="group">
          <button id="btn-demo" onclick="toggleDemo()">模拟骑行：关</button>
          <button id="btn-nitro" onclick="sendAction('toggle_demo_nitro')">氮气预览：自动</button>
          <button id="btn-nitro-replay" onclick="sendAction('replay_nitro_burst')" style="border-color:rgba(192,132,252,0.55);color:#f3e8ff;">🎬 演练进氮气（2s爆闪→10s纯氮气）</button>
          <button id="btn-nav" onclick="sendAction('toggle_demo_nav')">模拟导航：关</button>
          <button id="btn-tpms" onclick="sendAction('toggle_demo_tpms')">模拟胎压：开</button>
          <button onclick="sendAction('reset_trip')">里程清零</button>
          <a class="btn" href="/frame.jpg" download="ninebot-dash-848x480.jpg">下载截图</a>
          <a class="btn" href="/logs.txt" download="NinebotDash-logs.txt">导出日志</a>
        </div>
        <div class="group">
          <span style="font-size:12px;color:#94a3b8;align-self:center;margin-right:2px;">实车档位模拟：</span>
          <button id="gear-auto" onclick="sendAction('demo_gear_auto')">自动跟随</button>
          <button id="gear-A" onclick="sendAction('demo_gear_0')">A 助力</button>
          <button id="gear-E" onclick="sendAction('demo_gear_1')">E 节能</button>
          <button id="gear-D" onclick="sendAction('demo_gear_2')">D 巡航</button>
          <button id="gear-S" onclick="sendAction('demo_gear_3')">S 运动</button>
          <button id="gear-X1" onclick="sendAction('demo_gear_5')">X1 极客</button>
          <button id="gear-X2" onclick="sendAction('demo_gear_6')">X2 超频</button>
        </div>
        <div class="group">
          <span style="font-size:12px;color:#94a3b8;align-self:center;margin-right:2px;">氮气配色：</span>
          <button id="nc-purple" onclick="sendAction('nitro_color_purple')"><span style="color:#b054ff;">●</span> 幻影紫</button>
          <button id="nc-cyan" onclick="sendAction('nitro_color_cyan')"><span style="color:#22d3ff;">●</span> 液氮蓝</button>
          <button id="nc-crimson" onclick="sendAction('nitro_color_crimson')"><span style="color:#ff3b5c;">●</span> 赤焰红</button>
          <button id="nc-gold" onclick="sendAction('nitro_color_gold')"><span style="color:#ffbe24;">●</span> 流金焰</button>
          <button id="nc-emerald" onclick="sendAction('nitro_color_emerald')"><span style="color:#2ef284;">●</span> 量子绿</button>
          <button id="nc-pink" onclick="sendAction('nitro_color_pink')"><span style="color:#ff4cbc;">●</span> 霓虹粉</button>
          <button id="nc-ice" onclick="sendAction('nitro_color_ice')"><span style="color:#d8eeff;">●</span> 极光银</button>
          <button id="nc-prism" onclick="sendAction('nitro_color_prism')">🌈 幻彩光</button>
        </div>
      </div>

      <div class="stats">
        <div class="stat"><div class="k">实时车速</div><div class="v" id="v-speed">-- km/h</div></div>
        <div class="stat"><div class="k">电机功率 / 回收</div><div class="v" id="v-power">-- W</div></div>
        <div class="stat"><div class="k">电量 / 续航</div><div class="v" id="v-veh">--</div></div>
        <div class="stat"><div class="k">前后胎压 / 胎温</div><div class="v" id="v-tpms">--</div></div>
        <div class="stat"><div class="k">推流帧率 / 码率</div><div class="v" id="v-stream">--</div></div>
      </div>

      <div class="log-panel">
        <div class="log-head">
          <strong style="font-size:14px;">诊断日志（默认已脱敏，支持完整导出排查）</strong>
          <div class="group">
            <button onclick="refreshLogs()">刷新日志</button>
            <button onclick="copyLogs()">复制全部</button>
            <a class="btn" href="/logs.txt" download="NinebotDash-logs.txt">下载 .txt</a>
          </div>
        </div>
        <pre id="logBox" class="log-box">正在加载日志…</pre>
      </div>

      <script>
        let currentDemo = false;
        let lastLogText = '';
        async function setTheme(name) {
          await fetch('/api/theme?name=' + encodeURIComponent(name), { method: 'POST' });
          refreshStatus();
        }
        async function toggleDemo() {
          await fetch('/api/demo?enabled=' + (currentDemo ? '0' : '1'), { method: 'POST' });
          refreshStatus();
        }
        async function sendAction(name) {
          await fetch('/api/action?name=' + encodeURIComponent(name), { method: 'POST' });
          refreshStatus();
        }
        async function refreshLogs() {
          try {
            const res = await fetch('/api/logs', { cache: 'no-store' });
            const text = await res.text();
            lastLogText = text;
            const box = document.getElementById('logBox');
            const atBottom = box.scrollHeight - box.scrollTop - box.clientHeight < 40;
            box.textContent = text;
            if (atBottom) box.scrollTop = box.scrollHeight;
          } catch (e) {}
        }
        async function copyLogs() {
          try {
            await navigator.clipboard.writeText(lastLogText);
            alert('完整诊断日志已复制到剪贴板');
          } catch (e) {
            window.open('/api/logs', '_blank');
          }
        }
        async function refreshStatus() {
          try {
            const res = await fetch('/api/status', { cache: 'no-store' });
            const d = await res.json();
            currentDemo = !!d.demoMode;
            document.getElementById('statusText').textContent = d.ninebotStatus || '运行中';
            const dot = document.getElementById('statusDot');
            dot.classList.toggle('ok', !!d.ninebotConnected);
            [\(themeIdsJS)].forEach(t => {
              const el = document.getElementById('btn-' + t);
              if (el) el.classList.toggle('active', d.theme === t);
            });
            const demoBtn = document.getElementById('btn-demo');
            demoBtn.textContent = '模拟骑行：' + (currentDemo ? '开' : '关');
            demoBtn.classList.toggle('active', currentDemo);
            const navBtn = document.getElementById('btn-nav');
            if (navBtn) {
              const navOn = !!d.demoNavEnabled;
              navBtn.textContent = '模拟导航：' + (navOn ? '开' : '关');
              navBtn.classList.toggle('active', navOn);
            }
            const tpmsBtn = document.getElementById('btn-tpms');
            if (tpmsBtn) {
              const tpmsOn = d.demoTirePressureEnabled !== false;
              tpmsBtn.textContent = '模拟胎压：' + (tpmsOn ? '开' : '关');
              tpmsBtn.classList.toggle('active', tpmsOn);
            }
            const nitroBtn = document.getElementById('btn-nitro');
            if (nitroBtn) {
              const ns = d.demoNitroState || 'auto';
              const nAct = !!d.nitroActive;
              if (ns === 'force') {
                nitroBtn.textContent = '氮气预览：常开爆发 ⚡';
              } else if (ns === 'off') {
                nitroBtn.textContent = '氮气预览：关';
              } else {
                nitroBtn.textContent = nAct ? '氮气预览：自动（爆发中⚡）' : '氮气预览：自动';
              }
              nitroBtn.classList.toggle('nitro-on', ns === 'force' || nAct);
              nitroBtn.classList.toggle('active', ns === 'auto' && !nAct);
            }
            const curNc = d.nitroColor || 'purple';
            ['purple','cyan','crimson','gold','emerald','pink','ice','prism'].forEach(c => {
              const el = document.getElementById('nc-' + c);
              if (el) el.classList.toggle('active', curNc === c);
            });
            const curGear = d.vehicleGearLabel || '';
            const gearIsLive = d.vehicleGearSource === 'ninebot_ble';
            const autoGearBtn = document.getElementById('gear-auto');
            if (autoGearBtn) autoGearBtn.classList.toggle('active', !gearIsLive);
            ['A','E','D','S','X1','X2'].forEach(g => {
              const el = document.getElementById('gear-' + g);
              if (el) el.classList.toggle('active', curGear === g);
            });
            document.getElementById('v-speed').textContent = d.speedKmh.toFixed(1) + ' km/h';
            if (typeof d.vehiclePowerWatts === 'number') {
              document.getElementById('v-power').textContent = Math.round(d.vehiclePowerWatts) + ' W';
            } else {
              document.getElementById('v-power').textContent = '-- W';
            }
            const batPrefix = d.batterySource === 'xiaoha_ble' ? '小哈 ' : (d.batteryEstimated ? '~' : '');
            const bat = typeof d.vehicleBatteryPercent === 'number' ? batPrefix + d.vehicleBatteryPercent + '%' : '--';
            const volt = typeof d.vehicleBatteryVoltage === 'number' ? d.vehicleBatteryVoltage.toFixed(1) + 'V' : '';
            const rng = typeof d.vehicleRangeKm === 'number' ? d.vehicleRangeKm.toFixed(1) + ' km' : '';
            const parts = [volt, bat, rng].filter(Boolean);
            document.getElementById('v-veh').textContent = parts.length ? parts.join(' | ') : '--';
            const tpEl = document.getElementById('v-tpms');
            if (tpEl) {
              if (typeof d.frontTireBar === 'number' || typeof d.rearTireBar === 'number') {
                const f = typeof d.frontTireBar === 'number' ? 'F ' + d.frontTireBar.toFixed(1) : 'F --';
                const r = typeof d.rearTireBar === 'number' ? 'R ' + d.rearTireBar.toFixed(1) : 'R --';
                tpEl.textContent = f + ' · ' + r;
              } else {
                tpEl.textContent = '未接入（已拔出）';
              }
            }
            document.getElementById('v-stream').textContent = d.ninebotRunning
              ? d.currentFps.toFixed(1) + ' FPS · ' + Math.round(d.currentKbps) + ' kbps'
              : '仅预览中';
          } catch (e) {}
        }
        refreshStatus();
        refreshLogs();
        setInterval(refreshStatus, 1000);
        setInterval(refreshLogs, 2500);
      </script>
    </body>
    </html>
    """
    }
}
