// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.ble

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import com.zyfzsi.ninebotdash.core.ble.NinebotBLECredentials
import com.zyfzsi.ninebotdash.core.ble.NinebotBLEProtocolKind
import com.zyfzsi.ninebotdash.core.ble.NinebotCredentialStoreProtocol
import com.zyfzsi.ninebotdash.core.ble.NinebotPowerDecodingMode
import com.zyfzsi.ninebotdash.core.ble.NinebotRegisterSpec
import com.zyfzsi.ninebotdash.core.ble.NinebotVehicleProfile
import org.json.JSONObject
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Hardware-backed Android Keystore (`AES/GCM/NoPadding`) credential & profile store.
 *
 * Uses native `AndroidKeyStore` directly (zero deprecated `androidx.security:security-crypto` dependency).
 * Never prints or exposes raw `bleKeyHex` / plaintext credentials to logs.
 */
class AndroidKeystoreCredentialStore(
    context: Context,
    private val keyAlias: String = DEFAULT_KEY_ALIAS,
    private val prefsName: String = DEFAULT_PREFS_NAME
) : NinebotCredentialStoreProtocol {

    companion object {
        private const val KEYSTORE_PROVIDER = "AndroidKeyStore"
        private const val DEFAULT_KEY_ALIAS = "ninebotdash_ble_cred_aes_gcm_v1"
        private const val AMAP_KEY_ALIAS = "ninebotdash_amap_key_aes_gcm_v1"
        private const val DEFAULT_PREFS_NAME = "ninebotdash_secure_creds"
        private const val PREF_KEY_CREDS = "ble_v2_creds_enc_v1"
        private const val PREF_KEY_PAIRED_CREDS = "ble_paired_creds_enc_v1"
        private const val PREF_KEY_PROFILE = "ble_profile_json_v1"
        private const val PREF_KEY_AMAP = "amap_web_key_enc_v1"
        private const val GCM_IV_LEN = 12
        private const val GCM_TAG_BITS = 128
    }

    private val keyLock = Any()
    private val prefs = context.applicationContext.getSharedPreferences(prefsName, Context.MODE_PRIVATE)

    override fun loadCredentials(): NinebotBLECredentials? = loadEncryptedCredentials(PREF_KEY_CREDS)

    override fun saveCredentials(credentials: NinebotBLECredentials) {
        saveEncryptedCredentials(PREF_KEY_CREDS, credentials)
    }

    override fun deleteCredentials() {
        prefs.edit().remove(PREF_KEY_CREDS).apply()
    }

    override fun loadPairedCredentials(): NinebotBLECredentials? = loadEncryptedCredentials(PREF_KEY_PAIRED_CREDS)

    override fun savePairedCredentials(credentials: NinebotBLECredentials) {
        saveEncryptedCredentials(PREF_KEY_PAIRED_CREDS, credentials)
    }

    override fun deletePairedCredentials() {
        prefs.edit().remove(PREF_KEY_PAIRED_CREDS).apply()
    }

    private fun loadEncryptedCredentials(prefKey: String): NinebotBLECredentials? {
        val encoded = prefs.getString(prefKey, null) ?: return null
        return runCatching {
            val combined = Base64.decode(encoded, Base64.NO_WRAP)
            if (combined.size <= GCM_IV_LEN) return null
            val iv = combined.copyOfRange(0, GCM_IV_LEN)
            val ciphertext = combined.copyOfRange(GCM_IV_LEN, combined.size)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, getOrCreateKey(), GCMParameterSpec(GCM_TAG_BITS, iv))
            val plaintext = String(cipher.doFinal(ciphertext), Charsets.UTF_8)
            decodeCredentialsJson(plaintext)
        }.getOrNull()
    }

    private fun saveEncryptedCredentials(prefKey: String, credentials: NinebotBLECredentials) {
        val json = encodeCredentialsJson(credentials).toByteArray(Charsets.UTF_8)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey())
        val iv = cipher.iv
        val ciphertext = cipher.doFinal(json)
        val combined = ByteArray(iv.size + ciphertext.size)
        System.arraycopy(iv, 0, combined, 0, iv.size)
        System.arraycopy(ciphertext, 0, combined, iv.size, ciphertext.size)
        prefs.edit().putString(prefKey, Base64.encodeToString(combined, Base64.NO_WRAP)).apply()
    }

    override fun loadProfile(): NinebotVehicleProfile? {
        val raw = prefs.getString(PREF_KEY_PROFILE, null) ?: return null
        return runCatching { decodeProfileJson(raw) }.getOrNull()
    }

    override fun saveProfile(profile: NinebotVehicleProfile) {
        prefs.edit().putString(PREF_KEY_PROFILE, encodeProfileJson(profile)).apply()
    }

    fun loadAmapKey(): String? {
        val encoded = prefs.getString(PREF_KEY_AMAP, null) ?: return null
        val combined = runCatching { Base64.decode(encoded, Base64.NO_WRAP) }.getOrNull() ?: return null
        if (combined.size <= GCM_IV_LEN) return null
        val iv = combined.copyOfRange(0, GCM_IV_LEN)
        val ciphertext = combined.copyOfRange(GCM_IV_LEN, combined.size)
        // Prefer dedicated Amap alias; fall back to legacy shared alias for seamless migration.
        for (alias in listOf(AMAP_KEY_ALIAS, keyAlias)) {
            val decrypted = runCatching {
                val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                cipher.init(Cipher.DECRYPT_MODE, getOrCreateKey(alias), GCMParameterSpec(GCM_TAG_BITS, iv))
                String(cipher.doFinal(ciphertext), Charsets.UTF_8).trim().takeIf { it.isNotEmpty() }
            }.getOrNull()
            if (decrypted != null) return decrypted
        }
        return null
    }

    fun saveAmapKey(key: String): Boolean {
        val cleaned = key.trim()
        if (cleaned.isEmpty()) {
            return deleteAmapKey()
        }
        val plain = cleaned.toByteArray(Charsets.UTF_8)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey(AMAP_KEY_ALIAS))
        val iv = cipher.iv
        val ciphertext = cipher.doFinal(plain)
        val combined = ByteArray(iv.size + ciphertext.size)
        System.arraycopy(iv, 0, combined, 0, iv.size)
        System.arraycopy(ciphertext, 0, combined, iv.size, ciphertext.size)
        return prefs.edit().putString(PREF_KEY_AMAP, Base64.encodeToString(combined, Base64.NO_WRAP)).commit()
    }

    fun deleteAmapKey(): Boolean {
        return prefs.edit().remove(PREF_KEY_AMAP).commit()
    }

    private fun getOrCreateKey(alias: String = keyAlias): SecretKey = synchronized(keyLock) {
        val ks = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
        val existing = ks.getKey(alias, null) as? SecretKey
        if (existing != null) return existing

        val keyGen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE_PROVIDER)
        val spec = KeyGenParameterSpec.Builder(
            alias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        keyGen.init(spec)
        return keyGen.generateKey()
    }

    private fun encodeCredentialsJson(c: NinebotBLECredentials): String = JSONObject().apply {
        put("sn", c.sn)
        put("bleKeyHex", c.bleKeyHex)
        put("protocolKind", c.protocolKind.rawValue)
        c.preferredDeviceAddress?.let { put("preferredDeviceAddress", it) }
        c.preferredDeviceName?.let { put("preferredDeviceName", it) }
        c.advertisedSNLength?.takeIf { it in 1..64 }?.let { put("advertisedSNLength", it) }
        c.issuedAtEpochSec?.let { put("issuedAtEpochSec", it) }
        c.validityDurationRaw?.let { put("validityDurationRaw", it) }
        c.refreshWindowMinutes?.let { put("refreshWindowMinutes", it) }
    }.toString()

    private fun decodeCredentialsJson(json: String): NinebotBLECredentials {
        val o = JSONObject(json)
        val proto = NinebotBLEProtocolKind.fromRaw(o.optString("protocolKind"))
        val advSnLen = if (o.has("advertisedSNLength") && !o.isNull("advertisedSNLength")) {
            o.optInt("advertisedSNLength", 0).takeIf { it in 1..64 }
        } else {
            null
        }
        fun optDoubleOrNull(key: String): Double? =
            if (o.has(key) && !o.isNull(key)) o.optDouble(key).takeIf { !it.isNaN() } else null

        return NinebotBLECredentials(
            sn = o.getString("sn"),
            bleKeyHex = o.getString("bleKeyHex"),
            protocolKind = proto,
            preferredDeviceAddress = o.optString("preferredDeviceAddress").takeIf { it.isNotEmpty() },
            preferredDeviceName = o.optString("preferredDeviceName").takeIf { it.isNotEmpty() },
            advertisedSNLength = advSnLen,
            issuedAtEpochSec = optDoubleOrNull("issuedAtEpochSec"),
            validityDurationRaw = optDoubleOrNull("validityDurationRaw"),
            refreshWindowMinutes = optDoubleOrNull("refreshWindowMinutes")
        )
    }

    private fun encodeProfileJson(p: NinebotVehicleProfile): String {
        fun regJson(r: NinebotRegisterSpec) = JSONObject().apply {
            put("b", r.board)
            put("r", r.register)
            put("l", r.length)
            put("e", r.enabled)
        }
        return JSONObject().apply {
            put("preset", p.preset.rawValue)
            put("ble", p.bleBoard)
            put("dis", p.disBoard)
            put("vcu", p.vcuBoard)
            put("tft", p.tftBoard)
            put("speed", regJson(p.speedReg))
            put("power", regJson(p.powerReg))
            put("powerDecodingMode", p.powerDecodingMode.rawValue)
            put("battery", regJson(p.batteryReg))
            put("voltage", regJson(p.voltageReg))
            put("voltageScale", p.voltageScale)
            put("autoProbeVoltage", p.autoProbeVoltageRegister)
            put("estRange", regJson(p.estimatedRangeReg))
            put("remRange", regJson(p.remainingRangeReg))
            put("rangeMode", p.rangeMode.rawValue)
            put("tripMax", regJson(p.tripMaxSpeedReg))
            put("tripAvg", regJson(p.tripAvgSpeedReg))
            put("tripDist", regJson(p.tripDistanceReg))
            put("tripDur", regJson(p.tripDurationReg))
            put("tires", regJson(p.tirePressureReg))
            put("disStatus", regJson(p.disStatusReg))
            put("mainPower", regJson(p.mainPowerReg))
            put("nos", regJson(p.nosReg))
            put("gear", regJson(p.gearReg))
        }.toString()
    }

    private fun decodeProfileJson(json: String): NinebotVehicleProfile {
        val o = JSONObject(json)
        fun readReg(key: String, defBoard: Int, defReg: Int, defLen: Int = 2): NinebotRegisterSpec {
            val r = o.optJSONObject(key) ?: return NinebotRegisterSpec(defBoard, defReg, defLen)
            return NinebotRegisterSpec(
                board = r.optInt("b", defBoard),
                register = r.optInt("r", defReg),
                length = r.optInt("l", defLen),
                enabled = r.optBoolean("e", true)
            )
        }
        val ble = o.optInt("ble", 0x04)
        val dis = o.optInt("dis", 0x01)
        val vcu = o.optInt("vcu", 0x09)
        return NinebotVehicleProfile(
            preset = NinebotVehicleProfile.Preset.fromRaw(o.optString("preset")),
            bleBoard = ble,
            disBoard = dis,
            vcuBoard = vcu,
            tftBoard = o.optInt("tft", 0x23),
            speedReg = readReg("speed", dis, 0x26),
            powerReg = readReg("power", dis, 0xBD),
            powerDecodingMode = NinebotPowerDecodingMode.fromRaw(o.optString("powerDecodingMode")),
            batteryReg = readReg("battery", dis, 0xB5),
            voltageReg = readReg("voltage", dis, 0x33),
            voltageScale = o.optDouble("voltageScale", 0.01).takeIf { it > 0.0 } ?: 0.01,
            autoProbeVoltageRegister = o.optBoolean("autoProbeVoltage", true),
            estimatedRangeReg = readReg("estRange", dis, 0xAF),
            remainingRangeReg = readReg("remRange", dis, 0x25),
            rangeMode = com.zyfzsi.ninebotdash.core.telemetry.NinebotRangeMode.fromRaw(o.optString("rangeMode")),
            tripMaxSpeedReg = readReg("tripMax", dis, 0x24),
            tripAvgSpeedReg = readReg("tripAvg", dis, 0x27),
            tripDistanceReg = readReg("tripDist", dis, 0xB9),
            tripDurationReg = readReg("tripDur", dis, 0xBA),
            tirePressureReg = readReg("tires", ble, 0x8A, com.zyfzsi.ninebotdash.core.telemetry.TirePressureReading.PAYLOAD_LENGTH),
            disStatusReg = readReg("disStatus", dis, 0xB2),
            mainPowerReg = readReg("mainPower", vcu, 0x03),
            nosReg = readReg("nos", dis, 0x5E),
            gearReg = readReg("gear", dis, 0x09)
        )
    }
}
