// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.ble

import java.util.Locale

enum class NinebotBLEProtocolKind(
    val rawValue: String,
    val displayName: String,
    val shortLogTag: String,
    val isImplemented: Boolean
) {
    V2_AUTH("v2_5b5d", "标准模式（默认）", "0x5B/0x5D", true),
    SHORT_FRAME_AUTH("v2_short", "兼容离线模式", "0x60/0x05", true);

    companion object {
        fun fromRaw(raw: String?): NinebotBLEProtocolKind =
            entries.firstOrNull { it.rawValue == raw } ?: V2_AUTH
    }
}

/** Verified ScreenCastType payloads for Ninebot TFT `0x23:0x71` (`index = 0x00`). */
enum class NinebotTFTProjectionMode(
    val rawValue: String,
    val payloadByte: Int,
    val displayName: String,
    val shortName: String
) {
    SIMPLE_NAVI("simple_navi", 0x01, "标准投屏模式（推荐默认）", "标准模式"),
    MAP_NAVI("map_navi", 0x02, "兼容导航模式（备用）", "兼容模式");

    companion object {
        fun fromRaw(raw: String?): NinebotTFTProjectionMode =
            entries.firstOrNull { it.rawValue == raw } ?: SIMPLE_NAVI
    }
}

/** Closed whitelist of TFT screen projection frames (`dst = 0x23, cmd = 0x71` only). */
sealed class NinebotTFTProjectionCommand {
    data class Start(val mode: NinebotTFTProjectionMode) : NinebotTFTProjectionCommand()
    data object Stop : NinebotTFTProjectionCommand()
    data object KeepaliveReply : NinebotTFTProjectionCommand()
    data object ExitAck : NinebotTFTProjectionCommand()

    val indexByte: Int
        get() = when (this) {
            is Start, Stop -> 0x00
            KeepaliveReply -> 0x30
            ExitAck -> 0xFF
        }

    val payloadBytes: ByteArray
        get() = when (this) {
            is Start -> byteArrayOf(mode.payloadByte.toByte())
            Stop -> byteArrayOf(0x00)
            KeepaliveReply -> byteArrayOf(0x01)
            ExitAck -> ByteArray(0)
        }

    val expectsAck: Boolean
        get() = when (this) {
            is Start, Stop -> true
            KeepaliveReply, ExitAck -> false
        }

    val logDescription: String
        get() = when (this) {
            is Start -> String.format(Locale.US, "开屏(%s, idx=0x00 data=%02X)", mode.shortName, mode.payloadByte)
            Stop -> "优雅退屏(idx=0x00 data=00)"
            KeepaliveReply -> "探活应答(idx=0x30 data=01)"
            ExitAck -> "退屏确认ACK(idx=0xFF data=<空>)"
        }
}

/** Live state of the optional experimental BLE TFT projection trigger (`0x23:0x71`). */
sealed class NinebotTFTProjectionState {
    data object Idle : NinebotTFTProjectionState()
    data class Starting(val mode: NinebotTFTProjectionMode, val attempt: Int, val maxAttempts: Int) : NinebotTFTProjectionState()
    data class Active(val mode: NinebotTFTProjectionMode, val keepaliveReplies: Int) : NinebotTFTProjectionState()
    data object Stopping : NinebotTFTProjectionState()
    data object DashboardExited : NinebotTFTProjectionState()
    data class NoAckFallback(val message: String) : NinebotTFTProjectionState()

    val isActiveOrStarting: Boolean
        get() = this is Starting || this is Active

    val statusText: String
        get() = when (this) {
            Idle -> "待命"
            is Starting -> "正在唤醒仪表投屏（第 $attempt/$maxAttempts 次）…"
            is Active -> if (keepaliveReplies > 0) {
                "仪表已开屏（运行中）"
            } else {
                "仪表已开屏"
            }
            Stopping -> "正在退出仪表投屏…"
            DashboardExited -> "仪表已主动退出投屏"
            is NoAckFallback -> message
        }
}

data class NinebotTFTProjectionStats(
    val startAttempts: Long = 0L,
    val acksReceived: Long = 0L,
    val keepaliveInquiriesReceived: Long = 0L,
    val keepaliveRepliesSent: Long = 0L,
    val dashboardExitsReceived: Long = 0L,
    val exitAcksSent: Long = 0L,
    val lastEventSummary: String? = null
)

