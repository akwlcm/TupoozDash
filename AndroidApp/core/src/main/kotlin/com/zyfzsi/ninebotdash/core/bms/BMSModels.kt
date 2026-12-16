// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.bms

import com.zyfzsi.ninebotdash.core.ble.BLEAdapterState
import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Supported smart BLE BMS protection board & metering module families (extensible read-only driver registry).
 * Exact 1:1 Kotlin port of Swift `BMSModels.swift`.
 * Protocol specs reference open-source `patman15/aiobmsble`, `syssi/esphome-*-bms`, & `maibms`.
 */
enum class BMSKind(
    val rawValue: String,
    val displayName: String,
    val shortBadge: String,
    val subtitle: String
) {
    AUTO(
        "auto",
        "自动识别（推荐）",
        "自动",
        "建链后自动探测极空 / 嘉佰达 / 蚂蚁 / 达锂 / 天邦达 / 彦阳 / 蓝宝 / 陆行协议（改蓝牙名亦可识别）"
    ),
    JIKONG(
        "jikong",
        "极空 BMS (JK)",
        "极空",
        "支持极空 JK02 24S 与 32S 主动均衡板（自动识别固件版本偏移）"
    ),
    JBD(
        "jbd",
        "嘉佰达 / 小象 (JBD)",
        "嘉佰达",
        "支持嘉佰达 / 小象 / LLT Power / Overkill 保护板（兼容 0.01A/0.1A 量纲）"
    ),
    ANT(
        "ant",
        "蚂蚁 BMS (ANT)",
        "蚂蚁",
        "自动读取新旧蚂蚁协议，支持 FFE0/FFE1、FFE2/FFE3、FFE4/FFE5 与 FFF0/FFF3-FFF4 备用通道"
    ),
    DALY(
        "daly",
        "达锂 / 百衡 (Daly)",
        "达锂",
        "自动兼容达锂/百衡 Modbus（0xD2 / 0x81）与经典 0xA5 三代协议"
    ),
    TIANPOWER(
        "tianpower",
        "天邦达 (TianPower)",
        "天邦达",
        "支持天邦达（TP_*）智能锂电保护板"
    ),
    YANYANG(
        "yanyang",
        "彦阳 BMS (YYBMS)",
        "彦阳",
        "支持武汉彦阳 YYBMS / Heltec 智能保护板（BLE Modbus RTU 只读协议）"
    ),
    LANBAO(
        "lanbao",
        "蓝宝计量板 (Lanbao)",
        "蓝宝",
        "支持蓝宝（BLUEBABE）FA50 双表蓝牙计量模块（兼容中继 BMS 单体/压差，支持自定义匹配码）"
    ),
    LUXING(
        "luxing",
        "陆行电量计 (LuXing)",
        "陆行",
        "支持陆行（EM2APP / EM02）蓝牙电量计（Modbus RTU 只读协议，兼容中继 BMS 单体与温度）"
    );

    companion object {
        val concreteKinds: List<BMSKind> = listOf(JIKONG, JBD, ANT, DALY, TIANPOWER, YANYANG, LANBAO, LUXING)

        fun fromRaw(raw: String?): BMSKind =
            entries.firstOrNull { it.rawValue == raw } ?: AUTO
    }
}

/** Persisted user configuration for independent Bluetooth Smart BMS / metering module telemetry. */
data class BMSConfig(
    val enabled: Boolean = false,
    val kind: BMSKind = BMSKind.AUTO,
    val deviceNameHint: String = "",
    val preferredDeviceID: String? = null,
    val pollIntervalSec: Double = 3.0,
    val autoConnectOnStream: Boolean = true,
    val usePowerFallbackWhenNoVehicleOrController: Boolean = true,
    val invertCurrentDirection: Boolean = false,
    val lanbaoMatchCode: String = ""
) {
    val isDeviceConfigured: Boolean
        get() = deviceNameHint.trim().isNotEmpty() || !preferredDeviceID.isNullOrBlank()

    fun normalized(): BMSConfig = copy(
        deviceNameHint = deviceNameHint.trim(),
        preferredDeviceID = preferredDeviceID?.trim()?.takeIf { it.isNotEmpty() },
        pollIntervalSec = pollIntervalSec.coerceIn(1.5, 30.0),
        lanbaoMatchCode = lanbaoMatchCode.trim()
    )

    companion object {
        val DEFAULT = BMSConfig()
    }
}

