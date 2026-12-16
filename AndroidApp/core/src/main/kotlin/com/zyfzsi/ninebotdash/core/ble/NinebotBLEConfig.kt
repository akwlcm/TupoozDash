// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.ble

import java.util.Locale
import kotlin.math.floor
import kotlin.math.max

/** User-supplied Ninebot BLE credentials persisted securely in Android Keystore (never hardcoded). */
data class NinebotBLECredentials(
    val sn: String,
    val bleKeyHex: String,
    val protocolKind: NinebotBLEProtocolKind = NinebotBLEProtocolKind.V2_AUTH,
    val preferredDeviceAddress: String? = null,
    val preferredDeviceName: String? = null,
    val advertisedSNLength: Int? = null,
    val issuedAtEpochSec: Double? = null,
    val validityDurationRaw: Double? = null,
    val refreshWindowMinutes: Double? = null
) {
    val normalizedSN: String get() = sn.trim().uppercase(Locale.US)
    val normalizedBLEKeyHex: String get() = bleKeyHex.trim().lowercase(Locale.US)

    /** Exact BLE broadcast name used for `0x5B PRE_COMM` key derivation (falls back to `normalizedSN`). */
    val effectiveBLEName: String
        get() = preferredDeviceName?.trim()?.takeIf { it.isNotEmpty() } ?: normalizedSN

    val snData: ByteArray?
        get() = normalizedSN.takeIf { it.isNotEmpty() }?.toByteArray(Charsets.US_ASCII)

    val bleKeyData: ByteArray?
        get() = NinebotHex.decodeOrNull(normalizedBLEKeyHex)

    val isConfigured: Boolean
        get() {
            val keyLen = bleKeyData?.size ?: 0
            return when (protocolKind) {
                NinebotBLEProtocolKind.V2_AUTH -> normalizedSN.length >= 4 && (keyLen == 16 || keyLen == 32)
                NinebotBLEProtocolKind.SHORT_FRAME_AUTH -> normalizedSN.length >= 8 && keyLen == 16
            }
        }

    val expiresAtEpochSec: Double?
        get() {
            if (protocolKind != NinebotBLEProtocolKind.SHORT_FRAME_AUTH) return null
            val issued = issuedAtEpochSec ?: return null
            val validity = validityDurationRaw ?: return null
            if (issued <= 0.0 || validity <= 0.0) return null
            val durationSec = if (validity > 2_000_000.0) validity else (validity * 60.0)
            return issued + durationSec
        }

    fun isExpired(nowEpochSec: Double = System.currentTimeMillis() / 1000.0): Boolean {
        val exp = expiresAtEpochSec ?: return false
        return nowEpochSec >= exp
    }

    fun daysUntilExpiry(nowEpochSec: Double = System.currentTimeMillis() / 1000.0): Int? {
        val exp = expiresAtEpochSec ?: return null
        return floor((exp - nowEpochSec) / 86_400.0).toInt()
    }

    val maskedBLEKey: String
        get() {
            val h = normalizedBLEKeyHex
            return if (h.length >= 8) "${h.take(4)}****${h.takeLast(4)}" else "****"
        }

    fun authorizationStatusSummary(nowEpochSec: Double = System.currentTimeMillis() / 1000.0): String {
        if (!isConfigured) return "未配置"
        if (protocolKind == NinebotBLEProtocolKind.SHORT_FRAME_AUTH) {
            if (isExpired(nowEpochSec)) return "已过期"
            val days = daysUntilExpiry(nowEpochSec)
            if (days != null) return "有效（剩余约 ${max(0, days)} 天）"
        }
        return "已配置"
    }

    companion object {
        fun preferredManualOfflineProtocol(sn: String, bleKeyHex: String): NinebotBLEProtocolKind {
            val cleanedSN = sn.trim().uppercase(Locale.US)
            val cleanedKey = bleKeyHex.trim().lowercase(Locale.US)
            if (cleanedSN.length >= 8 && cleanedKey.length == 32 && NinebotHex.decodeOrNull(cleanedKey)?.size == 16) {
                return NinebotBLEProtocolKind.SHORT_FRAME_AUTH
            }
            return NinebotBLEProtocolKind.V2_AUTH
        }

        fun manualOffline(
            sn: String,
            bleKeyHex: String,
            preferredDeviceAddress: String? = null,
            preferredDeviceName: String? = null,
            advertisedSNLength: Int? = null,
            issuedAtEpochSec: Double? = null,
            validityDurationRaw: Double? = null,
            refreshWindowMinutes: Double? = null
        ): NinebotBLECredentials = NinebotBLECredentials(
            sn = sn,
            bleKeyHex = bleKeyHex,
            protocolKind = preferredManualOfflineProtocol(sn, bleKeyHex),
            preferredDeviceAddress = preferredDeviceAddress,
            preferredDeviceName = preferredDeviceName,
            advertisedSNLength = advertisedSNLength,
            issuedAtEpochSec = issuedAtEpochSec,
            validityDurationRaw = validityDurationRaw,
            refreshWindowMinutes = refreshWindowMinutes
        )
    }
}

