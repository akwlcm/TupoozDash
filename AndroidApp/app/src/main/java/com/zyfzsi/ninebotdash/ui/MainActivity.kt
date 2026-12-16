// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.ui

import android.Manifest
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.provider.Settings
import android.view.WindowManager
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.DpSize
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import com.zyfzsi.ninebotdash.ble.AndroidBleTransport
import com.zyfzsi.ninebotdash.sensor.LocationPermissionPolicy
import com.zyfzsi.ninebotdash.service.DashboardRuntime
import com.zyfzsi.ninebotdash.stream.NinebotP2pManager
import com.zyfzsi.ninebotdash.stream.TupoozWifiConnector

class MainActivity : ComponentActivity() {

    private lateinit var runtime: DashboardRuntime
    private var showBackgroundLocationRationale by mutableStateOf(false)
    private var pendingExplicitBackgroundRequest = false
    private var backgroundLocationRequestStartedAtMs: Long = 0L

    private val permissionLauncher = registerForActivityResult(
        ActivityResultContracts.RequestMultiplePermissions()
    ) { results ->
        runtime.onPermissionsUpdated()
        val denied = results.filterValues { !it }.keys
        if (denied.isNotEmpty()) {
            runtime.appendLog("部分权限未授予：${denied.joinToString()}", "SYS")
        }
        val fineGranted = hasFineLocationPermission()
        val bgGranted = hasRawBackgroundLocationPermission()
        if (pendingExplicitBackgroundRequest) {
            pendingExplicitBackgroundRequest = false
            if (LocationPermissionPolicy.needsSeparateBackgroundRequest(Build.VERSION.SDK_INT, fineGranted, bgGranted)) {
                runtime.markBackgroundLocationPrompted()
                showBackgroundLocationRationale = true
            }
        } else if (results[Manifest.permission.ACCESS_FINE_LOCATION] == true &&
            LocationPermissionPolicy.shouldPromptBackgroundUpgrade(
                sdkInt = Build.VERSION.SDK_INT,
                hasFineLocation = fineGranted,
                hasRawBackgroundLocation = bgGranted,
                alreadyPrompted = runtime.hasPromptedBackgroundLocation()
            )
        ) {
            runtime.markBackgroundLocationPrompted()
            showBackgroundLocationRationale = true
        }
    }

    private val backgroundLocationLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        runtime.onPermissionsUpdated()
        val effectiveGranted = granted || hasRawBackgroundLocationPermission()
        if (effectiveGranted) {
            runtime.appendLog("已授予后台定位权限（始终允许），锁屏骑行 GPS 测速与导航将保持稳定", "GPS")
            Toast.makeText(this, "已开启后台定位（始终允许）", Toast.LENGTH_SHORT).show()
        } else {
            val elapsedMs = SystemClock.elapsedRealtime() - backgroundLocationRequestStartedAtMs
            if (elapsedMs < 350L) {
                // Android 11+ / OEM ROMs may silently suppress repeat background-location prompts;
                // take the user directly to App Info so they can select "始终允许".
                openAppPermissionSettings(showHintToast = true)
            } else {
                runtime.appendLog("后台定位权限尚未设为「始终允许」，锁屏期间系统可能限制 GPS（可在设置中重新开启）", "GPS")
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT)
        )
        runtime = DashboardRuntime.get(this)