/**
 * Compile-time closed whitelist of Ninebot 5-inch / 7-inch TFT projection overlay font appearances
 * (`dst = 0x23, cmd = 0x06 writeNR, idx = 0xF7`, official `setDashNaviTheme`).
 * Payload is 16-bit LE mask (`0x0001`) + 16-bit LE value (`0x0001` night/white text, `0x0000` day/black text).
 */
enum class NinebotTFTNaviThemeAppearance(
    val rawValue: String,
    val displayName: String,
    val logDescription: String
) {
    NIGHT_WHITE("night_white", "夜间白字", "夜间白字(idx=0xF7 data=01 00 01 00)"),
    DAY_BLACK("day_black", "白天黑字", "白天黑字(idx=0xF7 data=01 00 00 00)");

    val payloadBytes: ByteArray
        get() = when (this) {
            NIGHT_WHITE -> byteArrayOf(0x01, 0x00, 0x01, 0x00)
            DAY_BLACK -> byteArrayOf(0x01, 0x00, 0x00, 0x00)
        }

    companion object {
        fun matching(isLightTheme: Boolean): NinebotTFTNaviThemeAppearance =
            if (isLightTheme) DAY_BLACK else NIGHT_WHITE

        fun fromRaw(raw: String?): NinebotTFTNaviThemeAppearance? =
            entries.firstOrNull { it.rawValue == raw }
    }
}

/** User-facing preference for Ninebot 5-inch / 7-inch TFT overlay font color control (default OFF -> 100% read-only BLE). */
enum class NinebotTFTNaviThemeMode(
    val rawValue: String,
    val displayName: String,
    val shortName: String
) {
    OFF("off", "不控制（默认）", "不控制"),
    FOLLOW_THEME("follow_theme", "跟随当前主题自动切换（推荐）", "跟随主题"),
    NIGHT_WHITE("night_white", "固定夜间白字", "白字"),
    DAY_BLACK("day_black", "固定白天黑字", "黑字");

    val isEnabled: Boolean
        get() = this != OFF

    fun resolvedAppearance(isLightTheme: Boolean): NinebotTFTNaviThemeAppearance? = when (this) {
        OFF -> null
        FOLLOW_THEME -> NinebotTFTNaviThemeAppearance.matching(isLightTheme)
        NIGHT_WHITE -> NinebotTFTNaviThemeAppearance.NIGHT_WHITE
        DAY_BLACK -> NinebotTFTNaviThemeAppearance.DAY_BLACK
    }

    companion object {
        fun fromRaw(raw: String?): NinebotTFTNaviThemeMode =
            entries.firstOrNull { it.rawValue == raw } ?: OFF
    }
}

data class NinebotTFTNaviThemeStats(
    val sentCount: Long = 0L,
    val lastSentAppearance: NinebotTFTNaviThemeAppearance? = null,
    val lastEventSummary: String? = null
)

/**
 * Cross-platform boot settle guard preventing premature auto-cast / BLE `0x23` TFT wake commands
 * while a Ninebot dashboard SoC is still booting after unlock/power-on (which can crash/reboot the TFT).
 */
