// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Privacy sanitizer for diagnostic logs so exported or displayed reports can be
/// safely shared in bug reports without leaking personal/device identifiers.
public enum DiagnosticLogSanitizer {
    private static let secretPairRegex = try! NSRegularExpression(
        pattern: #"(?i)\b(api[_-]?key|amap[_-]?key|access[_-]?token|refresh[_-]?token|auth[_-]?token|token|secret|password|passwd|ble[_-]?key|auth[_-]?key|key)\s*([=:])\s*([A-Za-z0-9._\-/+]{8,})"#
    )
    private static let bearerRegex = try! NSRegularExpression(
        pattern: #"(?i)(Authorization\s*:\s*Bearer\s+)([A-Za-z0-9._\-/+]{8,})"#
    )
    private static let navPlanDestRegex = try! NSRegularExpression(
        pattern: #"(高德(?:骑行|电动车|驾车|步行)?规划成功：)([^|\n]+?)(?=\s*\|)"#
    )
    private static let navArrivedDestRegex = try! NSRegularExpression(
        pattern: #"(已到达终点「)([^」\n]+)(」)"#
    )
    private static let navRerouteDestRegex = try! NSRegularExpression(
        pattern: #"(自动重新规划至「)([^」\n]+)(」)"#
    )
    private static let tileCellRegex = try! NSRegularExpression(
        pattern: #"\b(cell=)(\d+)_-?\d+_-?\d+\b"#
    )
    private static let namedCoordRegex = try! NSRegularExpression(
        pattern: #"(?i)\b(lat|latitude|lng|lon|longitude)\s*([=:])\s*(-?\d{1,3}\.\d{3,})"#
    )
    private static let coordPairRegex = try! NSRegularExpression(
        pattern: #"(?<!\d)(-?(?:[1-8]?\d|90)\.\d{4,})\s*,\s*(-?(?:1[0-7]\d|180|\d{1,2})\.\d{4,})(?!\d)"#
    )
    private static let macRegex = try! NSRegularExpression(
        pattern: #"(?<![0-9A-Fa-f])([0-9A-Fa-f]{2})([:\-])([0-9A-Fa-f]{2})\2[0-9A-Fa-f]{2}\2[0-9A-Fa-f]{2}\2[0-9A-Fa-f]{2}\2([0-9A-Fa-f]{2})(?![0-9A-Fa-f])"#
    )
    private static let uuidRegex = try! NSRegularExpression(
        pattern: #"\b([0-9A-Fa-f]{8})-([0-9A-Fa-f]{4})-([0-9A-Fa-f]{4})-([0-9A-Fa-f]{4})-([0-9A-Fa-f]{12})\b"#
    )
    private static let snFieldRegex = try! NSRegularExpression(
        pattern: #"(?i)\b(SN\s*[=:]\s*)([A-Za-z0-9\-_]{5,})"#
    )
    private static let scanBroadcastNameRegex = try! NSRegularExpression(
        pattern: #"(正在扫描广播名为\s+)([A-Za-z0-9\-_]{5,})(\s+的九号车辆)"#
    )
    private static let hitVehicleNameRegex = try! NSRegularExpression(
        pattern: #"(扫描命中目标车辆\s+)([A-Za-z0-9\-_]{5,})"#
    )
    private static let hitPeripheralNameRegex = try! NSRegularExpression(
        pattern: #"(扫描命中目标(?:外接控制器|BMS)\s+)([^\s(（]{4,})"#
    )
    private static let huNameRegex = try! NSRegularExpression(
        pattern: #"(HUName=|仪表=)([A-Za-z0-9\-_]{4,})"#
    )
    private static let xiaohaNameRegex = try! NSRegularExpression(
        pattern: #"(小哈锂电广播更新：|已绑定小哈锂电：)([^\s（(]+)"#
    )
    private static let p2pDirectNameRegex = try! NSRegularExpression(
        pattern: #"\bDIRECT-[A-Za-z0-9]{2}-([A-Za-z0-9\-_]{3,})\b"#
    )
    private static let brandDeviceNameRegex = try! NSRegularExpression(
        pattern: #"(?i)\b(Ninebot|NB|Segway|ZEEHO)([\-_])([A-Za-z0-9\-_]{4,})\b"#
    )
    private static let standaloneNinebotSNRegex = try! NSRegularExpression(
        pattern: #"\b(N[0-9][A-Z][A-Z0-9]{9,13})\b"#
    )
    private static let targetDeviceNameRegex = try! NSRegularExpression(
        pattern: #"(目标=)([A-Za-z][A-Za-z0-9_\-]{4,})"#
    )
    private static let ipv4Regex = try! NSRegularExpression(
        pattern: #"(?<![0-9.])((?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.){3}(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?![0-9.])"#
    )