data class ParsedBLEKeyPayload(
    val bleKeyHex: String
)

data class ParsedManualCredentialPayload(
    val bleKeyHex: String,
    val issuedAtEpochSec: Double? = null,
    val validityDurationRaw: Double? = null,
    val refreshWindowMinutes: Double? = null,
    val extractedSN: String? = null,
    val wasStructuredPayload: Boolean = false
)

sealed class NinebotBLEConfigException(message: String) : Exception(message) {
    class EmptyInput : NinebotBLEConfigException("请输入有效的离线蓝牙凭证内容")
    class InvalidHexKey : NinebotBLEConfigException("离线凭证必须是 32 位或 64 位十六进制字符")
    class MalformedCredentialPayload : NinebotBLEConfigException("离线凭证文本格式无效，请检查粘贴内容是否完整")
    class MissingKeyInPayload : NinebotBLEConfigException("未在粘贴内容中找到有效的离线凭证字段")
    class InvalidSN : NinebotBLEConfigException("车辆 SN 格式无效，请输入车辆编号或蓝牙名")
}

/** Zero-dependency parser for structured offline credential text or bare 32/64-char HEX offline credentials. */
object NinebotBLECredentialParser {
    private const val FIELD_HASH_KEY = 0x07998474u
    private const val FIELD_HASH_ISSUED_AT = 0xAA592A6Au
    private const val FIELD_HASH_VALIDITY = 0xD4DABF01u
    private const val FIELD_HASH_REFRESH_LEAD = 0x1CF439E9u
    private const val FIELD_HASH_SN = 0x41521284u

    fun validateSN(raw: String): String {
        val cleaned = raw.trim().uppercase(Locale.US)
        if (cleaned.length !in 4..32 || !cleaned.all { it in 'A'..'Z' || it in '0'..'9' || it == '-' || it == '_' }) {
            throw NinebotBLEConfigException.InvalidSN()
        }
        return cleaned
    }