class NinebotVehicleBootGuard(
    settleDelaySec: Double = DEFAULT_SETTLE_DELAY_SEC
) {
    companion object {
        /** Default settle delay (seconds) after vehicle boot / dashboard link wake before auto-launching projection. */
        const val DEFAULT_SETTLE_DELAY_SEC: Double = 3.0
    }

    sealed class PowerTransition {
        data object Unchanged : PowerTransition()
        data object InitialPowerOn : PowerTransition()
        data object PoweredOff : PowerTransition()
        data class Booted(val readyAt: Double) : PowerTransition()
    }

    val settleDelaySec: Double = settleDelaySec.coerceAtLeast(0.0)
    var lastObservedPowerOn: Boolean? = null
        private set
    var activeLinkSessionKey: String? = null
        private set
    var bootReadyAtUptime: Double = Double.NEGATIVE_INFINITY
        private set

    /**
     * Feeds observed vehicle power state (`DIS 0x01:0xB2` bit 1 == 0 or `VCU 0x09:0x03 != 0`).
     * Only a confirmed `false -> true` boot transition arms a fresh settle window.
     */
    fun observeVehiclePowerState(isOn: Boolean, now: Double): PowerTransition {
        val prev = lastObservedPowerOn
        lastObservedPowerOn = isOn
        if (!isOn) {
            return PowerTransition.PoweredOff
        }
        if (prev == false) {
            if (settleDelaySec > 0.0) {
                bootReadyAtUptime = maxOf(bootReadyAtUptime, now + settleDelaySec)
            }
            return PowerTransition.Booted(bootReadyAtUptime)
        }
        if (prev == null) {
            return PowerTransition.InitialPowerOn
        }
        return PowerTransition.Unchanged
    }

    /**
     * Feeds the currently detected dashboard Wi-Fi / P2P link session key.
     * When a brand-new link appears ([armSettleIfNew] == true), arms the settle window once
     * without re-arming on periodic checks of the same active link.
     */
    fun observeDashboardLink(
        sessionKey: String?,
        now: Double,
        armSettleIfNew: Boolean = true
    ): Boolean {
        val normalized = sessionKey?.takeIf { it.isNotEmpty() }
        if (normalized == null) {
            activeLinkSessionKey = null
            return false
        }
        if (activeLinkSessionKey != normalized) {
            activeLinkSessionKey = normalized
            if (armSettleIfNew && settleDelaySec > 0.0) {
                bootReadyAtUptime = maxOf(bootReadyAtUptime, now + settleDelaySec)
            }
            return true
        }
        return false
    }

    /** Explicitly arms or extends the boot settle window (e.g. 5013 idle probe `false -> true` recovery). */
    fun armBootSettle(now: Double, delayOverrideSec: Double? = null) {
        val delay = (delayOverrideSec ?: settleDelaySec).coerceAtLeast(0.0)
        if (delay <= 0.0) return
        bootReadyAtUptime = maxOf(bootReadyAtUptime, now + delay)
    }

    /** Seconds remaining until the dashboard is considered settled (`0.0` when ready). */
    fun remainingDelay(now: Double): Double {
        if (!bootReadyAtUptime.isFinite() || now >= bootReadyAtUptime) return 0.0
        return bootReadyAtUptime - now
    }

    /** True when BLE has explicitly confirmed the vehicle is currently powered off / locked. */
    val isConfirmedPoweredOff: Boolean
        get() = lastObservedPowerOn == false

    /** Clears remembered power state (call only on explicit disconnect or vehicle SN change). */
    fun resetPowerMemory() {
        lastObservedPowerOn = null
    }

    /** Resets all remembered power, link, and boot settle state. */
    fun resetAll() {
        lastObservedPowerOn = null
        activeLinkSessionKey = null
        bootReadyAtUptime = Double.NEGATIVE_INFINITY
    }
}

data class NinebotRegisterResponse(
    val sourceBoard: Int,
    val destinationBoard: Int,
    val command: Int,
    val register: Int,
    val payload: ByteArray,
    val counter: Long
)

/** Strictly read-only BLE protocol abstraction (`cmd = 0x01` + whitelisted `0x23:0x71` / `0x23:0x06`). */
interface NinebotReadOnlySessionProtocol {
    val kind: NinebotBLEProtocolKind
    val isAuthenticated: Boolean
    val usesEncryptedFramingDuringHandshake: Boolean
        get() = true
    val lastAuthDiagnosticSummary: String?
        get() = null

    fun reset()
    fun makePreCommChallenge(bleBoard: Int): ByteArray
    fun handlePreCommResponse(frame: ByteArray, bleBoard: Int): ByteArray
    fun handleAuthResponse(frame: ByteArray, bleBoard: Int): NinebotV2HandshakeInfo
    fun makeShortHandshakeChallenge(bleBoard: Int): ByteArray {
        throw NinebotV2CryptoException.InvalidFrameHeader()
    }
    fun handleShortHandshakeResponse(frame: ByteArray): NinebotShortHandshakeInfo {
        throw NinebotV2CryptoException.InvalidFrameHeader()
    }
    fun makeReadRegisterFrame(board: Int, register: Int, readLength: Int): NinebotV2SessionCipher.EncryptedFrame
    fun makeTFTProjectionFrame(tftBoard: Int, command: NinebotTFTProjectionCommand): NinebotV2SessionCipher.EncryptedFrame
    fun makeTFTNaviThemeFrame(tftBoard: Int, appearance: NinebotTFTNaviThemeAppearance): NinebotV2SessionCipher.EncryptedFrame
    fun parseEncryptedResponse(frame: ByteArray): NinebotRegisterResponse
}

