// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.controller

import com.zyfzsi.ninebotdash.core.ble.BLEAdapterState
import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import java.util.Locale
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.round

/**
 * Extensible external motor controller families.
 * Exact 1:1 Kotlin port of Swift `ExternalControllerModels.swift`.
 */
enum class ExternalControllerKind(
    val rawValue: String,
    val displayName: String,
    val shortBadge: String,
    val subtitle: String,
    val supportsAutoReadParams: Boolean,
    val usesPolePairsForSpeed: Boolean,
    val isAPTVariant: Boolean
) {
    FARDRIVER(
        rawValue = "fardriver",
        displayName = "远驱控制器",
        shortBadge = "远驱蓝牙",
        subtitle = "支持主流远驱型号实时车速、功率、电压与参数自动读取",
        supportsAutoReadParams = true,
        usesPolePairsForSpeed = true,
        isAPTVariant = false
    ),
    LINGBO(
        rawValue = "lingbo",
        displayName = "凌博控制器",
        shortBadge = "凌博蓝牙",
        subtitle = "支持凌博主流型号实时车速、功率、电压与温度读取（支持可选配对密码）",
        supportsAutoReadParams = false,
        usesPolePairsForSpeed = false,
        isAPTVariant = false
    ),
    SUNIU(
        rawValue = "suniu",
        displayName = "速牛控制器",
        shortBadge = "速牛蓝牙",
        subtitle = "支持速牛主流型号实时车速、功率、电压、温度与档位读取",
        supportsAutoReadParams = false,
        usesPolePairsForSpeed = false,
        isAPTVariant = false
    ),
    SPD(
        rawValue = "spd",
        displayName = "SPD 控制器",
        shortBadge = "SPD蓝牙",
        subtitle = "支持 SPD（好盈方案）实时车速、功率、电压、温度、档位与型号读取",
        supportsAutoReadParams = false,
        usesPolePairsForSpeed = false,
        isAPTVariant = false
    ),
    AUSI(
        rawValue = "ausi",
        displayName = "AUSI 控制器",
        shortBadge = "AUSI蓝牙",
        subtitle = "支持 AUSI（玉铖科技）实时车速、功率、电压与温度读取",
        supportsAutoReadParams = false,
        usesPolePairsForSpeed = false,
        isAPTVariant = false
    ),
    APT_AUTO(
        rawValue = "apt_auto",
        displayName = "APT 自动识别",
        shortBadge = "APT自动",
        subtitle = "连接后依次尝试新版 A8、旧版和 AUSI 实时协议，收到车速后持续使用当前协议",
        supportsAutoReadParams = false,
        usesPolePairsForSpeed = false,
        isAPTVariant = true
    ),
    APT_LEGACY(
        rawValue = "apt_legacy",
        displayName = "APT 旧版控制器",
        shortBadge = "APT旧版",
        subtitle = "支持 APT / 安沛旧版（自动兼容 V6.0 以下与 V6.0 以上）实时车速、功率与温度读取",
        supportsAutoReadParams = false,
        usesPolePairsForSpeed = false,
        isAPTVariant = true
    ),
    APT_A8(
        rawValue = "apt_a8",
        displayName = "APT 新版控制器",
        shortBadge = "APT新版",
        subtitle = "支持 APT / 安沛新版实时车速、功率、电压与温度读取",
        supportsAutoReadParams = false,
        usesPolePairsForSpeed = false,
        isAPTVariant = true
    ),
    APT_AUSI(
        rawValue = "apt_ausi",
        displayName = "APT（AUSI 版）",
        shortBadge = "APT-AUSI",
        subtitle = "支持 APT（AUSI 定制版）实时车速、功率、电压与温度读取",
        supportsAutoReadParams = false,
        usesPolePairsForSpeed = false,
        isAPTVariant = true
    ),
    YANXIN(
        rawValue = "yanxin",
        displayName = "雁鑫控制器",
        shortBadge = "雁鑫蓝牙",
        subtitle = "支持雁鑫（VIT）实时车速、功率、电压、温度、刹车与参数自动读取（支持可选 4 位密码）",
        supportsAutoReadParams = true,
        usesPolePairsForSpeed = false,
        isAPTVariant = false
    );

    companion object {
        fun fromRaw(raw: String?): ExternalControllerKind =
            entries.firstOrNull { it.rawValue == raw } ?: FARDRIVER
    }
}