/** Connection lifecycle state for an independent BLE BMS / metering module link. */
sealed class BMSConnectionState {
    data object Disconnected : BMSConnectionState()
    data object Scanning : BMSConnectionState()
    data object Connecting : BMSConnectionState()
    data class Connected(val deviceName: String) : BMSConnectionState()
    data class Reconnecting(val attempt: Int, val reason: String) : BMSConnectionState()
    data class Error(val message: String) : BMSConnectionState()

    val isConnected: Boolean get() = this is Connected
    val isActive: Boolean
        get() = when (this) {
            Scanning, Connecting, is Connected, is Reconnecting -> true
            Disconnected, is Error -> false
        }

    val statusText: String
        get() = when (this) {
            Disconnected -> "未连接"
            Scanning -> "正在搜索附近 BMS / 计量模块…"
            Connecting -> "正在连接 BMS / 计量模块…"
            is Connected -> if (deviceName.isEmpty()) "已连接" else "已连接（$deviceName）"
            is Reconnecting -> "重连中（第 $attempt 次：$reason）"
            is Error -> message
        }
}

/**
 * Normalized live battery telemetry emitted by any smart BMS driver.
 * Sign convention:
 * - [currentAmps]: positive = charging / regen, negative = discharging
 * - [dischargePowerWatts]: positive = motor drive draw, negative = regen / charging
 */
data class BMSTelemetry(
    val socPercent: Int? = null,
    val packVoltageVolts: Double? = null,
    val currentAmps: Double? = null,
    val dischargePowerWatts: Double? = null,
    val peakPowerWatts: Double = 0.0,
    val peakRegenWatts: Double = 0.0,
    val remainingCapacityAh: Double? = null,
    val designCapacityAh: Double? = null,
    val cycleCount: Int? = null,

    val cellCount: Int? = null,
    val cellVoltagesVolts: List<Double> = emptyList(),
    val minCellVolts: Double? = null,
    val maxCellVolts: Double? = null,
    val deltaCellMillivolts: Int? = null,

    val temperaturesC: List<Double> = emptyList(),
    val mosfetTempC: Double? = null,

    val chargeMosfetOn: Boolean? = null,
    val dischargeMosfetOn: Boolean? = null,
    val balancingActive: Boolean? = null,
    val faultCode: Long = 0L,
    val faultSummary: String? = null,

    val detectedKind: BMSKind? = null,
    val detectedProtocolLabel: String? = null,
    val deviceModel: String? = null,
    val firmwareVersion: String? = null,

    val lastUpdatedMs: Long? = null,
    val lastUpdatedUptimeSec: Double? = null
) {
    val hasValidBatteryData: Boolean
        get() = socPercent != null || (packVoltageVolts != null && packVoltageVolts in 10.0..130.0)

    fun withRefreshedDerivedMetrics(): BMSTelemetry {
        var nextPower = dischargePowerWatts
        if (packVoltageVolts != null && currentAmps != null) {
            val p = -(packVoltageVolts * currentAmps)
            nextPower = if (abs(p) < 0.05) 0.0 else p
        }
        var nextMin = minCellVolts
        var nextMax = maxCellVolts
        var nextDelta = deltaCellMillivolts
        if (cellVoltagesVolts.isNotEmpty()) {
            val valid = cellVoltagesVolts.filter { it > 0.5 && it < 5.5 }
            val lo = valid.minOrNull()
            val hi = valid.maxOrNull()
            if (lo != null && hi != null) {
                nextMin = lo
                nextMax = hi
                if (nextDelta == null || nextDelta == 0) {
                    nextDelta = max(0, ((hi - lo) * 1000.0).roundToInt())
                }
            }
        }
        return copy(
            dischargePowerWatts = nextPower,
            minCellVolts = nextMin,
            maxCellVolts = nextMax,
            deltaCellMillivolts = nextDelta
        )
    }

    /**
     * Returns a copy with [currentAmps] and [dischargePowerWatts] flipped when [invert] is true,
     * without mutating raw driver telemetry or clobbering driver-provided cell voltage extremes.
     */
    fun withCurrentPolarity(invert: Boolean): BMSTelemetry {
        val cur = currentAmps
        if (!invert || cur == null) return this
        val flipped = if (cur == 0.0) 0.0 else -cur
        val nextPower = packVoltageVolts?.let { v ->
            val p = -(v * flipped)
            if (abs(p) < 0.05) 0.0 else p
        } ?: dischargePowerWatts
        return copy(currentAmps = flipped, dischargePowerWatts = nextPower)
    }

    fun clearLiveReadings(): BMSTelemetry = copy(
        socPercent = null,
        packVoltageVolts = null,
        currentAmps = null,
        dischargePowerWatts = null,
        peakPowerWatts = 0.0,
        peakRegenWatts = 0.0,
        remainingCapacityAh = null,
        designCapacityAh = null,
        cycleCount = null,
        cellCount = null,
        cellVoltagesVolts = emptyList(),
        minCellVolts = null,
        maxCellVolts = null,
        deltaCellMillivolts = null,
        temperaturesC = emptyList(),
        mosfetTempC = null,
        chargeMosfetOn = null,
        dischargeMosfetOn = null,
        balancingActive = null,
        faultCode = 0L,
        faultSummary = null,
        lastUpdatedMs = null,
        lastUpdatedUptimeSec = null
    )
}

