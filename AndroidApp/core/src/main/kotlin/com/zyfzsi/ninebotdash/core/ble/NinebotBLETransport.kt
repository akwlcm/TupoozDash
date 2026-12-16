// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.ble

import com.zyfzsi.ninebotdash.core.battery.XiaohaAdvertisementParser
import com.zyfzsi.ninebotdash.core.battery.XiaohaBatteryReading
import com.zyfzsi.ninebotdash.core.bms.AutoDetectBMSDriver
import com.zyfzsi.ninebotdash.core.bms.BMSChecksum
import com.zyfzsi.ninebotdash.core.bms.BMSDriverRegistry
import com.zyfzsi.ninebotdash.core.bms.LanbaoBMSDriver
import com.zyfzsi.ninebotdash.core.bms.LuxingBMSDriver
import com.zyfzsi.ninebotdash.core.controller.ExternalControllerRegistry
import com.zyfzsi.ninebotdash.core.controller.YanxinBLEConstants
import kotlin.math.abs
import kotlin.math.max

object NinebotNUSConstants {
    const val SERVICE_UUID = "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"
    const val WRITE_CHARACTERISTIC_UUID = "6E400002-B5A3-F393-E0A9-E50E24DCCA9E"
    const val NOTIFY_CHARACTERISTIC_UUID = "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"
    const val CCCD_UUID = "00002902-0000-1000-8000-00805F9B34FB"
}

enum class BLEAdapterState(val rawValue: String) {
    UNKNOWN("unknown"),
    POWERED_ON("poweredOn"),
    POWERED_OFF("poweredOff"),
    UNAUTHORIZED("unauthorized"),
    UNSUPPORTED("unsupported")
}

data class BLEDiscoveredDevice(
    val id: String,
    val name: String,
    val rssi: Int,
    val advertisesNUS: Boolean,
    val advertisedServiceUUIDs: List<String> = emptyList(),
    val manufacturerIds: List<Int> = emptyList(),
    val manufacturerDataHex: String? = null,
    val ninebotAdvertisement: NinebotBLEAdvertisement? = null,
    val isConnectable: Boolean = true,
    val nameSource: NameSource = NameSource.ADVERTISED
) {
    enum class NameSource(val priority: Int) {
        PLACEHOLDER(0),
        CACHED(1),
        ADVERTISED(2)
    }
    private val hasNonNinebotAccessoryAdvertisementEvidence: Boolean
        get() {
            if (advertisedServiceUUIDs.any { raw ->
                    BMSDriverRegistry.allCandidateServiceUUIDs.any { BMSChecksum.uuidMatches(raw, it) } ||
                        ExternalControllerRegistry.allCandidateServiceUUIDs.any { BMSChecksum.uuidMatches(raw, it) }
                }
            ) {
                return true
            }
            if (YanxinBLEConstants.hasManufacturerSignature(manufacturerDataHex)) {
                return true
            }
            return manufacturerIds.any { it in AutoDetectBMSDriver.BLE_PROFILE.manufacturerIds }
        }

    /**
     * Heuristic check for Ninebot 14-char uppercase alphanumeric SN broadcast names
     * (e.g. `N4GSD2501A1234`, `01GX1234567890`).
     *
     * Real Ninebot vehicle SNs are strictly uppercase ASCII letters + digits (containing both),
     * excluding mixed-case accessory names such as `BlueBabeQC6977` / `FarDriver12345` as well
     * as known 14-char uppercase BMS/controller/Xiaoha broadcast prefixes.
     */
    val looksLikeNinebotSN: Boolean
        get() {
            val trimmed = name.trim()
            if (trimmed.length != 14) return false
            var hasUpperLetter = false
            var hasDigit = false
            for (ch in trimmed) {
                when (ch) {
                    in 'A'..'Z' -> hasUpperLetter = true
                    in '0'..'9' -> hasDigit = true
                    else -> return false
                }
            }
            if (!hasUpperLetter || !hasDigit) return false
            return !isKnownNonNinebot14CharName(trimmed)
        }

    val isNinebotCandidate: Boolean
        get() {
            if (ninebotAdvertisement != null || advertisesNUS) return true
            if (!looksLikeNinebotSN) return false
            return !hasNonNinebotAccessoryAdvertisementEvidence
        }

    val supportsOneClickPairing: Boolean
        get() {
            val trimmed = name.trim()
            if (trimmed.isEmpty() ||
                trimmed.startsWith("Ninebot BLE") ||
                trimmed.startsWith("BMS") ||
                trimmed.startsWith("外接控制器") ||
                trimmed.startsWith("Controller BLE") ||
                !isConnectable
            ) {
                return false
            }
            val adv = ninebotAdvertisement
            return if (adv != null) adv.supportsLocalPairing else isNinebotCandidate
        }

    val xiaohaReading: XiaohaBatteryReading?
        get() = XiaohaAdvertisementParser.parse(
            name = name,
            deviceID = id,
            rssi = rssi,
            advertisedServiceUUIDs = advertisedServiceUUIDs
        )

    companion object {
        private val NON_NINEBOT_14_CHAR_PREFIXES = listOf(
            "BLUETOOTH",
            "JKBMS", "JIKONG",
            "JBDBMS", "JIABAIDA", "XIAOXIANG",
            "ANTBMS", "ANTBLE",
            "DALY", "100BALANCE",
            "TIANPWR",
            "YYBMS", "YANYANG", "YYBCU", "HELTEC",
            "FARDRIVER", "LINGBO", "LBMC",
            "APTA8", "APTAUSI", "APTNEO",
            "AUSI", "SUNIU",
            "VITMC", "BLEVIT", "YANXIN"
        )

        private fun isKnownNonNinebot14CharName(upper14: String): Boolean {
            if (XiaohaAdvertisementParser.parse(name = upper14, deviceID = "", rssi = 0) != null) {
                return true
            }
            if (LanbaoBMSDriver.looksLikeLanbaoDeviceName(upper14)) {
                return true
            }
            if (LuxingBMSDriver.looksLikeLuxingDeviceName(upper14)) {
                return true
            }
            return NON_NINEBOT_14_CHAR_PREFIXES.any { upper14.startsWith(it) }
        }
    }
}