enum class ExternalControllerWheelPreset(
    val rawValue: String,
    val displayName: String,
    val circumferenceMeters: Double
) {
    INCH_10("10", "10 寸", 1.31),
    INCH_12("12", "12 寸", 1.42),
    INCH_14("14", "14 寸", 1.57),
    INCH_16("16", "16 寸", 1.73),
    INCH_17("17", "17 寸", 1.82);

    companion object {
        fun matching(circumferenceMeters: Double): ExternalControllerWheelPreset? =
            entries.firstOrNull { abs(it.circumferenceMeters - circumferenceMeters) < 0.015 }
    }
}

sealed class ExternalControllerConnectionState {
    data object Disconnected : ExternalControllerConnectionState()
    data object Scanning : ExternalControllerConnectionState()
    data object Connecting : ExternalControllerConnectionState()
    data class Connected(val deviceName: String) : ExternalControllerConnectionState()
    data class Reconnecting(val attempt: Int, val reason: String) : ExternalControllerConnectionState()
    data class Error(val message: String) : ExternalControllerConnectionState()

    val isConnected: Boolean get() = this is Connected

    val isActive: Boolean
        get() = when (this) {
            Scanning, Connecting, is Connected, is Reconnecting -> true
            Disconnected, is Error -> false
        }

    val statusText: String
        get() = when (this) {
            Disconnected -> "未连接"
            Scanning -> "正在搜索附近控制器…"
            Connecting -> "正在连接控制器…"
            is Connected -> if (deviceName.isEmpty()) "已连接" else "已连接（$deviceName）"
            is Reconnecting -> "重连中（第 $attempt 次：$reason）"
            is Error -> message
        }
}

data class ExternalControllerAutoParams(
    val controllerModel: String? = null,
    val motorPolePairs: Int? = null,
    val wheelCircumferenceMeters: Double? = null,
    val tireSpecText: String? = null,
    val gearRatio: Double? = null,
    val ratedVoltageVolts: Double? = null,
    val maxLineCurrentAmps: Double? = null,
    val ratedBatteryCapacityAh: Double? = null,
    val firmwareVersion: String? = null
) {
    val hasAnyValue: Boolean
        get() = controllerModel != null ||
            motorPolePairs != null ||
            wheelCircumferenceMeters != null ||
            gearRatio != null ||
            ratedVoltageVolts != null ||
            maxLineCurrentAmps != null ||
            ratedBatteryCapacityAh != null

    fun merged(newer: ExternalControllerAutoParams): ExternalControllerAutoParams =
        ExternalControllerAutoParams(
            controllerModel = newer.controllerModel ?: controllerModel,
            motorPolePairs = newer.motorPolePairs ?: motorPolePairs,
            wheelCircumferenceMeters = newer.wheelCircumferenceMeters ?: wheelCircumferenceMeters,
            tireSpecText = newer.tireSpecText ?: tireSpecText,
            gearRatio = newer.gearRatio ?: gearRatio,
            ratedVoltageVolts = newer.ratedVoltageVolts ?: ratedVoltageVolts,
            maxLineCurrentAmps = newer.maxLineCurrentAmps ?: maxLineCurrentAmps,
            ratedBatteryCapacityAh = newer.ratedBatteryCapacityAh ?: ratedBatteryCapacityAh,
            firmwareVersion = newer.firmwareVersion ?: firmwareVersion
        )

    val userSummaryText: String
        get() {
            val parts = ArrayList<String>()
            if (!controllerModel.isNullOrEmpty()) parts.add(controllerModel)
            if (motorPolePairs != null) parts.add("$motorPolePairs 极对")
            if (wheelCircumferenceMeters != null) {
                if (!tireSpecText.isNullOrEmpty()) {
                    parts.add(String.format(Locale.US, "轮胎 %s (%.2f m)", tireSpecText, wheelCircumferenceMeters))
                } else {
                    parts.add(String.format(Locale.US, "轮周长 %.2f m", wheelCircumferenceMeters))
                }
            }
            if (gearRatio != null && abs(gearRatio - 1.0) >= 0.05) {
                parts.add(String.format(Locale.US, "传动比 %.2f", gearRatio))
            }
            if (ratedVoltageVolts != null) {
                parts.add(String.format(Locale.US, "%.0fV", ratedVoltageVolts))
            }
            return parts.joinToString(" · ")
        }
}