        setContent {
            NinebotDashTheme {
                val state by runtime.uiState.collectAsState()
                LaunchedEffect(state.isStreamingToNinebot, state.isPhoneDashboardActive) {
                    if (state.isStreamingToNinebot || state.isPhoneDashboardActive) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                }
                LaunchedEffect(state.isPhoneDashboardActive) {
                    val insetsController = WindowCompat.getInsetsController(window, window.decorView)
                    if (state.isPhoneDashboardActive) {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                            window.attributes = window.attributes.apply {
                                layoutInDisplayCutoutMode =
                                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                            }
                        }
                        insetsController.systemBarsBehavior =
                            WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                        insetsController.hide(WindowInsetsCompat.Type.systemBars())
                        requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
                    } else {
                        insetsController.show(WindowInsetsCompat.Type.systemBars())
                        requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
                    }
                }

                BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
                    CompositionLocalProvider(
                        LocalHostWindowSize provides DpSize(maxWidth, maxHeight)
                    ) {
                        MainScreen(
                            runtime = runtime,
                            onRequestP2pPermissions = { requestP2pPermissions() },
                            onRequestBlePermissions = { requestBlePermissions() },
                            onRequestLocationPermissions = { requestLocationAndNotificationPermissions() },
                            onRequestBackgroundLocation = { requestBackgroundLocationPermission() },
                            onCopyText = { label, text -> copyToClipboard(label, text) },
                            onOpenUrl = { url -> openUrl(url) },
                            onShareLogsFile = { shareDiagnosticLogFile() },
                            onOpenBatteryOptimization = { openBatterySettings() }
                        )

                        if (showBackgroundLocationRationale) {
                            AlertDialog(
                                onDismissRequest = { showBackgroundLocationRationale = false },
                                title = { Text("开启后台定位（始终允许）", fontWeight = FontWeight.Bold) },
                                text = {
                                    Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                                        Text(
                                            "锁屏装兜骑行时，安卓系统可能会暂停仅前台定位，导致仪表 GPS 车速或导航中断。\n\n" +
                                                "请在下个系统权限页将位置信息设为「始终允许」（若系统跳转到应用详情页，请进入「权限 → 位置信息」选择「始终允许」）。"
                                        )
                                    }
                                },
                                dismissButton = {
                                    TextButton(onClick = { showBackgroundLocationRationale = false }) {
                                        Text("暂不")
                                    }
                                },
                                confirmButton = {
                                    TextButton(onClick = { launchBackgroundLocationPermissionRequest() }) {
                                        Text("去设为始终允许")
                                    }
                                }
                            )
                        }
                    }
                }
            }
        }
    }

    override fun onStart() {
        super.onStart()
        runtime.setAppForeground(true)
    }

    override fun onResume() {
        super.onResume()
        runtime.refreshBatteryOptimizationState()
        runtime.refreshLocationPermissionState(upgradeRunningServiceIfNeeded = true)
    }

    override fun onStop() {
        super.onStop()
        runtime.setAppForeground(false)
    }

    private fun hasFineLocationPermission(): Boolean =
        ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED

    private fun hasRawBackgroundLocationPermission(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
            ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_BACKGROUND_LOCATION) ==
            PackageManager.PERMISSION_GRANTED

    private fun requestP2pPermissions() {
        val perms = buildList {
            addAll(NinebotP2pManager.requiredPermissions())
            addAll(TupoozWifiConnector.requiredPermissions())
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                add(Manifest.permission.POST_NOTIFICATIONS)
            }
        }.distinct().toTypedArray()
        permissionLauncher.launch(perms)
    }

    private fun requestBlePermissions() {
        permissionLauncher.launch(AndroidBleTransport.requiredPermissions())
    }

    private fun requestLocationAndNotificationPermissions() {
        val granted = LocationPermissionPolicy.foregroundPermissions(Build.VERSION.SDK_INT)
            .filter { perm ->
                ContextCompat.checkSelfPermission(this, perm) == PackageManager.PERMISSION_GRANTED
            }
            .toSet()
        val missing = LocationPermissionPolicy.missingForegroundPermissions(Build.VERSION.SDK_INT, granted)
        if (missing.isEmpty()) {
            runtime.refreshLocationPermissionState(upgradeRunningServiceIfNeeded = true)
            return
        }
        // Step 1 (Android 11+ compliant): strictly request foreground location + notifications only.
        permissionLauncher.launch(missing.toTypedArray())
    }

    private fun requestBackgroundLocationPermission() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            if (!hasFineLocationPermission()) {
                requestLocationAndNotificationPermissions()
            } else {
                Toast.makeText(this, "当前系统版本已支持后台定位", Toast.LENGTH_SHORT).show()
            }
            return
        }
        if (!hasFineLocationPermission()) {
            pendingExplicitBackgroundRequest = true
            requestLocationAndNotificationPermissions()
            return
        }
        if (hasRawBackgroundLocationPermission()) {
            Toast.makeText(this, "已授予「始终允许」，可在此复查系统权限", Toast.LENGTH_SHORT).show()
            openAppPermissionSettings(showHintToast = false)
            return
        }
        runtime.markBackgroundLocationPrompted()
        showBackgroundLocationRationale = true
    }

    private fun launchBackgroundLocationPermissionRequest() {
        showBackgroundLocationRationale = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            backgroundLocationRequestStartedAtMs = SystemClock.elapsedRealtime()
            // Step 2 (Android 11+ compliant): request ACCESS_BACKGROUND_LOCATION separately after fine location.
            backgroundLocationLauncher.launch(Manifest.permission.ACCESS_BACKGROUND_LOCATION)
        }
    }

    private fun openAppPermissionSettings(showHintToast: Boolean) {
        if (showHintToast) {
            Toast.makeText(this, "请在「权限 → 位置信息」中选择「始终允许」", Toast.LENGTH_LONG).show()
        }
        runCatching {
            startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.fromParts("package", packageName, null)
            })
        }
    }

    private fun copyToClipboard(label: String, text: String) {
        val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return
        cm.setPrimaryClip(ClipData.newPlainText(label, text))
        Toast.makeText(this, "已复制$label", Toast.LENGTH_SHORT).show()
    }

    private fun openUrl(url: String) {
        runCatching {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
        }.onFailure {
            Toast.makeText(this, "无法打开浏览器：$url", Toast.LENGTH_SHORT).show()
        }
    }

    private fun shareDiagnosticLogFile() {
        val file = runtime.exportDiagnosticFile() ?: run {
            Toast.makeText(this, "生成日志文件失败", Toast.LENGTH_SHORT).show()
            return
        }
        val uri = FileProvider.getUriForFile(this, "${packageName}.fileprovider", file)
        val shareIntent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_SUBJECT, "NinebotDash Android 诊断日志")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(shareIntent, "导出 NinebotDash 诊断日志 (.txt)"))
    }

    private fun isXiaomiFamilyDevice(): Boolean {
        val m = Build.MANUFACTURER.orEmpty()
        val b = Build.BRAND.orEmpty()
        return m.equals("Xiaomi", ignoreCase = true) ||
            b.equals("Xiaomi", ignoreCase = true) ||
            b.equals("Redmi", ignoreCase = true) ||
            b.equals("POCO", ignoreCase = true)
    }

    private fun openBatterySettings() {
        if (runtime.isIgnoringBatteryOptimizations()) {
            if (isXiaomiFamilyDevice()) {
                val miuiPowerIntent = Intent().apply {
                    component = ComponentName(
                        "com.miui.powerkeeper",
                        "com.miui.powerkeeper.ui.HiddenAppsConfigActivity"
                    )
                    putExtra("package_name", packageName)
                    putExtra("package_label", "NinebotDash")
                }
                if (runCatching { startActivity(miuiPowerIntent) }.isSuccess) {
                    Toast.makeText(this, "请将澎湃OS省电策略勾选为「无限制」", Toast.LENGTH_LONG).show()
                    return
                }
            }
            Toast.makeText(this, "已开启后台无限制，可在此复查系统省电与自启动策略", Toast.LENGTH_SHORT).show()
            runCatching {
                startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = Uri.fromParts("package", packageName, null)
                })
            }
            return
        }
        val directIntent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
            data = Uri.fromParts("package", packageName, null)
        }
        runCatching { startActivity(directIntent) }.onFailure {
            runCatching {
                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
            }.onFailure {
                Toast.makeText(this, "请在「省电策略 / 电池」中选择「无限制」", Toast.LENGTH_LONG).show()
                runCatching {
                    startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                        data = Uri.fromParts("package", packageName, null)
                    })
                }
            }
        }
    }
}