data class AccessoryScanSnapshot(
    val devices: List<BLEDiscoveredDevice> = emptyList(),
    val matchingDevices: List<BLEDiscoveredDevice> = emptyList()
)

/**
 * Keeps manual BLE scan discoveries in stable first-seen order while merging split
 * advertisement + scan-response packets and filtering out minor RSSI fluctuations.
 */
class AccessoryScanResults(
    private val matches: (BLEDiscoveredDevice) -> Boolean = { false }
) {
    private val _devices = ArrayList<BLEDiscoveredDevice>()
    private val indices = HashMap<String, Int>()
    private val matchingIndices = ArrayList<Int>()

    val devices: List<BLEDiscoveredDevice>
        get() = _devices.toList()

    val matchingDevices: List<BLEDiscoveredDevice>
        get() = matchingIndices.map { _devices[it] }

    fun snapshot(): AccessoryScanSnapshot = AccessoryScanSnapshot(
        devices = _devices.toList(),
        matchingDevices = matchingIndices.map { _devices[it] }
    )

    fun record(device: BLEDiscoveredDevice): Boolean {
        val index = indices[device.id]
        if (index == null) {
            val newIndex = _devices.size
            indices[device.id] = newIndex
            _devices.add(device)
            if (matches(device)) {
                matchingIndices.add(newIndex)
            }
            return true
        }

        val previous = _devices[index]
        val replaceName = device.name.isNotEmpty() &&
            (previous.name.isEmpty() ||
                device.nameSource == BLEDiscoveredDevice.NameSource.ADVERTISED ||
                device.nameSource.priority > previous.nameSource.priority)
        val rssi = when {
            previous.rssi == 127 -> device.rssi
            device.rssi != 127 && device.rssi != 0 && (previous.rssi == 0 || abs(device.rssi - previous.rssi) >= 5) -> device.rssi
            else -> previous.rssi
        }
        val mergedServiceUuids = previous.advertisedServiceUUIDs + device.advertisedServiceUUIDs.filter {
            !previous.advertisedServiceUUIDs.contains(it)
        }
        val mergedManufacturerIds = previous.manufacturerIds + device.manufacturerIds.filter {
            !previous.manufacturerIds.contains(it)
        }
        val combined = BLEDiscoveredDevice(
            id = previous.id,
            name = if (replaceName) device.name else previous.name,
            rssi = rssi,
            advertisesNUS = previous.advertisesNUS || device.advertisesNUS,
            advertisedServiceUUIDs = mergedServiceUuids,
            manufacturerIds = mergedManufacturerIds,
            manufacturerDataHex = device.manufacturerDataHex?.takeIf { it.isNotBlank() } ?: previous.manufacturerDataHex,
            ninebotAdvertisement = device.ninebotAdvertisement ?: previous.ninebotAdvertisement,
            isConnectable = device.isConnectable,
            nameSource = if (replaceName) device.nameSource else previous.nameSource
        )
        if (combined == previous) return false
        _devices[index] = combined

        val identificationChanged = previous.name != combined.name ||
            previous.advertisedServiceUUIDs != combined.advertisedServiceUUIDs ||
            previous.manufacturerIds != combined.manufacturerIds ||
            previous.manufacturerDataHex != combined.manufacturerDataHex ||
            previous.isNinebotCandidate != combined.isNinebotCandidate
        if (identificationChanged) {
            if (matches(combined)) {
                if (!matchingIndices.contains(index)) {
                    matchingIndices.add(index)
                }
            } else {
                matchingIndices.removeAll { it == index }
            }
        }
        return true
    }
}

interface BLETransport {
    val adapterState: BLEAdapterState
    var onAdapterStateChanged: ((BLEAdapterState) -> Unit)?
    var onDiscoveredDevice: ((BLEDiscoveredDevice) -> Unit)?
    var onConnected: (() -> Unit)?
    var onDisconnected: ((String?) -> Unit)?
    var onNotification: ((ByteArray) -> Unit)?
    var onLog: ((String) -> Unit)?

    fun startScan()
    fun stopScan()
    fun connect(deviceID: String?, snHint: String)
    fun disconnect()
    fun writeWithoutResponse(data: ByteArray)
}