    /** Strict bare 32/64-char HEX parser kept for low-level key validation. */
    fun parseKeyInput(raw: String): ParsedBLEKeyPayload {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) throw NinebotBLEConfigException.EmptyInput()
        return ParsedBLEKeyPayload(bleKeyHex = normalizeHexKey(trimmed))
    }

    /** Parses manual credential input from either structured object text or bare 32/64-char HEX. */
    fun parseManualCredentialInput(raw: String): ParsedManualCredentialPayload {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) throw NinebotBLEConfigException.EmptyInput()
        if (trimmed.startsWith("{")) {
            return parseStructuredObject(trimmed)
        }
        return try {
            ParsedManualCredentialPayload(bleKeyHex = normalizeHexKey(trimmed), wasStructuredPayload = false)
        } catch (e: NinebotBLEConfigException) {
            val openIdx = trimmed.indexOf('{')
            val closeIdx = trimmed.lastIndexOf('}')
            if (openIdx >= 0 && openIdx < closeIdx) {
                parseStructuredObject(trimmed.substring(openIdx, closeIdx + 1))
            } else {
                throw e
            }
        }
    }

    fun normalizeHexKey(raw: String): String {
        var s = raw.trim()
        if (s.lowercase(Locale.US).startsWith("0x")) {
            s = s.substring(2)
        }
        val cleaned = s.replace(" ", "").replace(":", "").replace("-", "").lowercase(Locale.US)
        val decoded = NinebotHex.decodeOrNull(cleaned)
        if ((cleaned.length != 32 && cleaned.length != 64) || decoded == null || (decoded.size != 16 && decoded.size != 32)) {
            throw NinebotBLEConfigException.InvalidHexKey()
        }
        return cleaned
    }

    private fun normalize16ByteHexKey(raw: String): String {
        val cleaned = normalizeHexKey(raw)
        if (cleaned.length != 32 || NinebotHex.decodeOrNull(cleaned)?.size != 16) {
            throw NinebotBLEConfigException.InvalidHexKey()
        }
        return cleaned
    }

    private fun parseStructuredObject(text: String): ParsedManualCredentialPayload {
        val walker = StructuredJsonWalker(text)
        var rawKey: String? = null
        var rawIssued: Double? = null
        var rawValidity: Double? = null
        var rawRefresh: Double? = null
        var rawSN: String? = null

        walker.parseRootObject { key, valueStr, isString ->
            when (fnv1a32NormalizedKey(key)) {
                FIELD_HASH_KEY -> if (isString && valueStr.isNotBlank()) rawKey = valueStr
                FIELD_HASH_ISSUED_AT -> valueStr.trim().toDoubleOrNull()?.let { rawIssued = it }
                FIELD_HASH_VALIDITY -> valueStr.trim().toDoubleOrNull()?.let { rawValidity = it }
                FIELD_HASH_REFRESH_LEAD -> valueStr.trim().toDoubleOrNull()?.let { rawRefresh = it }
                FIELD_HASH_SN -> if (isString) {
                    val cleaned = valueStr.trim().uppercase(Locale.US)
                    if (cleaned.isNotEmpty()) rawSN = cleaned
                }
            }
        }

        val foundKey = rawKey ?: throw NinebotBLEConfigException.MissingKeyInPayload()
        val hex = normalize16ByteHexKey(foundKey)
        val issuedSec = rawIssued?.let { if (it > 10_000_000_000.0) it / 1000.0 else it }

        return ParsedManualCredentialPayload(
            bleKeyHex = hex,
            issuedAtEpochSec = issuedSec,
            validityDurationRaw = rawValidity,
            refreshWindowMinutes = rawRefresh,
            extractedSN = rawSN,
            wasStructuredPayload = true
        )
    }

    private fun fnv1a32NormalizedKey(key: String): UInt {
        var h = 0x811C9DC5u
        for (ch in key) {
            if (ch == '_') continue
            val lower = ch.lowercaseChar()
            if (lower.code <= 0x7F) {
                h = (h xor lower.code.toUInt()) * 0x01000193u
            } else {
                for (b in lower.toString().toByteArray(Charsets.UTF_8)) {
                    h = (h xor (b.toInt() and 0xFF).toUInt()) * 0x01000193u
                }
            }
        }
        return h
    }

    private class StructuredJsonWalker(private val src: String) {
        private var pos = 0

        fun parseRootObject(onScalarField: (key: String, value: String, isString: Boolean) -> Unit) {
            skipWhitespace()
            parseObject(depth = 0, onScalarField = onScalarField)
            skipWhitespace()
            if (pos != src.length) throw NinebotBLEConfigException.MalformedCredentialPayload()
        }

        private fun parseObject(depth: Int, onScalarField: (String, String, Boolean) -> Unit) {
            if (depth > 8 || pos >= src.length || src[pos] != '{') {
                throw NinebotBLEConfigException.MalformedCredentialPayload()
            }
            pos += 1
            skipWhitespace()
            if (pos < src.length && src[pos] == '}') {
                pos += 1
                return
            }
            while (true) {
                skipWhitespace()
                val key = parseString()
                skipWhitespace()
                if (pos >= src.length || src[pos] != ':') {
                    throw NinebotBLEConfigException.MalformedCredentialPayload()
                }
                pos += 1
                skipWhitespace()
                parseValue(depth = depth, fieldKey = key, onScalarField = onScalarField)
                skipWhitespace()
                if (pos >= src.length) throw NinebotBLEConfigException.MalformedCredentialPayload()
                when (src[pos]) {
                    ',' -> pos += 1
                    '}' -> {
                        pos += 1
                        return
                    }
                    else -> throw NinebotBLEConfigException.MalformedCredentialPayload()
                }
            }
        }

        private fun parseArray(depth: Int, onScalarField: (String, String, Boolean) -> Unit) {
            if (depth > 8 || pos >= src.length || src[pos] != '[') {
                throw NinebotBLEConfigException.MalformedCredentialPayload()
            }
            pos += 1
            skipWhitespace()
            if (pos < src.length && src[pos] == ']') {
                pos += 1
                return
            }
            while (true) {
                skipWhitespace()
                parseValue(depth = depth + 1, fieldKey = null, onScalarField = onScalarField)
                skipWhitespace()
                if (pos >= src.length) throw NinebotBLEConfigException.MalformedCredentialPayload()
                when (src[pos]) {
                    ',' -> pos += 1
                    ']' -> {
                        pos += 1
                        return
                    }
                    else -> throw NinebotBLEConfigException.MalformedCredentialPayload()
                }
            }
        }

        private fun parseValue(depth: Int, fieldKey: String?, onScalarField: (String, String, Boolean) -> Unit) {
            if (pos >= src.length) throw NinebotBLEConfigException.MalformedCredentialPayload()
            when (src[pos]) {
                '{' -> parseObject(depth = depth + 1, onScalarField = onScalarField)
                '[' -> parseArray(depth = depth + 1, onScalarField = onScalarField)
                '"' -> {
                    val str = parseString()
                    if (fieldKey != null && depth <= 4) {
                        onScalarField(fieldKey, str, true)
                    }
                }
                else -> {
                    val start = pos
                    while (pos < src.length && src[pos] !in charArrayOf(',', '}', ']', ' ', '\t', '\r', '\n')) {
                        pos += 1
                    }
                    if (pos == start) throw NinebotBLEConfigException.MalformedCredentialPayload()
                    val token = src.substring(start, pos)
                    if (token != "true" && token != "false" && token != "null" && token.toDoubleOrNull() == null) {
                        throw NinebotBLEConfigException.MalformedCredentialPayload()
                    }
                    if (fieldKey != null && depth <= 4 && token != "null") {
                        onScalarField(fieldKey, token, false)
                    }
                }
            }
        }

        private fun parseString(): String {
            if (pos >= src.length || src[pos] != '"') {
                throw NinebotBLEConfigException.MalformedCredentialPayload()
            }
            pos += 1
            val sb = StringBuilder()
            while (pos < src.length) {
                val c = src[pos++]
                when (c) {
                    '"' -> return sb.toString()
                    '\\' -> {
                        if (pos >= src.length) throw NinebotBLEConfigException.MalformedCredentialPayload()
                        when (val esc = src[pos++]) {
                            '"', '\\', '/' -> sb.append(esc)
                            'b' -> sb.append('\b')
                            'f' -> sb.append('\u000C')
                            'n' -> sb.append('\n')
                            'r' -> sb.append('\r')
                            't' -> sb.append('\t')
                            'u' -> {
                                if (pos + 4 > src.length) throw NinebotBLEConfigException.MalformedCredentialPayload()
                                val code = src.substring(pos, pos + 4).toIntOrNull(16)
                                    ?: throw NinebotBLEConfigException.MalformedCredentialPayload()
                                sb.append(code.toChar())
                                pos += 4
                            }
                            else -> throw NinebotBLEConfigException.MalformedCredentialPayload()
                        }
                    }
                    else -> {
                        if (c.code < 0x20) throw NinebotBLEConfigException.MalformedCredentialPayload()
                        sb.append(c)
                    }
                }
            }
            throw NinebotBLEConfigException.MalformedCredentialPayload()
        }

        private fun skipWhitespace() {
            while (pos < src.length && (src[pos] == ' ' || src[pos] == '\t' || src[pos] == '\r' || src[pos] == '\n')) {
                pos += 1
            }
        }
    }
}