/** A request and notification endpoint belonging to a single GATT service. */
data class BMSBLEChannel(
    val service: String,
    val write: String,
    val notify: String
)

data class BMSBLECharacteristic(
    val uuid: String,
    val canWrite: Boolean,
    val canNotify: Boolean
)

data class BMSBLEEndpoints(
    val write: Int?,
    val notify: Int
)

/** Declarative GATT profile used to discover and bind a BMS BLE peripheral. */
data class BMSBLEProfile(
    val preferredServiceUUIDs: List<String>,
    val fallbackServiceUUIDs: List<String> = emptyList(),
    val preferredNotifyUUIDs: List<String>,
    val preferredWriteUUIDs: List<String>,
    val nameHintPrefixes: List<String> = emptyList(),
    val manufacturerIds: List<Int> = emptyList(),
    val skipMtuRequest: Boolean = true,
    val allowAnyNotifyCharacteristicFallback: Boolean = true,
    val additionalChannels: List<BMSBLEChannel> = emptyList()
) {
    val allCandidateServiceUUIDs: List<String>
        get() {
            val services = ArrayList(preferredServiceUUIDs + fallbackServiceUUIDs)
            for (channel in additionalChannels) {
                if (services.none { BMSChecksum.uuidMatches(it, channel.service) }) {
                    services.add(channel.service)
                }
            }
            return services
        }

    /** Keep characteristic handles distinct even when an adapter uses the same UUID twice. */
    fun endpoints(service: String, characteristics: List<BMSBLECharacteristic>): List<BMSBLEEndpoints> {
        fun indexOfWrite(uuid: String): Int? =
            characteristics.indexOfFirst { it.canWrite && BMSChecksum.uuidMatches(it.uuid, uuid) }.takeIf { it >= 0 }

        fun indexOfNotify(uuid: String): Int? =
            characteristics.indexOfFirst { it.canNotify && BMSChecksum.uuidMatches(it.uuid, uuid) }.takeIf { it >= 0 }

        val primaryService = (preferredServiceUUIDs + fallbackServiceUUIDs).any {
            BMSChecksum.uuidMatches(service, it)
        }
        val preferredNotify = preferredNotifyUUIDs.firstNotNullOfOrNull { indexOfNotify(it) }
        val preferredWrite = preferredWriteUUIDs.firstNotNullOfOrNull { indexOfWrite(it) }
        val matches = ArrayList<BMSBLEEndpoints>()
        if (primaryService && preferredNotify != null && preferredWrite != null) {
            matches.add(BMSBLEEndpoints(write = preferredWrite, notify = preferredNotify))
        }

        val channels = additionalChannels.filter { BMSChecksum.uuidMatches(service, it.service) }
        for (channel in channels) {
            val write = indexOfWrite(channel.write)
            val notify = indexOfNotify(channel.notify)
            if (write != null && notify != null) {
                val pair = BMSBLEEndpoints(write = write, notify = notify)
                if (pair !in matches) matches.add(pair)
            }
        }
        if (matches.isNotEmpty() || !primaryService) return matches

        // Preserve existing generic fallback without borrowing an endpoint from a partial ANT pair
        // or standard GATT infrastructure characteristics (2A05 Service Changed / 2B29 Client Features).
        val legacyIndices = characteristics.indices.filter { i ->
            channels.none {
                BMSChecksum.uuidMatches(characteristics[i].uuid, it.write) ||
                    BMSChecksum.uuidMatches(characteristics[i].uuid, it.notify)
            }
        }
        val fallbackNotify = legacyIndices.firstOrNull {
            characteristics[it].canNotify && !BMSChecksum.uuidMatches(characteristics[it].uuid, "2A05")
        }
        val duplexWrite = preferredWrite?.takeIf { characteristics[it].canNotify }
        val notify = preferredNotify
            ?: (if (allowAnyNotifyCharacteristicFallback) (fallbackNotify ?: duplexWrite) else null)
            ?: return emptyList()
        val write = preferredWrite ?: when {
            characteristics[notify].canWrite -> notify
            else -> legacyIndices.firstOrNull {
                characteristics[it].canWrite && !BMSChecksum.uuidMatches(characteristics[it].uuid, "2B29")
            }
        }
        return listOf(BMSBLEEndpoints(write = write, notify = notify))
    }
}