/** Deterministic offline mock transport for unit tests and CI verification. */
class MockBLETransport : BLETransport {
    override var adapterState: BLEAdapterState = BLEAdapterState.POWERED_ON
    override var onAdapterStateChanged: ((BLEAdapterState) -> Unit)? = null
    override var onDiscoveredDevice: ((BLEDiscoveredDevice) -> Unit)? = null
    override var onConnected: (() -> Unit)? = null
    override var onDisconnected: ((String?) -> Unit)? = null
    override var onNotification: ((ByteArray) -> Unit)? = null
    override var onLog: ((String) -> Unit)? = null

    private val lock = Any()
    private val _writtenFrames = ArrayList<ByteArray>()
    val writtenFrames: List<ByteArray> get() = synchronized(lock) { _writtenFrames.toList() }
    var connectCount: Int = 0
        private set
    var disconnectCount: Int = 0
        private set
    var isConnected: Boolean = false
        private set

    var onWriteHook: ((ByteArray) -> Unit)? = null

    override fun startScan() {}
    override fun stopScan() {}

    override fun connect(deviceID: String?, snHint: String) {
        synchronized(lock) {
            connectCount += 1
            isConnected = true
        }
        onConnected?.invoke()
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

    override fun writeWithoutResponse(data: ByteArray) {
        synchronized(lock) { _writtenFrames.add(data) }
        onWriteHook?.invoke(data)
    }

    fun simulateNotification(chunk: ByteArray) {
        onNotification?.invoke(chunk)
    }

    fun simulateUnexpectedDisconnect(reason: String = "模拟蓝牙断链") {
        synchronized(lock) { isConnected = false }
        onDisconnected?.invoke(reason)
    }
}

/** Offline mock Ninebot V2 scooter responder auditing strictly read-only traffic (`0x5B -> 0x5D -> cmd=0x01`). */
class MockNinebotV2VehicleResponder(
    sn: String,
    bleKeyHex: String,
    private val bleName: String = sn
) {
    data class AuditedRequest(
        val board: Int,
        val command: Int,
        val register: Int,
        val counter: Long,
        val payload: ByteArray = ByteArray(0),
        val receivedAtUptimeSec: Double = System.nanoTime() / 1_000_000_000.0
    ) {
        val isHandshake: Boolean get() = command == 0x5B || command == 0x5D
    }

    private val snData: ByteArray = sn.toByteArray(Charsets.US_ASCII)
    private var bleKeyData: ByteArray = NinebotHex.decodeOrNull(bleKeyHex)
        ?: throw NinebotV2CryptoException.InvalidKeyLength(0)
    private val lock = Any()
    private val txLock = Any()
    private var sessionCipher: NinebotV2SessionCipher? = null
    private var pairingCipher: NinebotV2SessionCipher? = null
    private var lastVehicleCounter: Long = 1L
    private var currentSessionAuthParam: ByteArray? = null
    private var pairingProbeCountInSession: Int = 0
    private var pairingReadyEmittedInSession: Boolean = false
    private var pairingReadyProbesInSession: Int = 0
    private var dropAllPairingProbesInCurrentSession: Boolean = false
    private var manualPButtonPressed: Boolean = false

    var authParamToReturn: ByteArray = byteArrayOf(
        0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17,
        0x18, 0x19, 0x1A, 0x1B, 0x1C, 0x1D, 0x1E, 0x1F
    )
    var preCommIndexToReturn: Int = 1
    var preCommExtraTrailingBytes: ByteArray = ByteArray(0)
    var authIndexToReturn: Int = 1
    var corruptAuthMAC: Boolean = false
    var splitAuthIntoChunks: Int = 1
    val dropRegisters = HashSet<Int>()
    var dropAllRequests: Boolean = false
    var dropTFTProjectionCommands: Boolean = false
    var tftAckPayload: ByteArray = ByteArray(0)
    var corruptNextMACCount: Int = 0
    val registerValues = HashMap<Int, ByteArray>()

    /** Opt-in simulation for explicit `0x5C SET_PWD` pairing tests (default OFF). */
    var enablePairingSimulation: Boolean = false
    var pairingReadyDelayProbes: Int = 0
    var autoConfirmButtonAfterReadyProbes: Int? = 1
    var corruptPreReadyPairingReplyCount: Int = 0
    var dropAllPairingProbesForSessions: Int = 0
    var disconnectAfterSetPwdAckOnce: Boolean = false
    @Volatile
    var committedPairingKey: ByteArray? = null
        private set

    fun triggerPButtonPress() {
        synchronized(lock) { manualPButtonPressed = true }
    }

    private val _auditedRequests = ArrayList<AuditedRequest>()
    val auditedRequests: List<AuditedRequest> get() = synchronized(lock) { _auditedRequests.toList() }

    private val _seenCountersPerSession = ArrayList<MutableList<Long>>()
    val seenCountersPerSession: List<List<Long>>
        get() = synchronized(lock) { _seenCountersPerSession.map { it.toList() } }

    init {
        if (bleKeyData.size != 16 && bleKeyData.size != 32) {
            throw NinebotV2CryptoException.InvalidKeyLength(bleKeyData.size)
        }
    }

    fun setRegisterUInt16LE(board: Int, register: Int, value: Int) {
        val key = ((board and 0xFF) shl 8) or (register and 0xFF)
        synchronized(lock) {
            registerValues[key] = byteArrayOf((value and 0xFF).toByte(), ((value ushr 8) and 0xFF).toByte())
        }
    }

    fun setRegisterInt16LE(board: Int, register: Int, value: Int) {
        setRegisterUInt16LE(board, register, value and 0xFFFF)
    }

    fun setRawRegister(board: Int, register: Int, data: ByteArray) {
        val key = ((board and 0xFF) shl 8) or (register and 0xFF)
        synchronized(lock) { registerValues[key] = data.copyOf() }
    }

    fun dropRegister(board: Int, register: Int) {
        val key = ((board and 0xFF) shl 8) or (register and 0xFF)
        synchronized(lock) { dropRegisters.add(key) }
    }

    fun restoreRegister(board: Int, register: Int) {
        val key = ((board and 0xFF) shl 8) or (register and 0xFF)
        synchronized(lock) { dropRegisters.remove(key) }
    }

    fun attach(transport: MockBLETransport) {
        transport.onWriteHook = { wire -> handleIncomingWire(wire, transport) }
    }

    fun injectTFTKeepaliveInquiry(transport: MockBLETransport, board: Int = 0x23, payload: ByteArray = ByteArray(0)) {
        synchronized(txLock) {
            val pair = synchronized(lock) {
                val c = sessionCipher ?: return@synchronized null
                val nextCtr = maxOf(c.rxCounter, c.txCounter, lastVehicleCounter) + 1L
                lastVehicleCounter = nextCtr
                c to nextCtr
            } ?: return
            val wire = pair.first.encryptMockVehicleTFTFrame(board, 0x30, payload, pair.second)
            transport.simulateNotification(wire)
        }
    }

    fun injectTFTStartAck(transport: MockBLETransport, board: Int = 0x23, payload: ByteArray = ByteArray(0)) {
        synchronized(txLock) {
            val pair = synchronized(lock) {
                val c = sessionCipher ?: return@synchronized null
                val nextCtr = maxOf(c.rxCounter, c.txCounter, lastVehicleCounter) + 1L
                lastVehicleCounter = nextCtr
                c to nextCtr
            } ?: return
            val wire = pair.first.encryptMockVehicleTFTFrame(board, 0x00, payload, pair.second)
            transport.simulateNotification(wire)
        }
    }

    fun injectTFTDashboardExit(transport: MockBLETransport, board: Int = 0x23, payload: ByteArray = byteArrayOf(0x00)) {
        synchronized(txLock) {
            val pair = synchronized(lock) {
                val c = sessionCipher ?: return@synchronized null
                val nextCtr = maxOf(c.rxCounter, c.txCounter, lastVehicleCounter) + 1L
                lastVehicleCounter = nextCtr
                c to nextCtr
            } ?: return
            val wire = pair.first.encryptMockVehicleTFTFrame(board, 0xFF, payload, pair.second)
            transport.simulateNotification(wire)
        }
    }

    private fun deliver(frame: ByteArray, chunks: Int, transport: MockBLETransport) {
        val count = max(1, chunks)
        val step = max(1, frame.size / count)
        var idx = 0
        while (idx < frame.size) {
            val end = if (idx + step >= frame.size || idx / step == count - 1) frame.size else (idx + step)
            transport.simulateNotification(frame.copyOfRange(idx, end))
            idx = end
        }
    }

    private fun handleIncomingWire(wire: ByteArray, transport: MockBLETransport) {
        if (wire.size < 13 || (wire[0].toInt() and 0xFF) != 0x5A || (wire[1].toInt() and 0xFF) != 0xA5) return
        val lowSerial = ((wire[wire.size - 2].toInt() and 0xFF) shl 8) or (wire[wire.size - 1].toInt() and 0xFF)

        // 0x5B PRE_COMM (`serial == 0`)
        if (lowSerial == 0) {
            val preCommCipher = NinebotV2SessionCipher().apply { configurePreComm(bleName) }
            val decrypted = try { preCommCipher.decryptFrame(wire) } catch (_: Exception) { return }
            val p = decrypted.plain
            if (p.size < 7 || (p[5].toInt() and 0xFF) != 0x5B) return

            var pairedIdx = 1
            var authParam = authParamToReturn
            var chunks = 1
            var trailing = ByteArray(0)
            synchronized(lock) {
                _auditedRequests.add(AuditedRequest(p[4].toInt() and 0xFF, 0x5B, p[6].toInt() and 0xFF, 0L))
                _seenCountersPerSession.add(ArrayList())
                val nextCipher = NinebotV2SessionCipher()
                nextCipher.activateAuthSession(bleKeyData, authParamToReturn)
                sessionCipher = nextCipher
                if (enablePairingSimulation) {
                    val nextPair = NinebotV2SessionCipher()
                    nextPair.activatePairingSession(bleName, authParamToReturn)
                    pairingCipher = nextPair
                } else {
                    pairingCipher = null
                }
                currentSessionAuthParam = authParamToReturn.copyOf()
                pairingProbeCountInSession = 0
                pairingReadyEmittedInSession = false
                pairingReadyProbesInSession = 0
                if (dropAllPairingProbesForSessions > 0) {
                    dropAllPairingProbesForSessions -= 1
                    dropAllPairingProbesInCurrentSession = true
                } else {
                    dropAllPairingProbesInCurrentSession = false
                }
                lastVehicleCounter = 1L
                pairedIdx = preCommIndexToReturn
                authParam = authParamToReturn.copyOf()
                chunks = max(1, splitAuthIntoChunks)
                trailing = preCommExtraTrailingBytes.copyOf()
            }

            val snPayload = if (trailing.isEmpty()) snData else (snData + trailing)
            val resp5B = preCommCipher.encryptMockVehiclePreCommResponse(
                sourceBoard = p[4].toInt() and 0xFF,
                pairedIndex = pairedIdx,
                authParam = authParam,
                vehicleSN = snPayload
            )
            deliver(resp5B, chunks, transport)
            return
        }

        // Opt-in `0x5C SET_PWD` pairing simulation
        val maybePairCipher = synchronized(lock) { if (enablePairingSimulation) pairingCipher else null }
        if (maybePairCipher != null) {
            val pairDec = try { maybePairCipher.decryptFrame(wire) } catch (_: Exception) { null }
            if (pairDec != null && pairDec.plain.size >= 7 && (pairDec.plain[5].toInt() and 0xFF) == 0x5C) {
                val pp = pairDec.plain
                val lenByte = pp[2].toInt() and 0xFF
                if (7 + lenByte > pp.size) return
                val reqPayload = pp.copyOfRange(7, 7 + lenByte)
                val board = pp[4].toInt() and 0xFF
                val reg = pp[6].toInt() and 0xFF
                synchronized(txLock) {
                    var actionType = 0 // 0=drop, 1=corruptPreReady, 2=reply
                    var statusIdx = 0
                    var replyCtr = pairDec.counter
                    var shouldDisconnectAfter = false
                    var authParamSnap: ByteArray? = null
                    synchronized(lock) {
                        _auditedRequests.add(AuditedRequest(board, 0x5C, reg, pairDec.counter, reqPayload))
                        if (_seenCountersPerSession.isNotEmpty()) {
                            _seenCountersPerSession.last().add(pairDec.counter)
                        }
                        if (dropAllPairingProbesInCurrentSession) {
                            pairingProbeCountInSession += 1
                            actionType = 0
                        } else {
                            pairingProbeCountInSession += 1
                            if (!pairingReadyEmittedInSession && corruptPreReadyPairingReplyCount > 0) {
                                corruptPreReadyPairingReplyCount -= 1
                                replyCtr = maxOf(pairDec.counter, lastVehicleCounter + 1L)
                                lastVehicleCounter = replyCtr
                                actionType = 1
                            } else if (pairingProbeCountInSession <= pairingReadyDelayProbes) {
                                actionType = 0
                            } else {
                                replyCtr = maxOf(pairDec.counter, lastVehicleCounter + 1L)
                                lastVehicleCounter = replyCtr
                                if (!pairingReadyEmittedInSession) {
                                    pairingReadyEmittedInSession = true
                                    pairingReadyProbesInSession = 0
                                    actionType = 2
                                    statusIdx = 0
                                } else {
                                    pairingReadyProbesInSession += 1
                                    val autoLimit = autoConfirmButtonAfterReadyProbes
                                    val confirmedByAuto = autoLimit != null && pairingReadyProbesInSession >= autoLimit
                                    val ap = currentSessionAuthParam
                                    if ((manualPButtonPressed || confirmedByAuto) && reqPayload.size == 32 && ap != null) {
                                        manualPButtonPressed = false
                                        bleKeyData = reqPayload.copyOf()
                                        committedPairingKey = reqPayload.copyOf()
                                        preCommIndexToReturn = 1
                                        maybePairCipher.transitionPairingToAuthSession(reqPayload, ap)
                                        sessionCipher = maybePairCipher
                                        pairingCipher = null
                                        shouldDisconnectAfter = disconnectAfterSetPwdAckOnce
                                        disconnectAfterSetPwdAckOnce = false
                                        authParamSnap = ap.copyOf()
                                        actionType = 2
                                        statusIdx = 1
                                    } else {
                                        actionType = 2
                                        statusIdx = 0
                                    }
                                }
                            }
                        }
                    }

                    when (actionType) {
                        1 -> {
                            val bad = maybePairCipher.encryptMockVehicleSetPasswordResponse(board, 0, replyCtr)
                            if (bad.size >= 6) {
                                bad[bad.size - 4] = (bad[bad.size - 4].toInt() xor 0xFF).toByte()
                            }
                            transport.simulateNotification(bad)
                        }
                        2 -> {
                            val replyCipher = if (statusIdx == 1 && authParamSnap != null) {
                                NinebotV2SessionCipher(replyCtr - 1L, replyCtr - 1L).apply {
                                    setKeyAndAuthParamForTesting(
                                        NinebotV2SessionCipher.bleNameKeyMaterial(bleName),
                                        authParamSnap,
                                        authParamSnap!!
                                    )
                                }
                            } else {
                                maybePairCipher
                            }
                            val resp5C = replyCipher.encryptMockVehicleSetPasswordResponse(board, statusIdx, replyCtr)
                            transport.simulateNotification(resp5C)
                            if (shouldDisconnectAfter) {
                                transport.simulateUnexpectedDisconnect("模拟 P 键确认后瞬断")
                            }
                        }
                    }
                }
                return
            }
        }

        val activeCipher = synchronized(lock) { sessionCipher } ?: return
        val decrypted = try { activeCipher.decryptFrame(wire) } catch (_: Exception) { return }
        val p = decrypted.plain
        if (p.size < 7) return
        val lenByte = p[2].toInt() and 0xFF
        if (7 + lenByte > p.size) return
        val reqPayload = p.copyOfRange(7, 7 + lenByte)
        val board = p[4].toInt() and 0xFF
        val cmd = p[5].toInt() and 0xFF
        val reg = p[6].toInt() and 0xFF

        if (cmd == 0x5D) {
            synchronized(txLock) {
                var authIdx = 1
                var badMAC = false
                var chunks = 1
                var replyCtr = decrypted.counter
                synchronized(lock) {
                    _auditedRequests.add(AuditedRequest(board, cmd, reg, decrypted.counter, reqPayload))
                    if (_seenCountersPerSession.isNotEmpty()) {
                        _seenCountersPerSession.last().add(decrypted.counter)
                    }
                    replyCtr = maxOf(decrypted.counter, lastVehicleCounter + 1L)
                    lastVehicleCounter = replyCtr
                    authIdx = authIndexToReturn
                    badMAC = corruptAuthMAC
                    chunks = max(1, splitAuthIntoChunks)
                }
                val resp5D = activeCipher.encryptMockVehicleAuthResponse(board, authIdx, replyCtr)
                if (badMAC && resp5D.size >= 6) {
                    resp5D[resp5D.size - 4] = (resp5D[resp5D.size - 4].toInt() xor 0xFF).toByte()
                }
                deliver(resp5D, chunks, transport)
            }
            return
        }

        val key = (board shl 8) or reg

        if (cmd == 0x71) {
            synchronized(txLock) {
                var reply = false
                var corrupt = false
                var ackPayload = ByteArray(0)
                var replyCtr = decrypted.counter
                synchronized(lock) {
                    _auditedRequests.add(AuditedRequest(board, cmd, reg, decrypted.counter, reqPayload))
                    if (_seenCountersPerSession.isNotEmpty()) {
                        _seenCountersPerSession.last().add(decrypted.counter)
                    }
                    if (reg == 0x00 && !dropAllRequests && !dropTFTProjectionCommands) {
                        reply = true
                        corrupt = if (corruptNextMACCount > 0) {
                            corruptNextMACCount -= 1
                            true
                        } else {
                            false
                        }
                        ackPayload = tftAckPayload.copyOf()
                        replyCtr = maxOf(decrypted.counter, lastVehicleCounter + 1L)
                        lastVehicleCounter = replyCtr
                    }
                }
                if (!reply) return
                val respWire = activeCipher.encryptMockVehicleTFTFrame(board, reg, ackPayload, replyCtr)
                if (corrupt && respWire.size >= 6) {
                    respWire[respWire.size - 4] = (respWire[respWire.size - 4].toInt() xor 0xFF).toByte()
                }
                transport.simulateNotification(respWire)
            }
            return
        }

        if (cmd == 0x06) {
            // writeNR (no ACK) — record audited frame & monotonic counter without sending any reply
            synchronized(lock) {
                _auditedRequests.add(AuditedRequest(board, cmd, reg, decrypted.counter, reqPayload))
                if (_seenCountersPerSession.isNotEmpty()) {
                    _seenCountersPerSession.last().add(decrypted.counter)
                }
            }
            return
        }

        synchronized(txLock) {
            var drop = false
            var corrupt = false
            var payload = ByteArray(0)
            var replyCtr = decrypted.counter
            synchronized(lock) {
                _auditedRequests.add(AuditedRequest(board, cmd, reg, decrypted.counter, reqPayload))
                if (_seenCountersPerSession.isNotEmpty()) {
                    _seenCountersPerSession.last().add(decrypted.counter)
                }
                if (dropAllRequests || dropRegisters.contains(key)) {
                    drop = true
                } else {
                    corrupt = if (corruptNextMACCount > 0) {
                        corruptNextMACCount -= 1
                        true
                    } else {
                        false
                    }
                    replyCtr = maxOf(decrypted.counter, lastVehicleCounter + 1L)
                    lastVehicleCounter = replyCtr
                    val requestedLen = max(2, if (reqPayload.isNotEmpty()) reqPayload[0].toInt() and 0xFF else 2)
                    payload = registerValues[key] ?: ByteArray(requestedLen)
                }
            }

            if (drop) return
            val respWire = activeCipher.encryptMockVehicleReadResponse(board, reg, payload, replyCtr)
            if (corrupt && respWire.size >= 6) {
                respWire[respWire.size - 4] = (respWire[respWire.size - 4].toInt() xor 0xFF).toByte()
            }
            transport.simulateNotification(respWire)
        }
    }
}

/**
 * Offline mock vehicle responder for short-frame (`0x60/0x05 -> 0x60/0x06`) + SN-bound session verification.
 * Can be attached standalone or alongside [MockNinebotV2VehicleResponder] to simulate dual-stack firmware.
 */
class MockNinebotShortFrameVehicleResponder(sn: String, bleKeyHex: String) {
    data class AuditedRequest(
        val isShortHandshake: Boolean,
        val board: Int,
        val command: Int,
        val register: Int,
        val counter: Int,
        val payload: ByteArray = ByteArray(0)
    )