data class ExternalControllerConfig(
    val enabled: Boolean = false,
    val kind: ExternalControllerKind = ExternalControllerKind.FARDRIVER,
    val deviceNameHint: String = "",
    val preferredDeviceID: String? = null,
    val useControllerSpeed: Boolean = true,
    val imuLeadCompensationEnabled: Boolean = false,
    val autoConnectOnStream: Boolean = true,
    val autoSyncParamsOnConnect: Boolean = true,
    val manualOverridePolePairs: Boolean = false,
    val manualOverrideWheelCircumference: Boolean = false,
    val manualOverrideGearRatio: Boolean = false,
    val wheelCircumferenceMeters: Double = 1.42,
    val motorPolePairs: Int = 20,
    val gearRatio: Double = 1.0,
    val speedCalibrationFactor: Double = 1.0,
    val lastAutoSyncedSummary: String? = null,
    val lingboBondPassword: String = "",
    val yanxinPassword: String = ""
) {
    companion object {
        val DEFAULT = ExternalControllerConfig()
    }

    val isDeviceConfigured: Boolean
        get() = deviceNameHint.trim().isNotEmpty() || !preferredDeviceID.isNullOrBlank()

    fun normalized(): ExternalControllerConfig {
        val trimmedPin = lingboBondPassword.trim()
        val validPin = if (trimmedPin.length == 6 && trimmedPin.all { it in '0'..'9' }) trimmedPin else ""
        val validYanxinPw = YanxinBLEConstants.sanitizePassword(yanxinPassword)
        return copy(
            deviceNameHint = deviceNameHint.trim(),
            preferredDeviceID = preferredDeviceID?.trim()?.takeIf { it.isNotEmpty() },
            wheelCircumferenceMeters = wheelCircumferenceMeters.coerceIn(0.50, 3.00),
            motorPolePairs = motorPolePairs.coerceIn(1, 64),
            gearRatio = gearRatio.coerceIn(0.2, 20.0),
            speedCalibrationFactor = speedCalibrationFactor.coerceIn(0.70, 1.30),
            lastAutoSyncedSummary = lastAutoSyncedSummary?.trim()?.takeIf { it.isNotEmpty() },
            lingboBondPassword = validPin,
            yanxinPassword = validYanxinPw
        )
    }

    fun applyingAutoParams(
        params: ExternalControllerAutoParams,
        forceOverwriteManual: Boolean = false
    ): Pair<ExternalControllerConfig, List<String>> {
        if (!forceOverwriteManual && !autoSyncParamsOnConnect) {
            return this to emptyList()
        }
        var next = this
        val changed = ArrayList<String>()

        val poles = params.motorPolePairs
        if (poles != null && poles in 2..64) {
            if (forceOverwriteManual || !next.manualOverridePolePairs) {
                if (next.motorPolePairs != poles) {
                    next = next.copy(motorPolePairs = poles)
                    changed.add("极对数=$poles")
                }
                if (forceOverwriteManual) {
                    next = next.copy(manualOverridePolePairs = false)
                }
            }
        }

        val circ = params.wheelCircumferenceMeters
        if (circ != null && circ in 0.60..2.60) {
            if (forceOverwriteManual || !next.manualOverrideWheelCircumference) {
                val rounded = round(circ * 100.0) / 100.0
                if (abs(next.wheelCircumferenceMeters - rounded) >= 0.005) {
                    next = next.copy(wheelCircumferenceMeters = rounded)
                    changed.add(String.format(Locale.US, "轮周长=%.2fm", rounded))
                }
                if (forceOverwriteManual) {
                    next = next.copy(manualOverrideWheelCircumference = false)
                }
            }
        }

        val ratio = params.gearRatio
        if (ratio != null && ratio in 0.5..15.0) {
            if (forceOverwriteManual || !next.manualOverrideGearRatio) {
                val rounded = round(ratio * 100.0) / 100.0
                if (abs(next.gearRatio - rounded) >= 0.01) {
                    next = next.copy(gearRatio = rounded)
                    changed.add(String.format(Locale.US, "传动比=%.2f", rounded))
                }
                if (forceOverwriteManual) {
                    next = next.copy(manualOverrideGearRatio = false)
                }
            }
        }

        val summary = params.userSummaryText
        if (summary.isNotEmpty() && next.lastAutoSyncedSummary != summary) {
            next = next.copy(lastAutoSyncedSummary = summary)
        }

        return next.normalized() to changed
    }
}

