// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.ble

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothStatusCodes
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Build
import android.os.ParcelUuid
import android.os.SystemClock
import androidx.core.content.ContextCompat
import com.zyfzsi.ninebotdash.core.battery.XiaohaAdvertisementParser
import com.zyfzsi.ninebotdash.core.battery.XiaohaBatteryReading
import com.zyfzsi.ninebotdash.core.ble.BLEAdapterState
import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import com.zyfzsi.ninebotdash.core.ble.BLETransport
import com.zyfzsi.ninebotdash.core.ble.NinebotBLEAdvertisement
import com.zyfzsi.ninebotdash.core.ble.NinebotDiscoveryEvidence
import com.zyfzsi.ninebotdash.core.ble.NinebotNUSConstants
import com.zyfzsi.ninebotdash.core.bms.AutoDetectBMSDriver
import com.zyfzsi.ninebotdash.core.bms.BMSBLECharacteristic
import com.zyfzsi.ninebotdash.core.bms.BMSBLEProfile
import com.zyfzsi.ninebotdash.core.bms.BMSBLETransport
import com.zyfzsi.ninebotdash.core.bms.BMSDriverRegistry
import com.zyfzsi.ninebotdash.core.controller.ControllerBLEProfile
import com.zyfzsi.ninebotdash.core.controller.ControllerBLETransport
import com.zyfzsi.ninebotdash.core.controller.ExternalControllerRegistry
import com.zyfzsi.ninebotdash.core.controller.YanxinBLEConstants
import java.util.Locale
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import java.util.concurrent.locks.LockSupport
import kotlin.math.max
import kotlin.math.min

/**
 * Pure Android `BluetoothGatt` (`TRANSPORT_LE`) implementation of `:core`'s [BLETransport]
 * targeting Ninebot's Nordic UART Service (`6E400001-B5A3-F393-E0A9-E50E24DCCA9E`).
 *
 * API 26–35 compatibility highlights (incorporating lessons from NinebotEnhance):
 * - Runtime permission branching: API 31+ uses `BLUETOOTH_SCAN` + `BLUETOOTH_CONNECT`,
 *   API 26–30 uses `ACCESS_FINE_LOCATION`.
 * - API 33+ vs legacy `writeCharacteristic` / `writeDescriptor` & `onCharacteristicChanged`
 *   with strict SDK guard so notifications are NEVER double-delivered!
 * - Negotiates `requestMtu(247)` + `CONNECTION_PRIORITY_HIGH` before `discoverServices()`,
 *   and chunks all `WRITE_TYPE_NO_RESPONSE` payloads by `(negotiatedMtu - 3)` on a serial queue.
 */
class AndroidBleTransport(private val appContext: Context) : BLETransport {

