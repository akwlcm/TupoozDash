// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.telemetry

import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Privacy sanitizer for diagnostic logs so exported or displayed reports can be
 * safely shared in bug reports without leaking personal/device identifiers.
 */
object DiagnosticLogSanitizer {
    private val secretPairRegex = Regex(
        """(?i)\b(api[_-]?key|amap[_-]?key|access[_-]?token|refresh[_-]?token|auth[_-]?token|token|secret|password|passwd|ble[_-]?key|auth[_-]?key|key)\s*([=:])\s*([A-Za-z0-9._\-/+]{8,})"""
    )
    private val bearerRegex = Regex(
        """(?i)(Authorization\s*:\s*Bearer\s+)([A-Za-z0-9._\-/+]{8,})"""
    )
    private val navPlanDestRegex = Regex(
        """(高德(?:骑行|电动车|驾车|步行)?规划成功：)([^|\n]+?)(?=\s*\|)"""
    )
    private val navArrivedDestRegex = Regex(
        """(已到达终点「)([^」\n]+)(」)"""
    )
    private val navRerouteDestRegex = Regex(
        """(自动重新规划至「)([^」\n]+)(」)"""
    )
    private val tileCellRegex = Regex(
        """\b(cell=)(\d+)_-?\d+_-?\d+\b"""
    )
    private val namedCoordRegex = Regex(
        """(?i)\b(lat|latitude|lng|lon|longitude)\s*([=:])\s*(-?\d{1,3}\.\d{3,})"""
    )
    private val coordPairRegex = Regex(
        """(?<!\d)(-?(?:[1-8]?\d|90)\.\d{4,})\s*,\s*(-?(?:1[0-7]\d|180|\d{1,2})\.\d{4,})(?!\d)"""
    )
    private val macRegex = Regex(
        """(?<![0-9A-Fa-f])([0-9A-Fa-f]{2})([:\-])([0-9A-Fa-f]{2})\2[0-9A-Fa-f]{2}\2[0-9A-Fa-f]{2}\2[0-9A-Fa-f]{2}\2([0-9A-Fa-f]{2})(?![0-9A-Fa-f])"""
    )
    private val uuidRegex = Regex(
        """\b([0-9A-Fa-f]{8})-([0-9A-Fa-f]{4})-([0-9A-Fa-f]{4})-([0-9A-Fa-f]{4})-([0-9A-Fa-f]{12})\b"""
    )
    private val snFieldRegex = Regex(
        """(?i)\b(SN\s*[=:]\s*)([A-Za-z0-9\-_]{5,})"""
    )
    private val scanBroadcastNameRegex = Regex(
        """(正在扫描广播名为\s+)([A-Za-z0-9\-_]{5,})(\s+的九号车辆)"""
    )
    private val hitVehicleNameRegex = Regex(
        """(扫描命中目标车辆\s+)([A-Za-z0-9\-_]{5,})"""
    )
    private val hitPeripheralNameRegex = Regex(
        """(扫描命中目标(?:外接控制器|BMS)\s+)([^\s(（]{4,})"""
    )
    private val huNameRegex = Regex(
        """(HUName=|仪表=)([A-Za-z0-9\-_]{4,})"""
    )
    private val xiaohaNameRegex = Regex(
        """(小哈锂电广播更新：|已绑定小哈锂电：)([^\s（(]+)"""
    )
    private val p2pDirectNameRegex = Regex(
        """\bDIRECT-[A-Za-z0-9]{2}-([A-Za-z0-9\-_]{3,})\b"""
    )
    private val brandDeviceNameRegex = Regex(
        """(?i)\b(Ninebot|NB|Segway|ZEEHO)([\-_])([A-Za-z0-9\-_]{4,})\b"""
    )
    private val standaloneNinebotSNRegex = Regex(
        """\b(N[0-9][A-Z][A-Z0-9]{9,13})\b"""
    )
    private val targetDeviceNameRegex = Regex(
        """(目标=)([A-Za-z][A-Za-z0-9_\-]{4,})"""
    )
    private val ipv4Regex = Regex(
        """(?<![0-9.])((?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.){3}(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?![0-9.])"""
    )

    private val preservedGatewayIPs = setOf(
        "0.0.0.0",
        "127.0.0.1",
        "255.255.255.255",
        "192.168.49.1",
        "192.168.43.1",
    )