    private val snData: ByteArray
    private val keyData: ByteArray
    private val lock = Any()
    private var cipher: NinebotSNModeSessionCipher? = null

    var keyStateToReturn: Int = 0
    var authOKToReturn: Int = 1
    var dropShortHandshakeCount: Int = 0
    var dropAllShortHandshakes: Boolean = false
    var includeTLV18InResponse: Boolean = true
    var corruptTLV18InResponse: Boolean = false
    var splitHandshakeIntoChunks: Int = 1
    val dropRegisters = HashSet<Int>()
    var dropAllRequests: Boolean = false
    var dropTFTProjectionCommands: Boolean = false
    var tftAckPayload: ByteArray = ByteArray(0)
    var corruptNextMACCount: Int = 0
    val registerValues = HashMap<Int, ByteArray>()

    private val _auditedRequests = ArrayList<AuditedRequest>()
    private val _seenCountersPerSession = ArrayList<MutableList<Int>>()

    val auditedRequests: List<AuditedRequest>
        get() = synchronized(lock) { _auditedRequests.toList() }

    val seenCountersPerSession: List<List<Int>>
        get() = synchronized(lock) { _seenCountersPerSession.map { it.toList() } }

    init {
        val snBytes = sn.toByteArray(Charsets.US_ASCII)
        val keyBytes = NinebotHex.decodeOrNull(bleKeyHex.trim().lowercase(java.util.Locale.US))
        if (snBytes.isEmpty() || keyBytes == null || keyBytes.size != 16) {
            throw NinebotV2CryptoException.InvalidKeyLength(keyBytes?.size ?: 0)
        }
        this.snData = snBytes
        this.keyData = keyBytes
    }