data class ExternalControllerTelemetry(
    val speedKmh: Double? = null,
    val motorRpm: Double? = null,
    val rawRpm: Int? = null,
    val powerWatts: Double? = null,
    val peakPowerWatts: Double = 0.0,
    val peakRegenWatts: Double = 0.0,
    val packVoltageVolts: Double? = null,
    val lineCurrentAmps: Double? = null,
    val phaseACurrentAmps: Double? = null,
    val phaseCCurrentAmps: Double? = null,
    val batteryPercent: Int? = null,
    val controllerTempC: Int? = null,
    val motorTempC: Int? = null,
    val gear: Int? = null,
    val brakeActive: Boolean? = null,
    val faultFlags: Int? = null,
    val tripDistanceKm: Double = 0.0,
    val tripMaxSpeedKmh: Double = 0.0,
    val tripAvgSpeedKmh: Double = 0.0,
    val tripDurationSec: Double = 0.0,
    val lastSpeedUpdatedMs: Long? = null,
    val lastSpeedUpdatedUptimeSec: Double? = null,
    val lastUpdatedMs: Long? = null,
    val detectedProtocolLabel: String? = null,
    val autoParams: ExternalControllerAutoParams = ExternalControllerAutoParams()
) {
    companion object {
        const val SPEED_FRESHNESS_SEC: Double = 6.0
    }

    fun speedAgeSec(uptimeSec: Double, nowWallMs: Long = System.currentTimeMillis()): Double? {
        lastSpeedUpdatedUptimeSec?.let { return max(0.0, uptimeSec - it) }
        return lastSpeedUpdatedMs?.let { max(0.0, (nowWallMs - it) / 1000.0) }
    }

    fun freshSpeedKmh(uptimeSec: Double, nowWallMs: Long = System.currentTimeMillis()): Double? {
        val age = speedAgeSec(uptimeSec = uptimeSec, nowWallMs = nowWallMs) ?: return null
        return if (age < SPEED_FRESHNESS_SEC) speedKmh else null
    }

    fun clearLiveReadings(): ExternalControllerTelemetry = copy(
        speedKmh = null,
        motorRpm = null,
        rawRpm = null,
        powerWatts = null,
        packVoltageVolts = null,
        lineCurrentAmps = null,
        phaseACurrentAmps = null,
        phaseCCurrentAmps = null,
        batteryPercent = null,
        controllerTempC = null,
        motorTempC = null,
        gear = null,
        brakeActive = null,
        faultFlags = null,
        lastSpeedUpdatedMs = null,
        lastSpeedUpdatedUptimeSec = null
    )

    fun resetTripAndPeaks(): ExternalControllerTelemetry = copy(
        peakPowerWatts = 0.0,
        peakRegenWatts = 0.0,
        tripDistanceKm = 0.0,
        tripMaxSpeedKmh = 0.0,
        tripAvgSpeedKmh = 0.0,
        tripDurationSec = 0.0
    )
}

