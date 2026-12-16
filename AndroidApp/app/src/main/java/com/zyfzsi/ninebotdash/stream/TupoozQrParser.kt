// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.stream

import android.net.Uri
import org.json.JSONObject

/**
 * Parses the QR code shown on a Tupooz / 突破者 head unit into hotspot settings.
 *
 * Supports:
 *  - standard Wi-Fi QR: `WIFI:T:WPA;S:CARLINK-575623;P:12345678;H:true;;`
 *  - JSON: `{"ssid":"CARLINK-575623","password":"12345678","hidden":true}`
 *  - URL/key-value forms: `...?ssid=...&password=...` or `ssid=...;pwd=...`
 *  - plain SSID text (e.g. `CARLINK-575623`)
 */
object TupoozQrParser {

    data class Config(
        val ssid: String? = null,
        val password: String? = null,
        val hidden: Boolean? = null,
        val band: String? = null
    ) {
        val isValid: Boolean get() = !ssid.isNullOrBlank()
    }

    fun parse(rawText: String?): Config? {
        val raw = rawText?.trim().orEmpty()
        if (raw.isEmpty()) return null

        val parsed = when {
            raw.startsWith("WIFI:", ignoreCase = true) -> parseWifiScheme(raw)
            raw.startsWith("{") -> parseJson(raw)
            raw.contains("?") || raw.contains("=") -> parseKeyValues(raw)
            else -> null
        }
        if (parsed != null && parsed.isValid) return parsed

        // Some head units encode only the SSID in the QR code.
        if (looksLikeSsid(raw)) return Config(ssid = raw)
        return parsed?.takeIf { it.isValid }
    }

    private fun parseWifiScheme(raw: String): Config? {
        val body = raw.substringAfter(':', "")
        val fields = splitEscaped(body, ';')
        val map = mutableMapOf<String, String>()
        for (field in fields) {
            if (field.length < 2 || field[1] != ':') continue
            val key = field[0].uppercase()
            map[key] = field.substring(2)
        }
        val ssid = map["S"]?.let(::unescape)?.trim().orEmpty()
        if (ssid.isEmpty()) return null
        val security = map["T"].orEmpty()
        val password = when {
            security.equals("nopass", ignoreCase = true) || security.equals("none", ignoreCase = true) -> ""
            map.containsKey("P") -> unescape(map["P"].orEmpty())
            else -> null
        }
        val hidden = map["H"]?.let(::parseBoolean)
        val band = map["B"]?.let(::parseBand)
        return Config(ssid = ssid, password = password, hidden = hidden, band = band)
    }

    private fun parseJson(raw: String): Config? {
        val obj = runCatching { JSONObject(raw) }.getOrNull() ?: return null
        val ssid = firstString(obj, "ssid", "wifiName", "wifi_name", "wifi", "name")
            ?.trim()
            ?.takeIf { it.isNotEmpty() }
            ?: return null
        val password = firstString(obj, "password", "pwd", "pass", "wifiPassword", "wifi_password")
        val hidden = firstBoolean(obj, "hidden", "isHidden", "is_hidden")
        val band = firstString(obj, "band", "frequency", "freq")?.let(::parseBand)
        return Config(ssid = ssid, password = password, hidden = hidden, band = band)
    }

    private fun parseKeyValues(raw: String): Config? {
        val params = mutableMapOf<String, String>()
        if (raw.contains("?")) {
            val query = raw.substringAfter('?').substringBefore('#')
            for (pair in query.split('&')) {
                val key = pair.substringBefore('=', "").let(::decode).trim().lowercase()
                val value = pair.substringAfter('=', "").let(::decode)
                if (key.isNotEmpty()) params[key] = value
            }
        }
        if (params.isEmpty()) {
            for (pair in splitEscaped(raw, ';')) {
                val idx = pair.indexOf('=')
                if (idx <= 0) continue
                val key = pair.substring(0, idx).trim().lowercase()
                val value = pair.substring(idx + 1).trim()
                if (key.isNotEmpty()) params[key] = value
            }
        }
        if (params.isEmpty()) {
            for (pair in raw.split('&', ',')) {
                val idx = pair.indexOf('=')
                if (idx <= 0) continue
                val key = pair.substring(0, idx).trim().lowercase()
                val value = pair.substring(idx + 1).trim().let(::decode)
                if (key.isNotEmpty()) params[key] = value
            }
        }

        val ssid = valueOf(params, "ssid", "s", "wifi", "wifiname", "wifi_name", "name")
            ?.trim()
            ?.takeIf { it.isNotEmpty() }
            ?: return null
        val password = valueOf(params, "password", "pwd", "pass", "p", "wifi_password", "wifipassword")
        val hidden = valueOf(params, "hidden", "h", "is_hidden", "ishidden")?.let(::parseBoolean)
        val band = valueOf(params, "band", "b", "frequency", "freq")?.let(::parseBand)
        return Config(ssid = ssid, password = password, hidden = hidden, band = band)
    }

    private fun splitEscaped(value: String, separator: Char): List<String> {
        val result = mutableListOf<String>()
        val current = StringBuilder()
        var escaped = false
        for (ch in value) {
            when {
                escaped -> {
                    current.append('\\').append(ch)
                    escaped = false
                }
                ch == '\\' -> escaped = true
                ch == separator -> {
                    result += current.toString()
                    current.clear()
                }
                else -> current.append(ch)
            }
        }
        if (escaped) current.append('\\')
        result += current.toString()
        return result
    }

    private fun unescape(value: String): String {
        val out = StringBuilder(value.length)
        var escaped = false
        for (ch in value) {
            if (escaped) {
                out.append(ch)
                escaped = false
            } else if (ch == '\\') {
                escaped = true
            } else {
                out.append(ch)
            }
        }
        if (escaped) out.append('\\')
        return out.toString()
    }

    private fun decode(value: String): String = runCatching { Uri.decode(value) }.getOrDefault(value)

    private fun parseBoolean(value: String): Boolean? {
        val v = value.trim().lowercase()
        return when (v) {
            "1", "true", "yes", "y", "on", "隐藏" -> true
            "0", "false", "no", "n", "off", "显示" -> false
            else -> null
        }
    }

    private fun parseBand(value: String?): String? {
        val v = value?.trim()?.lowercase().orEmpty()
        if (v.isEmpty()) return null
        return when {
            v.contains("5") -> TupoozWifiConnector.BAND_5G
            v.contains("2") -> TupoozWifiConnector.BAND_2_4G
            v.contains("auto") || v.contains("自动") -> TupoozWifiConnector.BAND_AUTO
            else -> null
        }
    }

    private fun firstString(obj: JSONObject, vararg keys: String): String? {
        for (key in keys) {
            if (!obj.has(key) || obj.isNull(key)) continue
            val value = runCatching { obj.get(key).toString() }.getOrNull()
            if (!value.isNullOrEmpty()) return value
        }
        return null
    }

    private fun firstBoolean(obj: JSONObject, vararg keys: String): Boolean? {
        for (key in keys) {
            if (!obj.has(key) || obj.isNull(key)) continue
            val text = obj.opt(key)?.toString() ?: continue
            return parseBoolean(text)
        }
        return null
    }

    private fun valueOf(params: Map<String, String>, vararg keys: String): String? {
        for (key in keys) {
            val value = params[key] ?: continue
            if (value.isNotEmpty()) return value
        }
        return null
    }

    private fun looksLikeSsid(raw: String): Boolean =
        raw.length in 1..32 &&
            raw.none { it.isWhitespace() } &&
            raw.all { it.isLetterOrDigit() || it in "._-" }
}