    fun setRegister(board: Int, register: Int, uint16LE: Int) {
        val regKey = ((board and 0xFF) shl 8) or (register and 0xFF)
        synchronized(lock) {
            registerValues[regKey] = byteArrayOf((uint16LE and 0xFF).toByte(), ((uint16LE ushr 8) and 0xFF).toByte())
        }
    }

    fun attach(toTransport: MockBLETransport, fallbackV2Responder: MockNinebotV2VehicleResponder? = null) {
        val v2Bridge: MockBLETransport? = fallbackV2Responder?.let { v2 ->
            MockBLETransport().also { bridge -> v2.attach(bridge) }
        }
        toTransport.onWriteHook = { wire ->
            val handled = handleIncomingWire(wire, toTransport)
            if (!handled && v2Bridge != null) {
                v2Bridge.onNotification = { chunk -> toTransport.simulateNotification(chunk) }
                v2Bridge.writeWithoutResponse(wire)
            }
        }
    }

    companion object {
        fun buildMock6006(
            sn: ByteArray,
            key: ByteArray,
            nonce8: ByteArray,
            keyState: Int = 0,
            authOK: Int = 1,
            bleBoard: Int = 0x04,
            includeTLV18: Boolean = true,
            corruptTLV18: Boolean = false
        ): ByteArray {
            val parts = ArrayList<ByteArray>()
            parts.add(byteArrayOf(0x0F, 0x01, (keyState and 0xFF).toByte()))
            parts.add(byteArrayOf(0x01, 0x01, (authOK and 0xFF).toByte()))
            parts.add(byteArrayOf(0x14, sn.size.toByte()) + sn)
            if (includeTLV18) {
                val tlv18 = NinebotShortFrameCCM.encrypt(
                    key = key,
                    nonce = nonce8,
                    plaintext = sn,
                    aad = sn,
                    tagLength = 16
                )
                if (corruptTLV18 && tlv18.isNotEmpty()) {
                    tlv18[tlv18.size - 1] = (tlv18[tlv18.size - 1].toInt() xor 0xFF).toByte()
                }
                parts.add(byteArrayOf(0x18, tlv18.size.toByte()) + tlv18)
            }
            parts.add(byteArrayOf(0x02, nonce8.size.toByte()) + nonce8)
            parts.add(byteArrayOf(0x17, sn.size.toByte()) + sn)

            val payloadLen = parts.sumOf { it.size }
            val body = ByteArray(5 + payloadLen)
            body[0] = (payloadLen and 0xFF).toByte()
            body[1] = (bleBoard and 0xFF).toByte()
            body[2] = 0x3E
            body[3] = 0x60
            body[4] = 0x06
            var pos = 5
            for (part in parts) {
                System.arraycopy(part, 0, body, pos, part.size)
                pos += part.size
            }
            val crc = NinebotShortFrameHandshake.checksum(body)
            return byteArrayOf(0x5A, 0xA5.toByte()) + body + crc
        }
    }