/** Independent BLE transport channel dedicated to the smart BMS peripheral slot. */
interface BMSBLETransport {
    val adapterState: BLEAdapterState
    var onDiscoveredDevice: ((BLEDiscoveredDevice) -> Unit)?
    var onConnected: ((deviceName: String, deviceID: String, activeServiceUUID: String?) -> Unit)?
    var onDisconnected: ((String?) -> Unit)?
    var onNotification: ((ByteArray) -> Unit)?
    var onLog: ((String) -> Unit)?

    fun startScan()
    fun stopScan()
    fun connect(deviceID: String?, nameHint: String, profile: BMSBLEProfile)
    fun disconnect()
    fun write(data: ByteArray, preferWithResponse: Boolean)
    /** Starts the next endpoint on the same connection. Readiness is reported via [onConnected]. */
    fun tryNextReadChannel(): Boolean = false
}

/** Deterministic offline mock transport for BMS driver/client unit testing and read-only auditing. */
class MockBMSBLETransport : BMSBLETransport {
    override var adapterState: BLEAdapterState = BLEAdapterState.POWERED_ON
    override var onDiscoveredDevice: ((BLEDiscoveredDevice) -> Unit)? = null
    override var onConnected: ((deviceName: String, deviceID: String, activeServiceUUID: String?) -> Unit)? = null
    override var onDisconnected: ((String?) -> Unit)? = null
    override var onNotification: ((ByteArray) -> Unit)? = null
    override var onLog: ((String) -> Unit)? = null

    private val lock = Any()
    private val _writtenFrames = ArrayList<ByteArray>()
    private val _writtenModes = ArrayList<Boolean>()
    val writtenFrames: List<ByteArray> get() = synchronized(lock) { _writtenFrames.toList() }
    val writtenModes: List<Boolean> get() = synchronized(lock) { _writtenModes.toList() }
    var connectCount: Int = 0
        private set
    var disconnectCount: Int = 0
        private set
    var isConnected: Boolean = false
        private set
    var lastConnectedProfile: BMSBLEProfile? = null
        private set
    var simulatedDeviceName: String = "JK-BMS-72V"
    var simulatedDeviceID: String = "MOCK-BMS-01"
    var simulatedServiceUUID: String? = "FFE0"
    var onWriteHook: ((ByteArray, Boolean) -> Unit)? = null
    var onTryNextReadChannel: (() -> Boolean)? = null

    override fun startScan() {}
    override fun stopScan() {}

    override fun connect(deviceID: String?, nameHint: String, profile: BMSBLEProfile) {
        val triple = synchronized(lock) {
            connectCount += 1
            isConnected = true
            lastConnectedProfile = profile
            Triple(
                if (nameHint.isEmpty()) simulatedDeviceName else nameHint,
                deviceID ?: simulatedDeviceID,
                simulatedServiceUUID
            )
        }
        onConnected?.invoke(triple.first, triple.second, triple.third)
    }

    override fun disconnect() {
        val wasConnected = synchronized(lock) {
            val prev = isConnected
            isConnected = false
            disconnectCount += 1
            prev
        }
        if (wasConnected) {
            onDisconnected?.invoke("主动断开")
        }
    }

    override fun write(data: ByteArray, preferWithResponse: Boolean) {
        synchronized(lock) {
            _writtenFrames.add(data.copyOf())
            _writtenModes.add(preferWithResponse)
        }
        onWriteHook?.invoke(data.copyOf(), preferWithResponse)
    }

    override fun tryNextReadChannel(): Boolean = onTryNextReadChannel?.invoke() ?: false

    fun simulateNotification(chunk: ByteArray) {
        onNotification?.invoke(chunk.copyOf())
    }

    fun simulateUnexpectedDisconnect(reason: String = "模拟 BMS 断链") {
        synchronized(lock) { isConnected = false }
        onDisconnected?.invoke(reason)
    }