    companion object {
        private val NUS_SERVICE_UUID = UUID.fromString(NinebotNUSConstants.SERVICE_UUID)
        private val NUS_WRITE_UUID = UUID.fromString(NinebotNUSConstants.WRITE_CHARACTERISTIC_UUID)
        private val NUS_NOTIFY_UUID = UUID.fromString(NinebotNUSConstants.NOTIFY_CHARACTERISTIC_UUID)
        private val CCCD_UUID = UUID.fromString(NinebotNUSConstants.CCCD_UUID)

        fun requiredPermissions(): Array<String> =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                arrayOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT)
            } else {
                arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)
            }

        fun hasPermissions(context: Context): Boolean = requiredPermissions().all { perm ->
            ContextCompat.checkSelfPermission(context, perm) == PackageManager.PERMISSION_GRANTED
        }

        internal fun matchesSnHint(candidateName: String?, targetSn: String): Boolean {
            val norm = candidateName?.trim()?.uppercase().orEmpty()
            if (norm.isEmpty() || targetSn.isEmpty()) return false
            if (norm == targetSn) return true
            if (norm.contains(targetSn)) return true
            if (norm.length >= 10 && targetSn.startsWith(norm)) return true
            return false
        }

        /**
         * Determines whether a live BLE scan result should trigger (or replace a stalled) GATT connection.
         *
         * Critically, when `fallbackScanWhileConnecting` is active (saved-MAC direct `connectGatt(false)`
         * received no response — common on Android with BLE Static Random addresses like `FD:CC:...` whose
         * address type wasn't cached prior to scanning), a live `ScanResult` for the **same** MAC MUST be
         * allowed to close the stalled GATT handle and reconnect using the fresh scanned `BluetoothDevice`.
         */
        internal fun shouldAcceptScanCandidateForConnect(
            hasActiveGatt: Boolean,
            isGattConnected: Boolean,
            fallbackScanWhileConnecting: Boolean,
            reconnectPendingAfterClose: Boolean,
            advName: String?,
            devName: String?,
            devAddress: String?,
            targetSnHint: String?,
            targetSavedMac: String?
        ): Boolean {
            if (isGattConnected || reconnectPendingAfterClose) return false
            val canConnectNow = !hasActiveGatt || fallbackScanWhileConnecting
            if (!canConnectNow) return false
            val normAddr = devAddress?.trim()?.uppercase().orEmpty()
            val normSaved = targetSavedMac?.trim()?.uppercase().orEmpty()
            val macMatched = normSaved.isNotEmpty() && normAddr == normSaved
            val targetSn = targetSnHint?.trim()?.uppercase().orEmpty()
            val snMatched = targetSn.isNotEmpty() && (
                matchesSnHint(advName, targetSn) || matchesSnHint(devName, targetSn)
            )
            return snMatched || macMatched
        }
    }

    private val worker = Executors.newSingleThreadScheduledExecutor { r ->
        Thread(r, "NinebotDash-BLE").apply { isDaemon = true }
    }
    private val btManager = appContext.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
    private val btAdapter: BluetoothAdapter? get() = btManager?.adapter

    private val discoveredDevices = ConcurrentHashMap<String, BluetoothDevice>()
    private val ninebotDiscoveryEvidence = ConcurrentHashMap<String, NinebotDiscoveryEvidence>()

    @Volatile
    private var activeGatt: BluetoothGatt? = null
    @Volatile
    private var writeChar: BluetoothGattCharacteristic? = null
    @Volatile
    private var notifyChar: BluetoothGattCharacteristic? = null
    @Volatile
    private var negotiatedPayloadMtu: Int = 20
    @Volatile
    private var notifiedReady = false
    @Volatile
    private var servicesDiscoveryStarted = false
    @Volatile
    private var servicesDiscovered = false
    @Volatile
    private var cccdWriteStarted = false
    private var serviceDiscoveryBusyRetries = 0
    private var serviceDiscoveryTimeouts = 0
    private var mtuFallbackFuture: ScheduledFuture<*>? = null
    private var serviceDiscoveryWatchdogFuture: ScheduledFuture<*>? = null
    @Volatile
    private var fallbackScanWhileConnecting = false
    private var savedMacFallbackFuture: ScheduledFuture<*>? = null
    private var standbyReconnectScanStopFuture: ScheduledFuture<*>? = null
    private var standbyReconnectScanUntilMs: Long = 0L
    private var gattConnectTimeoutFuture: ScheduledFuture<*>? = null
    private var deferredReconnectFuture: ScheduledFuture<*>? = null
    @Volatile
    private var deferredReconnectPending = false
    @Volatile
    var connectedDeviceAddress: String? = null
        private set
    @Volatile
    private var isScanning = false
    @Volatile
    private var userScanning = false
    @Volatile
    private var pendingDeviceAddress: String? = null
    @Volatile
    private var pendingSnHint: String? = null
    @Volatile
    private var receiverRegistered = false

    // Independent periodic Xiaoha lithium battery broadcast scanner (respects Android 5-scans/30s throttle)
    @Volatile
    private var xiaohaEnabled = false
    @Volatile
    private var xiaohaIntervalSec = 20.0
    @Volatile
    private var xiaohaBoundPrefix: String? = null
    @Volatile
    private var xiaohaBoundDeviceID: String? = null
    @Volatile
    private var xiaohaWindowActive = false
    @Volatile
    private var xiaohaPausedForBackground = false
    @Volatile
    private var appInBackground = false
    @Volatile
    private var allowBackgroundConnectScan = true
    @Volatile
    private var lowPowerConnectionPriority = false
    private var activeGattLowPowerPriorityApplied: Boolean? = null
    private var controllerGattLowPowerPriorityApplied: Boolean? = null
    private var xiaohaBestInWindow: XiaohaBatteryReading? = null
    private var lastPublishedXiaohaPrefix: String? = null
    private var lastPublishedXiaohaDeviceId: String? = null
    private var lastPublishedXiaohaRssi: Int = Int.MIN_VALUE
    private var lastPublishedXiaohaUptimeSec: Double = 0.0
    private var windowPublishedCurrentPrefix: Boolean = false
    private val xiaohaKnownServiceUuids = LinkedHashSet<ParcelUuid>()
    private var xiaohaCycleFuture: ScheduledFuture<*>? = null
    private var xiaohaStopWindowFuture: ScheduledFuture<*>? = null
    private var currentScanFilterSignature: String? = null

    private sealed class ControllerGattOp {
        class WriteCommand(
            val characteristic: BluetoothGattCharacteristic,
            val chunks: List<ByteArray>,
            val chunkIndex: Int,
            val writeType: Int,
            val isBondOp: Boolean = false
        ) : ControllerGattOp()

        class WriteDescriptor(
            val descriptor: BluetoothGattDescriptor,
            val value: ByteArray,
            val retryCount: Int = 0
        ) : ControllerGattOp()
    }

    // Independent secondary GATT slot for external motor controllers (runs simultaneously with Ninebot NUS)
    @Volatile
    private var controllerGatt: BluetoothGatt? = null
    @Volatile
    private var controllerWriteChar: BluetoothGattCharacteristic? = null
    @Volatile
    private var controllerNotifyChar: BluetoothGattCharacteristic? = null
    @Volatile
    private var controllerProfile: ControllerBLEProfile? = null
    @Volatile
    private var controllerUserScanning = false
    @Volatile
    private var controllerPendingAddress: String? = null
    @Volatile
    private var controllerPendingNameHint: String? = null
    @Volatile
    private var controllerConnectedAddress: String? = null
    @Volatile
    private var controllerNotifiedReady = false
    @Volatile
    private var controllerServicesDiscoveryStarted = false
    @Volatile
    private var controllerServicesDiscovered = false
    @Volatile
    private var controllerCccdWriteStarted = false
    @Volatile
    private var controllerFallbackScanWhileConnecting = false
    @Volatile
    private var controllerClientAttemptToken: Long = 0L
    private val knownNusDeviceAddresses = ConcurrentHashMap.newKeySet<String>()
    private var controllerServiceDiscoveryBusyRetries = 0
    private var controllerServiceDiscoveryTimeouts = 0
    private var controllerSavedMacFallbackFuture: ScheduledFuture<*>? = null
    private var controllerServiceDiscoveryWatchdogFuture: ScheduledFuture<*>? = null
    private var controllerPreSubscribeFuture: ScheduledFuture<*>? = null
    private var controllerSetupWatchdogFuture: ScheduledFuture<*>? = null
    private var controllerOpTimeoutFuture: ScheduledFuture<*>? = null
    private var controllerCccdRetryFuture: ScheduledFuture<*>? = null
    private val controllerOpQueue = ArrayDeque<ControllerGattOp>()
    private var controllerActiveOp: ControllerGattOp? = null
    private var controllerPendingEnableNotify: (() -> Unit)? = null
    private var controllerBondDelayMs: Long = 120L

    private inner class ControllerChannelAdapter : ControllerBLETransport {
        override val adapterState: BLEAdapterState
            get() = this@AndroidBleTransport.adapterState
        override var onDiscoveredDevice: ((BLEDiscoveredDevice) -> Unit)? = null
        override var onConnected: ((attemptToken: Long, deviceName: String, deviceID: String) -> Unit)? = null
        override var onDisconnected: ((attemptToken: Long, reason: String?) -> Unit)? = null
        override var onNotification: ((attemptToken: Long, payload: ByteArray) -> Unit)? = null
        override var onLog: ((String) -> Unit)? = null

        override fun startScan() {
            worker.execute {
                controllerUserScanning = true
                emitConnectedControllerDevicesOnWorker()
                syncUnderlyingScanOnWorker()
            }
        }

        override fun stopScan() {
            worker.execute {
                controllerUserScanning = false
                syncUnderlyingScanOnWorker()
            }
        }

        override fun connect(deviceID: String?, nameHint: String, profile: ControllerBLEProfile, attemptToken: Long) {
            worker.execute {
                val cleanId = deviceID?.trim()?.uppercase()?.takeIf { it.isNotEmpty() }
                val cleanName = nameHint.trim().takeIf { it.isNotEmpty() }
                controllerClientAttemptToken = attemptToken
                if (isNinebotDeviceCandidate(cleanId, cleanName)) {
                    controllerChannelAdapter.onLog?.invoke("已拦截外接控制器连接请求：目标疑似九号车辆主蓝牙")
                    cleanupControllerGatt(closeGatt = true)
                    controllerChannelAdapter.onDisconnected?.invoke(attemptToken, "不可将九号车辆主蓝牙作为外接控制器连接")
                    return@execute
                }
                cleanupControllerGatt(closeGatt = true)
                controllerProfile = profile
                controllerPendingAddress = cleanId
                controllerPendingNameHint = cleanName
                attemptControllerConnectOnWorker()
            }
        }

        override fun disconnect() {
            worker.execute {
                controllerPendingAddress = null
                controllerPendingNameHint = null
                controllerProfile = null
                cleanupControllerGatt(closeGatt = true)
                syncUnderlyingScanOnWorker()
            }
        }

        @SuppressLint("MissingPermission")
        override fun writeWithoutResponse(data: ByteArray) {
            write(data, preferWithResponse = false)
        }

        @SuppressLint("MissingPermission")
        override fun write(data: ByteArray, preferWithResponse: Boolean) {
            worker.execute {
                val gatt = controllerGatt ?: return@execute
                val ch = controllerWriteChar ?: return@execute
                if (data.isEmpty() || !controllerNotifiedReady || !hasPermissions(appContext)) return@execute
                val writeType = resolveControllerWriteType(ch, preferWithResponse)
                val maxChunk = 20
                val chunks = ArrayList<ByteArray>()
                var offset = 0
                while (offset < data.size) {
                    val end = min(offset + maxChunk, data.size)
                    val chunk = if (offset == 0 && end == data.size) data.copyOf() else data.copyOfRange(offset, end)
                    chunks.add(chunk)
                    offset = end
                }
                enqueueControllerOpOnWorker(
                    gatt,
                    ControllerGattOp.WriteCommand(
                        characteristic = ch,
                        chunks = chunks,
                        chunkIndex = 0,
                        writeType = writeType,
                        isBondOp = false
                    )
                )
            }
        }
    }

    private val controllerChannelAdapter = ControllerChannelAdapter()
    val controllerChannel: ControllerBLETransport get() = controllerChannelAdapter

    private data class BmsResolvedChannel(
        val serviceUuid: String,
        val writeChar: BluetoothGattCharacteristic?,
        val notifyChar: BluetoothGattCharacteristic
    )

    // Independent tertiary GATT slot for smart BMS protection boards (runs simultaneously with Ninebot NUS & controller)
    @Volatile
    private var bmsGatt: BluetoothGatt? = null
    @Volatile
    private var bmsWriteChar: BluetoothGattCharacteristic? = null
    @Volatile
    private var bmsNotifyChar: BluetoothGattCharacteristic? = null
    @Volatile
    private var bmsActiveServiceUuid: String? = null
    @Volatile
    private var bmsProfile: BMSBLEProfile? = null
    @Volatile
    private var bmsUserScanning = false
    @Volatile
    private var bmsPendingAddress: String? = null
    @Volatile
    private var bmsPendingNameHint: String? = null
    @Volatile
    private var bmsConnectedAddress: String? = null
    @Volatile
    private var bmsNotifiedReady = false
    @Volatile
    private var bmsActiveNotifyEnabled = false
    @Volatile
    private var bmsServicesDiscoveryStarted = false
    @Volatile
    private var bmsServicesDiscovered = false
    @Volatile
    private var bmsCccdWriteStarted = false
    @Volatile
    private var bmsFallbackScanWhileConnecting = false
    private val bmsRemainingChannels = ArrayDeque<BmsResolvedChannel>()
    private var bmsServiceDiscoveryBusyRetries = 0
    private var bmsServiceDiscoveryTimeouts = 0
    private var bmsSavedMacFallbackFuture: ScheduledFuture<*>? = null
    private var bmsServiceDiscoveryWatchdogFuture: ScheduledFuture<*>? = null
    private var bmsSetupTimeoutFuture: ScheduledFuture<*>? = null
    private var bmsCccdRetryFuture: ScheduledFuture<*>? = null

    private inner class BmsChannelAdapter : BMSBLETransport {
        override val adapterState: BLEAdapterState
            get() = this@AndroidBleTransport.adapterState
        override var onDiscoveredDevice: ((BLEDiscoveredDevice) -> Unit)? = null
        override var onConnected: ((deviceName: String, deviceID: String, activeServiceUUID: String?) -> Unit)? = null
        override var onDisconnected: ((String?) -> Unit)? = null
        override var onNotification: ((ByteArray) -> Unit)? = null
        override var onLog: ((String) -> Unit)? = null

        override fun startScan() {
            worker.execute {
                bmsUserScanning = true
                emitConnectedBmsDevicesOnWorker()
                syncUnderlyingScanOnWorker()
            }
        }

        override fun stopScan() {
            worker.execute {
                bmsUserScanning = false
                syncUnderlyingScanOnWorker()
            }
        }

        override fun connect(deviceID: String?, nameHint: String, profile: BMSBLEProfile) {
            worker.execute {
                cleanupBmsGatt(closeGatt = true)
                bmsProfile = profile
                bmsPendingAddress = deviceID?.trim()?.uppercase()?.takeIf { it.isNotEmpty() }
                bmsPendingNameHint = nameHint.trim().takeIf { it.isNotEmpty() }
                attemptBmsConnectOnWorker()
            }
        }

        override fun disconnect() {
            worker.execute {
                bmsPendingAddress = null
                bmsPendingNameHint = null
                bmsProfile = null
                cleanupBmsGatt(closeGatt = true)
                syncUnderlyingScanOnWorker()
            }
        }

        override fun tryNextReadChannel(): Boolean {
            if (Thread.currentThread().name == "NinebotDash-BLE") {
                return tryNextBmsReadChannelOnWorker()
            }
            return runCatching {
                worker.submit<Boolean> { tryNextBmsReadChannelOnWorker() }.get(2, TimeUnit.SECONDS)
            }.getOrDefault(false)
        }

        @SuppressLint("MissingPermission")
        override fun write(data: ByteArray, preferWithResponse: Boolean) {
            worker.execute {
                val gatt = bmsGatt ?: return@execute
                val ch = bmsWriteChar ?: return@execute
                if (!bmsNotifiedReady || !hasPermissions(appContext)) return@execute
                val maxChunk = 20
                var offset = 0
                while (offset < data.size) {
                    val end = min(offset + maxChunk, data.size)
                    val chunk = if (offset == 0 && end == data.size) data else data.copyOfRange(offset, end)
                    writeBmsCharCompat(gatt, ch, chunk, preferWithResponse)
                    offset = end
                    if (offset < data.size) {
                        LockSupport.parkNanos(12_000_000L)
                    }
                }
            }
        }
    }

    private val bmsChannelAdapter = BmsChannelAdapter()
    val bmsChannel: BMSBLETransport get() = bmsChannelAdapter

    override val adapterState: BLEAdapterState
        get() {
            val adapter = btAdapter ?: return BLEAdapterState.UNSUPPORTED
            if (!hasPermissions(appContext)) return BLEAdapterState.UNAUTHORIZED
            return if (adapter.isEnabled) BLEAdapterState.POWERED_ON else BLEAdapterState.POWERED_OFF
        }

    override var onAdapterStateChanged: ((BLEAdapterState) -> Unit)? = null
    override var onDiscoveredDevice: ((BLEDiscoveredDevice) -> Unit)? = null
    var onXiaohaReading: ((XiaohaBatteryReading) -> Unit)? = null
    override var onConnected: (() -> Unit)? = null
    var onConnectedDeviceAddress: ((String) -> Unit)? = null
    override var onDisconnected: ((String?) -> Unit)? = null
    override var onNotification: ((ByteArray) -> Unit)? = null
    override var onLog: ((String) -> Unit)? = null

    private val btStateReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action != BluetoothAdapter.ACTION_STATE_CHANGED) return
            val state = adapterState
            onAdapterStateChanged?.invoke(state)
            if (state != BLEAdapterState.POWERED_ON) {
                worker.execute {
                    stopXiaohaCycleOnWorker()
                    cleanupGatt(closeGatt = true)
                    cleanupControllerGatt(closeGatt = true)
                    cleanupBmsGatt(closeGatt = true)
                    onDisconnected?.invoke("系统蓝牙已关闭")
                    controllerChannelAdapter.onDisconnected?.invoke(controllerClientAttemptToken, "系统蓝牙已关闭")
                    bmsChannelAdapter.onDisconnected?.invoke("系统蓝牙已关闭")
                }
            } else {
                worker.execute {
                    if (xiaohaEnabled && !xiaohaPausedForBackground) {
                        rebuildXiaohaCycleOnWorker(fireImmediately = true)
                    }
                    syncUnderlyingScanOnWorker()
                }
            }
        }
    }

    init {
        registerStateReceiver()
    }

    private fun registerStateReceiver() {
        if (receiverRegistered) return
        val filter = IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED)
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                appContext.registerReceiver(btStateReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                appContext.registerReceiver(btStateReceiver, filter)
            }
            receiverRegistered = true
        }
    }

    fun release() {
        worker.execute { stopXiaohaCycleOnWorker() }
        disconnect()
        controllerChannelAdapter.disconnect()
        bmsChannelAdapter.disconnect()
        if (receiverRegistered) {
            runCatching { appContext.unregisterReceiver(btStateReceiver) }
            receiverRegistered = false
        }
        worker.shutdown()
    }

    override fun startScan() {
        worker.execute {
            ninebotDiscoveryEvidence.clear()
            userScanning = true
            emitConnectedGattDevicesOnWorker()
            syncUnderlyingScanOnWorker()
        }
    }

    override fun stopScan() {
        worker.execute {
            userScanning = false
            syncUnderlyingScanOnWorker()
        }
    }

    /**
     * Configures periodic passive BLE burst scanning for Xiaoha lithium battery broadcasts (`HBB...SOCxxx`).
     * Works whether Ninebot vehicle BLE is connected or not; enforces >= 15s interval to stay safely below
     * Android's 5-scans-per-30s system throttle.
     */
    fun configureXiaohaScan(
        enabled: Boolean,
        intervalSec: Double,
        boundPrefix: String?,
        boundDeviceID: String?
    ) {
        worker.execute {
            val newPrefix = boundPrefix?.trim()?.uppercase()?.takeIf { it.isNotEmpty() }
            val newDeviceID = boundDeviceID?.trim()?.uppercase()?.takeIf { it.isNotEmpty() }
            val bindingChanged = (xiaohaBoundPrefix != newPrefix) || (xiaohaBoundDeviceID != newDeviceID)

            xiaohaEnabled = enabled
            xiaohaIntervalSec = intervalSec.coerceIn(15.0, 60.0)
            xiaohaBoundPrefix = newPrefix
            xiaohaBoundDeviceID = newDeviceID
            if (!enabled || bindingChanged) {
                lastPublishedXiaohaPrefix = null
                lastPublishedXiaohaDeviceId = null
                lastPublishedXiaohaRssi = Int.MIN_VALUE
                lastPublishedXiaohaUptimeSec = 0.0
                windowPublishedCurrentPrefix = false
            }
            if (enabled && !xiaohaPausedForBackground) {
                rebuildXiaohaCycleOnWorker(fireImmediately = true)
            } else {
                stopXiaohaCycleOnWorker()
            }
        }
    }

    fun setAppBackgroundState(
        inBackground: Boolean,
        pauseXiaoha: Boolean,
        allowBackgroundConnectScan: Boolean = true,
        lowPowerConnectionPriority: Boolean = false
    ) {
        worker.execute {
            val prevPaused = xiaohaPausedForBackground
            val bgChanged = appInBackground != inBackground
            val allowScanChanged = this.allowBackgroundConnectScan != allowBackgroundConnectScan
            val priorityChanged = this.lowPowerConnectionPriority != lowPowerConnectionPriority
            appInBackground = inBackground
            xiaohaPausedForBackground = pauseXiaoha
            this.allowBackgroundConnectScan = allowBackgroundConnectScan
            this.lowPowerConnectionPriority = lowPowerConnectionPriority

            if (!inBackground) {
                standbyReconnectScanStopFuture?.cancel(false)
                standbyReconnectScanStopFuture = null
                standbyReconnectScanUntilMs = 0L
            } else if (!allowBackgroundConnectScan &&
                fallbackScanWhileConnecting &&
                connectedDeviceAddress == null &&
                standbyReconnectScanUntilMs == 0L
            ) {
                armStandbyReconnectScanWindowOnWorker()
            }

            if (priorityChanged) {
                applyConnectionPriorityOnWorker()
            }

            if (pauseXiaoha) {
                stopXiaohaCycleOnWorker()
            } else if (xiaohaEnabled && (prevPaused || xiaohaCycleFuture == null)) {
                rebuildXiaohaCycleOnWorker(fireImmediately = true)
                if (bgChanged || allowScanChanged) {
                    syncUnderlyingScanOnWorker()
                }
            } else if (bgChanged || allowScanChanged) {
                if (!inBackground && xiaohaEnabled && bgChanged) {
                    beginXiaohaWindowOnWorker()
                } else {
                    syncUnderlyingScanOnWorker()
                }
            } else if (xiaohaWindowActive) {
                syncUnderlyingScanOnWorker()
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun applyConnectionPriorityOnWorker(allowRetry: Boolean = true) {
        if (!hasPermissions(appContext)) return
        val desiredLowPower = lowPowerConnectionPriority
        val targetPriority = if (desiredLowPower) {
            BluetoothGatt.CONNECTION_PRIORITY_BALANCED
        } else {
            BluetoothGatt.CONNECTION_PRIORITY_HIGH
        }
        var needsRetry = false
        val gatt = activeGatt
        if (gatt != null && connectedDeviceAddress != null && activeGattLowPowerPriorityApplied != desiredLowPower) {
            val accepted = runCatching { gatt.requestConnectionPriority(targetPriority) }.getOrDefault(false)
            if (accepted) {
                activeGattLowPowerPriorityApplied = desiredLowPower
            } else {
                needsRetry = true
            }
        }
        val ctrlGatt = controllerGatt
        val skipMtu = controllerProfile?.skipMtuRequest ?: true
        if (ctrlGatt != null && controllerConnectedAddress != null && !skipMtu &&
            controllerGattLowPowerPriorityApplied != desiredLowPower
        ) {
            val accepted = runCatching { ctrlGatt.requestConnectionPriority(targetPriority) }.getOrDefault(false)
            if (accepted) {
                controllerGattLowPowerPriorityApplied = desiredLowPower
            } else {
                needsRetry = true
            }
        }
        if (needsRetry && allowRetry) {
            worker.schedule({ applyConnectionPriorityOnWorker(allowRetry = false) }, 600L, TimeUnit.MILLISECONDS)
        }
    }

    fun triggerXiaohaScanNow() {
        worker.execute {
            if (xiaohaEnabled && !xiaohaPausedForBackground) {
                beginXiaohaWindowOnWorker()
            }
        }
    }

    override fun connect(deviceID: String?, snHint: String) {
        worker.execute {
            cleanupGatt(closeGatt = true)
            pendingDeviceAddress = deviceID?.trim()?.uppercase()?.takeIf { it.isNotEmpty() }
            pendingSnHint = snHint.trim().uppercase()
            attemptConnectOnWorker()
        }
    }

    override fun disconnect() {
        worker.execute {
            pendingDeviceAddress = null
            pendingSnHint = null
            cleanupGatt(closeGatt = true)
            syncUnderlyingScanOnWorker()
        }
    }

    @SuppressLint("MissingPermission")
    override fun writeWithoutResponse(data: ByteArray) {
        worker.execute {
            val gatt = activeGatt ?: return@execute
            val ch = writeChar ?: return@execute
            if (!hasPermissions(appContext)) return@execute

            val maxChunk = max(20, negotiatedPayloadMtu)
            var offset = 0
            while (offset < data.size) {
                val end = min(offset + maxChunk, data.size)
                val chunk = if (offset == 0 && end == data.size) data else data.copyOfRange(offset, end)
                writeCharCompat(gatt, ch, chunk)
                offset = end
                if (offset < data.size) {
                    // Brief pacing between ATT fragments so Android's GATT stack doesn't drop consecutive No-Response writes
                    LockSupport.parkNanos(12_000_000L)
                }
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun emitConnectedGattDevicesOnWorker() {
        val adapter = btAdapter ?: return
        if (!adapter.isEnabled || !hasPermissions(appContext)) return
        val connected = runCatching { btManager?.getConnectedDevices(BluetoothProfile.GATT) }.getOrNull().orEmpty()
        for (dev in connected) {
            val name = runCatching { dev.name }.getOrNull()?.trim().orEmpty()
            discoveredDevices[dev.address] = dev
            onDiscoveredDevice?.invoke(
                BLEDiscoveredDevice(
                    id = dev.address,
                    name = name.ifEmpty { "Ninebot BLE (系统已连)" },
                    rssi = 0,
                    advertisesNUS = true,
                    advertisedServiceUUIDs = listOf(NinebotNUSConstants.SERVICE_UUID)
                )
            )
        }
    }

    @SuppressLint("MissingPermission")
    private fun findConnectedNinebotDeviceOnWorker(excludingAddress: String? = null): BluetoothDevice? {
        val targetSn = pendingSnHint
        if (targetSn.isNullOrEmpty() || !hasPermissions(appContext)) return null
        val gattConnected = runCatching { btManager?.getConnectedDevices(BluetoothProfile.GATT) }.getOrNull().orEmpty()
            .filter { it.address != excludingAddress }
        for (dev in gattConnected) {
            discoveredDevices[dev.address] = dev
        }
        gattConnected.firstOrNull { dev ->
            matchesSnHint(runCatching { dev.name }.getOrNull(), targetSn)
        }?.let { return it }

        val bonded = runCatching { btAdapter?.bondedDevices }.getOrNull().orEmpty()
            .filter { it.address != excludingAddress }
        return bonded.firstOrNull { dev ->
            runCatching { dev.name }.getOrNull()?.trim()?.uppercase() == targetSn
        }
    }

    @SuppressLint("MissingPermission")
    private fun attemptConnectOnWorker() {
        val adapter = btAdapter
        if (adapter == null) {
            onDisconnected?.invoke("当前设备不支持 BLE")
            return
        }
        if (!hasPermissions(appContext)) {
            onLog?.invoke("未授予蓝牙扫描/连接权限，无法直连车辆")
            onDisconnected?.invoke("未授予蓝牙权限")
            return
        }
        if (!adapter.isEnabled) {
            onLog?.invoke("系统蓝牙未开启，等待开启后重试…")
            onDisconnected?.invoke("系统蓝牙已关闭")
            return
        }

        // 1. Direct connect by saved MAC address (prefer live scanned instance if already cached this session)
        val savedMac = pendingDeviceAddress
        if (savedMac != null && BluetoothAdapter.checkBluetoothAddress(savedMac)) {
            val dev = discoveredDevices[savedMac] ?: runCatching { adapter.getRemoteDevice(savedMac) }.getOrNull()
            if (dev != null) {
                onLog?.invoke("通过已记住的设备地址 ($savedMac) 直连九号蓝牙…")
                initiateGattConnection(dev, isSavedMacAttempt = true)
                return
            }
        }

        // 2. Check OS-connected GATT / bonded devices matching SN (works even if scooter stopped advertising)
        val connectedMatch = findConnectedNinebotDeviceOnWorker()
        if (connectedMatch != null) {
            val label = runCatching { connectedMatch.name }.getOrNull()?.takeIf { it.isNotBlank() } ?: connectedMatch.address
            onLog?.invoke("发现系统已连/已配对的九号蓝牙设备 ($label · ${connectedMatch.address})，直接建链…")
            initiateGattConnection(connectedMatch, isSavedMacAttempt = false)
            return
        }

        // 3. Match cached scan result by SN broadcast name
        val targetSn = pendingSnHint
        if (!targetSn.isNullOrEmpty()) {
            val cached = discoveredDevices.values.firstOrNull {
                matchesSnHint(runCatching { it.name }.getOrNull(), targetSn)
            }
            if (cached != null) {
                initiateGattConnection(cached, isSavedMacAttempt = false)
                return
            }
            onLog?.invoke("正在扫描广播名为 $targetSn 的九号车辆…")
            syncUnderlyingScanOnWorker()
        }
    }

    private val needsScanForNinebotConnect: Boolean
        get() = ((activeGatt == null && !deferredReconnectPending) || fallbackScanWhileConnecting) &&
            (!pendingSnHint.isNullOrEmpty() || !pendingDeviceAddress.isNullOrEmpty())

    private val needsScanForControllerConnect: Boolean
        get() = (controllerGatt == null || controllerFallbackScanWhileConnecting) &&
            (!controllerPendingNameHint.isNullOrEmpty() || !controllerPendingAddress.isNullOrEmpty())

    private val needsScanForBmsConnect: Boolean
        get() = (bmsGatt == null || bmsFallbackScanWhileConnecting) &&
            (!bmsPendingNameHint.isNullOrEmpty() || !bmsPendingAddress.isNullOrEmpty())

    private fun rebuildXiaohaCycleOnWorker(fireImmediately: Boolean) {
        xiaohaCycleFuture?.cancel(false)
        xiaohaCycleFuture = null
        if (!xiaohaEnabled || xiaohaPausedForBackground) return
        val intervalMs = (xiaohaIntervalSec * 1000.0).toLong().coerceAtLeast(15_000L)
        val initialDelayMs = if (fireImmediately) 0L else intervalMs
        xiaohaCycleFuture = worker.scheduleAtFixedRate(
            { runCatching { beginXiaohaWindowOnWorker() } },
            initialDelayMs,
            intervalMs,
            TimeUnit.MILLISECONDS
        )
    }

    private fun stopXiaohaCycleOnWorker() {
        xiaohaCycleFuture?.cancel(false)
        xiaohaCycleFuture = null
        endXiaohaWindowOnWorker()
    }

    private fun publishXiaohaReadingOnWorker(reading: XiaohaBatteryReading) {
        lastPublishedXiaohaPrefix = reading.devicePrefix
        lastPublishedXiaohaDeviceId = reading.deviceID
        lastPublishedXiaohaRssi = reading.rssi
        lastPublishedXiaohaUptimeSec = reading.observedUptimeSec
        onXiaohaReading?.invoke(reading)
    }

    private fun shouldAcceptUnboundXiaohaCandidate(candidate: XiaohaBatteryReading, nowSec: Double): Boolean {
        val currentPrefix = lastPublishedXiaohaPrefix ?: return true
        if (candidate.devicePrefix == currentPrefix) return true
        if (candidate.rssi < -72) return false
        val oldMissingLongEnough = (nowSec - lastPublishedXiaohaUptimeSec) > 60.0
        val clearlyCloser = candidate.rssi >= (lastPublishedXiaohaRssi + 8)
        return oldMissingLongEnough || clearlyCloser
    }

    private fun beginXiaohaWindowOnWorker() {
        if (!xiaohaEnabled || xiaohaPausedForBackground) return
        val adapter = btAdapter ?: return
        if (!adapter.isEnabled || !hasPermissions(appContext)) return
        xiaohaStopWindowFuture?.cancel(false)
        xiaohaBestInWindow = null
        windowPublishedCurrentPrefix = false
        xiaohaWindowActive = true
        syncUnderlyingScanOnWorker()
        xiaohaStopWindowFuture = worker.schedule(
            { runCatching { endXiaohaWindowOnWorker() } },
            4_000L,
            TimeUnit.MILLISECONDS
        )
    }

    private fun endXiaohaWindowOnWorker() {
        xiaohaStopWindowFuture?.cancel(false)
        xiaohaStopWindowFuture = null
        val wasActive = xiaohaWindowActive
        val candidate = xiaohaBestInWindow
        val publishedCurrent = windowPublishedCurrentPrefix
        xiaohaWindowActive = false
        xiaohaBestInWindow = null
        windowPublishedCurrentPrefix = false

        val hasExplicitBind = !xiaohaBoundPrefix.isNullOrEmpty() || !xiaohaBoundDeviceID.isNullOrEmpty()
        if (wasActive && !hasExplicitBind && !publishedCurrent && candidate != null) {
            val nowSec = SystemClock.elapsedRealtimeNanos() / 1_000_000_000.0
            if (shouldAcceptUnboundXiaohaCandidate(candidate, nowSec)) {
                publishXiaohaReadingOnWorker(candidate)
            }
        }
        syncUnderlyingScanOnWorker()
    }

    @SuppressLint("MissingPermission")
    private fun syncUnderlyingScanOnWorker() {
        val allowConnectScan = !appInBackground || allowBackgroundConnectScan
        val standbyNinebotFallback = appInBackground &&
            !allowBackgroundConnectScan &&
            fallbackScanWhileConnecting &&
            SystemClock.elapsedRealtime() < standbyReconnectScanUntilMs
        val scanForNinebot = (allowConnectScan || standbyNinebotFallback) && needsScanForNinebotConnect
        val scanForController = allowConnectScan && needsScanForControllerConnect
        val scanForBms = allowConnectScan && needsScanForBmsConnect
        val wantScan = userScanning || scanForNinebot ||
            controllerUserScanning || scanForController ||
            bmsUserScanning || scanForBms || xiaohaWindowActive
        if (!wantScan) {
            stopUnderlyingScan()
            return
        }
        val adapter = btAdapter ?: return
        if (!adapter.isEnabled || !hasPermissions(appContext)) return
        val scanner = adapter.bluetoothLeScanner ?: return

        // Use explicit ScanFilter whenever only scanning for Xiaoha or bounded standby vehicle
        // reconnect in background so Android 8.1+ continues delivering broadcasts with screen off.
        val xiaohaOnly = !userScanning && !scanForNinebot &&
            !controllerUserScanning && !scanForController &&
            !bmsUserScanning && !scanForBms
        val standbyFallbackOnly = standbyNinebotFallback &&
            !userScanning && !controllerUserScanning && !scanForController &&
            !bmsUserScanning && !scanForBms && !xiaohaWindowActive
        val boundMac = xiaohaBoundDeviceID?.takeIf { xiaohaOnly && BluetoothAdapter.checkBluetoothAddress(it) }
        val autoLockedMac = if (boundMac == null && xiaohaOnly && appInBackground) {
            lastPublishedXiaohaDeviceId?.takeIf { BluetoothAdapter.checkBluetoothAddress(it) }
        } else {
            null
        }
        val effectiveMac = boundMac ?: autoLockedMac

        val filters: List<ScanFilter>?
        val filterSignature: String
        when {
            effectiveMac != null -> {
                filters = listOf(ScanFilter.Builder().setDeviceAddress(effectiveMac).build())
                filterSignature = "mac:$effectiveMac"
            }
            xiaohaOnly && appInBackground && xiaohaKnownServiceUuids.isNotEmpty() -> {
                filters = xiaohaKnownServiceUuids.map { ScanFilter.Builder().setServiceUuid(it).build() }
                filterSignature = "uuid:" + xiaohaKnownServiceUuids.joinToString(",") { it.uuid.toString() }
            }
            standbyFallbackOnly -> {
                val list = ArrayList<ScanFilter>(2)
                pendingDeviceAddress?.takeIf { BluetoothAdapter.checkBluetoothAddress(it) }?.let { addr ->
                    list.add(ScanFilter.Builder().setDeviceAddress(addr).build())
                }
                list.add(ScanFilter.Builder().setServiceUuid(ParcelUuid(NUS_SERVICE_UUID)).build())
                filters = list
                filterSignature = "standby-nb:${pendingDeviceAddress ?: "nus"}"
            }
            else -> {
                filters = null
                filterSignature = "all:${if (appInBackground) "bg" else "fg"}"
            }
        }

        if (isScanning && currentScanFilterSignature == filterSignature) return
        if (isScanning) stopUnderlyingScan()

        val scanMode = if (appInBackground && (xiaohaOnly || standbyFallbackOnly)) {
            ScanSettings.SCAN_MODE_LOW_POWER
        } else {
            ScanSettings.SCAN_MODE_LOW_LATENCY
        }
        val settings = ScanSettings.Builder().setScanMode(scanMode).build()
        runCatching {
            scanner.startScan(filters, settings, scanCallback)
            isScanning = true
            currentScanFilterSignature = filterSignature
        }.onFailure {
            onLog?.invoke("启动 BLE 扫描失败：${it.message}")
        }
    }

    @SuppressLint("MissingPermission")
    private fun stopUnderlyingScan() {
        if (!isScanning) return
        isScanning = false
        currentScanFilterSignature = null
        val scanner = btAdapter?.bluetoothLeScanner ?: return
        if (hasPermissions(appContext)) {
            runCatching { scanner.stopScan(scanCallback) }
        }
    }

    private fun armStandbyReconnectScanWindowOnWorker() {
        // Bounded 12s low-power scan window so a transiently disconnected known
        // vehicle can still recover in background without unbounded scanning.
        standbyReconnectScanUntilMs = SystemClock.elapsedRealtime() + 12_000L
        standbyReconnectScanStopFuture?.cancel(false)
        standbyReconnectScanStopFuture = worker.schedule({
            standbyReconnectScanStopFuture = null
            standbyReconnectScanUntilMs = 0L
            syncUnderlyingScanOnWorker()
        }, 12_050L, TimeUnit.MILLISECONDS)
    }

    @SuppressLint("MissingPermission")
    private fun initiateGattConnection(device: BluetoothDevice, isSavedMacAttempt: Boolean = false) {
        cleanupGatt(closeGatt = true)
        writeChar = null
        notifyChar = null
        notifiedReady = false
        servicesDiscoveryStarted = false
        cccdWriteStarted = false
        negotiatedPayloadMtu = 20
        val gatt = device.connectGatt(appContext, false, gattCallback, BluetoothDevice.TRANSPORT_LE)
        activeGatt = gatt
        syncUnderlyingScanOnWorker()
        if (isSavedMacAttempt && gatt != null) {
            savedMacFallbackFuture = worker.schedule({
                if (activeGatt == gatt && connectedDeviceAddress == null) {
                    fallbackScanWhileConnecting = true
                    if (appInBackground && !allowBackgroundConnectScan) {
                        armStandbyReconnectScanWindowOnWorker()
                    }
                    onLog?.invoke("已记住的设备地址 (${device.address}) 暂未响应，同步开启广播扫描兜底…")
                    val alt = findConnectedNinebotDeviceOnWorker(excludingAddress = device.address)
                    if (alt != null) {
                        onLog?.invoke("发现系统已连的九号车辆 (${alt.address})，切换直连…")
                        initiateGattConnection(alt, isSavedMacAttempt = false)
                    } else {
                        syncUnderlyingScanOnWorker()
                    }
                }
            }, 2_000L, TimeUnit.MILLISECONDS)
        } else if (gatt != null) {
            gattConnectTimeoutFuture = worker.schedule({
                if (activeGatt == gatt && connectedDeviceAddress == null) {
                    onLog?.invoke("BLE 物理建链 12 秒无响应，关闭旧通道并重新开启广播扫描…")
                    cleanupGatt(closeGatt = true)
                    syncUnderlyingScanOnWorker()
                }
            }, 12_000L, TimeUnit.MILLISECONDS)
        }
    }

    @SuppressLint("MissingPermission")
    private fun startServiceDiscoveryOnce(
        gatt: BluetoothGatt,
        allowRetryIfNotDiscovered: Boolean = false
    ) {
        if (gatt != activeGatt || servicesDiscovered || notifiedReady) return
        if (!allowRetryIfNotDiscovered && servicesDiscoveryStarted) return
        mtuFallbackFuture?.cancel(false)
        mtuFallbackFuture = null
        serviceDiscoveryWatchdogFuture?.cancel(false)
        serviceDiscoveryWatchdogFuture = null

        val started = runCatching { gatt.discoverServices() }.getOrDefault(false)
        if (!started) {
            servicesDiscoveryStarted = false
            serviceDiscoveryBusyRetries += 1
            if (serviceDiscoveryBusyRetries <= 4) {
                onLog?.invoke("discoverServices 暂被系统 GATT 忙锁拒绝（第 $serviceDiscoveryBusyRetries 次），等待 MTU 回调或 600ms 后重试…")
                serviceDiscoveryWatchdogFuture = worker.schedule({
                    if (gatt == activeGatt && !servicesDiscovered && !notifiedReady) {
                        startServiceDiscoveryOnce(gatt, allowRetryIfNotDiscovered = true)
                    }
                }, 600L, TimeUnit.MILLISECONDS)
            } else {
                onLog?.invoke("discoverServices 连续被系统拒绝，断开重连…")
                cleanupGatt(closeGatt = true)
                onDisconnected?.invoke("启动 NUS 服务发现失败")
            }
            return
        }

        servicesDiscoveryStarted = true
        serviceDiscoveryBusyRetries = 0
        serviceDiscoveryWatchdogFuture = worker.schedule({
            if (gatt == activeGatt && !servicesDiscovered && !notifiedReady) {
                serviceDiscoveryTimeouts += 1
                if (serviceDiscoveryTimeouts == 1) {
                    onLog?.invoke("NUS 服务发现 4 秒无回调，重试一次 discoverServices()…")
                    servicesDiscoveryStarted = false
                    startServiceDiscoveryOnce(gatt, allowRetryIfNotDiscovered = true)
                } else {
                    onLog?.invoke("NUS 服务发现超时，断开重连…")
                    cleanupGatt(closeGatt = true)
                    onDisconnected?.invoke("发现 NUS 服务超时")
                }
            }
        }, 4_000L, TimeUnit.MILLISECONDS)
    }

    @SuppressLint("MissingPermission")
    private fun cleanupGatt(closeGatt: Boolean) {
        mtuFallbackFuture?.cancel(false)
        mtuFallbackFuture = null
        serviceDiscoveryWatchdogFuture?.cancel(false)
        serviceDiscoveryWatchdogFuture = null
        savedMacFallbackFuture?.cancel(false)
        savedMacFallbackFuture = null
        standbyReconnectScanStopFuture?.cancel(false)
        standbyReconnectScanStopFuture = null
        standbyReconnectScanUntilMs = 0L
        gattConnectTimeoutFuture?.cancel(false)
        gattConnectTimeoutFuture = null
        deferredReconnectFuture?.cancel(false)
        deferredReconnectFuture = null
        deferredReconnectPending = false
        fallbackScanWhileConnecting = false
        val g = activeGatt
        activeGatt = null
        activeGattLowPowerPriorityApplied = null
        connectedDeviceAddress = null
        writeChar = null
        notifyChar = null
        notifiedReady = false
        servicesDiscoveryStarted = false
        servicesDiscovered = false
        cccdWriteStarted = false
        serviceDiscoveryBusyRetries = 0
        serviceDiscoveryTimeouts = 0
        if (g != null && closeGatt && hasPermissions(appContext)) {
            runCatching { g.disconnect() }
            runCatching { g.close() }
        }
    }

    private val scanCallback = object : ScanCallback() {
        @SuppressLint("MissingPermission")
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            val dev = result.device ?: return
            val record = result.scanRecord
            val advName = record?.deviceName?.trim().orEmpty()
            val devName = runCatching { dev.name }.getOrNull()?.trim().orEmpty()
            val localName = advName.ifEmpty { devName }
            val parcelUuids = LinkedHashSet<ParcelUuid>()
            record?.serviceUuids?.let { parcelUuids.addAll(it) }
            record?.serviceData?.keys?.let { parcelUuids.addAll(it) }
            val serviceUuids = parcelUuids.map { it.uuid.toString().uppercase() }
            val mfgIds = ArrayList<Int>()
            val mfgHexBuilder = StringBuilder()
            var parsedNinebotAdv: NinebotBLEAdvertisement? = null
            record?.manufacturerSpecificData?.let { sparse ->
                for (i in 0 until sparse.size()) {
                    val company = sparse.keyAt(i) and 0xFFFF
                    mfgIds.add(company)
                    val payload = sparse.valueAt(i)
                    mfgHexBuilder.append(String.format(Locale.US, "%02X%02X", company and 0xFF, (company ushr 8) and 0xFF))
                    if (payload != null) {
                        for (b in payload) {
                            mfgHexBuilder.append(String.format(Locale.US, "%02X", b.toInt() and 0xFF))
                        }
                    }
                    if (parsedNinebotAdv == null && NinebotBLEAdvertisement.isKnownLittleEndianCompanyID(company)) {
                        if (payload != null) {
                            parsedNinebotAdv = NinebotBLEAdvertisement.parse(company, payload)
                        }
                    }
                }
            }
            val manufacturerDataHex = mfgHexBuilder.toString().takeIf { it.isNotEmpty() }
            val hasNus = parcelUuids.contains(ParcelUuid(NUS_SERVICE_UUID))
            if (hasNus) {
                knownNusDeviceAddresses.add(dev.address.uppercase())
            }

            // Merge split Advertisement + Scan Response packets per device MAC.
            val addrKey = dev.address.uppercase()
            var mergedNinebotAdv = parsedNinebotAdv
            var effectiveName = localName
            var effectiveNus = hasNus
            var effectiveConnectable = result.isConnectable
            if (parsedNinebotAdv != null || hasNus || ninebotDiscoveryEvidence.containsKey(addrKey) || localName.isNotEmpty()) {
                val prevEv = ninebotDiscoveryEvidence[addrKey] ?: NinebotDiscoveryEvidence()
                val nextEv = prevEv.merged(
                    localName = localName,
                    advertisesNUS = hasNus,
                    advertisement = parsedNinebotAdv,
                    isConnectable = result.isConnectable
                )
                if (ninebotDiscoveryEvidence.containsKey(addrKey) || ninebotDiscoveryEvidence.size < 150) {
                    ninebotDiscoveryEvidence[addrKey] = nextEv
                }
                if (nextEv.advertisement != null) {
                    mergedNinebotAdv = nextEv.advertisement
                }
                if (effectiveName.isEmpty() && nextEv.localName.isNotEmpty()) {
                    effectiveName = nextEv.localName
                }
                effectiveNus = effectiveNus || nextEv.advertisesNUS
                if (nextEv.advertisement != null) {
                    effectiveConnectable = nextEv.isConnectable
                }
            }
            if (mergedNinebotAdv != null) {
                knownNusDeviceAddresses.add(addrKey)
            }

            val isPendingMac = !pendingDeviceAddress.isNullOrEmpty() &&
                dev.address.equals(pendingDeviceAddress, ignoreCase = true)
            val isPendingBmsMac = !bmsPendingAddress.isNullOrEmpty() &&
                dev.address.equals(bmsPendingAddress, ignoreCase = true)
            val ctrlCandidateUuids = ExternalControllerRegistry.allCandidateServiceUUIDs
            val hasControllerService = serviceUuids.any { uuid ->
                ctrlCandidateUuids.any { cand -> uuidMatches(uuid, cand) }
            }
            val bmsCandidateUuids = BMSDriverRegistry.allCandidateServiceUUIDs
            val hasBmsService = serviceUuids.any { uuid ->
                bmsCandidateUuids.any { cand -> uuidMatches(uuid, cand) }
            }
            val hasBmsMfg = mfgIds.any { it in AutoDetectBMSDriver.BLE_PROFILE.manufacturerIds }
            val hasControllerMfg = YanxinBLEConstants.hasManufacturerSignature(manufacturerDataHex)
            if (effectiveName.isEmpty() && !effectiveNus && mergedNinebotAdv == null && !isPendingMac && !isPendingBmsMac && !hasControllerService && !hasControllerMfg && !hasBmsService && !hasBmsMfg) return

            discoveredDevices[dev.address] = dev
            val discovered = BLEDiscoveredDevice(
                id = dev.address,
                name = effectiveName.ifEmpty {
                    when {
                        effectiveNus || mergedNinebotAdv != null || isPendingMac -> "Ninebot BLE"
                        hasBmsService || hasBmsMfg || isPendingBmsMac -> "BMS / 计量模块"
                        else -> "Controller BLE"
                    }
                },
                rssi = result.rssi,
                advertisesNUS = effectiveNus,
                advertisedServiceUUIDs = serviceUuids,
                manufacturerIds = mfgIds,
                manufacturerDataHex = manufacturerDataHex,
                ninebotAdvertisement = mergedNinebotAdv,
                isConnectable = effectiveConnectable,
                nameSource = when {
                    effectiveName.isEmpty() -> BLEDiscoveredDevice.NameSource.PLACEHOLDER
                    advName.isEmpty() -> BLEDiscoveredDevice.NameSource.CACHED
                    else -> BLEDiscoveredDevice.NameSource.ADVERTISED
                }
            )
            if (userScanning) {
                onDiscoveredDevice?.invoke(discovered)
            }
            if (controllerUserScanning && !discovered.isNinebotCandidate) {
                controllerChannelAdapter.onDiscoveredDevice?.invoke(discovered)
            }
            if (bmsUserScanning && !discovered.isNinebotCandidate) {
                bmsChannelAdapter.onDiscoveredDevice?.invoke(discovered)
            }

            val xh = XiaohaAdvertisementParser.parse(
                name = localName,
                deviceID = dev.address,
                rssi = result.rssi,
                advertisedServiceUUIDs = serviceUuids,
                uptimeSec = SystemClock.elapsedRealtimeNanos() / 1_000_000_000.0
            )
            if (xh != null && xiaohaEnabled && XiaohaAdvertisementParser.matchesBinding(
                    xh,
                    boundPrefix = xiaohaBoundPrefix,
                    boundDeviceID = xiaohaBoundDeviceID
                )
            ) {
                worker.execute {
                    if (parcelUuids.isNotEmpty()) {
                        xiaohaKnownServiceUuids.addAll(parcelUuids)
                    }
                    val hasExplicitBind = !xiaohaBoundPrefix.isNullOrEmpty() || !xiaohaBoundDeviceID.isNullOrEmpty()
                    if (hasExplicitBind) {
                        publishXiaohaReadingOnWorker(xh)
                        if (xiaohaWindowActive) endXiaohaWindowOnWorker()
                    } else if (lastPublishedXiaohaPrefix != null && xh.devicePrefix == lastPublishedXiaohaPrefix) {
                        windowPublishedCurrentPrefix = true
                        publishXiaohaReadingOnWorker(xh)
                    } else {
                        val prev = xiaohaBestInWindow
                        if (prev == null || xh.rssi > prev.rssi) {
                            xiaohaBestInWindow = xh
                        }
                        if (!xiaohaWindowActive && shouldAcceptUnboundXiaohaCandidate(xh, xh.observedUptimeSec)) {
                            publishXiaohaReadingOnWorker(xh)
                        }
                    }
                }
            }

            val matchedForConnect = shouldAcceptScanCandidateForConnect(
                hasActiveGatt = activeGatt != null,
                isGattConnected = connectedDeviceAddress != null,
                fallbackScanWhileConnecting = fallbackScanWhileConnecting,
                reconnectPendingAfterClose = deferredReconnectPending,
                advName = advName.ifEmpty { effectiveName },
                devName = devName,
                devAddress = dev.address,
                targetSnHint = pendingSnHint,
                targetSavedMac = pendingDeviceAddress
            )
            if (matchedForConnect) {
                worker.execute {
                    val stillEligible = shouldAcceptScanCandidateForConnect(
                        hasActiveGatt = activeGatt != null,
                        isGattConnected = connectedDeviceAddress != null,
                        fallbackScanWhileConnecting = fallbackScanWhileConnecting,
                        reconnectPendingAfterClose = deferredReconnectPending,
                        advName = advName.ifEmpty { effectiveName },
                        devName = devName,
                        devAddress = dev.address,
                        targetSnHint = pendingSnHint,
                        targetSavedMac = pendingDeviceAddress
                    )
                    if (!stillEligible) return@execute
                    val replacingStaleGatt = activeGatt != null
                    val label = effectiveName.ifEmpty { dev.address }
                    if (replacingStaleGatt) {
                        onLog?.invoke("扫描命中目标车辆 $label (RSSI=${result.rssi} dBm, ${dev.address})，关闭旧直连通道并立即重连…")
                        cleanupGatt(closeGatt = true)
                        deferredReconnectPending = true
                        syncUnderlyingScanOnWorker()
                        deferredReconnectFuture = worker.schedule({
                            deferredReconnectFuture = null
                            deferredReconnectPending = false
                            if (pendingSnHint.isNullOrEmpty() && pendingDeviceAddress.isNullOrEmpty()) return@schedule
                            if (activeGatt != null || connectedDeviceAddress != null) return@schedule
                            initiateGattConnection(dev, isSavedMacAttempt = false)
                        }, 150L, TimeUnit.MILLISECONDS)
                    } else {
                        onLog?.invoke("扫描命中目标车辆 $label (RSSI=${result.rssi} dBm, ${dev.address})，正在建链…")
                        initiateGattConnection(dev, isSavedMacAttempt = false)
                    }
                }
            }

            val ctrlTargetName = controllerPendingNameHint
            val ctrlNameMatched = !ctrlTargetName.isNullOrEmpty() &&
                (matchesControllerNameHint(advName, ctrlTargetName) || matchesControllerNameHint(devName, ctrlTargetName))
            val notNinebotDevice = activeGatt?.device?.address != dev.address
            val notNinebotForController = notNinebotDevice && !discovered.isNinebotCandidate
            val notBmsDevice = bmsGatt?.device?.address != dev.address
            val ctrlCanSwitchFromStaleMac = controllerFallbackScanWhileConnecting &&
                controllerConnectedAddress == null &&
                controllerGatt?.device?.address != dev.address
            if (notNinebotForController && notBmsDevice && (controllerGatt == null || ctrlCanSwitchFromStaleMac) && ctrlNameMatched) {
                worker.execute {
                    val stillEligible = activeGatt?.device?.address != dev.address &&
                        bmsGatt?.device?.address != dev.address &&
                        !isNinebotDeviceCandidate(
                            address = dev.address,
                            name = effectiveName,
                            advertisesNUS = effectiveNus,
                            advertisedServiceUUIDs = serviceUuids,
                            manufacturerIds = mfgIds
                        ) &&
                        controllerProfile != null &&
                        (controllerGatt == null ||
                            (controllerFallbackScanWhileConnecting && controllerConnectedAddress == null && controllerGatt?.device?.address != dev.address))
                    if (stillEligible) {
                        controllerChannelAdapter.onLog?.invoke("扫描命中目标外接控制器 $localName (RSSI=${result.rssi} dBm, ${dev.address})，正在建链…")
                        initiateControllerGattConnection(dev, isSavedMacAttempt = false)
                    }
                }
            }

            // Independent Smart BMS scan matching (supports saved MAC replacement & name matching)
            val bmsTargetName = bmsPendingNameHint
            val bmsNameMatched = !bmsTargetName.isNullOrEmpty() &&
                (matchesControllerNameHint(advName, bmsTargetName) || matchesControllerNameHint(devName, bmsTargetName))
            val bmsMacMatched = !bmsPendingAddress.isNullOrEmpty() &&
                dev.address.equals(bmsPendingAddress, ignoreCase = true)
            val notCtrlDevice = controllerGatt?.device?.address != dev.address
            val bmsCanSwitchFromStaleMac = bmsFallbackScanWhileConnecting && bmsConnectedAddress == null
            if (notNinebotDevice && notCtrlDevice && (bmsGatt == null || bmsCanSwitchFromStaleMac) && (bmsMacMatched || bmsNameMatched)) {
                worker.execute {
                    val stillEligible = activeGatt?.device?.address != dev.address &&
                        controllerGatt?.device?.address != dev.address &&
                        bmsProfile != null &&
                        bmsConnectedAddress == null &&
                        (bmsGatt == null || bmsFallbackScanWhileConnecting)
                    if (stillEligible) {
                        bmsChannelAdapter.onLog?.invoke("扫描命中目标 BMS $localName (RSSI=${result.rssi} dBm, ${dev.address})，正在建链…")
                        initiateBmsGattConnection(dev, isSavedMacAttempt = false)
                    }
                }
            }
        }

        override fun onScanFailed(errorCode: Int) {
            isScanning = false
            onLog?.invoke("BLE 扫描失败 (errorCode=$errorCode)")
        }
    }

    private val gattCallback = object : BluetoothGattCallback() {
        @SuppressLint("MissingPermission")
        override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
            if (gatt != activeGatt) return
            if (status == BluetoothGatt.GATT_SUCCESS && newState == BluetoothProfile.STATE_CONNECTED) {
                worker.execute {
                    if (gatt != activeGatt) return@execute
                    savedMacFallbackFuture?.cancel(false)
                    savedMacFallbackFuture = null
                    standbyReconnectScanStopFuture?.cancel(false)
                    standbyReconnectScanStopFuture = null
                    standbyReconnectScanUntilMs = 0L
                    gattConnectTimeoutFuture?.cancel(false)
                    gattConnectTimeoutFuture = null
                    fallbackScanWhileConnecting = false
                    syncUnderlyingScanOnWorker()
                    gatt.device?.address?.let { addr ->
                        connectedDeviceAddress = addr
                        onConnectedDeviceAddress?.invoke(addr)
                    }
                    val useLowPowerPriority = lowPowerConnectionPriority
                    val priority = if (useLowPowerPriority) {
                        BluetoothGatt.CONNECTION_PRIORITY_BALANCED
                    } else {
                        BluetoothGatt.CONNECTION_PRIORITY_HIGH
                    }
                    onLog?.invoke(
                        if (useLowPowerPriority) {
                            "BLE 物理建链成功（后台待机模式），请求平衡连接优先级与 MTU=247…"
                        } else {
                            "BLE 物理建链成功，请求高优先级连接与 MTU=247…"
                        }
                    )
                    val accepted = runCatching { gatt.requestConnectionPriority(priority) }.getOrDefault(false)
                    if (accepted) {
                        activeGattLowPowerPriorityApplied = useLowPowerPriority
                    } else {
                        activeGattLowPowerPriorityApplied = null
                        worker.schedule({
                            if (activeGatt == gatt) {
                                applyConnectionPriorityOnWorker(allowRetry = false)
                            }
                        }, 600L, TimeUnit.MILLISECONDS)
                    }
                    val mtuRequested = runCatching { gatt.requestMtu(247) }.getOrDefault(false)
                    if (!mtuRequested) {
                        startServiceDiscoveryOnce(gatt)
                    } else {
                        mtuFallbackFuture?.cancel(false)
                        mtuFallbackFuture = worker.schedule({
                            if (gatt == activeGatt && !servicesDiscoveryStarted && !servicesDiscovered) {
                                onLog?.invoke("ATT MTU 回调超时（3.5s），直接发现 Nordic UART (NUS) 服务…")
                                startServiceDiscoveryOnce(gatt)
                            }
                        }, 3_500L, TimeUnit.MILLISECONDS)
                    }
                }
            } else {
                worker.execute {
                    cleanupGatt(closeGatt = true)
                    val reason = if (status == BluetoothGatt.GATT_SUCCESS) "车辆蓝牙已断开" else "BLE 断开/建链失败 (status=$status)"
                    onDisconnected?.invoke(reason)
                }
            }
        }

        @SuppressLint("MissingPermission")
        override fun onMtuChanged(gatt: BluetoothGatt, mtu: Int, status: Int) {
            if (gatt != activeGatt) return
            worker.execute {
                if (gatt != activeGatt) return@execute
                mtuFallbackFuture?.cancel(false)
                mtuFallbackFuture = null
                val prevMtu = negotiatedPayloadMtu
                if (status == BluetoothGatt.GATT_SUCCESS && mtu > 23) {
                    negotiatedPayloadMtu = max(20, mtu - 3)
                }
                if (!servicesDiscoveryStarted && !servicesDiscovered) {
                    onLog?.invoke("ATT MTU 协商完成：payload=${negotiatedPayloadMtu}B，正在发现 Nordic UART (NUS) 服务…")
                    startServiceDiscoveryOnce(gatt)
                } else if (negotiatedPayloadMtu != prevMtu) {
                    onLog?.invoke("ATT MTU 已更新：payload=${negotiatedPayloadMtu}B")
                }
            }
        }

        @SuppressLint("MissingPermission")
        override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
            if (gatt != activeGatt) return
            worker.execute {
                if (gatt != activeGatt || notifiedReady || cccdWriteStarted) return@execute
                serviceDiscoveryWatchdogFuture?.cancel(false)
                serviceDiscoveryWatchdogFuture = null
                servicesDiscovered = true
                if (status != BluetoothGatt.GATT_SUCCESS) {
                    onLog?.invoke("发现 NUS 服务失败 (status=$status)")
                    cleanupGatt(closeGatt = true)
                    onDisconnected?.invoke("发现 NUS 服务失败")
                    return@execute
                }
                val nus = gatt.getService(NUS_SERVICE_UUID)
                if (nus == null) {
                    onLog?.invoke("该蓝牙设备不含 Ninebot NUS 服务 (6E400001)")
                    cleanupGatt(closeGatt = true)
                    onDisconnected?.invoke("不含 Ninebot NUS 服务")
                    return@execute
                }
                val wChar = nus.getCharacteristic(NUS_WRITE_UUID)
                val nChar = nus.getCharacteristic(NUS_NOTIFY_UUID)
                if (wChar == null || nChar == null) {
                    onLog?.invoke("NUS 读写/通知特征不完整，断开重试")
                    cleanupGatt(closeGatt = true)
                    onDisconnected?.invoke("NUS 特征不完整")
                    return@execute
                }
                writeChar = wChar
                notifyChar = nChar
                gatt.setCharacteristicNotification(nChar, true)
                val cccd = nChar.getDescriptor(CCCD_UUID)
                if (cccd != null) {
                    cccdWriteStarted = true
                    val enableVal = if ((nChar.properties and BluetoothGattCharacteristic.PROPERTY_NOTIFY) != 0) {
                        BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                    } else {
                        BluetoothGattDescriptor.ENABLE_INDICATION_VALUE
                    }
                    writeDescriptorCompat(gatt, cccd, enableVal)
                } else if (!notifiedReady) {
                    notifiedReady = true
                    onConnected?.invoke()
                }
            }
        }

        override fun onDescriptorWrite(gatt: BluetoothGatt, descriptor: BluetoothGattDescriptor, status: Int) {
            if (gatt != activeGatt || descriptor.uuid != CCCD_UUID) return
            worker.execute {
                if (status != BluetoothGatt.GATT_SUCCESS) {
                    onLog?.invoke("开启 NUS 通知 CCCD 失败 (status=$status)")
                    cleanupGatt(closeGatt = true)
                    onDisconnected?.invoke("开启 NUS 通知失败")
                    return@execute
                }
                if (!notifiedReady) {
                    notifiedReady = true
                    onLog?.invoke("NUS 通知通道已开启（单次无回应最大写长 ${negotiatedPayloadMtu}B）")
                    onConnected?.invoke()
                }
            }
        }

        // API 33+ callback (Android 13+)
        override fun onCharacteristicChanged(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            value: ByteArray
        ) {
            if (gatt != activeGatt || characteristic.uuid != NUS_NOTIFY_UUID || value.isEmpty()) return
            onNotification?.invoke(value.copyOf())
        }

        // Legacy callback (< Android 13) — guarded by SDK check to NEVER double-deliver on API 33+
        @Deprecated("Deprecated in API 33")
        @Suppress("DEPRECATION")
        override fun onCharacteristicChanged(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic
        ) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) return
            if (gatt != activeGatt || characteristic.uuid != NUS_NOTIFY_UUID) return
            val bytes = characteristic.value ?: return
            if (bytes.isEmpty()) return
            onNotification?.invoke(bytes.copyOf())
        }
    }

    @SuppressLint("MissingPermission")
    @Suppress("DEPRECATION")
    private fun writeCharCompat(gatt: BluetoothGatt, ch: BluetoothGattCharacteristic, data: ByteArray) {
        val writeType = if ((ch.properties and BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE) != 0) {
            BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
        } else {
            BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            gatt.writeCharacteristic(ch, data, writeType)
        } else {
            ch.writeType = writeType
            ch.value = data
            gatt.writeCharacteristic(ch)
        }
    }

    @SuppressLint("MissingPermission")
    @Suppress("DEPRECATION")
    private fun writeDescriptorCompat(gatt: BluetoothGatt, desc: BluetoothGattDescriptor, value: ByteArray) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            gatt.writeDescriptor(desc, value)
        } else {
            desc.value = value
            gatt.writeDescriptor(desc)
        }
    }

    // MARK: - Secondary External Controller GATT Slot

    private fun normalizeUuidString(raw: String): String {
        val upper = raw.trim().uppercase()
        return when (upper.length) {
            4 -> "0000$upper-0000-1000-8000-00805F9B34FB"
            8 -> "$upper-0000-1000-8000-00805F9B34FB"
            else -> upper
        }
    }

    private fun uuidMatches(a: String, b: String): Boolean {
        val na = normalizeUuidString(a)
        val nb = normalizeUuidString(b)
        if (na == nb) return true
        // Support custom 128-bit FE400001/2/3 serial pass-through bridges with varying vendor bases
        if (na.length == 36 && nb.length == 36 && nb.startsWith("FE40000") && na.substring(0, 9) == nb.substring(0, 9)) {
            return true
        }
        return false
    }

    private fun isStandardGattInfrastructureService(uuid: String): Boolean {
        val norm = normalizeUuidString(uuid)
        return norm == normalizeUuidString("1800") || // Generic Access
            norm == normalizeUuidString("1801") ||    // Generic Attribute (2A05 Service Changed / 2B29)
            norm == normalizeUuidString("180A") ||    // Device Information
            norm == normalizeUuidString("180F") ||    // Standard Battery Service
            norm == normalizeUuidString("1812")       // HID
    }

    private fun matchesControllerNameHint(candidateName: String?, targetName: String): Boolean {
        val norm = candidateName?.trim()?.uppercase().orEmpty()
        val target = targetName.trim().uppercase()
        if (norm.isEmpty() || target.isEmpty()) return false
        return norm == target || norm.contains(target) || target.contains(norm)
    }

    private fun isNinebotDeviceCandidate(
        address: String?,
        name: String?,
        advertisesNUS: Boolean = false,
        advertisedServiceUUIDs: List<String> = emptyList(),
        manufacturerIds: List<Int> = emptyList()
    ): Boolean {
        if (advertisesNUS) return true
        val normAddr = address?.trim()?.uppercase().orEmpty()
        if (normAddr.isNotEmpty() && knownNusDeviceAddresses.contains(normAddr)) {
            return true
        }
        val ninebotAddr = activeGatt?.device?.address
        if (normAddr.isNotEmpty() && !ninebotAddr.isNullOrBlank() &&
            normAddr.equals(ninebotAddr, ignoreCase = true)
        ) {
            return true
        }
        val trimmedName = name?.trim().orEmpty()
        if (trimmedName.isNotEmpty()) {
            val probe = BLEDiscoveredDevice(
                id = address.orEmpty(),
                name = trimmedName,
                rssi = 0,
                advertisesNUS = false,
                advertisedServiceUUIDs = advertisedServiceUUIDs,
                manufacturerIds = manufacturerIds
            )
            if (probe.isNinebotCandidate) return true
        }
        return false
    }

    private fun resolveControllerWriteType(
        ch: BluetoothGattCharacteristic,
        preferWithResponse: Boolean
    ): Int {
        val supportsWithResp = (ch.properties and BluetoothGattCharacteristic.PROPERTY_WRITE) != 0
        val supportsNoResp = (ch.properties and BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE) != 0
        return when {
            preferWithResponse && supportsWithResp -> BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
            !preferWithResponse && supportsNoResp -> BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
            supportsNoResp -> BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
            else -> BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
        }
    }

    private fun enqueueControllerOpOnWorker(gatt: BluetoothGatt, op: ControllerGattOp) {
        if (gatt != controllerGatt || !hasPermissions(appContext)) return
        // Queue and evict whole commands (never split or drop individual chunks of a command)
        if (controllerOpQueue.size >= 32) {
            val dropIdx = controllerOpQueue.indexOfFirst { it is ControllerGattOp.WriteCommand && !it.isBondOp && it.chunkIndex == 0 }
            if (dropIdx >= 0) {
                controllerOpQueue.removeAt(dropIdx)
            } else if (op is ControllerGattOp.WriteCommand && !op.isBondOp) {
                return
            }
        }
        controllerOpQueue.addLast(op)
        drainControllerOpQueueOnWorker(gatt)
    }

    @SuppressLint("MissingPermission")
    private fun drainControllerOpQueueOnWorker(gatt: BluetoothGatt) {
        if (gatt != controllerGatt || controllerActiveOp != null || !hasPermissions(appContext)) return
        val op = controllerOpQueue.removeFirstOrNull() ?: return
        controllerActiveOp = op
        controllerOpTimeoutFuture?.cancel(false)
        controllerOpTimeoutFuture = null

        when (op) {
            is ControllerGattOp.WriteCommand -> {
                val chunk = op.chunks.getOrNull(op.chunkIndex)
                if (chunk == null) {
                    controllerActiveOp = null
                    drainControllerOpQueueOnWorker(gatt)
                    return
                }
                val accepted = writeControllerCharCompat(gatt, op.characteristic, chunk, op.writeType)
                if (!accepted) {
                    // Abort the entire remaining command — if a prefix fragment was already sent (chunkIndex > 0),
                    // reset the link so the peer cannot concatenate the next command onto a partial prefix.
                    controllerActiveOp = null
                    if (op.isBondOp || op.chunkIndex > 0) {
                        val token = controllerClientAttemptToken
                        val reason = if (op.isBondOp) "发送控制器绑定密码失败" else "控制器分片指令发送中断"
                        controllerChannelAdapter.onLog?.invoke("$reason，断开重连以避免指令残片拼接…")
                        cleanupControllerGatt(closeGatt = true)
                        controllerChannelAdapter.onDisconnected?.invoke(token, reason)
                    } else {
                        controllerOpTimeoutFuture = worker.schedule({
                            if (gatt == controllerGatt && controllerActiveOp == null) {
                                drainControllerOpQueueOnWorker(gatt)
                            }
                        }, 30L, TimeUnit.MILLISECONDS)
                    }
                    return
                }

                val timeoutMs = when {
                    op.isBondOp && op.writeType == BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE -> 600L
                    op.isBondOp -> 2_000L
                    op.writeType == BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT -> 2_000L
                    else -> 1_200L
                }
                controllerOpTimeoutFuture = worker.schedule({
                    if (gatt != controllerGatt || controllerActiveOp !== op) return@schedule
                    controllerActiveOp = null
                    if (op.isBondOp && op.writeType == BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE) {
                        val nextStep = controllerPendingEnableNotify
                        controllerPendingEnableNotify = null
                        if (nextStep != null && !controllerNotifiedReady) {
                            nextStep()
                        }
                        drainControllerOpQueueOnWorker(gatt)
                    } else {
                        // Reset the link whenever an in-flight write times out without onCharacteristicWrite,
                        // preventing any late callback from completing a subsequent command on the same link.
                        val token = controllerClientAttemptToken
                        val reason = if (op.isBondOp) "控制器绑定密码确认超时" else "控制器指令写入确认超时"
                        controllerChannelAdapter.onLog?.invoke("$reason，断开重连以保持指令队列一致…")
                        cleanupControllerGatt(closeGatt = true)
                        controllerChannelAdapter.onDisconnected?.invoke(token, reason)
                    }
                }, timeoutMs, TimeUnit.MILLISECONDS)
            }

            is ControllerGattOp.WriteDescriptor -> {
                val accepted = writeControllerDescriptorCompat(gatt, op.descriptor, op.value)
                if (!accepted) {
                    controllerActiveOp = null
                    if (op.retryCount < 3) {
                        val nextRetry = op.retryCount + 1
                        controllerChannelAdapter.onLog?.invoke("开启控制器通知 CCCD 暂被系统忙锁拒绝（第 $nextRetry 次），120ms 后重试…")
                        controllerCccdRetryFuture?.cancel(false)
                        controllerCccdRetryFuture = worker.schedule({
                            if (gatt == controllerGatt && !controllerNotifiedReady) {
                                enqueueControllerOpOnWorker(
                                    gatt,
                                    ControllerGattOp.WriteDescriptor(op.descriptor, op.value, nextRetry)
                                )
                            }
                        }, 120L, TimeUnit.MILLISECONDS)
                    } else {
                        val token = controllerClientAttemptToken
                        controllerChannelAdapter.onLog?.invoke("开启控制器通知 CCCD 连续被系统拒绝，断开重连…")
                        cleanupControllerGatt(closeGatt = true)
                        controllerChannelAdapter.onDisconnected?.invoke(token, "开启控制器通知失败")
                    }
                    return
                }

                controllerOpTimeoutFuture = worker.schedule({
                    if (gatt != controllerGatt || controllerActiveOp !== op) return@schedule
                    controllerActiveOp = null
                    if (!controllerNotifiedReady) {
                        val token = controllerClientAttemptToken
                        controllerChannelAdapter.onLog?.invoke("开启控制器通知 CCCD 超时，断开重连…")
                        cleanupControllerGatt(closeGatt = true)
                        controllerChannelAdapter.onDisconnected?.invoke(token, "开启控制器通知超时")
                    }
                }, 3_000L, TimeUnit.MILLISECONDS)
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun emitConnectedControllerDevicesOnWorker() {
        val adapter = btAdapter ?: return
        if (!adapter.isEnabled || !hasPermissions(appContext)) return
        val connected = runCatching { btManager?.getConnectedDevices(BluetoothProfile.GATT) }.getOrNull().orEmpty()
        for (dev in connected) {
            if (dev.address == activeGatt?.device?.address || dev.address == bmsGatt?.device?.address) continue
            val name = runCatching { dev.name }.getOrNull()?.trim().orEmpty()
            val cachedUuids = runCatching { dev.uuids }.getOrNull()
                ?.map { it.uuid.toString().uppercase() }
                .orEmpty()
            if (isNinebotDeviceCandidate(dev.address, name, advertisedServiceUUIDs = cachedUuids)) continue
            val candidate = BLEDiscoveredDevice(
                id = dev.address,
                name = name.ifEmpty { "外接控制器 (系统已连)" },
                rssi = 0,
                advertisesNUS = false,
                advertisedServiceUUIDs = cachedUuids,
                nameSource = if (name.isEmpty()) BLEDiscoveredDevice.NameSource.PLACEHOLDER else BLEDiscoveredDevice.NameSource.CACHED
            )
            if (candidate.isNinebotCandidate) continue
            discoveredDevices[dev.address] = dev
            controllerChannelAdapter.onDiscoveredDevice?.invoke(candidate)
        }
    }

    @SuppressLint("MissingPermission")
    private fun findConnectedControllerDeviceOnWorker(excludingAddress: String? = null): BluetoothDevice? {
        val targetName = controllerPendingNameHint
        if (targetName.isNullOrEmpty() || !hasPermissions(appContext)) return null
        val ninebotAddr = activeGatt?.device?.address
        val gattConnected = runCatching { btManager?.getConnectedDevices(BluetoothProfile.GATT) }.getOrNull().orEmpty()
            .filter { dev ->
                val devName = runCatching { dev.name }.getOrNull()
                dev.address != excludingAddress &&
                    dev.address != ninebotAddr &&
                    !isNinebotDeviceCandidate(dev.address, devName)
            }
        for (dev in gattConnected) {
            discoveredDevices[dev.address] = dev
        }
        return gattConnected.firstOrNull { dev ->
            matchesControllerNameHint(runCatching { dev.name }.getOrNull(), targetName)
        }
    }

    @SuppressLint("MissingPermission")
    private fun attemptControllerConnectOnWorker() {
        val token = controllerClientAttemptToken
        val adapter = btAdapter
        if (adapter == null) {
            controllerChannelAdapter.onDisconnected?.invoke(token, "当前设备不支持 BLE")
            return
        }
        if (!hasPermissions(appContext)) {
            controllerChannelAdapter.onLog?.invoke("未授予蓝牙扫描/连接权限，无法连接外接控制器")
            controllerChannelAdapter.onDisconnected?.invoke(token, "未授予蓝牙权限")
            return
        }
        if (!adapter.isEnabled) {
            controllerChannelAdapter.onLog?.invoke("系统蓝牙未开启，等待开启后重试…")
            controllerChannelAdapter.onDisconnected?.invoke(token, "系统蓝牙已关闭")
            return
        }

        val ninebotAddr = activeGatt?.device?.address
        val savedMac = controllerPendingAddress
        if (savedMac != null && savedMac != ninebotAddr && BluetoothAdapter.checkBluetoothAddress(savedMac)) {
            val dev = runCatching { adapter.getRemoteDevice(savedMac) }.getOrNull()
            val devName = dev?.let { runCatching { it.name }.getOrNull() }
            if (dev != null && !isNinebotDeviceCandidate(dev.address, devName)) {
                controllerChannelAdapter.onLog?.invoke("尝试直连上次记录的控制器地址 ($savedMac)…")
                initiateControllerGattConnection(dev, isSavedMacAttempt = true)
                return
            }
        }

        val connectedMatch = findConnectedControllerDeviceOnWorker()
        if (connectedMatch != null) {
            val label = runCatching { connectedMatch.name }.getOrNull()?.takeIf { it.isNotBlank() } ?: connectedMatch.address
            controllerChannelAdapter.onLog?.invoke("发现系统已连的外接控制器 ($label · ${connectedMatch.address})，直接建链…")
            initiateControllerGattConnection(connectedMatch, isSavedMacAttempt = false)
            return
        }

        val targetName = controllerPendingNameHint
        if (!targetName.isNullOrEmpty()) {
            val cached = discoveredDevices.values.firstOrNull { dev ->
                val devName = runCatching { dev.name }.getOrNull()
                dev.address != ninebotAddr &&
                    !isNinebotDeviceCandidate(dev.address, devName) &&
                    matchesControllerNameHint(devName, targetName)
            }
            if (cached != null) {
                initiateControllerGattConnection(cached, isSavedMacAttempt = false)
                return
            }
            controllerChannelAdapter.onLog?.invoke("正在扫描名称包含 $targetName 的外接控制器…")
            syncUnderlyingScanOnWorker()
        } else {
            controllerChannelAdapter.onDisconnected?.invoke(token, "未指定外接控制器设备")
        }
    }

    @SuppressLint("MissingPermission")
    private fun initiateControllerGattConnection(device: BluetoothDevice, isSavedMacAttempt: Boolean = false) {
        val devName = runCatching { device.name }.getOrNull()
        if (isNinebotDeviceCandidate(device.address, devName)) {
            val token = controllerClientAttemptToken
            controllerChannelAdapter.onLog?.invoke("已拦截外接控制器连接目标 (${devName ?: device.address})，避免误连九号车辆主蓝牙")
            cleanupControllerGatt(closeGatt = true)
            controllerChannelAdapter.onDisconnected?.invoke(token, "不可将九号车辆主蓝牙作为外接控制器连接")
            return
        }
        cleanupControllerGatt(closeGatt = true)
        controllerWriteChar = null
        controllerNotifyChar = null
        controllerNotifiedReady = false
        controllerServicesDiscoveryStarted = false
        controllerServicesDiscovered = false
        controllerCccdWriteStarted = false
        val attemptToken = controllerClientAttemptToken
        val gatt = device.connectGatt(
            appContext,
            false,
            makeControllerGattCallback(attemptToken),
            BluetoothDevice.TRANSPORT_LE
        )
        controllerGatt = gatt
        syncUnderlyingScanOnWorker()
        if (isSavedMacAttempt && gatt != null) {
            // FarDriver modules frequently rotate random BLE addresses on each power cycle:
            // quickly fall back to name-based scanning after 2.0s if the saved MAC does not answer.
            val delayMs = if (controllerProfile?.usesRandomAddressPerBoot == true) 2_000L else 4_500L
            controllerSavedMacFallbackFuture = worker.schedule({
                if (controllerGatt == gatt && controllerConnectedAddress == null) {
                    controllerFallbackScanWhileConnecting = true
                    controllerChannelAdapter.onLog?.invoke("上次记录的控制器地址 (${device.address}) 暂未响应，自动切换按名称扫描重连…")
                    val alt = findConnectedControllerDeviceOnWorker(excludingAddress = device.address)
                    if (alt != null) {
                        initiateControllerGattConnection(alt, isSavedMacAttempt = false)
                    } else {
                        syncUnderlyingScanOnWorker()
                    }
                }
            }, delayMs, TimeUnit.MILLISECONDS)
        }
    }

    @SuppressLint("MissingPermission")
    private fun startControllerServiceDiscoveryOnce(
        gatt: BluetoothGatt,
        allowRetryIfNotDiscovered: Boolean = false
    ) {
        if (gatt != controllerGatt || controllerServicesDiscovered || controllerNotifiedReady) return
        if (!allowRetryIfNotDiscovered && controllerServicesDiscoveryStarted) return
        controllerServiceDiscoveryWatchdogFuture?.cancel(false)
        controllerServiceDiscoveryWatchdogFuture = null

        val started = runCatching { gatt.discoverServices() }.getOrDefault(false)
        if (!started) {
            controllerServicesDiscoveryStarted = false
            controllerServiceDiscoveryBusyRetries += 1
            if (controllerServiceDiscoveryBusyRetries <= 4) {
                controllerChannelAdapter.onLog?.invoke("控制器 discoverServices 暂被系统拒绝（第 $controllerServiceDiscoveryBusyRetries 次），600ms 后重试…")
                controllerServiceDiscoveryWatchdogFuture = worker.schedule({
                    if (gatt == controllerGatt && !controllerServicesDiscovered && !controllerNotifiedReady) {
                        startControllerServiceDiscoveryOnce(gatt, allowRetryIfNotDiscovered = true)
                    }
                }, 600L, TimeUnit.MILLISECONDS)
            } else {
                val token = controllerClientAttemptToken
                controllerChannelAdapter.onLog?.invoke("控制器服务发现连续失败，断开重连…")
                cleanupControllerGatt(closeGatt = true)
                controllerChannelAdapter.onDisconnected?.invoke(token, "启动控制器服务发现失败")
            }
            return
        }

        controllerServicesDiscoveryStarted = true
        controllerServiceDiscoveryBusyRetries = 0
        controllerServiceDiscoveryWatchdogFuture = worker.schedule({
            if (gatt == controllerGatt && !controllerServicesDiscovered && !controllerNotifiedReady) {
                controllerServiceDiscoveryTimeouts += 1
                if (controllerServiceDiscoveryTimeouts == 1) {
                    controllerChannelAdapter.onLog?.invoke("控制器服务发现 4 秒无回调，重试 discoverServices()…")
                    controllerServicesDiscoveryStarted = false
                    startControllerServiceDiscoveryOnce(gatt, allowRetryIfNotDiscovered = true)
                } else {
                    val token = controllerClientAttemptToken
                    controllerChannelAdapter.onLog?.invoke("控制器服务发现超时，断开重连…")
                    cleanupControllerGatt(closeGatt = true)
                    controllerChannelAdapter.onDisconnected?.invoke(token, "发现控制器服务超时")
                }
            }
        }, 4_000L, TimeUnit.MILLISECONDS)
    }

    @SuppressLint("MissingPermission")
    private fun cleanupControllerGatt(closeGatt: Boolean) {
        controllerServiceDiscoveryWatchdogFuture?.cancel(false)
        controllerServiceDiscoveryWatchdogFuture = null
        controllerSavedMacFallbackFuture?.cancel(false)
        controllerSavedMacFallbackFuture = null
        controllerPreSubscribeFuture?.cancel(false)
        controllerPreSubscribeFuture = null
        controllerSetupWatchdogFuture?.cancel(false)
        controllerSetupWatchdogFuture = null
        controllerOpTimeoutFuture?.cancel(false)
        controllerOpTimeoutFuture = null
        controllerCccdRetryFuture?.cancel(false)
        controllerCccdRetryFuture = null
        controllerOpQueue.clear()
        controllerActiveOp = null
        controllerPendingEnableNotify = null
        controllerFallbackScanWhileConnecting = false
        val g = controllerGatt
        controllerGatt = null
        controllerGattLowPowerPriorityApplied = null
        controllerConnectedAddress = null
        controllerWriteChar = null
        controllerNotifyChar = null
        controllerNotifiedReady = false
        controllerServicesDiscoveryStarted = false
        controllerServicesDiscovered = false
        controllerCccdWriteStarted = false
        controllerServiceDiscoveryBusyRetries = 0
        controllerServiceDiscoveryTimeouts = 0
        if (g != null && closeGatt && hasPermissions(appContext)) {
            runCatching { g.disconnect() }
            runCatching { g.close() }
        }
    }

    private fun makeControllerGattCallback(attemptToken: Long): BluetoothGattCallback = object : BluetoothGattCallback() {
        @SuppressLint("MissingPermission")
        override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
            if (gatt != controllerGatt) return
            if (status == BluetoothGatt.GATT_SUCCESS && newState == BluetoothProfile.STATE_CONNECTED) {
                worker.execute {
                    if (gatt != controllerGatt) return@execute
                    controllerSavedMacFallbackFuture?.cancel(false)
                    controllerSavedMacFallbackFuture = null
                    controllerFallbackScanWhileConnecting = false
                    syncUnderlyingScanOnWorker()
                    controllerConnectedAddress = gatt.device?.address
                    val skipMtu = controllerProfile?.skipMtuRequest ?: true
                    if (skipMtu) {
                        // Many FarDriver HM-10/BT05 modules stall on requestMtu(247); discover directly.
                        controllerChannelAdapter.onLog?.invoke("外接控制器物理建链成功（跳过 MTU 协商直连模式），开始发现 GATT 服务…")
                        startControllerServiceDiscoveryOnce(gatt)
                    } else {
                        val useLowPowerPriority = lowPowerConnectionPriority
                        val priority = if (useLowPowerPriority) {
                            BluetoothGatt.CONNECTION_PRIORITY_BALANCED
                        } else {
                            BluetoothGatt.CONNECTION_PRIORITY_HIGH
                        }
                        controllerChannelAdapter.onLog?.invoke(
                            if (useLowPowerPriority) {
                                "外接控制器物理建链成功（后台待机模式），请求平衡优先级并发现服务…"
                            } else {
                                "外接控制器物理建链成功，请求高优先级并发现服务…"
                            }
                        )
                        val accepted = runCatching { gatt.requestConnectionPriority(priority) }.getOrDefault(false)
                        if (accepted) {
                            controllerGattLowPowerPriorityApplied = useLowPowerPriority
                        }
                        startControllerServiceDiscoveryOnce(gatt)
                    }
                }
            } else {
                worker.execute {
                    if (gatt != controllerGatt) return@execute
                    cleanupControllerGatt(closeGatt = true)
                    val reason = if (status == BluetoothGatt.GATT_SUCCESS) "控制器蓝牙已断开" else "控制器建链失败 (status=$status)"
                    controllerChannelAdapter.onDisconnected?.invoke(attemptToken, reason)
                }
            }
        }

        @SuppressLint("MissingPermission")
        override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
            if (gatt != controllerGatt) return
            worker.execute {
                if (gatt != controllerGatt || controllerNotifiedReady || controllerServicesDiscovered || controllerCccdWriteStarted) return@execute
                controllerServiceDiscoveryWatchdogFuture?.cancel(false)
                controllerServiceDiscoveryWatchdogFuture = null
                controllerServicesDiscovered = true
                if (status != BluetoothGatt.GATT_SUCCESS) {
                    controllerChannelAdapter.onLog?.invoke("发现控制器 GATT 服务失败 (status=$status)")
                    cleanupControllerGatt(closeGatt = true)
                    controllerChannelAdapter.onDisconnected?.invoke(attemptToken, "发现控制器服务失败")
                    return@execute
                }

                val devName = runCatching { gatt.device?.name }.getOrNull()?.trim().orEmpty()
                val devAddr = gatt.device?.address.orEmpty()
                val services = gatt.services.orEmpty()
                val exposesNinebotNus = services.any { uuidMatches(it.uuid.toString(), NinebotNUSConstants.SERVICE_UUID) }
                if (exposesNinebotNus && devAddr.isNotEmpty()) {
                    knownNusDeviceAddresses.add(devAddr.uppercase())
                }
                if (isNinebotDeviceCandidate(devAddr, devName, advertisesNUS = exposesNinebotNus)) {
                    controllerChannelAdapter.onLog?.invoke("检测到九号车辆主蓝牙/NUS 服务，外接控制器通道已拒绝并断开")
                    cleanupControllerGatt(closeGatt = true)
                    controllerChannelAdapter.onDisconnected?.invoke(attemptToken, "不可将九号车辆主蓝牙作为外接控制器连接")
                    return@execute
                }

                val profile = controllerProfile
                val preferredSvcUuids = profile?.preferredServiceUUIDs.orEmpty()
                val fallbackSvcUuids = profile?.fallbackServiceUUIDs.orEmpty()
                val preferredNotifyUuids = profile?.preferredNotifyUUIDs.orEmpty()
                val preferredWriteUuids = profile?.preferredWriteUUIDs.orEmpty()

                val orderedServices = ArrayList<android.bluetooth.BluetoothGattService>()
                for (want in preferredSvcUuids) {
                    if (uuidMatches(want, NinebotNUSConstants.SERVICE_UUID)) continue
                    services.firstOrNull { svc ->
                        !isStandardGattInfrastructureService(svc.uuid.toString()) &&
                            uuidMatches(svc.uuid.toString(), want)
                    }?.let { if (it !in orderedServices) orderedServices.add(it) }
                }
                for (want in fallbackSvcUuids) {
                    if (uuidMatches(want, NinebotNUSConstants.SERVICE_UUID)) continue
                    services.firstOrNull { svc ->
                        !isStandardGattInfrastructureService(svc.uuid.toString()) &&
                            uuidMatches(svc.uuid.toString(), want)
                    }?.let { if (it !in orderedServices) orderedServices.add(it) }
                }

                var foundNotify: BluetoothGattCharacteristic? = null
                var foundWrite: BluetoothGattCharacteristic? = null
                val allowAnyNotify = profile?.allowAnyNotifyCharacteristicFallback != false

                for (svc in orderedServices) {
                    val chars = svc.characteristics.orEmpty()
                    var svcNotify: BluetoothGattCharacteristic? = null
                    for (want in preferredNotifyUuids) {
                        val match = chars.firstOrNull { ch ->
                            uuidMatches(ch.uuid.toString(), want) &&
                                ((ch.properties and (BluetoothGattCharacteristic.PROPERTY_NOTIFY or BluetoothGattCharacteristic.PROPERTY_INDICATE)) != 0)
                        }
                        if (match != null) {
                            svcNotify = match
                            break
                        }
                    }
                    if (svcNotify == null && allowAnyNotify) {
                        svcNotify = chars.firstOrNull { ch ->
                            (ch.properties and (BluetoothGattCharacteristic.PROPERTY_NOTIFY or BluetoothGattCharacteristic.PROPERTY_INDICATE)) != 0
                        }
                    }
                    if (svcNotify == null) continue

                    var svcWrite: BluetoothGattCharacteristic? = null
                    for (want in preferredWriteUuids) {
                        val match = chars.firstOrNull { ch ->
                            uuidMatches(ch.uuid.toString(), want) &&
                                ((ch.properties and (BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE or BluetoothGattCharacteristic.PROPERTY_WRITE)) != 0)
                        }
                        if (match != null) {
                            svcWrite = match
                            break
                        }
                    }
                    if (svcWrite == null &&
                        ((svcNotify.properties and (BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE or BluetoothGattCharacteristic.PROPERTY_WRITE)) != 0)
                    ) {
                        svcWrite = svcNotify
                    }
                    if (svcWrite == null) {
                        svcWrite = chars.firstOrNull { ch ->
                            (ch.properties and (BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE or BluetoothGattCharacteristic.PROPERTY_WRITE)) != 0
                        }
                    }

                    if (foundNotify == null) {
                        foundNotify = svcNotify
                        foundWrite = svcWrite
                    }
                    if (svcWrite != null) {
                        foundNotify = svcNotify
                        foundWrite = svcWrite
                        break
                    }
                }

                if (foundNotify == null) {
                    controllerChannelAdapter.onLog?.invoke("该蓝牙设备不含可用的控制器数据通知通道，已断开")
                    cleanupControllerGatt(closeGatt = true)
                    controllerChannelAdapter.onDisconnected?.invoke(attemptToken, "未找到控制器数据通道")
                    return@execute
                }

                controllerNotifyChar = foundNotify
                controllerWriteChar = foundWrite
                controllerChannelAdapter.onLog?.invoke(
                    "已锁定控制器 GATT 通道：notify=${foundNotify.uuid.toString().uppercase()} | write=${foundWrite?.uuid?.toString()?.uppercase() ?: "只读"}"
                )

                controllerSetupWatchdogFuture?.cancel(false)
                controllerSetupWatchdogFuture = worker.schedule({
                    if (gatt == controllerGatt && !controllerNotifiedReady) {
                        controllerChannelAdapter.onLog?.invoke("控制器通道初始化超时（6 秒），断开重连…")
                        cleanupControllerGatt(closeGatt = true)
                        controllerChannelAdapter.onDisconnected?.invoke(attemptToken, "初始化控制器数据通道超时")
                    }
                }, 6_000L, TimeUnit.MILLISECONDS)

                val enableNotifyAndCccd = {
                    if (gatt == controllerGatt && !controllerNotifiedReady && hasPermissions(appContext)) {
                        gatt.setCharacteristicNotification(foundNotify, true)
                        val cccd = foundNotify.getDescriptor(CCCD_UUID)
                        if (cccd != null) {
                            controllerCccdWriteStarted = true
                            val enableVal = if ((foundNotify.properties and BluetoothGattCharacteristic.PROPERTY_NOTIFY) != 0) {
                                BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                            } else {
                                BluetoothGattDescriptor.ENABLE_INDICATION_VALUE
                            }
                            enqueueControllerOpOnWorker(
                                gatt,
                                ControllerGattOp.WriteDescriptor(cccd, enableVal, retryCount = 0)
                            )
                        } else if (!controllerNotifiedReady) {
                            controllerSetupWatchdogFuture?.cancel(false)
                            controllerSetupWatchdogFuture = null
                            controllerNotifiedReady = true
                            controllerChannelAdapter.onConnected?.invoke(attemptToken, devName, devAddr)
                        }
                    }
                }

                val auxPayload = profile?.preSubscribeAuxiliaryPayload
                val auxSvcUuids = profile?.auxiliaryWriteServiceUUIDs.orEmpty()
                val auxWriteChar = if (auxPayload != null && auxPayload.isNotEmpty() && auxSvcUuids.isNotEmpty()) {
                    services.firstOrNull { svc ->
                        auxSvcUuids.any { want -> uuidMatches(svc.uuid.toString(), want) }
                    }?.characteristics.orEmpty().firstOrNull { ch ->
                        (ch.properties and (BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE or BluetoothGattCharacteristic.PROPERTY_WRITE)) != 0
                    }
                } else {
                    null
                }

                if (auxWriteChar != null && auxPayload != null) {
                    val pinnedAddr = controllerPendingAddress
                    val matchesPinned = pinnedAddr.isNullOrEmpty() || devAddr.equals(pinnedAddr, ignoreCase = true)
                    if (!matchesPinned) {
                        controllerChannelAdapter.onLog?.invoke("检测到连接设备地址与已保存控制器不一致，为保护配对密码已拒绝自动发送并断开，请在设置中重新选择设备")
                        cleanupControllerGatt(closeGatt = true)
                        controllerChannelAdapter.onDisconnected?.invoke(attemptToken, "控制器地址变化，请重新选择设备以校验密码")
                        return@execute
                    }
                    val delayMs = max(0, profile?.preSubscribeDelayMs ?: 120).toLong()
                    controllerBondDelayMs = delayMs
                    controllerPendingEnableNotify = enableNotifyAndCccd
                    val bondWriteType = resolveControllerWriteType(auxWriteChar, preferWithResponse = true)
                    controllerChannelAdapter.onLog?.invoke(
                        "正在向控制器配对通道（${auxWriteChar.uuid.toString().uppercase()}）写入绑定密码，确认后等待 ${delayMs}ms 开启通知…"
                    )
                    enqueueControllerOpOnWorker(
                        gatt,
                        ControllerGattOp.WriteCommand(
                            characteristic = auxWriteChar,
                            chunks = listOf(auxPayload.copyOf()),
                            chunkIndex = 0,
                            writeType = bondWriteType,
                            isBondOp = true
                        )
                    )
                } else {
                    enableNotifyAndCccd()
                }
            }
        }

        @SuppressLint("MissingPermission")
        override fun onCharacteristicWrite(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            status: Int
        ) {
            if (gatt != controllerGatt) return
            worker.execute {
                if (gatt != controllerGatt) return@execute
                val finished = controllerActiveOp as? ControllerGattOp.WriteCommand ?: return@execute
                if (finished.characteristic.uuid != characteristic.uuid ||
                    finished.characteristic.service?.uuid != characteristic.service?.uuid
                ) {
                    return@execute
                }
                controllerOpTimeoutFuture?.cancel(false)
                controllerOpTimeoutFuture = null
                controllerActiveOp = null

                if (finished.isBondOp) {
                    if (status != BluetoothGatt.GATT_SUCCESS) {
                        controllerChannelAdapter.onLog?.invoke("控制器绑定密码写入失败 (status=$status)，断开重连…")
                        cleanupControllerGatt(closeGatt = true)
                        controllerChannelAdapter.onDisconnected?.invoke(attemptToken, "发送控制器绑定密码失败")
                        return@execute
                    }
                    val nextStep = controllerPendingEnableNotify
                    controllerPendingEnableNotify = null
                    if (nextStep != null && !controllerNotifiedReady) {
                        val delayMs = controllerBondDelayMs
                        controllerChannelAdapter.onLog?.invoke("控制器绑定密码写入成功，等待 ${delayMs}ms 后开启数据通知…")
                        controllerPreSubscribeFuture?.cancel(false)
                        controllerPreSubscribeFuture = worker.schedule({
                            if (gatt == controllerGatt && !controllerNotifiedReady) {
                                nextStep()
                            }
                        }, delayMs, TimeUnit.MILLISECONDS)
                    }
                    drainControllerOpQueueOnWorker(gatt)
                    return@execute
                }

                if (status != BluetoothGatt.GATT_SUCCESS) {
                    if (finished.chunkIndex > 0) {
                        // Earlier chunk(s) were already accepted by the peer; reset the link so the peer
                        // can never concatenate the next command onto a buffered partial prefix.
                        controllerChannelAdapter.onLog?.invoke("控制器分片指令写入失败 (status=$status, chunk=${finished.chunkIndex})，断开重连以避免指令拼接…")
                        cleanupControllerGatt(closeGatt = true)
                        controllerChannelAdapter.onDisconnected?.invoke(attemptToken, "控制器分片指令写入失败")
                        return@execute
                    }
                    controllerChannelAdapter.onLog?.invoke("控制器指令写入失败 (status=$status)，已丢弃本条未发残片")
                    drainControllerOpQueueOnWorker(gatt)
                    return@execute
                }

                val nextIdx = finished.chunkIndex + 1
                if (nextIdx < finished.chunks.size) {
                    // Keep multi-chunk command atomic at the head of the queue
                    controllerOpQueue.addFirst(
                        ControllerGattOp.WriteCommand(
                            characteristic = finished.characteristic,
                            chunks = finished.chunks,
                            chunkIndex = nextIdx,
                            writeType = finished.writeType,
                            isBondOp = false
                        )
                    )
                }

                if (finished.writeType == BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE && controllerOpQueue.isNotEmpty()) {
                    controllerOpTimeoutFuture = worker.schedule({
                        if (gatt == controllerGatt && controllerActiveOp == null) {
                            drainControllerOpQueueOnWorker(gatt)
                        }
                    }, 15L, TimeUnit.MILLISECONDS)
                } else {
                    drainControllerOpQueueOnWorker(gatt)
                }
            }
        }

        @SuppressLint("MissingPermission")
        override fun onDescriptorWrite(gatt: BluetoothGatt, descriptor: BluetoothGattDescriptor, status: Int) {
            if (gatt != controllerGatt || descriptor.uuid != CCCD_UUID) return
            worker.execute {
                if (gatt != controllerGatt) return@execute
                if (controllerActiveOp is ControllerGattOp.WriteDescriptor) {
                    controllerOpTimeoutFuture?.cancel(false)
                    controllerOpTimeoutFuture = null
                    controllerActiveOp = null
                }
                if (status != BluetoothGatt.GATT_SUCCESS) {
                    controllerChannelAdapter.onLog?.invoke("开启控制器通知 CCCD 失败 (status=$status)")
                    cleanupControllerGatt(closeGatt = true)
                    controllerChannelAdapter.onDisconnected?.invoke(attemptToken, "开启控制器通知失败")
                    return@execute
                }
                controllerSetupWatchdogFuture?.cancel(false)
                controllerSetupWatchdogFuture = null
                if (!controllerNotifiedReady) {
                    controllerNotifiedReady = true
                    val devName = runCatching { gatt.device?.name }.getOrNull()?.trim().orEmpty()
                    val devAddr = gatt.device?.address.orEmpty()
                    controllerChannelAdapter.onLog?.invoke("外接控制器通知通道已开启（仅只读接收实时遥测）")
                    controllerChannelAdapter.onConnected?.invoke(attemptToken, devName, devAddr)
                }
                drainControllerOpQueueOnWorker(gatt)
            }
        }

        override fun onCharacteristicChanged(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            value: ByteArray
        ) {
            val notifyCh = controllerNotifyChar ?: return
            if (gatt != controllerGatt ||
                characteristic.uuid != notifyCh.uuid ||
                characteristic.service?.uuid != notifyCh.service?.uuid ||
                value.isEmpty()
            ) {
                return
            }
            // Immutable attemptToken bound to this exact BluetoothGatt instance prevents cross-session bleed
            controllerChannelAdapter.onNotification?.invoke(attemptToken, value.copyOf())
        }

        @Deprecated("Deprecated in API 33")
        @Suppress("DEPRECATION")
        override fun onCharacteristicChanged(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic
        ) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) return
            val notifyCh = controllerNotifyChar ?: return
            if (gatt != controllerGatt ||
                characteristic.uuid != notifyCh.uuid ||
                characteristic.service?.uuid != notifyCh.service?.uuid
            ) {
                return
            }
            val bytes = characteristic.value ?: return
            if (bytes.isEmpty()) return
            controllerChannelAdapter.onNotification?.invoke(attemptToken, bytes.copyOf())
        }
    }

    @SuppressLint("MissingPermission")
    @Suppress("DEPRECATION")
    private fun writeControllerCharCompat(
        gatt: BluetoothGatt,
        ch: BluetoothGattCharacteristic,
        data: ByteArray,
        writeType: Int
    ): Boolean {
        return runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                gatt.writeCharacteristic(ch, data, writeType) == BluetoothStatusCodes.SUCCESS
            } else {
                ch.writeType = writeType
                ch.value = data
                gatt.writeCharacteristic(ch)
            }
        }.getOrDefault(false)
    }

    @SuppressLint("MissingPermission")
    @Suppress("DEPRECATION")
    private fun writeControllerDescriptorCompat(
        gatt: BluetoothGatt,
        desc: BluetoothGattDescriptor,
        value: ByteArray
    ): Boolean {
        return runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                gatt.writeDescriptor(desc, value) == BluetoothStatusCodes.SUCCESS
            } else {
                desc.value = value
                gatt.writeDescriptor(desc)
            }
        }.getOrDefault(false)
    }

    // ==================== Smart BMS Tertiary GATT Channel ====================

    @SuppressLint("MissingPermission")
    private fun emitConnectedBmsDevicesOnWorker() {
        val adapter = btAdapter ?: return
        if (!adapter.isEnabled || !hasPermissions(appContext)) return
        val connected = runCatching { btManager?.getConnectedDevices(BluetoothProfile.GATT) }.getOrNull().orEmpty()
        for (dev in connected) {
            if (dev.address == activeGatt?.device?.address || dev.address == controllerGatt?.device?.address) continue
            val name = runCatching { dev.name }.getOrNull()?.trim().orEmpty()
            val cachedUuids = runCatching { dev.uuids }.getOrNull()
                ?.map { it.uuid.toString().uppercase() }
                .orEmpty()
            if (isNinebotDeviceCandidate(dev.address, name, advertisedServiceUUIDs = cachedUuids)) continue
            val candidate = BLEDiscoveredDevice(
                id = dev.address,
                name = name.ifEmpty { "BMS / 计量模块 (系统已连)" },
                rssi = 0,
                advertisesNUS = false,
                advertisedServiceUUIDs = cachedUuids,
                nameSource = if (name.isEmpty()) BLEDiscoveredDevice.NameSource.PLACEHOLDER else BLEDiscoveredDevice.NameSource.CACHED
            )
            if (candidate.isNinebotCandidate) continue
            discoveredDevices[dev.address] = dev
            bmsChannelAdapter.onDiscoveredDevice?.invoke(candidate)
        }
    }

    @SuppressLint("MissingPermission")
    private fun findConnectedBmsDeviceOnWorker(excludingAddress: String? = null): BluetoothDevice? {
        val targetName = bmsPendingNameHint
        val targetMac = bmsPendingAddress
        if ((targetName.isNullOrEmpty() && targetMac.isNullOrEmpty()) || !hasPermissions(appContext)) return null
        val ninebotAddr = activeGatt?.device?.address
        val ctrlAddr = controllerGatt?.device?.address
        val gattConnected = runCatching { btManager?.getConnectedDevices(BluetoothProfile.GATT) }.getOrNull().orEmpty()
            .filter { it.address != excludingAddress && it.address != ninebotAddr && it.address != ctrlAddr }
        for (dev in gattConnected) {
            discoveredDevices[dev.address] = dev
        }
        if (!targetMac.isNullOrEmpty()) {
            gattConnected.firstOrNull { it.address.equals(targetMac, ignoreCase = true) }?.let { return it }
        }
        if (!targetName.isNullOrEmpty()) {
            return gattConnected.firstOrNull { dev ->
                matchesControllerNameHint(runCatching { dev.name }.getOrNull(), targetName)
            }
        }
        return null
    }

    @SuppressLint("MissingPermission")
    private fun attemptBmsConnectOnWorker() {
        val adapter = btAdapter
        if (adapter == null) {
            bmsChannelAdapter.onDisconnected?.invoke("当前设备不支持 BLE")
            return
        }
        if (!hasPermissions(appContext)) {
            bmsChannelAdapter.onLog?.invoke("未授予蓝牙扫描/连接权限，无法连接 BMS / 计量模块")
            bmsChannelAdapter.onDisconnected?.invoke("未授予蓝牙权限")
            return
        }
        if (!adapter.isEnabled) {
            bmsChannelAdapter.onLog?.invoke("系统蓝牙未开启，等待开启后重试…")
            bmsChannelAdapter.onDisconnected?.invoke("系统蓝牙已关闭")
            return
        }

        val ninebotAddr = activeGatt?.device?.address
        val ctrlAddr = controllerGatt?.device?.address
        val savedMac = bmsPendingAddress
        if (savedMac != null && savedMac != ninebotAddr && savedMac != ctrlAddr && BluetoothAdapter.checkBluetoothAddress(savedMac)) {
            val dev = runCatching { adapter.getRemoteDevice(savedMac) }.getOrNull()
            if (dev != null) {
                bmsChannelAdapter.onLog?.invoke("尝试直连上次记录的 BMS 地址 ($savedMac)…")
                initiateBmsGattConnection(dev, isSavedMacAttempt = true)
                return
            }
        }

        val connectedMatch = findConnectedBmsDeviceOnWorker()
        if (connectedMatch != null) {
            val label = runCatching { connectedMatch.name }.getOrNull()?.takeIf { it.isNotBlank() } ?: connectedMatch.address
            bmsChannelAdapter.onLog?.invoke("发现系统已连的 BMS ($label · ${connectedMatch.address})，直接建链…")
            initiateBmsGattConnection(connectedMatch, isSavedMacAttempt = false)
            return
        }

        val targetName = bmsPendingNameHint
        if (!targetName.isNullOrEmpty()) {
            val cached = discoveredDevices.values.firstOrNull { dev ->
                dev.address != ninebotAddr && dev.address != ctrlAddr &&
                    matchesControllerNameHint(runCatching { dev.name }.getOrNull(), targetName)
            }
            if (cached != null) {
                initiateBmsGattConnection(cached, isSavedMacAttempt = false)
                return
            }
            bmsChannelAdapter.onLog?.invoke("正在扫描名称包含 $targetName 的 BMS / 计量模块…")
            syncUnderlyingScanOnWorker()
        } else if (!savedMac.isNullOrEmpty()) {
            bmsChannelAdapter.onLog?.invoke("正在扫描目标 BMS / 计量模块 ($savedMac)…")
            syncUnderlyingScanOnWorker()
        } else {
            bmsChannelAdapter.onDisconnected?.invoke("未指定 BMS / 计量模块设备")
        }
    }

    @SuppressLint("MissingPermission")
    private fun initiateBmsGattConnection(device: BluetoothDevice, isSavedMacAttempt: Boolean = false) {
        cleanupBmsGatt(closeGatt = true)
        bmsWriteChar = null
        bmsNotifyChar = null
        bmsActiveServiceUuid = null
        bmsNotifiedReady = false
        bmsServicesDiscoveryStarted = false
        bmsServicesDiscovered = false
        bmsCccdWriteStarted = false
        val gatt = device.connectGatt(appContext, false, bmsGattCallback, BluetoothDevice.TRANSPORT_LE)
        bmsGatt = gatt
        syncUnderlyingScanOnWorker()
        if (isSavedMacAttempt && gatt != null) {
            bmsSavedMacFallbackFuture = worker.schedule({
                if (bmsGatt == gatt && bmsConnectedAddress == null) {
                    bmsFallbackScanWhileConnecting = true
                    bmsChannelAdapter.onLog?.invoke("上次记录的 BMS 地址 (${device.address}) 暂未响应，自动切换广播扫描兜底…")
                    val alt = findConnectedBmsDeviceOnWorker(excludingAddress = device.address)
                    if (alt != null) {
                        initiateBmsGattConnection(alt, isSavedMacAttempt = false)
                    } else {
                        syncUnderlyingScanOnWorker()
                    }
                }
            }, 2_500L, TimeUnit.MILLISECONDS)
        }
    }

    @SuppressLint("MissingPermission")
    private fun startBmsServiceDiscoveryOnce(
        gatt: BluetoothGatt,
        allowRetryIfNotDiscovered: Boolean = false
    ) {
        if (gatt != bmsGatt || bmsServicesDiscovered || bmsNotifiedReady) return
        if (!allowRetryIfNotDiscovered && bmsServicesDiscoveryStarted) return
        bmsServiceDiscoveryWatchdogFuture?.cancel(false)
        bmsServiceDiscoveryWatchdogFuture = null

        val started = runCatching { gatt.discoverServices() }.getOrDefault(false)
        if (!started) {
            bmsServicesDiscoveryStarted = false
            bmsServiceDiscoveryBusyRetries += 1
            if (bmsServiceDiscoveryBusyRetries <= 4) {
                bmsChannelAdapter.onLog?.invoke("BMS discoverServices 暂被系统拒绝（第 $bmsServiceDiscoveryBusyRetries 次），600ms 后重试…")
                bmsServiceDiscoveryWatchdogFuture = worker.schedule({
                    if (gatt == bmsGatt && !bmsServicesDiscovered && !bmsNotifiedReady) {
                        startBmsServiceDiscoveryOnce(gatt, allowRetryIfNotDiscovered = true)
                    }
                }, 600L, TimeUnit.MILLISECONDS)
            } else {
                bmsChannelAdapter.onLog?.invoke("BMS 服务发现连续失败，断开重连…")
                cleanupBmsGatt(closeGatt = true)
                bmsChannelAdapter.onDisconnected?.invoke("启动 BMS 服务发现失败")
            }
            return
        }

        bmsServicesDiscoveryStarted = true
        bmsServiceDiscoveryBusyRetries = 0
        bmsServiceDiscoveryWatchdogFuture = worker.schedule({
            if (gatt == bmsGatt && !bmsServicesDiscovered && !bmsNotifiedReady) {
                bmsServiceDiscoveryTimeouts += 1
                if (bmsServiceDiscoveryTimeouts == 1) {
                    bmsChannelAdapter.onLog?.invoke("BMS 服务发现 4 秒无回调，重试 discoverServices()…")
                    bmsServicesDiscoveryStarted = false
                    startBmsServiceDiscoveryOnce(gatt, allowRetryIfNotDiscovered = true)
                } else {
                    bmsChannelAdapter.onLog?.invoke("BMS 服务发现超时，断开重连…")
                    cleanupBmsGatt(closeGatt = true)
                    bmsChannelAdapter.onDisconnected?.invoke("发现 BMS 服务超时")
                }
            }
        }, 4_000L, TimeUnit.MILLISECONDS)
    }

    @SuppressLint("MissingPermission")
    private fun cleanupBmsGatt(closeGatt: Boolean) {
        bmsServiceDiscoveryWatchdogFuture?.cancel(false)
        bmsServiceDiscoveryWatchdogFuture = null
        bmsSavedMacFallbackFuture?.cancel(false)
        bmsSavedMacFallbackFuture = null
        bmsSetupTimeoutFuture?.cancel(false)
        bmsSetupTimeoutFuture = null
        bmsCccdRetryFuture?.cancel(false)
        bmsCccdRetryFuture = null
        bmsRemainingChannels.clear()
        bmsFallbackScanWhileConnecting = false
        val g = bmsGatt
        bmsGatt = null
        bmsConnectedAddress = null
        bmsWriteChar = null
        bmsNotifyChar = null
        bmsActiveServiceUuid = null
        bmsNotifiedReady = false
        bmsActiveNotifyEnabled = false
        bmsServicesDiscoveryStarted = false
        bmsServicesDiscovered = false
        bmsCccdWriteStarted = false
        bmsServiceDiscoveryBusyRetries = 0
        bmsServiceDiscoveryTimeouts = 0
        if (g != null && closeGatt && hasPermissions(appContext)) {
            runCatching { g.disconnect() }
            runCatching { g.close() }
        }
    }

    private fun tryNextBmsReadChannelOnWorker(): Boolean {
        val gatt = bmsGatt ?: return false
        if (bmsConnectedAddress == null || !bmsNotifiedReady || bmsProfile?.additionalChannels?.isNotEmpty() != true) {
            return false
        }
        return useNextBmsChannelOnWorker(gatt)
    }

    private fun advanceBmsChannelOrDisconnectOnWorker(gatt: BluetoothGatt) {
        if (gatt != bmsGatt) return
        if (!useNextBmsChannelOnWorker(gatt)) {
            bmsSetupTimeoutFuture?.cancel(false)
            bmsSetupTimeoutFuture = null
            bmsChannelAdapter.onLog?.invoke("没有其他可用的 BMS 蓝牙通道，断开重试")
            cleanupBmsGatt(closeGatt = true)
            bmsChannelAdapter.onDisconnected?.invoke("未找到可用 BMS 蓝牙通道")
        }
    }

    @SuppressLint("MissingPermission")
    private fun useNextBmsChannelOnWorker(gatt: BluetoothGatt): Boolean {
        if (gatt != bmsGatt || bmsRemainingChannels.isEmpty()) return false
        bmsNotifiedReady = false
        bmsCccdWriteStarted = false
        bmsSetupTimeoutFuture?.cancel(false)
        bmsCccdRetryFuture?.cancel(false)
        bmsCccdRetryFuture = null
        bmsSetupTimeoutFuture = worker.schedule({
            if (bmsGatt == gatt && !bmsNotifiedReady) {
                bmsChannelAdapter.onLog?.invoke("BMS 通道初始化超时（8s），尝试下一候选通道…")
                advanceBmsChannelOrDisconnectOnWorker(gatt)
            }
        }, 8_000L, TimeUnit.MILLISECONDS)

        val previous = bmsNotifyChar
        val next = bmsRemainingChannels.removeFirst()
        val sameNotifyHandle = previous != null &&
            previous.uuid == next.notifyChar.uuid &&
            previous.instanceId == next.notifyChar.instanceId &&
            bmsActiveNotifyEnabled
        if (previous != null && !sameNotifyHandle) {
            runCatching { gatt.setCharacteristicNotification(previous, false) }
            bmsActiveNotifyEnabled = false
        }

        bmsNotifyChar = next.notifyChar
        bmsWriteChar = next.writeChar
        bmsActiveServiceUuid = next.serviceUuid
        bmsChannelAdapter.onLog?.invoke(
            "已锁定 BMS 通道：svc=${next.serviceUuid} | notify=${next.notifyChar.uuid.toString().uppercase()} | write=${next.writeChar?.uuid?.toString()?.uppercase() ?: "只读"}"
        )

        if (sameNotifyHandle) {
            markBmsChannelReadyOnWorker(gatt, next.notifyChar)
            return true
        }

        gatt.setCharacteristicNotification(next.notifyChar, true)
        val cccd = next.notifyChar.getDescriptor(CCCD_UUID)
        if (cccd != null) {
            bmsCccdWriteStarted = true
            val enableVal = if ((next.notifyChar.properties and BluetoothGattCharacteristic.PROPERTY_NOTIFY) != 0) {
                BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
            } else {
                BluetoothGattDescriptor.ENABLE_INDICATION_VALUE
            }
            if (!writeControllerDescriptorCompat(gatt, cccd, enableVal)) {
                bmsCccdRetryFuture = worker.schedule({
                    if (bmsGatt == gatt && bmsNotifyChar?.instanceId == next.notifyChar.instanceId && !bmsNotifiedReady) {
                        if (!writeControllerDescriptorCompat(gatt, cccd, enableVal)) {
                            bmsChannelAdapter.onLog?.invoke("开启 BMS 通知 CCCD 请求被系统拒绝，尝试下一候选通道…")
                            advanceBmsChannelOrDisconnectOnWorker(gatt)
                        }
                    }
                }, 150L, TimeUnit.MILLISECONDS)
            }
        } else {
            markBmsChannelReadyOnWorker(gatt, next.notifyChar)
        }
        return true
    }

    @SuppressLint("MissingPermission")
    private fun markBmsChannelReadyOnWorker(gatt: BluetoothGatt, notify: BluetoothGattCharacteristic) {
        if (gatt != bmsGatt || bmsNotifiedReady) return
        bmsSetupTimeoutFuture?.cancel(false)
        bmsSetupTimeoutFuture = null
        bmsCccdRetryFuture?.cancel(false)
        bmsCccdRetryFuture = null
        bmsNotifiedReady = true
        bmsActiveNotifyEnabled = true
        val devName = runCatching { gatt.device?.name }.getOrNull()?.trim().orEmpty()
        val devAddr = gatt.device?.address.orEmpty()
        val svcUuid = bmsActiveServiceUuid ?: notify.service?.uuid?.toString()?.uppercase()
        bmsChannelAdapter.onLog?.invoke(
            "BMS 通知通道已开启（写入 ${bmsWriteChar?.uuid?.toString()?.uppercase() ?: "无"}、通知 ${notify.uuid.toString().uppercase()}）"
        )
        bmsChannelAdapter.onConnected?.invoke(devName, devAddr, svcUuid)
    }

    private val bmsGattCallback = object : BluetoothGattCallback() {
        @SuppressLint("MissingPermission")
        override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
            if (gatt != bmsGatt) return
            if (status == BluetoothGatt.GATT_SUCCESS && newState == BluetoothProfile.STATE_CONNECTED) {
                worker.execute {
                    if (gatt != bmsGatt) return@execute
                    bmsSavedMacFallbackFuture?.cancel(false)
                    bmsSavedMacFallbackFuture = null
                    bmsFallbackScanWhileConnecting = false
                    syncUnderlyingScanOnWorker()
                    bmsConnectedAddress = gatt.device?.address
                    bmsChannelAdapter.onLog?.invoke("BMS 物理建链成功，开始发现 GATT 数据服务…")
                    startBmsServiceDiscoveryOnce(gatt)
                }
            } else {
                worker.execute {
                    cleanupBmsGatt(closeGatt = true)
                    val reason = if (status == BluetoothGatt.GATT_SUCCESS) "BMS 蓝牙已断开" else "BMS 建链失败 (status=$status)"
                    bmsChannelAdapter.onDisconnected?.invoke(reason)
                }
            }
        }

        @SuppressLint("MissingPermission")
        override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
            if (gatt != bmsGatt) return
            worker.execute {
                if (gatt != bmsGatt || bmsNotifiedReady || bmsCccdWriteStarted) return@execute
                bmsServiceDiscoveryWatchdogFuture?.cancel(false)
                bmsServiceDiscoveryWatchdogFuture = null
                bmsServicesDiscovered = true
                if (status != BluetoothGatt.GATT_SUCCESS) {
                    bmsChannelAdapter.onLog?.invoke("发现 BMS GATT 服务失败 (status=$status)")
                    cleanupBmsGatt(closeGatt = true)
                    bmsChannelAdapter.onDisconnected?.invoke("发现 BMS 服务失败")
                    return@execute
                }

                val profile = bmsProfile
                val services = gatt.services.orEmpty()
                bmsRemainingChannels.clear()
                val candidateSvcUuids = profile?.allCandidateServiceUUIDs.orEmpty()
                val matchedServices = ArrayList<android.bluetooth.BluetoothGattService>()
                for (want in candidateSvcUuids) {
                    for (svc in services) {
                        if (uuidMatches(svc.uuid.toString(), want) && svc !in matchedServices) {
                            matchedServices.add(svc)
                        }
                    }
                }

                if (profile != null) {
                    for (svc in matchedServices) {
                        val chars = svc.characteristics.orEmpty()
                        val props = chars.map { ch ->
                            BMSBLECharacteristic(
                                uuid = ch.uuid.toString(),
                                canWrite = (ch.properties and (BluetoothGattCharacteristic.PROPERTY_WRITE or BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE)) != 0,
                                canNotify = (ch.properties and (BluetoothGattCharacteristic.PROPERTY_NOTIFY or BluetoothGattCharacteristic.PROPERTY_INDICATE)) != 0
                            )
                        }
                        val svcUuid = svc.uuid.toString().uppercase()
                        for (pair in profile.endpoints(svcUuid, props)) {
                            bmsRemainingChannels.addLast(
                                BmsResolvedChannel(
                                    serviceUuid = svcUuid,
                                    writeChar = pair.write?.let { chars[it] },
                                    notifyChar = chars[pair.notify]
                                )
                            )
                        }
                    }
                }

                // Never fall back to standard Bluetooth SIG infrastructure services
                // (e.g. 0x1800 Generic Access, 0x1801 Generic Attribute / 2A05 Service Changed, 0x180A Device Info),
                // while preserving support for custom 128-bit UART bridge services when no candidate service matched.
                if (bmsRemainingChannels.isEmpty() && matchedServices.isEmpty() && (profile?.allowAnyNotifyCharacteristicFallback != false)) {
                    for (svc in services) {
                        val svcUuid = svc.uuid.toString().uppercase()
                        if (isStandardGattInfrastructureService(svcUuid)) continue
                        val chars = svc.characteristics.orEmpty()
                        val n = chars.firstOrNull { ch ->
                            !uuidMatches(ch.uuid.toString(), "2A05") &&
                                ((ch.properties and (BluetoothGattCharacteristic.PROPERTY_NOTIFY or BluetoothGattCharacteristic.PROPERTY_INDICATE)) != 0)
                        } ?: continue
                        val w = if ((n.properties and (BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE or BluetoothGattCharacteristic.PROPERTY_WRITE)) != 0) {
                            n
                        } else {
                            chars.firstOrNull { ch ->
                                !uuidMatches(ch.uuid.toString(), "2B29") &&
                                    ((ch.properties and (BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE or BluetoothGattCharacteristic.PROPERTY_WRITE)) != 0)
                            }
                        }
                        bmsRemainingChannels.addLast(BmsResolvedChannel(serviceUuid = svcUuid, writeChar = w, notifyChar = n))
                        break
                    }
                }

                if (bmsRemainingChannels.isEmpty()) {
                    val foundList = services.joinToString(", ") { it.uuid.toString().uppercase() }.ifEmpty { "无" }
                    bmsChannelAdapter.onLog?.invoke("该蓝牙设备不含可用的 BMS 数据通道（设备服务列表：$foundList），已断开")
                    cleanupBmsGatt(closeGatt = true)
                    bmsChannelAdapter.onDisconnected?.invoke("未找到 BMS 数据通道")
                    return@execute
                }

                advanceBmsChannelOrDisconnectOnWorker(gatt)
            }
        }

        @SuppressLint("MissingPermission")
        override fun onDescriptorWrite(gatt: BluetoothGatt, descriptor: BluetoothGattDescriptor, status: Int) {
            if (gatt != bmsGatt || descriptor.uuid != CCCD_UUID) return
            worker.execute {
                val activeNotify = bmsNotifyChar ?: return@execute
                if (descriptor.characteristic.uuid != activeNotify.uuid ||
                    descriptor.characteristic.instanceId != activeNotify.instanceId
                ) {
                    return@execute
                }
                if (status != BluetoothGatt.GATT_SUCCESS) {
                    bmsChannelAdapter.onLog?.invoke("开启 BMS 通知 CCCD 失败 (status=$status)")
                    advanceBmsChannelOrDisconnectOnWorker(gatt)
                    return@execute
                }
                markBmsChannelReadyOnWorker(gatt, activeNotify)
            }
        }

        override fun onCharacteristicChanged(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic,
            value: ByteArray
        ) {
            val activeNotify = bmsNotifyChar
            if (gatt != bmsGatt || !bmsNotifiedReady || activeNotify == null ||
                characteristic.uuid != activeNotify.uuid ||
                characteristic.instanceId != activeNotify.instanceId ||
                value.isEmpty()
            ) {
                return
            }
            bmsChannelAdapter.onNotification?.invoke(value.copyOf())
        }

        @Deprecated("Deprecated in API 33")
        @Suppress("DEPRECATION")
        override fun onCharacteristicChanged(
            gatt: BluetoothGatt,
            characteristic: BluetoothGattCharacteristic
        ) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) return
            val activeNotify = bmsNotifyChar
            if (gatt != bmsGatt || !bmsNotifiedReady || activeNotify == null ||
                characteristic.uuid != activeNotify.uuid ||
                characteristic.instanceId != activeNotify.instanceId
            ) {
                return
            }
            val bytes = characteristic.value ?: return
            if (bytes.isEmpty()) return
            bmsChannelAdapter.onNotification?.invoke(bytes.copyOf())
        }
    }

    @SuppressLint("MissingPermission")
    @Suppress("DEPRECATION")
    private fun writeBmsCharCompat(
        gatt: BluetoothGatt,
        ch: BluetoothGattCharacteristic,
        data: ByteArray,
        preferWithResponse: Boolean
    ) {
        val supportsWithResp = (ch.properties and BluetoothGattCharacteristic.PROPERTY_WRITE) != 0
        val supportsNoResp = (ch.properties and BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE) != 0
        val writeType = when {
            preferWithResponse && supportsWithResp -> BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
            !preferWithResponse && supportsNoResp -> BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
            supportsNoResp -> BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
            else -> BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            gatt.writeCharacteristic(ch, data, writeType)
        } else {
            ch.writeType = writeType
            ch.value = data
            gatt.writeCharacteristic(ch)
        }
    }
}