    /**
     * Redacts sensitive personal, network, location, and device-identifying fields
     * while preserving diagnostic signal (model prefixes, subnets, protocol UUIDs, metrics).
     */
    fun redact(text: String): String {
        if (text.isEmpty()) return text
        var result = text

        // 1. Credentials / keys / tokens
        result = secretPairRegex.replace(result) { m ->
            val keyName = m.groupValues[1]
            val sep = m.groupValues[2]
            val value = m.groupValues[3]
            if (value.contains('*') || value.contains('•')) m.value else "$keyName$sep<已脱敏密钥>"
        }
        result = bearerRegex.replace(result, "$1<已脱敏令牌>")

        // 2. Navigation destinations & map tile / GPS coordinates
        result = navPlanDestRegex.replace(result, "$1<已脱敏目的地>")
        result = navArrivedDestRegex.replace(result, "$1<已脱敏目的地>$3")
        result = navRerouteDestRegex.replace(result, "$1<已脱敏目的地>$3")
        result = tileCellRegex.replace(result, "$1$2_*_*")
        result = namedCoordRegex.replace(result, "$1$2<已脱敏坐标>")
        result = coordPairRegex.replace(result, "<已脱敏坐标>")

        // 3. MAC addresses (AA:BB:CC:DD:EE:FF -> AA:BB:**:**:**:FF)
        result = macRegex.replace(result) { m ->
            val o1 = m.groupValues[1]
            val sep = m.groupValues[2]
            val o2 = m.groupValues[3]
            val o6 = m.groupValues[4]
            "$o1$sep$o2$sep**$sep**$sep**$sep$o6"
        }

        // 4. Device UUIDs (preserve standard BLE SIG & Nordic UART service UUIDs)
        result = uuidRegex.replace(result) { m ->
            val raw = m.value
            val lower = raw.lowercase(Locale.US)
            if (isStandardProtocolUUID(lower)) {
                raw
            } else {
                "${raw.take(4)}****-****-****-****-********${raw.takeLast(4)}"
            }
        }

        // 5. Vehicle SN & named hardware/battery identifiers
        result = snFieldRegex.replace(result) { m ->
            m.groupValues[1] + maskIdentifier(m.groupValues[2])
        }
        result = scanBroadcastNameRegex.replace(result) { m ->
            m.groupValues[1] + maskIdentifier(m.groupValues[2]) + m.groupValues[3]
        }
        result = hitVehicleNameRegex.replace(result) { m ->
            m.groupValues[1] + maskIdentifier(m.groupValues[2])
        }
        result = hitPeripheralNameRegex.replace(result) { m ->
            m.groupValues[1] + maskIdentifier(m.groupValues[2])
        }
        result = huNameRegex.replace(result) { m ->
            m.groupValues[1] + maskIdentifier(m.groupValues[2])
        }
        result = xiaohaNameRegex.replace(result) { m ->
            m.groupValues[1] + maskIdentifier(m.groupValues[2])
        }
        result = p2pDirectNameRegex.replace(result) { m ->
            "DIRECT-**-${maskIdentifier(m.groupValues[1])}"
        }
        result = brandDeviceNameRegex.replace(result) { m ->
            "${m.groupValues[1]}${m.groupValues[2]}${maskIdentifier(m.groupValues[3])}"
        }
        result = standaloneNinebotSNRegex.replace(result) { m ->
            maskIdentifier(m.groupValues[1])
        }
        result = targetDeviceNameRegex.replace(result) { m ->
            m.groupValues[1] + maskIdentifier(m.groupValues[2])
        }

        // 6. IPv4 addresses (preserve subnet for private LANs & well-known dashboard gateways; mask public IPs)
        result = ipv4Regex.replace(result) { m ->
            maskIPv4(m.value)
        }

        return result
    }

    fun maskIdentifier(raw: String): String {
        if (raw.contains('*') || raw.contains('•')) return raw
        return when {
            raw.length >= 8 -> raw.take(3) + "***" + raw.takeLast(2)
            raw.length >= 5 -> raw.take(2) + "***" + raw.takeLast(1)
            raw.isNotEmpty() -> "***"
            else -> raw
        }
    }