/** Concrete short-frame (`0x60/0x05 -> 0x60/0x06 -> 5A A5` SN-bound session) strictly read-only implementation. */
class NinebotShortFrameReadOnlySession(
    private val snData: ByteArray,
    private val keyData: ByteArray,
    private val nonceProvider: () -> ByteArray = { NinebotShortFrameHandshake.randomNonce8() },
    private val unixSecProvider: () -> Long = { System.currentTimeMillis() / 1000L }
) : NinebotReadOnlySessionProtocol {
    override val kind: NinebotBLEProtocolKind = NinebotBLEProtocolKind.SHORT_FRAME_AUTH
    override val usesEncryptedFramingDuringHandshake: Boolean = false
    override var isAuthenticated: Boolean = false
        private set
    override var lastAuthDiagnosticSummary: String? = null
        private set

    private var pendingNonce8: ByteArray? = null
    private var cipher: NinebotSNModeSessionCipher? = null

    init {
        if (snData.isEmpty()) throw NinebotV2CryptoException.InvalidSNLength(0)
        if (keyData.size != 16) throw NinebotV2CryptoException.InvalidKeyLength(keyData.size)
    }

    override fun reset() {
        isAuthenticated = false
        lastAuthDiagnosticSummary = null
        pendingNonce8 = null
        cipher = null
    }

    override fun makePreCommChallenge(bleBoard: Int): ByteArray = throw NinebotV2CryptoException.InvalidFrameHeader()
    override fun handlePreCommResponse(frame: ByteArray, bleBoard: Int): ByteArray = throw NinebotV2CryptoException.InvalidFrameHeader()
    override fun handleAuthResponse(frame: ByteArray, bleBoard: Int): NinebotV2HandshakeInfo = throw NinebotV2CryptoException.InvalidFrameHeader()

    override fun makeShortHandshakeChallenge(bleBoard: Int): ByteArray {
        reset()
        val built = NinebotShortFrameHandshake.buildChallenge(
            key = keyData,
            unixSec = unixSecProvider(),
            nonce8 = nonceProvider(),
            bleBoard = bleBoard
        )
        pendingNonce8 = built.nonce8
        return built.frame
    }

    override fun handleShortHandshakeResponse(frame: ByteArray): NinebotShortHandshakeInfo {
        val nonce8 = pendingNonce8 ?: run {
            lastAuthDiagnosticSummary = null
            throw NinebotV2CryptoException.InvalidFrameHeader()
        }
        return try {
            val info = NinebotShortFrameHandshake.verifyResponse(
                frame = frame,
                sn = snData,
                key = keyData,
                nonce8 = nonce8
            )
            lastAuthDiagnosticSummary = info.diagnosticSummary
            cipher = NinebotSNModeSessionCipher(sn = snData, key = keyData)
            isAuthenticated = true
            info
        } catch (e: Exception) {
            lastAuthDiagnosticSummary = NinebotShortFrameHandshake.inspectDiagnostics(
                frame = frame,
                sn = snData,
                key = keyData,
                nonce8 = nonce8
            )
            throw e
        }
    }

    override fun makeReadRegisterFrame(board: Int, register: Int, readLength: Int): NinebotV2SessionCipher.EncryptedFrame {
        val c = cipher
        if (!isAuthenticated || c == null) throw NinebotV2CryptoException.NotAuthenticated()
        val enc = c.encryptRead(board = board, register = register, readLength = readLength)
        return NinebotV2SessionCipher.EncryptedFrame(enc.wire, enc.counter.toLong() and 0xFFFFL)
    }

    override fun makeTFTProjectionFrame(tftBoard: Int, command: NinebotTFTProjectionCommand): NinebotV2SessionCipher.EncryptedFrame {
        val c = cipher
        if (!isAuthenticated || c == null) throw NinebotV2CryptoException.NotAuthenticated()
        val enc = c.encryptTFTProjectionCommand(tftBoard = tftBoard, command = command)
        return NinebotV2SessionCipher.EncryptedFrame(enc.wire, enc.counter.toLong() and 0xFFFFL)
    }

    override fun makeTFTNaviThemeFrame(tftBoard: Int, appearance: NinebotTFTNaviThemeAppearance): NinebotV2SessionCipher.EncryptedFrame {
        val c = cipher
        if (!isAuthenticated || c == null) throw NinebotV2CryptoException.NotAuthenticated()
        val enc = c.encryptTFTNaviThemeCommand(tftBoard = tftBoard, appearance = appearance)
        return NinebotV2SessionCipher.EncryptedFrame(enc.wire, enc.counter.toLong() and 0xFFFFL)
    }

    override fun parseEncryptedResponse(frame: ByteArray): NinebotRegisterResponse {
        val c = cipher
        if (!isAuthenticated || c == null) throw NinebotV2CryptoException.NotAuthenticated()
        val decrypted = c.decryptFrame(frame)
        val bytes = decrypted.plain
        if (bytes.size < 7) throw NinebotV2CryptoException.FrameTooShort(bytes.size)
        val payloadLen = bytes[2].toInt() and 0xFF
        if (7 + payloadLen > bytes.size) throw NinebotV2CryptoException.FrameTooShort(bytes.size)
        return NinebotRegisterResponse(
            sourceBoard = bytes[3].toInt() and 0xFF,
            destinationBoard = bytes[4].toInt() and 0xFF,
            command = bytes[5].toInt() and 0xFF,
            register = bytes[6].toInt() and 0xFF,
            payload = bytes.copyOfRange(7, 7 + payloadLen),
            counter = decrypted.counter.toLong() and 0xFFFFL
        )
    }
}

