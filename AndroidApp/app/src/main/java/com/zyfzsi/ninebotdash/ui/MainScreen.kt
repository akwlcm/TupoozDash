// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.ui

import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.BatteryChargingFull
import androidx.compose.material.icons.filled.Bluetooth
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Description
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.Fullscreen
import androidx.compose.material.icons.filled.Memory
import androidx.compose.material.icons.filled.Navigation
import androidx.compose.material.icons.filled.Palette
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.QrCodeScanner
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.RestartAlt
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.filled.SystemUpdate
import androidx.compose.material.icons.filled.VerifiedUser
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.filled.Wifi
import androidx.compose.material.icons.filled.WifiTethering
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.zyfzsi.ninebotdash.BuildConfig
import com.zyfzsi.ninebotdash.ble.AndroidBleTransport
import com.zyfzsi.ninebotdash.core.battery.BatterySourceKind
import com.zyfzsi.ninebotdash.core.ble.NinebotBLEConnectionState
import com.zyfzsi.ninebotdash.core.controller.ExternalControllerConnectionState
import com.zyfzsi.ninebotdash.core.navigation.NavigationStatus
import com.zyfzsi.ninebotdash.core.stream.NinebotDashboardModel
import com.zyfzsi.ninebotdash.core.telemetry.DashboardBrand
import com.zyfzsi.ninebotdash.core.hottheme.AnyThemeDescriptor
import com.zyfzsi.ninebotdash.core.hottheme.ThemeRegistryEntry
import com.zyfzsi.ninebotdash.core.hottheme.ThemeSelection
import com.zyfzsi.ninebotdash.core.telemetry.DashboardTheme
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySource
import com.zyfzsi.ninebotdash.core.telemetry.ThemeFavorites
import com.zyfzsi.ninebotdash.core.update.AppReleaseInfo
import com.zyfzsi.ninebotdash.core.update.AppUpdateChecker
import com.zyfzsi.ninebotdash.core.whatsnew.WhatsNewCatalog
import com.zyfzsi.ninebotdash.renderer.DashScreenProfile
import com.zyfzsi.ninebotdash.service.DashboardRuntime
import com.zyfzsi.ninebotdash.service.DashboardUiState
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import com.zyfzsi.ninebotdash.stream.LinkMode
import com.zyfzsi.ninebotdash.stream.NinebotP2pManager
import com.zyfzsi.ninebotdash.stream.P2pPeerItem
import com.zyfzsi.ninebotdash.stream.P2pState
import com.zyfzsi.ninebotdash.stream.TupoozP2pConnector
import com.zyfzsi.ninebotdash.stream.TupoozP2pPeer
import com.zyfzsi.ninebotdash.stream.TupoozQrParser
import com.zyfzsi.ninebotdash.stream.TupoozWifiConnector
import java.util.Locale

private enum class MainPrimaryTab(val label: String, val icon: ImageVector) {
    DASHBOARD("仪表", Icons.Default.Speed),
    THEMES("主题", Icons.Default.Palette)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MainScreen(
    runtime: DashboardRuntime,
    onRequestP2pPermissions: () -> Unit,
    onRequestBlePermissions: () -> Unit,
    onRequestLocationPermissions: () -> Unit,
    onRequestBackgroundLocation: () -> Unit,
    onCopyText: (String, String) -> Unit,
    onOpenUrl: (String) -> Unit,
    onShareLogsFile: () -> Unit,
    onOpenBatteryOptimization: () -> Unit
) {
    val context = LocalContext.current
    val state by runtime.uiState.collectAsState()

    val qrScanLauncher = rememberLauncherForActivityResult(ScanContract()) { result ->
        val contents = result.contents
        if (!contents.isNullOrBlank()) {
            val parsed = TupoozQrParser.parse(contents)
            val ssid = parsed?.ssid?.trim().orEmpty()
            if (ssid.isEmpty()) {
                Toast.makeText(context, "未识别到 Wi-Fi 名称，请扫描车机屏幕上的热点二维码", Toast.LENGTH_LONG).show()
            } else {
                runtime.setTupoozHotspotSsid(ssid)
                parsed?.password?.let(runtime::setTupoozHotspotPassword)
                parsed?.hidden?.let(runtime::setTupoozHotspotHidden)
                parsed?.band?.let(runtime::setTupoozHotspotBand)
                val detail = buildString {
                    append("已识别热点 $ssid")
                    if (parsed?.password != null) append("，密码已填入")
                    if (parsed?.hidden == true) append("，隐藏网络")
                }
                Toast.makeText(context, detail, Toast.LENGTH_LONG).show()
            }
        }
    }
    val launchQrScanner: () -> Unit = {
        qrScanLauncher.launch(
            ScanOptions()
                .setDesiredBarcodeFormats(ScanOptions.QR_CODE)
                .setPrompt("对准车机屏幕上的 WiFi 二维码")
                .setBeepEnabled(false)
                .setTorchEnabled(false)
                .setOrientationLocked(false)
                .setBarcodeImageEnabled(false)
        )
    }

    var primaryTab by rememberSaveable { mutableStateOf(MainPrimaryTab.DASHBOARD) }
    var showSettings by remember { mutableStateOf(false) }
    var showBleSettings by remember { mutableStateOf(false) }
    var openBlePairingDirectly by remember { mutableStateOf(false) }
    var showControllerSettings by remember { mutableStateOf(false) }
    var showBatterySettings by remember { mutableStateOf(false) }
    var showNavigationSheet by remember { mutableStateOf(false) }
    var showWallpaperEditor by remember { mutableStateOf(false) }
    var wallpaperEditorSelection by remember { mutableStateOf<ThemeSelection>(ThemeSelection.Builtin(DashboardTheme.CYBER_SPORT)) }
    var wallpaperEditorProfile by remember { mutableStateOf<DashScreenProfile?>(null) }
    var wallpaperEditorAllowSwitch by remember { mutableStateOf(false) }
    var showP2pScanner by remember { mutableStateOf(false) }
    var showTupoozHotspotDialog by remember { mutableStateOf(false) }
    var showTupoozP2pScanner by remember { mutableStateOf(false) }
    var showLogs by remember { mutableStateOf(false) }
    var confirmResetTrip by remember { mutableStateOf(false) }
    val isZeeho = state.dashboardModel.brand == DashboardBrand.ZEEHO

    BackHandler(enabled = primaryTab == MainPrimaryTab.THEMES) {
        primaryTab = MainPrimaryTab.DASHBOARD
    }

    LaunchedEffect(isZeeho) {
        if (isZeeho) {
            showBleSettings = false
            openBlePairingDirectly = false
        }
    }

    val onToggleStream: () -> Unit = toggle@{
        if (!state.isStreamingToNinebot && !state.isAutoConnectingP2p) {
            onRequestLocationPermissions()
            if (state.dashboardModel.brand == DashboardBrand.NINEBOT &&
                state.linkMode == LinkMode.WIFI_DIRECT_P2P &&
                !state.p2pState.isGroupFormed &&
                state.p2pState.savedDashboard != null &&
                !NinebotP2pManager.hasPermissions(context)
            ) {
                onRequestP2pPermissions()
                return@toggle
            }
        }
        runtime.toggleNinebotStreaming()
    }

    val onOpenNavigation: () -> Unit = {
        onRequestLocationPermissions()
        runtime.clearNavigationMessages()
        showNavigationSheet = true
    }

    val onOpenPhoneFullScreen: () -> Unit = {
        if (!state.isDemoMode && !state.hasFineLocationPermission) {
            onRequestLocationPermissions()
        }
        runtime.setPhoneDashboardActive(true)
    }

    Scaffold(
        containerColor = DashColors.BgObsidian,
        topBar = {
            MainPrimaryTopBar(
                selectedTab = primaryTab,
                onSelectTab = { primaryTab = it },
                onOpenSettings = { showSettings = true }
            )
        },
        bottomBar = {
            if (primaryTab == MainPrimaryTab.DASHBOARD) {
                StreamActionBar(state = state, onToggleStream = onToggleStream)
            }
        }
    ) { padding ->
        if (primaryTab == MainPrimaryTab.THEMES) {
            ThemeGalleryPage(
                runtime = runtime,
                activeSelection = state.activeThemeSelection,
                allDescriptors = state.allThemeDescriptors,
                favoriteThemeIds = state.favoriteThemeIds,
                availableHotThemeUpdates = state.availableHotThemeUpdates,
                hotThemeChangeCounter = state.hotThemeChangeCounter,
                currentDashboardModel = state.dashboardModel,
                wallpaperStore = runtime.wallpaperStore,
                wallpaperThemeIdsWithImage = state.wallpaperThemeIdsWithImage,
                wallpaperConfigsById = state.wallpaperConfigsById,
                wallpaperChangeCounter = state.wallpaperChangeCounter,
                isActiveTab = true,
                onApplySelection = { runtime.selectThemeSelection(it) },
                onToggleFavoriteId = { runtime.toggleFavoriteThemeId(it) },
                onEditWallpaper = { selection, profile ->
                    wallpaperEditorSelection = selection
                    wallpaperEditorProfile = profile
                    wallpaperEditorAllowSwitch = false
                    showWallpaperEditor = true
                },
                onOpenUrl = onOpenUrl,
                modifier = Modifier
                    .fillMaxSize()
                    .padding(padding)
            )
        } else {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(padding)
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = 16.dp, vertical = 4.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                val latestUpdate = state.updateCheck.latestRelease
                if (state.updateCheck.isUpdateAvailable && !state.updateCheck.bannerDismissed && latestUpdate != null) {
                    UpdateNotificationBanner(
                        release = latestUpdate,
                        onOpenReleasePage = {
                            onOpenUrl(AppUpdateChecker.sanitizedReleaseUrl(latestUpdate.releaseUrl))
                        },
                        onDismiss = { runtime.dismissUpdateBanner() }
                    )
                }
                if (state.availableHotThemeUpdates.isNotEmpty() && !state.hotThemeUpdateBannerDismissed) {
                    HotThemeUpdateNotificationBanner(
                        updates = state.availableHotThemeUpdates,
                        isUpdating = state.isUpdatingHotThemes,
                        onUpdateAll = { runtime.triggerUpdateAllHotThemes() },
                        onOpenThemes = { primaryTab = MainPrimaryTab.THEMES },
                        onDismiss = { runtime.dismissHotThemeUpdateBanner() }
                    )
                }

                HeroCard(
                    runtime = runtime,
                    state = state,
                    onOpenThemesTab = { primaryTab = MainPrimaryTab.THEMES },
                    onOpenPhoneFullScreen = onOpenPhoneFullScreen
                )

                StreamAlerts(
                    state = state,
                    onRetryPortRebind = { runtime.retryExclusivePortRebind() },
                    onSwitchSuggestedModel = { runtime.setDashboardModel(it) }
                )

                val favDescriptors = remember(state.allThemeDescriptors, state.favoriteThemeIds) {
                    state.allThemeDescriptors.filter { it.id in state.favoriteThemeIds }
                }
                if (favDescriptors.isNotEmpty()) {
                    FavoriteThemeQuickStrip(
                        selectedId = state.activeThemeDescriptor.id,
                        favorites = favDescriptors,
                        onSelect = { runtime.selectThemeSelection(it.selection) },
                        onOpenGallery = { primaryTab = MainPrimaryTab.THEMES }
                    )
                }

            SectionHeader("仪表连接方式")
            DashboardLinkCard(
                state = state,
                onSelectLinkMode = { runtime.setLinkMode(it) },
                onOpenP2pScanner = {
                    if (!NinebotP2pManager.hasPermissions(context)) {
                        onRequestP2pPermissions()
                    }
                    showP2pScanner = true
                },
                onReconnectLastP2p = {
                    if (!NinebotP2pManager.hasPermissions(context)) {
                        onRequestP2pPermissions()
                    } else {
                        runtime.reconnectLastP2p()
                    }
                },
                onDisconnectP2p = { runtime.disconnectP2pGroup() },
                onTrustCurrentP2p = { runtime.trustCurrentP2pGroup() },
                onConnectTupoozHotspot = {
                    if (!TupoozP2pConnector.hasPermissions(context)) {
                        onRequestP2pPermissions()
                    } else if (runtime.hasSavedTupoozP2pPeer()) {
                        runtime.connectTupoozHotspot()
                    } else {
                        showTupoozP2pScanner = true
                    }
                },
                onOpenTupoozP2pScanner = { showTupoozP2pScanner = true },
                onDisconnectTupoozHotspot = { runtime.disconnectTupoozHotspot() },
                onEditTupoozHotspot = { showTupoozHotspotDialog = true },
                onScanTupoozQr = launchQrScanner,
                onTupoozAutoCastChange = { runtime.setTupoozAutoCastEnabled(it) }
            )

            LiveTelemetrySection(state = state)

            SectionHeader("车辆与导航")
            GroupCard {
                NavigationRow(
                    state = state,
                    onOpenNavigation = onOpenNavigation,
                    onSwitchToNavTheme = { runtime.selectTheme(DashboardTheme.NAV_HUD) },
                    onStopNavigation = { runtime.stopNavigation() }
                )
                if (!isZeeho) {
                    RowDivider()
                    val openFirstTimePairingOrSettings: () -> Unit = {
                        val needsSetup = !state.hasValidBleCredentials && !state.isBleActive
                        if (needsSetup) {
                            if (!AndroidBleTransport.hasPermissions(context)) {
                                onRequestBlePermissions()
                                openBlePairingDirectly = false
                            } else {
                                openBlePairingDirectly = true
                            }
                        } else {
                            openBlePairingDirectly = false
                        }
                        showBleSettings = true
                    }
                    BleRow(
                        state = state,
                        onToggleBle = {
                            if (state.hasValidBleCredentials || state.isBleActive) {
                                if (!AndroidBleTransport.hasPermissions(context)) {
                                    onRequestBlePermissions()
                                    return@BleRow
                                }
                                runtime.toggleBleConnection()
                            } else {
                                openFirstTimePairingOrSettings()
                            }
                        },
                        onOpenSettings = openFirstTimePairingOrSettings
                    )
                }
                if (state.externalControllerConfig.enabled) {
                    RowDivider()
                    ExternalControllerRow(
                        state = state,
                        onToggleController = {
                            if (!AndroidBleTransport.hasPermissions(context)) {
                                onRequestBlePermissions()
                                return@ExternalControllerRow
                            }
                            if (state.externalControllerConfig.isDeviceConfigured || state.isControllerActive) {
                                runtime.toggleExternalControllerConnection()
                            } else {
                                showControllerSettings = true
                            }
                        },
                        onOpenSettings = { showControllerSettings = true }
                    )
                }
                RowDivider()
                BatteryRow(state = state, onOpen = { showBatterySettings = true })
            }

            SectionHeader("工具")
            GroupCard {
                SwitchRow(
                    title = "模拟骑行（驱动投屏）",
                    subtitle = if (state.isDemoMode) {
                        "正在用模拟数据驱动实车投屏，上车前请关闭"
                    } else {
                        "无车桌面测试投屏时开启；挑表盘可在顶部「主题」页试看"
                    },
                    icon = Icons.Default.Speed,
                    iconTint = DashColors.Purple,
                    accent = DashColors.Purple,
                    checked = state.isDemoMode,
                    onCheckedChange = { enabled ->
                        if (!enabled) onRequestLocationPermissions()
                        runtime.setDemoMode(enabled)
                    }
                )
                if (state.isDemoMode) {
                    RowDivider()
                    SwitchRow(
                        title = "氮气加速穿梭特效",
                        subtitle = "加速波段自动演示全屏紫色流光穿梭与双侧爆闪灯带",
                        icon = Icons.Default.Bolt,
                        iconTint = DashColors.Purple,
                        accent = DashColors.Purple,
                        checked = state.nitroEnabled,
                        onCheckedChange = { runtime.setNitroEnabled(it) }
                    )
                }
                RowDivider()
                ListRow(
                    title = "里程清零",
                    subtitle = "重置本次骑行里程与统计",
                    icon = Icons.Default.RestartAlt,
                    iconTint = DashColors.Amber,
                    onClick = { confirmResetTrip = true }
                )
                RowDivider()
                LogsRows(
                    logs = state.logs,
                    redactLogs = state.redactDiagnosticLogs,
                    expanded = showLogs,
                    onToggleExpand = { showLogs = !showLogs },
                    onToggleRedact = { runtime.setRedactDiagnosticLogs(it) },
                    onExportFile = onShareLogsFile,
                    onCopyAll = { onCopyText("完整诊断日志", runtime.exportDiagnosticText()) },
                    onClear = { runtime.clearLogs() }
                )
            }

            Text(
                "TupoozDash v${BuildConfig.VERSION_NAME}　基于 NinebotDash 二次开发 · 非官方版本",
                color = DashColors.TextTertiary,
                fontSize = 11.5.sp,
                textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth().padding(top = 8.dp, bottom = 12.dp)
            )
            }
        }
    }