/** Origin of a stored Ninebot BLE credential, defining strict read priority (MANUAL_OFFLINE > ONE_CLICK_PAIRED). */
enum class NinebotBLECredentialSource(val rawValue: String, val displayName: String) {
    MANUAL_OFFLINE("manual_offline", "离线凭证"),
    ONE_CLICK_PAIRED("one_click_paired", "本机配对密钥")
}

/** Source + credentials entry fed in strict priority order to [NinebotBLETelemetryClient]. */
data class NinebotBLECredentialCandidate(
    val source: NinebotBLECredentialSource,
    val credentials: NinebotBLECredentials
)

/**
 * Resolves the deterministic BLE credential read order:
 * 1. Manually imported offline credential ([NinebotBLECredentialSource.MANUAL_OFFLINE]) ALWAYS takes top priority.
 * 2. One-click paired credential ([NinebotBLECredentialSource.ONE_CLICK_PAIRED]) is tried as fallback if absent or rejected.
 */
object NinebotBLECredentialPriorityResolver {
    fun orderedCandidates(
        manual: NinebotBLECredentials?,
        paired: NinebotBLECredentials?
    ): List<NinebotBLECredentialCandidate> {
        val result = ArrayList<NinebotBLECredentialCandidate>(2)
        if (manual != null && manual.isConfigured) {
            result.add(NinebotBLECredentialCandidate(NinebotBLECredentialSource.MANUAL_OFFLINE, manual))
        }
        if (paired != null && paired.isConfigured) {
            val duplicate = result.any {
                it.credentials.normalizedSN == paired.normalizedSN &&
                    it.credentials.normalizedBLEKeyHex == paired.normalizedBLEKeyHex
            }
            if (!duplicate) {
                result.add(NinebotBLECredentialCandidate(NinebotBLECredentialSource.ONE_CLICK_PAIRED, paired))
            }
        }
        return result
    }