    private static let preservedGatewayIPs: Set<String> = [
        "0.0.0.0",
        "127.0.0.1",
        "255.255.255.255",
        "192.168.49.1",
        "192.168.43.1",
    ]

    /// Redacts sensitive personal, network, location, and device-identifying fields
    /// while preserving diagnostic signal (model prefixes, subnets, protocol UUIDs, metrics).
    public static func redact(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        var result = text

        // 1. Credentials / keys / tokens
        result = replaceMatches(in: result, regex: secretPairRegex) { ns, match in
            let keyName = ns.substring(with: match.range(at: 1))
            let sep = ns.substring(with: match.range(at: 2))
            let value = ns.substring(with: match.range(at: 3))
            if value.contains("*") || value.contains("•") {
                return ns.substring(with: match.range)
            }
            return "\(keyName)\(sep)<已脱敏密钥>"
        }
        result = bearerRegex.stringByReplacingMatches(
            in: result,
            range: NSRange(result.startIndex..., in: result),
            withTemplate: "$1<已脱敏令牌>"
        )

        // 2. Navigation destinations & map tile / GPS coordinates
        result = navPlanDestRegex.stringByReplacingMatches(
            in: result,
            range: NSRange(result.startIndex..., in: result),
            withTemplate: "$1<已脱敏目的地>"
        )
        result = navArrivedDestRegex.stringByReplacingMatches(
            in: result,
            range: NSRange(result.startIndex..., in: result),
            withTemplate: "$1<已脱敏目的地>$3"
        )
        result = navRerouteDestRegex.stringByReplacingMatches(
            in: result,
            range: NSRange(result.startIndex..., in: result),
            withTemplate: "$1<已脱敏目的地>$3"
        )
        result = tileCellRegex.stringByReplacingMatches(
            in: result,
            range: NSRange(result.startIndex..., in: result),
            withTemplate: "$1$2_*_*"
        )
        result = namedCoordRegex.stringByReplacingMatches(
            in: result,
            range: NSRange(result.startIndex..., in: result),
            withTemplate: "$1$2<已脱敏坐标>"
        )
        result = coordPairRegex.stringByReplacingMatches(
            in: result,
            range: NSRange(result.startIndex..., in: result),
            withTemplate: "<已脱敏坐标>"
        )

        // 3. MAC addresses (AA:BB:CC:DD:EE:FF -> AA:BB:**:**:**:FF)
        result = macRegex.stringByReplacingMatches(
            in: result,
            range: NSRange(result.startIndex..., in: result),
            withTemplate: "$1$2$3$2**$2**$2**$2$4"
        )

        // 4. Device UUIDs (preserve standard BLE SIG & Nordic UART service UUIDs)
        result = replaceMatches(in: result, regex: uuidRegex) { ns, match in
            let raw = ns.substring(with: match.range)
            let lower = raw.lowercased()
            if isStandardProtocolUUID(lower) {
                return raw
            }
            let head = String(raw.prefix(4))
            let tail = String(raw.suffix(4))
            return "\(head)****-****-****-****-********\(tail)"
        }

        // 5. Vehicle SN & named hardware/battery identifiers
        result = replaceMatches(in: result, regex: snFieldRegex) { ns, match in
            let prefix = ns.substring(with: match.range(at: 1))
            let sn = ns.substring(with: match.range(at: 2))
            return prefix + maskIdentifier(sn)
        }
        result = replaceMatches(in: result, regex: scanBroadcastNameRegex) { ns, match in
            let p1 = ns.substring(with: match.range(at: 1))
            let name = ns.substring(with: match.range(at: 2))
            let p3 = ns.substring(with: match.range(at: 3))
            return p1 + maskIdentifier(name) + p3
        }
        result = replaceMatches(in: result, regex: hitVehicleNameRegex) { ns, match in
            let p1 = ns.substring(with: match.range(at: 1))
            let name = ns.substring(with: match.range(at: 2))
            return p1 + maskIdentifier(name)
        }
        result = replaceMatches(in: result, regex: hitPeripheralNameRegex) { ns, match in
            let p1 = ns.substring(with: match.range(at: 1))
            let name = ns.substring(with: match.range(at: 2))
            return p1 + maskIdentifier(name)
        }
        result = replaceMatches(in: result, regex: huNameRegex) { ns, match in
            let p1 = ns.substring(with: match.range(at: 1))
            let name = ns.substring(with: match.range(at: 2))
            return p1 + maskIdentifier(name)
        }
        result = replaceMatches(in: result, regex: xiaohaNameRegex) { ns, match in
            let p1 = ns.substring(with: match.range(at: 1))
            let name = ns.substring(with: match.range(at: 2))
            return p1 + maskIdentifier(name)
        }
        result = replaceMatches(in: result, regex: p2pDirectNameRegex) { ns, match in
            let suffix = ns.substring(with: match.range(at: 1))
            return "DIRECT-**-\(maskIdentifier(suffix))"
        }
        result = replaceMatches(in: result, regex: brandDeviceNameRegex) { ns, match in
            let brand = ns.substring(with: match.range(at: 1))
            let sep = ns.substring(with: match.range(at: 2))
            let suffix = ns.substring(with: match.range(at: 3))
            return "\(brand)\(sep)\(maskIdentifier(suffix))"
        }
        result = replaceMatches(in: result, regex: standaloneNinebotSNRegex) { ns, match in
            let sn = ns.substring(with: match.range(at: 1))
            return maskIdentifier(sn)
        }
        result = replaceMatches(in: result, regex: targetDeviceNameRegex) { ns, match in
            let p1 = ns.substring(with: match.range(at: 1))
            let name = ns.substring(with: match.range(at: 2))
            return p1 + maskIdentifier(name)
        }

        // 6. IPv4 addresses (preserve subnet for private LANs & well-known dashboard gateways; mask public IPs)
        result = replaceMatches(in: result, regex: ipv4Regex) { ns, match in
            let ip = ns.substring(with: match.range)
            return maskIPv4(ip)
        }

        return result
    }