    if (state.isPhoneDashboardActive) {
        PhoneFullScreenDashboard(
            runtime = runtime,
            state = state,
            navigationSheetOpen = showNavigationSheet,
            onOpenNavigation = onOpenNavigation,
            onExit = { runtime.setPhoneDashboardActive(false) }
        )
    }

    if (confirmResetTrip) {
        AlertDialog(
            onDismissRequest = { confirmResetTrip = false },
            containerColor = DashColors.CardSurfaceHigh,
            title = { Text("清零本次里程？", fontWeight = FontWeight.SemiBold) },
            text = {
                Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                    Text("将重置本次骑行的里程、用时等统计数据，此操作无法撤销。")
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    runtime.resetTrip()
                    confirmResetTrip = false
                }) { Text("清零", color = DashColors.Amber, fontWeight = FontWeight.SemiBold) }
            },
            dismissButton = {
                TextButton(onClick = { confirmResetTrip = false }) { Text("取消", color = DashColors.TextSecondary) }
            }
        )
    }

    // Existing unrelated P2P group confirmation dialog (inspired by ninebot_pro)
    val conflict = state.p2pState.pendingGroupConflict
    if (conflict != null) {
        AlertDialog(
            onDismissRequest = { runtime.dismissP2pConflict() },
            title = { Text("检测到已有其他设备直连", fontWeight = FontWeight.Bold) },
            text = {
                Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
                    Text(
                        "当前手机正连接到「${conflict.existingOwnerName}」。\n\n" +
                            "是否断开旧连接并切换到九号仪表「${conflict.targetPeer.deviceName}」？"
                    )
                }
            },
            confirmButton = {
                Button(onClick = { runtime.connectP2pPeer(conflict.targetPeer, forceReplaceGroup = true) }) {
                    Text("切换连接仪表")
                }
            },
            dismissButton = {
                TextButton(onClick = { runtime.dismissP2pConflict() }) {
                    Text("保留现有连接")
                }
            }
        )
    }

    if (showP2pScanner) {
        P2pScannerSheet(
            p2pState = state.p2pState,
            onDismiss = {
                runtime.stopP2pDiscovery()
                showP2pScanner = false
            },
            onStartScan = {
                if (!NinebotP2pManager.hasPermissions(context)) {
                    onRequestP2pPermissions()
                } else {
                    runtime.startP2pDiscovery()
                }
            },
            onToggleShowAll = { runtime.setP2pShowAll(it) },
            onSelectPeer = { peer ->
                runtime.connectP2pPeer(peer)
                showP2pScanner = false
            }
        )
    }

    if (showTupoozP2pScanner) {
        val tp = state.tupoozP2pState
        P2pScannerSheet(
            p2pState = P2pState(
                wifiP2pEnabled = tp.wifiP2pEnabled,
                isDiscovering = tp.isDiscovering,
                isConnecting = tp.isConnecting,
                isGroupFormed = tp.isConnected,
                isGroupOwner = tp.isGroupOwner,
                isVerifiedNinebotGo = tp.isConnected,
                groupOwnerAddress = tp.groupOwnerAddress,
                interfaceName = tp.interfaceName,
                connectedDeviceName = tp.connectedDeviceName,
                connectedDeviceMac = tp.connectedDeviceMac,
                showAllDevices = tp.showAllDevices,
                allPeers = tp.allPeers.map {
                    P2pPeerItem(
                        deviceName = it.deviceName,
                        deviceAddress = it.deviceAddress,
                        status = it.status,
                        looksLikeNinebot = it.looksLikeTupooz,
                        matchedVehicleBleMac = false
                    )
                },
                statusText = tp.statusText
            ),
            title = "扫描突破者车机",
            hint = "请在车机上打开「WIFI视频」界面，再点选下方扫描到的车机进行 Wi-Fi Direct 直连；连上后会自动向 192.168.10.1:4334 投屏。",
            matchedLabel = "突破者",
            emptyHint = "正在搜索突破者车机…",
            onDismiss = {
                runtime.stopTupoozP2pDiscovery()
                showTupoozP2pScanner = false
            },
            onStartScan = { runtime.startTupoozP2pDiscovery() },
            onToggleShowAll = { runtime.setTupoozP2pShowAll(it) },
            onSelectPeer = { peer ->
                runtime.connectTupoozP2pPeer(
                    TupoozP2pPeer(
                        deviceName = peer.deviceName,
                        deviceAddress = peer.deviceAddress,
                        status = peer.status,
                        looksLikeTupooz = peer.looksLikeNinebot
                    )
                )
                showTupoozP2pScanner = false
            }
        )
    }

    if (showTupoozHotspotDialog) {
        TupoozHotspotDialog(
            state = state,
            onDismiss = { showTupoozHotspotDialog = false },
            onSsidChange = runtime::setTupoozHotspotSsid,
            onPasswordChange = runtime::setTupoozHotspotPassword,
            onHiddenChange = runtime::setTupoozHotspotHidden,
            onBandChange = runtime::setTupoozHotspotBand,
            onScanQr = launchQrScanner
        )
    }

    if (showSettings) {
        SettingsSheet(
            state = state,
            onDismiss = { showSettings = false },
            onOpenBleSettings = {
                showSettings = false
                openBlePairingDirectly = false
                showBleSettings = true
            },
            onOpenControllerSettings = {
                showSettings = false
                showControllerSettings = true
            },
            onOpenBatterySettings = {
                showSettings = false
                showBatterySettings = true
            },
            onOpenNavigationSettings = {
                showSettings = false
                onRequestLocationPermissions()
                runtime.clearNavigationMessages()
                showNavigationSheet = true
            },
            onOpenWallpaperSettings = {
                showSettings = false
                wallpaperEditorSelection = state.activeThemeSelection
                wallpaperEditorProfile = null
                wallpaperEditorAllowSwitch = true
                showWallpaperEditor = true
            },
            onManualTargetIpChange = { runtime.setManualTargetIp(it) },
            onDashboardModelChange = { runtime.setDashboardModel(it) },
            onTargetFpsChange = { runtime.setTargetFps(it) },
            onKeepAliveChange = { runtime.setKeepAliveEnabled(it) },
            onPowerSavingChange = { runtime.setPowerSavingEnabled(it) },
            onAntiPreemptChange = { runtime.setAntiPreemptKeepalive(it) },
            onAutoCastOnP2pChange = { runtime.setAutoConnectAndCastOnP2p(it) },
            onImuFusionChange = { runtime.setImuFusionEnabled(it) },
            onGpsLagChange = { runtime.setGpsLagCompensation(it) },
            onMaxScaleChange = { runtime.setMaxScaleKmh(it) },
            onPreferBleChange = { runtime.setPreferBleTelemetry(it) },
            onKeepoutGuidesChange = { runtime.setDrawKeepoutGuides(it) },
            onWeatherAlertChange = { runtime.setWeatherAlertEnabled(it) },
            onNitroEnabledChange = { runtime.setNitroEnabled(it) },
            onNitroModeChange = { runtime.setNitroMode(it) },
            onNitroSensitivityChange = { runtime.setNitroSensitivity(it) },
            onNitroCooldownChange = { runtime.setNitroAlgorithmCooldownEnabled(it) },
            onNitroColorChange = { runtime.setNitroColorPreset(it) },
            onNitroStrobeDelayChange = { runtime.setNitroStrobeDelaySec(it) },
            onToggleHttpPreview = { runtime.setPreviewServerEnabled(it) },
            onCopyHttpPreviewUrl = { onCopyText("预览地址", state.httpPreviewUrl) },
            onOpenHttpPreviewLocal = { onOpenUrl("http://127.0.0.1:${state.activeHttpPort}") },
            onHttpPortChange = { runtime.setHttpPort(it) },
            onRestartHttp = { runtime.startPreviewServer() },
            onRequestBackgroundLocation = onRequestBackgroundLocation,
            onOpenBatteryOptimization = onOpenBatteryOptimization,
            onCheckForUpdates = { runtime.checkForUpdates(manual = true) },
            onOpenReleasesPage = {
                onOpenUrl(AppUpdateChecker.sanitizedReleaseUrl(state.updateCheck.latestRelease?.releaseUrl))
            },
            onShowWhatsNew = {
                showSettings = false
                runtime.reopenWhatsNew()
            },
            onShowWelcomeNotice = {
                showSettings = false
                runtime.reopenWelcomeNotice()
            }
        )
    }

    if (state.showWelcomeNotice) {
        WelcomeNoticeDialog(
            onConfirm = { runtime.dismissWelcomeNotice() }
        )
    } else if (state.showWhatsNew) {
        WhatsNewDialog(
            release = WhatsNewCatalog.current,
            selectedTheme = state.selectedTheme,
            onSelectTheme = { theme ->
                runtime.selectTheme(theme)
                runtime.dismissWhatsNew()
            },
            onOpenUrl = onOpenUrl,
            onDismiss = { runtime.dismissWhatsNew() }
        )
    }

    if (showNavigationSheet) {
        NavigationSheet(
            state = state,
            onDismiss = { showNavigationSheet = false },
            onSaveAndValidateKey = { key, done -> runtime.saveAndValidateAmapKey(key, done) },
            onClearKey = { runtime.clearAmapKey() },
            onTravelModeChange = { runtime.setNavTravelMode(it) },
            onMotorcycleAvoidHighwayChange = { runtime.setNavMotorcycleAvoidHighway(it) },
            onSimpleModeChange = { runtime.setNavSimpleModeEnabled(it) },
            onDarkMapBackdropChange = { runtime.setNavDarkMapBackdropEnabled(it) },
            onNorthUpChange = { runtime.setNavNorthUpEnabled(it) },
            onDemoNavigationChange = { runtime.setDemoNavigationEnabled(it) },
            onSearchSuggestions = { runtime.searchNavigationSuggestions(it) },
            onSearchPlaces = { runtime.searchNavigationPlaces(it) },
            onClearSearch = { clearResults -> runtime.cancelNavigationSearch(clearResults) },
            onPreviewRoutes = { poi ->
                onRequestLocationPermissions()
                runtime.previewNavigationRoutes(poi)
            },
            onSelectCandidateRoute = { idx -> runtime.selectCandidateRoute(idx) },
            onClearCandidateRoutes = { runtime.clearNavigationCandidates() },
            onConfirmCandidateRoute = {
                onRequestLocationPermissions()
                runtime.confirmCandidateRouteSelection(autoSwitchTheme = true)
            },
            onStartNavigation = { poi, autoSwitch ->
                onRequestLocationPermissions()
                runtime.startNavigation(poi, autoSwitch)
            },
            onStopNavigation = { runtime.stopNavigation() },
            onClearRecentDestinations = { runtime.clearRecentNavDestinations() },
            onVoiceEnabledChange = { runtime.setNavVoiceEnabled(it) },
            onVoiceVolumeChange = { runtime.setNavVoiceVolume(it) },
            onVoiceRateChange = { runtime.setNavVoiceRate(it) },
            onVoiceDensityChange = { runtime.setNavVoiceDensity(it) },
            onPlayVoiceSample = { runtime.playNavVoiceSample() },
            onSwitchToNavTheme = { runtime.selectTheme(DashboardTheme.NAV_HUD) },
            onOpenAmapConsole = { onOpenUrl("https://console.amap.com/dev/key/app") }
        )
    }

    if (showBleSettings && !isZeeho) {
        BleSettingsSheet(
            state = state,
            openPairingScannerInitially = openBlePairingDirectly,
            onDismiss = {
                runtime.stopBleScan()
                runtime.cancelBlePairing()
                runtime.setBleGearDiagnosticProbeActive(false)
                openBlePairingDirectly = false
                showBleSettings = false
            },
            onToggleBle = {
                if (!AndroidBleTransport.hasPermissions(context)) {
                    onRequestBlePermissions()
                } else {
                    runtime.toggleBleConnection()
                }
            },
            onStartOneClickPair = { device ->
                if (!AndroidBleTransport.hasPermissions(context)) {
                    onRequestBlePermissions()
                } else {
                    runtime.startOneClickBlePairing(device)
                }
            },
            onRePairSavedVehicle = {
                if (!AndroidBleTransport.hasPermissions(context)) {
                    onRequestBlePermissions()
                } else {
                    runtime.rePairSavedBleVehicle()
                }
            },
            onCancelPairing = { runtime.cancelBlePairing() },
            onPreferBleChange = { runtime.setPreferBleTelemetry(it) },
            onBleProjectionTriggerChange = { runtime.setBleProjectionTriggerEnabled(it) },
            onBleProjectionModeChange = { runtime.setBleProjectionMode(it) },
            onBleTFTNaviThemeModeChange = { runtime.setBleTFTNaviThemeMode(it) },
            onManualTftNaviThemeSync = { runtime.triggerTFTNaviThemeSyncNow() },
            onManualTftStart = { runtime.triggerTFTProjectionStartNow() },
            onManualTftStop = { runtime.triggerTFTProjectionStopNow() },
            onSaveCredentials = { runtime.saveBleCredentials(it) },
            onClearCredentials = { runtime.clearBleCredentials() },
            onClearPairedCredentials = { runtime.clearPairedBleCredentials() },
            onUpdateProfile = { runtime.updateVehicleProfile(it) },
            onStartScan = {
                if (!AndroidBleTransport.hasPermissions(context)) {
                    onRequestBlePermissions()
                } else {
                    runtime.startBleScan()
                }
            },
            onStopScan = { runtime.stopBleScan() },
            onGearDiagnosticProbeChange = { runtime.setBleGearDiagnosticProbeActive(it) }
        )
    }

    if (showWallpaperEditor) {
        CustomWallpaperEditorSheet(
            runtime = runtime,
            initialSelection = wallpaperEditorSelection,
            initialScreenProfile = wallpaperEditorProfile,
            allowThemeSwitching = wallpaperEditorAllowSwitch,
            onDismiss = { showWallpaperEditor = false }
        )
    }

    if (showControllerSettings) {
        ExternalControllerSettingsSheet(
            state = state,
            onDismiss = {
                runtime.stopExternalControllerScan()
                showControllerSettings = false
            },
            onUpdateConfig = { runtime.updateExternalControllerConfig(it) },
            onSelectDevice = { runtime.selectExternalControllerDevice(it) },
            onToggleConnection = {
                if (!AndroidBleTransport.hasPermissions(context)) {
                    onRequestBlePermissions()
                } else {
                    runtime.toggleExternalControllerConnection()
                }
            },
            onDisconnect = { runtime.disconnectExternalController() },
            onRequestReSyncParams = { runtime.requestReSyncControllerParams() },
            onStartScan = {
                if (!AndroidBleTransport.hasPermissions(context)) {
                    onRequestBlePermissions()
                } else {
                    runtime.startExternalControllerScan()
                }
            },
            onStopScan = { runtime.stopExternalControllerScan() }
        )
    }

    if (showBatterySettings) {
        BatterySettingsSheet(
            state = state,
            onDismiss = { showBatterySettings = false },
            onUpdateSettings = { cfg, reset ->
                if (cfg.xiaohaEnabled && !AndroidBleTransport.hasPermissions(context)) {
                    onRequestBlePermissions()
                }
                runtime.updateBatterySettings(cfg, reset)
            },
            onBindXiaoha = { runtime.bindXiaohaBattery(it) },
            onUnbindXiaoha = { runtime.unbindXiaohaBattery() },
            onTriggerXiaohaScanNow = {
                if (!AndroidBleTransport.hasPermissions(context)) {
                    onRequestBlePermissions()
                } else {
                    runtime.triggerXiaohaScanNow()
                }
            },
            onStartScan = {
                if (!AndroidBleTransport.hasPermissions(context)) {
                    onRequestBlePermissions()
                } else {
                    runtime.startBleScan()
                }
            },
            onStopScan = { runtime.stopBleScan() },
            onUpdateBmsConfig = { bmsCfg ->
                if (bmsCfg.enabled && !AndroidBleTransport.hasPermissions(context)) {
                    onRequestBlePermissions()
                }
                runtime.updateBmsConfig(bmsCfg)
            },
            onSelectBmsDevice = { runtime.selectBmsDevice(it) },
            onToggleBmsConnection = {
                if (!state.isBmsActive && !AndroidBleTransport.hasPermissions(context)) {
                    onRequestBlePermissions()
                } else {
                    runtime.toggleBmsConnection()
                }
            },
            onDisconnectBms = { runtime.disconnectBms() },
            onStartBmsScan = {
                if (!AndroidBleTransport.hasPermissions(context)) {
                    onRequestBlePermissions()
                } else {
                    runtime.startBmsScan()
                }
            },
            onStopBmsScan = { runtime.stopBmsScan() }
        )
    }
}