    private fun isStandardProtocolUUID(lower: String): Boolean {
        if (lower.startsWith("0000") && lower.endsWith("-0000-1000-8000-00805f9b34fb")) {
            return true
        }
        if (lower.startsWith("6e40000") && lower.endsWith("-b5a3-f393-e0a9-e50e24dcca9e")) {
            return true
        }
        return false
    }

    private fun maskIPv4(ip: String): String {
        if (ip in preservedGatewayIPs) return ip
        val parts = ip.split('.').mapNotNull { it.toIntOrNull() }
        if (parts.size != 4) return ip
        val (a, b, c) = parts
        val isPrivateOrLocal =
            a == 10 ||
                (a == 192 && b == 168) ||
                (a == 172 && b in 16..31) ||
                (a == 100 && b in 64..127) ||
                (a == 169 && b == 254)
        return if (isPrivateOrLocal) "$a.$b.$c.*" else "$a.*.*.*"
    }
}

/** Thread-safe diagnostic log store with structured header, lazy per-entry privacy redaction cache & `.txt` export support. */
class DiagnosticLogStore(private val maxEntries: Int = 1500) {
    private class StoredEntry(
        val raw: String,
        @Volatile var redacted: String? = null
    ) {
        fun resolve(shouldRedact: Boolean): String {
            if (!shouldRedact) return raw
            redacted?.let { return it }
            return DiagnosticLogSanitizer.redact(raw).also { redacted = it }
        }
    }

    private val lock = Any()
    private val entries = ArrayDeque<StoredEntry>(maxEntries)
    private var _isRedactionEnabled: Boolean = true

    var isRedactionEnabled: Boolean
        get() = synchronized(lock) { _isRedactionEnabled }
        set(value) {
            synchronized(lock) { _isRedactionEnabled = value }
        }

    private val entryTimeFormatter = SimpleDateFormat("HH:mm:ss.SSS", Locale.US)
    private val exportTimeFormatter = SimpleDateFormat("yyyy-MM-dd HH:mm:ss Z", Locale.US)
    private val filenameTimeFormatter = SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US)

    fun append(message: String, category: String = "APP"): String {
        val now = Date()
        return synchronized(lock) {
            val line = "${entryTimeFormatter.format(now)} [$category] $message"
            entries.addLast(StoredEntry(line))
            while (entries.size > maxEntries) {
                entries.removeFirst()
            }
            line
        }
    }

    fun allEntries(redacted: Boolean? = null): List<String> {
        val (snapshot, shouldRedact) = synchronized(lock) {
            entries.toList() to (redacted ?: _isRedactionEnabled)
        }
        return snapshot.map { it.resolve(shouldRedact) }
    }

    val count: Int get() = synchronized(lock) { entries.size }

    fun clear() {
        synchronized(lock) { entries.clear() }
    }

    fun buildExportText(
        metadata: List<Pair<String, String>>,
        redacted: Boolean? = null
    ): String {
        val now = Date()
        val (timeStr, snapshot, shouldRedact) = synchronized(lock) {
            Triple(exportTimeFormatter.format(now), entries.toList(), redacted ?: _isRedactionEnabled)
        }
        val lines = snapshot.map { it.resolve(shouldRedact) }
        val out = StringBuilder(lines.size * 64 + 512)
        out.appendLine("================ NinebotDash 诊断日志 ================")
        out.appendLine("导出时间: $timeStr")
        out.appendLine(
            if (shouldRedact) "隐私脱敏: 已开启（默认脱敏，可直接提交排查）"
            else "隐私脱敏: 未开启（含原始敏感信息，请勿公开分享）"
        )
        for ((k, v) in metadata) {
            val value = if (shouldRedact) DiagnosticLogSanitizer.redact(v) else v
            out.appendLine("$k: $value")
        }
        out.appendLine("日志条数: ${lines.size}")
        out.appendLine("======================================================")
        out.appendLine()
        for (line in lines) {
            out.appendLine(line)
        }
        out.appendLine()
        return out.toString()
    }

    fun writeExportFile(
        directory: File,
        metadata: List<Pair<String, String>>,
        redacted: Boolean? = null
    ): File {
        val stamp = synchronized(lock) { filenameTimeFormatter.format(Date()) }
        if (!directory.exists()) directory.mkdirs()
        val file = File(directory, "NinebotDash-Log-$stamp.txt")
        file.writeText(buildExportText(metadata, redacted = redacted), Charsets.UTF_8)
        return file
    }
}