    fun primaryCandidate(
        manual: NinebotBLECredentials?,
        paired: NinebotBLECredentials?
    ): NinebotBLECredentialCandidate? = orderedCandidates(manual, paired).firstOrNull()
}

interface NinebotCredentialStoreProtocol {
    fun loadCredentials(): NinebotBLECredentials?
    fun saveCredentials(credentials: NinebotBLECredentials)
    fun deleteCredentials()
    fun loadPairedCredentials(): NinebotBLECredentials? = null
    fun savePairedCredentials(credentials: NinebotBLECredentials) {}
    fun deletePairedCredentials() {}
    fun loadProfile(): NinebotVehicleProfile?
    fun saveProfile(profile: NinebotVehicleProfile)
}

class InMemoryNinebotCredentialStore(
    private var credentials: NinebotBLECredentials? = null,
    private var pairedCredentials: NinebotBLECredentials? = null,
    private var profile: NinebotVehicleProfile? = null
) : NinebotCredentialStoreProtocol {
    private val lock = Any()

    override fun loadCredentials(): NinebotBLECredentials? = synchronized(lock) { credentials }
    override fun saveCredentials(credentials: NinebotBLECredentials) {
        synchronized(lock) { this.credentials = credentials }
    }
    override fun deleteCredentials() {
        synchronized(lock) { this.credentials = null }
    }
    override fun loadPairedCredentials(): NinebotBLECredentials? = synchronized(lock) { pairedCredentials }
    override fun savePairedCredentials(credentials: NinebotBLECredentials) {
        synchronized(lock) { this.pairedCredentials = credentials }
    }
    override fun deletePairedCredentials() {
        synchronized(lock) { this.pairedCredentials = null }
    }
    override fun loadProfile(): NinebotVehicleProfile? = synchronized(lock) { profile }
    override fun saveProfile(profile: NinebotVehicleProfile) {
        synchronized(lock) { this.profile = profile }
    }
}

object NinebotHex {
    fun decodeOrNull(hex: String): ByteArray? {
        if (hex.length % 2 != 0) return null
        val out = ByteArray(hex.length / 2)
        for (i in out.indices) {
            val hi = nibble(hex[i * 2]) ?: return null
            val lo = nibble(hex[i * 2 + 1]) ?: return null
            out[i] = ((hi shl 4) or lo).toByte()
        }
        return out
    }

    fun encode(data: ByteArray): String {
        val chars = CharArray(data.size * 2)
        val digits = "0123456789abcdef"
        for (i in data.indices) {
            val v = data[i].toInt() and 0xFF
            chars[i * 2] = digits[v ushr 4]
            chars[i * 2 + 1] = digits[v and 0x0F]
        }
        return String(chars)
    }

    private fun nibble(c: Char): Int? = when (c) {
        in '0'..'9' -> c - '0'
        in 'a'..'f' -> c - 'a' + 10
        in 'A'..'F' -> c - 'A' + 10
        else -> null
    }
}