data class ControllerBLEProfile(
    val preferredServiceUUIDs: List<String>,
    val fallbackServiceUUIDs: List<String> = emptyList(),
    val preferredNotifyUUIDs: List<String>,
    val preferredWriteUUIDs: List<String> = emptyList(),
    val nameHintPrefixes: List<String> = emptyList(),
    val skipMtuRequest: Boolean = true,
    val usesRandomAddressPerBoot: Boolean = true,
    val allowAnyNotifyCharacteristicFallback: Boolean = true,
    val auxiliaryWriteServiceUUIDs: List<String> = emptyList(),
    val preSubscribeAuxiliaryPayload: ByteArray? = null,
    val preSubscribeDelayMs: Int = 120
) {
    val allCandidateServiceUUIDs: List<String>
        get() = preferredServiceUUIDs + fallbackServiceUUIDs

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is ControllerBLEProfile) return false
        return preferredServiceUUIDs == other.preferredServiceUUIDs &&
            fallbackServiceUUIDs == other.fallbackServiceUUIDs &&
            preferredNotifyUUIDs == other.preferredNotifyUUIDs &&
            preferredWriteUUIDs == other.preferredWriteUUIDs &&
            nameHintPrefixes == other.nameHintPrefixes &&
            skipMtuRequest == other.skipMtuRequest &&
            usesRandomAddressPerBoot == other.usesRandomAddressPerBoot &&
            allowAnyNotifyCharacteristicFallback == other.allowAnyNotifyCharacteristicFallback &&
            auxiliaryWriteServiceUUIDs == other.auxiliaryWriteServiceUUIDs &&
            (preSubscribeAuxiliaryPayload?.contentEquals(other.preSubscribeAuxiliaryPayload)
                ?: (other.preSubscribeAuxiliaryPayload == null)) &&
            preSubscribeDelayMs == other.preSubscribeDelayMs
    }

    override fun hashCode(): Int {
        var result = preferredServiceUUIDs.hashCode()
        result = 31 * result + fallbackServiceUUIDs.hashCode()
        result = 31 * result + preferredNotifyUUIDs.hashCode()
        result = 31 * result + preferredWriteUUIDs.hashCode()
        result = 31 * result + nameHintPrefixes.hashCode()
        result = 31 * result + skipMtuRequest.hashCode()
        result = 31 * result + usesRandomAddressPerBoot.hashCode()
        result = 31 * result + allowAnyNotifyCharacteristicFallback.hashCode()
        result = 31 * result + auxiliaryWriteServiceUUIDs.hashCode()
        result = 31 * result + (preSubscribeAuxiliaryPayload?.contentHashCode() ?: 0)
        result = 31 * result + preSubscribeDelayMs
        return result
    }
}

interface ControllerBLETransport {
    val adapterState: BLEAdapterState
    var onDiscoveredDevice: ((BLEDiscoveredDevice) -> Unit)?
    /** All link-scoped callbacks carry the `attemptToken` passed into `connect(...)` so stale events cannot cross sessions. */
    var onConnected: ((attemptToken: Long, deviceName: String, deviceID: String) -> Unit)?
    var onDisconnected: ((attemptToken: Long, reason: String?) -> Unit)?
    var onNotification: ((attemptToken: Long, payload: ByteArray) -> Unit)?
    var onLog: ((String) -> Unit)?

    fun startScan()
    fun stopScan()
    fun connect(deviceID: String?, nameHint: String, profile: ControllerBLEProfile, attemptToken: Long = 0L)
    fun disconnect()
    fun writeWithoutResponse(data: ByteArray)
    fun write(data: ByteArray, preferWithResponse: Boolean) {
        writeWithoutResponse(data)
    }
}