    public static func maskIdentifier(_ raw: String) -> String {
        if raw.contains("*") || raw.contains("•") { return raw }
        let chars = Array(raw)
        if chars.count >= 8 {
            return String(chars.prefix(3)) + "***" + String(chars.suffix(2))
        } else if chars.count >= 5 {
            return String(chars.prefix(2)) + "***" + String(chars.suffix(1))
        } else if !chars.isEmpty {
            return "***"
        }
        return raw
    }

    private static func isStandardProtocolUUID(_ lower: String) -> Bool {
        // Bluetooth SIG 16-bit Base UUID: 0000xxxx-0000-1000-8000-00805f9b34fb
        if lower.hasPrefix("0000") && lower.hasSuffix("-0000-1000-8000-00805f9b34fb") {
            return true
        }
        // Nordic UART Service (NUS) service & TX/RX characteristics
        if lower.hasPrefix("6e40000") && lower.hasSuffix("-b5a3-f393-e0a9-e50e24dcca9e") {
            return true
        }
        return false
    }

    private static func maskIPv4(_ ip: String) -> String {
        if preservedGatewayIPs.contains(ip) { return ip }
        let parts = ip.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return ip }
        let a = parts[0], b = parts[1], c = parts[2]
        let isPrivateOrLocal =
            a == 10 ||
            (a == 192 && b == 168) ||
            (a == 172 && (16...31).contains(b)) ||
            (a == 100 && (64...127).contains(b)) ||
            (a == 169 && b == 254)
        if isPrivateOrLocal {
            return "\(a).\(b).\(c).*"
        }
        return "\(a).*.*.*"
    }

    private static func replaceMatches(
        in text: String,
        regex: NSRegularExpression,
        transform: (NSString, NSTextCheckingResult) -> String
    ) -> String {
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return text }
        var out = ""
        var cursor = 0
        for match in matches {
            if match.range.location > cursor {
                out += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            }
            out += transform(ns, match)
            cursor = match.range.location + match.range.length
        }
        if cursor < ns.length {
            out += ns.substring(from: cursor)
        }
        return out
    }
}