/* -------------------------------------------------------------------------- */
/*  Hero: live preview + streaming status                                      */
/* -------------------------------------------------------------------------- */

private data class StreamStatusUi(val color: Color, val title: String, val detail: String)

private fun streamStatusOf(state: DashboardUiState): StreamStatusUi {
    val isZeeho = state.dashboardModel.brand == com.zyfzsi.ninebotdash.core.telemetry.DashboardBrand.ZEEHO
    val targetLabel = if (state.isStreamingToNinebot && state.streamStats.targetIP.isNotBlank()) {
        state.streamStats.targetIP
    } else if (state.linkMode == LinkMode.WIFI_DIRECT_P2P && state.p2pState.isGroupFormed) {
        state.p2pState.connectedDeviceName ?: "未连接仪表"
    } else if (isZeeho) {
        state.manualTargetIp.ifBlank { "自动查找" }
    } else if (state.linkMode == LinkMode.WIFI_DIRECT_P2P) {
        state.p2pState.connectedDeviceName ?: "未连接仪表"
    } else {
        state.manualTargetIp
    }
    return when {
        state.isStreamingToNinebot -> {
            val s = state.streamStats
            val color = when {
                s.unsupportedDashboardDetected -> DashColors.Red
                s.portConflictDetected -> DashColors.Amber
                s.isConnected -> DashColors.Green
                else -> DashColors.Amber
            }
            StreamStatusUi(color, s.statusText, "目标仪表：$targetLabel")
        }
        state.isAutoConnectingP2p -> StreamStatusUi(DashColors.Amber, "正在连接仪表…", state.p2pState.statusText)
        else -> StreamStatusUi(
            DashColors.TextTertiary,
            "未投屏",
            when {
                isZeeho -> "连上极核仪表 Wi-Fi 并开启仪表投屏后，直接点击下方按钮即可（支持自动查找 IP）"
                state.hasValidBleCredentials && state.bleState !is NinebotBLEConnectionState.KeyInvalid ->
                    "已配置蓝牙凭证，开始投屏时会自动连接车辆"
                else -> "先完成首页「九号车辆蓝牙」配对，点下方按钮即可自动直连开屏；若连不上请检查或主动连接仪表 Wi-Fi"
            }
        )
    }
}

