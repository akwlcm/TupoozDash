// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.ble

import java.security.SecureRandom
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import kotlin.math.ceil
import kotlin.math.max

/** Target descriptor for an explicit, owner-confirmed Ninebot BLE one-click pairing session. */
data class NinebotBLEPairingTarget(
    val deviceID: String?,
    val bleName: String,
    val fallbackSN: String? = null,
    val bleBoard: Int = 0x04,
    val advertisedSNLength: Int? = null
) {
    val normalizedDeviceID: String? get() = deviceID?.trim()?.takeIf { it.isNotEmpty() }
    val trimmedBleName: String get() = bleName.trim()
    val normalizedFallbackSN: String? get() = fallbackSN?.trim()?.uppercase(Locale.US)?.takeIf { it.isNotEmpty() }
    val validAdvertisedSNLength: Int? get() = advertisedSNLength?.takeIf { it in 1..64 }
    val displayName: String get() = trimmedBleName.ifEmpty { normalizedFallbackSN ?: "九号车辆" }
}

/** User-facing live state for Ninebot one-click BLE pairing (zero protocol jargon in UI text). */
sealed class NinebotBLEPairingState {
    data object Idle : NinebotBLEPairingState()
    data class Connecting(val vehicleName: String) : NinebotBLEPairingState()
    data class Handshaking(val vehicleName: String) : NinebotBLEPairingState()
    data class WaitingVehicleReady(val vehicleName: String, val message: String) : NinebotBLEPairingState()
    data class ReadyForButtonPress(val vehicleName: String, val remainingSeconds: Int) : NinebotBLEPairingState()
    data class Verifying(val vehicleName: String) : NinebotBLEPairingState()
    data class Reconnecting(
        val vehicleName: String,
        val attempt: Int,
        val maxAttempts: Int,
        val message: String
    ) : NinebotBLEPairingState()
    data class Succeeded(val credentials: NinebotBLECredentials) : NinebotBLEPairingState()
    data class Failed(val message: String) : NinebotBLEPairingState()

    val isActive: Boolean
        get() = when (this) {
            is Connecting, is Handshaking, is WaitingVehicleReady,
            is ReadyForButtonPress, is Verifying, is Reconnecting -> true
            is Idle, is Succeeded, is Failed -> false
        }

    val isReadyForButtonPress: Boolean
        get() = this is ReadyForButtonPress

    val statusText: String
        get() = when (this) {
            Idle -> "未在配对"
            is Connecting -> "正在连接 $vehicleName…"
            is Handshaking -> "蓝牙已连接，正在与车辆握手准备配对…"
            is WaitingVehicleReady -> message
            is ReadyForButtonPress -> "车机已就绪！请立即短按一下车上的 P 键确认配对（剩余 ${max(1, remainingSeconds)} 秒）"
            is Verifying -> "已收到按 P 键确认，正在完成最终验证…"
            is Reconnecting -> "$message（第 $attempt/$maxAttempts 次重试）"
            is Succeeded -> "配对完成（${credentials.normalizedSN}），本机安全凭证已加密保存"
            is Failed -> message
        }
}

/**
 * Explicit, owner-confirmed Ninebot BLE one-click pairing client (`0x5B -> 0x5C -> P button -> 0x5D`).
 * Exact 1:1 port of iOS `NinebotBLEPairingClient.swift`.
 */