/** Concrete V2 (`0x5B PRE_COMM -> 0x5D AUTH -> 5A A5`) strictly read-only session implementation. */
class NinebotV2ReadOnlySession(
    bleName: String,
    sn: String,
    private val bleKeyData: ByteArray,
    advertisedSNLength: Int? = null
) : NinebotReadOnlySessionProtocol {
    override val kind: NinebotBLEProtocolKind = NinebotBLEProtocolKind.V2_AUTH
    override var isAuthenticated: Boolean = false
        private set
    override var lastAuthDiagnosticSummary: String? = null
        private set

    private val bleName: String = bleName.trim()
    private val fallbackSN: String = sn.trim().uppercase(Locale.US)
    private val advertisedSNLength: Int? = advertisedSNLength?.takeIf { it in 1..64 }
    private val cipher = NinebotV2SessionCipher()

    private var pendingPreCommIndex: Int = 0
    private var pendingVehicleSN: ByteArray? = null
    private var preCommCompleted: Boolean = false

    init {
        if (this.bleName.isEmpty() || this.fallbackSN.isEmpty()) {
            throw NinebotV2CryptoException.InvalidSNLength(0)
        }
        if (bleKeyData.size != 16 && bleKeyData.size != 32) {
            throw NinebotV2CryptoException.InvalidKeyLength(bleKeyData.size)
        }
    }

    override fun reset() {
        isAuthenticated = false
        lastAuthDiagnosticSummary = null
        pendingPreCommIndex = 0
        pendingVehicleSN = null
        preCommCompleted = false
        cipher.reset()
    }

    override fun makePreCommChallenge(bleBoard: Int): ByteArray {
        reset()
        cipher.configurePreComm(bleName)
        return cipher.encryptPreComm(bleBoard).wire
    }

    override fun handlePreCommResponse(frame: ByteArray, bleBoard: Int): ByteArray {
        val decrypted = cipher.decryptFrame(frame)
        val bytes = decrypted.plain
        val expectedBoard = bleBoard and 0xFF
        if (bytes.size < 7 ||
            (bytes[3].toInt() and 0xFF) != expectedBoard ||
            (bytes[4].toInt() and 0xFF) != 0x3E ||
            (bytes[5].toInt() and 0xFF) != 0x5B
        ) {
            lastAuthDiagnosticSummary = "precomm_invalid_frame len=${bytes.size}"
            throw NinebotV2CryptoException.InvalidFrameHeader()
        }
        val payloadLen = bytes[2].toInt() and 0xFF
        if (7 + payloadLen != bytes.size) {
            lastAuthDiagnosticSummary = "precomm_len_mismatch len=${bytes.size} declared=$payloadLen"
            throw NinebotV2CryptoException.InvalidFrameHeader()
        }
        val idx = bytes[6].toInt() and 0xFF
        val payload = bytes.copyOfRange(7, 7 + payloadLen)
        val snLen = payload.size - 16
        lastAuthDiagnosticSummary = String.format(
            Locale.US,
            "0x5B src=0x%02X idx=%d payload=%dB snLen=%d paired=%s",
            bytes[3].toInt() and 0xFF, idx, payload.size, snLen, if (idx != 0) "yes" else "no"
        )
        if (payload.size <= 16 || payload.size > 80) {
            throw NinebotV2CryptoException.InvalidPreCommPayload(payload.size)
        }
        if (idx == 0) {
            throw NinebotV2CryptoException.VehicleNotPaired()
        }

        val authParam = payload.copyOfRange(0, 16)
        val remainingSN = payload.size - 16
        val effectiveSNLen = if (advertisedSNLength != null && advertisedSNLength in 1..64 && remainingSN >= advertisedSNLength) {
            advertisedSNLength
        } else {
            remainingSN
        }
        val vehicleSN = payload.copyOfRange(16, 16 + effectiveSNLen)
        pendingPreCommIndex = idx
        pendingVehicleSN = vehicleSN
        preCommCompleted = true

        cipher.activateAuthSession(bleKeyData, authParam)
        return cipher.encryptAuth(bleBoard, vehicleSN).wire
    }

    override fun handleAuthResponse(frame: ByteArray, bleBoard: Int): NinebotV2HandshakeInfo {
        val vehicleSN = pendingVehicleSN
        if (!preCommCompleted || vehicleSN == null) {
            throw NinebotV2CryptoException.InvalidFrameHeader()
        }
        val decrypted = cipher.decryptFrame(frame)
        val bytes = decrypted.plain
        val expectedBoard = bleBoard and 0xFF
        if (bytes.size < 7 ||
            (bytes[3].toInt() and 0xFF) != expectedBoard ||
            (bytes[4].toInt() and 0xFF) != 0x3E ||
            (bytes[5].toInt() and 0xFF) != 0x5D
        ) {
            lastAuthDiagnosticSummary = "auth_invalid_frame len=${bytes.size} serial=${decrypted.counter}"
            throw NinebotV2CryptoException.InvalidFrameHeader()
        }
        val authIdx = bytes[6].toInt() and 0xFF
        val summary = String.format(
            Locale.US,
            "0x5D src=0x%02X idx=%d serial=%d preCommIdx=%d",
            bytes[3].toInt() and 0xFF, authIdx, decrypted.counter, pendingPreCommIndex
        )
        lastAuthDiagnosticSummary = summary
        if (authIdx != 1) {
            throw NinebotV2CryptoException.AuthRejected(authIdx)
        }
        isAuthenticated = true
        val decodedSN = printableASCII(vehicleSN) ?: fallbackSN
        return NinebotV2HandshakeInfo(
            sn = decodedSN,
            preCommIndex = pendingPreCommIndex,
            authIndex = authIdx,
            diagnosticSummary = summary
        )
    }

    override fun makeReadRegisterFrame(board: Int, register: Int, readLength: Int): NinebotV2SessionCipher.EncryptedFrame {
        if (!isAuthenticated) throw NinebotV2CryptoException.NotAuthenticated()
        return cipher.encryptRead(board = board, register = register, readLength = readLength)
    }

    override fun makeTFTProjectionFrame(tftBoard: Int, command: NinebotTFTProjectionCommand): NinebotV2SessionCipher.EncryptedFrame {
        if (!isAuthenticated) throw NinebotV2CryptoException.NotAuthenticated()
        return cipher.encryptTFTProjectionCommand(tftBoard = tftBoard, command = command)
    }

    override fun makeTFTNaviThemeFrame(tftBoard: Int, appearance: NinebotTFTNaviThemeAppearance): NinebotV2SessionCipher.EncryptedFrame {
        if (!isAuthenticated) throw NinebotV2CryptoException.NotAuthenticated()
        return cipher.encryptTFTNaviThemeCommand(tftBoard = tftBoard, appearance = appearance)
    }

    override fun parseEncryptedResponse(frame: ByteArray): NinebotRegisterResponse {
        if (!isAuthenticated) throw NinebotV2CryptoException.NotAuthenticated()
        val decrypted = cipher.decryptFrame(frame)
        val bytes = decrypted.plain
        if (bytes.size < 7) throw NinebotV2CryptoException.FrameTooShort(bytes.size)
        val payloadLen = bytes[2].toInt() and 0xFF
        if (7 + payloadLen > bytes.size) throw NinebotV2CryptoException.FrameTooShort(bytes.size)
        return NinebotRegisterResponse(
            sourceBoard = bytes[3].toInt() and 0xFF,
            destinationBoard = bytes[4].toInt() and 0xFF,
            command = bytes[5].toInt() and 0xFF,
            register = bytes[6].toInt() and 0xFF,
            payload = bytes.copyOfRange(7, 7 + payloadLen),
            counter = decrypted.counter
        )
    }

    private fun printableASCII(data: ByteArray): String? {
        if (data.isEmpty() || data.size > 64) return null
        for (b in data) {
            val v = b.toInt() and 0xFF
            if (v < 0x20 || v > 0x7E) return null
        }
        return String(data, Charsets.US_ASCII)
    }
}