@Composable
private fun MainPrimaryTopBar(
    selectedTab: MainPrimaryTab,
    onSelectTab: (MainPrimaryTab) -> Unit,
    onOpenSettings: () -> Unit
) {
    val haptic = LocalHapticFeedback.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .background(DashColors.BgObsidian)
            .statusBarsPadding()
            .padding(horizontal = 16.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Surface(
            modifier = Modifier
                .weight(1f)
                .height(44.dp),
            color = DashColors.CardSurface,
            shape = DashShapes.Inner,
            border = BorderStroke(1.dp, DashColors.CardBorder)
        ) {
            Row(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(4.dp),
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                MainPrimaryTab.entries.forEach { tab ->
                    val isSelected = tab == selectedTab
                    val pillShape = RoundedCornerShape(10.5.dp)
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .clip(pillShape)
                            .background(if (isSelected) DashColors.CyanMuted else Color.Transparent)
                            .then(
                                if (isSelected) {
                                    Modifier.border(1.1.dp, DashColors.Cyan.copy(alpha = 0.52f), pillShape)
                                } else {
                                    Modifier
                                }
                            )
                            .clickable {
                                if (!isSelected) {
                                    haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                    onSelectTab(tab)
                                }
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            Icon(
                                tab.icon,
                                contentDescription = null,
                                tint = if (isSelected) DashColors.Cyan else DashColors.TextSecondary,
                                modifier = Modifier.size(17.dp)
                            )
                            Text(
                                tab.label,
                                color = if (isSelected) DashColors.Cyan else DashColors.TextSecondary,
                                fontWeight = if (isSelected) FontWeight.Bold else FontWeight.SemiBold,
                                fontSize = 15.5.sp
                            )
                        }
                    }
                }
            }
        }

        Surface(
            modifier = Modifier
                .size(44.dp)
                .clip(DashShapes.Inner)
                .clickable(onClick = onOpenSettings),
            color = DashColors.CardSurface,
            shape = DashShapes.Inner,
            border = BorderStroke(1.dp, DashColors.CardBorder)
        ) {
            Box(contentAlignment = Alignment.Center, modifier = Modifier.fillMaxSize()) {
                Icon(
                    Icons.Default.Settings,
                    contentDescription = "设置",
                    tint = DashColors.TextPrimary,
                    modifier = Modifier.size(20.dp)
                )
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun HeroCard(
    runtime: DashboardRuntime,
    state: DashboardUiState,
    onOpenThemesTab: () -> Unit,
    onOpenPhoneFullScreen: () -> Unit
) {
    // Only this composable subscribes to the live previewBitmap flow!
    val bmp by runtime.previewBitmap.collectAsState()
    val previewRatio = state.dashboardModel.width.toFloat() / state.dashboardModel.height.toFloat().coerceAtLeast(1f)
    val (sourceLabel, sourceColor) = when {
        state.isDemoMode -> "模拟骑行" to DashColors.Purple
        state.activeTelemetrySource == TelemetrySource.EXTERNAL_CONTROLLER && state.controllerState.isConnected ->
            state.externalControllerConfig.kind.shortBadge to DashColors.Cyan
        state.activeTelemetrySource == TelemetrySource.VEHICLE_BLE && state.bleState.isConnected -> "车辆蓝牙" to DashColors.Cyan
        else -> "手机定位" to DashColors.Green
    }
    val status = streamStatusOf(state)

    // Cap the preview height on wide / short windows so the theme strip below stays visible (Issue #20).
    val maxPreviewHeight = (LocalConfiguration.current.screenHeightDp * 0.36f).dp

    Surface(
        color = DashColors.CardSurface,
        shape = DashShapes.Card,
        border = BorderStroke(1.dp, DashColors.CardBorder)
    ) {
        Column(modifier = Modifier.fillMaxWidth().padding(10.dp)) {
            Box(
                modifier = Modifier
                    .align(Alignment.CenterHorizontally)
                    .heightIn(max = maxPreviewHeight)
                    .aspectRatio(previewRatio)
                    .clip(DashShapes.Inner)
                    .background(Color.Black)
                    .clickable(onClick = onOpenPhoneFullScreen),
                contentAlignment = Alignment.Center
            ) {
                val current = bmp
                if (current != null) {
                    Image(
                        bitmap = current.asImageBitmap(),
                        contentDescription = "仪表实时预览",
                        contentScale = ContentScale.Fit,
                        modifier = Modifier.fillMaxSize()
                    )
                } else {
                    CircularProgressIndicator(color = DashColors.Cyan, strokeWidth = 2.dp, modifier = Modifier.size(26.dp))
                }
                Row(
                    modifier = Modifier.align(Alignment.TopStart).padding(8.dp),
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    if (state.isStreamingToNinebot) {
                        OverlayBadge(text = "投屏中", dotColor = status.color)
                    }
                    OverlayBadge(text = state.dashboardModel.shortBadge)
                }
                OverlayBadge(
                    text = sourceLabel,
                    dotColor = sourceColor,
                    modifier = Modifier.align(Alignment.TopEnd).padding(8.dp)
                )
                Row(
                    modifier = Modifier
                        .align(Alignment.BottomEnd)
                        .padding(8.dp)
                        .clip(DashShapes.Pill)
                        .background(Color.Black.copy(alpha = 0.62f))
                        .border(0.8.dp, Color.White.copy(alpha = 0.20f), DashShapes.Pill)
                        .clickable(onClick = onOpenPhoneFullScreen)
                        .padding(horizontal = 9.dp, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    Icon(
                        Icons.Default.Fullscreen,
                        contentDescription = "进入手机全屏仪表",
                        tint = Color.White.copy(alpha = 0.95f),
                        modifier = Modifier.size(14.dp)
                    )
                    Text(
                        "全屏仪表",
                        color = Color.White.copy(alpha = 0.95f),
                        fontSize = 11.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }
            }

            Row(
                modifier = Modifier.fillMaxWidth().padding(start = 6.dp, end = 6.dp, top = 12.dp, bottom = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                StatusDot(status.color, size = 9.dp)
                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(
                        status.title,
                        color = DashColors.TextPrimary,
                        fontWeight = FontWeight.SemiBold,
                        fontSize = 16.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                    Text(status.detail, color = DashColors.TextSecondary, fontSize = 12.5.sp, lineHeight = 17.sp, maxLines = 2)
                }
                Row(
                    modifier = Modifier
                        .clip(DashShapes.Pill)
                        .background(DashColors.CardSurfaceHigh)
                        .clickable(onClick = onOpenThemesTab)
                        .padding(horizontal = 10.dp, vertical = 5.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(2.dp)
                ) {
                    Text(
                        state.activeThemeDescriptor.displayName,
                        color = DashColors.Cyan,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1
                    )
                    Icon(
                        Icons.AutoMirrored.Filled.KeyboardArrowRight,
                        contentDescription = "前往主题页",
                        tint = DashColors.TextTertiary,
                        modifier = Modifier.size(14.dp)
                    )
                }
            }

            if (state.isStreamingToNinebot) {
                val s = state.streamStats
                FlowRow(
                    modifier = Modifier.fillMaxWidth().padding(start = 6.dp, end = 6.dp, top = 6.dp, bottom = 4.dp),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Pill(String.format(Locale.US, "%.1f FPS", s.currentFps), DashColors.TextSecondary, monospace = true)
                    Pill(String.format(Locale.US, "%.0f kbps", s.currentKbps), DashColors.TextSecondary, monospace = true)
                    if (s.currentRttMs > 0) {
                        Pill(String.format(Locale.US, "延迟 %.0f ms", s.currentRttMs), DashColors.TextSecondary, monospace = true)
                    }
                    Pill("已发 ${s.framesSent} 帧", DashColors.TextSecondary, monospace = true)
                    if (s.congestionLevel > 0) Pill("降档排空中", DashColors.Amber)
                    if (s.socketRecoveryCount > 0) Pill("自愈 ${s.socketRecoveryCount} 次", DashColors.Amber)
                }
            }
        }
    }
}

@Composable
private fun OverlayBadge(text: String, modifier: Modifier = Modifier, dotColor: Color? = null) {
    Row(
        modifier = modifier
            .clip(DashShapes.Pill)
            .background(Color.Black.copy(alpha = 0.55f))
            .padding(horizontal = 8.dp, vertical = 3.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(5.dp)
    ) {
        if (dotColor != null) {
            Box(Modifier.size(6.dp).clip(CircleShape).background(dotColor))
        }
        Text(text, color = Color.White.copy(alpha = 0.92f), fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun StreamAlerts(
    state: DashboardUiState,
    onRetryPortRebind: () -> Unit,
    onSwitchSuggestedModel: (NinebotDashboardModel) -> Unit
) {
    if (!state.isStreamingToNinebot) return
    if (state.streamStats.unsupportedDashboardDetected) {
        val suggested = state.streamStats.suggestedDashboardModel
        AlertCard(
            icon = Icons.Default.Warning,
            color = DashColors.Red,
            title = "仪表尺寸不匹配",
            message = state.streamStats.unsupportedDashboardMessage ?: "检测到仪表尺寸设置不匹配，请在设置中切换对应尺寸。",
            actionLabel = suggested?.let { "切换为${it.shortActionTitle}并重连" },
            onAction = suggested?.let { { onSwitchSuggestedModel(it) } },
            actionContentColor = Color.White
        )
    }
    if (state.streamStats.portConflictDetected) {
        val isZeeho = state.dashboardModel.brand == com.zyfzsi.ninebotdash.core.telemetry.DashboardBrand.ZEEHO
        AlertCard(
            icon = Icons.Default.Warning,
            color = DashColors.Amber,
            title = if (isZeeho) "官方极核 App 仍在占用投屏端口" else "「九号出行」仍在占用投屏通道",
            message = if (isZeeho) {
                state.streamStats.portConflictMessage ?: "请在后台彻底划掉官方极核 App 后点击下方按钮重新连接。"
            } else {
                "仪表可能黑屏、卡顿或断联。\n" +
                    "推荐：在后台彻底划掉「九号出行」，再点下方按钮重新接管；如尚未配对车辆蓝牙，建议在首页完成一键配对以自动开启仪表画面。"
            },
            actionLabel = if (isZeeho) "立即重试连接" else "重新接管投屏",
            actionIcon = Icons.Default.Refresh,
            onAction = onRetryPortRebind
        )
    }
}

/* -------------------------------------------------------------------------- */
/*  Link mode (Wi-Fi Direct vs hotspot)                                        */
/* -------------------------------------------------------------------------- */

@Composable
private fun DashboardLinkCard(
    state: DashboardUiState,
    onSelectLinkMode: (LinkMode) -> Unit,
    onOpenP2pScanner: () -> Unit,
    onReconnectLastP2p: () -> Unit,
    onDisconnectP2p: () -> Unit,
    onTrustCurrentP2p: () -> Unit,
    onConnectTupoozHotspot: () -> Unit,
    onOpenTupoozP2pScanner: () -> Unit,
    onDisconnectTupoozHotspot: () -> Unit,
    onEditTupoozHotspot: () -> Unit,
    onScanTupoozQr: () -> Unit,
    onTupoozAutoCastChange: (Boolean) -> Unit
) {
    if (state.dashboardModel.brand == DashboardBrand.TUPOOZ) {
        val wifi = state.tupoozWifiState
        val statusLine = when {
            wifi.isConnecting -> wifi.message
            wifi.isConnected && state.isStreamingToNinebot -> "Wi-Fi Direct 已连接 · 正在投屏"
            wifi.isConnected -> "Wi-Fi Direct 已连接"
            else -> wifi.message
        }
        val bandLabel = when (state.tupoozHotspotBand) {
            TupoozWifiConnector.BAND_5G -> "5 GHz"
            TupoozWifiConnector.BAND_2_4G -> "2.4 GHz"
            else -> "自动频段"
        }
        GroupCard {
            Column(
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 14.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Text(
                    "突破者车机直连（Wi-Fi Direct）",
                    color = DashColors.TextPrimary,
                    fontSize = 15.sp,
                    fontWeight = FontWeight.SemiBold
                )
                Text(
                    "官方 App 通过 Wi-Fi Direct 与车机组成直连网络后再投屏；仅连 CARLINK 热点无法唤醒车机「WIFI视频」。点下方按钮搜索并连接车机，连上后自动向 192.168.10.1:4334 投屏。",
                    color = DashColors.TextSecondary,
                    fontSize = 12.sp
                )
            }
            RowDivider(startInset = 16.dp)
            ListRow(
                title = state.tupoozP2pState.connectedDeviceName ?: "突破者车机（Wi-Fi Direct）",
                subtitle = "$statusLine · 备用热点 ${state.tupoozHotspotSsid} · $bandLabel",
                icon = Icons.Default.WifiTethering,
                iconTint = when {
                    wifi.isConnected -> DashColors.Green
                    wifi.isConnecting -> DashColors.Amber
                    else -> DashColors.Blue
                },
                showChevron = false
            )
            if (wifi.isConnecting) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(start = 64.dp, end = 16.dp, bottom = 12.dp),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    CircularProgressIndicator(color = DashColors.Cyan, strokeWidth = 2.dp, modifier = Modifier.size(16.dp))
                    Text("正在搜索或连接车机 Wi-Fi Direct，等待车机分配 IP…", color = DashColors.TextSecondary, fontSize = 12.sp)
                }
            } else if (wifi.isConnected) {
                OutlinedButton(
                    onClick = onDisconnectTupoozHotspot,
                    modifier = Modifier.fillMaxWidth().padding(start = 64.dp, end = 16.dp, bottom = 12.dp),
                    shape = DashShapes.Small,
                    border = BorderStroke(1.dp, DashColors.Red.copy(alpha = 0.6f))
                ) {
                    Text("断开直连", color = DashColors.Red, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                }
            } else {
                Button(
                    onClick = onConnectTupoozHotspot,
                    modifier = Modifier.fillMaxWidth().padding(start = 64.dp, end = 16.dp, bottom = 12.dp),
                    shape = DashShapes.Small,
                    colors = ButtonDefaults.buttonColors(containerColor = DashColors.Cyan, contentColor = DashColors.BgObsidian)
                ) {
                    Text("连接车机并投屏", fontSize = 13.sp, fontWeight = FontWeight.Bold)
                }
            }
            RowDivider()
            SwitchRow(
                title = "靠近车辆自动投屏",
                subtitle = "开启后记住上次配对的车机，靠近时自动通过 Wi-Fi Direct 重连并开始投屏；手动停止后不会反复重连",
                icon = Icons.Default.PlayArrow,
                checked = state.tupoozAutoCastEnabled,
                onCheckedChange = onTupoozAutoCastChange
            )
            RowDivider()
            ListRow(
                title = "扫描车机直连设备",
                subtitle = "重新搜索附近车机（Wi-Fi Direct），设备名异常时可打开「显示全部」手动选择",
                icon = Icons.Default.WifiTethering,
                iconTint = DashColors.Cyan,
                onClick = onOpenTupoozP2pScanner
            )
            RowDivider()
            ListRow(
                title = "扫码配置 Wi-Fi",
                subtitle = "扫描车机屏幕二维码，自动识别热点名称、密码、隐藏网络与频段",
                icon = Icons.Default.QrCodeScanner,
                iconTint = DashColors.Cyan,
                onClick = onScanTupoozQr
            )
            RowDivider()
            ListRow(
                title = "热点设置",
                subtitle = "修改名称、密码、隐藏网络与频段（默认密码仅供部分固件，如车机显示其他密码请在此修改）",
                icon = Icons.Default.Settings,
                iconTint = DashColors.TextSecondary,
                onClick = onEditTupoozHotspot
            )
            RowDivider()
            ListRow(
                title = "车机地址",
                subtitle = "默认 ${state.dashboardModel.defaultIp}，一般无需修改",
                icon = Icons.Default.Wifi,
                iconTint = DashColors.Cyan,
                showChevron = false
            ) {
                Text(state.manualTargetIp, color = DashColors.TextPrimary, fontFamily = FontFamily.Monospace, fontSize = 13.5.sp)
            }
        }
        return
    }
    GroupCard {
        Column(modifier = Modifier.padding(horizontal = 16.dp, vertical = 14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            ChipRow(
                options = LinkMode.entries.map { it to it.displayName },
                selected = state.linkMode,
                onSelect = onSelectLinkMode
            )
            Text(
                if (state.linkMode == LinkMode.WIFI_DIRECT_P2P) "手机与仪表 Wi-Fi Direct 直连，无需切换热点"
                else "手机先连接仪表 Wi-Fi 热点，再开始投屏",
                color = DashColors.TextSecondary,
                fontSize = 12.sp
            )
        }
        RowDivider(startInset = 16.dp)
        if (state.linkMode == LinkMode.WIFI_DIRECT_P2P) {
            val p2p = state.p2pState
            val p2pColor = when {
                p2p.isVerifiedNinebotGo -> DashColors.Green
                p2p.isGroupFormed || p2p.isConnecting -> DashColors.Amber
                else -> DashColors.TextTertiary
            }
            val title = p2p.connectedDeviceName
                ?: p2p.savedDashboard?.name?.let { "上次：$it" }
                ?: "尚未连接仪表"
            ListRow(
                title = title,
                subtitle = p2p.statusText,
                icon = Icons.Default.WifiTethering,
                iconTint = if (p2pColor == DashColors.TextTertiary) DashColors.Blue else p2pColor,
                showChevron = false,
                trailing = when {
                    p2p.isGroupFormed -> ({ PillButton("断开", onDisconnectP2p, color = DashColors.Red, filled = false) })
                    p2p.savedDashboard != null -> ({ PillButton("重连", onReconnectLastP2p, filled = false) })
                    else -> null
                }
            )
            if (p2p.isGroupFormed && !p2p.isGroupOwner && !p2p.isVerifiedNinebotGo) {
                OutlinedButton(
                    onClick = onTrustCurrentP2p,
                    modifier = Modifier.fillMaxWidth().padding(start = 64.dp, end = 16.dp, bottom = 12.dp),
                    shape = DashShapes.Small,
                    border = BorderStroke(1.dp, DashColors.Green.copy(alpha = 0.6f))
                ) {
                    Text("确认这是九号仪表并保存", color = DashColors.Green, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                }
            }
            RowDivider()
            ListRow(
                title = "扫描附近仪表",
                icon = Icons.Default.Wifi,
                iconTint = DashColors.Cyan,
                onClick = onOpenP2pScanner
            )
        } else {
            ListRow(
                title = "仪表地址",
                subtitle = "可在设置中修改",
                icon = Icons.Default.Wifi,
                iconTint = DashColors.Cyan,
                showChevron = false
            ) {
                Text(state.manualTargetIp, color = DashColors.TextPrimary, fontFamily = FontFamily.Monospace, fontSize = 13.5.sp)
            }
        }
    }
}

/* -------------------------------------------------------------------------- */
/*  Favorite theme quick strip                                                 */
/* -------------------------------------------------------------------------- */

@Composable
private fun FavoriteThemeQuickStrip(
    selectedId: String,
    favorites: List<AnyThemeDescriptor>,
    onSelect: (AnyThemeDescriptor) -> Unit,
    onOpenGallery: () -> Unit
) {
    LazyRow(
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        contentPadding = PaddingValues(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier.layout { measurable, constraints ->
            val bleed = 16.dp.roundToPx()
            val placeable = measurable.measure(constraints.copy(maxWidth = constraints.maxWidth + bleed * 2, minWidth = 0))
            layout(constraints.maxWidth, placeable.height) { placeable.place(-bleed, 0) }
        }
    ) {
        item(key = "fav_header") {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                modifier = Modifier.padding(start = 2.dp)
            ) {
                Icon(Icons.Filled.Star, contentDescription = null, tint = DashColors.Amber, modifier = Modifier.size(13.dp))
                Text("收藏", color = DashColors.TextSecondary, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
            }
        }
        items(favorites, key = { it.id }) { item ->
            val isSel = item.id == selectedId
            val border by animateColorAsState(if (isSel) DashColors.Cyan else DashColors.CardBorder, label = "favPillBorder")
            Row(
                modifier = Modifier
                    .clip(DashShapes.Pill)
                    .background(if (isSel) DashColors.Cyan.copy(alpha = 0.12f) else DashColors.CardSurface)
                    .border(if (isSel) 1.3.dp else 1.dp, border, DashShapes.Pill)
                    .clickable { onSelect(item) }
                    .padding(horizontal = 11.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp)
            ) {
                if (isSel) {
                    Box(Modifier.size(6.dp).clip(CircleShape).background(DashColors.Cyan))
                }
                Text(
                    item.displayName,
                    color = if (isSel) DashColors.Cyan else DashColors.TextPrimary,
                    fontWeight = if (isSel) FontWeight.Bold else FontWeight.Medium,
                    fontSize = 12.sp,
                    maxLines = 1
                )
            }
        }
        item(key = "fav_more") {
            Row(
                modifier = Modifier
                    .clip(DashShapes.Pill)
                    .clickable(onClick = onOpenGallery)
                    .padding(horizontal = 8.dp, vertical = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                Text("全部", color = DashColors.TextTertiary, fontSize = 12.sp, fontWeight = FontWeight.Medium)
                Icon(
                    Icons.AutoMirrored.Filled.KeyboardArrowRight,
                    contentDescription = null,
                    tint = DashColors.TextTertiary,
                    modifier = Modifier.size(14.dp)
                )
            }
        }
    }
}

/* -------------------------------------------------------------------------- */
/*  Live telemetry tiles                                                       */
/* -------------------------------------------------------------------------- */

private fun splitPower(watts: Double?): Pair<String, String> {
    if (watts == null || !watts.isFinite()) return "--" to "W"
    val rounded = Math.round(watts)
    return if (kotlin.math.abs(rounded) >= 1000) {
        String.format(Locale.US, "%.1f", rounded / 1000.0) to "kW"
    } else {
        "$rounded" to "W"
    }
}

@Composable
private fun LiveTelemetrySection(state: DashboardUiState) {
    val bleOn = state.bleState.isConnected
    val ctrlOn = state.controllerState.isConnected
    if (!bleOn && !ctrlOn) return

    SectionHeader("实时数据") {
        Pill(if (bleOn) "车辆蓝牙" else state.externalControllerConfig.kind.shortBadge, DashColors.Cyan)
    }
    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        if (bleOn) {
            val d = state.bleTelemetry
            val (pv, pu) = splitPower(d.powerWatts)
            val battery = state.resolvedBattery
            val rangeVal = d.preferredRangeKm(state.vehicleProfile.rangeMode)
            val (bv, bu) = when {
                battery.percent != null -> "${if (battery.isEstimated) "~" else ""}${battery.percent}" to "%"
                battery.voltageVolts != null -> String.format(Locale.US, "%.1f", battery.voltageVolts) to "V"
                else -> "--" to "%"
            }
            MetricTile("车速", d.speedKmh?.let { String.format(Locale.US, "%.1f", it) } ?: "--", Modifier.weight(1f), unit = "km/h", accent = DashColors.Cyan)
            MetricTile("功率", pv, Modifier.weight(1f), unit = pu)
            MetricTile(if (battery.isEstimated) "电量(估)" else "电量", bv, Modifier.weight(1f), unit = bu, accent = DashColors.Green)
            MetricTile("续航", rangeVal?.let { String.format(Locale.US, "%.1f", it) } ?: "--", Modifier.weight(1f), unit = "km")
        } else {
            val t = state.controllerTelemetry
            val (pv, pu) = splitPower(t.powerWatts)
            MetricTile("车速", t.speedKmh?.let { String.format(Locale.US, "%.1f", it) } ?: "--", Modifier.weight(1f), unit = "km/h", accent = DashColors.Cyan)
            MetricTile("功率", pv, Modifier.weight(1f), unit = pu)
            MetricTile("电压", t.packVoltageVolts?.let { String.format(Locale.US, "%.1f", it) } ?: "--", Modifier.weight(1f), unit = "V", accent = DashColors.Green)
        }
    }
    if (bleOn) {
        val d = state.bleTelemetry
        if (d.tirePressure.hasSamples || d.tripDistanceKm != null || d.tripDurationSec != null) {
            Spacer(Modifier.height(8.dp))
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (d.tirePressure.hasSamples) {
                    val fp = d.tirePressure.frontPressureBar?.let { String.format(Locale.US, "%.1f", it) } ?: "--"
                    val ft = d.tirePressure.frontTemperatureC?.let { String.format(Locale.US, "%.0f℃", it) } ?: ""
                    val rp = d.tirePressure.rearPressureBar?.let { String.format(Locale.US, "%.1f", it) } ?: "--"
                    val rt = d.tirePressure.rearTemperatureC?.let { String.format(Locale.US, "%.0f℃", it) } ?: ""
                    MetricTile("前轮胎压", fp, Modifier.weight(1f), unit = ft, accent = DashColors.Cyan)
                    MetricTile("后轮胎压", rp, Modifier.weight(1f), unit = rt, accent = DashColors.Cyan)
                }
                d.tripDistanceKm?.let { gDist ->
                    MetricTile("原车里程", String.format(Locale.US, "%.1f", gDist), Modifier.weight(1f), unit = "km", accent = DashColors.Green)
                }
                d.tripDurationSec?.let { gDur ->
                    val sec = kotlin.math.max(0, gDur.toInt())
                    val durStr = if (sec >= 3600) {
                        String.format(Locale.US, "%d:%02d:%02d", sec / 3600, (sec % 3600) / 60, sec % 60)
                    } else {
                        String.format(Locale.US, "%02d:%02d", sec / 60, sec % 60)
                    }
                    MetricTile("运行时长", durStr, Modifier.weight(1f), unit = "")
                }
            }
        }
    }
    if (bleOn && state.hasEverConnectedBle && state.bleProjectionTriggerEnabled) {
        Text(
            "自动开屏：${state.tftProjectionState.statusText}",
            color = if (state.tftProjectionState.isActiveOrStarting) DashColors.Green else DashColors.TextSecondary,
            fontSize = 12.sp,
            modifier = Modifier.padding(start = 4.dp)
        )
    }
}

/* -------------------------------------------------------------------------- */
/*  Vehicle & navigation rows                                                  */
/* -------------------------------------------------------------------------- */

@Composable
private fun NavigationRow(
    state: DashboardUiState,
    onOpenNavigation: () -> Unit,
    onSwitchToNavTheme: () -> Unit,
    onStopNavigation: () -> Unit
) {
    val tint = when (state.navHudState.status) {
        NavigationStatus.NAVIGATING -> DashColors.Cyan
        NavigationStatus.REROUTING, NavigationStatus.PLANNING -> DashColors.Amber
        NavigationStatus.ARRIVED -> DashColors.Green
        NavigationStatus.ERROR -> DashColors.Red
        NavigationStatus.IDLE -> if (state.amapKeyConfigured) DashColors.Cyan else DashColors.TextTertiary
    }
    val active = state.isNavigationActive
    Column {
        ListRow(
            title = "高德骑行导航",
            titleBadge = { Pill(state.navTravelMode.shortLabel, DashColors.Cyan) },
            subtitle = when {
                active -> "前往 ${state.navHudState.destinationName}"
                state.amapKeyConfigured -> "已就绪，搜索目的地即可开始"
                else -> "需先填写你自己的高德 Key"
            },
            subtitleColor = if (active) DashColors.TextPrimary else DashColors.TextSecondary,
            subtitleMaxLines = 1,
            icon = Icons.Default.Navigation,
            iconTint = tint,
            onClick = onOpenNavigation
        ) {
            PillButton(
                text = if (active) "换地点" else if (state.amapKeyConfigured) "去哪儿" else "去配置",
                onClick = onOpenNavigation,
                filled = !active
            )
        }
        AnimatedVisibility(visible = active, enter = expandVertically() + fadeIn(), exit = shrinkVertically() + fadeOut()) {
            Column(
                modifier = Modifier.padding(start = 64.dp, end = 16.dp, bottom = 14.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Text(state.navigationSummaryLine, color = tint, fontSize = 13.sp, fontWeight = FontWeight.Medium)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                    if (!state.activeThemeDescriptor.capabilities.supportsNavigation) {
                        OutlinedButton(
                            onClick = onSwitchToNavTheme,
                            modifier = Modifier.weight(1f),
                            shape = DashShapes.Small,
                            border = BorderStroke(1.dp, DashColors.Cyan.copy(alpha = 0.5f))
                        ) {
                            Text("切到导航仪表", color = DashColors.Cyan, fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
                        }
                    }
                    OutlinedButton(
                        onClick = onStopNavigation,
                        modifier = Modifier.weight(1f),
                        shape = DashShapes.Small,
                        border = BorderStroke(1.dp, DashColors.Red.copy(alpha = 0.5f))
                    ) {
                        Text("结束导航", color = DashColors.Red, fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
                    }
                }
            }
        }
    }
}

@Composable
private fun BleRow(
    state: DashboardUiState,
    onToggleBle: () -> Unit,
    onOpenSettings: () -> Unit
) {
    val color = when (state.bleState) {
        is NinebotBLEConnectionState.Connected -> DashColors.Green
        is NinebotBLEConnectionState.Connecting,
        is NinebotBLEConnectionState.Authenticating,
        is NinebotBLEConnectionState.Reconnecting -> DashColors.Amber
        is NinebotBLEConnectionState.KeyInvalid,
        is NinebotBLEConnectionState.Error -> DashColors.Red
        NinebotBLEConnectionState.Disconnected -> DashColors.Blue
    }
    val needsSetup = !state.hasValidBleCredentials && !state.isBleActive
    ListRow(
        title = "九号车辆蓝牙",
        subtitle = if (needsSetup) "与车辆配对后，手机会自动保存蓝牙凭证" else state.bleState.statusText,
        subtitleColor = when (state.bleState) {
            is NinebotBLEConnectionState.Connected -> DashColors.Green
            is NinebotBLEConnectionState.KeyInvalid, is NinebotBLEConnectionState.Error -> DashColors.Red
            else -> DashColors.TextSecondary
        },
        icon = Icons.Default.Bluetooth,
        iconTint = color,
        onClick = onOpenSettings
    ) {
        when {
            needsSetup -> PillButton("配对", onToggleBle)
            state.isBleActive -> PillButton("断开", onToggleBle, color = DashColors.Red, filled = false)
            else -> PillButton("连接", onToggleBle)
        }
    }
}

@Composable
private fun ExternalControllerRow(
    state: DashboardUiState,
    onToggleController: () -> Unit,
    onOpenSettings: () -> Unit
) {
    val cfg = state.externalControllerConfig
    val color = when (state.controllerState) {
        is ExternalControllerConnectionState.Connected -> DashColors.Green
        is ExternalControllerConnectionState.Scanning,
        is ExternalControllerConnectionState.Connecting,
        is ExternalControllerConnectionState.Reconnecting -> DashColors.Amber
        is ExternalControllerConnectionState.Error -> DashColors.Red
        ExternalControllerConnectionState.Disconnected -> DashColors.Purple
    }
    ListRow(
        title = "外接控制器",
        titleBadge = { Pill(cfg.kind.displayName, DashColors.Purple) },
        subtitle = when {
            state.controllerState.isConnected -> state.controllerState.statusText
            !cfg.isDeviceConfigured -> "尚未选择控制器，点此扫描"
            !cfg.lastAutoSyncedSummary.isNullOrEmpty() -> "已同步：${cfg.lastAutoSyncedSummary}"
            else -> state.controllerState.statusText
        },
        subtitleColor = when (state.controllerState) {
            is ExternalControllerConnectionState.Connected -> DashColors.Green
            is ExternalControllerConnectionState.Error -> DashColors.Red
            else -> DashColors.TextSecondary
        },
        icon = Icons.Default.Memory,
        iconTint = color,
        onClick = onOpenSettings
    ) {
        when {
            !cfg.isDeviceConfigured && !state.isControllerActive -> PillButton("配置", onOpenSettings, filled = false)
            state.isControllerActive -> PillButton("断开", onToggleController, color = DashColors.Red, filled = false)
            else -> PillButton("连接", onToggleController)
        }
    }
}

@Composable
private fun BatteryRow(state: DashboardUiState, onOpen: () -> Unit) {
    val battery = state.resolvedBattery
    val (subtitle, color) = when {
        state.bmsConfig.enabled -> if (battery.sourceKind == BatterySourceKind.SMART_BMS) {
            "蓝牙 BMS/计量：${battery.summaryText}" to DashColors.Green
        } else {
            "蓝牙 BMS/计量：${state.bmsState.statusText}" to if (state.bmsState.isConnected) DashColors.Green else DashColors.Amber
        }
        state.batterySettings.xiaohaEnabled -> if (battery.sourceKind == BatterySourceKind.XIAOHA_BLE) {
            "小哈锂电：${battery.summaryText}" to DashColors.Green
        } else {
            "小哈锂电：等待电量广播…" to DashColors.Amber
        }
        state.bleState.isConnected -> battery.summaryText to DashColors.Green
        battery.sourceKind == BatterySourceKind.NONE ->
            (if (state.dashboardModel.brand == DashboardBrand.ZEEHO) {
                "未接入（可连蓝牙 BMS/计量模块或小哈锂电）"
            } else {
                "未接入（可连车辆蓝牙、BMS/计量模块或小哈锂电）"
            }) to DashColors.TextSecondary
        else -> battery.summaryText to DashColors.TextSecondary
    }
    ListRow(
        title = "电量与电压",
        subtitle = subtitle,
        subtitleColor = color,
        titleBadge = if (battery.isEstimated) {
            { Pill("估算", DashColors.Amber) }
        } else {
            null
        },
        icon = Icons.Default.BatteryChargingFull,
        iconTint = DashColors.Green,
        onClick = onOpen
    )
}

/* -------------------------------------------------------------------------- */
/*  Tools                                                                      */
/* -------------------------------------------------------------------------- */

@Composable
private fun LogsRows(
    logs: List<String>,
    redactLogs: Boolean,
    expanded: Boolean,
    onToggleExpand: () -> Unit,
    onToggleRedact: (Boolean) -> Unit,
    onExportFile: () -> Unit,
    onCopyAll: () -> Unit,
    onClear: () -> Unit
) {
    ListRow(
        title = "诊断日志",
        subtitle = "${logs.size} 条记录，${if (redactLogs) "已默认脱敏，可直接导出提交" else "已关闭脱敏，请勿公开分享"}",
        icon = Icons.Default.Description,
        iconTint = DashColors.TextSecondary,
        onClick = onToggleExpand,
        showChevron = false
    ) {
        Icon(
            if (expanded) Icons.Default.ExpandLess else Icons.Default.ExpandMore,
            contentDescription = if (expanded) "收起" else "展开",
            tint = DashColors.TextTertiary
        )
    }
    AnimatedVisibility(visible = expanded, enter = expandVertically() + fadeIn(), exit = shrinkVertically() + fadeOut()) {
        Column(
            modifier = Modifier.padding(start = 16.dp, end = 16.dp, bottom = 16.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(DashShapes.Small)
                    .background(Color.White.copy(alpha = 0.04f))
                    .padding(horizontal = 10.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(
                        "隐私脱敏（默认开启）",
                        color = DashColors.TextPrimary,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                    Text(
                        if (redactLogs) "自动隐藏 SN / MAC / 目的地 / IP，方便直接提交反馈"
                        else "已关闭脱敏，请勿直接公开分享或提交",
                        color = if (redactLogs) DashColors.TextSecondary else DashColors.Amber,
                        fontSize = 11.sp,
                        lineHeight = 14.sp
                    )
                }
                Switch(
                    checked = redactLogs,
                    onCheckedChange = onToggleRedact,
                    colors = SwitchDefaults.colors(
                        checkedThumbColor = DashColors.OnCyan,
                        checkedTrackColor = DashColors.Cyan
                    )
                )
            }
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(
                    onClick = onExportFile,
                    modifier = Modifier.weight(1f).height(40.dp),
                    shape = DashShapes.Small,
                    colors = ButtonDefaults.buttonColors(containerColor = DashColors.Cyan, contentColor = DashColors.OnCyan),
                    contentPadding = PaddingValues(horizontal = 8.dp)
                ) {
                    Icon(Icons.Default.Share, null, modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(6.dp))
                    Text("导出", fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
                }
                OutlinedButton(
                    onClick = onCopyAll,
                    modifier = Modifier.weight(1f).height(40.dp),
                    shape = DashShapes.Small,
                    contentPadding = PaddingValues(horizontal = 8.dp)
                ) {
                    Icon(Icons.Default.ContentCopy, null, tint = DashColors.TextPrimary, modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(6.dp))
                    Text("复制", color = DashColors.TextPrimary, fontSize = 13.sp)
                }
                OutlinedButton(
                    onClick = onClear,
                    modifier = Modifier.weight(1f).height(40.dp),
                    shape = DashShapes.Small,
                    contentPadding = PaddingValues(horizontal = 8.dp),
                    border = BorderStroke(1.dp, DashColors.Red.copy(alpha = 0.45f))
                ) {
                    Icon(Icons.Default.Delete, null, tint = DashColors.Red, modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(6.dp))
                    Text("清空", color = DashColors.Red, fontSize = 13.sp)
                }
            }
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(200.dp)
                    .clip(DashShapes.Small)
                    .background(Color(0xFF07090D))
                    .verticalScroll(rememberScrollState())
                    .padding(10.dp),
                verticalArrangement = Arrangement.spacedBy(3.dp)
            ) {
                val tail = if (logs.size > 120) logs.takeLast(120) else logs
                if (tail.isEmpty()) {
                    Text("暂无诊断日志", color = DashColors.TextSecondary, fontSize = 11.sp, fontFamily = FontFamily.Monospace)
                } else {
                    tail.forEach { line ->
                        Text(line, color = Color(0xDDE2E8F0), fontSize = 11.sp, fontFamily = FontFamily.Monospace, lineHeight = 15.sp)
                    }
                }
            }
        }
    }
}

/* -------------------------------------------------------------------------- */
/*  Bottom primary action (thumb zone)                                         */
/* -------------------------------------------------------------------------- */

@Composable
private fun StreamActionBar(state: DashboardUiState, onToggleStream: () -> Unit) {
    val connecting = state.isAutoConnectingP2p && !state.isStreamingToNinebot
    val container by animateColorAsState(
        when {
            state.isStreamingToNinebot -> DashColors.Red
            connecting -> DashColors.Amber
            else -> DashColors.Cyan
        },
        label = "ctaColor"
    )
    val content = if (state.isStreamingToNinebot) Color.White else DashColors.OnCyan
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(
                Brush.verticalGradient(
                    0f to DashColors.BgObsidian.copy(alpha = 0.0f),
                    0.25f to DashColors.BgObsidian,
                    1f to DashColors.BgObsidian
                )
            )
            .navigationBarsPadding()
            .padding(start = 16.dp, end = 16.dp, top = 14.dp, bottom = 12.dp)
    ) {
        Button(
            onClick = onToggleStream,
            modifier = Modifier.fillMaxWidth().height(56.dp),
            shape = RoundedCornerShape(18.dp),
            colors = ButtonDefaults.buttonColors(containerColor = container, contentColor = content)
        ) {
            if (connecting) {
                CircularProgressIndicator(color = content, strokeWidth = 2.dp, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(10.dp))
                Text("正在连接仪表…", fontWeight = FontWeight.Bold, fontSize = 16.sp)
                Spacer(Modifier.width(8.dp))
                Text("点击取消", fontSize = 13.sp, color = content.copy(alpha = 0.7f))
            } else {
                Icon(
                    if (state.isStreamingToNinebot) Icons.Default.Stop else Icons.Default.PlayArrow,
                    contentDescription = null,
                    modifier = Modifier.size(22.dp)
                )
                Spacer(Modifier.width(8.dp))
                Text(
                    if (state.isStreamingToNinebot) "停止投屏" else "开始投屏到${state.dashboardModel.shortActionTitle}",
                    fontWeight = FontWeight.Bold,
                    fontSize = 16.sp
                )
            }
        }
    }
}

/* -------------------------------------------------------------------------- */
/*  Banners & dialogs                                                          */
/* -------------------------------------------------------------------------- */

@Composable
private fun UpdateNotificationBanner(
    release: AppReleaseInfo,
    onOpenReleasePage: () -> Unit,
    onDismiss: () -> Unit
) {
    Surface(
        color = DashColors.CardSurface,
        shape = DashShapes.Card,
        border = BorderStroke(1.dp, DashColors.Cyan.copy(alpha = 0.35f))
    ) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(start = 14.dp, end = 6.dp, top = 12.dp, bottom = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            IconTile(Icons.Default.SystemUpdate, DashColors.Cyan)
            Column(modifier = Modifier.weight(1f)) {
                Text("发现新版本 ${release.tagName}", color = DashColors.TextPrimary, fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                Text("当前 v${BuildConfig.VERSION_NAME}", color = DashColors.TextSecondary, fontSize = 12.sp)
            }
            PillButton("更新", onOpenReleasePage)
            IconButton(onClick = onDismiss, modifier = Modifier.size(32.dp)) {
                Icon(Icons.Default.Close, contentDescription = "关闭更新提示", tint = DashColors.TextTertiary, modifier = Modifier.size(18.dp))
            }
        }
    }
}

@Composable
private fun HotThemeUpdateNotificationBanner(
    updates: Map<String, ThemeRegistryEntry>,
    isUpdating: Boolean,
    onUpdateAll: () -> Unit,
    onOpenThemes: () -> Unit,
    onDismiss: () -> Unit
) {
    val sorted = remember(updates) {
        updates.values.sortedBy { it.name.lowercase() }
    }
    val summaryText = remember(sorted) {
        when {
            sorted.isEmpty() -> ""
            sorted.size == 1 -> "${sorted.first().name} → v${sorted.first().version}"
            sorted.size == 2 -> sorted.joinToString("、") { "${it.name} v${it.version}" }
            else -> "${sorted.take(2).joinToString("、") { "${it.name} v${it.version}" }} 等 ${sorted.size} 个主题"
        }
    }
    Surface(
        color = DashColors.CardSurface,
        shape = DashShapes.Card,
        border = BorderStroke(1.dp, DashColors.Purple.copy(alpha = 0.42f))
    ) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(start = 14.dp, end = 6.dp, top = 12.dp, bottom = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            IconTile(Icons.Default.Palette, DashColors.Purple)
            Column(
                modifier = Modifier
                    .weight(1f)
                    .clickable(onClick = onOpenThemes)
            ) {
                Text(
                    "发现 ${sorted.size} 个主题有更新",
                    color = DashColors.TextPrimary,
                    fontWeight = FontWeight.SemiBold,
                    fontSize = 14.sp
                )
                Text(
                    summaryText,
                    color = DashColors.TextSecondary,
                    fontSize = 12.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
            PillButton(
                text = if (isUpdating) "更新中…" else "一键更新",
                onClick = { if (!isUpdating) onUpdateAll() }
            )
            IconButton(onClick = onDismiss, modifier = Modifier.size(32.dp)) {
                Icon(Icons.Default.Close, contentDescription = "关闭主题更新提示", tint = DashColors.TextTertiary, modifier = Modifier.size(18.dp))
            }
        }
    }
}

@Composable
private fun WelcomeNoticeDialog(
    onConfirm: () -> Unit
) {
    val steps = remember {
        listOf(
            Triple("1", "一键配对车辆蓝牙（免开九号出行）", "给车辆通电并靠近车头，提前彻底关闭官方「九号出行」后台；在首页点击「九号车辆蓝牙 → 配对」选中车辆，等提示车机就绪后短按车上 P 键确认，会自动开启「投屏时自动开启仪表画面」。"),
            Triple("2", "点击「开始投屏」自动直连开屏", "回到首页直接点「开始投屏」，App 会自动通过 Wi-Fi Direct 直连仪表并唤醒投屏画面，同时读取实车车速、功率、电量与胎压（极核仪表请在设置切换车型后直接投屏）。"),
            Triple("3", "连不上？检查或主动连接仪表 Wi-Fi", "若直连失败或一直等待仪表回应，请检查手机 Wi-Fi 开关是否开启、是否已连上仪表 Wi-Fi 热点，未连接时请到系统 Wi-Fi 设置主动点连一次再回到本 App 投屏。")
        )
    }

    ModalCardDialog(
        onDismissRequest = onConfirm,
        dismissOnBackPress = true,
        dismissOnClickOutside = true,
        footer = {
            Button(
                onClick = onConfirm,
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 50.dp),
                shape = RoundedCornerShape(14.dp),
                contentPadding = PaddingValues(horizontal = 16.dp, vertical = 12.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = DashColors.Cyan,
                    contentColor = DashColors.OnCyan
                )
            ) {
                Text(
                    "我已知晓，开始使用",
                    fontWeight = FontWeight.Bold,
                    fontSize = 15.sp,
                    textAlign = TextAlign.Center
                )
            }
        }
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.Top,
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            IconTile(Icons.Default.VerifiedUser, DashColors.Cyan, size = 40.dp)
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                Text("欢迎使用 TupoozDash", color = DashColors.TextPrimary, fontWeight = FontWeight.Bold, fontSize = 18.sp)
                Text("开源免费，首次使用请花 30 秒看完", color = DashColors.TextSecondary, fontSize = 12.5.sp)
            }
            Box(
                modifier = Modifier
                    .size(32.dp)
                    .clip(CircleShape)
                    .background(DashColors.CardSurfaceHigh)
                    .clickable(role = Role.Button, onClick = onConfirm),
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    imageVector = Icons.Default.Close,
                    contentDescription = "关闭",
                    tint = DashColors.TextSecondary,
                    modifier = Modifier.size(16.dp)
                )
            }
        }

        Surface(
            color = DashColors.Amber.copy(alpha = 0.12f),
            shape = DashShapes.Inner,
            border = BorderStroke(1.dp, DashColors.Amber.copy(alpha = 0.40f))
        ) {
            Row(
                modifier = Modifier.fillMaxWidth().padding(12.dp),
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Icon(Icons.Default.Warning, null, tint = DashColors.Amber, modifier = Modifier.size(18.dp).padding(top = 1.dp))
                Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Text("免费声明，谨防被骗", color = DashColors.Amber, fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                    Text(
                        "本软件完全免费开源，不收取任何费用！如您通过付费购买或他人倒卖渠道获取，请提高警惕谨防被骗。",
                        color = DashColors.TextPrimary.copy(alpha = 0.9f),
                        fontSize = 12.5.sp,
                        lineHeight = 18.sp
                    )
                }
            }
        }

        Text("推荐投屏步骤", color = DashColors.TextPrimary, fontWeight = FontWeight.SemiBold, fontSize = 14.sp)

        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            steps.forEach { (num, title, detail) ->
                Row(
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalAlignment = Alignment.Top
                ) {
                    Box(
                        modifier = Modifier
                            .defaultMinSize(minWidth = 24.dp, minHeight = 24.dp)
                            .clip(CircleShape)
                            .background(DashColors.CyanMuted)
                            .padding(horizontal = 6.dp, vertical = 2.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(num, color = DashColors.Cyan, fontWeight = FontWeight.Bold, fontSize = 12.sp)
                    }
                    Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(title, color = DashColors.TextPrimary, fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                        Text(detail, color = DashColors.TextSecondary, fontSize = 12.5.sp, lineHeight = 18.sp)
                    }
                }
            }
        }

        Text(
            "模拟骑行默认关闭，如需在家预览仪表效果，可在首页「工具」中开启。",
            color = DashColors.TextTertiary,
            fontSize = 12.sp,
            lineHeight = 17.sp
        )
    }
}

@Composable
private fun TupoozHotspotDialog(
    state: DashboardUiState,
    onDismiss: () -> Unit,
    onSsidChange: (String) -> Unit,
    onPasswordChange: (String) -> Unit,
    onHiddenChange: (Boolean) -> Unit,
    onBandChange: (String) -> Unit,
    onScanQr: () -> Unit
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = DashColors.CardSurface,
        title = {
            Text(
                "突破者车机热点",
                color = DashColors.TextPrimary,
                fontSize = 18.sp,
                fontWeight = FontWeight.SemiBold
            )
        },
        text = {
            Column(
                modifier = Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Text(
                    "车机热点通常为隐藏的 5 GHz WPA2 网络，普通 Wi-Fi 列表不会显示。这里直接按 SSID 请求连接，连上后自动向 192.168.10.1:4334 投屏。",
                    color = DashColors.TextSecondary,
                    fontSize = 12.5.sp,
                    lineHeight = 18.sp
                )
                OutlinedButton(
                    onClick = onScanQr,
                    modifier = Modifier.fillMaxWidth(),
                    shape = DashShapes.Small,
                    border = BorderStroke(1.dp, DashColors.Cyan.copy(alpha = 0.6f))
                ) {
                    Icon(Icons.Default.QrCodeScanner, contentDescription = null, tint = DashColors.Cyan, modifier = Modifier.size(18.dp))
                    Spacer(Modifier.width(8.dp))
                    Text("扫描车机屏幕二维码", color = DashColors.Cyan, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                }
                OutlinedTextField(
                    value = state.tupoozHotspotSsid,
                    onValueChange = onSsidChange,
                    label = { Text("热点名称（SSID）") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                    colors = dashTextFieldColors(),
                    shape = DashShapes.Small
                )
                OutlinedTextField(
                    value = state.tupoozHotspotPassword,
                    onValueChange = onPasswordChange,
                    label = { Text("热点密码") },
                    singleLine = true,
                    visualTransformation = PasswordVisualTransformation(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                    modifier = Modifier.fillMaxWidth(),
                    colors = dashTextFieldColors(),
                    shape = DashShapes.Small
                )
                Text(
                    "默认密码 12345678 只适用于部分同行固件；如果车机屏幕或原投屏 App 显示其他密码，请在这里改成实际密码。留空表示开放热点。",
                    color = DashColors.TextTertiary,
                    fontSize = 11.5.sp,
                    lineHeight = 17.sp
                )
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text("隐藏网络（不广播 SSID）", color = DashColors.TextPrimary, fontSize = 14.sp)
                        Text("CARLINK-xxxxxx 通常需要开启", color = DashColors.TextSecondary, fontSize = 11.5.sp)
                    }
                    Switch(
                        checked = state.tupoozHotspotHidden,
                        onCheckedChange = onHiddenChange,
                        colors = SwitchDefaults.colors(
                            checkedThumbColor = DashColors.BgObsidian,
                            checkedTrackColor = DashColors.Cyan
                        )
                    )
                }
                Text("热点频段", color = DashColors.TextPrimary, fontSize = 14.sp)
                ChipRow(
                    options = listOf(
                        TupoozWifiConnector.BAND_5G to "5 GHz",
                        TupoozWifiConnector.BAND_2_4G to "2.4 GHz",
                        TupoozWifiConnector.BAND_AUTO to "自动"
                    ),
                    selected = state.tupoozHotspotBand,
                    onSelect = onBandChange
                )
                Text(
                    "若 5 GHz 一直找不到，可切到「自动」或「2.4 GHz」再试；部分车机只在投屏模式开启后才发热点。",
                    color = DashColors.TextTertiary,
                    fontSize = 11.5.sp,
                    lineHeight = 17.sp
                )
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) {
                Text("完成", color = DashColors.Cyan, fontWeight = FontWeight.SemiBold)
            }
        }
    )
}