/// Thread-safe diagnostic log store with structured header, lazy per-entry privacy redaction cache & `.txt` export support.
public final class DiagnosticLogStore {
    private final class StoredEntry {
        let raw: String
        private let cacheLock = NSLock()
        private var redacted: String?

        init(_ raw: String) {
            self.raw = raw
        }

        func resolve(shouldRedact: Bool) -> String {
            guard shouldRedact else { return raw }
            if let cached = cacheLock.withLock({ redacted }) {
                return cached
            }
            let computed = DiagnosticLogSanitizer.redact(raw)
            cacheLock.withLock { redacted = computed }
            return computed
        }
    }

    private let lock = NSLock()
    private var entries: [StoredEntry] = []
    private var _isRedactionEnabled: Bool = true
    private let maxEntries: Int
    private let entryTimeFormatter: DateFormatter
    private let exportTimeFormatter: DateFormatter
    private let filenameTimeFormatter: DateFormatter

    /// Whether log display and export redact sensitive identifiers by default.
    public var isRedactionEnabled: Bool {
        get { lock.withLock { _isRedactionEnabled } }
        set { lock.withLock { _isRedactionEnabled = newValue } }
    }

    public init(maxEntries: Int = 1500) {
        self.maxEntries = maxEntries

        let etf = DateFormatter()
        etf.dateFormat = "HH:mm:ss.SSS"
        self.entryTimeFormatter = etf

        let xtf = DateFormatter()
        xtf.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        self.exportTimeFormatter = xtf

        let ftf = DateFormatter()
        ftf.dateFormat = "yyyyMMdd-HHmmss"
        self.filenameTimeFormatter = ftf
    }

    @discardableResult
    public func append(_ message: String, category: String = "APP") -> String {
        let now = Date()
        return lock.withLock {
            let line = "\(entryTimeFormatter.string(from: now)) [\(category)] \(message)"
            entries.append(StoredEntry(line))
            if entries.count > maxEntries {
                entries.removeFirst(entries.count - maxEntries)
            }
            return line
        }
    }

    /// Returns stored log entries. Privacy redaction defaults to `isRedactionEnabled` (`true`).
    public func allEntries(redacted: Bool? = nil) -> [String] {
        let (snapshot, shouldRedact) = lock.withLock { (entries, redacted ?? _isRedactionEnabled) }
        return snapshot.map { $0.resolve(shouldRedact: shouldRedact) }
    }

    public var count: Int {
        lock.withLock { entries.count }
    }

    public func clear() {
        lock.withLock { entries.removeAll() }
    }

    /// Generates a complete, self-contained plain-text diagnostic report suitable for sharing or bug reports.
    /// Redacts sensitive fields by default (`isRedactionEnabled == true`).
    public func buildExportText(metadata: [(String, String)], redacted: Bool? = nil) -> String {
        let now = Date()
        let (timeStr, snapshot, shouldRedact) = lock.withLock {
            (exportTimeFormatter.string(from: now), entries, redacted ?? _isRedactionEnabled)
        }
        let lines = snapshot.map { $0.resolve(shouldRedact: shouldRedact) }
        var out: [String] = []
        out.append("================ NinebotDash 诊断日志 ================")
        out.append("导出时间: \(timeStr)")
        out.append(shouldRedact ? "隐私脱敏: 已开启（默认脱敏，可直接提交排查）" : "隐私脱敏: 未开启（含原始敏感信息，请勿公开分享）")
        for (k, v) in metadata {
            let value = shouldRedact ? DiagnosticLogSanitizer.redact(v) : v
            out.append("\(k): \(value)")
        }
        out.append("日志条数: \(lines.count)")
        out.append("======================================================")
        out.append("")
        out.append(contentsOf: lines)
        out.append("")
        return out.joined(separator: "\n")
    }

    /// Writes the diagnostic report to a freshly named `.txt` file in the temporary directory.
    public func writeExportFile(metadata: [(String, String)], redacted: Bool? = nil) throws -> URL {
        let stamp = lock.withLock { filenameTimeFormatter.string(from: Date()) }
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("NinebotDash-Log-\(stamp).txt")
        let content = buildExportText(metadata: metadata, redacted: redacted)
        try content.write(to: fileURL, atomically: true, encoding: .utf8)
        return fileURL
    }
}