class NinebotBLEPairingClient(
    private val transport: BLETransport,
    private val timing: TimingConfig = TimingConfig.STANDARD,
    private val keyGenerator: () -> ByteArray = ::generateRandomKey32,
    private val clockSec: () -> Double = { System.nanoTime() / 1_000_000_000.0 }
) {
    data class TimingConfig(
        val connectTimeoutSec: Double = 15.0,
        val preCommRetrySec: Double = 2.0,
        val maxPreCommAttempts: Int = 3,
        val pairingProbeIntervalSec: Double = 1.5,
        val maxPreReadyProbes: Int = 8,
        val buttonConfirmTimeoutSec: Double = 60.0,
        val authRetrySec: Double = 2.0,
        val maxAuthAttempts: Int = 3,
        val reconnectDelaySec: Double = 1.5,
        val maxRecoveryAttempts: Int = 2,
        val maxPostAckVerifyRecoveries: Int = 1
    ) {
        companion object {
            val STANDARD = TimingConfig()
        }
    }

    private enum class Phase {
        IDLE,
        CONNECTING,
        AWAITING_PRE_COMM,
        PAIRING_WAITING_READY,
        PAIRING_READY_FOR_BUTTON,
        VERIFYING_AUTH,
        RECONNECTING
    }

    companion object {
        fun generateRandomKey32(): ByteArray = ByteArray(32).also { SecureRandom().nextBytes(it) }
    }

    private val executor = Executors.newSingleThreadScheduledExecutor { r ->
        Thread(r, "NinebotDash-BLE-Pairing").apply { isDaemon = true }
    }
    private val stateLock = Any()

    private val framer = NinebotFrameAccumulator()
    private val cipher = NinebotV2SessionCipher()

    private var _state: NinebotBLEPairingState = NinebotBLEPairingState.Idle
    private var phase: Phase = Phase.IDLE
    private var generation: Long = 0L
    private var requestedGeneration: Long = 0L
    private var activeTarget: NinebotBLEPairingTarget? = null
    private var resolvedDeviceID: String? = null
    private var candidateKey: ByteArray? = null
    private var writeAcknowledged = false
    private var authParam: ByteArray? = null
    private var vehicleSNBytes: ByteArray? = null
    private var resolvedSNLen: Int? = null

    private var preCommAttempts = 0
    private var preReadyProbeCount = 0
    private var authAttempts = 0
    private var authMacErrors = 0
    private var recoveryCount = 0
    private var postAckVerifyRecoveryCount = 0
    private var buttonDeadlineSec = 0.0
    private var expectingIntentionalDisconnect = false

    private var stepFuture: ScheduledFuture<*>? = null
    private var countdownFuture: ScheduledFuture<*>? = null
    private var reconnectFuture: ScheduledFuture<*>? = null

    val state: NinebotBLEPairingState get() = synchronized(stateLock) { _state }

    var connectedDeviceIDProvider: (() -> String?)? = null
    var onStateChanged: ((NinebotBLEPairingState) -> Unit)? = null
    var onReadyForButtonPress: (() -> Unit)? = null
    var onPairingSucceeded: ((NinebotBLECredentials) -> Unit)? = null
    var onLog: ((String) -> Unit)? = null

    init {
        wireTransportCallbacks()
    }

    fun startPairing(target: NinebotBLEPairingTarget) {
        val targetGen = synchronized(stateLock) {
            requestedGeneration += 1L
            requestedGeneration
        }
        executor.execute {
            val isLatest = synchronized(stateLock) { requestedGeneration == targetGen }
            if (!isLatest) return@execute
            generation = targetGen
            if (target.trimmedBleName.isEmpty()) {
                setState(NinebotBLEPairingState.Failed("未获取到车辆蓝牙名称，请重新扫描后重试"))
                return@execute
            }

            cancelAllTimers()
            framer.reset()
            cipher.reset()

            activeTarget = target
            resolvedDeviceID = target.normalizedDeviceID
            candidateKey = null
            writeAcknowledged = false
            authParam = null
            vehicleSNBytes = null
            resolvedSNLen = target.validAdvertisedSNLength
            preCommAttempts = 0
            preReadyProbeCount = 0
            authAttempts = 0
            authMacErrors = 0
            recoveryCount = 0
            postAckVerifyRecoveryCount = 0
            buttonDeadlineSec = 0.0

            emitLog(
                String.format(
                    Locale.US,
                    "启动九号一键蓝牙配对：target=%s · bleBoard=0x%02X · advSNLen=%s",
                    target.displayName,
                    target.bleBoard and 0xFF,
                    target.validAdvertisedSNLength?.toString() ?: "auto"
                )
            )
            beginConnectAttempt()
        }
    }

    fun cancelPairing() {
        val cancelGen = synchronized(stateLock) {
            requestedGeneration += 1L
            if (_state.isActive) {
                _state = NinebotBLEPairingState.Idle
            }
            requestedGeneration
        }
        executor.execute {
            val wasActive = phase != Phase.IDLE
            cancelAllTimers()
            val stillCurrent = synchronized(stateLock) { requestedGeneration == cancelGen }
            if (stillCurrent) {
                generation = cancelGen
            }
            phase = Phase.IDLE
            framer.reset()
            cipher.reset()
            activeTarget = null
            candidateKey?.fill(0)
            candidateKey = null
            writeAcknowledged = false
            authParam = null
            vehicleSNBytes = null
            expectingIntentionalDisconnect = true
            transport.disconnect()
            if (wasActive) {
                emitLog("用户已取消九号一键配对")
                if (stillCurrent) {
                    setState(NinebotBLEPairingState.Idle)
                }
            }
        }
    }

    fun clearTerminalState() {
        val clearedGen = synchronized(stateLock) {
            if (_state.isActive || _state == NinebotBLEPairingState.Idle) {
                null
            } else {
                requestedGeneration += 1L
                _state = NinebotBLEPairingState.Idle
                requestedGeneration
            }
        } ?: return
        executor.execute {
            if (phase != Phase.IDLE) return@execute
            val stillCurrent = synchronized(stateLock) { requestedGeneration == clearedGen }
            if (stillCurrent) {
                generation = clearedGen
                setState(NinebotBLEPairingState.Idle)
            }
        }
    }

    fun syncBarrier() {
        executor.submit {}.get()
    }

    fun shutdown() {
        cancelPairing()
        executor.shutdown()
    }

    private fun wireTransportCallbacks() {
        transport.onConnected = { executor.execute { handleConnected() } }
        transport.onDisconnected = { reason -> executor.execute { handleDisconnected(reason) } }
        transport.onNotification = { chunk -> executor.execute { handleNotification(chunk) } }
        transport.onLog = { msg -> emitLog(msg) }
    }

    private fun beginConnectAttempt() {
        val target = activeTarget ?: return
        cancelAllTimers()
        framer.reset()
        cipher.reset()
        authParam = null
        vehicleSNBytes = null
        preCommAttempts = 0
        preReadyProbeCount = 0
        authAttempts = 0
        authMacErrors = 0
        expectingIntentionalDisconnect = false
        phase = Phase.CONNECTING
        setState(NinebotBLEPairingState.Connecting(target.displayName))

        val capturedGen = generation
        stepFuture = executor.schedule({
            if (generation != capturedGen || phase != Phase.CONNECTING) return@schedule
            emitLog("配对阶段蓝牙建链超时（${timing.connectTimeoutSec.toInt()}s）")
            if (recoveryCount < timing.maxRecoveryAttempts) {
                scheduleRecovery("蓝牙连接超时，正在重新尝试连接车辆", "connect_timeout")
            } else {
                finishFailure("连接车辆蓝牙超时，请确认车辆已通电、靠近车头且未在「九号出行」中保持连接")
            }
        }, toMillis(timing.connectTimeoutSec), TimeUnit.MILLISECONDS)

        transport.connect(target.normalizedDeviceID, target.trimmedBleName)
    }

    private fun handleConnected() {
        val target = activeTarget ?: return
        if (phase != Phase.CONNECTING) return
        cancelAllTimers()
        connectedDeviceIDProvider?.invoke()?.trim()?.takeIf { it.isNotEmpty() }?.let {
            resolvedDeviceID = it
        }
        framer.reset()
        cipher.configurePreComm(target.trimmedBleName)
        phase = Phase.AWAITING_PRE_COMM
        preCommAttempts = 0
        setState(NinebotBLEPairingState.Handshaking(target.displayName))
        sendPreCommProbe()
    }

    private fun sendPreCommProbe() {
        val target = activeTarget ?: return
        if (phase != Phase.AWAITING_PRE_COMM) return
        preCommAttempts += 1
        try {
            val wire = cipher.encryptPreComm(target.bleBoard).wire
            emitLog("配对发送 0x5B 预通信请求（第 $preCommAttempts/${timing.maxPreCommAttempts} 次，${wire.size}B）")
            transport.writeWithoutResponse(wire)
        } catch (_: Exception) {
            finishFailure("启动车辆握手失败，请重试配对")
            return
        }

        val capturedGen = generation
        stepFuture = executor.schedule({
            if (generation != capturedGen || phase != Phase.AWAITING_PRE_COMM) return@schedule
            if (preCommAttempts < timing.maxPreCommAttempts) {
                sendPreCommProbe()
            } else if (recoveryCount < timing.maxRecoveryAttempts) {
                scheduleRecovery("车辆握手暂未响应，正在重新连接重试", "precomm_timeout")
            } else {
                finishFailure("车辆握手超时，请确认车辆已通电且未在「九号出行」中保持连接")
            }
        }, toMillis(timing.preCommRetrySec), TimeUnit.MILLISECONDS)
    }

    private fun handleNotification(chunk: ByteArray) {
        if (phase == Phase.IDLE || phase == Phase.CONNECTING || phase == Phase.RECONNECTING) return
        framer.append(chunk)
        val capturedGen = generation
        while (true) {
            val wire = framer.extractNextFrame() ?: break
            if (generation != capturedGen) return
            processWireFrame(wire)
        }
    }

    private fun processWireFrame(wire: ByteArray) {
        val target = activeTarget ?: return
        try {
            val decrypted = cipher.decryptFrame(wire)
            val bytes = decrypted.plain
            if (bytes.size < 7) return
            val payloadLen = bytes[2].toInt() and 0xFF
            if (7 + payloadLen != bytes.size) return
            val src = bytes[3].toInt() and 0xFF
            val dst = bytes[4].toInt() and 0xFF
            val cmd = bytes[5].toInt() and 0xFF
            val idx = bytes[6].toInt() and 0xFF
            val payload = bytes.copyOfRange(7, 7 + payloadLen)
            if (dst != 0x3E || src != (target.bleBoard and 0xFF)) return
            handleDecryptedBoardFrame(cmd, idx, payload, decrypted.counter)
        } catch (err: NinebotV2CryptoException) {
            if (err is NinebotV2CryptoException.StaleSerial) return
            val wireSerial = if (wire.size >= 2) {
                ((wire[wire.size - 2].toInt() and 0xFF) shl 8) or (wire[wire.size - 1].toInt() and 0xFF)
            } else {
                0
            }
            emitLog("配对阶段解包/校验异常：phase=$phase · wireLen=${wire.size} · wireSerial=$wireSerial · err=${err.message}")
            if (phase == Phase.PAIRING_WAITING_READY) {
                if (recoveryCount < timing.maxRecoveryAttempts) {
                    scheduleRecovery(
                        "检测到提前按了 P 键或旧连接未释放，正在自动重连重试；请等提示「车机已就绪」后再按 P 键",
                        "pre_ready_mac_or_early_p"
                    )
                } else {
                    finishFailure("车机尚未进入配对状态，请重新发起配对，并等提示「车机已就绪」后再按 P 键")
                }
            } else if (phase == Phase.VERIFYING_AUTH) {
                authMacErrors += 1
                if (authMacErrors >= 2) {
                    finishFailure("车机未能通过最终安全验证，请重试一键配对")
                }
            }
        } catch (e: Exception) {
            emitLog("配对阶段收到异常蓝牙数据：${e.message}")
        }
    }

    private fun handleDecryptedBoardFrame(cmd: Int, index: Int, payload: ByteArray, serial: Long) {
        val target = activeTarget ?: return

        when {
            phase == Phase.AWAITING_PRE_COMM && cmd == 0x5B -> {
                val remaining = payload.size - 16
                val advLen = target.validAdvertisedSNLength
                val snLen = when {
                    advLen != null && remaining >= advLen -> advLen
                    remaining in 1..64 -> remaining
                    else -> {
                        emitLog("0x5B 预通信回包长度异常：payloadLen=${payload.size}")
                        finishFailure("车辆返回的握手信息格式异常，请确认当前设备为受支持的九号车辆")
                        return
                    }
                }

                cancelAllTimers()
                val receivedAuthParam = payload.copyOfRange(0, 16)
                val receivedSN = payload.copyOfRange(16, 16 + snLen)
                authParam = receivedAuthParam
                vehicleSNBytes = receivedSN
                resolvedSNLen = snLen

                emitLog("配对收到 0x5B 预通信参数：idx=$index · payload=${payload.size}B · snLen=$snLen · postAck=$writeAcknowledged")

                if (writeAcknowledged) {
                    val existingKey = candidateKey
                    if (existingKey != null && existingKey.size == 32) {
                        try {
                            cipher.activateAuthSession(existingKey, receivedAuthParam)
                            beginAuthVerification()
                        } catch (_: Exception) {
                            finishFailure("恢复配对验证失败，请重试一键配对")
                        }
                        return
                    }
                }

                try {
                    val existing = candidateKey
                    val keyToWrite = if (existing != null && existing.size == 32) {
                        existing
                    } else {
                        val generated = keyGenerator()
                        if (generated.size != 32) throw NinebotV2CryptoException.InvalidKeyLength(generated.size)
                        candidateKey = generated.copyOf()
                        generated
                    }
                    cipher.activatePairingSession(target.trimmedBleName, receivedAuthParam)
                    phase = Phase.PAIRING_WAITING_READY
                    preReadyProbeCount = 0
                    setState(
                        NinebotBLEPairingState.WaitingVehicleReady(
                            vehicleName = target.displayName,
                            message = "正在等待车机进入配对状态（约 5–8 秒），请先不要按 P 键…"
                        )
                    )
                    sendSetPasswordProbe(keyToWrite)
                } catch (e: Exception) {
                    emitLog("初始化配对加密会话失败：${e.message}")
                    finishFailure("初始化本机配对会话失败，请重试")
                }
            }

            phase == Phase.PAIRING_WAITING_READY && cmd == 0x5C -> {
                if (index == 0) {
                    cancelAllTimers()
                    phase = Phase.PAIRING_READY_FOR_BUTTON
                    buttonDeadlineSec = clockSec() + timing.buttonConfirmTimeoutSec
                    val remainingSec = max(1, ceil(timing.buttonConfirmTimeoutSec).toInt())
                    emitLog("车机已进入配对就绪状态（0x5C idx=0，serial=$serial），等待车主短按 P 键")
                    setState(NinebotBLEPairingState.ReadyForButtonPress(target.displayName, remainingSec))
                    onReadyForButtonPress?.invoke()
                    scheduleButtonCountdownTick()
                    scheduleNextPairingProbe()
                } else if (index == 1) {
                    handleSetPasswordConfirmed(serial)
                }
            }

            phase == Phase.PAIRING_READY_FOR_BUTTON && cmd == 0x5C -> {
                if (index == 1) {
                    handleSetPasswordConfirmed(serial)
                } else if (index == 0) {
                    emitLog("车机持续等待 P 键确认（0x5C idx=0，serial=$serial）")
                }
            }

            phase == Phase.VERIFYING_AUTH && cmd == 0x5D -> {
                cancelAllTimers()
                if (index == 1) {
                    handleAuthVerifiedSuccess(serial)
                } else {
                    emitLog("配对阶段 0x5D 最终认证被车端拒绝：idx=$index")
                    finishFailure("车辆未接受本次配对凭证，请重新发起一键配对")
                }
            }
        }
    }

    private fun sendSetPasswordProbe(key: ByteArray) {
        val target = activeTarget ?: return
        if (phase != Phase.PAIRING_WAITING_READY && phase != Phase.PAIRING_READY_FOR_BUTTON) return

        if (phase == Phase.PAIRING_WAITING_READY) {
            preReadyProbeCount += 1
            if (preReadyProbeCount > timing.maxPreReadyProbes) {
                if (recoveryCount < timing.maxRecoveryAttempts) {
                    scheduleRecovery(
                        "车机暂未进入配对状态，正在自动重连重试（请先不要按 P 键）",
                        "pre_ready_probes_exhausted"
                    )
                } else {
                    finishFailure("车机未响应配对请求，请确认车辆已通电且「九号出行」已彻底关闭后重试")
                }
                return
            }
        } else if (phase == Phase.PAIRING_READY_FOR_BUTTON) {
            if (clockSec() >= buttonDeadlineSec) {
                finishFailure("等待 P 键确认超时，请重新点击配对，等提示「车机已就绪」后再短按车上的 P 键")
                return
            }
        }

        try {
            val enc = cipher.encryptSetPassword(target.bleBoard, key)
            val stageTag = if (phase == Phase.PAIRING_READY_FOR_BUTTON) {
                "等待P键"
            } else {
                "等待就绪($preReadyProbeCount/${timing.maxPreReadyProbes})"
            }
            emitLog("发送 0x5C 配对帧（$stageTag，serial=${enc.counter}，${enc.wire.size}B）")
            transport.writeWithoutResponse(enc.wire)
        } catch (e: Exception) {
            emitLog("发送 0x5C 配对帧失败：${e.message}")
            finishFailure("发送配对请求失败，请重新尝试")
            return
        }

        scheduleNextPairingProbe()
    }

    private fun scheduleNextPairingProbe() {
        stepFuture?.cancel(false)
        val capturedGen = generation
        stepFuture = executor.schedule({
            if (generation != capturedGen) return@schedule
            if (phase != Phase.PAIRING_WAITING_READY && phase != Phase.PAIRING_READY_FOR_BUTTON) return@schedule
            val key = candidateKey ?: return@schedule
            sendSetPasswordProbe(key)
        }, toMillis(timing.pairingProbeIntervalSec), TimeUnit.MILLISECONDS)
    }

    private fun scheduleButtonCountdownTick() {
        countdownFuture?.cancel(false)
        val capturedGen = generation
        countdownFuture = executor.schedule({
            if (generation != capturedGen || phase != Phase.PAIRING_READY_FOR_BUTTON) return@schedule
            val target = activeTarget ?: return@schedule
            val remaining = buttonDeadlineSec - clockSec()
            if (remaining <= 0.0) {
                finishFailure("等待 P 键确认超时，请重新点击配对，等提示「车机已就绪」后再短按车上的 P 键")
                return@schedule
            }
            setState(
                NinebotBLEPairingState.ReadyForButtonPress(
                    vehicleName = target.displayName,
                    remainingSeconds = max(1, ceil(remaining).toInt())
                )
            )
            scheduleButtonCountdownTick()
        }, 1_000L, TimeUnit.MILLISECONDS)
    }

    private fun handleSetPasswordConfirmed(serial: Long) {
        val key = candidateKey
        val ap = authParam
        if (key == null || ap == null) {
            finishFailure("配对会话状态异常，请重新配对")
            return
        }
        cancelAllTimers()
        writeAcknowledged = true
        emitLog("收到 0x5C 车主 P 键确认（idx=1，serial=$serial），切换新密钥执行 0x5D 最终验证")
        try {
            cipher.transitionPairingToAuthSession(key, ap)
            beginAuthVerification()
        } catch (e: Exception) {
            emitLog("切换配对新密钥失败：${e.message}")
            finishFailure("切换本机配对凭证失败，请重新配对")
        }
    }

    private fun beginAuthVerification() {
        val target = activeTarget ?: return
        phase = Phase.VERIFYING_AUTH
        authAttempts = 0
        authMacErrors = 0
        setState(NinebotBLEPairingState.Verifying(target.displayName))
        sendAuthVerifyProbe()
    }

    private fun sendAuthVerifyProbe() {
        val target = activeTarget ?: return
        val snBytes = vehicleSNBytes ?: return
        if (phase != Phase.VERIFYING_AUTH) return
        authAttempts += 1
        try {
            val enc = cipher.encryptAuth(target.bleBoard, snBytes)
            emitLog("发送 0x5D 最终验证帧（第 $authAttempts/${timing.maxAuthAttempts} 次，serial=${enc.counter}，${enc.wire.size}B）")
            transport.writeWithoutResponse(enc.wire)
        } catch (e: Exception) {
            emitLog("构造 0x5D 最终验证帧失败：${e.message}")
            finishFailure("发送最终验证请求失败，请重新配对")
            return
        }

        val capturedGen = generation
        stepFuture = executor.schedule({
            if (generation != capturedGen || phase != Phase.VERIFYING_AUTH) return@schedule
            if (authAttempts < timing.maxAuthAttempts) {
                sendAuthVerifyProbe()
            } else if (writeAcknowledged && postAckVerifyRecoveryCount < timing.maxPostAckVerifyRecoveries) {
                schedulePostAckVerifyReconnect("auth_timeout_after_ack")
            } else {
                finishFailure("最终验证超时，请重试一键配对")
            }
        }, toMillis(timing.authRetrySec), TimeUnit.MILLISECONDS)
    }

    private fun handleAuthVerifiedSuccess(serial: Long) {
        val target = activeTarget
        val key = candidateKey
        if (target == null || key == null || key.size != 32) {
            finishFailure("配对密钥异常，请重新配对")
            return
        }
        connectedDeviceIDProvider?.invoke()?.trim()?.takeIf { it.isNotEmpty() }?.let {
            resolvedDeviceID = it
        }
        val decodedSN = vehicleSNBytes?.let(::printableASCII)
            ?: target.normalizedFallbackSN
            ?: target.trimmedBleName.uppercase(Locale.US)
        val finalSN = decodedSN.trim().uppercase(Locale.US)
        val credentials = NinebotBLECredentials(
            sn = finalSN,
            bleKeyHex = NinebotHex.encode(key),
            protocolKind = NinebotBLEProtocolKind.V2_AUTH,
            preferredDeviceAddress = resolvedDeviceID,
            preferredDeviceName = target.trimmedBleName,
            advertisedSNLength = resolvedSNLen ?: target.validAdvertisedSNLength
        )

        cancelAllTimers()
        val completedGen = synchronized(stateLock) {
            if (generation == requestedGeneration) {
                requestedGeneration += 1L
                requestedGeneration
            } else {
                generation
            }
        }
        generation = completedGen
        phase = Phase.IDLE
        framer.reset()
        cipher.reset()
        activeTarget = null
        candidateKey?.fill(0)
        candidateKey = null
        writeAcknowledged = false
        authParam = null
        vehicleSNBytes = null
        expectingIntentionalDisconnect = true
        transport.disconnect()

        emitLog("九号一键配对成功！SN=${credentials.normalizedSN} · 密钥=${credentials.maskedBLEKey} · serial=$serial")
        if (setState(NinebotBLEPairingState.Succeeded(credentials))) {
            onPairingSucceeded?.invoke(credentials)
        }
    }

    private fun handleDisconnected(reason: String?) {
        if (expectingIntentionalDisconnect) {
            expectingIntentionalDisconnect = false
            return
        }
        if (phase == Phase.IDLE || phase == Phase.RECONNECTING) return
        val detail = reason ?: "连接中断"
        emitLog("配对阶段意外断链：phase=$phase · postAck=$writeAcknowledged · reason=$detail")

        if (writeAcknowledged && phase == Phase.VERIFYING_AUTH) {
            if (postAckVerifyRecoveryCount < timing.maxPostAckVerifyRecoveries) {
                schedulePostAckVerifyReconnect("disconnect_after_ack")
            } else {
                finishFailure("确认后蓝牙断开且自动验证未完成，请重新点击一键配对")
            }
            return
        }

        if ((phase == Phase.CONNECTING || phase == Phase.AWAITING_PRE_COMM || phase == Phase.PAIRING_WAITING_READY) &&
            recoveryCount < timing.maxRecoveryAttempts
        ) {
            scheduleRecovery("蓝牙连接中断，正在自动重连并继续准备配对", "unexpected_disconnect_$phase")
            return
        }

        if (phase == Phase.PAIRING_READY_FOR_BUTTON) {
            finishFailure("等待按 P 键期间蓝牙连接断开，请确认车辆未熄火后重新点击配对")
            return
        }

        finishFailure("车辆蓝牙连接已断开，请确认车辆已通电且未在「九号出行」中保持连接后重试")
    }

    private fun scheduleRecovery(reason: String, logDetail: String) {
        val target = activeTarget ?: return
        cancelAllTimers()
        recoveryCount += 1
        phase = Phase.RECONNECTING
        framer.reset()
        cipher.reset()
        expectingIntentionalDisconnect = true
        transport.disconnect()

        emitLog("配对自动重连恢复（$recoveryCount/${timing.maxRecoveryAttempts} · $logDetail）")
        setState(
            NinebotBLEPairingState.Reconnecting(
                vehicleName = target.displayName,
                attempt = recoveryCount,
                maxAttempts = timing.maxRecoveryAttempts,
                message = reason
            )
        )

        val capturedGen = generation
        reconnectFuture = executor.schedule({
            if (generation != capturedGen || phase != Phase.RECONNECTING) return@schedule
            beginConnectAttempt()
        }, toMillis(timing.reconnectDelaySec), TimeUnit.MILLISECONDS)
    }

    private fun schedulePostAckVerifyReconnect(logDetail: String) {
        val target = activeTarget ?: return
        cancelAllTimers()
        postAckVerifyRecoveryCount += 1
        phase = Phase.RECONNECTING
        framer.reset()
        cipher.reset()
        expectingIntentionalDisconnect = true
        transport.disconnect()

        emitLog("P 键确认后瞬断，自动重连并用待确认密钥验证 0x5D（$postAckVerifyRecoveryCount/${timing.maxPostAckVerifyRecoveries} · $logDetail）")
        setState(
            NinebotBLEPairingState.Reconnecting(
                vehicleName = target.displayName,
                attempt = postAckVerifyRecoveryCount,
                maxAttempts = timing.maxPostAckVerifyRecoveries,
                message = "已收到 P 键确认，正在重新连接完成最终验证"
            )
        )

        val capturedGen = generation
        reconnectFuture = executor.schedule({
            if (generation != capturedGen || phase != Phase.RECONNECTING) return@schedule
            beginConnectAttempt()
        }, toMillis(timing.reconnectDelaySec), TimeUnit.MILLISECONDS)
    }

    private fun finishFailure(message: String) {
        cancelAllTimers()
        val failedGen = synchronized(stateLock) {
            if (generation == requestedGeneration) {
                requestedGeneration += 1L
                requestedGeneration
            } else {
                generation
            }
        }
        generation = failedGen
        phase = Phase.IDLE
        framer.reset()
        cipher.reset()
        activeTarget = null
        candidateKey?.fill(0)
        candidateKey = null
        writeAcknowledged = false
        authParam = null
        vehicleSNBytes = null
        expectingIntentionalDisconnect = true
        transport.disconnect()
        emitLog("九号一键配对结束（失败）：$message")
        setState(NinebotBLEPairingState.Failed(message))
    }

    private fun cancelAllTimers() {
        stepFuture?.cancel(false)
        stepFuture = null
        countdownFuture?.cancel(false)
        countdownFuture = null
        reconnectFuture?.cancel(false)
        reconnectFuture = null
    }

    private fun setState(newState: NinebotBLEPairingState): Boolean {
        val accepted = synchronized(stateLock) {
            if (generation != requestedGeneration) {
                false
            } else {
                _state = newState
                true
            }
        }
        if (!accepted) return false
        onStateChanged?.invoke(newState)
        return true
    }

    private fun emitLog(msg: String) {
        onLog?.invoke(msg)
    }

    private fun toMillis(sec: Double): Long = max(10L, (sec * 1000.0).toLong())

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
 * Safely multiplexes a single underlying Ninebot NUS [BLETransport] exclusively between
 * [NinebotBLETelemetryClient] (`TELEMETRY`) and [NinebotBLEPairingClient] (`PAIRING`).
 */
class NinebotBLETransportSwitch(private val underlying: BLETransport) {
    enum class Mode {
        TELEMETRY,
        PAIRING
    }

    private inner class Port(private val mode: Mode) : BLETransport {
        override val adapterState: BLEAdapterState get() = underlying.adapterState
        override var onAdapterStateChanged: ((BLEAdapterState) -> Unit)? = null
        override var onDiscoveredDevice: ((BLEDiscoveredDevice) -> Unit)? = null
        override var onConnected: (() -> Unit)? = null
        override var onDisconnected: ((String?) -> Unit)? = null
        override var onNotification: ((ByteArray) -> Unit)? = null
        override var onLog: ((String) -> Unit)? = null

        override fun startScan() = underlying.startScan()
        override fun stopScan() = underlying.stopScan()

        override fun connect(deviceID: String?, snHint: String) {
            if (activeMode != mode) return
            underlying.connect(deviceID, snHint)
        }

        override fun disconnect() {
            if (activeMode != mode) return
            underlying.disconnect()
        }

        override fun writeWithoutResponse(data: ByteArray) {
            if (activeMode != mode) return
            underlying.writeWithoutResponse(data)
        }
    }

    private val lock = Any()
    private var _activeMode: Mode = Mode.TELEMETRY
    val activeMode: Mode get() = synchronized(lock) { _activeMode }

    private val _telemetryPort = Port(Mode.TELEMETRY)
    private val _pairingPort = Port(Mode.PAIRING)

    val telemetryPort: BLETransport get() = _telemetryPort
    val pairingPort: BLETransport get() = _pairingPort

    init {
        underlying.onConnected = { currentPort().onConnected?.invoke() }
        underlying.onDisconnected = { reason -> currentPort().onDisconnected?.invoke(reason) }
        underlying.onNotification = { chunk -> currentPort().onNotification?.invoke(chunk) }
        underlying.onLog = { msg -> currentPort().onLog?.invoke(msg) }
    }

    fun setActiveMode(mode: Mode) {
        val shouldSwitch = synchronized(lock) { _activeMode != mode }
        if (!shouldSwitch) return
        // Disconnect while still bound to the previous owner so synchronous disconnect callbacks
        // never leak into the newly activated owner.
        underlying.disconnect()
        synchronized(lock) { _activeMode = mode }
    }

    private fun currentPort(): Port = when (activeMode) {
        Mode.TELEMETRY -> _telemetryPort
        Mode.PAIRING -> _pairingPort
    }
}

sealed class NinebotBLEPairingPersistenceResult {
    data class Saved(
        val credentials: NinebotBLECredentials,
        val switchedVehicle: Boolean
    ) : NinebotBLEPairingPersistenceResult()

    data class Failed(
        val userMessage: String,
        val underlyingErrorDescription: String
    ) : NinebotBLEPairingPersistenceResult()
}

object NinebotBLEPairingPersistence {
    fun commitPairedCredentials(
        credentials: NinebotBLECredentials,
        previousPaired: NinebotBLECredentials?,
        store: NinebotCredentialStoreProtocol,
        platformFailureMessage: String
    ): NinebotBLEPairingPersistenceResult {
        val prevSN = previousPaired?.normalizedSN?.trim().orEmpty()
        val switchedVehicle = prevSN.isNotEmpty() && !prevSN.equals(credentials.normalizedSN, ignoreCase = true)
        return try {
            store.savePairedCredentials(credentials)
            NinebotBLEPairingPersistenceResult.Saved(
                credentials = credentials,
                switchedVehicle = switchedVehicle
            )
        } catch (t: Throwable) {
            NinebotBLEPairingPersistenceResult.Failed(
                userMessage = platformFailureMessage,
                underlyingErrorDescription = t.message ?: t::class.java.simpleName
            )
        }
    }
}