    private fun handleIncomingWire(wire: ByteArray, transport: MockBLETransport): Boolean {
        if (wire.size < 9 || (wire[0].toInt() and 0xFF) != 0x5A || (wire[1].toInt() and 0xFF) != 0xA5) {
            return false
        }
        val declaredShortLen = (wire[2].toInt() and 0xFF) + 9
        if (wire.size == declaredShortLen && (wire[5].toInt() and 0xFF) == 0x60 && (wire[6].toInt() and 0xFF) == 0x05) {
            val tlvs = try {
                NinebotShortFrameHandshake.parseTLV(wire.copyOfRange(7, wire.size - 2))
            } catch (_: Exception) {
                return true
            }
            val nonce8 = tlvs[0x02] ?: return true
            val tlv13 = tlvs[0x13] ?: return true
            if (nonce8.size != 8) return true

            val challengeKeyMatches = try {
                val pt = NinebotShortFrameCCM.decrypt(keyData, nonce8, tlv13, ByteArray(0), 16)
                pt != null && pt.size == 6 && (pt[0].toInt() and 0xFF) == 0x0C && (pt[1].toInt() and 0xFF) == 0x04
            } catch (_: Exception) {
                false
            }

            var shouldDrop = false
            var ks = 0
            var ok = 0
            var inc18 = true
            var bad18 = false
            var chunks = 1
            val bleBoard = wire[4].toInt() and 0xFF

            synchronized(lock) {
                _auditedRequests.add(AuditedRequest(true, bleBoard, 0x60, 0x05, 0))
                if (dropAllShortHandshakes) {
                    shouldDrop = true
                } else if (dropShortHandshakeCount > 0) {
                    dropShortHandshakeCount -= 1
                    shouldDrop = true
                } else {
                    ks = keyStateToReturn
                    ok = if (challengeKeyMatches) authOKToReturn else 0
                    inc18 = includeTLV18InResponse
                    bad18 = corruptTLV18InResponse
                    chunks = max(1, splitHandshakeIntoChunks)
                    if (challengeKeyMatches && ks <= 1 && ok == 1 && inc18 && !bad18) {
                        _seenCountersPerSession.add(ArrayList())
                        cipher = NinebotSNModeSessionCipher(snData, keyData)
                    } else {
                        cipher = null
                    }
                }
            }
            if (shouldDrop) return true

            val resp6006 = buildMock6006(
                sn = snData,
                key = keyData,
                nonce8 = nonce8,
                keyState = ks,
                authOK = ok,
                bleBoard = bleBoard,
                includeTLV18 = inc18,
                corruptTLV18 = bad18
            )
            val step = max(1, resp6006.size / chunks)
            var idx = 0
            while (idx < resp6006.size) {
                val end = if (idx + step >= resp6006.size || idx / step == chunks - 1) resp6006.size else idx + step
                transport.simulateNotification(resp6006.copyOfRange(idx, end))
                idx = end
            }
            return true
        }

        val activeCipher = synchronized(lock) { cipher } ?: return false
        val decrypted = try {
            activeCipher.decryptFrame(wire)
        } catch (_: Exception) {
            return false
        }
        val p = decrypted.plain
        if (p.size < 7) return true
        val lenByte = p[2].toInt() and 0xFF
        if (7 + lenByte > p.size) return true
        val reqPayload = p.copyOfRange(7, 7 + lenByte)
        val board = p[4].toInt() and 0xFF
        val cmd = p[5].toInt() and 0xFF
        val reg = p[6].toInt() and 0xFF
        val regKey = (board shl 8) or reg

        if (cmd == 0x71) {
            var reply = false
            var ack = ByteArray(0)
            var corrupt = false
            synchronized(lock) {
                _auditedRequests.add(AuditedRequest(false, board, cmd, reg, decrypted.counter, reqPayload))
                if (_seenCountersPerSession.isNotEmpty()) _seenCountersPerSession.last().add(decrypted.counter)
                if (reg == 0x00 && !dropAllRequests && !dropTFTProjectionCommands) {
                    reply = true
                    ack = tftAckPayload
                    if (corruptNextMACCount > 0) {
                        corruptNextMACCount -= 1
                        corrupt = true
                    }
                }
            }
            if (!reply) return true
            val respWire = activeCipher.encryptMockVehicleTFTFrame(board, reg, ack, decrypted.counter)
            if (corrupt && respWire.size >= 6) {
                respWire[respWire.size - 4] = (respWire[respWire.size - 4].toInt() xor 0xFF).toByte()
            }
            transport.simulateNotification(respWire)
            return true
        }

        if (cmd == 0x06) {
            synchronized(lock) {
                _auditedRequests.add(AuditedRequest(false, board, cmd, reg, decrypted.counter, reqPayload))
                if (_seenCountersPerSession.isNotEmpty()) _seenCountersPerSession.last().add(decrypted.counter)
            }
            return true
        }

        var drop = false
        var corrupt = false
        var payload = ByteArray(0)
        synchronized(lock) {
            _auditedRequests.add(AuditedRequest(false, board, cmd, reg, decrypted.counter, reqPayload))
            if (_seenCountersPerSession.isNotEmpty()) _seenCountersPerSession.last().add(decrypted.counter)
            if (dropAllRequests || dropRegisters.contains(regKey)) {
                drop = true
            } else {
                if (corruptNextMACCount > 0) {
                    corruptNextMACCount -= 1
                    corrupt = true
                }
                val requestedLen = max(2, if (reqPayload.isNotEmpty()) reqPayload[0].toInt() and 0xFF else 2)
                payload = registerValues[regKey] ?: ByteArray(requestedLen)
            }
        }
        if (drop) return true
        val respWire = activeCipher.encryptMockVehicleReadResponse(board, reg, payload, decrypted.counter)
        if (corrupt && respWire.size >= 6) {
            respWire[respWire.size - 4] = (respWire[respWire.size - 4].toInt() xor 0xFF).toByte()
        }
        transport.simulateNotification(respWire)
        return true
    }
}
