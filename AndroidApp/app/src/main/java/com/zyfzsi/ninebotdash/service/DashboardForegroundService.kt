// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.service

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import com.zyfzsi.ninebotdash.ui.MainActivity

/**
 * Foreground keep-alive service ensuring uninterrupted 848x480 H.264 UDP streaming,
 * 50 Hz IMU/GPS fusion, and V2 BLE polling while the phone screen is locked in a pocket.
 *
 * Android 14+ (`API 34+`) safe: dynamically passes only the `FOREGROUND_SERVICE_TYPE_*`
 * flags whose runtime permissions are currently granted.
 */
class DashboardForegroundService : Service() {

    companion object {
        private const val CHANNEL_ID = "ninebotdash_streaming"
        private const val NOTIFICATION_ID = 5012
        const val ACTION_START = "com.zyfzsi.ninebotdash.action.START"
        const val ACTION_STOP = "com.zyfzsi.ninebotdash.action.STOP"
        const val ACTION_UPDATE = "com.zyfzsi.ninebotdash.action.UPDATE"
        const val EXTRA_STATUS_TEXT = "status_text"
        const val EXTRA_TITLE = "title_text"
        private const val EXTRA_START_TOKEN = "start_token"

        private val fgsStateLock = Any()
        private var nextStartToken: Long = 1L
        private val pendingStartTokens = LinkedHashSet<Long>()
        private var stopRequestedWhilePending: Boolean = false

        @Volatile
        var lastStartedWithLocation: Boolean = false
            internal set

        /**
         * Returns ordered foreground-service type masks from strongest to safest fallback.
         * Never lets a `CONNECTED_DEVICE` SecurityException strip `LOCATION` when location
         * permission is granted.
         */
        fun foregroundServiceTypeCandidates(
            sdkInt: Int,
            hasLocationPermission: Boolean,
            hasConnectedDevicePermission: Boolean
        ): List<Int> {
            if (sdkInt < Build.VERSION_CODES.Q) return listOf(0)
            val candidates = ArrayList<Int>(4)
            if (hasConnectedDevicePermission && hasLocationPermission) {
                candidates.add(
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE or
                        ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
                )
            }
            if (hasLocationPermission) {
                candidates.add(ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
            }
            if (hasConnectedDevicePermission) {
                candidates.add(ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
            }
            val finalFallback = if (sdkInt >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            } else {
                0
            }
            candidates.add(finalFallback)
            return candidates.distinct()
        }

        fun start(context: Context, title: String = "NinebotDash 正在投屏到九号 5 寸仪表"): Boolean {
            var failure: Throwable? = null
            val started = synchronized(fgsStateLock) {
                val token = nextStartToken++
                val intent = Intent(context, DashboardForegroundService::class.java).apply {
                    action = ACTION_START
                    putExtra(EXTRA_TITLE, title)
                    putExtra(EXTRA_START_TOKEN, token)
                }
                stopRequestedWhilePending = false
                val result = runCatching {
                    ContextCompat.startForegroundService(context, intent)
                }
                if (result.isSuccess) {
                    pendingStartTokens.add(token)
                    true
                } else {
                    failure = result.exceptionOrNull()
                    if (pendingStartTokens.isEmpty()) stopRequestedWhilePending = false
                    false
                }
            }
            failure?.let { t ->
                runCatching {
                    DashboardRuntime.get(context).appendLog(
                        "⚠️ 启动前台保活服务失败（可能受系统后台启动限制）：${t.message ?: t.javaClass.simpleName}",
                        "SYS"
                    )
                }
            }
            return started
        }

        fun updateNotification(
            context: Context,
            statusText: String,
            title: String = "NinebotDash 正在投屏到九号仪表"
        ) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            val active = runCatching {
                nm.activeNotifications.any { it.id == NOTIFICATION_ID }
            }.getOrDefault(false)
            if (active) {
                nm.notify(NOTIFICATION_ID, buildNotification(context, statusText, title))
            }
        }

        fun stop(context: Context) {
            synchronized(fgsStateLock) {
                if (pendingStartTokens.isNotEmpty()) {
                    // A startForegroundService() call is in flight to the OS; let onStartCommand()
                    // fulfill startForeground() first and immediately tear down by startId so
                    // Android 8+ never throws ForegroundServiceDidNotStartInTimeException.
                    stopRequestedWhilePending = true
                } else {
                    stopRequestedWhilePending = false
                    runCatching {
                        context.stopService(Intent(context, DashboardForegroundService::class.java))
                    }
                }
            }
        }

        private fun buildNotification(
            context: Context,
            text: String,
            title: String = "NinebotDash 正在投屏到九号仪表"
        ): Notification {
            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val openPending = PendingIntent.getActivity(
                context, 0, openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val stopIntent = Intent(context, DashboardForegroundService::class.java).apply {
                action = ACTION_STOP
            }
            val stopPending = PendingIntent.getService(
                context, 1, stopIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            return NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.stat_sys_data_bluetooth)
                .setContentTitle(title)
                .setContentText(text)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setContentIntent(openPending)
                .addAction(android.R.drawable.ic_media_pause, "停止投屏", stopPending)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .build()
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        ensureChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                DashboardRuntime.get(this).stopNinebotStreaming()
                stopSelf()
                return START_NOT_STICKY
            }

            else -> {
                if (intent == null) {
                    stopSelf(startId)
                    return START_NOT_STICKY
                }
                val title = intent.getStringExtra(EXTRA_TITLE) ?: "NinebotDash 正在投屏到九号仪表"
                val statusText = intent.getStringExtra(EXTRA_STATUS_TEXT) ?: "后台锁屏运行中，正在向仪表投屏"
                val startToken = intent.getLongExtra(EXTRA_START_TOKEN, 0L)
                startForegroundSafe(buildNotification(this, statusText, title))
                val shouldStopNow = synchronized(fgsStateLock) {
                    if (startToken != 0L) {
                        pendingStartTokens.remove(startToken)
                    }
                    val deferredStop = stopRequestedWhilePending
                    if (pendingStartTokens.isEmpty()) {
                        stopRequestedWhilePending = false
                    }
                    deferredStop || !DashboardRuntime.get(this).uiState.value.isStreamingToNinebot
                }
                if (shouldStopNow) {
                    // Always stop only after startForegroundSafe() has satisfied Android O+ FGS contract,
                    // using stopSelf(startId) so a newer concurrent start command is never cancelled.
                    releaseLocks()
                    ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
                    stopSelf(startId)
                    return START_NOT_STICKY
                }
                acquireLocks()
                return START_NOT_STICKY
            }
        }
    }

    override fun onDestroy() {
        // Never wipe companion pendingStartTokens here: an older dying service instance must not
        // clear tokens belonging to a newly scheduled startForegroundService() call.
        lastStartedWithLocation = false
        releaseLocks()
        super.onDestroy()
    }

    private fun hasConnectedDeviceFgsPermission(): Boolean {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CHANGE_WIFI_STATE) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            return true
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            return true
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.NEARBY_WIFI_DEVICES) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            return true
        }
        return false
    }

    private fun startForegroundSafe(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val hasLoc = ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) ==
                PackageManager.PERMISSION_GRANTED ||
                ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_COARSE_LOCATION) ==
                PackageManager.PERMISSION_GRANTED
            val hasConnectedDev = hasConnectedDeviceFgsPermission()
            val candidates = foregroundServiceTypeCandidates(
                sdkInt = Build.VERSION.SDK_INT,
                hasLocationPermission = hasLoc,
                hasConnectedDevicePermission = hasConnectedDev
            )
            var lastError: SecurityException? = null
            for (fgsType in candidates) {
                try {
                    ServiceCompat.startForeground(this, NOTIFICATION_ID, notification, fgsType)
                    val wantsLocation = hasLoc
                    val gotLocation = (fgsType and ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION) != 0
                    lastStartedWithLocation = gotLocation
                    if (wantsLocation && !gotLocation && lastError != null) {
                        runCatching {
                            DashboardRuntime.get(this).appendLog(
                                "⚠️ 后台启动定位前台服务受系统限制，已降级保活；请在设置中将「后台定位权限」设为「始终允许」以防止锁屏 GPS 中断",
                                "GPS"
                            )
                        }
                    }
                    return
                } catch (e: SecurityException) {
                    lastError = e
                }
            }
            // Ultimate safety net if all typed candidates fail on a heavily customized OEM ROM
            lastStartedWithLocation = false
            startForeground(NOTIFICATION_ID, notification)
        } else {
            lastStartedWithLocation = true
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun acquireLocks() {
        if (wakeLock == null) {
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
            wakeLock = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "NinebotDash::StreamWakeLock")?.apply {
                setReferenceCounted(false)
                acquire(6 * 60 * 60 * 1000L) // 6h safety cap
            }
        }
        if (wifiLock == null) {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                WifiManager.WIFI_MODE_FULL_LOW_LATENCY
            } else {
                @Suppress("DEPRECATION")
                WifiManager.WIFI_MODE_FULL_HIGH_PERF
            }
            wifiLock = wm?.createWifiLock(mode, "NinebotDash::WifiLowLatencyLock")?.apply {
                setReferenceCounted(false)
                acquire()
            }
        }
    }

    private fun releaseLocks() {
        runCatching { wakeLock?.takeIf { it.isHeld }?.release() }
        wakeLock = null
        runCatching { wifiLock?.takeIf { it.isHeld }?.release() }
        wifiLock = null
    }

    private fun ensureChannel() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (nm.getNotificationChannel(CHANNEL_ID) == null) {
            val ch = NotificationChannel(
                CHANNEL_ID,
                "仪表投屏后台保活",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "保持锁屏或后台期间九号仪表投屏稳定运行"
                setShowBadge(false)
            }
            nm.createNotificationChannel(ch)
        }
    }
}