    fun clearRecordedWrites() {
        synchronized(lock) {
            _writtenFrames.clear()
            _writtenModes.clear()
        }
    }
}

/** Shared pure-Kotlin checksum & binary helpers for all BMS protocols. */
object BMSChecksum {
    /** Reflected LSB-first CRC-16 with configurable polynomial (init `0xFFFF`). */
    fun crc16Reflected(
        bytes: ByteArray,
        polynomial: Int,
        fromIndex: Int = 0,
        toIndex: Int = bytes.size
    ): Int {
        var crc = 0xFFFF
        val poly = polynomial and 0xFFFF
        for (idx in fromIndex until toIndex) {
            crc = crc xor (bytes[idx].toInt() and 0xFF)
            repeat(8) {
                crc = if ((crc and 0x0001) != 0) {
                    (crc ushr 1) xor poly
                } else {
                    crc ushr 1
                }
            }
        }
        return crc and 0xFFFF
    }

    fun crc16Modbus(bytes: ByteArray, fromIndex: Int = 0, toIndex: Int = bytes.size): Int =
        crc16Reflected(bytes, 0xA001, fromIndex, toIndex)

    fun sum8(bytes: ByteArray, fromIndex: Int = 0, toIndex: Int = bytes.size): Int {
        var acc = 0
        for (idx in fromIndex until toIndex) {
            acc += (bytes[idx].toInt() and 0xFF)
        }
        return acc and 0xFF
    }

    fun sum16(bytes: ByteArray, fromIndex: Int = 0, toIndex: Int = bytes.size): Int {
        var acc = 0
        for (idx in fromIndex until toIndex) {
            acc += (bytes[idx].toInt() and 0xFF)
        }
        return acc and 0xFFFF
    }

    fun jbdChecksum(bytes: ByteArray, fromIndex: Int = 0, toIndex: Int = bytes.size): Int {
        var acc = 0
        for (idx in fromIndex until toIndex) {
            acc += (bytes[idx].toInt() and 0xFF)
        }
        return (0x10000 - (acc and 0xFFFF)) and 0xFFFF
    }

    fun readUInt16BE(b: ByteArray, i: Int): Int =
        ((b[i].toInt() and 0xFF) shl 8) or (b[i + 1].toInt() and 0xFF)

    fun readInt16BE(b: ByteArray, i: Int): Int =
        readUInt16BE(b, i).toShort().toInt()

    fun readUInt32BE(b: ByteArray, i: Int): Long =
        ((b[i].toLong() and 0xFF) shl 24) or
            ((b[i + 1].toLong() and 0xFF) shl 16) or
            ((b[i + 2].toLong() and 0xFF) shl 8) or
            (b[i + 3].toLong() and 0xFF)

    fun readInt32BE(b: ByteArray, i: Int): Int =
        readUInt32BE(b, i).toInt()

    fun readUInt16LE(b: ByteArray, i: Int): Int =
        (b[i].toInt() and 0xFF) or ((b[i + 1].toInt() and 0xFF) shl 8)

    fun readInt16LE(b: ByteArray, i: Int): Int =
        readUInt16LE(b, i).toShort().toInt()

    fun readUInt32LE(b: ByteArray, i: Int): Long =
        (b[i].toLong() and 0xFF) or
            ((b[i + 1].toLong() and 0xFF) shl 8) or
            ((b[i + 2].toLong() and 0xFF) shl 16) or
            ((b[i + 3].toLong() and 0xFF) shl 24)

    fun readInt32LE(b: ByteArray, i: Int): Int =
        readUInt32LE(b, i).toInt()

    fun asciiPrintable(b: ByteArray, start: Int, endExclusive: Int): String {
        if (start < 0 || endExclusive > b.size || start >= endExclusive) return ""
        val sb = StringBuilder()
        for (i in start until endExclusive) {
            val v = b[i].toInt() and 0xFF
            if (v < 0x20 || v > 0x7E) break
            sb.append(v.toChar())
        }
        return sb.toString().trim()
    }

    fun normalizeUUID(raw: String): String {
        val u = raw.trim().uppercase()
        return when (u.length) {
            4 -> "0000$u-0000-1000-8000-00805F9B34FB"
            8 -> "$u-0000-1000-8000-00805F9B34FB"
            else -> u
        }
    }

    fun uuidMatches(actual: String, expected: String): Boolean {
        val a = normalizeUUID(actual)
        val e = normalizeUUID(expected)
        return a.isNotEmpty() && a == e
    }
}