/**
 * Reassembles fragmented or coalesced `5A A5` frames from BLE NUS notification chunks.
 * Supports both short-frame handshake responses (`isEncryptedMode == false`, `LEN + 9` bytes)
 * and encrypted session frames (`isEncryptedMode == true`, `LEN + 13` bytes, `LEN <= 242`).
 */
class NinebotFrameAccumulator(
    private val maxBufferBytes: Int = 2048,
    var isEncryptedMode: Boolean = true
) {
    private var buffer = ByteArray(0)

    fun reset(isEncryptedMode: Boolean = true) {
        this.isEncryptedMode = isEncryptedMode
        buffer = ByteArray(0)
    }

    fun append(chunk: ByteArray) {
        if (chunk.isEmpty()) return
        val combined = ByteArray(buffer.size + chunk.size)
        System.arraycopy(buffer, 0, combined, 0, buffer.size)
        System.arraycopy(chunk, 0, combined, buffer.size, chunk.size)
        buffer = if (combined.size > maxBufferBytes) {
            combined.copyOfRange(combined.size - maxBufferBytes, combined.size)
        } else {
            combined
        }
    }

    fun extractNextFrame(): ByteArray? {
        while (buffer.size >= 3) {
            val syncIndex = findSyncHeader(buffer)
            if (syncIndex < 0) {
                buffer = if (buffer.isNotEmpty() && (buffer.last().toInt() and 0xFF) == 0x5A) {
                    byteArrayOf(0x5A)
                } else {
                    ByteArray(0)
                }
                return null
            }
            if (syncIndex > 0) {
                buffer = buffer.copyOfRange(syncIndex, buffer.size)
            }
            if (buffer.size < 3) return null
            val lenByte = buffer[2].toInt() and 0xFF
            if (isEncryptedMode && lenByte > NinebotV2SessionCipher.MAX_PAYLOAD_LENGTH) {
                buffer = buffer.copyOfRange(1, buffer.size)
                continue
            }
            val totalLength = lenByte + if (isEncryptedMode) 13 else 9
            if (buffer.size < totalLength) return null
            val frame = buffer.copyOfRange(0, totalLength)
            buffer = buffer.copyOfRange(totalLength, buffer.size)
            return frame
        }
        return null
    }

    fun feed(chunk: ByteArray): List<ByteArray> {
        append(chunk)
        val frames = ArrayList<ByteArray>()
        while (true) {
            val f = extractNextFrame() ?: break
            frames.add(f)
        }
        return frames
    }

    private fun findSyncHeader(data: ByteArray): Int {
        if (data.size < 2) return -1
        for (i in 0 until data.size - 1) {
            if ((data[i].toInt() and 0xFF) == 0x5A && (data[i + 1].toInt() and 0xFF) == 0xA5) {
                return i
            }
        }
        return -1
    }
}