class MockControllerBLETransport : ControllerBLETransport {
    override var adapterState: BLEAdapterState = BLEAdapterState.POWERED_ON
    override var onDiscoveredDevice: ((BLEDiscoveredDevice) -> Unit)? = null
    override var onConnected: ((Long, String, String) -> Unit)? = null
    override var onDisconnected: ((Long, String?) -> Unit)? = null
    override var onNotification: ((Long, ByteArray) -> Unit)? = null
    override var onLog: ((String) -> Unit)? = null

    private val lock = Any()
    private val _writtenFrames = ArrayList<ByteArray>()
    private val _writtenPreferWithResponseModes = ArrayList<Boolean>()
    private var _activeAttemptToken: Long = 0L
    val writtenFrames: List<ByteArray> get() = synchronized(lock) { _writtenFrames.toList() }
    val writtenPreferWithResponseModes: List<Boolean>
        get() = synchronized(lock) { _writtenPreferWithResponseModes.toList() }
    val lastAttemptToken: Long get() = synchronized(lock) { _activeAttemptToken }
    var connectCount: Int = 0
        private set
    var disconnectCount: Int = 0
        private set
    var isConnected: Boolean = false
        private set
    var lastConnectedProfile: ControllerBLEProfile? = null
        private set
    var lastConnectedDeviceID: String? = null
        private set
    var lastConnectedNameHint: String? = null
        private set
    var simulatedDeviceName: String = "YuanQuFOC680"
    var simulatedDeviceID: String = "MOCK-FD-680"
    var onWriteHook: ((ByteArray) -> Unit)? = null
    var onWriteWithModeHook: ((ByteArray, Boolean) -> Unit)? = null

    override fun startScan() {}
    override fun stopScan() {}

    override fun connect(deviceID: String?, nameHint: String, profile: ControllerBLEProfile, attemptToken: Long) {
        val (name, id) = synchronized(lock) {
            connectCount += 1
            isConnected = true
            _activeAttemptToken = attemptToken
            lastConnectedProfile = profile
            lastConnectedDeviceID = deviceID
            lastConnectedNameHint = nameHint
            (if (nameHint.isEmpty()) simulatedDeviceName else nameHint) to (deviceID ?: simulatedDeviceID)
        }
        onConnected?.invoke(attemptToken, name, id)
    }

    override fun disconnect() {
        val (wasConnected, token) = synchronized(lock) {
            val prev = isConnected
            isConnected = false
            disconnectCount += 1
            prev to _activeAttemptToken
        }
        if (wasConnected) {
            onDisconnected?.invoke(token, "主动断开")
        }
    }

    override fun writeWithoutResponse(data: ByteArray) {
        write(data, preferWithResponse = false)
    }

    override fun write(data: ByteArray, preferWithResponse: Boolean) {
        synchronized(lock) {
            _writtenFrames.add(data)
            _writtenPreferWithResponseModes.add(preferWithResponse)
        }
        onWriteHook?.invoke(data)
        onWriteWithModeHook?.invoke(data, preferWithResponse)
    }

    fun simulateNotification(chunk: ByteArray) {
        val token = synchronized(lock) { _activeAttemptToken }
        onNotification?.invoke(token, chunk)
    }

    fun simulateUnexpectedDisconnect(reason: String = "模拟控制器断链") {
        val token = synchronized(lock) {
            isConnected = false
            _activeAttemptToken
        }
        onDisconnected?.invoke(token, reason)
    }

    fun simulateStaleConnected(attemptToken: Long, deviceName: String, deviceID: String) {
        onConnected?.invoke(attemptToken, deviceName, deviceID)
    }

    fun clearRecordedWrites() {
        synchronized(lock) {
            _writtenFrames.clear()
            _writtenPreferWithResponseModes.clear()
        }
    }
}
