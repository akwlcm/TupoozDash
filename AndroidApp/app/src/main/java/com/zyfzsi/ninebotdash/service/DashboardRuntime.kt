// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.service

import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.PowerManager
import android.os.SystemClock
import com.zyfzsi.ninebotdash.BuildConfig
import com.zyfzsi.ninebotdash.ble.AndroidBleTransport
import com.zyfzsi.ninebotdash.ble.AndroidKeystoreCredentialStore
import com.zyfzsi.ninebotdash.core.battery.BatteryChemistry
import com.zyfzsi.ninebotdash.core.battery.BatterySettingsConfig
import com.zyfzsi.ninebotdash.core.battery.BatterySourceKind
import com.zyfzsi.ninebotdash.core.battery.BatteryTelemetryResolver
import com.zyfzsi.ninebotdash.core.battery.BatteryVoltagePlatform
import com.zyfzsi.ninebotdash.core.battery.ResolvedBatteryState
import com.zyfzsi.ninebotdash.core.battery.XiaohaBatteryReading
import com.zyfzsi.ninebotdash.core.ble.AccessoryScanResults
import com.zyfzsi.ninebotdash.core.ble.AccessoryScanSnapshot
import com.zyfzsi.ninebotdash.core.ble.BLEAdapterState
import com.zyfzsi.ninebotdash.core.ble.BLEDiscoveredDevice
import com.zyfzsi.ninebotdash.core.ble.NinebotBLEConnectionState
import com.zyfzsi.ninebotdash.core.ble.NinebotBLECredentialCandidate
import com.zyfzsi.ninebotdash.core.ble.NinebotBLECredentialPriorityResolver
import com.zyfzsi.ninebotdash.core.ble.NinebotBLECredentialSource
import com.zyfzsi.ninebotdash.core.ble.NinebotBLECredentials
import com.zyfzsi.ninebotdash.core.ble.NinebotBLEPairingClient
import com.zyfzsi.ninebotdash.core.ble.NinebotBLEPairingPersistence
import com.zyfzsi.ninebotdash.core.ble.NinebotBLEPairingPersistenceResult
import com.zyfzsi.ninebotdash.core.ble.NinebotBLEPairingState
import com.zyfzsi.ninebotdash.core.ble.NinebotBLEPairingTarget
import com.zyfzsi.ninebotdash.core.ble.NinebotBLEProtocolKind
import com.zyfzsi.ninebotdash.core.ble.NinebotBLETelemetryClient
import com.zyfzsi.ninebotdash.core.ble.NinebotBLETransportSwitch
import com.zyfzsi.ninebotdash.core.ble.NinebotGearPollingMode
import com.zyfzsi.ninebotdash.core.ble.NinebotTFTNaviThemeAppearance
import com.zyfzsi.ninebotdash.core.ble.NinebotTFTNaviThemeMode
import com.zyfzsi.ninebotdash.core.ble.NinebotTFTProjectionMode
import com.zyfzsi.ninebotdash.core.ble.NinebotTFTProjectionState
import com.zyfzsi.ninebotdash.core.ble.NinebotVehicleBootGuard
import com.zyfzsi.ninebotdash.core.ble.NinebotVehicleProfile
import com.zyfzsi.ninebotdash.core.ble.VehicleBLETelemetry
import com.zyfzsi.ninebotdash.core.bms.BMSConfig
import com.zyfzsi.ninebotdash.core.bms.BMSConnectionState
import com.zyfzsi.ninebotdash.core.bms.BMSDriverRegistry
import com.zyfzsi.ninebotdash.core.bms.BMSKind
import com.zyfzsi.ninebotdash.core.bms.BMSTelemetry
import com.zyfzsi.ninebotdash.core.bms.SmartBMSBLEClient
import com.zyfzsi.ninebotdash.core.controller.APTControllerDriver
import com.zyfzsi.ninebotdash.core.controller.ExternalControllerAutoParams
import com.zyfzsi.ninebotdash.core.controller.ExternalControllerBLEClient
import com.zyfzsi.ninebotdash.core.controller.ExternalControllerConfig
import com.zyfzsi.ninebotdash.core.controller.ExternalControllerConnectionState
import com.zyfzsi.ninebotdash.core.controller.ExternalControllerKind
import com.zyfzsi.ninebotdash.core.controller.ExternalControllerRegistry
import com.zyfzsi.ninebotdash.core.controller.ExternalControllerTelemetry
import com.zyfzsi.ninebotdash.core.controller.TelemetrySourceArbiter
import com.zyfzsi.ninebotdash.core.hottheme.AccelerationNodeProbeResult
import com.zyfzsi.ninebotdash.core.hottheme.AnyThemeDescriptor
import com.zyfzsi.ninebotdash.core.hottheme.GitAccelerationConfig
import com.zyfzsi.ninebotdash.core.hottheme.GitAccelerator
import com.zyfzsi.ninebotdash.core.hottheme.GitImportResult
import com.zyfzsi.ninebotdash.core.hottheme.InstalledHotTheme
import com.zyfzsi.ninebotdash.core.hottheme.MiniJson
import com.zyfzsi.ninebotdash.core.hottheme.ParsedGitSource
import com.zyfzsi.ninebotdash.core.hottheme.RegistryFetchResult
import com.zyfzsi.ninebotdash.core.hottheme.ThemeRegistryClient
import com.zyfzsi.ninebotdash.core.hottheme.ThemeRegistryEntry
import com.zyfzsi.ninebotdash.core.hottheme.ThemeSelection
import com.zyfzsi.ninebotdash.renderer.hottheme.AndroidHotThemeStore
import com.zyfzsi.ninebotdash.core.navigation.AmapKeyRedactor
import com.zyfzsi.ninebotdash.core.navigation.AmapNavigationException
import com.zyfzsi.ninebotdash.core.navigation.AmapWebServiceClient
import com.zyfzsi.ninebotdash.core.navigation.CyclingNavigationEngine
import com.zyfzsi.ninebotdash.core.navigation.GeoCoordMath
import com.zyfzsi.ninebotdash.core.navigation.NavigationGeoPoint
import com.zyfzsi.ninebotdash.core.navigation.NavigationHUDState
import com.zyfzsi.ninebotdash.core.navigation.VoiceAnnounceDensity
import com.zyfzsi.ninebotdash.core.navigation.NavigationPOI
import com.zyfzsi.ninebotdash.core.navigation.NavigationRoute
import com.zyfzsi.ninebotdash.core.navigation.NavigationStatus
import com.zyfzsi.ninebotdash.core.navigation.NavigationTileAlignment
import com.zyfzsi.ninebotdash.core.navigation.NavigationTravelMode
import com.zyfzsi.ninebotdash.core.stream.AnnexBHelper
import com.zyfzsi.ninebotdash.core.stream.BackgroundPowerPolicy
import com.zyfzsi.ninebotdash.core.stream.DashboardFrameGate
import com.zyfzsi.ninebotdash.core.stream.NinebotDashboardModel
import com.zyfzsi.ninebotdash.core.stream.NinebotPacketizer
import com.zyfzsi.ninebotdash.core.stream.NinebotStreamStats
import com.zyfzsi.ninebotdash.core.stream.NinebotTransportCodec
import com.zyfzsi.ninebotdash.core.stream.ZeehoPxcDiscovery
import com.zyfzsi.ninebotdash.core.whatsnew.WhatsNewCatalog
import com.zyfzsi.ninebotdash.core.whatsnew.WhatsNewPolicy
import com.zyfzsi.ninebotdash.core.telemetry.CustomWallpaperConfig
import com.zyfzsi.ninebotdash.core.telemetry.DashboardBrand
import com.zyfzsi.ninebotdash.core.telemetry.DashboardTheme
import com.zyfzsi.ninebotdash.core.telemetry.NitroReading
import com.zyfzsi.ninebotdash.core.telemetry.VehicleGearReading
import com.zyfzsi.ninebotdash.core.telemetry.WallpaperPresentation
import com.zyfzsi.ninebotdash.core.telemetry.DemoRideSimulator
import com.zyfzsi.ninebotdash.core.telemetry.DiagnosticLogStore
import com.zyfzsi.ninebotdash.core.telemetry.DisplayTelemetryAnimator
import com.zyfzsi.ninebotdash.core.telemetry.NitroBoostConfig
import com.zyfzsi.ninebotdash.core.telemetry.NitroBoostEngine
import com.zyfzsi.ninebotdash.core.telemetry.NitroColorPreset
import com.zyfzsi.ninebotdash.core.telemetry.NitroSensitivity
import com.zyfzsi.ninebotdash.core.telemetry.NitroTriggerMode
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySource
import com.zyfzsi.ninebotdash.core.telemetry.ThemeFavorites
import com.zyfzsi.ninebotdash.core.telemetry.WeatherReading
import com.zyfzsi.ninebotdash.core.weather.AmapWeatherService
import com.zyfzsi.ninebotdash.core.update.AppReleaseInfo
import com.zyfzsi.ninebotdash.core.update.AppUpdateChecker
import com.zyfzsi.ninebotdash.http.AndroidHttpPreviewServer
import com.zyfzsi.ninebotdash.http.PreviewStatusPayload
import com.zyfzsi.ninebotdash.nav.AndroidDarkMapTileManager
import com.zyfzsi.ninebotdash.renderer.AndroidDashboardRenderer
import com.zyfzsi.ninebotdash.renderer.DashScreenProfile
import com.zyfzsi.ninebotdash.renderer.screenProfile
import com.zyfzsi.ninebotdash.sensor.AndroidLocationMotionProvider
import com.zyfzsi.ninebotdash.storage.AndroidCustomWallpaperStore
import com.zyfzsi.ninebotdash.stream.AndroidH264Encoder
import com.zyfzsi.ninebotdash.stream.AndroidNetworkAddress
import com.zyfzsi.ninebotdash.stream.AndroidNinebotStreamer
import com.zyfzsi.ninebotdash.stream.LinkMode
import com.zyfzsi.ninebotdash.stream.NinebotLinkManager
import com.zyfzsi.ninebotdash.stream.NinebotP2pManager
import com.zyfzsi.ninebotdash.stream.NinebotUdpSocket
import com.zyfzsi.ninebotdash.stream.P2pPeerItem
import com.zyfzsi.ninebotdash.stream.P2pState
import com.zyfzsi.ninebotdash.stream.TupoozP2pConnector
import com.zyfzsi.ninebotdash.stream.TupoozP2pState
import com.zyfzsi.ninebotdash.stream.TupoozSavedPeer
import com.zyfzsi.ninebotdash.stream.TupoozWifiConnector
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import android.os.Handler
import android.os.Looper
import kotlin.math.ceil
import kotlin.math.roundToInt
import java.io.File
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.Future
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToLong

data class UpdateCheckUiState(
    val isChecking: Boolean = false,
    val latestRelease: AppReleaseInfo? = null,
    val isUpdateAvailable: Boolean = false,
    val bannerDismissed: Boolean = false,
    val statusText: String = "尚未检测"
)

sealed class AndroidGitImportOutcome {
    data class Installed(val theme: InstalledHotTheme, val usedNodeName: String) : AndroidGitImportOutcome()
    data class MonorepoSelection(val source: ParsedGitSource, val ref: String, val subpaths: List<String>) : AndroidGitImportOutcome()
}

data class DashboardUiState(
    val selectedTheme: DashboardTheme = DashboardTheme.CYBER_SPORT,
    val activeThemeSelection: ThemeSelection = ThemeSelection.Builtin(DashboardTheme.CYBER_SPORT),
    val activeThemeDescriptor: AnyThemeDescriptor = AnyThemeDescriptor.fromBuiltin(DashboardTheme.CYBER_SPORT),
    val allThemeDescriptors: List<AnyThemeDescriptor> = DashboardTheme.entries.map { AnyThemeDescriptor.fromBuiltin(it) },
    val installedHotThemes: List<InstalledHotTheme> = emptyList(),
    val availableHotThemeUpdates: Map<String, ThemeRegistryEntry> = emptyMap(),
    val hotThemeChangeCounter: Int = 0,
    val hotThemeUpdateBannerDismissed: Boolean = false,
    val isUpdatingHotThemes: Boolean = false,
    val gitAccelerationConfig: GitAccelerationConfig = GitAccelerationConfig(),
    val pendingImportedThemeNotice: String? = null,
    /** User-starred themes (pinned on the home strip, filterable in the gallery). */
    val favoriteThemes: Set<DashboardTheme> = emptySet(),
    val favoriteThemeIds: Set<String> = emptySet(),
    /** Themes that currently have a persisted per-theme static wallpaper image on disk. */
    val wallpaperThemesWithImage: Set<DashboardTheme> = emptySet(),
    val wallpaperThemeIdsWithImage: Set<String> = emptySet(),
    /** Persisted per-theme static wallpaper framing & readability configs. */
    val wallpaperConfigs: Map<DashboardTheme, CustomWallpaperConfig> = emptyMap(),
    val wallpaperConfigsById: Map<String, CustomWallpaperConfig> = emptyMap(),
    /** Monotonic counter bumped on any wallpaper mutation so gallery previews refresh immediately. */
    val wallpaperChangeCounter: Int = 0,
    val isDemoMode: Boolean = false,
    val demoNavigationEnabled: Boolean = false,
    val demoTirePressureEnabled: Boolean = true,
    val linkMode: LinkMode = LinkMode.WIFI_DIRECT_P2P,
    val dashboardModel: NinebotDashboardModel = NinebotDashboardModel.FIVE_INCH,
    val manualTargetIp: String = "192.168.1.1",
    /** 突破者车机 SoftAP 直连参数（`CARLINK-xxxxxx`，通常为隐藏 5 GHz WPA2 热点）。 */
    val tupoozHotspotSsid: String = TupoozWifiConnector.DEFAULT_SSID,
    val tupoozHotspotPassword: String = TupoozWifiConnector.DEFAULT_PASSWORD,
    val tupoozHotspotHidden: Boolean = true,
    val tupoozHotspotBand: String = TupoozWifiConnector.BAND_5G,
    /** 靠近车机（自动连上 CARLINK 热点）时自动开始投屏。 */
    val tupoozAutoCastEnabled: Boolean = true,
    val tupoozWifiState: TupoozWifiConnector.State = TupoozWifiConnector.State(),
    val tupoozP2pState: TupoozP2pState = TupoozP2pState(),
    val httpPort: Int = 9888,
    val activeHttpPort: Int = 9888,
    val targetFps: Int = 15,
    val imuFusionEnabled: Boolean = true,
    /** Rain alert banner (Amap weather, Spec §5.2). Off = no weather requests at all. */
    val weatherAlertEnabled: Boolean = true,
    val nitroEnabled: Boolean = false,
    val nitroMode: NitroTriggerMode = NitroTriggerMode.AUTO,
    val nitroSensitivity: NitroSensitivity = NitroSensitivity.STANDARD,
    val nitroAlgorithmCooldownEnabled: Boolean = true,
    val nitroColorPreset: NitroColorPreset = NitroColorPreset.PURPLE,
    val nitroStrobeDelaySec: Double = NitroBoostConfig.DEFAULT_STROBE_DELAY_SEC,
    val gpsLagCompensationSec: Double = 1.4,
    val maxScaleKmh: Double = 80.0,
    val keepAliveEnabled: Boolean = true,
    val powerSavingEnabled: Boolean = true,
    val antiPreemptKeepalive: Boolean = false,
    val hasEverConnectedBle: Boolean = false,
    val autoConnectAndCastOnP2p: Boolean = false,
    val bleProjectionTriggerEnabled: Boolean = false,
    val bleProjectionMode: NinebotTFTProjectionMode = NinebotTFTProjectionMode.SIMPLE_NAVI,
    val tftProjectionState: NinebotTFTProjectionState = NinebotTFTProjectionState.Idle,
    val bleTFTNaviThemeMode: NinebotTFTNaviThemeMode = NinebotTFTNaviThemeMode.OFF,
    val preferBleTelemetry: Boolean = true,
    val drawKeepoutGuides: Boolean = false,
    val demoNitroState: String = "auto",
    val isStreamingToNinebot: Boolean = false,
    val isPhoneDashboardActive: Boolean = false,
    val phoneDashboardHiDPIEnabled: Boolean = true,
    val isAutoConnectingP2p: Boolean = false,
    val httpPreviewEnabled: Boolean = false,
    val isPreviewServerRunning: Boolean = false,
    val localIp: String = "127.0.0.1",
    val streamStats: NinebotStreamStats = NinebotStreamStats(),
    val p2pState: P2pState = P2pState(),
    val activeTelemetrySource: TelemetrySource = TelemetrySource.GPS_IMU,
    val bleCredentials: NinebotBLECredentials? = null,
    val pairedBleCredentials: NinebotBLECredentials? = null,
    val activeBleCredentialSource: NinebotBLECredentialSource? = null,
    val vehicleProfile: NinebotVehicleProfile = NinebotVehicleProfile.DEFAULT_TWO_WHEELER,
    val bleState: NinebotBLEConnectionState = NinebotBLEConnectionState.Disconnected,
    val blePairingState: NinebotBLEPairingState = NinebotBLEPairingState.Idle,
    val bleTelemetry: VehicleBLETelemetry = VehicleBLETelemetry(),
    val discoveredBleDevices: List<BLEDiscoveredDevice> = emptyList(),
    val externalControllerConfig: ExternalControllerConfig = ExternalControllerConfig.DEFAULT,
    val controllerState: ExternalControllerConnectionState = ExternalControllerConnectionState.Disconnected,
    val controllerTelemetry: ExternalControllerTelemetry = ExternalControllerTelemetry(),
    val controllerScanSnapshot: AccessoryScanSnapshot = AccessoryScanSnapshot(),
    val bmsConfig: BMSConfig = BMSConfig.DEFAULT,
    val bmsState: BMSConnectionState = BMSConnectionState.Disconnected,
    val bmsTelemetry: BMSTelemetry = BMSTelemetry(),
    val bmsScanSnapshot: AccessoryScanSnapshot = AccessoryScanSnapshot(),
    val batterySettings: BatterySettingsConfig = BatterySettingsConfig.DEFAULT,
    val resolvedBattery: ResolvedBatteryState = ResolvedBatteryState(),
    val latestXiaohaReading: XiaohaBatteryReading? = null,
    val discoveredXiaohaReadings: List<XiaohaBatteryReading> = emptyList(),
    val amapKeyConfigured: Boolean = false,
    val amapKeyMasked: String = "(未配置)",
    val navTravelMode: NavigationTravelMode = NavigationTravelMode.ELECTROBIKE,
    val navMotorcycleAvoidHighway: Boolean = true,
    val navDarkMapBackdropEnabled: Boolean = true,
    val navNorthUp: Boolean = false,
    val navSimpleModeEnabled: Boolean = false,
    val navVoiceEnabled: Boolean = false,
    val navVoiceVolume: Float = 0.8f,
    val navVoiceRate: Float = 0.51f,
    val navVoiceDensity: VoiceAnnounceDensity = VoiceAnnounceDensity.STANDARD,
    val navHudState: NavigationHUDState = NavigationHUDState(),
    val navSearchResults: List<NavigationPOI> = emptyList(),
    val navRecentDestinations: List<NavigationPOI> = emptyList(),
    val navCandidateDestination: NavigationPOI? = null,
    val navCandidateRoutes: List<NavigationRoute> = emptyList(),
    val navSelectedCandidateIndex: Int = 0,
    val isLoadingCandidateRoutes: Boolean = false,
    val isSearchingNavPoi: Boolean = false,
    val isValidatingAmapKey: Boolean = false,
    val isPlanningNavRoute: Boolean = false,
    val navErrorMessage: String? = null,
    val navInfoMessage: String? = null,
    val logs: List<String> = emptyList(),
    val redactDiagnosticLogs: Boolean = true,
    val showWelcomeNotice: Boolean = false,
    val showWhatsNew: Boolean = false,
    val hasFineLocationPermission: Boolean = false,
    val hasBackgroundLocationPermission: Boolean = false,
    val ignoringBatteryOptimizations: Boolean = false,
    val updateCheck: UpdateCheckUiState = UpdateCheckUiState(),
    val appVersionLabel: String = "${BuildConfig.VERSION_NAME} (build ${BuildConfig.VERSION_CODE})"
) {
    val httpPreviewUrl: String get() = "http://$localIp:$activeHttpPort"
    val orderedBleCandidates: List<NinebotBLECredentialCandidate>
        get() = NinebotBLECredentialPriorityResolver.orderedCandidates(bleCredentials, pairedBleCredentials)
    val primaryBleCandidate: NinebotBLECredentialCandidate?
        get() = orderedBleCandidates.firstOrNull()
    val hasValidBleCredentials: Boolean get() = orderedBleCandidates.isNotEmpty()
    val isBleActive: Boolean get() = bleState.isActive
    val isBlePairingActive: Boolean get() = blePairingState.isActive
    val isControllerActive: Boolean get() = controllerState.isActive
    val isBmsActive: Boolean get() = bmsState.isActive
    val discoveredControllerDevices: List<BLEDiscoveredDevice> get() = controllerScanSnapshot.devices
    val discoveredBmsDevices: List<BLEDiscoveredDevice> get() = bmsScanSnapshot.devices
    val effectiveTFTNaviThemeAppearance: NinebotTFTNaviThemeAppearance?
        get() = if (hasEverConnectedBle &&
            dashboardModel.supportsTFTNaviTheme &&
            (vehicleProfile.tftBoard and 0xFF) == 0x23
        ) {
            bleTFTNaviThemeMode.resolvedAppearance(activeThemeDescriptor.isLightAppearance)
        } else {
            null
        }
    val isNavigationActive: Boolean
        get() = navHudState.status == NavigationStatus.NAVIGATING ||
            navHudState.status == NavigationStatus.REROUTING ||
            navHudState.status == NavigationStatus.PLANNING

    val navigationSummaryLine: String
        get() = when (navHudState.status) {
            NavigationStatus.PLANNING -> "正在规划${navTravelMode.displayName}路线…"
            NavigationStatus.REROUTING -> "已偏航 · 正在重新规划路线…"
            NavigationStatus.ARRIVED -> "已到达目的地"
            NavigationStatus.NAVIGATING -> {
                val safeRemDist = if (navHudState.remainingDistanceMeters.isFinite()) max(0.0, min(navHudState.remainingDistanceMeters, 1e8)) else 0.0
                val safeRemDur = if (navHudState.remainingDurationSeconds.isFinite()) max(0.0, min(navHudState.remainingDurationSeconds, 1e7)) else 0.0
                val safeTurnDist = if (navHudState.nextTurnDistanceMeters.isFinite()) max(0.0, min(navHudState.nextTurnDistanceMeters, 1e8)) else 0.0
                val remDist = if (safeRemDist >= 1000.0) {
                    String.format(Locale.US, "%.1f 公里", safeRemDist / 1000.0)
                } else {
                    "${max(10, (safeRemDist / 10.0).roundToInt() * 10)} 米"
                }
                val remMin = max(1, ceil(safeRemDur / 60.0).toInt())
                val remTime = if (remMin >= 60) {
                    val h = remMin / 60
                    val m = remMin % 60
                    if (m == 0) "约 $h 小时" else "约 $h 小时 $m 分钟"
                } else {
                    "约 $remMin 分钟"
                }
                val turnDist = if (safeTurnDist >= 1000.0) {
                    String.format(Locale.US, "%.1f 公里", safeTurnDist / 1000.0)
                } else {
                    "${max(5, (safeTurnDist / 5.0).roundToInt() * 5)} 米"
                }
                "剩余 $remDist · $remTime · ${turnDist}后${navHudState.maneuver.shortChineseAction}"
            }
            else -> if (amapKeyConfigured) "已就绪 · 点击搜索目的地开始导航" else "请先配置您自己的高德地图 Key"
        }
}

/**
 * Process-scoped Android runtime orchestrating:
 * - Offscreen 848x480 rendering (`AndroidDashboardRenderer`) on an exact nanosecond cadence
 * - Dual-link streaming (`NinebotLinkManager`: Wi-Fi Direct P2P + Manual Wi-Fi AP) + `AndroidNinebotStreamer`
 * - Offline read-only BLE V2 (`AndroidBleTransport` + `NinebotBLETelemetryClient` + `AndroidKeystoreCredentialStore`)
 * - 50 Hz 6-axis IMU + native `LocationManager` GPS (`AndroidLocationMotionProvider`)
 * - Local HTTP/MJPEG preview server (`AndroidHttpPreviewServer`)
 * - `DashboardForegroundService` lifecycle for pocket/lock-screen riding
 */
class DashboardRuntime private constructor(private val appContext: Context) {

    companion object {
        @Volatile
        private var instance: DashboardRuntime? = null

        fun get(context: Context): DashboardRuntime =
            instance ?: synchronized(this) {
                instance ?: DashboardRuntime(context.applicationContext).also { instance = it }
            }
    }

    private val prefs = appContext.getSharedPreferences("ninebotdash_prefs", Context.MODE_PRIVATE)
    private val renderExecutor = Executors.newSingleThreadScheduledExecutor { r ->
        Thread(r, "NinebotDash-Render").apply { isDaemon = true }
    }
    private val renderLock = Any()

    val hotThemeStore = AndroidHotThemeStore(appContext)
    private val hotThemeIoExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "NinebotDash-HotThemeIO").apply { isDaemon = true }
    }
    @Volatile
    private var isHotThemeUpdateCheckRunning = false
    val themeRegistryClient: ThemeRegistryClient by lazy {
        ThemeRegistryClient(
            accelerator = GitAccelerator(loadStoredGitAccelerationConfig()),
            cacheDirectory = File(appContext.cacheDir, "theme_registry_cache")
        )
    }

    private val renderer = AndroidDashboardRenderer(appContext, hotThemeStore = hotThemeStore)
    val wallpaperStore = AndroidCustomWallpaperStore(appContext)
    private val wallpaperIoExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "NinebotDash-WallpaperIO").apply { isDaemon = true }
    }
    private val wallpaperLoadGeneration = AtomicLong(0L)
    @Volatile
    private var activeWallpaperThemeId: String? = null
    @Volatile
    private var activeWallpaperPresentation: WallpaperPresentation = WallpaperPresentation()
    private val simulator = DemoRideSimulator()
    private val displayAnimator = DisplayTelemetryAnimator()
    private val nitroEngine = NitroBoostEngine()
    private var wasNitroActive = false
    private val frameGate = DashboardFrameGate(idleKeepaliveInterval = 0.5)
    private val batteryResolver = BatteryTelemetryResolver()

    val linkManager = NinebotLinkManager(appContext)
    private val tupoozWifiConnector = TupoozWifiConnector(appContext)
    private val tupoozP2pConnector = TupoozP2pConnector(appContext)
    private val streamer = AndroidNinebotStreamer(appContext)
    private val previewServer = AndroidHttpPreviewServer()
    private val sensorProvider = AndroidLocationMotionProvider(appContext)
    private val logStore = DiagnosticLogStore(maxEntries = 1500)
    private val credentialStore = AndroidKeystoreCredentialStore(appContext)
    private val bleTransport = AndroidBleTransport(appContext)
    private val bleTransportSwitch = NinebotBLETransportSwitch(bleTransport)
    private val bleClient = NinebotBLETelemetryClient(
        transport = bleTransportSwitch.telemetryPort,
        clockSec = { uptimeSec() }
    )
    private val blePairingClient = NinebotBLEPairingClient(
        transport = bleTransportSwitch.pairingPort,
        clockSec = { uptimeSec() }
    )
    private val externalControllerClient = ExternalControllerBLEClient(
        transport = bleTransport.controllerChannel,
        clockSec = { uptimeSec() }
    )
    private val smartBMSClient = SmartBMSBLEClient(
        transport = bleTransport.bmsChannel,
        clockSec = { uptimeSec() }
    )

    private class AccessoryScanBatcher(
        private val scheduler: java.util.concurrent.ScheduledExecutorService,
        private val onPublish: (AccessoryScanSnapshot) -> Unit
    ) {
        private val lock = Any()
        private var results: AccessoryScanResults? = null
        private var pendingUpdate: ScheduledFuture<*>? = null

        fun start(matching: (BLEDiscoveredDevice) -> Boolean) {
            val initial = synchronized(lock) {
                if (results != null) return
                val fresh = AccessoryScanResults(matching)
                results = fresh
                fresh.snapshot()
            }
            onPublish(initial)
        }

        fun stop() {
            synchronized(lock) {
                pendingUpdate?.cancel(false)
                pendingUpdate = null
                results = null
            }
        }

        fun receive(device: BLEDiscoveredDevice) {
            synchronized(lock) {
                val active = results ?: return
                if (!active.record(device) || pendingUpdate != null) return
                pendingUpdate = scheduler.schedule({
                    val snap = synchronized(lock) {
                        pendingUpdate = null
                        results?.snapshot()
                    } ?: return@schedule
                    onPublish(snap)
                }, 350L, TimeUnit.MILLISECONDS)
            }
        }
    }

    private val controllerDeviceScan by lazy {
        AccessoryScanBatcher(renderExecutor) { snap ->
            _uiState.update { it.copy(controllerScanSnapshot = snap) }
        }
    }

    private val bmsDeviceScan by lazy {
        AccessoryScanBatcher(renderExecutor) { snap ->
            _uiState.update { it.copy(bmsScanSnapshot = snap) }
        }
    }

    private val _uiState = MutableStateFlow(loadInitialUiState())
    val uiState: StateFlow<DashboardUiState> = _uiState.asStateFlow()

    // Isolated preview bitmap flow so 15–30 FPS frames only recompose the bezel canvas
    private val _previewBitmap = MutableStateFlow<Bitmap?>(null)
    val previewBitmap: StateFlow<Bitmap?> = _previewBitmap.asStateFlow()

    @Volatile
    private var appForeground = true
    private val uiLogFlushScheduled = AtomicBoolean(false)
    @Volatile
    private var uiLogsDirtyInBackground = false
    private val powerStateLock = Any()
    private val renderTimerLock = Any()
    private var renderTimer: ScheduledFuture<*>? = null
    private var renderPaused = false
    @Volatile
    private var wasStreamerReady = false
    private var configuredRenderFps = 15
    @Volatile
    private var phoneDashboardProfile: DashScreenProfile? = null
    private var lastTickUptime = uptimeSec()
    private var lastNotifStatusText: String? = null
    private var lastNotifModelTitle: String? = null
    private var lastNotifUptimeSec: Double = Double.NEGATIVE_INFINITY
    private var lastHttpPreviewEncodeUptime = 0.0
    private var lastHttpStatusUpdateUptime = 0.0
    private var cachedLocalIp = AndroidNetworkAddress.preferredIPv4()
    private var lastLocalIpRefreshUptime = 0.0
    private var lastBatteryPollUptime = 0.0
    private var cachedBatteryLevel = 0.85
    private var cachedBatteryCharging = false
    private var lastReportedSource: TelemetrySource? = null
    private var lastReportedBattery: ResolvedBatteryState? = null
    @Volatile
    private var latestXiaohaReadingRef: XiaohaBatteryReading? = null
    private var lastBleDiagLogUptime = 0.0
    private var lastBleFallbackDiagUptime = 0.0
    private var lastNinebotYieldMode = false
    @Volatile
    private var bleGearDiagnosticProbeActive = false
    private val gearPollingSyncLock = Any()
    private var lastAppliedGearPollingMode: NinebotGearPollingMode? = null
    private val bleSpeedHistory = ArrayList<Double>(64)
    private var lastBleHistoryUptime = 0.0
    @Volatile
    private var lastRenderedSnapshot: TelemetrySnapshot? = null
    @Volatile
    private var lastRenderedSnapshotUptime: Double = Double.NEGATIVE_INFINITY
    @Volatile
    private var userManuallyStoppedP2pKey: String? = null
    @Volatile
    private var stoppedByDashboardExitP2pKey: String? = null
    @Volatile
    private var confirmedPowerOffSinceDashboardExit: Boolean = false
    @Volatile
    private var autoTriggeredP2pKey: String? = null
    @Volatile
    private var lastObservedDisStatusRaw: Int? = null
    @Volatile
    private var lastObservedVehiclePoweredOn: Boolean? = null
    @Volatile
    private var lastObservedVehicleSn: String? = null
    private val idle5013ProbeExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "NinebotDash-Idle5013").apply { isDaemon = true }
    }
    @Volatile
    private var lastIdle5013ProbeUptime: Double = 0.0
    @Volatile
    private var lastIdle5013Reachable: Boolean? = null
    private var idle5013Counter: Long = 9000L
    @Volatile
    private var wasStreamHeartbeatConnected: Boolean = false
    private val streamLifecycleLock = Any()
    private val streamStartGenCounter = AtomicLong(0L)
    @Volatile
    private var activeStreamStartGen: Long = 0L
    @Volatile
    private var pendingStreamStartAfterP2pReconnect: Boolean = false
    @Volatile
    private var pendingAutoP2pTriggeredByBle: Boolean = false
    @Volatile
    private var userCancelledBleAutoP2p: Boolean = false
    @Volatile
    private var lastBleTriggeredP2pAutoUptime: Double = Double.NEGATIVE_INFINITY
    @Volatile
    private var userStoppedZeehoAutoCast: Boolean = false
    @Volatile
    private var zeehoPauseClearsOnDisconnect: Boolean = false
    @Volatile
    private var pendingZeehoAutoReconnect: Boolean = false
    private val streamP2pRecoveryLock = Any()
    private var streamP2pRecoveryRunnable: Runnable? = null
    @Volatile
    private var streamP2pRecoveryAttempt: Int = 0
    @Volatile
    private var userCancelledStreamP2pRecovery: Boolean = false
    @Volatile
    private var needsTftReopenAfterP2pRecovery: Boolean = false
    private val autoWakeDelayLock = Any()
    private val vehicleBootGuard = NinebotVehicleBootGuard()
    private var autoCastDelayRunnable: Runnable? = null
    private var autoCastDelayTargetKey: String? = null
    private var autoCastDelayTargetUptime: Double = Double.NEGATIVE_INFINITY
    private var autoCastDelayEpoch: Long = 0L
    private var autoBleP2pDelayRunnable: Runnable? = null
    private var autoBleP2pDelayTargetUptime: Double = Double.NEGATIVE_INFINITY
    private var autoBleP2pDelayEpoch: Long = 0L
    @Volatile
    private var lastManualStreamStartUptime: Double = Double.NEGATIVE_INFINITY
    @Volatile
    private var userManuallyDisconnectedBle: Boolean = false
    @Volatile
    private var autoBleConnectInFlight: Boolean = false
    @Volatile
    private var disableDemoOnceBleConnects: Boolean = false
    @Volatile
    private var disableDemoOnceControllerConnects: Boolean = false
    private val updateCheckExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "NinebotDash-UpdateCheck").apply { isDaemon = true }
    }
    @Volatile
    private var isUpdateCheckRunning: Boolean = false

    private val mainHandler = Handler(Looper.getMainLooper())
    private var tupoozAutoCastRunnable: Runnable? = null
    @Volatile
    private var tupoozAutoCastArmed: Boolean = true
    private var lastTupoozAutoCastAttemptMs: Long = 0L
    private val navSearchExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "NinebotDash-NavSearch").apply { isDaemon = true }
    }
    private val navRouteExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "NinebotDash-NavRoute").apply { isDaemon = true }
    }
    private val amapClient = AmapWebServiceClient(
        timeoutMs = 10_000,
        connectionOpener = { url -> AndroidDarkMapTileManager.openInternetConnection(appContext, url) }
    )
    private val navEngine = CyclingNavigationEngine()
    private val voiceCoach = NavigationVoiceCoach(appContext) { msg -> appendLog(msg, "VOICE") }
    private val weatherExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "NinebotDash-Weather").apply { isDaemon = true }
    }
    /** Amap weather + rain alert (Spec §5.2); reuses the rider's navigation Amap Key. */
    private val weatherService = AmapWeatherService(
        fetchText = { path, params -> amapClient.httpGetText(path, params) },
        wallClockSec = { System.currentTimeMillis() / 1000.0 },
        localHour = { java.util.Calendar.getInstance().get(java.util.Calendar.HOUR_OF_DAY) }
    )
    /** Demo-mode rain alert anchor so the shared banner can be previewed without a Key. */
    private var demoWeatherSinceSec: Double = 0.0
    private val darkMapTiles = AndroidDarkMapTileManager(appContext)
    @Volatile
    private var storedAmapKey: String = ""
    @Volatile
    private var isReroutingInFlight: Boolean = false
    @Volatile
    private var activeDestinationPoi: NavigationPOI? = null
    private val navSessionId = AtomicLong(0L)
    private val navRouteRequestId = AtomicLong(0L)
    private val navCandidateRequestId = AtomicLong(0L)
    private val navSearchRequestId = AtomicLong(0L)
    private val amapKeyMutationId = AtomicLong(0L)
    @Volatile
    private var activeRouteFuture: Future<*>? = null
    @Volatile
    private var activeCandidateFuture: Future<*>? = null
    @Volatile
    private var activeSearchFuture: Future<*>? = null
    @Volatile
    private var activeKeyValidationFuture: Future<*>? = null
    private var lastReportedNavUptime: Double = 0.0
    private var lastReportedNavStatus: NavigationStatus? = null

    init {
        if (_uiState.value.linkMode != linkManager.mode.value) {
            linkManager.setMode(_uiState.value.linkMode)
        }
        sensorProvider.imuFusionEnabled = _uiState.value.imuFusionEnabled
        sensorProvider.gpsInternalLagSeconds = _uiState.value.gpsLagCompensationSec

        loadStoredBleConfig()
        loadStoredNavigationConfig()
        navEngine.setNorthUp(_uiState.value.navNorthUp)
        voiceCoach.isEnabled = _uiState.value.navVoiceEnabled
        voiceCoach.volume = _uiState.value.navVoiceVolume
        voiceCoach.speechRate = _uiState.value.navVoiceRate
        voiceCoach.density = _uiState.value.navVoiceDensity
        darkMapTiles.onLog = { msg -> appendLog(msg, "NAV") }
        externalControllerClient.updateConfig(_uiState.value.externalControllerConfig)
        smartBMSClient.updateConfig(_uiState.value.bmsConfig)
        setupCallbacks()
        setupTupoozP2pCallbacks()
        bleClient.configureTFTProjection(
            enabled = _uiState.value.hasEverConnectedBle && _uiState.value.bleProjectionTriggerEnabled,
            mode = _uiState.value.bleProjectionMode
        )
        syncTFTNaviThemeToBleClient(forceSend = false)
        bleClient.setNitroPollingEnabled(
            enabled = _uiState.value.nitroEnabled && _uiState.value.nitroMode != NitroTriggerMode.ALGORITHM_ONLY
        )
        syncGearPollingModeToBleClient()
        syncActiveThemeWallpaperToRenderer()
        applyXiaohaScannerConfig()
        streamer.setPowerSavingEnabled(_uiState.value.powerSavingEnabled)
        syncBrandP2pManagers()
        observeP2pState()
        observeTupoozP2pState()
        logEnvironmentSnapshot("应用启动")
        sensorProvider.start()
        if (_uiState.value.httpPreviewEnabled) {
            startPreviewServer()
        }
        startRenderTimer(_uiState.value.targetFps)
        syncBackgroundPowerState()
        checkForUpdates(manual = false)
        checkHotThemeUpdates(manual = false)
        syncTupoozAutoCast()
    }

    private fun loadStoredGitAccelerationConfig(): GitAccelerationConfig {
        val raw = prefs.getString("nd_git_accel_config", null)?.takeIf { it.isNotBlank() } ?: return GitAccelerationConfig()
        return runCatching {
            GitAccelerationConfig.fromJsonMap(MiniJson.parseObject(raw))
        }.getOrDefault(GitAccelerationConfig())
    }

    private fun loadInitialUiState(): DashboardUiState {
        val gitAccelCfg = loadStoredGitAccelerationConfig()
        val installedHot = hotThemeStore.installedThemes()
        val restoredSelection = ThemeSelection.fromSaved(prefs.getString("nd_theme", null)) {
            hotThemeStore.isInstalled(it)
        }
        val theme = restoredSelection.builtinThemeOrNull ?: DashboardTheme.CYBER_SPORT
        val activeDesc = hotThemeStore.descriptorFor(restoredSelection)
        val allDescs = hotThemeStore.allDescriptors()
        val favoriteIds = ThemeFavorites.decodeIds(prefs.getString(ThemeFavorites.STORAGE_KEY, null))
        val favoriteThemes = favoriteIds.mapNotNull { DashboardTheme.fromRaw(it) }.toSet()
        val demo = prefs.getBoolean("nd_demo", false)
        val hasSeenWelcome = prefs.getBoolean("nd_has_seen_welcome_guide_v1", false)
        val showWelcome = !hasSeenWelcome
        val showWhatsNew = WhatsNewPolicy.shouldPresentOnLaunch(
            hasSeenWelcome = hasSeenWelcome,
            lastSeenKey = prefs.getString(WhatsNewPolicy.SEEN_RELEASE_KEY_STORAGE_KEY, null),
            currentKey = WhatsNewCatalog.current.releaseKey
        )
        val storedLinkMode = LinkMode.fromId(prefs.getString("nd_link_mode", LinkMode.WIFI_DIRECT_P2P.id))
        val dashboardModel = NinebotDashboardModel.fromRaw(prefs.getString("nd_dashboard_model", NinebotDashboardModel.FIVE_INCH.rawValue))
        val linkMode = if (dashboardModel.brand == DashboardBrand.TUPOOZ && storedLinkMode == LinkMode.WIFI_DIRECT_P2P) {
            LinkMode.WIFI_MANUAL_IP
        } else {
            storedLinkMode
        }
        val targetIp = prefs.getString("nd_target_ip", null)?.takeIf { it.isNotBlank() } ?: dashboardModel.defaultIp
        val tupoozHotspotSsid = prefs.getString("nd_tupooz_ssid", TupoozWifiConnector.DEFAULT_SSID)
            ?.takeIf { it.isNotBlank() } ?: TupoozWifiConnector.DEFAULT_SSID
        val tupoozHotspotPassword = prefs.getString("nd_tupooz_password", TupoozWifiConnector.DEFAULT_PASSWORD) ?: ""
        val tupoozHotspotHidden = prefs.getBoolean("nd_tupooz_hidden", true)
        val tupoozHotspotBand = prefs.getString("nd_tupooz_band", TupoozWifiConnector.BAND_5G) ?: TupoozWifiConnector.BAND_5G
        val tupoozAutoCastEnabled = prefs.getBoolean("nd_tupooz_auto_cast", true)
        val httpPort = prefs.getInt("nd_http_port", 9888).coerceIn(1024, 65535)
        val maxSelectableFps = dashboardModel.availableFpsOptions.last()
        val fps = prefs.getInt("nd_fps", 15).coerceIn(12, maxSelectableFps)
        val imuFusion = prefs.getBoolean("nd_imu_fusion", true)
        val weatherAlert = prefs.getBoolean("nd_weather_alert", true)
        val phoneDashHiDPI = prefs.getBoolean("nd_phone_dash_hidpi", true)
        val nitroEnabled = prefs.getBoolean("nd_nitro_enabled", false)
        val nitroMode = NitroTriggerMode.fromRaw(prefs.getString("nd_nitro_mode", NitroTriggerMode.AUTO.rawValue))
        val nitroSens = NitroSensitivity.fromRaw(prefs.getString("nd_nitro_sensitivity", NitroSensitivity.STANDARD.rawValue))
        val nitroCooldown = prefs.getBoolean("nd_nitro_cooldown", true)
        val nitroColor = NitroColorPreset.fromRaw(prefs.getString("nd_nitro_color", NitroColorPreset.PURPLE.rawValue))
        val nitroStrobeDelay = ((prefs.getFloat(
            "nd_nitro_strobe_delay_sec",
            NitroBoostConfig.DEFAULT_STROBE_DELAY_SEC.toFloat()
        ).toDouble() * 10.0).roundToInt() / 10.0).coerceIn(
            NitroBoostConfig.MIN_STROBE_DELAY_SEC,
            NitroBoostConfig.MAX_STROBE_DELAY_SEC
        )
        val gpsLag = prefs.getFloat("nd_gps_lag_comp", 1.4f).toDouble().coerceIn(0.4, 2.4)
        val maxScale = prefs.getFloat("nd_max_scale", 80f).toDouble().coerceIn(25.0, 160.0)
        val keepAlive = prefs.getBoolean("nd_keep_alive", true)
        val powerSaving = prefs.getBoolean("nd_power_saving", true)
        val httpPreviewEnabled = prefs.getBoolean("nd_http_preview_enabled", false)
        val antiPreempt = prefs.getBoolean("nd_anti_preempt", false)
        val hasEverBle = prefs.getBoolean("nd_has_ever_connected_ble", false)
        val autoCastOnP2p = if (dashboardModel.brand == DashboardBrand.ZEEHO) {
            prefs.getBoolean("nd_zeeho_auto_cast", false)
        } else if (hasEverBle) prefs.getBoolean("nd_auto_cast_on_p2p", false) else false
        val bleTftTrigger = if (hasEverBle) prefs.getBoolean("nd_ble_tft_trigger", false) else false
        val bleTftNaviTheme = if (hasEverBle) {
            NinebotTFTNaviThemeMode.fromRaw(prefs.getString("nd_ble_tft_navi_theme_mode", NinebotTFTNaviThemeMode.OFF.rawValue))
        } else {
            NinebotTFTNaviThemeMode.OFF
        }
        val bleTftMode = if (!prefs.getBoolean("nd_ble_tft_mode_v2_default01", false)) {
            prefs.edit()
                .putString("nd_ble_tft_mode", NinebotTFTProjectionMode.SIMPLE_NAVI.rawValue)
                .putBoolean("nd_ble_tft_mode_v2_default01", true)
                .apply()
            NinebotTFTProjectionMode.SIMPLE_NAVI
        } else {
            NinebotTFTProjectionMode.fromRaw(prefs.getString("nd_ble_tft_mode", NinebotTFTProjectionMode.SIMPLE_NAVI.rawValue))
        }
        val preferBle = prefs.getBoolean("nd_prefer_ble", true)
        val keepout = prefs.getBoolean("nd_keepout_guides", false)
        val batteryCfg = loadStoredBatterySettings()
        val navMode = NavigationTravelMode.fromRaw(prefs.getString("nd_nav_travel_mode", NavigationTravelMode.ELECTROBIKE.rawValue))
        val navMotoAvoidHighway = prefs.getBoolean("nd_nav_moto_avoid_highway", true)
        val navDarkMap = prefs.getBoolean("nd_nav_dark_map", true)
        val navNorthUp = prefs.getBoolean("nd_nav_north_up", false)
        val navSimpleMode = prefs.getBoolean("nd_nav_simple_mode", false)
        val navVoiceEnabled = prefs.getBoolean("nd_nav_voice_enabled", false)
        val navVoiceVolume = prefs.getFloat("nd_nav_voice_volume", 0.8f).coerceIn(0.3f, 1.0f)
        val navVoiceRate = prefs.getFloat("nd_nav_voice_rate", 0.51f).coerceIn(0.42f, 0.60f)
        val navVoiceDensity = VoiceAnnounceDensity.fromRaw(prefs.getString("nd_nav_voice_density", null))
        val extCtrlCfg = loadStoredExternalControllerConfig()
        val bmsCfg = loadStoredBmsConfig()
        val wpBuiltinSet = wallpaperStore.themesWithImage()
        val wpIdSet = buildSet {
            wpBuiltinSet.forEach { add(it.rawValue) }
            installedHot.forEach { hot ->
                if (wallpaperStore.hasImage(hot.installId, hot.manifest.resolvedCapabilities.supportsCustomWallpaper)) {
                    add(hot.installId)
                }
            }
        }
        return DashboardUiState(
            selectedTheme = theme,
            activeThemeSelection = restoredSelection,
            activeThemeDescriptor = activeDesc,
            allThemeDescriptors = allDescs,
            installedHotThemes = installedHot,
            gitAccelerationConfig = gitAccelCfg,
            favoriteThemes = favoriteThemes,
            favoriteThemeIds = favoriteIds,
            wallpaperThemesWithImage = wpBuiltinSet,
            wallpaperThemeIdsWithImage = wpIdSet,
            wallpaperConfigs = wallpaperStore.allConfigs(),
            wallpaperConfigsById = wallpaperStore.allConfigsById(),
            isDemoMode = demo,
            linkMode = linkMode,
            dashboardModel = dashboardModel,
            manualTargetIp = targetIp,
            tupoozHotspotSsid = tupoozHotspotSsid,
            tupoozHotspotPassword = tupoozHotspotPassword,
            tupoozHotspotHidden = tupoozHotspotHidden,
            tupoozHotspotBand = tupoozHotspotBand,
            tupoozAutoCastEnabled = tupoozAutoCastEnabled,
            httpPort = httpPort,
            activeHttpPort = httpPort,
            targetFps = fps,
            imuFusionEnabled = imuFusion,
            weatherAlertEnabled = weatherAlert,
            phoneDashboardHiDPIEnabled = phoneDashHiDPI,
            nitroEnabled = nitroEnabled,
            nitroMode = nitroMode,
            nitroSensitivity = nitroSens,
            nitroAlgorithmCooldownEnabled = nitroCooldown,
            nitroColorPreset = nitroColor,
            nitroStrobeDelaySec = nitroStrobeDelay,
            gpsLagCompensationSec = gpsLag,
            maxScaleKmh = maxScale,
            keepAliveEnabled = keepAlive,
            powerSavingEnabled = powerSaving,
            httpPreviewEnabled = httpPreviewEnabled,
            antiPreemptKeepalive = antiPreempt,
            hasEverConnectedBle = hasEverBle,
            autoConnectAndCastOnP2p = autoCastOnP2p,
            bleProjectionTriggerEnabled = bleTftTrigger,
            bleProjectionMode = bleTftMode,
            bleTFTNaviThemeMode = bleTftNaviTheme,
            preferBleTelemetry = preferBle,
            drawKeepoutGuides = keepout,
            localIp = AndroidNetworkAddress.preferredIPv4(),
            p2pState = linkManager.p2pManager.state.value,
            activeTelemetrySource = if (demo) TelemetrySource.DEMO else TelemetrySource.GPS_IMU,
            externalControllerConfig = extCtrlCfg,
            bmsConfig = bmsCfg,
            batterySettings = batteryCfg,
            navTravelMode = navMode,
            navMotorcycleAvoidHighway = navMotoAvoidHighway,
            navDarkMapBackdropEnabled = navDarkMap,
            navNorthUp = navNorthUp,
            navSimpleModeEnabled = navSimpleMode,
            navVoiceEnabled = navVoiceEnabled,
            navVoiceVolume = navVoiceVolume,
            navVoiceRate = navVoiceRate,
            navVoiceDensity = navVoiceDensity,
            showWelcomeNotice = showWelcome,
            showWhatsNew = showWhatsNew,
            hasFineLocationPermission = sensorProvider.hasLocationPermission(),
            hasBackgroundLocationPermission = sensorProvider.hasBackgroundLocationPermission(),
            ignoringBatteryOptimizations = isIgnoringBatteryOptimizations()
        )
    }

    private fun loadStoredExternalControllerConfig(): ExternalControllerConfig {
        val raw = prefs.getString("nd_ext_controller_config", null) ?: return ExternalControllerConfig.DEFAULT
        return runCatching {
            val j = JSONObject(raw)
            ExternalControllerConfig(
                enabled = j.optBoolean("enabled", false),
                kind = ExternalControllerKind.fromRaw(j.optString("kind", ExternalControllerKind.FARDRIVER.rawValue)),
                deviceNameHint = j.optString("deviceNameHint", ""),
                preferredDeviceID = j.optString("preferredDeviceID", "").takeIf { it.isNotBlank() },
                useControllerSpeed = j.optBoolean("useControllerSpeed", true),
                imuLeadCompensationEnabled = j.optBoolean("imuLeadCompensationEnabled", false),
                autoConnectOnStream = j.optBoolean("autoConnectOnStream", true),
                autoSyncParamsOnConnect = j.optBoolean("autoSyncParamsOnConnect", true),
                manualOverridePolePairs = j.optBoolean("manualOverridePolePairs", false),
                manualOverrideWheelCircumference = j.optBoolean("manualOverrideWheelCircumference", false),
                manualOverrideGearRatio = j.optBoolean("manualOverrideGearRatio", false),
                wheelCircumferenceMeters = j.optDouble("wheelCircumferenceMeters", 1.42),
                motorPolePairs = j.optInt("motorPolePairs", 20),
                gearRatio = j.optDouble("gearRatio", 1.0),
                speedCalibrationFactor = j.optDouble("speedCalibrationFactor", 1.0),
                lastAutoSyncedSummary = j.optString("lastAutoSyncedSummary", "").takeIf { it.isNotBlank() },
                lingboBondPassword = j.optString("lingboBondPassword", ""),
                yanxinPassword = j.optString("yanxinPassword", "")
            ).normalized()
        }.getOrElse { ExternalControllerConfig.DEFAULT }
    }

    private fun saveExternalControllerConfig(cfg: ExternalControllerConfig) {
        val j = JSONObject().apply {
            put("enabled", cfg.enabled)
            put("kind", cfg.kind.rawValue)
            put("deviceNameHint", cfg.deviceNameHint)
            put("preferredDeviceID", cfg.preferredDeviceID ?: "")
            put("useControllerSpeed", cfg.useControllerSpeed)
            put("imuLeadCompensationEnabled", cfg.imuLeadCompensationEnabled)
            put("autoConnectOnStream", cfg.autoConnectOnStream)
            put("autoSyncParamsOnConnect", cfg.autoSyncParamsOnConnect)
            put("manualOverridePolePairs", cfg.manualOverridePolePairs)
            put("manualOverrideWheelCircumference", cfg.manualOverrideWheelCircumference)
            put("manualOverrideGearRatio", cfg.manualOverrideGearRatio)
            put("wheelCircumferenceMeters", cfg.wheelCircumferenceMeters)
            put("motorPolePairs", cfg.motorPolePairs)
            put("gearRatio", cfg.gearRatio)
            put("speedCalibrationFactor", cfg.speedCalibrationFactor)
            put("lastAutoSyncedSummary", cfg.lastAutoSyncedSummary ?: "")
            put("lingboBondPassword", cfg.lingboBondPassword)
            put("yanxinPassword", cfg.yanxinPassword)
        }
        prefs.edit().putString("nd_ext_controller_config", j.toString()).apply()
    }

    private fun loadStoredBmsConfig(): BMSConfig {
        val raw = prefs.getString("nd_smart_bms_config", null) ?: return BMSConfig.DEFAULT
        return runCatching {
            val j = JSONObject(raw)
            BMSConfig(
                enabled = j.optBoolean("enabled", false),
                kind = BMSKind.fromRaw(j.optString("kind", BMSKind.AUTO.rawValue)),
                deviceNameHint = j.optString("deviceNameHint", ""),
                preferredDeviceID = j.optString("preferredDeviceID", "").takeIf { it.isNotBlank() },
                pollIntervalSec = j.optDouble("pollIntervalSec", 3.0),
                autoConnectOnStream = j.optBoolean("autoConnectOnStream", true),
                usePowerFallbackWhenNoVehicleOrController = j.optBoolean("usePowerFallbackWhenNoVehicleOrController", true),
                invertCurrentDirection = j.optBoolean("invertCurrentDirection", false),
                lanbaoMatchCode = j.optString("lanbaoMatchCode", "")
            ).normalized()
        }.getOrElse { BMSConfig.DEFAULT }
    }

    private fun saveBmsConfig(cfg: BMSConfig) {
        val j = JSONObject().apply {
            put("enabled", cfg.enabled)
            put("kind", cfg.kind.rawValue)
            put("deviceNameHint", cfg.deviceNameHint)
            put("preferredDeviceID", cfg.preferredDeviceID ?: "")
            put("pollIntervalSec", cfg.pollIntervalSec)
            put("autoConnectOnStream", cfg.autoConnectOnStream)
            put("usePowerFallbackWhenNoVehicleOrController", cfg.usePowerFallbackWhenNoVehicleOrController)
            put("invertCurrentDirection", cfg.invertCurrentDirection)
            put("lanbaoMatchCode", cfg.lanbaoMatchCode)
        }
        prefs.edit().putString("nd_smart_bms_config", j.toString()).apply()
    }

    private fun loadStoredBatterySettings(): BatterySettingsConfig = BatterySettingsConfig(
        xiaohaEnabled = prefs.getBoolean("nd_bat_xiaoha_enabled", false),
        xiaohaBoundPrefix = prefs.getString("nd_bat_xiaoha_prefix", null),
        xiaohaBoundDeviceID = prefs.getString("nd_bat_xiaoha_device_id", null),
        xiaohaScanIntervalSec = prefs.getFloat("nd_bat_xiaoha_interval", 20f).toDouble(),
        voltagePlatform = BatteryVoltagePlatform.fromRaw(prefs.getString("nd_bat_volt_platform", null)),
        batteryChemistry = BatteryChemistry.fromRaw(prefs.getString("nd_bat_chemistry", null)),
        batteryCapacityAh = prefs.getFloat("nd_bat_capacity_ah", 32f).toDouble(),
        forceVoltageSimulation = prefs.getBoolean("nd_bat_force_volt_sim", false),
        preferIntegratedSOC = prefs.getBoolean("nd_bat_prefer_integrated_soc", false)
    ).normalized()

    private fun observeP2pState() {
        // Bridge P2P StateFlow updates into DashboardUiState on a lightweight collector thread
        val collector = Executors.newSingleThreadExecutor { r ->
            Thread(r, "NinebotDash-P2pBridge").apply { isDaemon = true }
        }
        collector.execute {
            kotlinx.coroutines.runBlocking {
                linkManager.p2pManager.state.collect { p2p ->
                    val wifiWasEnabled = _uiState.value.p2pState.wifiP2pEnabled
                    _uiState.update { it.copy(p2pState = p2p) }
                    if (!wifiWasEnabled && p2p.wifiP2pEnabled) {
                        mainHandler.post { maybeAutoConnectAndCastZeeho("Wi-Fi Direct 已启用") }
                    }
                }
            }
        }
    }

    private fun observeTupoozP2pState() {
        val collector = Executors.newSingleThreadExecutor { r ->
            Thread(r, "NinebotDash-TupoozP2pBridge").apply { isDaemon = true }
        }
        collector.execute {
            kotlinx.coroutines.runBlocking {
                tupoozP2pConnector.state.collect { p2p ->
                    _uiState.update { ui ->
                        val linked = p2p.isConnected || p2p.isConnecting || p2p.isDiscovering
                        ui.copy(
                            tupoozP2pState = p2p,
                            tupoozWifiState = if (linked) {
                                TupoozWifiConnector.State(
                                    isConnecting = p2p.isConnecting || p2p.isDiscovering,
                                    isConnected = p2p.isConnected,
                                    message = p2p.statusText
                                )
                            } else {
                                ui.tupoozWifiState
                            }
                        )
                    }
                }
            }
        }
    }

    private var loggedBatteryOptLockHint = false

    fun isIgnoringBatteryOptimizations(): Boolean {
        val pm = appContext.getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return false
        return runCatching { pm.isIgnoringBatteryOptimizations(appContext.packageName) }.getOrDefault(false)
    }

    fun refreshBatteryOptimizationState() {
        val ignoring = isIgnoringBatteryOptimizations()
        if (_uiState.value.ignoringBatteryOptimizations != ignoring) {
            _uiState.update { it.copy(ignoringBatteryOptimizations = ignoring) }
        }
    }

    fun setAppForeground(foreground: Boolean) {
        val changed = appForeground != foreground
        appForeground = foreground
        syncBackgroundPowerState()
        if (foreground) {
            if (uiLogsDirtyInBackground) {
                flushLogsToUiStateImmediate()
            }
            refreshLocalIp()
            refreshBatteryOptimizationState()
            refreshLocationPermissionState(upgradeRunningServiceIfNeeded = true)
            maybeAutoCastTupooz("应用进入前台")
            maybeAutoConnectBleOnForeground("应用进入前台")
            maybeAutoConnectAndCastZeeho("应用进入前台")
            val cur = _uiState.value
            if (cur.dashboardModel.brand == DashboardBrand.NINEBOT &&
                cur.isStreamingToNinebot &&
                cur.linkMode == LinkMode.WIFI_DIRECT_P2P &&
                !cur.p2pState.isGroupFormed &&
                !cur.streamStats.isConnected &&
                !cur.p2pState.isConnecting
            ) {
                cancelStreamP2pRecovery(resetAttempt = true)
                scheduleStreamP2pRecovery("应用回到前台恢复直连", immediate = true)
            }
        } else {
            val ignoringNow = isIgnoringBatteryOptimizations()
            if (_uiState.value.ignoringBatteryOptimizations != ignoringNow) {
                _uiState.update { it.copy(ignoringBatteryOptimizations = ignoringNow) }
            }
            val cur = _uiState.value
            if (changed && cur.isStreamingToNinebot) {
                appendLog(
                    "应用切入后台/锁屏（投屏保持运行，省电模式=${if (cur.powerSavingEnabled) "开" else "关"}，电池无限制=${if (ignoringNow) "已开启" else "未开启"}）",
                    "SYS"
                )
                if (!ignoringNow && !loggedBatteryOptLockHint) {
                    loggedBatteryOptLockHint = true
                    appendLog(
                        "⚠️ 当前未开启「关闭电池优化（后台无限制）」，锁屏装兜骑行时可能被系统省电冻结导致画面卡住；建议在设置页点「关闭电池优化」设为无限制",
                        "SYS"
                    )
                }
            }
            if (!cur.isStreamingToNinebot &&
                !cur.p2pState.isGroupFormed &&
                cur.p2pState.isDiscovering &&
                !cur.p2pState.isConnecting &&
                !pendingStreamStartAfterP2pReconnect &&
                !linkManager.p2pManager.hasPendingAutoReconnect
            ) {
                linkManager.p2pManager.stopDiscovery()
                appendLog("应用切入后台，已暂停 Wi-Fi Direct 设备搜索", "P2P")
            }
            if (autoBleConnectInFlight && !cur.bleState.isConnected && !cur.isStreamingToNinebot) {
                autoBleConnectInFlight = false
                bleClient.disconnect()
                appendLog("应用切入后台且尚未连上车辆，已暂停前台自动蓝牙搜索", "BLE")
            }
        }
    }

    private fun syncBackgroundPowerState() {
        synchronized(powerStateLock) {
            val state = _uiState.value
            val isFg = appForeground
            val isStreaming = state.isStreamingToNinebot
            val hasHttpClients = previewServer.hasActiveStreamClients
            val streamerReady = isStreaming && streamer.acceptsVideoFrames

            val needRender = BackgroundPowerPolicy.shouldRunRenderLoop(
                appForeground = isFg,
                isStreaming = isStreaming,
                streamerAcceptsVideoFrames = streamerReady,
                hasHttpStreamClients = hasHttpClients
            )
            setRenderPaused(!needRender)

            if (BackgroundPowerPolicy.shouldPauseSensorsInBackground(
                    appForeground = isFg,
                    isStreaming = isStreaming,
                    hasHttpStreamClients = hasHttpClients,
                    powerSavingEnabled = state.powerSavingEnabled
                )
            ) {
                sensorProvider.pauseForBackground()
            } else {
                sensorProvider.resumeFromBackgroundIfNeeded()
            }

            val bleStandby = BackgroundPowerPolicy.shouldUseBleBackgroundStandby(
                appForeground = isFg,
                isStreaming = isStreaming,
                hasHttpStreamClients = hasHttpClients,
                powerSavingEnabled = state.powerSavingEnabled
            )
            bleClient.setBackgroundStandbyMode(bleStandby)
            externalControllerClient.setBackgroundStandbyMode(bleStandby)
            smartBMSClient.setBackgroundStandbyMode(bleStandby)
            val pauseXiaoha = !isFg && !hasHttpClients && (!isStreaming || (state.powerSavingEnabled && !streamerReady))
            bleTransport.setAppBackgroundState(
                inBackground = !isFg,
                pauseXiaoha = pauseXiaoha,
                allowBackgroundConnectScan = !bleStandby,
                lowPowerConnectionPriority = bleStandby
            )
        }
    }

    fun onPermissionsUpdated() {
        val prevFine = _uiState.value.hasFineLocationPermission
        val prevBg = _uiState.value.hasBackgroundLocationPermission
        sensorProvider.onPermissionGranted()
        refreshBatteryOptimizationState()
        refreshLocationPermissionState(upgradeRunningServiceIfNeeded = !prevFine || !prevBg)
        linkManager.p2pManager.refreshConnectionInfo()
        applyXiaohaScannerConfig()
        syncTupoozAutoCast()
        maybeAutoCastTupooz("权限已授予")
        maybeAutoConnectBleOnForeground("权限已授予")
        maybeAutoConnectAndCastZeeho("权限已授予")
    }

    fun refreshLocationPermissionState(upgradeRunningServiceIfNeeded: Boolean = false) {
        val hasFine = sensorProvider.hasLocationPermission()
        val hasBg = sensorProvider.hasBackgroundLocationPermission()
        val prev = _uiState.value
        val changed = (prev.hasFineLocationPermission != hasFine || prev.hasBackgroundLocationPermission != hasBg)
        if (changed) {
            _uiState.update {
                it.copy(
                    hasFineLocationPermission = hasFine,
                    hasBackgroundLocationPermission = hasBg
                )
            }
        }
        if (hasFine) {
            sensorProvider.onPermissionGranted()
        }
        // If location permission was granted/upgraded after streaming already started (or a
        // background-started FGS had to drop LOCATION), re-issue startForeground in the foreground
        // so Android 14+ promotes the running FGS to include FOREGROUND_SERVICE_TYPE_LOCATION.
        if (upgradeRunningServiceIfNeeded &&
            hasFine &&
            appForeground &&
            prev.isStreamingToNinebot &&
            prev.keepAliveEnabled &&
            (changed || !DashboardForegroundService.lastStartedWithLocation)
        ) {
            DashboardForegroundService.start(
                appContext,
                "NinebotDash 正在投屏到${prev.dashboardModel.shortActionTitle}"
            )
        }
    }

    fun hasPromptedBackgroundLocation(): Boolean =
        prefs.getBoolean("nd_bg_loc_prompted_v1", false)

    fun markBackgroundLocationPrompted() {
        prefs.edit().putBoolean("nd_bg_loc_prompted_v1", true).apply()
    }

    // MARK: - Settings Mutators

    fun selectThemeSelection(selection: ThemeSelection) {
        val resolved = when (selection) {
            is ThemeSelection.Builtin -> selection
            is ThemeSelection.Hot -> if (hotThemeStore.isInstalled(selection.installId)) selection else ThemeSelection.Builtin(DashboardTheme.CYBER_SPORT)
        }
        prefs.edit().putString("nd_theme", resolved.storageKey).apply()
        val updMap = _uiState.value.availableHotThemeUpdates
        val desc = when (resolved) {
            is ThemeSelection.Builtin -> AnyThemeDescriptor.fromBuiltin(resolved.theme)
            is ThemeSelection.Hot -> hotThemeStore.installedTheme(resolved.installId)?.let {
                val u = updMap[it.installId]?.version
                AnyThemeDescriptor.fromHot(it, hasUpdate = u != null, availableUpdateVersion = u)
            } ?: AnyThemeDescriptor.fromBuiltin(DashboardTheme.CYBER_SPORT)
        }
        _uiState.update { cur ->
            cur.copy(
                selectedTheme = resolved.builtinThemeOrNull ?: cur.selectedTheme,
                activeThemeSelection = resolved,
                activeThemeDescriptor = desc
            )
        }
        syncActiveThemeWallpaperToRenderer()
        syncGearPollingModeToBleClient()
        syncTFTNaviThemeToBleClient(forceSend = false)
    }

    fun selectTheme(theme: DashboardTheme) {
        selectThemeSelection(ThemeSelection.Builtin(theme))
    }

    fun updateGitAccelerationConfig(config: GitAccelerationConfig) {
        prefs.edit().putString("nd_git_accel_config", MiniJson.stringify(config.toJsonMap())).apply()
        themeRegistryClient.accelerator.config = config
        themeRegistryClient.accelerator.healthTracker.reset()
        _uiState.update { it.copy(gitAccelerationConfig = config) }
    }

    suspend fun probeGitAccelerationNodes(): List<AccelerationNodeProbeResult> =
        withContext(Dispatchers.IO) {
            themeRegistryClient.accelerator.probeAccelerationNodes()
        }

    suspend fun refreshThemeRegistry(force: Boolean = false): RegistryFetchResult {
        val res = withContext(Dispatchers.IO) {
            themeRegistryClient.fetchRegistryIndex(forceRefresh = force)
        }
        val updates = ThemeRegistryClient.availableUpdates(hotThemeStore.installedThemes(), res.index)
        val merged = LinkedHashMap(_uiState.value.availableHotThemeUpdates)
        val registryIds = res.index.themes.map { it.installId }.toSet()
        for (id in registryIds) {
            val upd = updates[id]
            if (upd != null) merged[id] = upd else merged.remove(id)
        }
        refreshHotThemeCatalogState(updatesOverride = merged)
        return res
    }

    fun dismissHotThemeUpdateBanner() {
        _uiState.update { it.copy(hotThemeUpdateBannerDismissed = true) }
    }

    fun checkHotThemeUpdates(manual: Boolean = false) {
        if (isHotThemeUpdateCheckRunning) return
        val installed = hotThemeStore.installedThemes()
        val hasOnlineThemes = installed.any {
            it.sourceKind == com.zyfzsi.ninebotdash.core.hottheme.HotThemeSourceKind.REGISTRY ||
                it.sourceKind == com.zyfzsi.ninebotdash.core.hottheme.HotThemeSourceKind.GIT
        }
        if (!manual && !hasOnlineThemes) return
        isHotThemeUpdateCheckRunning = true
        hotThemeIoExecutor.execute {
            try {
                val updates = themeRegistryClient.checkInstalledThemeUpdates(installed, forceRefresh = true)
                val prevKeys = _uiState.value.availableHotThemeUpdates.keys
                refreshHotThemeCatalogState(updatesOverride = updates)
                if (updates.isNotEmpty()) {
                    if (manual || updates.keys != prevKeys) {
                        _uiState.update { it.copy(hotThemeUpdateBannerDismissed = false) }
                    }
                    val summary = updates.values
                        .sortedBy { it.name.lowercase() }
                        .joinToString("、") { "${it.name} v${it.version}" }
                    appendLog("发现 ${updates.size} 个热加载主题有更新：$summary", "UPD")
                } else if (manual) {
                    appendLog("已安装的热加载主题均已是最新版本", "UPD")
                }
            } catch (_: Throwable) {
            } finally {
                isHotThemeUpdateCheckRunning = false
            }
        }
    }

    private fun installRegistryEntryBlocking(
        entry: ThemeRegistryEntry,
        activate: Boolean
    ): InstalledHotTheme {
        val downloaded = themeRegistryClient.downloadTheme(entry)
        val installed = hotThemeStore.installFromFileMap(
            files = downloaded.files,
            sourceKind = downloaded.sourceKind,
            sourceUrl = downloaded.sourceUrl,
            ownerSlug = downloaded.ownerSlug,
            subpath = downloaded.subpath,
            originSubpath = downloaded.originSubpath,
            sourceRef = downloaded.sourceRef,
            commitSha = downloaded.commitSha,
            overrideInstallId = downloaded.overrideInstallId
        )
        synchronized(renderLock) {
            renderer.evictHotThemeSprites(installed.installId)
        }
        val nextUpdates = _uiState.value.availableHotThemeUpdates - installed.installId
        refreshHotThemeCatalogState(updatesOverride = nextUpdates)
        if (activate) {
            selectThemeSelection(ThemeSelection.Hot(installed.installId))
        }
        appendLog("已从官方市场更新/安装热加载主题「${installed.manifest.name}」v${installed.manifest.version}（节点：${downloaded.usedNodeName}）", "SYS")
        return installed
    }

    private fun updateInstalledHotThemeBlocking(installId: String): InstalledHotTheme? {
        val entry = _uiState.value.availableHotThemeUpdates[installId] ?: return null
        val shouldActivate = (_uiState.value.activeThemeSelection == ThemeSelection.Hot(installId))
        if (entry.commitSha.isEmpty()) {
            val result = themeRegistryClient.importFromUrl(
                entry.repo,
                entry.subpath.takeIf { it.isNotEmpty() }
            )
            if (result is GitImportResult.Package) {
                val downloaded = result.downloaded
                val installed = hotThemeStore.installFromFileMap(
                    files = downloaded.files,
                    sourceKind = downloaded.sourceKind,
                    sourceUrl = downloaded.sourceUrl,
                    ownerSlug = downloaded.ownerSlug,
                    subpath = downloaded.subpath,
                    originSubpath = downloaded.originSubpath,
                    sourceRef = downloaded.sourceRef,
                    commitSha = downloaded.commitSha,
                    overrideInstallId = downloaded.overrideInstallId
                )
                synchronized(renderLock) {
                    renderer.evictHotThemeSprites(installed.installId)
                }
                val nextUpdates = _uiState.value.availableHotThemeUpdates - installId
                refreshHotThemeCatalogState(updatesOverride = nextUpdates)
                if (shouldActivate) {
                    selectThemeSelection(ThemeSelection.Hot(installed.installId))
                }
                appendLog("已从 Git 更新热加载主题「${installed.manifest.name}」v${installed.manifest.version}（节点：${downloaded.usedNodeName}）", "UPD")
                return installed
            }
            return null
        }
        return installRegistryEntryBlocking(entry, activate = shouldActivate)
    }

    suspend fun updateInstalledHotTheme(installId: String): InstalledHotTheme? =
        withContext(Dispatchers.IO) {
            updateInstalledHotThemeBlocking(installId)
        }

    fun triggerUpdateAllHotThemes() {
        if (_uiState.value.isUpdatingHotThemes) return
        val pendingIds = _uiState.value.availableHotThemeUpdates.keys.toList()
        if (pendingIds.isEmpty()) return
        _uiState.update { it.copy(isUpdatingHotThemes = true) }
        hotThemeIoExecutor.execute {
            var succeeded = 0
            val failed = ArrayList<String>()
            try {
                for (id in pendingIds) {
                    val name = _uiState.value.availableHotThemeUpdates[id]?.name ?: id
                    try {
                        updateInstalledHotThemeBlocking(id)
                        succeeded++
                    } catch (e: Throwable) {
                        failed.add("$name（${e.message ?: "更新失败"}）")
                    }
                }
                if (failed.isEmpty()) {
                    appendLog("已完成 $succeeded 个热加载主题更新", "UPD")
                } else {
                    val msg = if (succeeded > 0) {
                        "已更新 $succeeded 个主题，以下更新失败：${failed.joinToString("；")}"
                    } else {
                        "主题更新失败：${failed.joinToString("；")}"
                    }
                    appendLog(msg, "UPD")
                    showImportedThemeNotice(msg)
                }
            } finally {
                _uiState.update { it.copy(isUpdatingHotThemes = false) }
            }
        }
    }

    suspend fun installHotThemeFromRegistry(
        entry: ThemeRegistryEntry,
        activate: Boolean = true
    ): InstalledHotTheme = withContext(Dispatchers.IO) {
        installRegistryEntryBlocking(entry, activate = activate)
    }

    suspend fun importHotThemeFromGitUrl(
        rawUrl: String,
        selectedSubpath: String? = null,
        activate: Boolean = true
    ): AndroidGitImportOutcome {
        val result = withContext(Dispatchers.IO) {
            themeRegistryClient.importFromUrl(rawUrl, selectedSubpath)
        }
        return when (result) {
            is GitImportResult.MonorepoSelection ->
                AndroidGitImportOutcome.MonorepoSelection(result.source, result.ref, result.subpaths)
            is GitImportResult.Package -> {
                val downloaded = result.downloaded
                val installed = withContext(Dispatchers.IO) {
                    hotThemeStore.installFromFileMap(
                        files = downloaded.files,
                        sourceKind = downloaded.sourceKind,
                        sourceUrl = downloaded.sourceUrl,
                        ownerSlug = downloaded.ownerSlug,
                        subpath = downloaded.subpath,
                        originSubpath = downloaded.originSubpath,
                        sourceRef = downloaded.sourceRef,
                        commitSha = downloaded.commitSha,
                        overrideInstallId = downloaded.overrideInstallId
                    )
                }
                synchronized(renderLock) {
                    renderer.evictHotThemeSprites(installed.installId)
                }
                val nextUpdates = _uiState.value.availableHotThemeUpdates - installed.installId
                refreshHotThemeCatalogState(updatesOverride = nextUpdates)
                if (activate) {
                    selectThemeSelection(ThemeSelection.Hot(installed.installId))
                }
                appendLog("已从 Git/链接导入热加载主题「${installed.manifest.name}」v${installed.manifest.version}（节点：${downloaded.usedNodeName}）", "SYS")
                AndroidGitImportOutcome.Installed(installed, downloaded.usedNodeName)
            }
        }
    }

    suspend fun importHotThemeFromUri(uri: Uri, activate: Boolean = true): InstalledHotTheme {
        val bytes = withContext(Dispatchers.IO) {
            appContext.contentResolver.openInputStream(uri)?.use { it.readBytes() }
                ?: throw IllegalArgumentException("无法读取所选主题压缩包文件")
        }
        val installed = withContext(Dispatchers.IO) {
            hotThemeStore.installFromZipData(
                zipData = bytes,
                sourceKind = com.zyfzsi.ninebotdash.core.hottheme.HotThemeSourceKind.ZIP,
                sourceUrl = uri.lastPathSegment ?: "local.ndtheme",
                ownerSlug = "local"
            )
        }
        synchronized(renderLock) {
            renderer.evictHotThemeSprites(installed.installId)
        }
        refreshHotThemeCatalogState()
        if (activate) {
            selectThemeSelection(ThemeSelection.Hot(installed.installId))
        }
        appendLog("已从本地压缩包导入热加载主题「${installed.manifest.name}」v${installed.manifest.version}", "SYS")
        return installed
    }

    fun uninstallHotTheme(installId: String) {
        val name = hotThemeStore.installedTheme(installId)?.manifest?.name ?: installId
        val wasActive = _uiState.value.activeThemeSelection == ThemeSelection.Hot(installId)
        synchronized(renderLock) {
            renderer.evictHotThemeSprites(installId)
        }
        hotThemeStore.uninstall(installId)
        wallpaperIoExecutor.execute { wallpaperStore.clearWallpaper(installId) }
        if (installId in _uiState.value.favoriteThemeIds) {
            toggleFavoriteThemeId(installId)
        }
        val nextUpdates = _uiState.value.availableHotThemeUpdates - installId
        refreshHotThemeCatalogState(updatesOverride = nextUpdates)
        if (wasActive) {
            selectThemeSelection(ThemeSelection.Builtin(DashboardTheme.CYBER_SPORT))
        }
        appendLog("已卸载热加载主题「$name」", "SYS")
    }

    fun showImportedThemeNotice(message: String) {
        _uiState.update { it.copy(pendingImportedThemeNotice = message) }
    }

    fun dismissPendingImportedThemeNotice() {
        _uiState.update { it.copy(pendingImportedThemeNotice = null) }
    }

    private fun refreshHotThemeCatalogState(
        updatesOverride: Map<String, ThemeRegistryEntry>? = null
    ) {
        val installed = hotThemeStore.installedThemes()
        val wpBuiltinIds = wallpaperStore.themesWithImage().map { it.rawValue }.toMutableSet()
        for (hot in installed) {
            if (wallpaperStore.hasImage(hot.installId, hot.manifest.resolvedCapabilities.supportsCustomWallpaper)) {
                wpBuiltinIds.add(hot.installId)
            }
        }
        _uiState.update { cur ->
            val updMap = updatesOverride ?: cur.availableHotThemeUpdates
            val updVersions = updMap.mapValues { it.value.version }
            val allDescs = hotThemeStore.allDescriptors(updVersions)
            val activeSel = cur.activeThemeSelection
            val activeDesc = allDescs.firstOrNull { it.selection == activeSel }
                ?: AnyThemeDescriptor.fromBuiltin(DashboardTheme.CYBER_SPORT)
            cur.copy(
                installedHotThemes = installed,
                availableHotThemeUpdates = updMap,
                allThemeDescriptors = allDescs,
                activeThemeDescriptor = activeDesc,
                wallpaperThemeIdsWithImage = wpBuiltinIds,
                hotThemeChangeCounter = cur.hotThemeChangeCounter + 1
            )
        }
        if (_uiState.value.activeThemeSelection is ThemeSelection.Hot) {
            syncActiveThemeWallpaperToRenderer()
        }
    }

    fun wallpaperConfigForId(themeId: String): CustomWallpaperConfig =
        (_uiState.value.wallpaperConfigsById[themeId] ?: wallpaperStore.configFor(themeId)).clamped()

    fun wallpaperConfigFor(descriptor: AnyThemeDescriptor): CustomWallpaperConfig =
        wallpaperConfigForId(descriptor.id)

    fun hasCustomWallpaperImage(descriptor: AnyThemeDescriptor): Boolean =
        descriptor.capabilities.supportsCustomWallpaper && descriptor.id in _uiState.value.wallpaperThemeIdsWithImage

    fun isCustomWallpaperActive(descriptor: AnyThemeDescriptor): Boolean =
        hasCustomWallpaperImage(descriptor) && wallpaperConfigFor(descriptor).isEnabled

    fun wallpaperConfigFor(theme: DashboardTheme): CustomWallpaperConfig =
        (_uiState.value.wallpaperConfigs[theme] ?: wallpaperStore.configFor(theme)).clamped()

    fun hasCustomWallpaperImage(theme: DashboardTheme): Boolean =
        theme.capabilities.supportsCustomWallpaper && theme in _uiState.value.wallpaperThemesWithImage

    fun isCustomWallpaperActive(theme: DashboardTheme): Boolean =
        hasCustomWallpaperImage(theme) && wallpaperConfigFor(theme).isEnabled

    suspend fun loadCustomWallpaperBitmap(descriptor: AnyThemeDescriptor): Bitmap? {
        if (!descriptor.capabilities.supportsCustomWallpaper) return null
        return withContext(Dispatchers.IO) {
            wallpaperStore.loadBitmap(descriptor.id, true)
        }
    }

    suspend fun loadCustomWallpaperBitmap(theme: DashboardTheme): Bitmap? =
        loadCustomWallpaperBitmap(AnyThemeDescriptor.fromBuiltin(theme))

    suspend fun importCustomWallpaper(
        uri: Uri,
        descriptor: AnyThemeDescriptor
    ): Result<Pair<Bitmap, CustomWallpaperConfig>> {
        val result = withContext(Dispatchers.IO) {
            wallpaperStore.saveImportedUri(appContext, uri, descriptor.id, descriptor.capabilities.supportsCustomWallpaper)
        }
        result.onSuccess { (bmp, cfg) ->
            val builtin = descriptor.selection.builtinThemeOrNull
            _uiState.update { cur ->
                cur.copy(
                    wallpaperThemesWithImage = if (builtin != null) cur.wallpaperThemesWithImage + builtin else cur.wallpaperThemesWithImage,
                    wallpaperThemeIdsWithImage = cur.wallpaperThemeIdsWithImage + descriptor.id,
                    wallpaperConfigs = if (builtin != null) cur.wallpaperConfigs + (builtin to cfg) else cur.wallpaperConfigs,
                    wallpaperConfigsById = cur.wallpaperConfigsById + (descriptor.id to cfg),
                    wallpaperChangeCounter = cur.wallpaperChangeCounter + 1
                )
            }
            if (_uiState.value.activeThemeSelection == descriptor.selection) {
                wallpaperLoadGeneration.incrementAndGet()
                applyActiveWallpaperToRenderer(bmp, descriptor.id, true, cfg)
            }
            val lumaPct = (cfg.imageLuminance * 100.0).roundToInt()
            appendLog("已为「${descriptor.displayName}」保存自定义静态壁纸（亮度 ${lumaPct}%）", "SYS")
        }
        return result
    }

    suspend fun importCustomWallpaper(
        uri: Uri,
        theme: DashboardTheme
    ): Result<Pair<Bitmap, CustomWallpaperConfig>> =
        importCustomWallpaper(uri, AnyThemeDescriptor.fromBuiltin(theme))

    fun updateCustomWallpaperConfig(
        config: CustomWallpaperConfig,
        descriptor: AnyThemeDescriptor,
        loadedBitmap: Bitmap? = null
    ) {
        if (!descriptor.capabilities.supportsCustomWallpaper) return
        val themeId = descriptor.id
        val prevRev = _uiState.value.wallpaperConfigsById[themeId]?.revision ?: 0
        val clamped = config.clamped()
        val next = clamped.copy(revision = max(prevRev + 1, clamped.revision))
        val builtin = descriptor.selection.builtinThemeOrNull
        _uiState.update { cur ->
            cur.copy(
                wallpaperConfigs = if (builtin != null) cur.wallpaperConfigs + (builtin to next) else cur.wallpaperConfigs,
                wallpaperConfigsById = cur.wallpaperConfigsById + (themeId to next),
                wallpaperChangeCounter = cur.wallpaperChangeCounter + 1
            )
        }
        wallpaperIoExecutor.execute {
            wallpaperStore.updateConfig(next, themeId, true)
        }
        if (_uiState.value.activeThemeSelection == descriptor.selection) {
            val hasImg = themeId in _uiState.value.wallpaperThemeIdsWithImage
            if (!next.isEnabled || !hasImg) {
                wallpaperLoadGeneration.incrementAndGet()
                applyActiveWallpaperToRenderer(null, null, false, next)
            } else if (loadedBitmap != null && !loadedBitmap.isRecycled) {
                wallpaperLoadGeneration.incrementAndGet()
                applyActiveWallpaperToRenderer(loadedBitmap, themeId, true, next)
            } else {
                syncActiveThemeWallpaperToRenderer()
            }
        }
    }

    fun updateCustomWallpaperConfig(
        config: CustomWallpaperConfig,
        theme: DashboardTheme,
        loadedBitmap: Bitmap? = null
    ) {
        updateCustomWallpaperConfig(config, AnyThemeDescriptor.fromBuiltin(theme), loadedBitmap)
    }

    fun clearCustomWallpaper(descriptor: AnyThemeDescriptor) {
        val themeId = descriptor.id
        val builtin = descriptor.selection.builtinThemeOrNull
        _uiState.update { cur ->
            cur.copy(
                wallpaperThemesWithImage = if (builtin != null) cur.wallpaperThemesWithImage - builtin else cur.wallpaperThemesWithImage,
                wallpaperThemeIdsWithImage = cur.wallpaperThemeIdsWithImage - themeId,
                wallpaperConfigs = if (builtin != null) cur.wallpaperConfigs - builtin else cur.wallpaperConfigs,
                wallpaperConfigsById = cur.wallpaperConfigsById - themeId,
                wallpaperChangeCounter = cur.wallpaperChangeCounter + 1
            )
        }
        wallpaperIoExecutor.execute {
            wallpaperStore.clearWallpaper(themeId)
        }
        if (_uiState.value.activeThemeSelection == descriptor.selection) {
            wallpaperLoadGeneration.incrementAndGet()
            applyActiveWallpaperToRenderer(null, null, false, CustomWallpaperConfig(isEnabled = false))
        }
        appendLog("已清除「${descriptor.displayName}」自定义壁纸，恢复纯黑背景", "SYS")
    }

    fun clearCustomWallpaper(theme: DashboardTheme) {
        clearCustomWallpaper(AnyThemeDescriptor.fromBuiltin(theme))
    }

    private fun applyActiveWallpaperToRenderer(
        bitmap: Bitmap?,
        themeId: String?,
        supportsWallpaper: Boolean,
        config: CustomWallpaperConfig
    ) {
        val valid = bitmap != null && !bitmap.isRecycled && themeId != null && supportsWallpaper && config.isEnabled
        renderer.setCustomWallpaper(if (valid) bitmap else null, if (valid) themeId else null, valid, config)
        activeWallpaperThemeId = if (valid) themeId else null
        activeWallpaperPresentation = config.toPresentation(hasImage = valid)
        renderExecutor.execute { frameGate.reset() }
    }

    private fun syncActiveThemeWallpaperToRenderer() {
        val gen = wallpaperLoadGeneration.incrementAndGet()
        val desc = _uiState.value.activeThemeDescriptor
        val targetId = desc.id
        if (!desc.capabilities.supportsCustomWallpaper || targetId !in _uiState.value.wallpaperThemeIdsWithImage) {
            applyActiveWallpaperToRenderer(null, null, false, CustomWallpaperConfig(isEnabled = false))
            return
        }
        val cfg = (_uiState.value.wallpaperConfigsById[targetId] ?: wallpaperStore.configFor(targetId)).clamped()
        if (!cfg.isEnabled) {
            applyActiveWallpaperToRenderer(null, null, false, cfg)
            return
        }
        wallpaperIoExecutor.execute {
            val decoded = wallpaperStore.loadBitmap(targetId, true)
            if (wallpaperLoadGeneration.get() != gen || _uiState.value.activeThemeDescriptor.id != targetId) {
                return@execute
            }
            val latestCfg = (_uiState.value.wallpaperConfigsById[targetId] ?: wallpaperStore.configFor(targetId)).clamped()
            if (decoded != null && latestCfg.isEnabled) {
                applyActiveWallpaperToRenderer(decoded, targetId, true, latestCfg)
            } else {
                applyActiveWallpaperToRenderer(null, null, false, latestCfg)
            }
        }
    }

    /** Temporarily enables standard gear polling while the user expands "高级车型参数" in BLE settings. */
    fun setBleGearDiagnosticProbeActive(active: Boolean) {
        if (bleGearDiagnosticProbeActive == active) return
        bleGearDiagnosticProbeActive = active
        syncGearPollingModeToBleClient()
    }

    /**
     * Resolves and applies demand-driven `DIS 0x01:0x09` polling mode ([NinebotGearPollingMode.OFF]
     * for non-gear themes; vehicle gear is strictly read from Ninebot BLE and never suppressed by external controllers).
     */
    private fun syncGearPollingModeToBleClient() {
        val state = _uiState.value
        val mode = NinebotBLETelemetryClient.resolveGearPollingMode(
            themeCapabilities = state.activeThemeDescriptor.capabilities,
            diagnosticProbeActive = bleGearDiagnosticProbeActive
        )
        val shouldApply = synchronized(gearPollingSyncLock) {
            if (lastAppliedGearPollingMode == mode) {
                false
            } else {
                lastAppliedGearPollingMode = mode
                true
            }
        }
        if (shouldApply) {
            bleClient.setGearPollingMode(mode)
        }
    }

    fun toggleFavoriteThemeId(id: String) {
        val nextIds = ThemeFavorites.togglingId(id, _uiState.value.favoriteThemeIds)
        val catalogIds = _uiState.value.allThemeDescriptors.map { it.id }
        prefs.edit().putString(ThemeFavorites.STORAGE_KEY, ThemeFavorites.encodeIds(nextIds, catalogIds)).apply()
        val nextBuiltins = nextIds.mapNotNull { DashboardTheme.fromRaw(it) }.toSet()
        _uiState.update { it.copy(favoriteThemeIds = nextIds, favoriteThemes = nextBuiltins) }
    }

    fun toggleFavoriteTheme(theme: DashboardTheme) {
        toggleFavoriteThemeId(theme.rawValue)
    }

    fun setDemoMode(enabled: Boolean) {
        prefs.edit().putBoolean("nd_demo", enabled).apply()
        _uiState.update { it.copy(isDemoMode = enabled) }
        if (enabled && (_uiState.value.isNavigationActive || activeDestinationPoi != null)) {
            stopNavigation()
        }
        if (!enabled) maybeAutoConnectAndCastZeeho("已关闭模拟骑行")
    }

    fun setDemoNavigationEnabled(enabled: Boolean) {
        _uiState.update { it.copy(demoNavigationEnabled = enabled) }
        appendLog(
            "模拟导航路线演示：${if (enabled) "已开启（触发动态组件挂载与布局重排）" else "已关闭（收起地图恢复巡航布局）"}",
            "NAV"
        )
    }

    fun setDemoTirePressureEnabled(enabled: Boolean) {
        _uiState.update { it.copy(demoTirePressureEnabled = enabled) }
        appendLog("模拟胎压胎温示例：${if (enabled) "已开启" else "已隐藏"}", "BLE")
    }

    fun dismissWelcomeNotice() {
        val editor = prefs.edit().putBoolean("nd_has_seen_welcome_guide_v1", true)
        if (WhatsNewPolicy.shouldRecordSeenOnWelcomeDismiss(
                existingSeenKey = prefs.getString(WhatsNewPolicy.SEEN_RELEASE_KEY_STORAGE_KEY, null),
                currentKey = WhatsNewCatalog.current.releaseKey
            )
        ) {
            editor.putString(WhatsNewPolicy.SEEN_RELEASE_KEY_STORAGE_KEY, WhatsNewCatalog.current.releaseKey)
        }
        editor.apply()
        _uiState.update { it.copy(showWelcomeNotice = false) }
    }

    fun reopenWelcomeNotice() {
        _uiState.update { it.copy(showWelcomeNotice = true) }
    }

    fun dismissWhatsNew() {
        prefs.edit()
            .putString(WhatsNewPolicy.SEEN_RELEASE_KEY_STORAGE_KEY, WhatsNewCatalog.current.releaseKey)
            .apply()
        _uiState.update { it.copy(showWhatsNew = false) }
    }

    fun reopenWhatsNew() {
        _uiState.update { it.copy(showWhatsNew = true) }
    }

    fun dismissUpdateBanner() {
        _uiState.update { cur ->
            cur.copy(updateCheck = cur.updateCheck.copy(bannerDismissed = true))
        }
    }

    fun checkForUpdates(manual: Boolean = false) {
        if (isUpdateCheckRunning) return
        isUpdateCheckRunning = true
        _uiState.update { cur ->
            cur.copy(
                updateCheck = cur.updateCheck.copy(
                    isChecking = true,
                    statusText = "正在检查新版本…"
                )
            )
        }
        val currentVer = BuildConfig.VERSION_NAME
        updateCheckExecutor.execute {
            try {
                val result = AppUpdateChecker.checkLatestRelease(currentVersion = currentVer)
                val latest = result.latestRelease
                if (latest != null) {
                    if (result.isUpdateAvailable) {
                        _uiState.update { cur ->
                            cur.copy(
                                updateCheck = cur.updateCheck.copy(
                                    isChecking = false,
                                    latestRelease = latest,
                                    isUpdateAvailable = true,
                                    bannerDismissed = if (manual) false else cur.updateCheck.bannerDismissed,
                                    statusText = "发现新版本 ${latest.tagName}"
                                )
                            )
                        }
                        appendLog(
                            "发现新版本 ${latest.tagName}（当前 v$currentVer，源：${latest.sourceName}），请前往 GitHub 下载：${latest.releaseUrl}",
                            "UPD"
                        )
                        UpdateNotificationHelper.showUpdateNotification(
                            context = appContext,
                            currentVersion = currentVer,
                            release = latest,
                            force = manual
                        )
                    } else {
                        _uiState.update { cur ->
                            cur.copy(
                                updateCheck = cur.updateCheck.copy(
                                    isChecking = false,
                                    latestRelease = latest,
                                    isUpdateAvailable = false,
                                    statusText = "已是最新版本 ${latest.tagName}"
                                )
                            )
                        }
                        appendLog(
                            "版本检测完成（${latest.sourceName}）：当前 v$currentVer，Git 最新 ${latest.tagName}（已是最新）",
                            "UPD"
                        )
                    }
                } else {
                    _uiState.update { cur ->
                        cur.copy(
                            updateCheck = cur.updateCheck.copy(
                                isChecking = false,
                                statusText = if (manual) "检查失败，请检查网络连接" else "暂未连网"
                            )
                        )
                    }
                    appendLog(
                        "版本检测暂未连通（${result.errorSummary ?: "网络不可用"}），可连外网后在设置页手动检查",
                        "UPD"
                    )
                }
            } finally {
                isUpdateCheckRunning = false
            }
        }
    }

    fun setLinkMode(mode: LinkMode) {
        linkManager.setMode(mode)
        _uiState.update { it.copy(linkMode = mode) }
        if (mode != LinkMode.WIFI_DIRECT_P2P) {
            cancelStreamP2pRecovery(resetAttempt = true)
            needsTftReopenAfterP2pRecovery = false
        }
        appendLog("投屏连接方式切换为：${mode.displayName}", "NINEBOT")
        if (mode != LinkMode.WIFI_DIRECT_P2P && pendingZeehoAutoReconnect) {
            cancelPendingP2pReconnect(userInitiated = false)
        }
        if (_uiState.value.isStreamingToNinebot) {
            val cur = _uiState.value
            streamer.setP2pGroupFormed(cur.p2pState.isGroupFormed)
            val endpoint = linkManager.resolveEndpoint()
            if (cur.dashboardModel.brand == DashboardBrand.ZEEHO) {
                val zeehoRoute = ZeehoPxcDiscovery.resolveStreamRoute(
                    isP2pLinkMode = endpoint.mode == LinkMode.WIFI_DIRECT_P2P,
                    isGroupFormed = cur.p2pState.isGroupFormed,
                    isGroupOwner = cur.p2pState.isGroupOwner,
                    isVerifiedDashboardGo = cur.p2pState.isVerifiedNinebotGo,
                    groupOwnerAddress = cur.p2pState.groupOwnerAddress,
                    p2pInterfaceName = cur.p2pState.interfaceName,
                    connectedPeerName = cur.p2pState.connectedDeviceName,
                    manualTargetIp = cur.manualTargetIp
                )
                zeehoRoute.ignoredUnverifiedPeerName?.let { peer ->
                    appendLog("当前 Wi-Fi Direct 直连设备（$peer）未识别为极核仪表，已忽略该 P2P 链路（仅使用普通 Wi-Fi）", "P2P")
                }
                streamer.updateRoute(
                    targetIP = zeehoRoute.targetIp.ifEmpty { cur.dashboardModel.defaultIp },
                    preferP2pInterface = zeehoRoute.preferP2pInterface,
                    preferredInterfaceName = zeehoRoute.preferredInterfaceName,
                    allowP2pInterfaceFallback = zeehoRoute.allowP2pInterfaceFallback
                )
            } else {
                val canApply = endpoint.targetIp.isNotBlank() &&
                    (endpoint.mode != LinkMode.WIFI_DIRECT_P2P || cur.p2pState.isGroupFormed)
                if (canApply) {
                    streamer.updateRoute(
                        targetIP = endpoint.targetIp,
                        preferP2pInterface = endpoint.preferP2pInterface,
                        preferredInterfaceName = endpoint.interfaceName
                    )
                } else {
                    appendLog("当前尚未建立 Wi-Fi Direct 组网，推流保持现有连接直至 P2P 就绪", "NINEBOT")
                }
            }
        }
        maybeAutoConnectAndCastZeeho("连接模式已切换")
    }

    fun setManualTargetIp(ip: String) {
        linkManager.setManualTargetIp(ip)
        _uiState.update { it.copy(manualTargetIp = ip.trim()) }
    }

    fun setTupoozHotspotSsid(ssid: String) {
        val cleaned = ssid.trim()
        prefs.edit().putString("nd_tupooz_ssid", cleaned).apply()
        _uiState.update { it.copy(tupoozHotspotSsid = cleaned) }
        syncTupoozAutoCast()
    }

    fun setTupoozHotspotPassword(password: String) {
        prefs.edit().putString("nd_tupooz_password", password).apply()
        _uiState.update { it.copy(tupoozHotspotPassword = password) }
        syncTupoozAutoCast()
    }

    fun setTupoozHotspotHidden(hidden: Boolean) {
        prefs.edit().putBoolean("nd_tupooz_hidden", hidden).apply()
        _uiState.update { it.copy(tupoozHotspotHidden = hidden) }
        syncTupoozAutoCast()
    }

    fun setTupoozHotspotBand(band: String) {
        val cleaned = band.trim().lowercase().ifEmpty { TupoozWifiConnector.BAND_AUTO }
        prefs.edit().putString("nd_tupooz_band", cleaned).apply()
        _uiState.update { it.copy(tupoozHotspotBand = cleaned) }
        syncTupoozAutoCast()
    }

    /**
     * One-tap connection to the Tupooz / 突破者 head-unit SoftAP.
     *
     * Android requires the system confirmation dialog for a new network; once the user accepts,
     * the callback waits for DHCP and starts the M12 Pro TCP stream automatically.
     */
    fun connectTupoozHotspot() {
        val current = _uiState.value
        if (current.dashboardModel.brand != DashboardBrand.TUPOOZ) {
            appendLog("请先在仪表尺寸中选择突破者 M12 Pro，再连接车机", "TUPOOZ")
            return
        }
        if (!TupoozP2pConnector.hasPermissions(appContext)) {
            _uiState.update {
                it.copy(tupoozWifiState = TupoozWifiConnector.State(message = "请先授予附近 Wi-Fi / 定位权限"))
            }
            appendLog("连接突破者车机需要附近 Wi-Fi 与定位权限", "TUPOOZ")
            return
        }
        if (current.linkMode != LinkMode.WIFI_MANUAL_IP) {
            linkManager.setMode(LinkMode.WIFI_MANUAL_IP)
            _uiState.update { it.copy(linkMode = LinkMode.WIFI_MANUAL_IP) }
        }
        tupoozAutoCastArmed = true
        lastTupoozAutoCastAttemptMs = 0L
        syncBrandP2pManagers()
        syncTupoozAutoCast()
        val p2p = tupoozP2pConnector.state.value
        if (p2p.isConnected) {
            val ip = p2p.groupOwnerAddress
            if (!ip.isNullOrBlank() && ip != _uiState.value.manualTargetIp) {
                linkManager.setManualTargetIp(ip)
                _uiState.update { it.copy(manualTargetIp = ip) }
            }
            appendLog("突破者 Wi-Fi Direct 已连接，直接开始投屏", "TUPOOZ")
            refreshLocalIp()
            if (!_uiState.value.isStreamingToNinebot) {
                startNinebotStreaming(forceUnverifiedP2p = true, isAutoInitiated = true)
            }
            return
        }
        appendLog("通过 Wi-Fi Direct 搜索并连接突破者车机…", "TUPOOZ")
        tupoozP2pConnector.connectSavedOrDiscover()
    }

    fun disconnectTupoozHotspot() {
        if (_uiState.value.isStreamingToNinebot && _uiState.value.dashboardModel.brand == DashboardBrand.TUPOOZ) {
            stopNinebotStreaming(sendBleStop = false, recordManualStop = true)
        }
        tupoozAutoCastArmed = false
        lastTupoozAutoCastAttemptMs = 0L
        tupoozP2pConnector.disconnect()
        tupoozWifiConnector.disconnectQuietly()
        _uiState.update { it.copy(tupoozWifiState = TupoozWifiConnector.State()) }
        syncTupoozAutoCast()
    }

    fun startTupoozP2pDiscovery() {
        tupoozAutoCastArmed = true
        syncBrandP2pManagers()
        tupoozP2pConnector.startDiscovery()
    }

    fun stopTupoozP2pDiscovery() {
        tupoozP2pConnector.stopDiscovery()
    }

    fun setTupoozP2pShowAll(showAll: Boolean) = tupoozP2pConnector.setShowAllDevices(showAll)

    fun connectTupoozP2pPeer(peer: com.zyfzsi.ninebotdash.stream.TupoozP2pPeer) {
        tupoozAutoCastArmed = true
        syncBrandP2pManagers()
        tupoozP2pConnector.connectToPeer(peer)
    }

    fun hasSavedTupoozP2pPeer(): Boolean = tupoozP2pConnector.hasSavedPeer

    fun setTupoozAutoCastEnabled(enabled: Boolean) {
        if (_uiState.value.tupoozAutoCastEnabled == enabled) return
        prefs.edit().putBoolean("nd_tupooz_auto_cast", enabled).apply()
        _uiState.update { it.copy(tupoozAutoCastEnabled = enabled) }
        if (enabled) {
            tupoozAutoCastArmed = true
            lastTupoozAutoCastAttemptMs = 0L
            appendLog("已开启靠近车辆自动投屏", "TUPOOZ")
        } else {
            tupoozAutoCastArmed = false
            appendLog("已关闭靠近车辆自动投屏", "TUPOOZ")
        }
        syncTupoozAutoCast()
        if (enabled) maybeAutoCastTupooz("已开启自动投屏")
    }

    private fun syncTupoozAutoCast() {
        val current = _uiState.value
        val active = current.tupoozAutoCastEnabled &&
            current.dashboardModel.brand == DashboardBrand.TUPOOZ &&
            tupoozAutoCastArmed
        tupoozWifiConnector.syncAutoConnectSuggestion(
            TupoozWifiConnector.Config(
                ssid = current.tupoozHotspotSsid,
                password = current.tupoozHotspotPassword,
                hidden = current.tupoozHotspotHidden,
                band = current.tupoozHotspotBand
            ),
            enabled = false
        )
        if (active) {
            ensureTupoozAutoCastWatcher()
        } else {
            cancelTupoozAutoCastWatcher()
        }
    }

    private fun ensureTupoozAutoCastWatcher() {
        if (tupoozAutoCastRunnable != null) return
        val runnable = object : Runnable {
            override fun run() {
                maybeAutoCastTupooz("靠近车机热点")
                val current = _uiState.value
                if (current.tupoozAutoCastEnabled &&
                    current.dashboardModel.brand == DashboardBrand.TUPOOZ &&
                    tupoozAutoCastArmed
                ) {
                    mainHandler.postDelayed(this, 4_000L)
                } else {
                    tupoozAutoCastRunnable = null
                }
            }
        }
        tupoozAutoCastRunnable = runnable
        mainHandler.postDelayed(runnable, 1_500L)
    }

    private fun cancelTupoozAutoCastWatcher() {
        tupoozAutoCastRunnable?.let { mainHandler.removeCallbacks(it) }
        tupoozAutoCastRunnable = null
    }

    private fun maybeAutoCastTupooz(triggerReason: String) {
        val current = _uiState.value
        if (!current.tupoozAutoCastEnabled || current.dashboardModel.brand != DashboardBrand.TUPOOZ) return
        if (current.isStreamingToNinebot || current.isAutoConnectingP2p) return
        if (!tupoozAutoCastArmed) return
        if (!TupoozP2pConnector.hasPermissions(appContext)) return
        val p2p = tupoozP2pConnector.state.value
        if (p2p.isConnected) {
            val ip = p2p.groupOwnerAddress
            if (!ip.isNullOrBlank() && ip != current.manualTargetIp) {
                linkManager.setManualTargetIp(ip)
                _uiState.update { it.copy(manualTargetIp = ip) }
            }
            appendLog("检测到突破者 Wi-Fi Direct 已连接（$triggerReason），自动开始投屏", "TUPOOZ")
            refreshLocalIp()
            startNinebotStreaming(forceUnverifiedP2p = true, isAutoInitiated = true)
            return
        }
        if (p2p.isConnecting) return
        val now = SystemClock.elapsedRealtime()
        if (now - lastTupoozAutoCastAttemptMs < 10_000L) return
        if (!tupoozP2pConnector.hasSavedPeer && p2p.isDiscovering) return
        lastTupoozAutoCastAttemptMs = now
        appendLog("靠近突破者车机（$triggerReason），自动搜索 Wi-Fi Direct 信号", "TUPOOZ")
        tupoozP2pConnector.connectSavedOrDiscover()
    }

    fun setDashboardModel(model: NinebotDashboardModel) {
        val current = _uiState.value
        if (current.dashboardModel == model) return
        if (pendingZeehoAutoReconnect) cancelPendingP2pReconnect(userInitiated = false)
        prefs.edit().putString("nd_dashboard_model", model.rawValue).apply()
        if (model.brand == DashboardBrand.TUPOOZ && current.dashboardModel.brand != DashboardBrand.TUPOOZ) {
            tupoozAutoCastArmed = true
            lastTupoozAutoCastAttemptMs = 0L
        }
        if (model.brand == DashboardBrand.TUPOOZ && current.linkMode != LinkMode.WIFI_MANUAL_IP) {
            linkManager.setMode(LinkMode.WIFI_MANUAL_IP)
            _uiState.update { it.copy(linkMode = LinkMode.WIFI_MANUAL_IP) }
            appendLog("突破者仪表使用车机热点直连，已切换到「仪表 Wi-Fi 热点」模式", "TUPOOZ")
        } else if (current.dashboardModel.brand == DashboardBrand.TUPOOZ && model.brand != DashboardBrand.TUPOOZ) {
            tupoozP2pConnector.disconnect()
            tupoozWifiConnector.disconnectQuietly()
            _uiState.update { it.copy(tupoozWifiState = TupoozWifiConnector.State()) }
        }
        val adjustedFps = if (current.targetFps in model.availableFpsOptions) {
            current.targetFps
        } else {
            val clamped = model.availableFpsOptions.last()
            prefs.edit().putInt("nd_fps", clamped).apply()
            startRenderTimer(clamped)
            clamped
        }
        if (NinebotDashboardModel.isKnownDefaultIp(current.manualTargetIp) && current.manualTargetIp != model.defaultIp) {
            linkManager.setManualTargetIp(model.defaultIp)
            _uiState.update { it.copy(dashboardModel = model, manualTargetIp = model.defaultIp, targetFps = adjustedFps) }
        } else {
            _uiState.update { it.copy(dashboardModel = model, targetFps = adjustedFps) }
        }
        appendLog("仪表尺寸已切换为：${model.displayName}（${model.specSummary}）", "NINEBOT")
        _uiState.update { it.copy(autoConnectAndCastOnP2p =
            if (model.brand == DashboardBrand.ZEEHO) prefs.getBoolean("nd_zeeho_auto_cast", false)
            else it.hasEverConnectedBle && prefs.getBoolean("nd_auto_cast_on_p2p", false)
        ) }
        syncTFTNaviThemeToBleClient(forceSend = false)
        if (model.brand == DashboardBrand.ZEEHO) {
            lastIdle5013Reachable = null
            bleTransport.stopScan()
            if (current.isBleActive) {
                autoBleConnectInFlight = false
                bleClient.disconnect()
            }
            cancelPendingP2pReconnect(userInitiated = false)
            cancelStreamP2pRecovery(resetAttempt = true)
            needsTftReopenAfterP2pRecovery = false
            linkManager.p2pManager.stopDiscovery()
            maybeAutoConnectAndCastZeeho("已选择极核仪表")
        } else if (!current.isStreamingToNinebot) {
            maybeAutoConnectBleOnForeground("切换为九号仪表")
        }
        if (current.isStreamingToNinebot) {
            val endpoint = linkManager.resolveEndpoint()
            val p2pState = _uiState.value.p2pState
            val zeehoRoute = if (model.brand == DashboardBrand.ZEEHO) {
                ZeehoPxcDiscovery.resolveStreamRoute(
                    isP2pLinkMode = endpoint.mode == LinkMode.WIFI_DIRECT_P2P,
                    isGroupFormed = p2pState.isGroupFormed,
                    isGroupOwner = p2pState.isGroupOwner,
                    isVerifiedDashboardGo = p2pState.isVerifiedNinebotGo,
                    groupOwnerAddress = p2pState.groupOwnerAddress,
                    p2pInterfaceName = p2pState.interfaceName,
                    connectedPeerName = p2pState.connectedDeviceName,
                    manualTargetIp = _uiState.value.manualTargetIp
                )
            } else {
                null
            }
            val targetIp = zeehoRoute?.targetIp ?: endpoint.targetIp.trim()
            if (targetIp.isNotEmpty() || model.brand == DashboardBrand.ZEEHO) {
                renderExecutor.execute { frameGate.reset() }
                if (current.keepAliveEnabled) {
                    DashboardForegroundService.updateNotification(
                        appContext,
                        "正在切换至${model.shortActionTitle}…",
                        "NinebotDash 正在投屏到${model.shortActionTitle}"
                    )
                }
                streamer.setP2pGroupFormed(p2pState.isGroupFormed)
                synchronized(streamLifecycleLock) {
                    if (_uiState.value.isStreamingToNinebot) {
                        val switchGen = streamStartGenCounter.incrementAndGet()
                        activeStreamStartGen = switchGen
                        streamer.start(
                            targetIP = targetIp,
                            preferP2pInterface = zeehoRoute?.preferP2pInterface ?: endpoint.preferP2pInterface,
                            preferredInterfaceName = zeehoRoute?.preferredInterfaceName ?: endpoint.interfaceName,
                            allowP2pInterfaceFallback = zeehoRoute?.allowP2pInterfaceFallback ?: true,
                            model = model,
                            fps = _uiState.value.targetFps,
                            sessionGeneration = switchGen
                        )
                    }
                }
            }
        }
        syncBrandP2pManagers()
        syncTupoozAutoCast()
    }

    fun setHttpPort(port: Int) {
        val clamped = port.coerceIn(1024, 65535)
        prefs.edit().putInt("nd_http_port", clamped).apply()
        _uiState.update { it.copy(httpPort = clamped) }
    }

    fun setTargetFps(fps: Int) {
        val maxSelectableFps = _uiState.value.dashboardModel.availableFpsOptions.last()
        val clamped = fps.coerceIn(12, maxSelectableFps)
        prefs.edit().putInt("nd_fps", clamped).apply()
        _uiState.update { it.copy(targetFps = clamped) }
        startRenderTimer(effectiveRenderFps())
        if (_uiState.value.isStreamingToNinebot) {
            streamer.updateFps(clamped)
        }
    }

    private fun effectiveRenderFps(state: DashboardUiState = _uiState.value): Int =
        if (state.isPhoneDashboardActive && !state.isStreamingToNinebot) {
            maxOf(state.targetFps, 30)
        } else {
            state.targetFps
        }

    fun setPhoneDashboardActive(active: Boolean, profile: DashScreenProfile? = null) {
        if (active) {
            val resolved = profile ?: phoneDashboardProfile ?: DashScreenProfile.phoneFullScreen()
            val wasActive = _uiState.value.isPhoneDashboardActive
            phoneDashboardProfile = resolved
            if (!wasActive) {
                _uiState.update { it.copy(isPhoneDashboardActive = true) }
                sensorProvider.start()
                val fps = effectiveRenderFps()
                startRenderTimer(fps)
                val qualityTag = if (resolved.normalizedBackingScale > 1.01) "原生高清" else "1x 省电"
                appendLog(
                    "进入手机全屏仪表（${resolved.backingPixelWidth}×${resolved.backingPixelHeight} · $qualityTag，$fps FPS）",
                    "SYS"
                )
            }
        } else {
            val wasActive = _uiState.value.isPhoneDashboardActive
            phoneDashboardProfile = null
            if (wasActive) {
                _uiState.update { it.copy(isPhoneDashboardActive = false) }
                startRenderTimer(effectiveRenderFps())
                appendLog("退出手机全屏仪表", "SYS")
            }
        }
    }

    fun setPhoneDashboardHiDPIEnabled(enabled: Boolean) {
        if (_uiState.value.phoneDashboardHiDPIEnabled == enabled) return
        prefs.edit().putBoolean("nd_phone_dash_hidpi", enabled).apply()
        _uiState.update { it.copy(phoneDashboardHiDPIEnabled = enabled) }
        appendLog(
            "手机全屏仪表画质切换为：${if (enabled) "原生高清" else "1x 省电"}",
            "SYS"
        )
    }

    fun updatePhoneDashboardProfile(profile: DashScreenProfile) {
        if (!_uiState.value.isPhoneDashboardActive || phoneDashboardProfile == profile) return
        val prev = phoneDashboardProfile
        phoneDashboardProfile = profile
        if (prev != null && (prev.backingPixelWidth != profile.backingPixelWidth || prev.backingPixelHeight != profile.backingPixelHeight)) {
            val qualityTag = if (profile.normalizedBackingScale > 1.01) "原生高清" else "1x 省电"
            appendLog(
                "手机全屏仪表分辨率已更新：${profile.backingPixelWidth}×${profile.backingPixelHeight}（$qualityTag）",
                "SYS"
            )
        }
    }

    fun setImuFusionEnabled(enabled: Boolean) {
        prefs.edit().putBoolean("nd_imu_fusion", enabled).apply()
        sensorProvider.imuFusionEnabled = enabled
        _uiState.update { it.copy(imuFusionEnabled = enabled) }
        appendLog("IMU 惯导加速融合已${if (enabled) "开启（50Hz Smith Predictor）" else "关闭（纯直通 GPS）"}", "GPS")
    }

    fun setWeatherAlertEnabled(enabled: Boolean) {
        prefs.edit().putBoolean("nd_weather_alert", enabled).apply()
        if (!enabled) {
            weatherService.clear()
        }
        _uiState.update { it.copy(weatherAlertEnabled = enabled) }
        appendLog("下雨天气提醒已${if (enabled) "开启（每 15 分钟用定位查一次高德天气）" else "关闭（不再请求天气）"}", "NAV")
    }

    fun setNitroEnabled(enabled: Boolean) {
        prefs.edit().putBoolean("nd_nitro_enabled", enabled).apply()
        _uiState.update { it.copy(nitroEnabled = enabled) }
        val curMode = _uiState.value.nitroMode
        bleClient.setNitroPollingEnabled(enabled && curMode != NitroTriggerMode.ALGORITHM_ONLY)
        appendLog("氮气加速特效已${if (enabled) "开启" else "关闭"}", "NOS")
    }

    fun setNitroMode(mode: NitroTriggerMode) {
        prefs.edit().putString("nd_nitro_mode", mode.rawValue).apply()
        _uiState.update { it.copy(nitroMode = mode) }
        bleClient.setNitroPollingEnabled(_uiState.value.nitroEnabled && mode != NitroTriggerMode.ALGORITHM_ONLY)
        appendLog("氮气触发方式切换为：${mode.displayName}", "NOS")
    }

    fun setNitroSensitivity(sensitivity: NitroSensitivity) {
        prefs.edit().putString("nd_nitro_sensitivity", sensitivity.rawValue).apply()
        _uiState.update { it.copy(nitroSensitivity = sensitivity) }
        appendLog("算法氮气灵敏度切换为：${sensitivity.displayName}", "NOS")
    }

    fun setNitroAlgorithmCooldownEnabled(enabled: Boolean) {
        prefs.edit().putBoolean("nd_nitro_cooldown", enabled).apply()
        _uiState.update { it.copy(nitroAlgorithmCooldownEnabled = enabled) }
        appendLog("算法氮气蓄力冷却已${if (enabled) "开启（蓄力满格爆发/静置3s回充）" else "关闭（无限爆发模式）"}", "NOS")
    }

    fun setNitroColorPreset(preset: NitroColorPreset) {
        prefs.edit().putString("nd_nitro_color", preset.rawValue).apply()
        _uiState.update { it.copy(nitroColorPreset = preset) }
        appendLog("氮气特效配色切换为：${preset.displayName}", "NOS")
    }

    fun setNitroStrobeDelaySec(sec: Double) {
        val snapped = (sec * 10.0).roundToInt() / 10.0
        val clamped = snapped.coerceIn(
            NitroBoostConfig.MIN_STROBE_DELAY_SEC,
            NitroBoostConfig.MAX_STROBE_DELAY_SEC
        )
        if (kotlin.math.abs(clamped - _uiState.value.nitroStrobeDelaySec) < 1e-6) return
        prefs.edit().putFloat("nd_nitro_strobe_delay_sec", clamped.toFloat()).apply()
        _uiState.update { it.copy(nitroStrobeDelaySec = clamped) }
        val label = if (clamped <= 0.01) "立即进入（0.0秒）" else String.format(Locale.US, "%.1f 秒", clamped)
        appendLog("氮气爆闪延迟调整为：$label", "NOS")
    }

    fun setGpsLagCompensation(sec: Double) {
        val clamped = sec.coerceIn(0.4, 2.4)
        prefs.edit().putFloat("nd_gps_lag_comp", clamped.toFloat()).apply()
        sensorProvider.gpsInternalLagSeconds = clamped
        _uiState.update { it.copy(gpsLagCompensationSec = clamped) }
        appendLog(String.format(Locale.US, "GPS 内部延迟补偿已调整为 %.1f 秒", clamped), "GPS")
    }

    fun setMaxScaleKmh(scale: Double) {
        val clamped = scale.coerceIn(25.0, 160.0)
        prefs.edit().putFloat("nd_max_scale", clamped.toFloat()).apply()
        _uiState.update { it.copy(maxScaleKmh = clamped) }
    }

    fun setKeepAliveEnabled(enabled: Boolean) {
        prefs.edit().putBoolean("nd_keep_alive", enabled).apply()
        _uiState.update { it.copy(keepAliveEnabled = enabled) }
    }

    fun setPowerSavingEnabled(enabled: Boolean) {
        if (_uiState.value.powerSavingEnabled == enabled) return
        prefs.edit().putBoolean("nd_power_saving", enabled).apply()
        _uiState.update { it.copy(powerSavingEnabled = enabled) }
        streamer.setPowerSavingEnabled(enabled)
        syncBackgroundPowerState()
        appendLog(
            if (enabled) {
                "省电模式已开启（无心跳自动停渲染编码 · 未推流退后台蓝牙低功耗待机）"
            } else {
                "省电模式已关闭（兼容模式：5 寸无心跳仍继续推流，退后台保持原速蓝牙）"
            },
            "SYS"
        )
    }

    fun setAntiPreemptKeepalive(enabled: Boolean) {
        prefs.edit().putBoolean("nd_anti_preempt", enabled).apply()
        _uiState.update { it.copy(antiPreemptKeepalive = enabled) }
        appendLog("防官方投屏抢屏（5 FPS 持续刷新）：${if (enabled) "已开启" else "已关闭"}", "NINEBOT")
    }

    fun setAutoConnectAndCastOnP2p(enabled: Boolean) {
        if (_uiState.value.dashboardModel.brand == DashboardBrand.ZEEHO) {
            prefs.edit().putBoolean("nd_zeeho_auto_cast", enabled).apply()
            _uiState.update { it.copy(autoConnectAndCastOnP2p = enabled) }
            appendLog("极核自动连接仪表并投屏：${if (enabled) "已开启" else "已关闭"}", "P2P")
            if (enabled) {
                userStoppedZeehoAutoCast = false
                zeehoPauseClearsOnDisconnect = false
                maybeAutoConnectAndCastZeeho("已开启自动投屏")
            } else if (pendingZeehoAutoReconnect) {
                cancelPendingP2pReconnect(userInitiated = false)
            }
            return
        }
        if (!_uiState.value.hasEverConnectedBle && enabled) return
        prefs.edit().putBoolean("nd_auto_cast_on_p2p", enabled).apply()
        _uiState.update { it.copy(autoConnectAndCastOnP2p = enabled) }
        appendLog("Wi-Fi Direct 已连自动连蓝牙并投屏：${if (enabled) "已开启" else "已关闭"}", "P2P")
        if (enabled && _uiState.value.hasEverConnectedBle) {
            userManuallyStoppedP2pKey = null
            stoppedByDashboardExitP2pKey = null
            confirmedPowerOffSinceDashboardExit = false
            lastIdle5013Reachable = null
            autoTriggeredP2pKey = null
            userCancelledBleAutoP2p = false
            userManuallyDisconnectedBle = false
            lastBleTriggeredP2pAutoUptime = Double.NEGATIVE_INFINITY
            val cur = _uiState.value
            val p2p = cur.p2pState
            val goIp = p2p.groupOwnerAddress
            if (p2p.isVerifiedNinebotGo && !goIp.isNullOrBlank()) {
                maybeAutoConnectAndCastOnP2p(goIp, p2p.connectedDeviceName ?: "Ninebot-P2P", p2p.interfaceName)
            } else if (cur.bleState.isConnected && !p2p.isGroupFormed) {
                maybeAutoReconnectP2pAfterBleConnected("已开启自动联动且蓝牙在线")
            } else {
                maybeAutoConnectBleOnForeground("已开启自动联动")
            }
        } else {
            cancelPendingAutoCastDelay()
            cancelPendingAutoBleP2pDelay()
        }
    }

    fun setBleProjectionTriggerEnabled(enabled: Boolean) {
        if (!_uiState.value.hasEverConnectedBle && enabled) return
        prefs.edit().putBoolean("nd_ble_tft_trigger", enabled).apply()
        _uiState.update { it.copy(bleProjectionTriggerEnabled = enabled) }
        val mode = _uiState.value.bleProjectionMode
        val effective = _uiState.value.hasEverConnectedBle && enabled
        bleClient.configureTFTProjection(effective, mode)
        val offStatus = if (resolvedEffectiveTFTNaviTheme() != null) {
            "已关闭（仍保留仪表字体颜色同步）"
        } else {
            "已关闭（恢复 100% 严格只读）"
        }
        appendLog(
            "BLE 直启 TFT 投屏（0x23:0x71 白名单）：${if (effective) "已开启（${mode.shortName}）" else offStatus}",
            "BLE"
        )
        if (effective) {
            synchronized(streamLifecycleLock) {
                if (_uiState.value.isStreamingToNinebot && _uiState.value.bleState.isConnected) {
                    bleClient.requestTFTProjectionStart(mode, resetDashboardExit = true)
                }
            }
        }
    }

    fun setBleProjectionMode(mode: NinebotTFTProjectionMode) {
        prefs.edit().putString("nd_ble_tft_mode", mode.rawValue).apply()
        _uiState.update { it.copy(bleProjectionMode = mode) }
        bleClient.configureTFTProjection(_uiState.value.hasEverConnectedBle && _uiState.value.bleProjectionTriggerEnabled, mode)
        appendLog("BLE 0x23:0x71 开屏模式切换为：${mode.displayName}", "BLE")
    }

    fun triggerTFTProjectionStartNow() {
        val s = _uiState.value
        if (!s.hasEverConnectedBle || !s.bleProjectionTriggerEnabled) {
            appendLog("请先成功连接一次车辆蓝牙并开启「BLE 直启 TFT 投屏（0x23:0x71）」开关", "BLE")
            return
        }
        if (!s.bleState.isConnected) {
            appendLog("请先连接车辆蓝牙后再手动测试 0x23:0x71 开屏", "BLE")
            return
        }
        bleClient.requestTFTProjectionStart(s.bleProjectionMode, resetDashboardExit = true)
    }

    fun triggerTFTProjectionStopNow() {
        val s = _uiState.value
        if (!s.bleProjectionTriggerEnabled) return
        if (!s.bleState.isConnected) {
            appendLog("蓝牙未连接，无法发送 0x23:0x71 退屏指令", "BLE")
            return
        }
        bleClient.requestTFTProjectionStop()
    }

    fun setBleTFTNaviThemeMode(mode: NinebotTFTNaviThemeMode) {
        if (_uiState.value.bleTFTNaviThemeMode == mode) return
        if (!_uiState.value.hasEverConnectedBle && mode.isEnabled) return
        prefs.edit().putString("nd_ble_tft_navi_theme_mode", mode.rawValue).apply()
        _uiState.update { it.copy(bleTFTNaviThemeMode = mode) }
        syncTFTNaviThemeToBleClient(forceSend = true)
        val resolvedText = resolvedEffectiveTFTNaviTheme()?.displayName ?: "不控制"
        appendLog("TFT 投屏字体颜色模式切换为：${mode.displayName}（当前目标：$resolvedText）", "BLE")
    }

    fun triggerTFTNaviThemeSyncNow() {
        val s = _uiState.value
        if (!s.dashboardModel.supportsTFTNaviTheme) {
            appendLog("当前仪表尺寸为 ${s.dashboardModel.displayName}，仪表字体颜色同步仅支持九号 4.3 寸 / 5 寸 / 7 寸屏", "BLE")
            return
        }
        if ((s.vehicleProfile.tftBoard and 0xFF) != 0x23) {
            appendLog("当前已自定义屏幕模块地址，为确保安全已自动停用字体颜色同步", "BLE")
            return
        }
        val appearance = resolvedEffectiveTFTNaviTheme(s)
        if (appearance == null) {
            appendLog("请先选择「跟随当前主题」或固定白字/黑字模式后再手动同步", "BLE")
            return
        }
        if (!s.bleState.isConnected) {
            appendLog("请先连接车辆蓝牙后再手动同步仪表字体颜色", "BLE")
            return
        }
        bleClient.configureTFTNaviTheme(appearance, forceSend = true)
    }

    private fun resolvedEffectiveTFTNaviTheme(state: DashboardUiState = _uiState.value): NinebotTFTNaviThemeAppearance? =
        state.effectiveTFTNaviThemeAppearance

    private fun syncTFTNaviThemeToBleClient(forceSend: Boolean) {
        bleClient.configureTFTNaviTheme(resolvedEffectiveTFTNaviTheme(), forceSend = forceSend)
    }

    fun setPreferBleTelemetry(prefer: Boolean) {
        prefs.edit().putBoolean("nd_prefer_ble", prefer).apply()
        _uiState.update { it.copy(preferBleTelemetry = prefer) }
        appendLog("BLE 遥测优先级：${if (prefer) "BLE 优先（断连回退 GPS+IMU）" else "仅使用 GPS+IMU"}", "BLE")
    }

    fun setDrawKeepoutGuides(enabled: Boolean) {
        prefs.edit().putBoolean("nd_keepout_guides", enabled).apply()
        _uiState.update { it.copy(drawKeepoutGuides = enabled) }
    }

    // MARK: - Streaming & P2P Controls

    private fun setPendingStreamAfterP2p(active: Boolean, fromBle: Boolean = false) {
        pendingStreamStartAfterP2pReconnect = active
        pendingAutoP2pTriggeredByBle = active && fromBle
        _uiState.update { it.copy(isAutoConnectingP2p = active) }
    }

    fun cancelPendingP2pReconnect(userInitiated: Boolean = true) {
        cancelPendingAutoBleP2pDelay()
        val wasActive = pendingStreamStartAfterP2pReconnect ||
            pendingZeehoAutoReconnect ||
            _uiState.value.p2pState.isConnecting
        if (!wasActive) return
        val isZeeho = _uiState.value.dashboardModel.brand == DashboardBrand.ZEEHO || pendingZeehoAutoReconnect
        if (userInitiated) {
            userCancelledBleAutoP2p = true
            userStoppedZeehoAutoCast = true
            zeehoPauseClearsOnDisconnect = false
        }
        pendingZeehoAutoReconnect = false
        setPendingStreamAfterP2p(false)
        linkManager.p2pManager.cancelPendingReconnect(
            statusText = when {
                userInitiated -> "已取消连接仪表"
                isZeeho -> "未连接极核仪表"
                else -> "未连接九号仪表"
            }
        )
        appendLog(
            when {
                userInitiated -> "已取消自动搜索并连接仪表"
                isZeeho -> "已暂停极核仪表自动重连"
                else -> "车辆当前处于锁车/关机状态，已暂停自动搜索仪表"
            },
            "P2P"
        )
    }

    fun toggleNinebotStreaming() {
        if (_uiState.value.isStreamingToNinebot) {
            stopNinebotStreaming()
        } else if (pendingStreamStartAfterP2pReconnect) {
            cancelPendingP2pReconnect(userInitiated = true)
        } else {
            userCancelledBleAutoP2p = false
            userStoppedZeehoAutoCast = false
            zeehoPauseClearsOnDisconnect = false
            startNinebotStreaming()
        }
    }

    fun startNinebotStreaming(forceUnverifiedP2p: Boolean = false, isAutoInitiated: Boolean = false) {
        refreshLocalIp()
        cancelPendingAutoCastDelay()
        cancelPendingAutoBleP2pDelay()
        val model = _uiState.value.dashboardModel
        val endpoint = linkManager.resolveEndpoint()
        val p2pState = _uiState.value.p2pState
        val tupoozP2p = tupoozP2pConnector.state.value
        val tupoozP2pConnected = model.brand == DashboardBrand.TUPOOZ && tupoozP2p.isConnected
        val zeehoRoute = if (model.brand == DashboardBrand.ZEEHO) {
            ZeehoPxcDiscovery.resolveStreamRoute(
                isP2pLinkMode = endpoint.mode == LinkMode.WIFI_DIRECT_P2P,
                isGroupFormed = p2pState.isGroupFormed,
                isGroupOwner = p2pState.isGroupOwner,
                isVerifiedDashboardGo = p2pState.isVerifiedNinebotGo,
                groupOwnerAddress = p2pState.groupOwnerAddress,
                p2pInterfaceName = p2pState.interfaceName,
                connectedPeerName = p2pState.connectedDeviceName,
                manualTargetIp = _uiState.value.manualTargetIp
            )
        } else {
            null
        }
        zeehoRoute?.ignoredUnverifiedPeerName?.let { peer ->
            appendLog("当前 Wi-Fi Direct 直连设备（$peer）未识别为极核仪表，已忽略该 P2P 链路（仅使用普通 Wi-Fi）；如需直连极核请先在连接面板断开", "P2P")
        }

        if (model.brand == DashboardBrand.NINEBOT && !endpoint.ready && !forceUnverifiedP2p) {
            if (endpoint.mode == LinkMode.WIFI_DIRECT_P2P && !_uiState.value.p2pState.isGroupFormed) {
                val saved = _uiState.value.p2pState.savedDashboard
                if (saved != null && NinebotP2pManager.hasPermissions(appContext)) {
                    userCancelledBleAutoP2p = false
                    setPendingStreamAfterP2p(active = true, fromBle = false)
                    appendLog("尚未直连仪表，已自动搜索并重连上次仪表 ${saved.name}，连上后自动开始投屏", "P2P")
                    linkManager.p2pManager.reconnectLastSaved()
                    return
                }
                appendLog(endpoint.warningMessage ?: "仪表连接未就绪", "NINEBOT")
                return
            }
            appendLog(endpoint.warningMessage ?: "仪表连接未就绪", "NINEBOT")
        }
        setPendingStreamAfterP2p(false)
        val tupoozP2pIp = if (tupoozP2pConnected) tupoozP2p.groupOwnerAddress else null
        val targetIp = zeehoRoute?.targetIp ?: tupoozP2pIp ?: endpoint.targetIp.trim()
        val effectiveTargetIp = if (targetIp.isEmpty() && model.brand == DashboardBrand.TUPOOZ) model.defaultIp else targetIp
        if (effectiveTargetIp.isEmpty() && model.brand != DashboardBrand.ZEEHO) {
            appendLog("请先填写有效的仪表 IP 地址（默认 ${model.defaultIp}）", "NINEBOT")
            return
        }
        userManuallyStoppedP2pKey = null
        stoppedByDashboardExitP2pKey = null
        confirmedPowerOffSinceDashboardExit = false
        lastIdle5013Reachable = null
        if (!isAutoInitiated) {
            userStoppedZeehoAutoCast = false
            zeehoPauseClearsOnDisconnect = false
        }
        lastManualStreamStartUptime = if (isAutoInitiated) Double.NEGATIVE_INFINITY else uptimeSec()
        wasStreamHeartbeatConnected = false
        userCancelledStreamP2pRecovery = false
        needsTftReopenAfterP2pRecovery = false
        cancelStreamP2pRecovery(resetAttempt = true)
        val linkDesc = if (zeehoRoute != null) {
            if (zeehoRoute.preferP2pInterface) "极核 Wi-Fi Direct 直连" else "极核 Wi-Fi 直投（自动查找）"
        } else {
            endpoint.mode.displayName
        }
        logEnvironmentSnapshot("启动仪表投屏 (${model.displayName} · $linkDesc -> ${effectiveTargetIp.ifEmpty { "自动查找" }})")
        renderExecutor.execute { frameGate.reset() }
        lastNotifStatusText = null
        lastNotifModelTitle = null
        lastNotifUptimeSec = Double.NEGATIVE_INFINITY
        var fgsRejectedInBg = false
        val startGen: Long
        synchronized(streamLifecycleLock) {
            startGen = streamStartGenCounter.incrementAndGet()
            activeStreamStartGen = startGen
            _uiState.update { it.copy(isStreamingToNinebot = true) }
            if (_uiState.value.keepAliveEnabled) {
                val fgsStarted = DashboardForegroundService.start(appContext, "NinebotDash 正在投屏到${model.shortActionTitle}")
                fgsRejectedInBg = !fgsStarted && !appForeground
            }
            streamer.setPowerSavingEnabled(_uiState.value.powerSavingEnabled)
            streamer.setP2pGroupFormed(
                if (model.brand == DashboardBrand.TUPOOZ) tupoozP2pConnected
                else _uiState.value.p2pState.isGroupFormed
            )
            streamer.start(
                targetIP = effectiveTargetIp,
                preferP2pInterface = if (tupoozP2pConnected) true
                    else zeehoRoute?.preferP2pInterface ?: endpoint.preferP2pInterface,
                preferredInterfaceName = if (tupoozP2pConnected) tupoozP2p.interfaceName
                    else zeehoRoute?.preferredInterfaceName ?: endpoint.interfaceName,
                allowP2pInterfaceFallback = zeehoRoute?.allowP2pInterfaceFallback ?: true,
                model = model,
                fps = _uiState.value.targetFps,
                sessionGeneration = startGen
            )
            startRenderTimer(effectiveRenderFps())
        }
        if (fgsRejectedInBg) {
            appendLog("⚠️ 后台启动保活服务被系统拒绝，锁屏后系统可能休眠投屏，请先切回前台点一次开始投屏", "SYS")
        }
        syncBackgroundPowerState()
        // Permanent feature #2: Auto-connect BLE whenever valid credentials exist on cast start.
        autoLinkBleForStreaming(expectedStartGen = startGen)
    }

    fun retryExclusivePortRebind() {
        streamer.retryExclusivePortRebind()
    }

    fun stopNinebotStreaming(
        sendBleStop: Boolean = true,
        recordManualStop: Boolean = true,
        fromDashboardExit: Boolean = false,
        expectedStartGen: Long? = null
    ) {
        val current: DashboardUiState
        synchronized(streamLifecycleLock) {
            current = _uiState.value
            if (expectedStartGen != null &&
                (expectedStartGen != activeStreamStartGen || !current.isStreamingToNinebot)
            ) {
                return
            }
            val p2p = current.p2pState
            val p2pKey = if (p2p.isGroupFormed && !p2p.groupOwnerAddress.isNullOrBlank()) {
                "${p2p.groupOwnerAddress}|${p2p.interfaceName ?: ""}"
            } else {
                null
            }
            if (fromDashboardExit) {
                stoppedByDashboardExitP2pKey = p2pKey
            } else if (recordManualStop) {
                userCancelledBleAutoP2p = true
                if (p2pKey != null) {
                    userManuallyStoppedP2pKey = p2pKey
                    stoppedByDashboardExitP2pKey = null
                }
            }
            if (current.dashboardModel.brand == DashboardBrand.ZEEHO && (recordManualStop || fromDashboardExit)) {
                userStoppedZeehoAutoCast = true
                zeehoPauseClearsOnDisconnect = p2p.isGroupFormed
            }
            if (current.dashboardModel.brand == DashboardBrand.TUPOOZ && (recordManualStop || fromDashboardExit)) {
                tupoozAutoCastArmed = false
                lastTupoozAutoCastAttemptMs = 0L
                mainHandler.post { syncTupoozAutoCast() }
            }
            pendingZeehoAutoReconnect = false
            wasStreamHeartbeatConnected = false
            lastManualStreamStartUptime = Double.NEGATIVE_INFINITY
            lastNotifStatusText = null
            lastNotifModelTitle = null
            lastNotifUptimeSec = Double.NEGATIVE_INFINITY
            setPendingStreamAfterP2p(false)
            cancelPendingAutoCastDelay()
            cancelPendingAutoBleP2pDelay()
            cancelStreamP2pRecovery(resetAttempt = true)
            needsTftReopenAfterP2pRecovery = false
            if (!p2p.isGroupFormed && p2p.isConnecting) {
                linkManager.p2pManager.cancelPendingReconnect(statusText = "已停止投屏")
            }
            activeStreamStartGen = streamStartGenCounter.incrementAndGet()
            _uiState.update { it.copy(isStreamingToNinebot = false) }
            startRenderTimer(effectiveRenderFps())
            streamer.stop()
            DashboardForegroundService.stop(appContext)
            // Decision #1: Cancel any queued 0x23:0x71 start (even while tftProjectionState is still Idle)
            // and enqueue graceful [0x00] exit inside streamLifecycleLock so it is strictly FIFO-ordered
            // before any subsequent session's requestTFTProjectionStart().
            if (sendBleStop &&
                current.dashboardModel.brand == DashboardBrand.NINEBOT &&
                current.hasEverConnectedBle &&
                current.bleProjectionTriggerEnabled
            ) {
                bleClient.cancelPendingOrStopTFTProjection()
            }
        }
        syncBackgroundPowerState()
        appendLog("已停止${current.dashboardModel.shortActionTitle}推流（蓝牙遥测保持当前连接状态）", "NINEBOT")
    }

    fun startP2pDiscovery() {
        setPendingStreamAfterP2p(false)
        linkManager.p2pManager.startDiscovery()
    }
    fun stopP2pDiscovery() = linkManager.p2pManager.stopDiscovery()
    fun setP2pShowAll(showAll: Boolean) = linkManager.p2pManager.setShowAllDevices(showAll)
    fun connectP2pPeer(peer: P2pPeerItem, forceReplaceGroup: Boolean = false) {
        userStoppedZeehoAutoCast = false
        zeehoPauseClearsOnDisconnect = false
        userCancelledStreamP2pRecovery = false
        cancelStreamP2pRecovery(resetAttempt = true)
        linkManager.p2pManager.connectToPeer(peer, forceReplaceGroup)
    }
    fun reconnectLastP2p() {
        userStoppedZeehoAutoCast = false
        zeehoPauseClearsOnDisconnect = false
        userCancelledBleAutoP2p = false
        userCancelledStreamP2pRecovery = false
        cancelStreamP2pRecovery(resetAttempt = true)
        linkManager.p2pManager.reconnectLastSaved()
    }
    fun disconnectP2pGroup() {
        userStoppedZeehoAutoCast = true
        zeehoPauseClearsOnDisconnect = false
        pendingZeehoAutoReconnect = false
        userCancelledStreamP2pRecovery = true
        cancelPendingAutoCastDelay()
        cancelPendingAutoBleP2pDelay()
        cancelStreamP2pRecovery(resetAttempt = true)
        needsTftReopenAfterP2pRecovery = false
        setPendingStreamAfterP2p(false)
        linkManager.p2pManager.disconnectGroup()
    }
    fun trustCurrentP2pGroup() = linkManager.p2pManager.trustCurrentGroup("用户手动信任")
    fun dismissP2pConflict() = linkManager.p2pManager.dismissGroupConflict()

    // MARK: - HTTP Preview & Trip Actions

    fun setPreviewServerEnabled(enabled: Boolean) {
        prefs.edit().putBoolean("nd_http_preview_enabled", enabled).apply()
        if (enabled) {
            _uiState.update { it.copy(httpPreviewEnabled = true) }
            startPreviewServer()
        } else {
            _uiState.update { it.copy(httpPreviewEnabled = false, isPreviewServerRunning = false) }
            previewServer.stop()
            syncBackgroundPowerState()
            appendLog("已关闭 HTTP 预览服务", "HTTP")
        }
    }

    fun togglePreviewServer() {
        setPreviewServerEnabled(!_uiState.value.isPreviewServerRunning)
    }

    fun startPreviewServer() {
        if (!_uiState.value.httpPreviewEnabled) {
            prefs.edit().putBoolean("nd_http_preview_enabled", true).apply()
            _uiState.update { it.copy(httpPreviewEnabled = true) }
        }
        refreshLocalIp()
        previewServer.start(_uiState.value.httpPort)
    }

    fun zeroLeanAngle() = sensorProvider.zeroLeanAngle()

    fun resetTrip() {
        sensorProvider.resetTrip()
        bleClient.resetTripPeaks()
        externalControllerClient.resetTripAndPeaks()
        smartBMSClient.resetTripPeaks()
        renderExecutor.execute {
            simulator.reset()
            displayAnimator.reset()
            nitroEngine.reset()
            wasNitroActive = false
            frameGate.reset()
            bleSpeedHistory.clear()
        }
        appendLog("已重置行程里程、极速与功率峰值统计", "SYS")
    }

    // MARK: - Offline Read-Only BLE Controls

    fun toggleBleConnection() {
        if (_uiState.value.isBleActive) {
            userManuallyDisconnectedBle = true
            autoBleConnectInFlight = false
            bleClient.disconnect()
        } else {
            userManuallyDisconnectedBle = false
            autoBleConnectInFlight = false
            connectBle()
        }
    }

    fun connectBle(disableDemoImmediately: Boolean = true, isAutoInitiated: Boolean = false) {
        val candidates = _uiState.value.orderedBleCandidates
        if (candidates.isEmpty()) {
            appendLog("尚未配置有效的车辆 SN / 离线蓝牙凭证，请先完成一键配对或导入凭证", "BLE")
            return
        }
        if (!AndroidBleTransport.hasPermissions(appContext)) {
            appendLog("缺少蓝牙权限，无法连接车辆蓝牙（请在蓝牙卡片点击连接授予权限）", "BLE")
            return
        }
        if (blePairingClient.state.isActive) {
            blePairingClient.cancelPairing()
        }
        bleTransportSwitch.setActiveMode(NinebotBLETransportSwitch.Mode.TELEMETRY)
        if (!isAutoInitiated) {
            userManuallyDisconnectedBle = false
            autoBleConnectInFlight = false
        }
        if (_uiState.value.isDemoMode) {
            if (disableDemoImmediately) {
                setDemoMode(false)
                disableDemoOnceBleConnects = false
                appendLog("连接车辆蓝牙时已自动关闭模拟骑行模式", "BLE")
            } else {
                disableDemoOnceBleConnects = true
            }
        }
        bleClient.connect(candidates, _uiState.value.vehicleProfile)
    }

    private val pairingEpochLock = Any()
    private var pairingSessionEpoch: Long = 0L

    private fun currentPairingSessionEpoch(): Long = synchronized(pairingEpochLock) { pairingSessionEpoch }

    private fun advancePairingSessionEpoch(): Long = synchronized(pairingEpochLock) {
        pairingSessionEpoch += 1L
        pairingSessionEpoch
    }

    /** Starts explicit, owner-confirmed Ninebot BLE one-click pairing (`0x5B -> 0x5C -> P button -> 0x5D`). */
    fun startOneClickBlePairing(device: BLEDiscoveredDevice) {
        if (!AndroidBleTransport.hasPermissions(appContext)) {
            appendLog("缺少蓝牙扫描/连接权限，无法发起一键配对", "BLE")
            _uiState.update { it.copy(blePairingState = NinebotBLEPairingState.Failed("请先授予蓝牙权限后再发起一键配对")) }
            return
        }
        val rawName = device.name.trim()
        if (!device.supportsOneClickPairing || rawName.isEmpty()) {
            _uiState.update {
                it.copy(blePairingState = NinebotBLEPairingState.Failed("当前设备暂不支持一键蓝牙配对，请重新扫描并选择九号车辆"))
            }
            return
        }
        advancePairingSessionEpoch()
        cancelPendingAutoCastDelay()
        cancelPendingAutoBleP2pDelay()
        bleTransport.stopScan()
        userManuallyDisconnectedBle = false
        autoBleConnectInFlight = false
        bleClient.disconnect()
        bleTransportSwitch.setActiveMode(NinebotBLETransportSwitch.Mode.PAIRING)
        val target = NinebotBLEPairingTarget(
            deviceID = device.id,
            bleName = rawName,
            fallbackSN = if (device.looksLikeNinebotSN) rawName.uppercase(Locale.US) else null,
            bleBoard = _uiState.value.vehicleProfile.bleBoard,
            advertisedSNLength = device.ninebotAdvertisement?.advertisedSNLength
        )
        blePairingClient.startPairing(target)
    }

    /** Re-pairs the currently saved Ninebot vehicle without deleting credentials or rescanning. */
    fun rePairSavedBleVehicle() {
        if (!AndroidBleTransport.hasPermissions(appContext)) {
            appendLog("缺少蓝牙扫描/连接权限，无法发起一键重新配对", "BLE")
            _uiState.update { it.copy(blePairingState = NinebotBLEPairingState.Failed("请先授予蓝牙权限后再发起一键重新配对")) }
            return
        }
        val stateSnap = _uiState.value
        val creds = stateSnap.pairedBleCredentials ?: stateSnap.bleCredentials
        if (creds == null) {
            _uiState.update { it.copy(blePairingState = NinebotBLEPairingState.Failed("尚无已保存车辆，请先扫描并选择九号车辆配对")) }
            return
        }
        advancePairingSessionEpoch()
        cancelPendingAutoCastDelay()
        cancelPendingAutoBleP2pDelay()
        bleTransport.stopScan()
        userManuallyDisconnectedBle = false
        autoBleConnectInFlight = false
        bleClient.disconnect()
        bleTransportSwitch.setActiveMode(NinebotBLETransportSwitch.Mode.PAIRING)
        val target = NinebotBLEPairingTarget(
            deviceID = creds.preferredDeviceAddress,
            bleName = creds.effectiveBLEName,
            fallbackSN = creds.normalizedSN,
            bleBoard = _uiState.value.vehicleProfile.bleBoard,
            advertisedSNLength = creds.advertisedSNLength
        )
        blePairingClient.startPairing(target)
    }

    fun cancelBlePairing() {
        advancePairingSessionEpoch()
        val wasActive = _uiState.value.isBlePairingActive || blePairingClient.state.isActive
        blePairingClient.cancelPairing()
        bleTransportSwitch.setActiveMode(NinebotBLETransportSwitch.Mode.TELEMETRY)
        if (wasActive) {
            _uiState.update { it.copy(blePairingState = NinebotBLEPairingState.Idle) }
        }
    }

    fun clearBlePairingTerminalState() {
        advancePairingSessionEpoch()
        blePairingClient.clearTerminalState()
        if (!blePairingClient.state.isActive) {
            _uiState.update { it.copy(blePairingState = NinebotBLEPairingState.Idle) }
        }
    }

    private fun maybeAutoConnectAndCastZeeho(triggerReason: String) {
        val cur = _uiState.value
        val p2p = linkManager.p2pManager.state.value
        val action = ZeehoAutoCastPolicy.decide(
            isZeeho = cur.dashboardModel.brand == DashboardBrand.ZEEHO,
            enabled = cur.autoConnectAndCastOnP2p,
            foreground = appForeground,
            isDirectMode = cur.linkMode == LinkMode.WIFI_DIRECT_P2P,
            isDemoMode = cur.isDemoMode,
            manuallyStopped = userStoppedZeehoAutoCast,
            isStreaming = cur.isStreamingToNinebot,
            hasPermissions = NinebotP2pManager.hasPermissions(appContext),
            reconnectPending = pendingZeehoAutoReconnect,
            p2p = p2p
        )
        when (action) {
            ZeehoAutoCastPolicy.Action.NONE -> Unit
            ZeehoAutoCastPolicy.Action.RECONNECT -> {
                pendingZeehoAutoReconnect = true
                setPendingStreamAfterP2p(active = true)
                appendLog("$triggerReason，自动重连已保存极核仪表 ${p2p.savedDashboard?.name}，连接就绪后自动投屏", "P2P")
                linkManager.p2pManager.reconnectLastSaved()
            }
            ZeehoAutoCastPolicy.Action.START -> {
                pendingZeehoAutoReconnect = false
                setPendingStreamAfterP2p(false)
                _uiState.update { it.copy(p2pState = p2p) }
                appendLog("$triggerReason，极核仪表直连已就绪，自动开始投屏", "P2P")
                startNinebotStreaming(isAutoInitiated = true)
            }
        }
    }

    private fun maybeAutoConnectBleOnForeground(triggerReason: String) {
        if (!appForeground) return
        val cur = _uiState.value
        if (cur.dashboardModel.brand != DashboardBrand.NINEBOT) return
        if (cur.isBlePairingActive || blePairingClient.state.isActive) return
        if (!cur.hasEverConnectedBle || !cur.autoConnectAndCastOnP2p) return
        if (cur.isDemoMode) return
        if (userManuallyDisconnectedBle) return
        if (cur.isBleActive) return
        if (cur.bleState is NinebotBLEConnectionState.KeyInvalid) return
        val primary = cur.primaryBleCandidate ?: return
        if (!AndroidBleTransport.hasPermissions(appContext)) return
        if (bleTransport.adapterState != BLEAdapterState.POWERED_ON) return

        autoBleConnectInFlight = true
        appendLog("$triggerReason，已开启自动联动，自动连接车辆蓝牙（SN=${primary.credentials.normalizedSN} · 优先${primary.source.displayName}）", "BLE")
        connectBle(disableDemoImmediately = false, isAutoInitiated = true)
    }

    private fun autoLinkBleForStreaming(expectedStartGen: Long) {
        autoLinkNinebotBleForStreaming(expectedStartGen)
        autoLinkExternalControllerForStreaming()
        autoLinkBmsForStreaming()
    }

    private fun autoLinkNinebotBleForStreaming(expectedStartGen: Long) {
        val s = _uiState.value
        if (s.dashboardModel.brand != DashboardBrand.NINEBOT) return
        if (s.isBlePairingActive || blePairingClient.state.isActive) return
        val primary = s.primaryBleCandidate ?: return
        if (s.bleState is NinebotBLEConnectionState.KeyInvalid) {
            appendLog("蓝牙密钥此前被车机拒绝，本次仅启动仪表投屏（请在蓝牙设置页核对凭证或重新配对）", "BLE")
            return
        }
        if (s.bleState.isConnected) {
            if (s.isDemoMode) {
                setDemoMode(false)
                appendLog("车辆蓝牙已在线，开始投屏时已切换为实车遥测模式", "BLE")
            }
            synchronized(streamLifecycleLock) {
                val cur = _uiState.value
                if (activeStreamStartGen != expectedStartGen || !cur.isStreamingToNinebot) return
                if (cur.hasEverConnectedBle && cur.bleProjectionTriggerEnabled) {
                    bleClient.requestTFTProjectionStart(cur.bleProjectionMode, resetDashboardExit = true)
                } else if (resolvedEffectiveTFTNaviTheme(cur) != null) {
                    bleClient.resendTFTNaviThemeIfConfigured("开始投屏同步")
                }
            }
            return
        }
        if (!s.isBleActive) {
            if (!AndroidBleTransport.hasPermissions(appContext)) {
                appendLog("已保存蓝牙密钥但缺少蓝牙权限，已跳过自动连蓝牙并继续仪表投屏", "BLE")
                return
            }
            appendLog("检测到已保存蓝牙密钥（SN=${primary.credentials.normalizedSN} · 优先${primary.source.displayName}），开启投屏时自动同步连接车辆蓝牙", "BLE")
            connectBle(disableDemoImmediately = false)
        }
    }

    private fun autoLinkExternalControllerForStreaming() {
        val s = _uiState.value
        val cfg = s.externalControllerConfig
        if (!cfg.enabled || !cfg.autoConnectOnStream || !cfg.isDeviceConfigured) return
        if (s.controllerState.isConnected) {
            if (s.isDemoMode) {
                setDemoMode(false)
                appendLog("外接控制器已在线，开始投屏时已切换为实车遥测模式", "CTRL")
            }
            return
        }
        if (!s.isControllerActive) {
            if (!AndroidBleTransport.hasPermissions(appContext)) {
                appendLog("缺少蓝牙权限，已跳过自动连接外接控制器", "CTRL")
                return
            }
            appendLog("开启投屏时同步自动连接外接控制器（${cfg.kind.displayName}）", "CTRL")
            connectExternalController(disableDemoImmediately = false)
        }
    }

    private fun autoLinkBmsForStreaming() {
        val s = _uiState.value
        val cfg = s.bmsConfig
        if (!cfg.enabled || !cfg.autoConnectOnStream || !cfg.isDeviceConfigured) return
        if (s.isBmsActive) return
        if (!AndroidBleTransport.hasPermissions(appContext)) {
            appendLog("缺少蓝牙权限，已跳过自动连接蓝牙 BMS", "BMS")
            return
        }
        appendLog("开启投屏时同步自动连接蓝牙 BMS（${cfg.kind.displayName}）", "BMS")
        connectBms()
    }

    // MARK: - Bluetooth Smart BMS Controls (Independent 3rd BLE Slot)

    fun updateBmsConfig(updated: BMSConfig) {
        val prev = _uiState.value.bmsConfig
        val next = updated.normalized()
        saveBmsConfig(next)
        _uiState.update { it.copy(bmsConfig = next) }
        smartBMSClient.updateConfig(next)
        if (prev.enabled && !next.enabled && _uiState.value.isBmsActive) {
            smartBMSClient.disconnect()
            appendLog("已关闭蓝牙 BMS / 计量模块连接并断开链路", "BMS")
        } else if ((prev.kind != next.kind || prev.lanbaoMatchCode != next.lanbaoMatchCode) && _uiState.value.isBmsActive) {
            smartBMSClient.connect(next)
        }
    }

    fun selectBmsDevice(device: BLEDiscoveredDevice) {
        if (device.isNinebotCandidate) {
            appendLog("已忽略九号车辆主蓝牙设备（不可作为独立 BMS）：${device.name}", "BMS")
            return
        }
        val cur = _uiState.value.bmsConfig
        val inferred = BMSDriverRegistry.inferKind(device)
        val nextKind = if (cur.kind != BMSKind.AUTO && inferred != null && inferred.second >= 85) {
            inferred.first
        } else {
            cur.kind
        }
        val resolvedHint = if (device.nameSource == BLEDiscoveredDevice.NameSource.PLACEHOLDER) "" else device.name
        val next = cur.copy(
            enabled = true,
            kind = nextKind,
            deviceNameHint = resolvedHint,
            preferredDeviceID = device.id
        ).normalized()
        updateBmsConfig(next)
        appendLog("已选择蓝牙 BMS / 计量模块：${device.name} (${device.id} · ${next.kind.displayName})", "BMS")
    }

    fun toggleBmsConnection() {
        if (_uiState.value.isBmsActive) {
            disconnectBms()
        } else {
            connectBms()
        }
    }

    fun connectBms() {
        val cfg = _uiState.value.bmsConfig.normalized()
        if (!cfg.enabled) {
            appendLog("请先在「电量电压」启用蓝牙 BMS / 计量模块连接", "BMS")
            return
        }
        if (!cfg.isDeviceConfigured) {
            appendLog("尚未选择目标 BMS / 计量模块，请先扫描并选择设备", "BMS")
            return
        }
        if (!AndroidBleTransport.hasPermissions(appContext)) {
            appendLog("缺少蓝牙权限，无法连接蓝牙 BMS / 计量模块", "BMS")
            return
        }
        smartBMSClient.connect(cfg)
    }

    fun disconnectBms() {
        smartBMSClient.disconnect()
    }

    fun startBmsScan() {
        val savedId = _uiState.value.bmsConfig.preferredDeviceID
        bmsDeviceScan.start { it.id == savedId || BMSDriverRegistry.inferKind(it) != null }
        bleTransport.bmsChannel.startScan()
        appendLog("开始扫描附近蓝牙 BMS / 计量模块…", "BMS")
    }

    fun stopBmsScan() {
        bmsDeviceScan.stop()
        bleTransport.bmsChannel.stopScan()
    }

    // MARK: - External Motor Controller Controls (Independent Dual-BLE Channel)

    fun updateExternalControllerConfig(updated: ExternalControllerConfig) {
        val prev = _uiState.value.externalControllerConfig
        val next = updated.normalized()
        saveExternalControllerConfig(next)
        _uiState.update { it.copy(externalControllerConfig = next) }
        externalControllerClient.updateConfig(next)
        syncGearPollingModeToBleClient()
        if (prev.enabled && !next.enabled) {
            appendLog("已关闭外接控制器连接并断开链路", "CTRL")
        }
    }

    fun selectExternalControllerDevice(device: BLEDiscoveredDevice) {
        if (device.isNinebotCandidate) {
            appendLog("已忽略九号车辆主蓝牙设备（不可作为外接控制器）：${device.name}", "CTRL")
            return
        }
        val cur = _uiState.value.externalControllerConfig
        val resolvedKind = ExternalControllerRegistry.selectionKind(device, cur.kind)
        val resolvedHint = if (device.nameSource == BLEDiscoveredDevice.NameSource.PLACEHOLDER) "" else device.name
        val deviceChanged = !cur.deviceNameHint.equals(resolvedHint, ignoreCase = true) ||
            cur.preferredDeviceID != device.id
        val next = cur.copy(
            enabled = true,
            kind = resolvedKind,
            deviceNameHint = resolvedHint,
            preferredDeviceID = device.id,
            lingboBondPassword = if (deviceChanged) "" else cur.lingboBondPassword,
            yanxinPassword = if (deviceChanged) "" else cur.yanxinPassword,
            lastAutoSyncedSummary = if (deviceChanged) null else cur.lastAutoSyncedSummary,
            manualOverridePolePairs = if (deviceChanged) false else cur.manualOverridePolePairs,
            manualOverrideWheelCircumference = if (deviceChanged) false else cur.manualOverrideWheelCircumference,
            manualOverrideGearRatio = if (deviceChanged) false else cur.manualOverrideGearRatio
        ).normalized()
        updateExternalControllerConfig(next)
        appendLog("已选择外接控制器：${device.name} (${device.id} · ${next.kind.displayName})", "CTRL")
    }

    fun toggleExternalControllerConnection() {
        if (_uiState.value.isControllerActive) {
            disconnectExternalController()
        } else {
            connectExternalController()
        }
    }

    fun connectExternalController(disableDemoImmediately: Boolean = true) {
        val cfg = _uiState.value.externalControllerConfig.normalized()
        if (!cfg.enabled) {
            appendLog("请先在「设置 → 外接控制器」启用外接控制器连接", "CTRL")
            return
        }
        if (!cfg.isDeviceConfigured) {
            appendLog("尚未选择外接控制器，请先扫描并选择设备", "CTRL")
            return
        }
        if (!AndroidBleTransport.hasPermissions(appContext)) {
            appendLog("缺少蓝牙权限，无法连接外接控制器", "CTRL")
            return
        }
        if (_uiState.value.isDemoMode) {
            if (disableDemoImmediately) {
                setDemoMode(false)
                disableDemoOnceControllerConnects = false
                appendLog("连接外接控制器时已自动关闭模拟骑行模式", "CTRL")
            } else {
                disableDemoOnceControllerConnects = true
            }
        }
        externalControllerClient.connect(cfg)
    }

    fun disconnectExternalController() {
        disableDemoOnceControllerConnects = false
        externalControllerClient.disconnect()
    }

    fun requestReSyncControllerParams() {
        externalControllerClient.requestReSyncAutoParams()
    }

    fun startExternalControllerScan() {
        val savedId = _uiState.value.externalControllerConfig.preferredDeviceID
        controllerDeviceScan.start { it.id == savedId || ExternalControllerRegistry.matchedKind(it) != null }
        bleTransport.controllerChannel.startScan()
        appendLog("开始扫描附近外接控制器…", "CTRL")
    }

    fun stopExternalControllerScan() {
        controllerDeviceScan.stop()
        bleTransport.controllerChannel.stopScan()
    }

    private fun maybeAutoConnectAndCastOnP2p(
        goIp: String,
        name: String,
        ifaceName: String?,
        triggerReason: String = "检测到九号 Wi-Fi Direct"
    ) {
        val s = _uiState.value
        if (s.dashboardModel.brand != DashboardBrand.NINEBOT) return
        if (!s.hasEverConnectedBle || !s.autoConnectAndCastOnP2p) return
        val goKey = "$goIp|${ifaceName ?: ""}"
        if (s.isStreamingToNinebot) return
        if (userManuallyStoppedP2pKey == goKey || stoppedByDashboardExitP2pKey == goKey || autoTriggeredP2pKey == goKey) return

        if (!s.hasValidBleCredentials) {
            appendLog("Wi-Fi Direct 已连 $name，但尚未配置蓝牙密钥，已跳过自动连蓝牙并投屏", "P2P")
            return
        }
        if (s.bleState is NinebotBLEConnectionState.KeyInvalid) return

        val isPoweredOff = synchronized(autoWakeDelayLock) { vehicleBootGuard.isConfirmedPoweredOff } ||
            s.bleTelemetry.effectiveVehiclePoweredOn == false
        if (isPoweredOff) {
            cancelPendingAutoCastDelay()
            appendLog("[$triggerReason] 已连仪表 $name，但车辆当前处于关机/锁车状态，等待开机后再自动投屏", "P2P")
            return
        }

        val now = uptimeSec()
        val (bootWaitSec, targetUptime) = synchronized(autoWakeDelayLock) {
            vehicleBootGuard.observeDashboardLink(goKey, now, armSettleIfNew = true)
            vehicleBootGuard.remainingDelay(now) to vehicleBootGuard.bootReadyAtUptime
        }
        if (bootWaitSec > 0.05) {
            bleClient.deferTFTWrites(bootWaitSec, reason = "车机启动缓冲")
            if (!s.isBleActive && AndroidBleTransport.hasPermissions(appContext)) {
                connectBle(disableDemoImmediately = false, isAutoInitiated = true)
            }
            scheduleDelayedAutoCastOnP2p(
                goKey = goKey,
                goIp = goIp,
                name = name,
                ifaceName = ifaceName,
                targetUptime = targetUptime,
                delaySec = bootWaitSec,
                triggerReason = triggerReason
            )
            return
        }

        cancelPendingAutoCastDelay()
        if (s.linkMode != LinkMode.WIFI_DIRECT_P2P) {
            setLinkMode(LinkMode.WIFI_DIRECT_P2P)
        }
        autoTriggeredP2pKey = goKey
        appendLog("[$triggerReason] 检测到已连接九号 Wi-Fi Direct（$name · $goIp）且存在有效蓝牙密钥，自动连接蓝牙并开启投屏", "P2P")
        startNinebotStreaming(isAutoInitiated = true)
    }

    private val bleCredentialLock = Any()

    fun saveBleCredentials(credentials: NinebotBLECredentials) {
        try {
            var switchedVehicle = false
            var resetNaviTheme = false
            synchronized(bleCredentialLock) {
                val curSnap = _uiState.value
                val previousSN = curSnap.bleCredentials?.normalizedSN
                switchedVehicle = !previousSN.isNullOrEmpty() && previousSN != credentials.normalizedSN
                val shouldDisconnectExisting = switchedVehicle ||
                    (curSnap.isBleActive && curSnap.activeBleCredentialSource == NinebotBLECredentialSource.ONE_CLICK_PAIRED)
                if (shouldDisconnectExisting) {
                    // Invalidate any in-flight connection so stale callbacks cannot cross-contaminate slots,
                    // and allow the higher-priority offline credential to take effect on next connect.
                    if (switchedVehicle) {
                        bleClient.configureTFTNaviTheme(null)
                    }
                    bleClient.disconnect()
                }
                credentialStore.saveCredentials(credentials)
                if (switchedVehicle && curSnap.bleTFTNaviThemeMode.isEnabled) {
                    prefs.edit().putString("nd_ble_tft_navi_theme_mode", NinebotTFTNaviThemeMode.OFF.rawValue).apply()
                    bleClient.configureTFTNaviTheme(null)
                    resetNaviTheme = true
                }
                _uiState.update { cur ->
                    cur.copy(
                        bleCredentials = credentials,
                        bleTFTNaviThemeMode = if (resetNaviTheme) NinebotTFTNaviThemeMode.OFF else cur.bleTFTNaviThemeMode,
                        bleState = if (cur.bleState is NinebotBLEConnectionState.KeyInvalid) {
                            NinebotBLEConnectionState.Disconnected
                        } else {
                            cur.bleState
                        }
                    )
                }
            }
            if (resetNaviTheme) {
                appendLog("检测到更换车辆凭证，已断开旧连接并自动关闭仪表字体颜色同步，连上新车后请按需重新开启", "BLE")
            } else if (switchedVehicle) {
                appendLog("检测到更换车辆凭证，已断开旧车辆蓝牙连接", "BLE")
            }
            appendLog("已保存手动离线蓝牙凭证到 Android Keystore（优先读取）：SN=${credentials.normalizedSN} | 状态=${credentials.authorizationStatusSummary()}", "BLE")
            val primaryMac = _uiState.value.primaryBleCandidate?.credentials?.preferredDeviceAddress
                ?: credentials.preferredDeviceAddress
            linkManager.p2pManager.setKnownVehicleBleMac(primaryMac)
            val p2p = _uiState.value.p2pState
            val goIp = p2p.groupOwnerAddress
            if (_uiState.value.autoConnectAndCastOnP2p && p2p.isVerifiedNinebotGo && !goIp.isNullOrBlank()) {
                maybeAutoConnectAndCastOnP2p(goIp, p2p.connectedDeviceName ?: "Ninebot-P2P", p2p.interfaceName)
            }
        } catch (t: Throwable) {
            appendLog("保存离线蓝牙凭证失败：${t.message}", "BLE")
        }
    }

    private fun commitPairedBleCredentials(credentials: NinebotBLECredentials): NinebotBLEPairingPersistenceResult {
        var resetNaviTheme = false
        val persistResult: NinebotBLEPairingPersistenceResult
        synchronized(bleCredentialLock) {
            val curSnap = _uiState.value
            persistResult = NinebotBLEPairingPersistence.commitPairedCredentials(
                credentials = credentials,
                previousPaired = curSnap.pairedBleCredentials,
                store = credentialStore,
                platformFailureMessage = "车辆已确认配对，但未能将蓝牙凭证存入系统安全存储。请解锁手机后重新配对。"
            )
            if (persistResult is NinebotBLEPairingPersistenceResult.Saved) {
                if (persistResult.switchedVehicle && curSnap.bleTFTNaviThemeMode.isEnabled) {
                    prefs.edit().putString("nd_ble_tft_navi_theme_mode", NinebotTFTNaviThemeMode.OFF.rawValue).apply()
                    bleClient.configureTFTNaviTheme(null)
                    resetNaviTheme = true
                }
                _uiState.update { cur ->
                    cur.copy(
                        pairedBleCredentials = persistResult.credentials,
                        bleTFTNaviThemeMode = if (resetNaviTheme) NinebotTFTNaviThemeMode.OFF else cur.bleTFTNaviThemeMode,
                        bleState = if (cur.bleState is NinebotBLEConnectionState.KeyInvalid) {
                            NinebotBLEConnectionState.Disconnected
                        } else {
                            cur.bleState
                        }
                    )
                }
            }
        }
        if (persistResult is NinebotBLEPairingPersistenceResult.Saved) {
            if (resetNaviTheme) {
                appendLog("检测到一键配对更换车辆，已自动关闭仪表字体颜色同步，连上新车后请按需重新开启", "BLE")
            }
            val priorityHint = if (_uiState.value.bleCredentials?.isConfigured == true) "（备用，离线凭证优先）" else ""
            appendLog("已保存本机一键配对密钥到 Android Keystore$priorityHint：SN=${credentials.normalizedSN}", "BLE")
            val primaryMac = _uiState.value.primaryBleCandidate?.credentials?.preferredDeviceAddress
                ?: credentials.preferredDeviceAddress
            linkManager.p2pManager.setKnownVehicleBleMac(primaryMac)
        }
        return persistResult
    }

    private fun handleBlePairingState(state: NinebotBLEPairingState, sessionEpoch: Long) {
        if (sessionEpoch != currentPairingSessionEpoch() || state != blePairingClient.state) return
        if (!state.isActive) {
            bleTransportSwitch.setActiveMode(NinebotBLETransportSwitch.Mode.TELEMETRY)
        }
        if (state !is NinebotBLEPairingState.Succeeded) {
            _uiState.update { cur -> cur.copy(blePairingState = state) }
            return
        }

        val credentials = state.credentials
        when (val persistResult = commitPairedBleCredentials(credentials)) {
            is NinebotBLEPairingPersistenceResult.Failed -> {
                advancePairingSessionEpoch()
                blePairingClient.clearTerminalState()
                _uiState.update { cur ->
                    cur.copy(blePairingState = NinebotBLEPairingState.Failed(persistResult.userMessage))
                }
                appendLog("保存本机配对密钥失败：${persistResult.underlyingErrorDescription}", "BLE")
                return
            }
            is NinebotBLEPairingPersistenceResult.Saved -> Unit
        }

        prefs.edit()
            .putBoolean("nd_has_ever_connected_ble", true)
            .putBoolean("nd_ble_tft_trigger", true)
            .apply()
        _uiState.update { cur ->
            cur.copy(
                blePairingState = state,
                hasEverConnectedBle = true,
                bleProjectionTriggerEnabled = true
            )
        }
        bleClient.configureTFTProjection(true, _uiState.value.bleProjectionMode)
        val p2p = _uiState.value.p2pState
        val goIp = p2p.groupOwnerAddress
        if (_uiState.value.autoConnectAndCastOnP2p && p2p.isVerifiedNinebotGo && !goIp.isNullOrBlank()) {
            maybeAutoConnectAndCastOnP2p(goIp, p2p.connectedDeviceName ?: "Ninebot-P2P", p2p.interfaceName)
        }
        appendLog("一键蓝牙配对成功（SN=${credentials.normalizedSN}），已保存为本机配对密钥并自动开启「投屏时自动开启仪表画面」，即将自动建立蓝牙连接", "BLE")
        renderExecutor.schedule({
            if (sessionEpoch == currentPairingSessionEpoch() &&
                blePairingClient.state == state &&
                _uiState.value.pairedBleCredentials == credentials &&
                !_uiState.value.isBleActive
            ) {
                connectBle(disableDemoImmediately = false)
            }
        }, 350L, TimeUnit.MILLISECONDS)
    }

    fun clearBleCredentials() {
        val hasRemainingPaired = _uiState.value.pairedBleCredentials?.isConfigured == true
        if (!hasRemainingPaired) {
            userManuallyDisconnectedBle = false
            autoBleConnectInFlight = false
            // Synchronously revoke write authorization and connection request BEFORE deleting the last credentials
            // so any concurrent in-flight auth callback cannot emit a stale 0x06 frame or write credentials back.
            advancePairingSessionEpoch()
            blePairingClient.cancelPairing()
            blePairingClient.clearTerminalState()
            bleTransportSwitch.setActiveMode(NinebotBLETransportSwitch.Mode.TELEMETRY)
            bleClient.configureTFTNaviTheme(null)
            bleClient.configureTFTProjection(false, _uiState.value.bleProjectionMode)
            bleClient.disconnect()
        } else if (_uiState.value.isBleActive &&
            _uiState.value.activeBleCredentialSource != NinebotBLECredentialSource.ONE_CLICK_PAIRED
        ) {
            bleClient.disconnect()
        }
        synchronized(bleCredentialLock) {
            val stillHasPaired = _uiState.value.pairedBleCredentials?.isConfigured == true
            if (!stillHasPaired) {
                prefs.edit()
                    .putBoolean("nd_has_ever_connected_ble", false)
                    .putBoolean("nd_auto_cast_on_p2p", false)
                    .putBoolean("nd_ble_tft_trigger", false)
                    .putString("nd_ble_tft_navi_theme_mode", NinebotTFTNaviThemeMode.OFF.rawValue)
                    .apply()
            }
            try {
                credentialStore.deleteCredentials()
                _uiState.update { cur ->
                    cur.copy(
                        bleCredentials = null,
                        bleState = if (cur.bleState is NinebotBLEConnectionState.KeyInvalid) {
                            NinebotBLEConnectionState.Disconnected
                        } else {
                            cur.bleState
                        },
                        blePairingState = if (!stillHasPaired) NinebotBLEPairingState.Idle else cur.blePairingState,
                        hasEverConnectedBle = if (!stillHasPaired) false else cur.hasEverConnectedBle,
                        autoConnectAndCastOnP2p = if (!stillHasPaired) false else cur.autoConnectAndCastOnP2p,
                        bleProjectionTriggerEnabled = if (!stillHasPaired) false else cur.bleProjectionTriggerEnabled,
                        bleTFTNaviThemeMode = if (!stillHasPaired) NinebotTFTNaviThemeMode.OFF else cur.bleTFTNaviThemeMode
                    )
                }
                val remainingMac = _uiState.value.primaryBleCandidate?.credentials?.preferredDeviceAddress
                linkManager.p2pManager.setKnownVehicleBleMac(remainingMac)
                if (stillHasPaired) {
                    appendLog("已清除手动离线蓝牙凭证（保留本机一键配对密钥）", "BLE")
                } else {
                    appendLog("已清除 Android Keystore 中的离线蓝牙凭证（已重新锁定自动联动与仪表显示实验设置）", "BLE")
                }
            } catch (t: Throwable) {
                appendLog("清除离线蓝牙凭证失败：${t.message}", "BLE")
            }
        }
    }

    fun clearPairedBleCredentials() {
        advancePairingSessionEpoch()
        blePairingClient.cancelPairing()
        blePairingClient.clearTerminalState()
        bleTransportSwitch.setActiveMode(NinebotBLETransportSwitch.Mode.TELEMETRY)
        val hasRemainingOffline = _uiState.value.bleCredentials?.isConfigured == true
        if (!hasRemainingOffline) {
            userManuallyDisconnectedBle = false
            autoBleConnectInFlight = false
            bleClient.configureTFTNaviTheme(null)
            bleClient.configureTFTProjection(false, _uiState.value.bleProjectionMode)
            bleClient.disconnect()
        } else if (_uiState.value.isBleActive &&
            _uiState.value.activeBleCredentialSource == NinebotBLECredentialSource.ONE_CLICK_PAIRED
        ) {
            bleClient.disconnect()
        }
        synchronized(bleCredentialLock) {
            val stillHasOffline = _uiState.value.bleCredentials?.isConfigured == true
            if (!stillHasOffline) {
                prefs.edit()
                    .putBoolean("nd_has_ever_connected_ble", false)
                    .putBoolean("nd_auto_cast_on_p2p", false)
                    .putBoolean("nd_ble_tft_trigger", false)
                    .putString("nd_ble_tft_navi_theme_mode", NinebotTFTNaviThemeMode.OFF.rawValue)
                    .apply()
            }
            try {
                credentialStore.deletePairedCredentials()
                _uiState.update { cur ->
                    cur.copy(
                        pairedBleCredentials = null,
                        blePairingState = NinebotBLEPairingState.Idle,
                        bleState = if (cur.bleState is NinebotBLEConnectionState.KeyInvalid) {
                            NinebotBLEConnectionState.Disconnected
                        } else {
                            cur.bleState
                        },
                        hasEverConnectedBle = if (!stillHasOffline) false else cur.hasEverConnectedBle,
                        autoConnectAndCastOnP2p = if (!stillHasOffline) false else cur.autoConnectAndCastOnP2p,
                        bleProjectionTriggerEnabled = if (!stillHasOffline) false else cur.bleProjectionTriggerEnabled,
                        bleTFTNaviThemeMode = if (!stillHasOffline) NinebotTFTNaviThemeMode.OFF else cur.bleTFTNaviThemeMode
                    )
                }
                val remainingMac = _uiState.value.primaryBleCandidate?.credentials?.preferredDeviceAddress
                linkManager.p2pManager.setKnownVehicleBleMac(remainingMac)
                if (stillHasOffline) {
                    appendLog("已删除本机一键配对密钥（保留手动离线凭证）", "BLE")
                } else {
                    appendLog("已删除本机一键配对密钥（已重新锁定自动联动与仪表显示实验设置）", "BLE")
                }
            } catch (t: Throwable) {
                appendLog("删除本机配对密钥失败：${t.message}", "BLE")
            }
        }
    }

    fun updateVehicleProfile(profile: NinebotVehicleProfile) {
        _uiState.update { it.copy(vehicleProfile = profile) }
        bleClient.updateProfile(profile)
        syncTFTNaviThemeToBleClient(forceSend = false)
        runCatching { credentialStore.saveProfile(profile) }
        appendLog(
            String.format(
                Locale.US,
                "已应用车型 Profile：%s (BLE=0x%02X DIS=0x%02X VCU=0x%02X TFT=0x%02X 功率解析=%s 续航模式=%s)",
                profile.preset.displayName, profile.bleBoard, profile.disBoard, profile.vcuBoard, profile.tftBoard,
                profile.powerDecodingMode.diagnosticLabel, profile.rangeMode.displayName
            ),
            "BLE"
        )
    }

    fun startBleScan() {
        _uiState.update { it.copy(discoveredBleDevices = emptyList(), discoveredXiaohaReadings = emptyList()) }
        bleTransport.startScan()
        appendLog("开始扫描附近九号车辆与小哈锂电广播…", "BLE")
    }

    fun stopBleScan() {
        bleTransport.stopScan()
    }

    // MARK: - Abstracted Battery & Xiaoha Controls

    fun updateBatterySettings(updated: BatterySettingsConfig, resetEstimator: Boolean = false) {
        val prev = _uiState.value.batterySettings
        val cfg = updated.normalized()
        val clearXiaoha = (prev.xiaohaEnabled && !cfg.xiaohaEnabled) ||
            prev.xiaohaBoundPrefix != cfg.xiaohaBoundPrefix ||
            prev.xiaohaBoundDeviceID != cfg.xiaohaBoundDeviceID

        prefs.edit()
            .putBoolean("nd_bat_xiaoha_enabled", cfg.xiaohaEnabled)
            .putString("nd_bat_xiaoha_prefix", cfg.xiaohaBoundPrefix)
            .putString("nd_bat_xiaoha_device_id", cfg.xiaohaBoundDeviceID)
            .putFloat("nd_bat_xiaoha_interval", cfg.xiaohaScanIntervalSec.toFloat())
            .putString("nd_bat_volt_platform", cfg.voltagePlatform.rawValue)
            .putString("nd_bat_chemistry", cfg.batteryChemistry.rawValue)
            .putFloat("nd_bat_capacity_ah", cfg.batteryCapacityAh.toFloat())
            .putBoolean("nd_bat_force_volt_sim", cfg.forceVoltageSimulation)
            .putBoolean("nd_bat_prefer_integrated_soc", cfg.preferIntegratedSOC)
            .apply()

        if (clearXiaoha) {
            latestXiaohaReadingRef = null
            _uiState.update { it.copy(batterySettings = cfg, latestXiaohaReading = null) }
        } else {
            _uiState.update { it.copy(batterySettings = cfg) }
        }
        if (resetEstimator) {
            renderExecutor.execute { batteryResolver.resetEstimator() }
        }
        applyXiaohaScannerConfig()
        appendLog(
            String.format(
                Locale.US,
                "电量配置已更新：小哈=%s | 平台=%s | 体系=%s | 容量=%.0fAh | 强制电压估算=%s | BMS能量积分=%s",
                if (cfg.xiaohaEnabled) "开(${cfg.xiaohaScanIntervalSec.toInt()}s)" else "关",
                cfg.voltagePlatform.displayName,
                cfg.batteryChemistry.displayName,
                cfg.batteryCapacityAh,
                if (cfg.forceVoltageSimulation) "开" else "关",
                if (cfg.preferIntegratedSOC) "开" else "关"
            ),
            "BAT"
        )
    }

    fun bindXiaohaBattery(reading: XiaohaBatteryReading) {
        val next = _uiState.value.batterySettings.copy(
            xiaohaEnabled = true,
            xiaohaBoundPrefix = reading.devicePrefix,
            xiaohaBoundDeviceID = reading.deviceID
        )
        updateBatterySettings(next)
        latestXiaohaReadingRef = reading
        _uiState.update { it.copy(latestXiaohaReading = reading) }
        appendLog("已绑定小哈锂电：${reading.devicePrefix}（当前 ${reading.percent}%，RSSI=${reading.rssi} dBm）", "BAT")
    }

    fun unbindXiaohaBattery() {
        val next = _uiState.value.batterySettings.copy(
            xiaohaBoundPrefix = null,
            xiaohaBoundDeviceID = null
        )
        updateBatterySettings(next)
        appendLog("已解除小哈电池绑定，切换为自动匹配信号最强的小哈广播", "BAT")
    }

    fun triggerXiaohaScanNow() {
        bleTransport.triggerXiaohaScanNow()
        appendLog("已触发一次小哈锂电蓝牙广播扫描", "BAT")
    }

    private fun applyXiaohaScannerConfig() {
        val cfg = _uiState.value.batterySettings
        bleTransport.configureXiaohaScan(
            enabled = cfg.xiaohaEnabled,
            intervalSec = cfg.xiaohaScanIntervalSec,
            boundPrefix = cfg.xiaohaBoundPrefix,
            boundDeviceID = cfg.xiaohaBoundDeviceID
        )
    }

    // MARK: - Diagnostics & Export

    fun refreshLocalIp() {
        val ip = AndroidNetworkAddress.preferredIPv4()
        cachedLocalIp = ip
        _uiState.update { it.copy(localIp = ip) }
    }

    fun setRedactDiagnosticLogs(enabled: Boolean) {
        logStore.isRedactionEnabled = enabled
        val snapshot = logStore.allEntries(redacted = enabled)
        uiLogsDirtyInBackground = false
        _uiState.update {
            it.copy(
                redactDiagnosticLogs = enabled,
                logs = snapshot
            )
        }
    }

    fun exportDiagnosticText(): String =
        logStore.buildExportText(currentExportMetadata(), redacted = _uiState.value.redactDiagnosticLogs)

    fun exportDiagnosticFile(): File? {
        return try {
            val dir = File(appContext.cacheDir, "exports").apply { mkdirs() }
            val stamp = SimpleDateFormat("yyyyMMdd-HHmmss", Locale.US).format(Date())
            val out = File(dir, "NinebotDash-Android-$stamp.txt")
            out.writeText(exportDiagnosticText(), Charsets.UTF_8)
            appendLog("已生成导出日志文件：${out.name}", "LOG")
            out
        } catch (t: Throwable) {
            appendLog("导出日志文件失败：${t.message}", "LOG")
            null
        }
    }

    fun clearLogs() {
        logStore.clear()
        uiLogsDirtyInBackground = false
        _uiState.update { it.copy(logs = emptyList()) }
        appendLog("日志已清空", "LOG")
    }

    private fun flushLogsToUiStateImmediate() {
        uiLogsDirtyInBackground = false
        val redact = _uiState.value.redactDiagnosticLogs
        val snapshot = logStore.allEntries(redacted = redact)
        _uiState.update { it.copy(logs = snapshot) }
    }

    fun appendLog(message: String, category: String = "SYS") {
        logStore.append(message, category)
        if (!appForeground) {
            uiLogsDirtyInBackground = true
            return
        }
        if (uiLogFlushScheduled.compareAndSet(false, true)) {
            mainHandler.post {
                uiLogFlushScheduled.set(false)
                if (!appForeground) {
                    uiLogsDirtyInBackground = true
                    return@post
                }
                flushLogsToUiStateImmediate()
            }
        }
    }

    // MARK: - Render Loop

    private fun startRenderTimer(fps: Int) {
        synchronized(renderTimerLock) {
            configuredRenderFps = fps.coerceIn(12, 60)
            renderTimer?.cancel(false)
            renderTimer = null
            if (renderPaused) return
            lastTickUptime = uptimeSec()
            val intervalNs = (1_000_000_000.0 / configuredRenderFps.toDouble()).roundToLong()
            renderTimer = renderExecutor.scheduleAtFixedRate({
                runCatching { tickRender() }
            }, 0L, intervalNs, TimeUnit.NANOSECONDS)
        }
    }

    private fun setRenderPaused(paused: Boolean) {
        val shouldResetGate: Boolean
        synchronized(renderTimerLock) {
            if (renderPaused == paused) return
            renderPaused = paused
            if (paused) {
                renderTimer?.cancel(false)
                renderTimer = null
                shouldResetGate = false
            } else {
                renderTimer?.cancel(false)
                lastTickUptime = uptimeSec()
                val intervalNs = (1_000_000_000.0 / configuredRenderFps.toDouble()).roundToLong()
                renderTimer = renderExecutor.scheduleAtFixedRate({
                    runCatching { tickRender() }
                }, 0L, intervalNs, TimeUnit.NANOSECONDS)
                shouldResetGate = true
            }
        }
        if (shouldResetGate) {
            renderExecutor.execute { frameGate.reset() }
        }
    }

    private fun tickRender() {
        val state = _uiState.value
        val hasHttpStream = previewServer.hasActiveStreamClients
        val streamerReady = state.isStreamingToNinebot && streamer.acceptsVideoFrames
        if (streamerReady && !wasStreamerReady) {
            frameGate.reset()
        }
        wasStreamerReady = streamerReady
        if (!BackgroundPowerPolicy.shouldRunRenderLoop(
                appForeground = appForeground,
                isStreaming = state.isStreamingToNinebot,
                streamerAcceptsVideoFrames = streamerReady,
                hasHttpStreamClients = hasHttpStream
            )
        ) {
            return
        }

        val now = uptimeSec()
        val dt = (now - lastTickUptime).coerceIn(0.001, 0.25)
        lastTickUptime = now

        if (now - lastBatteryPollUptime >= 10.0) {
            lastBatteryPollUptime = now
            refreshBatteryCache()
        }

        val stats = streamer.stats
        var snap: TelemetrySnapshot
        var rawBleSpeed: Double? = null
        var compensatedSpeedForDiag: Double? = null
        var diagRawGpsKmh = 0.0
        var diagForwardAccelMps2 = 0.0
        var bleSpeedAgeSec: Double? = null
        var activeDirectSpeedHz = 0.0
        var switchReason: String? = null

        val resolvedBat: ResolvedBatteryState
        if (state.isDemoMode) {
            if (lastNinebotYieldMode) {
                lastNinebotYieldMode = false
                bleClient.setExternalControllerYieldMode(false)
            }
            snap = simulator.advance(
                dt = dt,
                dashboardConnected = stats.isConnected,
                batteryLevel = if (cachedBatteryLevel >= 0.0) cachedBatteryLevel else 0.85,
                navSimpleMode = state.navSimpleModeEnabled,
                includeNavigation = state.demoNavigationEnabled,
                includeTirePressure = state.demoTirePressureEnabled
            ).copy(
                maxScaleKmh = state.maxScaleKmh,
                isCharging = cachedBatteryCharging
            )
            resolvedBat = batteryResolver.resolve(
                isDemoMode = true,
                demoPercent = snap.vehicleBatteryPercent,
                demoVoltage = snap.vehicleBatteryVoltage,
                bleConnected = false,
                bleBatteryPercent = null,
                bleVoltageVolts = null,
                blePowerWatts = null,
                xiaohaReading = null,
                config = state.batterySettings,
                uptimeSec = now
            )
            switchReason = "已进入模拟骑行模式"
        } else {
            snap = sensorProvider.currentSnapshot(
                dashboardConnected = stats.isConnected,
                maxScaleKmh = state.maxScaleKmh,
                batteryLevel = cachedBatteryLevel,
                isCharging = cachedBatteryCharging
            )
            val bleConnected = bleClient.state.isConnected
            val ble = bleClient.telemetry
            val ctrlConnected = externalControllerClient.state.isConnected
            val ctrl = externalControllerClient.telemetry
            val bmsStateSnapshot = smartBMSClient.state
            val bmsConnected = bmsStateSnapshot.isConnected
            val bmsTel = smartBMSClient.telemetry
            val bmsPowerFallback = if (state.bmsConfig.enabled && state.bmsConfig.usePowerFallbackWhenNoVehicleOrController && bmsConnected) {
                bmsTel.dischargePowerWatts
            } else {
                null
            }
            var ctrlImuDeltaKmh = 0.0
            if (state.externalControllerConfig.enabled && state.externalControllerConfig.useControllerSpeed && ctrlConnected) {
                val rawAge = ctrl.lastSpeedUpdatedUptimeSec?.let { max(0.0, now - it) } ?: 0.0
                val leadWindow = minOf(1.0, TelemetrySourceArbiter.DEFAULT_CONTROLLER_BASE_LAG_SEC + minOf(rawAge, 0.45))
                val lead = sensorProvider.controllerLeadDiagnostics(leadWindow, now)
                diagRawGpsKmh = lead.rawGpsSpeedKmh
                diagForwardAccelMps2 = lead.forwardAccelMps2
                if (state.externalControllerConfig.imuLeadCompensationEnabled) {
                    ctrlImuDeltaKmh = lead.imuDeltaKmh
                }
            }
            val arb = TelemetrySourceArbiter.merge(
                baseGpsSnapshot = snap,
                nowUptimeSec = now,
                preferNinebotBLE = state.preferBleTelemetry,
                ninebotConnected = bleConnected,
                ninebotTelemetry = ble,
                ninebotSpeedHz = bleClient.speedPollHz,
                ninebotRangeMode = state.vehicleProfile.rangeMode,
                controllerEnabled = state.externalControllerConfig.enabled,
                useControllerSpeed = state.externalControllerConfig.useControllerSpeed,
                controllerConnected = ctrlConnected,
                controllerTelemetry = ctrl,
                controllerSpeedHz = externalControllerClient.speedPollHz,
                controllerImuDeltaKmh = ctrlImuDeltaKmh,
                bmsPowerFallbackWatts = bmsPowerFallback,
                bmsPeakPowerWatts = if (bmsPowerFallback != null) bmsTel.peakPowerWatts else 0.0,
                bmsPeakRegenWatts = if (bmsPowerFallback != null) bmsTel.peakRegenWatts else 0.0,
                speedHistory = bleSpeedHistory,
                lastHistoryUptimeSec = lastBleHistoryUptime
            )
            snap = arb.snapshot
            rawBleSpeed = arb.rawDirectSpeedForDiag
            compensatedSpeedForDiag = arb.compensatedDirectSpeedForDiag
            bleSpeedAgeSec = arb.directSpeedAgeSec
            activeDirectSpeedHz = arb.activeDirectSpeedHz
            switchReason = arb.sourceSwitchReason
            lastBleHistoryUptime = arb.updatedLastHistoryUptimeSec
            if (arb.controllerOwnsSpeedAndPower != lastNinebotYieldMode) {
                lastNinebotYieldMode = arb.controllerOwnsSpeedAndPower
                bleClient.setExternalControllerYieldMode(arb.controllerOwnsSpeedAndPower)
            }
            if (snap.telemetrySource == TelemetrySource.GPS_IMU && bleSpeedAgeSec != null && bleSpeedAgeSec >= 6.0) {
                if (now - lastBleFallbackDiagUptime >= 15.0) {
                    lastBleFallbackDiagUptime = now
                    appendLog(switchReason ?: "蓝牙车速超时回退 GPS+IMU", "BLE")
                }
            }

            val bmsDevName = (bmsStateSnapshot as? BMSConnectionState.Connected)?.deviceName
                ?.takeIf { it.isNotBlank() }
                ?: state.bmsConfig.deviceNameHint.takeIf { it.isNotBlank() }
            resolvedBat = batteryResolver.resolve(
                isDemoMode = false,
                demoPercent = null,
                demoVoltage = null,
                bleConnected = arb.effectiveBleConnectedForBattery,
                bleBatteryPercent = arb.effectiveBleBatteryPercent,
                bleVoltageVolts = arb.effectiveBleVoltageVolts,
                blePowerWatts = arb.effectiveBlePowerWatts,
                xiaohaReading = latestXiaohaReadingRef,
                config = state.batterySettings,
                uptimeSec = now,
                bmsEnabled = state.bmsConfig.enabled,
                bmsConnected = bmsConnected,
                bmsTelemetry = bmsTel,
                bmsDeviceName = bmsDevName
            )
        }

        snap = snap.copy(
            vehicleBatteryPercent = resolvedBat.percent,
            vehicleBatteryVoltage = resolvedBat.voltageVolts,
            batterySourceKind = resolvedBat.sourceKind,
            batteryNominalVoltage = resolvedBat.nominalVoltage,
            batteryIsEstimated = resolvedBat.isEstimated
        )

        val nbConnForNitro = !state.isDemoMode && bleClient.state.isConnected
        val freshNbForNitro = if (nbConnForNitro) bleClient.telemetry.freshReadings(now) else VehicleBLETelemetry()
        val nitroCfg = NitroBoostConfig(
            enabled = state.nitroEnabled,
            mode = state.nitroMode,
            sensitivity = state.nitroSensitivity,
            algorithmCooldownEnabled = state.nitroAlgorithmCooldownEnabled,
            colorPreset = state.nitroColorPreset,
            strobeDelaySec = state.nitroStrobeDelaySec
        )
        val nitroReading = nitroEngine.step(
            config = nitroCfg,
            dt = dt,
            speedKmh = snap.speedKmh,
            vehiclePowerWatts = snap.vehiclePowerWatts,
            longitudinalG = snap.longitudinalG,
            batteryNominalVoltage = snap.batteryNominalVoltage,
            batteryVoltageVolts = snap.vehicleBatteryVoltage,
            bleConnected = nbConnForNitro,
            factoryNosPercent = freshNbForNitro.nosPercent,
            factoryNosOpen = freshNbForNitro.nosOpen,
            factoryNosUpdatedUptime = freshNbForNitro.lastNosUpdatedUptimeSec,
            isSimulated = state.isDemoMode
        )
        val finalNitro = if (state.isDemoMode && state.demoNitroState == "force") {
            NitroReading(
                isEnabled = true,
                hasTank = true,
                isOpen = true,
                isActive = true,
                levelPercent = 82.0,
                intensity = 1.0,
                isFactorySource = false,
                colorId = state.nitroColorPreset.rawValue,
                strobeDelaySec = state.nitroStrobeDelaySec
            )
        } else if (state.isDemoMode && state.demoNitroState == "off") {
            NitroReading(
                colorId = state.nitroColorPreset.rawValue,
                strobeDelaySec = state.nitroStrobeDelaySec
            )
        } else {
            nitroReading
        }
        snap = snap.copy(nitro = finalNitro)
        if (nitroReading.isActive && !wasNitroActive) {
            val srcLabel = if (nitroReading.isFactorySource) "原厂 0x5E 直读" else "算法自适应爆发"
            appendLog("氮气加速已触发（$srcLabel · 余量 ${nitroReading.levelPercent.roundToInt()}%）", "NOS")
        }
        wasNitroActive = nitroReading.isActive

        val prevBat = lastReportedBattery
        val batChanged = prevBat == null ||
            prevBat.percent != resolvedBat.percent ||
            prevBat.voltageVolts?.let { (it * 10.0).toInt() } != resolvedBat.voltageVolts?.let { (it * 10.0).toInt() } ||
            prevBat.sourceKind != resolvedBat.sourceKind ||
            prevBat.nominalVoltage != resolvedBat.nominalVoltage ||
            prevBat.isEstimated != resolvedBat.isEstimated ||
            prevBat.xiaohaDeviceName != resolvedBat.xiaohaDeviceName ||
            prevBat.bmsDeviceName != resolvedBat.bmsDeviceName ||
            prevBat.bmsProtocolLabel != resolvedBat.bmsProtocolLabel
        if (batChanged) {
            lastReportedBattery = resolvedBat
            _uiState.update { it.copy(resolvedBattery = resolvedBat) }
        }

        if (lastReportedSource != snap.telemetrySource) {
            val prev = lastReportedSource
            lastReportedSource = snap.telemetrySource
            _uiState.update { it.copy(activeTelemetrySource = snap.telemetrySource) }
            if (prev != null && switchReason != null) {
                appendLog(switchReason, "BLE")
            }
        }

        snap = displayAnimator.step(snap, dt)

        // Inject live Amap cycling navigation state + dark street backdrop ONLY outside Demo mode
        // (Demo mode and live guidance are strictly mutually exclusive).
        if (!state.isDemoMode) {
            val liveCoord = sensorProvider.latestCoordinate
            val wgsPt = liveCoord?.let { NavigationGeoPoint(it.latitude, it.longitude) }
            val tileQueryGcj = wgsPt?.let { GeoCoordMath.wgs84ToGcj02(it) } ?: navEngine.currentRoute?.origin
            val curKey = storedAmapKey
            var tileAlign: NavigationTileAlignment? = null
            val navStatusNow = navEngine.currentStatus
            val navSessionActive = navStatusNow == NavigationStatus.PLANNING ||
                navStatusNow == NavigationStatus.NAVIGATING ||
                navStatusNow == NavigationStatus.REROUTING
            val fullScreenMap = state.activeThemeDescriptor.capabilities.usesFullScreenMap
            val effectiveSimpleNav = state.navSimpleModeEnabled && !fullScreenMap
            val wantsMapTiles = state.activeThemeDescriptor.capabilities.usesMapBackdrop &&
                (fullScreenMap || (navSessionActive && !effectiveSimpleNav && state.navDarkMapBackdropEnabled))
            if (wantsMapTiles && tileQueryGcj != null && curKey.isNotEmpty()) {
                val tileStyle = if (fullScreenMap && state.activeThemeDescriptor.isLightAppearance) {
                    AndroidDarkMapTileManager.StyleMode.ORIGINAL_DAYLIGHT
                } else {
                    AndroidDarkMapTileManager.StyleMode.DARK_COCKPIT
                }
                val tile = darkMapTiles.resolveTile(
                    gcjPoint = tileQueryGcj,
                    apiKey = curKey,
                    enabled = true,
                    uptimeSec = now,
                    styleMode = tileStyle,
                    fullScreenCoverage = fullScreenMap
                )
                renderer.setDynamicMapBackdrop(tile?.bitmap)
                if (tile != null) {
                    tileAlign = NavigationTileAlignment(
                        zoom = tile.cell.zoom,
                        centerWorldPx = tile.cell.centerWorldPx,
                        token = tile.token,
                        tileSizePx = tile.tileSizePx
                    )
                }
            } else {
                renderer.setDynamicMapBackdrop(null)
            }
            val navSessionBeforeUpdate = navSessionId.get()
            val navOut = navEngine.update(
                wgs84Point = wgsPt,
                gpsAccuracyMeters = liveCoord?.accuracyMeters ?: snap.gpsAccuracyMeters,
                headingDegrees = liveCoord?.bearingDegrees ?: snap.headingDegrees,
                speedKmh = snap.speedKmh,
                uptime = now,
                tileAlignment = tileAlign,
                fixUptime = liveCoord?.fixUptimeSec,
                simpleMode = effectiveSimpleNav,
                hasValidCourse = liveCoord?.bearingDegrees != null,
                northUp = state.navNorthUp
            )
            if (navOut.hudState.status == NavigationStatus.ARRIVED) {
                val arrivedDestination = navOut.hudState.destinationName
                val travelMode = navOut.hudState.travelMode
                stopNavigationOnArrival(
                    arrivedDestination,
                    expectedSessionId = navSessionBeforeUpdate,
                    keepMapBackdrop = fullScreenMap
                )
                val idleHud = navEngine.update(
                    wgs84Point = wgsPt,
                    gpsAccuracyMeters = liveCoord?.accuracyMeters ?: snap.gpsAccuracyMeters,
                    headingDegrees = liveCoord?.bearingDegrees ?: snap.headingDegrees,
                    speedKmh = snap.speedKmh,
                    uptime = now,
                    tileAlignment = if (fullScreenMap) tileAlign else null,
                    fixUptime = liveCoord?.fixUptimeSec,
                    simpleMode = effectiveSimpleNav,
                    hasValidCourse = liveCoord?.bearingDegrees != null,
                    northUp = state.navNorthUp
                ).hudState
                snap = snap.copy(navigation = if (fullScreenMap) idleHud else NavigationHUDState(travelMode = travelMode))
                lastReportedNavStatus = NavigationStatus.IDLE
                lastReportedNavUptime = now
                frameGate.reset()
            } else {
                snap = snap.copy(navigation = navOut.hudState)
                val rerouteGcj = navOut.currentGcj02
                if (navOut.shouldRequestReroute && rerouteGcj != null) {
                    triggerAutomaticReroute(rerouteGcj)
                }
                if (lastReportedNavStatus != navOut.hudState.status || (now - lastReportedNavUptime) >= 0.6) {
                    lastReportedNavStatus = navOut.hudState.status
                    lastReportedNavUptime = now
                    _uiState.update { it.copy(navHudState = navOut.hudState) }
                }
                voiceCoach.consume(navOut.hudState)
            }

            // Amap weather + rain alert (Spec §5.2): background refresh every 15 min, same Key as navigation.
            val weatherGcj = wgsPt?.let { GeoCoordMath.wgs84ToGcj02(it) }
            if (curKey.isNotEmpty() && _uiState.value.weatherAlertEnabled) {
                if (weatherGcj != null && weatherService.needsRefresh(curKey, weatherGcj, now)) {
                    weatherService.markAttempt(curKey, now)
                    weatherExecutor.execute { weatherService.refreshBlocking(curKey, weatherGcj) }
                }
                snap = snap.copy(weather = weatherService.current)
            }
            demoWeatherSinceSec = 0.0
        } else if (_uiState.value.weatherAlertEnabled) {
            // Simulated ride: sample banner only while the rain alert switch is on.
            renderer.setDynamicMapBackdrop(null)
            if (demoWeatherSinceSec <= 0.0) {
                demoWeatherSinceSec = snap.timestampMs / 1000.0
            }
            snap = snap.copy(
                weather = WeatherReading(
                    conditionText = "多云",
                    temperatureC = 18.0,
                    rainAlert = WeatherReading.ALERT_RAIN_LATER,
                    alertText = "今天白天有小雨 · 记得带雨具",
                    alertSinceSec = demoWeatherSinceSec
                )
            )
        } else {
            renderer.setDynamicMapBackdrop(null)
            demoWeatherSinceSec = 0.0
        }

        lastRenderedSnapshot = snap
        lastRenderedSnapshotUptime = now

        val isCtrlDiag = snap.telemetrySource == TelemetrySource.EXTERNAL_CONTROLLER
        val diagInterval = if (isCtrlDiag) 1.0 else 5.0
        val diagActiveMotion = (rawBleSpeed ?: 0.0) >= 0.5 ||
            snap.speedKmh >= 0.5 ||
            (isCtrlDiag && kotlin.math.abs(snap.vehiclePowerWatts ?: 0.0) >= 100.0)
        if (rawBleSpeed != null && now - lastBleDiagLogUptime >= diagInterval && diagActiveMotion) {
            lastBleDiagLogUptime = now
            val hz = activeDirectSpeedHz
            val ageMs = (bleSpeedAgeSec ?: 0.0) * 1000.0
            val pwrStr = TelemetrySnapshot.formatPower(snap.vehiclePowerWatts, compact = true)
            val gearSuffix = if (snap.vehicleGear.hasData && snap.vehicleGear.rawValue != null) {
                " | 档位=${snap.vehicleGear.label}(${snap.vehicleGear.rawValue})"
            } else {
                ""
            }
            if (isCtrlDiag) {
                val comp = compensatedSpeedForDiag ?: rawBleSpeed
                appendLog(
                    String.format(
                        Locale.US,
                        "外控 实时遥测：原始=%.1f -> 补偿=%.1f | 仪表=%.1f km/h | GPS=%.1f aFwd=%+.2fm/s² | 刷新=%.1fHz (%.0fms前) | 功率=%s%s",
                        rawBleSpeed, comp, snap.speedKmh, diagRawGpsKmh, diagForwardAccelMps2, hz, ageMs, pwrStr, gearSuffix
                    ),
                    "CTRL"
                )
            } else {
                appendLog(
                    String.format(
                        Locale.US,
                        "BLE 实时遥测：原始=%.1f | 仪表=%.1f km/h | 车速刷新=%.1fHz (%.0fms前) | 功率=%s%s",
                        rawBleSpeed, snap.speedKmh, hz, ageMs, pwrStr, gearSuffix
                    ),
                    "BLE"
                )
            }
        }

        snap = if (state.activeThemeDescriptor.capabilities.supportsCustomWallpaper && activeWallpaperThemeId == state.activeThemeDescriptor.id) {
            snap.copy(wallpaper = activeWallpaperPresentation)
        } else {
            snap.copy(wallpaper = WallpaperPresentation())
        }

        val needHttpJpeg = hasHttpStream && (now - lastHttpPreviewEncodeUptime) >= 0.065
        val needHttpStatus = hasHttpStream && (now - lastHttpStatusUpdateUptime) >= 0.25
        val shouldSendNinebot = streamerReady && frameGate.shouldSend(
            snapshot = snap,
            themeId = state.activeThemeDescriptor.id,
            capabilities = state.activeThemeDescriptor.capabilities,
            uptime = now,
            antiPreempt = state.antiPreemptKeepalive || stats.portConflictDetected,
            antiPreemptInterval = if (state.dashboardModel.codec == NinebotTransportCodec.JPEG_UDP) 0.30 else 0.20
        )

        if ((needHttpJpeg || needHttpStatus) && (now - lastLocalIpRefreshUptime >= 5.0)) {
            lastLocalIpRefreshUptime = now
            cachedLocalIp = AndroidNetworkAddress.preferredIPv4()
            _uiState.update { it.copy(localIp = cachedLocalIp) }
        }

        val needRender = appForeground || needHttpJpeg || shouldSendNinebot
        var jpegBytes: ByteArray? = null
        if (needRender) {
            synchronized(renderLock) {
                val activePhoneProfile = if (!state.isStreamingToNinebot) phoneDashboardProfile else null
                val renderProfile = activePhoneProfile ?: state.dashboardModel.screenProfile
                val drawKeepouts = if (activePhoneProfile != null) false else state.drawKeepoutGuides
                val bmp = renderer.renderFrame(
                    snap,
                    state.activeThemeSelection,
                    renderProfile,
                    drawKeepouts
                )
                if (shouldSendNinebot) {
                    streamer.submitFrame(bmp)
                }
                if (appForeground) {
                    _previewBitmap.value = bmp.copy(Bitmap.Config.ARGB_8888, false)
                }
                if (needHttpJpeg) {
                    jpegBytes = renderer.encodeJpeg(bmp, quality = 80)
                }
            }
        }

        if (needHttpJpeg || needHttpStatus) {
            val payload = buildPreviewStatusPayload(snap, state, stats)
            if (needHttpJpeg && jpegBytes != null) {
                lastHttpPreviewEncodeUptime = now
                lastHttpStatusUpdateUptime = now
                previewServer.updateFrame(jpegBytes!!, payload)
            } else if (needHttpStatus) {
                lastHttpStatusUpdateUptime = now
                previewServer.updateStatus(payload)
            }
        }
    }

    private fun buildPreviewStatusPayload(
        snap: TelemetrySnapshot,
        state: DashboardUiState,
        stats: NinebotStreamStats
    ): PreviewStatusPayload {
        val endpoint = linkManager.resolveEndpoint()
        return PreviewStatusPayload(
            theme = state.activeThemeDescriptor.id,
            demoMode = state.isDemoMode,
            demoNavEnabled = state.demoNavigationEnabled,
            demoTirePressureEnabled = state.demoTirePressureEnabled,
            demoNitroState = state.demoNitroState,
            nitroColor = state.nitroColorPreset.rawValue,
            nitroActive = snap.nitro.isActive,
            speedKmh = snap.speedKmh,
            maxSpeedKmh = snap.maxSpeedKmh,
            tripDistanceKm = snap.tripDistanceKm,
            leanAngleDeg = snap.leanAngleDeg,
            vehiclePowerWatts = snap.vehiclePowerWatts,
            vehicleBatteryPercent = snap.vehicleBatteryPercent,
            vehicleBatteryVoltage = snap.vehicleBatteryVoltage,
            batterySource = snap.batterySourceKind.rawValue,
            batteryEstimated = snap.batteryIsEstimated,
            vehicleRangeKm = snap.vehicleRangeKm,
            frontTireBar = snap.tirePressure.frontPressureBar,
            rearTireBar = snap.tirePressure.rearPressureBar,
            frontTireTempC = snap.tirePressure.frontTemperatureC,
            rearTireTempC = snap.tirePressure.rearTemperatureC,
            vehicleGearLabel = if (snap.vehicleGear.hasData) snap.vehicleGear.label else null,
            vehicleGearRaw = snap.vehicleGear.rawValue,
            vehicleGearSource = snap.vehicleGear.source.rawValue,
            bleConnected = snap.bleConnected,
            telemetrySource = snap.telemetrySource.rawValue,
            ninebotRunning = stats.isRunning,
            ninebotConnected = stats.isConnected,
            ninebotStatus = if (stats.isRunning) stats.statusText else "未推流（HTTP 预览中）",
            ninebotTargetIP = endpoint.targetIp,
            currentFps = stats.currentFps,
            currentKbps = stats.currentKbps,
            framesSent = stats.framesSent,
            localIP = cachedLocalIp,
            httpPort = previewServer.port
        )
    }

    // MARK: - On-Device Hardware Self-Test (for TB321FU Verification via /api/selftest)

    private fun runOnDeviceSelfTest(): String {
        val result = JSONObject()
        val checks = JSONObject()
        var allOk = true

        // 1. Render all 5 themes at 848x480 with active telemetry & keepout guides
        val themeResults = JSONObject()
        val sampleSnap = TelemetrySnapshot(
            speedKmh = 66.8,
            maxSpeedKmh = 78.4,
            avgSpeedKmh = 42.3,
            tripDistanceKm = 18.65,
            tripDurationSec = 1584.0,
            altitudeMeters = 128.0,
            headingDegrees = 45.0,
            gpsAccuracyMeters = 4.0,
            hasGPSFix = true,
            leanAngleDeg = 18.5,
            maxLeftLeanDeg = 26.0,
            maxRightLeanDeg = 28.0,
            longitudinalG = 0.42,
            batteryLevel = 0.84,
            vehiclePowerWatts = 2480.0,
            peakPowerWatts = 3250.0,
            peakRegenWatts = -520.0,
            vehicleBatteryPercent = 78,
            vehicleRangeKm = 62.5,
            bleConnected = true,
            telemetrySource = TelemetrySource.VEHICLE_BLE,
            speedHistory = listOf(12.0, 24.0, 38.0, 52.0, 61.0, 74.0, 68.0, 66.8),
            timestampMs = System.currentTimeMillis(),
            isSimulated = false,
            dashboardConnected = true,
            maxScaleKmh = 80.0
        )
        val localRenderer = AndroidDashboardRenderer(appContext)
        var sampleBmp: Bitmap? = null
        for (theme in DashboardTheme.entries) {
            val bmp = localRenderer.renderStandaloneBitmap(sampleSnap, theme, drawKeepoutGuides = false)
            val jpg = localRenderer.encodeJpeg(bmp, 85)
            val ok = bmp.width == 848 && bmp.height == 480 && jpg.size > 5_000
            themeResults.put(theme.rawValue, JSONObject().apply {
                put("width", bmp.width)
                put("height", bmp.height)
                put("jpegBytes", jpg.size)
                put("ok", ok)
            })
            if (!ok) allOk = false
            if (theme == DashboardTheme.MOTO_SPORT) sampleBmp = bmp
        }
        checks.put("themes", themeResults)

        // 2. Real hardware MediaCodec H.264 Baseline encoding (SPS + PPS + IDR + sustained 6-frame output)
        val encJson = JSONObject()
        try {
            val encoder = AndroidH264Encoder(width = 848, height = 480, fps = 15, bitrate = 700_000)
            try {
                var encodedFrame = encoder.encodeBitmap(sampleBmp!!, 0L, forceKeyframe = true)
                if (encodedFrame == null) {
                    encodedFrame = encoder.encodeBitmap(sampleBmp, 66_666L, forceKeyframe = true)
                }
                val bitrateUpdated = encoder.updateBitrate(500_000)
                var secondFrame: com.zyfzsi.ninebotdash.stream.EncodedH264Frame? = null
                var sustainedFrames = if (encodedFrame != null) 1 else 0
                for (idx in 2 until 8) {
                    val f = encoder.encodeBitmap(sampleBmp, idx * 66_666L, forceKeyframe = false)
                    if (f != null) {
                        if (secondFrame == null) secondFrame = f
                        sustainedFrames += 1
                    }
                }
                val hasSps = encodedFrame != null && AnnexBHelper.containsNalType(7, encodedFrame.annexB)
                val hasPps = encodedFrame != null && AnnexBHelper.containsNalType(8, encodedFrame.annexB)
                val hasIdr = encodedFrame != null && AnnexBHelper.containsNalType(5, encodedFrame.annexB)
                val encOk = hasSps && hasPps && hasIdr && (encodedFrame?.annexB?.size ?: 0) > 500 && sustainedFrames >= 5
                encJson.put("ok", encOk)
                encJson.put("codec", encoder.activeCodecDescription)
                encJson.put("keyframeBytes", encodedFrame?.annexB?.size ?: 0)
                encJson.put("secondFrameBytes", secondFrame?.annexB?.size ?: 0)
                encJson.put("sustainedFrames", sustainedFrames)
                encJson.put("hasSps", hasSps)
                encJson.put("hasPps", hasPps)
                encJson.put("hasIdr", hasIdr)
                encJson.put("liveBitrateUpdate", bitrateUpdated)
                if (!encOk) allOk = false
            } finally {
                encoder.release()
            }
        } catch (t: Throwable) {
            encJson.put("ok", false)
            encJson.put("error", t.message ?: t.javaClass.simpleName)
            allOk = false
        }
        checks.put("mediaCodecH264", encJson)

        // 3. Loopback UDP exclusive port conflict detection + heartbeat RTT round-trip
        val udpJson = JSONObject()
        try {
            val holder = DatagramSocket(0, InetAddress.getByName("127.0.0.1"))
            val busyPort = holder.localPort
            val conflictSock = NinebotUdpSocket(
                localIp = "127.0.0.1",
                localPort = busyPort,
                remoteIp = "127.0.0.1",
                remotePort = busyPort,
                allowEphemeralFallback = true
            )
            val detectedConflict = conflictSock.fellBackToEphemeralPort && conflictSock.boundPort != busyPort
            val hb = NinebotPacketizer.makeHeartbeat(7L)
            conflictSock.send(hb)
            val rxBuf = ByteArray(64)
            val rxPkt = DatagramPacket(rxBuf, rxBuf.size)
            holder.soTimeout = 1000
            holder.receive(rxPkt)
            // Simulate Ninebot 5-inch TFT pong reply (sets byte 7 SSRC = 0x01)
            val replyBytes = rxBuf.copyOf(rxPkt.length).also { if (it.size == 20) it[7] = 0x01 }
            val parsed = NinebotPacketizer.parseControlMessage(replyBytes)
            val hbOk = parsed is NinebotPacketizer.ControlMessage.HeartbeatReply && parsed.counter == 7L
            conflictSock.close()
            holder.close()
            val udpOk = detectedConflict && hbOk
            udpJson.put("ok", udpOk)
            udpJson.put("conflictDetected", detectedConflict)
            udpJson.put("heartbeatRoundTrip", hbOk)
            if (!udpOk) allOk = false
        } catch (t: Throwable) {
            udpJson.put("ok", false)
            udpJson.put("error", t.message ?: t.javaClass.simpleName)
            allOk = false
        }
        checks.put("udpLoopbackAndConflict", udpJson)

        // 4. Hardware Android Keystore AES/GCM encrypt/decrypt round-trip (isolated test alias & prefs)
        val ksJson = JSONObject()
        try {
            val testStore = AndroidKeystoreCredentialStore(
                context = appContext,
                keyAlias = "ninebotdash_selftest_key",
                prefsName = "ninebotdash_selftest_prefs"
            )
            val sampleCred = NinebotBLECredentials(
                sn = "N2GSA234567890",
                bleKeyHex = "0123456789abcdef0123456789abcdef"
            )
            testStore.saveCredentials(sampleCred)
            val loaded = testStore.loadCredentials()
            testStore.deleteCredentials()
            val cleared = testStore.loadCredentials()
            val ksOk = loaded?.normalizedSN == sampleCred.normalizedSN &&
                loaded.normalizedBLEKeyHex == sampleCred.normalizedBLEKeyHex &&
                cleared == null
            ksJson.put("ok", ksOk)
            if (!ksOk) allOk = false
        } catch (t: Throwable) {
            ksJson.put("ok", false)
            ksJson.put("error", t.message ?: t.javaClass.simpleName)
            allOk = false
        }
        checks.put("keystoreAesGcm", ksJson)

        result.put("ok", allOk)
        result.put("device", "${Build.MANUFACTURER} ${Build.MODEL} (Android ${Build.VERSION.RELEASE} / API ${Build.VERSION.SDK_INT})")
        result.put("checks", checks)
        return result.toString(2)
    }

    // MARK: - Wiring & Helpers

    private fun loadStoredBleConfig() {
        runCatching {
            var creds = credentialStore.loadCredentials()
            if (!_uiState.value.hasEverConnectedBle &&
                creds != null &&
                creds.protocolKind == NinebotBLEProtocolKind.V2_AUTH &&
                NinebotBLECredentials.preferredManualOfflineProtocol(creds.sn, creds.bleKeyHex) == NinebotBLEProtocolKind.SHORT_FRAME_AUTH
            ) {
                val upgraded = creds.copy(protocolKind = NinebotBLEProtocolKind.SHORT_FRAME_AUTH)
                creds = upgraded
                runCatching { credentialStore.saveCredentials(upgraded) }
            }
            val pairedCreds = credentialStore.loadPairedCredentials()
            val profile = credentialStore.loadProfile() ?: NinebotVehicleProfile.DEFAULT_TWO_WHEELER
            bleClient.updateProfile(profile)
            val primaryMac = NinebotBLECredentialPriorityResolver.primaryCandidate(creds, pairedCreds)
                ?.credentials?.preferredDeviceAddress
            linkManager.p2pManager.setKnownVehicleBleMac(primaryMac)
            _uiState.update {
                it.copy(
                    bleCredentials = creds,
                    pairedBleCredentials = pairedCreds,
                    vehicleProfile = profile
                )
            }
        }.onFailure {
            appendLog("读取 Keystore BLE 配置失败：${it.message}", "BLE")
        }
    }

    private fun syncBrandP2pManagers() {
        val isTupooz = _uiState.value.dashboardModel.brand == DashboardBrand.TUPOOZ
        if (isTupooz) {
            if (_uiState.value.p2pState.isGroupFormed) {
                linkManager.p2pManager.disconnectGroup()
            }
            linkManager.p2pManager.stop()
            tupoozP2pConnector.start()
        } else {
            tupoozP2pConnector.stop()
            linkManager.p2pManager.start()
        }
    }

    private fun setupTupoozP2pCallbacks() {
        tupoozP2pConnector.onLog = { msg -> appendLog(msg, "TUPOOZ") }
        tupoozP2pConnector.onConnected = onConnected@{ ip, name ->
            if (_uiState.value.dashboardModel.brand != DashboardBrand.TUPOOZ) return@onConnected
            if (ip.isNotBlank() && ip != _uiState.value.manualTargetIp) {
                linkManager.setManualTargetIp(ip)
                _uiState.update { it.copy(manualTargetIp = ip) }
            }
            tupoozAutoCastArmed = true
            lastTupoozAutoCastAttemptMs = SystemClock.elapsedRealtime()
            _uiState.update {
                it.copy(
                    tupoozWifiState = TupoozWifiConnector.State(
                        isConnected = true,
                        message = "已通过 Wi-Fi Direct 连接 $name"
                    )
                )
            }
            appendLog("已通过 Wi-Fi Direct 连接突破者车机 $name（$ip），开始投屏", "TUPOOZ")
            refreshLocalIp()
            startNinebotStreaming(forceUnverifiedP2p = true, isAutoInitiated = true)
        }
        tupoozP2pConnector.onDisconnected = {
            if (_uiState.value.dashboardModel.brand == DashboardBrand.TUPOOZ) {
                _uiState.update {
                    it.copy(tupoozWifiState = TupoozWifiConnector.State(message = "车机 Wi-Fi Direct 已断开"))
                }
                if (_uiState.value.isStreamingToNinebot) {
                    stopNinebotStreaming(sendBleStop = false, recordManualStop = false)
                }
                tupoozAutoCastArmed = true
                lastTupoozAutoCastAttemptMs = 0L
                syncTupoozAutoCast()
            }
        }
    }

    private fun setupCallbacks() {
        streamer.onStats = { stats ->
            val wasConnected = wasStreamHeartbeatConnected
            wasStreamHeartbeatConnected = stats.isConnected
            _uiState.update { it.copy(streamStats = stats) }
            if (stats.isConnected && !wasConnected) {
                cancelStreamP2pRecovery(resetAttempt = true)
                var reopenNote: String? = null
                val confirmedPoweredOff = synchronized(autoWakeDelayLock) { vehicleBootGuard.isConfirmedPoweredOff }
                synchronized(streamLifecycleLock) {
                    val cur = _uiState.value
                    val shouldReopenAfterRecovery = needsTftReopenAfterP2pRecovery
                    if (cur.dashboardModel.brand == DashboardBrand.NINEBOT &&
                        cur.isStreamingToNinebot &&
                        cur.hasEverConnectedBle &&
                        cur.bleProjectionTriggerEnabled &&
                        cur.bleState.isConnected &&
                        !confirmedPoweredOff &&
                        cur.bleTelemetry.effectiveVehiclePoweredOn != false &&
                        (cur.tftProjectionState is NinebotTFTProjectionState.NoAckFallback || shouldReopenAfterRecovery)
                    ) {
                        needsTftReopenAfterP2pRecovery = false
                        val settleDelay = NinebotVehicleBootGuard.DEFAULT_SETTLE_DELAY_SEC
                        bleClient.requestTFTProjectionStart(
                            cur.bleProjectionMode,
                            resetDashboardExit = false,
                            delaySec = settleDelay
                        )
                        reopenNote = if (shouldReopenAfterRecovery) {
                            String.format(Locale.US, "仪表 5013 心跳已随直连恢复上线，将在 %.1fs 后补发 0x23:0x71 开屏指令", settleDelay)
                        } else {
                            String.format(Locale.US, "仪表 5013 心跳已上线，将在 %.1fs 后补发一次 0x23:0x71 开屏指令", settleDelay)
                        }
                    }
                }
                reopenNote?.let { appendLog(it, "BLE") }
            }
            if (stats.isConnected && _uiState.value.dashboardModel.brand == DashboardBrand.NINEBOT) {
                val p2p = _uiState.value.p2pState
                if (p2p.isGroupFormed && !p2p.isGroupOwner && !p2p.isVerifiedNinebotGo &&
                    p2p.groupOwnerAddress == stats.targetIP
                ) {
                    linkManager.p2pManager.trustCurrentGroup("已收到仪表 5013 心跳回包")
                }
            }
            if (stats.isRunning && _uiState.value.keepAliveEnabled) {
                val nowSec = uptimeSec()
                val modelTitle = stats.dashboardModel.shortActionTitle
                val statusChanged = stats.statusText != lastNotifStatusText || modelTitle != lastNotifModelTitle
                if (statusChanged || (nowSec - lastNotifUptimeSec) >= 3.0) {
                    lastNotifStatusText = stats.statusText
                    lastNotifModelTitle = modelTitle
                    lastNotifUptimeSec = nowSec
                    DashboardForegroundService.updateNotification(
                        appContext,
                        "${stats.statusText} · ${String.format(Locale.US, "%.1f FPS", stats.currentFps)}",
                        "NinebotDash 正在投屏到$modelTitle"
                    )
                }
            }
        }
        streamer.onVideoDemandChanged = { _ -> syncBackgroundPowerState() }
        streamer.onFatalStartFailure = { failedGen, _ ->
            stopNinebotStreaming(sendBleStop = true, recordManualStop = false, expectedStartGen = failedGen)
        }
        streamer.onLog = { msg -> appendLog(msg, "NINEBOT") }
        streamer.onP2pLinkMissing = {
            val cur = _uiState.value
            if (cur.dashboardModel.brand == DashboardBrand.NINEBOT &&
                cur.isStreamingToNinebot &&
                cur.linkMode == LinkMode.WIFI_DIRECT_P2P
            ) {
                needsTftReopenAfterP2pRecovery = true
                linkManager.p2pManager.refreshConnectionInfo(forceRenotify = true)
                if (!_uiState.value.p2pState.isGroupFormed) {
                    scheduleStreamP2pRecovery("内核 P2P 网卡消失", immediate = false)
                }
            }
        }

        linkManager.p2pManager.onLog = { msg -> appendLog(msg, "P2P") }
        linkManager.p2pManager.onReconnectFailed = { reason ->
            pendingZeehoAutoReconnect = false
            setPendingStreamAfterP2p(false)
            val cur = _uiState.value
            if (cur.dashboardModel.brand == DashboardBrand.NINEBOT &&
                cur.isStreamingToNinebot &&
                cur.linkMode == LinkMode.WIFI_DIRECT_P2P &&
                !cur.p2pState.isGroupFormed &&
                !cur.streamStats.isConnected
            ) {
                scheduleStreamP2pRecovery("上次自动重连未成功：$reason", immediate = false)
            }
        }
        linkManager.p2pManager.onGoReady = { goIp, name, ifaceName ->
            cancelStreamP2pRecovery(resetAttempt = true)
            val ifaceNote = ifaceName?.let { " / $it" } ?: ""
            appendLog("Wi-Fi Direct 已直连仪表 $name ($goIp$ifaceNote)", "P2P")
            val cur = _uiState.value
            val startFromPendingTap = pendingStreamStartAfterP2pReconnect
            val startFromBleAuto = pendingAutoP2pTriggeredByBle
            setPendingStreamAfterP2p(false)
            if (cur.dashboardModel.brand == DashboardBrand.NINEBOT) {
                val goKey = "$goIp|${ifaceName ?: ""}"
                synchronized(autoWakeDelayLock) {
                    vehicleBootGuard.observeDashboardLink(
                        sessionKey = goKey,
                        now = uptimeSec(),
                        armSettleIfNew = !(startFromPendingTap && startFromBleAuto)
                    )
                }
            }
            if (cur.dashboardModel.brand == DashboardBrand.ZEEHO) {
                streamer.setP2pGroupFormed(true)
                pendingZeehoAutoReconnect = false
                if (cur.isStreamingToNinebot && cur.linkMode == LinkMode.WIFI_DIRECT_P2P) {
                    streamer.updateRoute(
                        targetIP = goIp,
                        preferP2pInterface = true,
                        preferredInterfaceName = ifaceName,
                        allowP2pInterfaceFallback = true
                    )
                } else {
                    maybeAutoConnectAndCastZeeho("极核仪表连接就绪")
                }
            } else if (cur.dashboardModel.brand != DashboardBrand.NINEBOT) {
                streamer.setP2pGroupFormed(true)
            } else if (cur.isStreamingToNinebot && cur.linkMode == LinkMode.WIFI_DIRECT_P2P) {
                streamer.setP2pGroupFormed(true)
                streamer.updateRoute(
                    targetIP = goIp,
                    preferP2pInterface = true,
                    preferredInterfaceName = ifaceName,
                    forceReconnectIfDisconnected = true
                )
                var didReopenTft = false
                val confirmedPoweredOff = synchronized(autoWakeDelayLock) { vehicleBootGuard.isConfirmedPoweredOff }
                synchronized(streamLifecycleLock) {
                    val latest = _uiState.value
                    if (needsTftReopenAfterP2pRecovery &&
                        latest.isStreamingToNinebot &&
                        latest.hasEverConnectedBle &&
                        latest.bleProjectionTriggerEnabled &&
                        latest.bleState.isConnected &&
                        !confirmedPoweredOff &&
                        latest.bleTelemetry.effectiveVehiclePoweredOn != false
                    ) {
                        needsTftReopenAfterP2pRecovery = false
                        bleClient.requestTFTProjectionStart(
                            latest.bleProjectionMode,
                            resetDashboardExit = false,
                            delaySec = NinebotVehicleBootGuard.DEFAULT_SETTLE_DELAY_SEC
                        )
                        didReopenTft = true
                    }
                }
                if (didReopenTft) {
                    appendLog(
                        String.format(
                            Locale.US,
                            "Wi-Fi Direct 已重连恢复，将在 %.1fs 后补发 0x23:0x71 开屏指令确保仪表画面恢复",
                            NinebotVehicleBootGuard.DEFAULT_SETTLE_DELAY_SEC
                        ),
                        "BLE"
                    )
                }
            } else if (startFromPendingTap && !startFromBleAuto) {
                streamer.setP2pGroupFormed(true)
                appendLog("一键重连仪表就绪，自动启动仪表投屏", "P2P")
                startNinebotStreaming(isAutoInitiated = false)
            } else if (startFromPendingTap && startFromBleAuto) {
                streamer.setP2pGroupFormed(true)
                maybeAutoConnectAndCastOnP2p(goIp, name, ifaceName, triggerReason = "蓝牙自动直连仪表就绪")
            } else {
                streamer.setP2pGroupFormed(true)
                maybeAutoConnectAndCastOnP2p(goIp, name, ifaceName)
            }
        }
        linkManager.p2pManager.onDisconnected = {
            pendingZeehoAutoReconnect = false
            if (zeehoPauseClearsOnDisconnect) {
                userStoppedZeehoAutoCast = false
                zeehoPauseClearsOnDisconnect = false
            }
            synchronized(autoWakeDelayLock) {
                vehicleBootGuard.observeDashboardLink(null, uptimeSec())
            }
            cancelPendingAutoCastDelay()
            userManuallyStoppedP2pKey = null
            stoppedByDashboardExitP2pKey = null
            confirmedPowerOffSinceDashboardExit = false
            lastIdle5013Reachable = null
            autoTriggeredP2pKey = null
            setPendingStreamAfterP2p(false)
            streamer.setP2pGroupFormed(false)
            val cur = _uiState.value
            if (cur.dashboardModel.brand == DashboardBrand.NINEBOT && cur.isStreamingToNinebot && cur.linkMode == LinkMode.WIFI_DIRECT_P2P) {
                needsTftReopenAfterP2pRecovery = true
                cancelStreamP2pRecovery(resetAttempt = true)
                val canRecover = NinebotP2pManager.shouldAutoRecoverDuringStream(
                    isNinebotBrand = true,
                    isStreamingToNinebot = true,
                    isP2pLinkMode = true,
                    isGroupFormed = false,
                    isStreamHeartbeatConnected = false,
                    isP2pConnecting = false,
                    hasSavedDashboard = cur.p2pState.savedDashboard != null,
                    hasP2pPermissions = NinebotP2pManager.hasPermissions(appContext),
                    vehiclePoweredOn = cur.bleTelemetry.effectiveVehiclePoweredOn,
                    userCancelledRecovery = userCancelledStreamP2pRecovery
                )
                if (canRecover) {
                    appendLog("⚠️ Wi-Fi Direct 组网断开，已暂停编码推流并启动自动重连，恢复后将自动续投", "P2P")
                    scheduleStreamP2pRecovery("Wi-Fi Direct 组网断开", immediate = false)
                } else {
                    appendLog("⚠️ Wi-Fi Direct 组网断开，已暂停编码推流并进入待命，重新连接 P2P 后自动恢复", "P2P")
                }
            }
        }

        sensorProvider.onLog = { msg -> appendLog(msg, "GPS") }

        blePairingClient.connectedDeviceIDProvider = { bleTransport.connectedDeviceAddress }
        blePairingClient.onStateChanged = { state ->
            val emittedEpoch = currentPairingSessionEpoch()
            handleBlePairingState(state, emittedEpoch)
        }
        blePairingClient.onLog = { msg -> appendLog(msg, "BLE") }

        bleClient.onActiveCredentialSourceChanged = { source ->
            _uiState.update { it.copy(activeBleCredentialSource = source) }
        }
        bleClient.onCredentialProtocolResolved = { source, resolvedKind ->
            if (source == NinebotBLECredentialSource.MANUAL_OFFLINE) {
                synchronized(bleCredentialLock) {
                    val current = _uiState.value.bleCredentials
                    if (current != null && current.protocolKind != resolvedKind) {
                        val updated = current.copy(protocolKind = resolvedKind)
                        runCatching { credentialStore.saveCredentials(updated) }
                            .onSuccess {
                                _uiState.update { it.copy(bleCredentials = updated) }
                            }
                    }
                }
            }
        }
        bleClient.onStateChanged = onBleState@{ st ->
            if (st.isConnected && !bleClient.isConnectionRequested) {
                // Discard stale connected callback from a session that was already disconnected or cleared.
                return@onBleState
            }
            val wasConnected = _uiState.value.bleState.isConnected
            _uiState.update { it.copy(bleState = st) }
            if (st.isConnected && !wasConnected) {
                autoBleConnectInFlight = false
                val connectedMac = bleTransport.connectedDeviceAddress
                var stillValidAfterLock = false
                val connectedSN = (st as? NinebotBLEConnectionState.Connected)?.sn?.uppercase(Locale.US).orEmpty()
                if (connectedSN.isNotEmpty() && lastObservedVehicleSn != connectedSN) {
                    lastObservedVehicleSn = connectedSN
                    lastObservedVehiclePoweredOn = null
                    synchronized(autoWakeDelayLock) { vehicleBootGuard.resetPowerMemory() }
                }
                synchronized(bleCredentialLock) {
                    val snap = _uiState.value
                    val activeSource = bleClient.activeCredentialSource
                        ?: snap.activeBleCredentialSource
                        ?: snap.primaryBleCandidate?.source
                    if (snap.hasValidBleCredentials && bleClient.isConnectionRequested && activeSource != null) {
                        stillValidAfterLock = true
                        if (snap.activeBleCredentialSource != activeSource) {
                            _uiState.update { it.copy(activeBleCredentialSource = activeSource) }
                        }
                        if (!connectedMac.isNullOrBlank()) {
                            when (activeSource) {
                                NinebotBLECredentialSource.MANUAL_OFFLINE -> {
                                    val currentCreds = _uiState.value.bleCredentials
                                    if (currentCreds != null &&
                                        (connectedSN.isEmpty() || currentCreds.normalizedSN == connectedSN) &&
                                        currentCreds.preferredDeviceAddress != connectedMac
                                    ) {
                                        val updatedCreds = currentCreds.copy(preferredDeviceAddress = connectedMac)
                                        runCatching { credentialStore.saveCredentials(updatedCreds) }
                                            .onSuccess {
                                                _uiState.update { it.copy(bleCredentials = updatedCreds) }
                                                bleClient.updatePreferredDeviceAddress(connectedMac)
                                                linkManager.p2pManager.setKnownVehicleBleMac(connectedMac)
                                                appendLog("已自动记住离线凭证对应的车辆蓝牙 MAC ($connectedMac)，后续重启将免扫描直连", "BLE")
                                            }
                                            .onFailure {
                                                appendLog("自动保存车辆蓝牙 MAC 失败：${it.message}", "BLE")
                                            }
                                    }
                                }
                                NinebotBLECredentialSource.ONE_CLICK_PAIRED -> {
                                    val currentCreds = _uiState.value.pairedBleCredentials
                                    if (currentCreds != null &&
                                        (connectedSN.isEmpty() || currentCreds.normalizedSN == connectedSN) &&
                                        currentCreds.preferredDeviceAddress != connectedMac
                                    ) {
                                        val updatedCreds = currentCreds.copy(preferredDeviceAddress = connectedMac)
                                        runCatching { credentialStore.savePairedCredentials(updatedCreds) }
                                            .onSuccess {
                                                _uiState.update { it.copy(pairedBleCredentials = updatedCreds) }
                                                bleClient.updatePreferredDeviceAddress(connectedMac)
                                                linkManager.p2pManager.setKnownVehicleBleMac(connectedMac)
                                                appendLog("已自动记住本机配对密钥对应的车辆蓝牙 MAC ($connectedMac)，后续重启将免扫描直连", "BLE")
                                            }
                                            .onFailure {
                                                appendLog("自动保存本机配对蓝牙 MAC 失败：${it.message}", "BLE")
                                            }
                                    }
                                }
                            }
                        }
                        if (!_uiState.value.hasEverConnectedBle) {
                            prefs.edit().putBoolean("nd_has_ever_connected_ble", true).apply()
                            _uiState.update { it.copy(hasEverConnectedBle = true) }
                            appendLog("首次成功连接车辆蓝牙，已解锁自动联动与 BLE 0x23:0x71 开屏设置", "BLE")
                        }
                    }
                }
                if (!stillValidAfterLock) return@onBleState
                if (disableDemoOnceBleConnects) {
                    disableDemoOnceBleConnects = false
                    if (_uiState.value.isDemoMode) {
                        setDemoMode(false)
                        appendLog("车辆蓝牙已认证上线，已自动关闭模拟骑行模式并切换为实车遥测", "BLE")
                    }
                }
                var shouldRecoverStreamP2p = false
                var shouldAutoReconnectP2p = false
                val confirmedPoweredOff = synchronized(autoWakeDelayLock) { vehicleBootGuard.isConfirmedPoweredOff }
                synchronized(streamLifecycleLock) {
                    val cur = _uiState.value
                    if (cur.dashboardModel.brand == DashboardBrand.NINEBOT && cur.isStreamingToNinebot) {
                        val p2pDownDuringStream = cur.linkMode == LinkMode.WIFI_DIRECT_P2P &&
                            !cur.p2pState.isGroupFormed &&
                            !cur.streamStats.isConnected
                        if (p2pDownDuringStream) {
                            needsTftReopenAfterP2pRecovery = true
                            shouldRecoverStreamP2p = true
                        } else if (cur.hasEverConnectedBle && cur.bleProjectionTriggerEnabled) {
                            val now = uptimeSec()
                            val isPoweredOff = confirmedPoweredOff || cur.bleTelemetry.effectiveVehiclePoweredOn == false
                            val allowManualStart = cur.bleTelemetry.effectiveVehiclePoweredOn != false && isRecentManualStreamStart(now)
                            if (!isPoweredOff || allowManualStart) {
                                val delaySec = if (isRecentManualStreamStart(now)) {
                                    0.0
                                } else {
                                    NinebotVehicleBootGuard.DEFAULT_SETTLE_DELAY_SEC
                                }
                                bleClient.requestTFTProjectionStart(
                                    cur.bleProjectionMode,
                                    resetDashboardExit = false,
                                    delaySec = delaySec
                                )
                            } else {
                                needsTftReopenAfterP2pRecovery = true
                            }
                        }
                    } else if (cur.dashboardModel.brand == DashboardBrand.NINEBOT && !cur.isStreamingToNinebot) {
                        shouldAutoReconnectP2p = true
                    }
                }
                if (shouldRecoverStreamP2p) {
                    cancelStreamP2pRecovery(resetAttempt = true)
                    val remainingWaitSec = synchronized(autoWakeDelayLock) { vehicleBootGuard.remainingDelay(uptimeSec()) }
                    if (remainingWaitSec > 0.05) {
                        scheduleStreamP2pRecovery(
                            "车辆蓝牙已连上，等待车机稳定后恢复投屏直连",
                            immediate = false,
                            delayOverrideMs = (remainingWaitSec * 1000.0).toLong()
                        )
                    } else {
                        scheduleStreamP2pRecovery("车辆蓝牙已连上，恢复投屏直连", immediate = true)
                    }
                } else if (shouldAutoReconnectP2p) {
                    val snapNow = _uiState.value
                    if (snapNow.hasEverConnectedBle && snapNow.autoConnectAndCastOnP2p) {
                        synchronized(autoWakeDelayLock) { vehicleBootGuard.armBootSettle(uptimeSec()) }
                        bleClient.deferTFTWrites(NinebotVehicleBootGuard.DEFAULT_SETTLE_DELAY_SEC, reason = "车机启动缓冲")
                    }
                    maybeAutoReconnectP2pAfterBleConnected("车辆蓝牙已连上")
                }
            } else if (!st.isConnected) {
                lastObservedDisStatusRaw = null
                if (!st.isActive) {
                    // Preserve lastObservedVehiclePoweredOn across transient BLE auto-reconnects so
                    // an off->on power transition after link recovery still triggers auto-cast.
                    lastObservedVehiclePoweredOn = null
                    lastObservedVehicleSn = null
                    synchronized(autoWakeDelayLock) { vehicleBootGuard.resetPowerMemory() }
                    autoBleConnectInFlight = false
                    disableDemoOnceBleConnects = false
                    userCancelledBleAutoP2p = false
                    lastBleTriggeredP2pAutoUptime = Double.NEGATIVE_INFINITY
                    if (pendingAutoP2pTriggeredByBle) {
                        cancelPendingP2pReconnect(userInitiated = false)
                    }
                }
            }
        }
        bleClient.onTelemetryUpdated = { tel ->
            _uiState.update { it.copy(bleTelemetry = tel) }

            val rawStatus = tel.disStatusRaw
            val rawPower = tel.mainPowerRaw
            if (rawStatus != null) {
                val isOn = (rawStatus and 0x0002) == 0
                val prevRaw = lastObservedDisStatusRaw
                lastObservedDisStatusRaw = rawStatus
                if (prevRaw != null) {
                    val prevOn = (prevRaw and 0x0002) == 0
                    if (prevOn != isOn) {
                        appendLog(
                            String.format(
                                Locale.US,
                                "车辆电源/锁车状态变化：%s -> %s (DIS 0xB2: 0x%04X -> 0x%04X)",
                                if (prevOn) "开机" else "关机锁车",
                                if (isOn) "开机" else "关机锁车",
                                prevRaw,
                                rawStatus
                            ),
                            "BLE"
                        )
                    }
                } else {
                    appendLog(
                        String.format(
                            Locale.US,
                            "已读取车辆电源/锁车状态：%s (DIS 0xB2=0x%04X)",
                            if (isOn) "开机" else "关机锁车",
                            rawStatus
                        ),
                        "BLE"
                    )
                }
                handleObservedVehiclePowerState(isOn = isOn)
            } else if (!tel.disStatusSupported && rawPower != null) {
                val isOn = rawPower != 0
                val prev = lastObservedVehiclePoweredOn
                if (prev != null && prev != isOn) {
                    appendLog(
                        "车辆主电源状态变化：${if (prev) "开机" else "关机"} -> ${if (isOn) "开机" else "关机"} (VCU 0x03=$rawPower)",
                        "BLE"
                    )
                } else if (prev == null) {
                    appendLog(
                        "已读取车辆主电源状态：${if (isOn) "开机" else "关机"} (VCU 0x03=$rawPower)",
                        "BLE"
                    )
                }
                handleObservedVehiclePowerState(isOn = isOn)
            }

            // Lightweight 3s idle UDP 5013 probe after 0xFF exit for fast wake
            val cur = _uiState.value
            val p2p = cur.p2pState
            val goIp = p2p.groupOwnerAddress
            val nowSec = uptimeSec()
            if (cur.dashboardModel.brand == DashboardBrand.NINEBOT &&
                cur.hasEverConnectedBle &&
                cur.autoConnectAndCastOnP2p &&
                !cur.isStreamingToNinebot &&
                stoppedByDashboardExitP2pKey != null &&
                p2p.isVerifiedNinebotGo &&
                !goIp.isNullOrBlank() &&
                nowSec - lastIdle5013ProbeUptime >= 3.0
            ) {
                lastIdle5013ProbeUptime = nowSec
                idle5013Counter += 1L
                probeIdleDashboard5013(goIp, idle5013Counter)
            }
        }
        bleClient.onTFTProjectionStateChanged = { tftState ->
            val wasActive = _uiState.value.tftProjectionState is NinebotTFTProjectionState.Active
            _uiState.update { it.copy(tftProjectionState = tftState) }
            if (!wasActive && tftState is NinebotTFTProjectionState.Active && _uiState.value.isStreamingToNinebot) {
                streamer.notifyExternalWakeTrigger()
            }
        }
        bleClient.onTFTDashboardExited = {
            mainHandler.post {
                if (_uiState.value.dashboardModel.brand == DashboardBrand.NINEBOT && _uiState.value.isStreamingToNinebot) {
                    confirmedPowerOffSinceDashboardExit = (_uiState.value.bleTelemetry.effectiveVehiclePoweredOn == false)
                    lastIdle5013Reachable = null
                    lastIdle5013ProbeUptime = 0.0
                    appendLog("收到车机 0x23:0x71/0xFF 退出通知，已回空载荷 ACK 并自动停止推流（保留蓝牙遥测）", "BLE")
                    stopNinebotStreaming(sendBleStop = false, recordManualStop = false, fromDashboardExit = true)
                }
            }
        }
        bleClient.onLog = { msg -> appendLog(msg, "BLE") }
        bleTransport.onConnectedDeviceAddress = { mac ->
            linkManager.p2pManager.setKnownVehicleBleMac(mac)
        }
        val prevAdapterCb = bleTransport.onAdapterStateChanged
        bleTransport.onAdapterStateChanged = { adapterState ->
            prevAdapterCb?.invoke(adapterState)
            if (adapterState == BLEAdapterState.POWERED_ON) {
                maybeAutoConnectBleOnForeground("系统蓝牙已开启")
            }
        }
        bleTransport.onXiaohaReading = { reading ->
            val prev = latestXiaohaReadingRef
            latestXiaohaReadingRef = reading
            _uiState.update { it.copy(latestXiaohaReading = reading) }
            if (prev?.percent != reading.percent || prev.devicePrefix != reading.devicePrefix) {
                appendLog("小哈锂电广播更新：${reading.rawName} -> ${reading.percent}% (RSSI=${reading.rssi} dBm)", "BAT")
            }
        }
        bleTransport.onDiscoveredDevice = { dev ->
            val xh = dev.xiaohaReading
            _uiState.update { cur ->
                val list = cur.discoveredBleDevices.toMutableList()
                val idx = list.indexOfFirst { it.id == dev.id }
                if (idx >= 0) list[idx] = dev else list.add(dev)
                list.sortWith(
                    compareByDescending<BLEDiscoveredDevice> { it.ninebotAdvertisement?.supportsLocalPairing == true }
                        .thenByDescending { it.looksLikeNinebotSN }
                        .thenByDescending { it.advertisesNUS }
                        .thenByDescending { it.rssi }
                )
                val xhList = if (xh != null) {
                    val m = cur.discoveredXiaohaReadings.toMutableList()
                    val xi = m.indexOfFirst { it.devicePrefix == xh.devicePrefix }
                    if (xi >= 0) m[xi] = xh else m.add(xh)
                    m.sortByDescending { it.rssi }
                    m
                } else {
                    cur.discoveredXiaohaReadings
                }
                cur.copy(discoveredBleDevices = list, discoveredXiaohaReadings = xhList)
            }
        }

        externalControllerClient.onStateChanged = { st ->
            val wasConnected = _uiState.value.controllerState.isConnected
            _uiState.update { it.copy(controllerState = st) }
            syncGearPollingModeToBleClient()
            if (st.isConnected && !wasConnected) {
                if (disableDemoOnceControllerConnects) {
                    disableDemoOnceControllerConnects = false
                    if (_uiState.value.isDemoMode) {
                        setDemoMode(false)
                        appendLog("外接控制器已上线，已自动关闭模拟骑行模式并切换为实车遥测", "CTRL")
                    }
                }
            } else if (!st.isActive) {
                disableDemoOnceControllerConnects = false
            }
        }
        externalControllerClient.onTelemetryUpdated = { tel ->
            _uiState.update { it.copy(controllerTelemetry = tel) }
            syncGearPollingModeToBleClient()
        }
        externalControllerClient.onConnectedDeviceUpdated = { deviceName, deviceID ->
            val cur = _uiState.value.externalControllerConfig
            val trimmedID = deviceID.trim().takeIf { it.isNotEmpty() }
            val trimmedName = deviceName.trim()
            val needSave = (trimmedID != null && cur.preferredDeviceID != trimmedID) ||
                (cur.deviceNameHint.isEmpty() && trimmedName.isNotEmpty())
            if (needSave) {
                val updated = cur.copy(
                    preferredDeviceID = trimmedID ?: cur.preferredDeviceID,
                    deviceNameHint = cur.deviceNameHint.ifEmpty { trimmedName }
                ).normalized()
                saveExternalControllerConfig(updated)
                _uiState.update { it.copy(externalControllerConfig = updated) }
            }
        }
        externalControllerClient.onAutoParamsDetected = { params, forceOverwrite ->
            val cur = _uiState.value.externalControllerConfig
            val (updated, changedFields) = cur.applyingAutoParams(params, forceOverwriteManual = forceOverwrite)
            if (updated != cur) {
                saveExternalControllerConfig(updated)
                _uiState.update { it.copy(externalControllerConfig = updated) }
                externalControllerClient.updateConfig(updated)
                if (changedFields.isNotEmpty()) {
                    appendLog("已自动写入控制器参数：${changedFields.joinToString("，")}", "CTRL")
                }
            }
        }
        externalControllerClient.onLog = { msg -> appendLog(msg, "CTRL") }
        bleTransport.controllerChannel.onDiscoveredDevice = { dev ->
            controllerDeviceScan.receive(dev)
        }
        smartBMSClient.onStateChanged = { st ->
            _uiState.update { it.copy(bmsState = st) }
        }
        smartBMSClient.onTelemetryUpdated = { tel ->
            _uiState.update { it.copy(bmsTelemetry = tel) }
        }
        smartBMSClient.onConnectedDeviceUpdated = { deviceName, deviceID ->
            val cur = _uiState.value.bmsConfig
            val trimmedID = deviceID.trim().takeIf { it.isNotEmpty() }
            val trimmedName = deviceName.trim()
            val needSave = (trimmedID != null && cur.preferredDeviceID != trimmedID) ||
                (cur.deviceNameHint.isEmpty() && trimmedName.isNotEmpty())
            if (needSave) {
                val updated = cur.copy(
                    preferredDeviceID = trimmedID ?: cur.preferredDeviceID,
                    deviceNameHint = cur.deviceNameHint.ifEmpty { trimmedName }
                ).normalized()
                saveBmsConfig(updated)
                _uiState.update { it.copy(bmsConfig = updated) }
            }
        }
        smartBMSClient.onLog = { msg -> appendLog(msg, "BMS") }
        bleTransport.bmsChannel.onDiscoveredDevice = { dev ->
            bmsDeviceScan.receive(dev)
        }

        previewServer.onReady = { actualPort ->
            _uiState.update { cur ->
                if (!cur.httpPreviewEnabled) cur else cur.copy(activeHttpPort = actualPort, isPreviewServerRunning = true)
            }
        }
        previewServer.onLog = { msg -> appendLog(msg, "HTTP") }
        previewServer.onRequestLogs = { exportDiagnosticText() }
        // Keep LAN HTTP preview strictly read-only for theme selection (theme switching is in-app only).
        previewServer.onSelectTheme = null
        previewServer.onSetDemoMode = { enabled -> setDemoMode(enabled) }
        previewServer.onAction = { action ->
            when (action) {
                "zero_lean" -> zeroLeanAngle()
                "reset_trip" -> resetTrip()
                "toggle_keepout" -> setDrawKeepoutGuides(!_uiState.value.drawKeepoutGuides)
                "toggle_demo_nav" -> {
                    if (!_uiState.value.isDemoMode) {
                        setDemoMode(true)
                    }
                    setDemoNavigationEnabled(!_uiState.value.demoNavigationEnabled)
                }
                "toggle_demo_tpms" -> {
                    if (!_uiState.value.isDemoMode) {
                        setDemoMode(true)
                    }
                    setDemoTirePressureEnabled(!_uiState.value.demoTirePressureEnabled)
                }
                "toggle_demo_nitro" -> {
                    if (!_uiState.value.isDemoMode) {
                        setDemoMode(true)
                    }
                    val next = when (_uiState.value.demoNitroState) {
                        "auto" -> "force"
                        "force" -> "off"
                        else -> "auto"
                    }
                    _uiState.update { it.copy(demoNitroState = next) }
                }
                else -> {
                    if (action.startsWith("nitro_color_")) {
                        val key = action.removePrefix("nitro_color_")
                        setNitroColorPreset(NitroColorPreset.fromRaw(key))
                    }
                }
            }
        }
        previewServer.onStreamClientCountChanged = { _ -> syncBackgroundPowerState() }
        previewServer.onRenderSnapshot = { reqTheme, keepout ->
            val state = _uiState.value
            val snap = resolveOnDemandSnapshot(state, streamer.stats)
            val selection = reqTheme?.let { ThemeSelection.Builtin(it) } ?: state.activeThemeSelection
            val local = AndroidDashboardRenderer(appContext, hotThemeStore = hotThemeStore)
            val activePhoneProfile = if (!state.isStreamingToNinebot) phoneDashboardProfile else null
            val renderProfile = activePhoneProfile ?: state.dashboardModel.screenProfile
            val bmp = local.renderStandaloneBitmap(
                snap,
                selection,
                renderProfile,
                if (activePhoneProfile != null) false else keepout
            )
            local.encodeJpeg(bmp, 88)
        }
        previewServer.onRequestStatus = {
            val nowSec = uptimeSec()
            if (nowSec - lastLocalIpRefreshUptime >= 5.0) {
                lastLocalIpRefreshUptime = nowSec
                cachedLocalIp = AndroidNetworkAddress.preferredIPv4()
            }
            val state = _uiState.value
            val stats = streamer.stats
            val snap = resolveOnDemandSnapshot(state, stats)
            buildPreviewStatusPayload(snap, state, stats)
        }
        previewServer.onRunSelfTest = { runOnDeviceSelfTest() }
    }

    private fun resolveOnDemandSnapshot(
        state: DashboardUiState,
        stats: NinebotStreamStats
    ): TelemetrySnapshot {
        val now = uptimeSec()
        val cached = lastRenderedSnapshot
        val isPaused = synchronized(renderTimerLock) { renderPaused }
        if (!isPaused &&
            cached != null &&
            (now - lastRenderedSnapshotUptime) <= 0.5 &&
            cached.isSimulated == state.isDemoMode
        ) {
            return cached.copy(
                dashboardConnected = stats.isConnected,
                bleConnected = if (state.isDemoMode) false else bleClient.state.isConnected
            )
        }
        val future = runCatching {
            renderExecutor.submit<TelemetrySnapshot> {
                synthesizeOnDemandSnapshotOnRenderThread(state, stats)
            }
        }.getOrNull()
        return runCatching {
            future?.get(1500, TimeUnit.MILLISECONDS)
        }.onFailure {
            future?.cancel(true)
        }.getOrNull() ?: sensorProvider.currentSnapshot(
            dashboardConnected = stats.isConnected,
            maxScaleKmh = state.maxScaleKmh,
            batteryLevel = cachedBatteryLevel,
            isCharging = cachedBatteryCharging
        ).copy(
            bleConnected = if (state.isDemoMode) false else bleClient.state.isConnected
        )
    }

    private fun synthesizeOnDemandSnapshotOnRenderThread(
        state: DashboardUiState,
        stats: NinebotStreamStats
    ): TelemetrySnapshot {
        val now = uptimeSec()
        if (now - lastBatteryPollUptime >= 10.0) {
            lastBatteryPollUptime = now
            refreshBatteryCache()
        }
        var snap: TelemetrySnapshot
        val resolvedBat: ResolvedBatteryState
        if (state.isDemoMode) {
            snap = simulator.advance(
                dt = 0.016,
                dashboardConnected = stats.isConnected,
                batteryLevel = if (cachedBatteryLevel >= 0.0) cachedBatteryLevel else 0.85,
                navSimpleMode = state.navSimpleModeEnabled,
                includeNavigation = state.demoNavigationEnabled,
                includeTirePressure = state.demoTirePressureEnabled
            ).copy(
                maxScaleKmh = state.maxScaleKmh,
                isCharging = cachedBatteryCharging
            )
            resolvedBat = batteryResolver.resolve(
                isDemoMode = true,
                demoPercent = snap.vehicleBatteryPercent,
                demoVoltage = snap.vehicleBatteryVoltage,
                bleConnected = false,
                bleBatteryPercent = null,
                bleVoltageVolts = null,
                blePowerWatts = null,
                xiaohaReading = null,
                config = state.batterySettings,
                uptimeSec = now
            )
        } else {
            val base = sensorProvider.currentSnapshot(
                dashboardConnected = stats.isConnected,
                maxScaleKmh = state.maxScaleKmh,
                batteryLevel = cachedBatteryLevel,
                isCharging = cachedBatteryCharging
            )
            val bleConnected = bleClient.state.isConnected
            val ble = bleClient.telemetry
            val ctrlConnected = externalControllerClient.state.isConnected
            val ctrl = externalControllerClient.telemetry
            val bmsStateSnapshot = smartBMSClient.state
            val bmsConnected = bmsStateSnapshot.isConnected
            val bmsTel = smartBMSClient.telemetry
            val bmsPowerFallback = if (state.bmsConfig.enabled &&
                state.bmsConfig.usePowerFallbackWhenNoVehicleOrController &&
                bmsConnected
            ) {
                bmsTel.dischargePowerWatts
            } else {
                null
            }
            val arb = TelemetrySourceArbiter.merge(
                baseGpsSnapshot = base,
                nowUptimeSec = now,
                preferNinebotBLE = state.preferBleTelemetry,
                ninebotConnected = bleConnected,
                ninebotTelemetry = ble,
                ninebotSpeedHz = bleClient.speedPollHz,
                ninebotRangeMode = state.vehicleProfile.rangeMode,
                controllerEnabled = state.externalControllerConfig.enabled,
                useControllerSpeed = state.externalControllerConfig.useControllerSpeed,
                controllerConnected = ctrlConnected,
                controllerTelemetry = ctrl,
                controllerSpeedHz = externalControllerClient.speedPollHz,
                controllerImuDeltaKmh = 0.0,
                bmsPowerFallbackWatts = bmsPowerFallback,
                bmsPeakPowerWatts = if (bmsPowerFallback != null) bmsTel.peakPowerWatts else 0.0,
                bmsPeakRegenWatts = if (bmsPowerFallback != null) bmsTel.peakRegenWatts else 0.0,
                speedHistory = bleSpeedHistory,
                lastHistoryUptimeSec = lastBleHistoryUptime
            )
            snap = arb.snapshot
            lastBleHistoryUptime = arb.updatedLastHistoryUptimeSec
            val bmsDevName = (bmsStateSnapshot as? BMSConnectionState.Connected)?.deviceName
                ?.takeIf { it.isNotBlank() }
                ?: state.bmsConfig.deviceNameHint.takeIf { it.isNotBlank() }
            resolvedBat = batteryResolver.resolve(
                isDemoMode = false,
                demoPercent = null,
                demoVoltage = null,
                bleConnected = arb.effectiveBleConnectedForBattery,
                bleBatteryPercent = arb.effectiveBleBatteryPercent,
                bleVoltageVolts = arb.effectiveBleVoltageVolts,
                blePowerWatts = arb.effectiveBlePowerWatts,
                xiaohaReading = latestXiaohaReadingRef,
                config = state.batterySettings,
                uptimeSec = now,
                bmsEnabled = state.bmsConfig.enabled,
                bmsConnected = bmsConnected,
                bmsTelemetry = bmsTel,
                bmsDeviceName = bmsDevName
            )
        }
        snap = snap.copy(
            vehicleBatteryPercent = resolvedBat.percent,
            vehicleBatteryVoltage = resolvedBat.voltageVolts,
            batterySourceKind = resolvedBat.sourceKind,
            batteryNominalVoltage = resolvedBat.nominalVoltage,
            batteryIsEstimated = resolvedBat.isEstimated,
            dashboardConnected = stats.isConnected,
            bleConnected = if (state.isDemoMode) false else bleClient.state.isConnected
        )
        lastRenderedSnapshot = snap
        lastRenderedSnapshotUptime = now
        return snap
    }

    private fun refreshBatteryCache() {
        runCatching {
            val intent = appContext.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
            if (intent != null) {
                val level = intent.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
                val scale = intent.getIntExtra(BatteryManager.EXTRA_SCALE, 100)
                val status = intent.getIntExtra(BatteryManager.EXTRA_STATUS, -1)
                if (level >= 0 && scale > 0) {
                    cachedBatteryLevel = level.toDouble() / scale.toDouble()
                }
                cachedBatteryCharging = status == BatteryManager.BATTERY_STATUS_CHARGING ||
                    status == BatteryManager.BATTERY_STATUS_FULL
            }
        }
    }

    private fun currentExportMetadata(): List<Pair<String, String>> {
        val s = _uiState.value
        val stats = s.streamStats
        val allIps = AndroidNetworkAddress.allIPv4Summary().joinToString(", ")
        val (okReads, failReads) = bleClient.readStats
        val bleCandidates = s.orderedBleCandidates
        val bleMeta = bleCandidates.firstOrNull()?.let { primary ->
            val slotSummary = bleCandidates.joinToString(" → ") { "${it.source.displayName}(${it.credentials.normalizedSN})" }
            val activeTag = s.activeBleCredentialSource?.let { " | 当前=${it.displayName}" } ?: ""
            "${s.bleState.statusText} | 顺序=$slotSummary$activeTag | 凭证=${primary.credentials.authorizationStatusSummary()} | 读成功=$okReads/失败=$failReads | 功率解析=${s.vehicleProfile.powerDecodingMode.diagnosticLabel}"
        } ?: "未配置蓝牙密钥"
        val (ctrlFrames, ctrlDropped) = externalControllerClient.frameStats
        val extCfg = s.externalControllerConfig
        val ctrlMeta = if (extCfg.enabled) {
            String.format(
                Locale.US,
                "%s (%s) | 状态=%s | 目标=%s | 极对=%d 轮周=%.2fm 传动比=%.2f 校准=%.0f%% | 帧=%d/丢字节=%d | 协议=%s | 自动参数=%s",
                extCfg.kind.displayName,
                extCfg.kind.rawValue,
                s.controllerState.statusText,
                extCfg.deviceNameHint.ifEmpty { extCfg.preferredDeviceID ?: "未选" },
                extCfg.motorPolePairs,
                extCfg.wheelCircumferenceMeters,
                extCfg.gearRatio,
                extCfg.speedCalibrationFactor * 100.0,
                ctrlFrames,
                ctrlDropped,
                s.controllerTelemetry.detectedProtocolLabel ?: "待识别",
                extCfg.lastAutoSyncedSummary ?: "无"
            )
        } else {
            "未启用"
        }
        val (bmsFrames, bmsDropped) = smartBMSClient.frameStats
        val bmsCfg = s.bmsConfig
        val bmsMeta = if (bmsCfg.enabled) {
            val t = s.bmsTelemetry
            val socStr = t.socPercent?.let { "$it%" } ?: "--"
            val voltStr = t.packVoltageVolts?.let { String.format(Locale.US, "%.2fV", it) } ?: "--"
            val curStr = t.currentAmps?.let { String.format(Locale.US, "%+.1fA", it) } ?: "--"
            val deltaStr = t.deltaCellMillivolts?.let { "${it}mV" } ?: "--"
            "${s.bmsState.statusText} | 协议=${t.detectedProtocolLabel ?: bmsCfg.kind.displayName} | SOC=$socStr 电压=$voltStr 电流=$curStr 压差=$deltaStr | 有效帧=$bmsFrames/丢弃=${bmsDropped}B"
        } else {
            "未启用"
        }
        val endpoint = linkManager.resolveEndpoint()
        val transportDesc = if (s.dashboardModel.brand == DashboardBrand.ZEEHO) {
            "TCP 10930/10922/10921/10920"
        } else {
            "UDP 5012/5013"
        }
        return listOf(
            "应用版本" to "NinebotDash Android ${s.appVersionLabel}",
            "设备与系统" to "${Build.MANUFACTURER} ${Build.MODEL} · Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})",
            "本机活跃网卡" to allIps.ifEmpty { "无" },
            "连接模式与目标" to "${s.linkMode.displayName} -> ${stats.targetIP.ifBlank { endpoint.targetIp }} ($transportDesc)",
            "仪表型号" to "${s.dashboardModel.displayName} (${s.dashboardModel.width}×${s.dashboardModel.height} · ${s.dashboardModel.codec.name})",
            "Wi-Fi Direct 状态" to s.p2pState.statusText,
            "推流状态" to "${stats.statusText} | 运行=${stats.isRunning} | 心跳=${stats.isConnected}",
            "端口占用检查" to if (stats.portConflictDetected) (stats.portConflictMessage ?: "端口被占用") else "正常独占 5012/5013",
            "链路自愈与防抢屏" to "自愈重建=${stats.socketRecoveryCount} 次 | 防抢屏5FPS=${if (s.antiPreemptKeepalive) "开" else "关"}${if (stats.unsupportedDashboardDetected) " | 协议拦截=${stats.unsupportedDashboardMessage ?: "不支持"}" else ""}",
            "自适应流控" to String.format(
                Locale.US,
                "档位=L%d | 码率上限=%d kbps | RTT=%.1fms | 拥塞跳过=%d 帧 | 丢旧帧=%d 帧 | 仪表丢包=%d 次",
                stats.congestionLevel, stats.activeBitrateKbps, stats.currentRttMs,
                stats.skippedCongestionFrames, stats.droppedStaleFrames, stats.dashboardLossReports
            ),
            "仪表控制反馈" to (stats.lastControlReport ?: "无"),
            "累计统计" to String.format(
                Locale.US,
                "%.1f FPS | %.0f kbps | %d 帧 / %d 包 / %d KB",
                stats.currentFps, stats.currentKbps, stats.framesSent, stats.packetsSent, stats.bytesSent / 1024
            ),
            "蓝牙只读遥测" to bleMeta,
            "外接控制器" to ctrlMeta,
            "蓝牙 BMS / 计量模块" to bmsMeta,
            "BLE 0x23:0x71 开屏" to "开关=${if (s.bleProjectionTriggerEnabled) "开(${s.bleProjectionMode.shortName})" else "关"} | 状态=${s.tftProjectionState.statusText} | 探活应答=${bleClient.tftProjectionStats.keepaliveRepliesSent} 次 | 退屏ACK=${bleClient.tftProjectionStats.exitAcksSent} 次 | P2P自动联动=${if (s.autoConnectAndCastOnP2p) "开" else "关"}",
            "TFT字体颜色" to "模式=${s.bleTFTNaviThemeMode.shortName} | 当前目标=${resolvedEffectiveTFTNaviTheme(s)?.displayName ?: "不控制"} | 已提交=${bleClient.tftNaviThemeStats.sentCount} 次 | 最近=${bleClient.tftNaviThemeStats.lastEventSummary ?: "无"}",
            "电量来源与电压" to "${s.resolvedBattery.summaryText} | 电压寄存器=${s.bleTelemetry.activeVoltageSourceDesc ?: String.format(Locale.US, "0x%02X:0x%02X", s.vehicleProfile.voltageReg.board, s.vehicleProfile.voltageReg.register)} | 小哈=${if (s.batterySettings.xiaohaEnabled) "开" else "关"} | 容量=${s.batterySettings.batteryCapacityAh.toInt()}Ah | BMS能量积分=${if (s.batterySettings.preferIntegratedSOC) "开" else "关"}",
            "后台保活与省电" to "锁屏保活=${if (s.keepAliveEnabled) "开" else "关"} | 电池无限制=${if (isIgnoringBatteryOptimizations()) "已开启" else "未开启(锁屏易冻结)"}",
            "定位权限" to "精确定位=${if (s.hasFineLocationPermission) "已授予" else "未授予"} | 后台始终允许=${if (s.hasBackgroundLocationPermission) "已授予" else "未授予"}",
            "主题与模式" to "${s.activeThemeDescriptor.displayName} (${s.activeThemeDescriptor.id}) · 模拟骑行=${s.isDemoMode} · BLE优先=${s.preferBleTelemetry} · IMU融合=${s.imuFusionEnabled} · 省电模式=${if (s.powerSavingEnabled) "开" else "关"} · 帧率=${s.targetFps} FPS",
            "HTTP 预览" to if (s.isPreviewServerRunning) s.httpPreviewUrl else "已关闭"
        )
    }

    private fun logEnvironmentSnapshot(reason: String) {
        val allIps = AndroidNetworkAddress.allIPv4Summary().joinToString(", ")
        val s = _uiState.value
        appendLog(
            "$reason | NinebotDash ${s.appVersionLabel} | ${Build.MANUFACTURER} ${Build.MODEL} Android ${Build.VERSION.RELEASE} | IPs=[$allIps] | 模式=${s.linkMode.id} | 主题=${s.activeThemeDescriptor.id} | 模拟=${s.isDemoMode}",
            "SYS"
        )
    }

    private fun maybeAutoReconnectP2pAfterBleConnected(triggerReason: String) {
        val cur = _uiState.value
        if (cur.dashboardModel.brand != DashboardBrand.NINEBOT) return
        if (!cur.hasEverConnectedBle || !cur.autoConnectAndCastOnP2p) return
        if (cur.linkMode != LinkMode.WIFI_DIRECT_P2P) return
        if (cur.isStreamingToNinebot || pendingStreamStartAfterP2pReconnect) return
        if (userCancelledBleAutoP2p || userManuallyStoppedP2pKey != null || stoppedByDashboardExitP2pKey != null) return
        val p2p = cur.p2pState
        if (p2p.isGroupFormed || p2p.isConnecting) return
        val saved = p2p.savedDashboard ?: return
        if (!NinebotP2pManager.hasPermissions(appContext)) return
        if (cur.bleTelemetry.effectiveVehiclePoweredOn == false) return
        val now = uptimeSec()
        if (now - lastBleTriggeredP2pAutoUptime < 45.0) return

        lastBleTriggeredP2pAutoUptime = now
        setPendingStreamAfterP2p(active = true, fromBle = true)
        appendLog("$triggerReason，已开启自动联动，正在自动搜索并重连仪表 ${saved.name}，连上后自动开屏投屏", "P2P")
        linkManager.p2pManager.reconnectLastSaved()
    }

    private fun cancelStreamP2pRecovery(resetAttempt: Boolean = true) {
        synchronized(streamP2pRecoveryLock) {
            streamP2pRecoveryRunnable?.let { mainHandler.removeCallbacks(it) }
            streamP2pRecoveryRunnable = null
            if (resetAttempt) {
                streamP2pRecoveryAttempt = 0
            }
        }
    }

    private fun isRecentManualStreamStart(nowSec: Double): Boolean =
        lastManualStreamStartUptime.isFinite() &&
            nowSec >= lastManualStreamStartUptime &&
            (nowSec - lastManualStreamStartUptime) <= 8.0

    private fun cancelPendingAutoCastDelay() {
        synchronized(autoWakeDelayLock) {
            autoCastDelayEpoch += 1L
            autoCastDelayRunnable?.let { mainHandler.removeCallbacks(it) }
            autoCastDelayRunnable = null
            autoCastDelayTargetKey = null
            autoCastDelayTargetUptime = Double.NEGATIVE_INFINITY
        }
    }

    private fun cancelPendingAutoBleP2pDelay() {
        synchronized(autoWakeDelayLock) {
            autoBleP2pDelayEpoch += 1L
            autoBleP2pDelayRunnable?.let { mainHandler.removeCallbacks(it) }
            autoBleP2pDelayRunnable = null
            autoBleP2pDelayTargetUptime = Double.NEGATIVE_INFINITY
        }
    }

    private fun scheduleDelayedAutoCastOnP2p(
        goKey: String,
        goIp: String,
        name: String,
        ifaceName: String?,
        targetUptime: Double,
        delaySec: Double,
        triggerReason: String
    ) {
        val delayMs = (delaySec.coerceAtLeast(0.05) * 1000.0).toLong() + 20L
        var taskToPost: Runnable? = null
        synchronized(autoWakeDelayLock) {
            if (autoCastDelayRunnable != null &&
                autoCastDelayTargetKey == goKey &&
                autoCastDelayTargetUptime >= targetUptime - 0.05
            ) {
                return
            }
            autoCastDelayEpoch += 1L
            val expectedEpoch = autoCastDelayEpoch
            autoCastDelayRunnable?.let { mainHandler.removeCallbacks(it) }
            autoCastDelayTargetKey = goKey
            autoCastDelayTargetUptime = targetUptime
            val task = Runnable {
                val shouldProceed = synchronized(autoWakeDelayLock) {
                    if (autoCastDelayEpoch != expectedEpoch || autoCastDelayTargetKey != goKey) {
                        false
                    } else {
                        autoCastDelayRunnable = null
                        autoCastDelayTargetKey = null
                        autoCastDelayTargetUptime = Double.NEGATIVE_INFINITY
                        true
                    }
                }
                if (!shouldProceed) return@Runnable
                val p2p = _uiState.value.p2pState
                val liveIp = p2p.groupOwnerAddress
                val liveKey = if (!liveIp.isNullOrBlank()) "$liveIp|${p2p.interfaceName ?: ""}" else null
                if (p2p.isGroupFormed && p2p.isVerifiedNinebotGo && liveKey == goKey && !liveIp.isNullOrBlank()) {
                    maybeAutoConnectAndCastOnP2p(
                        goIp = liveIp,
                        name = p2p.connectedDeviceName ?: name,
                        ifaceName = p2p.interfaceName ?: ifaceName,
                        triggerReason = "车机启动缓冲完成"
                    )
                }
            }
            autoCastDelayRunnable = task
            taskToPost = task
        }
        appendLog(
            String.format(Locale.US, "[%s] 检测到仪表启动，将在 %.1fs 后自动开启投屏（等待车机完全开机）", triggerReason, delaySec),
            "P2P"
        )
        taskToPost?.let { mainHandler.postDelayed(it, delayMs) }
    }

    private fun scheduleDelayedAutoBleP2pReconnect(
        targetUptime: Double,
        delaySec: Double,
        triggerReason: String
    ) {
        if (delaySec <= 0.05) {
            maybeAutoReconnectP2pAfterBleConnected(triggerReason)
            return
        }
        val delayMs = (delaySec.coerceAtLeast(0.05) * 1000.0).toLong() + 20L
        var taskToPost: Runnable? = null
        synchronized(autoWakeDelayLock) {
            if (autoBleP2pDelayRunnable != null && autoBleP2pDelayTargetUptime >= targetUptime - 0.05) {
                return
            }
            autoBleP2pDelayEpoch += 1L
            val expectedEpoch = autoBleP2pDelayEpoch
            autoBleP2pDelayRunnable?.let { mainHandler.removeCallbacks(it) }
            autoBleP2pDelayTargetUptime = targetUptime
            val task = Runnable {
                val shouldProceed = synchronized(autoWakeDelayLock) {
                    if (autoBleP2pDelayEpoch != expectedEpoch) {
                        false
                    } else {
                        autoBleP2pDelayRunnable = null
                        autoBleP2pDelayTargetUptime = Double.NEGATIVE_INFINITY
                        true
                    }
                }
                if (!shouldProceed) return@Runnable
                val cur = _uiState.value
                if (cur.bleTelemetry.effectiveVehiclePoweredOn == false) return@Runnable
                val p2p = cur.p2pState
                val goIp = p2p.groupOwnerAddress
                if (p2p.isVerifiedNinebotGo && !goIp.isNullOrBlank()) {
                    maybeAutoConnectAndCastOnP2p(goIp, p2p.connectedDeviceName ?: "Ninebot-P2P", p2p.interfaceName, triggerReason = "车机启动缓冲完成")
                } else if (!p2p.isGroupFormed) {
                    maybeAutoReconnectP2pAfterBleConnected("$triggerReason（已等待车机启动）")
                }
            }
            autoBleP2pDelayRunnable = task
            taskToPost = task
        }
        appendLog(
            String.format(Locale.US, "%s，将在 %.1fs 后自动搜索直连仪表并开屏（等待车机完全开机）", triggerReason, delaySec),
            "P2P"
        )
        taskToPost?.let { mainHandler.postDelayed(it, delayMs) }
    }

    private fun scheduleStreamP2pRecovery(reason: String, immediate: Boolean = false, delayOverrideMs: Long? = null) {
        val cur = _uiState.value
        val canSchedule = NinebotP2pManager.shouldAutoRecoverDuringStream(
            isNinebotBrand = cur.dashboardModel.brand == DashboardBrand.NINEBOT,
            isStreamingToNinebot = cur.isStreamingToNinebot,
            isP2pLinkMode = cur.linkMode == LinkMode.WIFI_DIRECT_P2P,
            isGroupFormed = cur.p2pState.isGroupFormed,
            isStreamHeartbeatConnected = cur.streamStats.isConnected,
            isP2pConnecting = cur.p2pState.isConnecting,
            hasSavedDashboard = cur.p2pState.savedDashboard != null,
            hasP2pPermissions = NinebotP2pManager.hasPermissions(appContext),
            vehiclePoweredOn = cur.bleTelemetry.effectiveVehiclePoweredOn,
            userCancelledRecovery = userCancelledStreamP2pRecovery
        )
        if (!canSchedule) return

        val delayMs: Long
        lateinit var task: Runnable
        synchronized(streamP2pRecoveryLock) {
            streamP2pRecoveryRunnable?.let { mainHandler.removeCallbacks(it) }
            delayMs = when {
                delayOverrideMs != null -> delayOverrideMs.coerceAtLeast(0L)
                immediate -> 0L
                else -> NinebotP2pManager.streamRecoveryDelayMs(streamP2pRecoveryAttempt)
            }
            task = Runnable {
                synchronized(streamP2pRecoveryLock) {
                    if (streamP2pRecoveryRunnable === task) {
                        streamP2pRecoveryRunnable = null
                    }
                }
                val latest = _uiState.value
                val saved = latest.p2pState.savedDashboard ?: return@Runnable
                val stillShouldRecover = NinebotP2pManager.shouldAutoRecoverDuringStream(
                    isNinebotBrand = latest.dashboardModel.brand == DashboardBrand.NINEBOT,
                    isStreamingToNinebot = latest.isStreamingToNinebot,
                    isP2pLinkMode = latest.linkMode == LinkMode.WIFI_DIRECT_P2P,
                    isGroupFormed = latest.p2pState.isGroupFormed,
                    isStreamHeartbeatConnected = latest.streamStats.isConnected,
                    isP2pConnecting = latest.p2pState.isConnecting,
                    hasSavedDashboard = true,
                    hasP2pPermissions = NinebotP2pManager.hasPermissions(appContext),
                    vehiclePoweredOn = latest.bleTelemetry.effectiveVehiclePoweredOn,
                    userCancelledRecovery = userCancelledStreamP2pRecovery
                )
                if (!stillShouldRecover) return@Runnable
                val attemptNumber = synchronized(streamP2pRecoveryLock) {
                    streamP2pRecoveryAttempt += 1
                    streamP2pRecoveryAttempt
                }
                appendLog(
                    "投屏期间仪表直连中断（$reason），正在自动重连 ${saved.name}（第 $attemptNumber 次）…",
                    "P2P"
                )
                linkManager.p2pManager.reconnectLastSaved(forceFreshDiscover = true)
            }
            streamP2pRecoveryRunnable = task
        }
        if (delayMs <= 0L) {
            mainHandler.post(task)
        } else {
            mainHandler.postDelayed(task, delayMs)
        }
    }

    private fun handleObservedVehiclePowerState(isOn: Boolean) {
        val now = uptimeSec()
        val prevOn = lastObservedVehiclePoweredOn
        lastObservedVehiclePoweredOn = isOn
        val (bootWaitSec, targetUptime) = synchronized(autoWakeDelayLock) {
            vehicleBootGuard.observeVehiclePowerState(isOn, now)
            vehicleBootGuard.remainingDelay(now) to vehicleBootGuard.bootReadyAtUptime
        }
        if (!isOn) {
            cancelPendingAutoCastDelay()
            cancelPendingAutoBleP2pDelay()
            if (stoppedByDashboardExitP2pKey != null) {
                confirmedPowerOffSinceDashboardExit = true
            }
            if (pendingAutoP2pTriggeredByBle) {
                lastBleTriggeredP2pAutoUptime = Double.NEGATIVE_INFINITY
                cancelPendingP2pReconnect(userInitiated = false)
            }
            cancelStreamP2pRecovery(resetAttempt = true)
            val cur = _uiState.value
            if (cur.dashboardModel.brand == DashboardBrand.NINEBOT && cur.isStreamingToNinebot) {
                needsTftReopenAfterP2pRecovery = true
            }
            if (cur.isStreamingToNinebot && !cur.p2pState.isGroupFormed && cur.p2pState.isConnecting) {
                linkManager.p2pManager.cancelPendingReconnect(statusText = "车辆已关机锁车 · 等待开机后重连")
                appendLog("车辆当前处于关机/锁车状态，已暂停投屏期间 P2P 自动搜索", "P2P")
            }
        }
        if (prevOn == false && isOn) {
            stoppedByDashboardExitP2pKey = null
            confirmedPowerOffSinceDashboardExit = false
            lastIdle5013Reachable = null
            autoTriggeredP2pKey = null
            userCancelledBleAutoP2p = false
            lastBleTriggeredP2pAutoUptime = Double.NEGATIVE_INFINITY
            val cur = _uiState.value
            val p2p = cur.p2pState
            val goIp = p2p.groupOwnerAddress
            if (cur.dashboardModel.brand == DashboardBrand.NINEBOT &&
                cur.isStreamingToNinebot &&
                cur.linkMode == LinkMode.WIFI_DIRECT_P2P &&
                !p2p.isGroupFormed &&
                !cur.streamStats.isConnected
            ) {
                needsTftReopenAfterP2pRecovery = true
                userCancelledStreamP2pRecovery = false
                cancelStreamP2pRecovery(resetAttempt = true)
                val delayMs = (bootWaitSec * 1000.0).toLong().coerceAtLeast(0L)
                if (delayMs > 50L) {
                    appendLog(
                        String.format(Locale.US, "检测到车辆重新开机，将在 %.1fs 后恢复投屏直连（等待车机完全开机）", bootWaitSec),
                        "P2P"
                    )
                }
                scheduleStreamP2pRecovery("检测到车辆重新开机", immediate = false, delayOverrideMs = delayMs)
            } else if (cur.dashboardModel.brand == DashboardBrand.NINEBOT &&
                cur.isStreamingToNinebot &&
                cur.hasEverConnectedBle &&
                cur.bleProjectionTriggerEnabled &&
                cur.bleState.isConnected
            ) {
                var shouldLogReopen = false
                val delaySec = maxOf(bootWaitSec, NinebotVehicleBootGuard.DEFAULT_SETTLE_DELAY_SEC)
                synchronized(streamLifecycleLock) {
                    val latest = _uiState.value
                    if (latest.dashboardModel.brand == DashboardBrand.NINEBOT &&
                        latest.isStreamingToNinebot &&
                        latest.hasEverConnectedBle &&
                        latest.bleProjectionTriggerEnabled &&
                        latest.bleState.isConnected
                    ) {
                        needsTftReopenAfterP2pRecovery = false
                        bleClient.requestTFTProjectionStart(
                            latest.bleProjectionMode,
                            resetDashboardExit = true,
                            delaySec = delaySec
                        )
                        shouldLogReopen = true
                    }
                }
                if (shouldLogReopen) {
                    appendLog(
                        String.format(Locale.US, "推流期间检测到车辆重新开机，将在 %.1fs 后补发 0x23:0x71 开屏指令", delaySec),
                        "BLE"
                    )
                }
            } else if (cur.dashboardModel.brand == DashboardBrand.NINEBOT && cur.hasEverConnectedBle && cur.autoConnectAndCastOnP2p && !cur.isStreamingToNinebot) {
                if (p2p.isVerifiedNinebotGo && !goIp.isNullOrBlank()) {
                    maybeAutoConnectAndCastOnP2p(goIp, p2p.connectedDeviceName ?: "Ninebot-P2P", p2p.interfaceName, triggerReason = "检测到车辆开机")
                } else if (!p2p.isGroupFormed) {
                    scheduleDelayedAutoBleP2pReconnect(targetUptime, bootWaitSec, "检测到车辆开机")
                }
            }
        }
    }

    private fun probeIdleDashboard5013(targetIp: String, counter: Long) {
        idle5013ProbeExecutor.execute {
            val pkt = NinebotPacketizer.makeHeartbeat(counter)
            val sentAtNs = SystemClock.elapsedRealtimeNanos()
            var reachable = false
            var replyDesc = "无回应"
            var sock: DatagramSocket? = null
            try {
                sock = DatagramSocket(null).apply {
                    reuseAddress = true
                    soTimeout = 300
                    runCatching { bind(InetSocketAddress(NinebotPacketizer.CONTROL_PORT)) }
                        .onFailure { bind(InetSocketAddress(0)) }
                }
                val dst = InetAddress.getByName(targetIp)
                sock.send(DatagramPacket(pkt, pkt.size, dst, NinebotPacketizer.CONTROL_PORT))
                val buf = ByteArray(128)
                val rx = DatagramPacket(buf, buf.size)
                sock.receive(rx)
                val rttMs = (SystemClock.elapsedRealtimeNanos() - sentAtNs) / 1_000_000.0
                val data = buf.copyOf(rx.length)
                val echoCtr = NinebotPacketizer.parseHeartbeatReply(data)
                if (echoCtr != null) {
                    reachable = true
                    replyDesc = String.format(Locale.US, "ctr=%d, RTT=%.1fms", echoCtr, rttMs)
                } else {
                    replyDesc = "非心跳回包(${rx.length}B)"
                }
            } catch (_: Throwable) {
                reachable = false
                replyDesc = "无回应"
            } finally {
                runCatching { sock?.close() }
            }

            val cur = _uiState.value
            if (cur.dashboardModel.brand != DashboardBrand.NINEBOT ||
                cur.isStreamingToNinebot || stoppedByDashboardExitP2pKey == null ||
                !cur.hasEverConnectedBle || !cur.autoConnectAndCastOnP2p
            ) {
                return@execute
            }
            val prev = lastIdle5013Reachable
            lastIdle5013Reachable = reachable
            if (!reachable) {
                if (prev == null || prev == true) {
                    appendLog("0xFF 退屏后 5013 探活：仪表已休眠($replyDesc)", "NINEBOT")
                }
                return@execute
            }
            if (prev == false) {
                appendLog("0xFF 退屏后 5013 探活：仪表已重新上线($replyDesc)", "NINEBOT")
                val allowFastWake = (!cur.bleTelemetry.disStatusSupported && cur.bleTelemetry.disStatusRaw == null) || confirmedPowerOffSinceDashboardExit
                if (allowFastWake) {
                    stoppedByDashboardExitP2pKey = null
                    confirmedPowerOffSinceDashboardExit = false
                    lastIdle5013Reachable = null
                    autoTriggeredP2pKey = null
                    synchronized(autoWakeDelayLock) {
                        vehicleBootGuard.armBootSettle(uptimeSec())
                    }
                    val p2p = cur.p2pState
                    val goIp = p2p.groupOwnerAddress
                    if (p2p.isVerifiedNinebotGo && !goIp.isNullOrBlank()) {
                        maybeAutoConnectAndCastOnP2p(goIp, p2p.connectedDeviceName ?: "Ninebot-P2P", p2p.interfaceName, triggerReason = "车机 5013 重启上线")
                    }
                }
            }
        }
    }

    private fun uptimeSec(): Double = SystemClock.elapsedRealtimeNanos() / 1_000_000_000.0

    // MARK: - Amap Cycling Navigation Controls

    private fun loadStoredNavigationConfig() {
        val savedKey = runCatching { credentialStore.loadAmapKey() }.getOrNull().orEmpty()
        storedAmapKey = savedKey
        val mode = _uiState.value.navTravelMode
        navEngine.setTravelMode(mode)
        val recents = loadRecentDestinations()
        _uiState.update {
            it.copy(
                amapKeyConfigured = savedKey.isNotEmpty(),
                amapKeyMasked = AmapKeyRedactor.mask(savedKey),
                navRecentDestinations = recents
            )
        }
    }

    fun setNavTravelMode(mode: NavigationTravelMode) {
        val prevMode = _uiState.value.navTravelMode
        prefs.edit().putString("nd_nav_travel_mode", mode.rawValue).apply()
        navEngine.setTravelMode(mode)
        _uiState.update { it.copy(navTravelMode = mode) }
        if (prevMode == mode) return
        val candPoi = _uiState.value.navCandidateDestination
        if (candPoi != null) {
            previewNavigationRoutes(candPoi)
            return
        }
        val destPoi = activeDestinationPoi
        if (destPoi != null && _uiState.value.isNavigationActive) {
            startNavigation(destPoi, autoSwitchTheme = false)
        }
    }

    fun setNavMotorcycleAvoidHighway(avoidHighway: Boolean) {
        val prev = _uiState.value.navMotorcycleAvoidHighway
        prefs.edit().putBoolean("nd_nav_moto_avoid_highway", avoidHighway).apply()
        _uiState.update { it.copy(navMotorcycleAvoidHighway = avoidHighway) }
        if (prev == avoidHighway) return
        if (_uiState.value.navTravelMode != NavigationTravelMode.MOTORCYCLE) return
        val candPoi = _uiState.value.navCandidateDestination
        if (candPoi != null) {
            previewNavigationRoutes(candPoi)
            return
        }
        val destPoi = activeDestinationPoi
        if (destPoi != null && _uiState.value.isNavigationActive) {
            startNavigation(destPoi, autoSwitchTheme = false)
        }
    }

    fun setNavDarkMapBackdropEnabled(enabled: Boolean) {
        prefs.edit().putBoolean("nd_nav_dark_map", enabled).apply()
        _uiState.update { it.copy(navDarkMapBackdropEnabled = enabled) }
        if (!enabled) {
            darkMapTiles.clearCache()
            renderer.setDynamicMapBackdrop(null)
        }
    }

    fun setNavNorthUpEnabled(enabled: Boolean) {
        prefs.edit().putBoolean("nd_nav_north_up", enabled).apply()
        navEngine.setNorthUp(enabled)
        _uiState.update { it.copy(navNorthUp = enabled) }
    }

    fun setNavSimpleModeEnabled(enabled: Boolean) {
        prefs.edit().putBoolean("nd_nav_simple_mode", enabled).apply()
        _uiState.update { it.copy(navSimpleModeEnabled = enabled) }
        if (enabled) {
            darkMapTiles.clearCache()
            renderer.setDynamicMapBackdrop(null)
        }
    }

    fun setNavVoiceEnabled(enabled: Boolean) {
        prefs.edit().putBoolean("nd_nav_voice_enabled", enabled).apply()
        voiceCoach.isEnabled = enabled
        _uiState.update { it.copy(navVoiceEnabled = enabled) }
        if (!enabled) {
            voiceCoach.endSession(keepSpeaking = false)
        }
    }

    fun setNavVoiceVolume(volume: Float) {
        val clamped = volume.coerceIn(0.3f, 1.0f)
        prefs.edit().putFloat("nd_nav_voice_volume", clamped).apply()
        voiceCoach.volume = clamped
        _uiState.update { it.copy(navVoiceVolume = clamped) }
    }

    fun setNavVoiceRate(rate: Float) {
        val clamped = rate.coerceIn(0.42f, 0.60f)
        prefs.edit().putFloat("nd_nav_voice_rate", clamped).apply()
        voiceCoach.speechRate = clamped
        _uiState.update { it.copy(navVoiceRate = clamped) }
    }

    fun setNavVoiceDensity(density: VoiceAnnounceDensity) {
        prefs.edit().putString("nd_nav_voice_density", density.rawValue).apply()
        voiceCoach.density = density
        _uiState.update { it.copy(navVoiceDensity = density) }
    }

    fun playNavVoiceSample() {
        voiceCoach.playSample()
    }

    fun clearNavigationMessages() {
        _uiState.update { it.copy(navErrorMessage = null, navInfoMessage = null) }
    }

    fun cancelNavigationSearch(clearResults: Boolean) {
        navSearchRequestId.incrementAndGet()
        activeSearchFuture?.cancel(true)
        activeSearchFuture = null
        _uiState.update {
            it.copy(
                isSearchingNavPoi = false,
                navSearchResults = if (clearResults) emptyList() else it.navSearchResults
            )
        }
    }

    private fun uiMessageForNavError(t: Throwable, fallback: String): String =
        (t as? AmapNavigationException)?.message ?: fallback

    private fun diagnosticCategoryForNavError(t: Throwable): String =
        (t as? AmapNavigationException)?.diagnosticCategory ?: "unexpected_error"

    fun saveAndValidateAmapKey(rawKey: String, onDone: (Boolean) -> Unit = {}) {
        val cleaned = AmapWebServiceClient.normalizedKey(rawKey)
        _uiState.update { it.copy(navErrorMessage = null, navInfoMessage = null) }
        if (!AmapWebServiceClient.isPlausibleKey(cleaned)) {
            _uiState.update { it.copy(navErrorMessage = "高德地图 Key 格式无效，请确认已完整复制") }
            onDone(false)
            return
        }
        val mutationId = amapKeyMutationId.incrementAndGet()
        activeKeyValidationFuture?.cancel(true)
        _uiState.update { it.copy(isValidatingAmapKey = true) }
        activeKeyValidationFuture = navRouteExecutor.submit {
            try {
                amapClient.validateKey(cleaned)
                if (Thread.currentThread().isInterrupted || amapKeyMutationId.get() != mutationId) return@submit
                val saved = runCatching { credentialStore.saveAmapKey(cleaned) }.getOrDefault(false)
                if (amapKeyMutationId.get() != mutationId) return@submit
                if (!saved) {
                    _uiState.update {
                        it.copy(
                            isValidatingAmapKey = false,
                            navErrorMessage = "保存高德地图 Key 失败，请稍后重试"
                        )
                    }
                    appendLog("高德地图 Key 本机保存失败（storage_write_error）", "NAV")
                    mainHandler.post { onDone(false) }
                    return@submit
                }
                storedAmapKey = cleaned
                val masked = AmapKeyRedactor.mask(cleaned)
                darkMapTiles.clearCache()
                _uiState.update {
                    it.copy(
                        isValidatingAmapKey = false,
                        amapKeyConfigured = true,
                        amapKeyMasked = masked,
                        navErrorMessage = null,
                        navInfoMessage = "高德地图 Key 验证通过并已加密保存"
                    )
                }
                appendLog("高德地图 Key 验证通过并已加密保存", "NAV")
                mainHandler.post { onDone(true) }
            } catch (t: Throwable) {
                if (t is InterruptedException || Thread.currentThread().isInterrupted || amapKeyMutationId.get() != mutationId) {
                    if (amapKeyMutationId.get() == mutationId) {
                        _uiState.update { it.copy(isValidatingAmapKey = false) }
                        mainHandler.post { onDone(false) }
                    }
                    return@submit
                }
                val msg = uiMessageForNavError(t, "高德地图 Key 验证失败，请稍后重试")
                _uiState.update { it.copy(isValidatingAmapKey = false, navErrorMessage = msg) }
                appendLog("高德地图 Key 验证失败（code=${diagnosticCategoryForNavError(t)}）", "NAV")
                mainHandler.post { onDone(false) }
            }
        }
    }

    fun clearAmapKey() {
        amapKeyMutationId.incrementAndGet()
        activeKeyValidationFuture?.cancel(true)
        activeKeyValidationFuture = null
        cancelNavigationSearch(clearResults = true)
        clearNavigationCandidates()
        stopNavigation()

        val deleted = runCatching { credentialStore.deleteAmapKey() }.getOrDefault(false)
        if (!deleted) {
            _uiState.update {
                it.copy(
                    isValidatingAmapKey = false,
                    navErrorMessage = "清除本机高德地图 Key 失败，请稍后重试"
                )
            }
            appendLog("清除高德地图 Key 失败（storage_delete_error）", "NAV")
            return
        }

        storedAmapKey = ""
        weatherService.clear()
        darkMapTiles.clearCache()
        renderer.setDynamicMapBackdrop(null)
        _uiState.update {
            it.copy(
                isValidatingAmapKey = false,
                amapKeyConfigured = false,
                amapKeyMasked = "(未配置)",
                navSearchResults = emptyList(),
                navErrorMessage = null,
                navInfoMessage = "已清除本机保存的高德地图 Key"
            )
        }
        appendLog("已清除本机保存的高德地图 Key", "NAV")
    }

    fun searchNavigationSuggestions(keywords: String) {
        val key = storedAmapKey
        if (key.isEmpty()) return
        val trimmed = keywords.trim()
        if (trimmed.isEmpty()) {
            cancelNavigationSearch(clearResults = true)
            return
        }
        val reqId = navSearchRequestId.incrementAndGet()
        activeSearchFuture?.cancel(true)
        val near = currentRiderGcj02()
        _uiState.update { it.copy(isSearchingNavPoi = true, navErrorMessage = null) }
        activeSearchFuture = navSearchExecutor.submit {
            try {
                val list = amapClient.searchInputTips(key, trimmed, near)
                if (Thread.currentThread().isInterrupted || navSearchRequestId.get() != reqId || storedAmapKey.isEmpty()) return@submit
                _uiState.update { it.copy(isSearchingNavPoi = false, navSearchResults = list) }
            } catch (t: Throwable) {
                if (t is InterruptedException || Thread.currentThread().isInterrupted || navSearchRequestId.get() != reqId) return@submit
                _uiState.update {
                    it.copy(
                        isSearchingNavPoi = false,
                        navErrorMessage = uiMessageForNavError(t, "地点联想失败，请稍后重试")
                    )
                }
            }
        }
    }

    fun searchNavigationPlaces(keywords: String) {
        val key = storedAmapKey
        if (key.isEmpty()) {
            _uiState.update { it.copy(navErrorMessage = "请先配置高德地图 Key") }
            return
        }
        val trimmed = keywords.trim()
        if (trimmed.isEmpty()) {
            cancelNavigationSearch(clearResults = true)
            return
        }
        val reqId = navSearchRequestId.incrementAndGet()
        activeSearchFuture?.cancel(true)
        val near = currentRiderGcj02()
        _uiState.update { it.copy(isSearchingNavPoi = true, navErrorMessage = null, navInfoMessage = null) }
        activeSearchFuture = navSearchExecutor.submit {
            try {
                val list = amapClient.searchPlaceText(key, trimmed, near)
                if (Thread.currentThread().isInterrupted || navSearchRequestId.get() != reqId || storedAmapKey.isEmpty()) return@submit
                _uiState.update {
                    it.copy(
                        isSearchingNavPoi = false,
                        navSearchResults = list,
                        navErrorMessage = if (list.isEmpty()) "未搜索到相关地点，请换个关键词试试" else null
                    )
                }
            } catch (t: Throwable) {
                if (t is InterruptedException || Thread.currentThread().isInterrupted || navSearchRequestId.get() != reqId) return@submit
                val msg = uiMessageForNavError(t, "地点搜索失败，请稍后重试")
                _uiState.update { it.copy(isSearchingNavPoi = false, navErrorMessage = msg) }
                appendLog("高德地点搜索失败（code=${diagnosticCategoryForNavError(t)}）", "NAV")
            }
        }
    }

    fun clearNavigationCandidates() {
        navCandidateRequestId.incrementAndGet()
        activeCandidateFuture?.cancel(true)
        activeCandidateFuture = null
        _uiState.update {
            it.copy(
                isLoadingCandidateRoutes = false,
                navCandidateDestination = null,
                navCandidateRoutes = emptyList(),
                navSelectedCandidateIndex = 0
            )
        }
    }

    fun selectCandidateRoute(index: Int) {
        _uiState.update { st ->
            if (st.navCandidateRoutes.isEmpty()) st
            else st.copy(navSelectedCandidateIndex = index.coerceIn(0, st.navCandidateRoutes.lastIndex))
        }
    }

    /** Fetches up to 3 alternative Amap routes for user selection without disturbing any active navigation session. */
    fun previewNavigationRoutes(poi: NavigationPOI) {
        val key = storedAmapKey
        if (key.isEmpty()) {
            _uiState.update { it.copy(navErrorMessage = "请先配置高德地图 Key") }
            return
        }
        val originGcj = currentRiderGcj02()
        if (originGcj == null) {
            _uiState.update { it.copy(navErrorMessage = "暂未获取到当前位置，请确认已开启定位权限并等待定位成功") }
            appendLog("规划可选路线失败：尚无有效 GPS 坐标", "NAV")
            return
        }

        cancelNavigationSearch(clearResults = false)
        activeCandidateFuture?.cancel(true)
        val reqId = navCandidateRequestId.incrementAndGet()
        val mode = _uiState.value.navTravelMode
        val avoidHighway = _uiState.value.navMotorcycleAvoidHighway

        _uiState.update {
            it.copy(
                navCandidateDestination = poi,
                navCandidateRoutes = emptyList(),
                navSelectedCandidateIndex = 0,
                isLoadingCandidateRoutes = true,
                navSearchResults = emptyList(),
                navErrorMessage = null,
                navInfoMessage = null
            )
        }

        activeCandidateFuture = navRouteExecutor.submit {
            try {
                val routes = amapClient.planRouteOptions(
                    rawKey = key,
                    originGcj02 = originGcj,
                    destinationGcj02 = poi.coordinate,
                    destinationName = poi.name,
                    mode = mode,
                    avoidHighwayForMotorcycle = avoidHighway,
                    maxAlternatives = 3
                )
                if (Thread.currentThread().isInterrupted ||
                    navCandidateRequestId.get() != reqId ||
                    storedAmapKey.isEmpty()
                ) {
                    return@submit
                }
                _uiState.update {
                    it.copy(
                        isLoadingCandidateRoutes = false,
                        navCandidateRoutes = routes,
                        navSelectedCandidateIndex = 0
                    )
                }
                appendLog("高德${mode.displayName}备选路线已获取：${poi.name} | 共 ${routes.size} 条方案", "NAV")
            } catch (t: Throwable) {
                if (t is InterruptedException || Thread.currentThread().isInterrupted) {
                    if (navCandidateRequestId.get() == reqId) {
                        _uiState.update { it.copy(isLoadingCandidateRoutes = false) }
                    }
                    return@submit
                }
                if (navCandidateRequestId.get() != reqId) return@submit
                val msg = uiMessageForNavError(t, "路线规划失败，请稍后重试")
                _uiState.update {
                    it.copy(
                        isLoadingCandidateRoutes = false,
                        navCandidateDestination = null,
                        navCandidateRoutes = emptyList(),
                        navSelectedCandidateIndex = 0,
                        navErrorMessage = msg
                    )
                }
                appendLog("高德${mode.displayName}多路线算路失败（code=${diagnosticCategoryForNavError(t)}）", "NAV")
            }
        }
    }

    fun confirmCandidateRouteSelection(autoSwitchTheme: Boolean = true): Boolean {
        val st = _uiState.value
        val poi = st.navCandidateDestination ?: return false
        if (st.navCandidateRoutes.isEmpty()) return false
        val idx = st.navSelectedCandidateIndex.coerceIn(0, st.navCandidateRoutes.lastIndex)
        val route = st.navCandidateRoutes[idx]

        cancelNavigationSearch(clearResults = true)
        activeRouteFuture?.cancel(true)
        activeRouteFuture = null
        navSessionId.incrementAndGet()
        navRouteRequestId.incrementAndGet()
        activeDestinationPoi = poi
        isReroutingInFlight = false

        navEngine.startRoute(route, uptimeSec(), isReroute = false)
        voiceCoach.isEnabled = _uiState.value.navVoiceEnabled
        voiceCoach.beginSession(route.destinationName, route.totalDistanceMeters, isReroute = false)
        recordRecentDestination(poi)
        clearNavigationCandidates()

        if (autoSwitchTheme) {
            if (!_uiState.value.activeThemeDescriptor.capabilities.supportsNavigation) {
                selectTheme(DashboardTheme.NAV_HUD)
            }
            if (_uiState.value.isDemoMode) {
                setDemoMode(false)
            }
        }

        val readyMsg = if (route.usedLongDistanceFallback) {
            "路线已就绪：${poi.name}（超出${route.travelMode.shortLabel}单次距离上限，已自动切换不走高速远距离路线，请注意限行标志）"
        } else {
            "路线已就绪：${poi.name}"
        }
        _uiState.update {
            it.copy(
                isPlanningNavRoute = false,
                navSearchResults = emptyList(),
                navErrorMessage = null,
                navInfoMessage = readyMsg
            )
        }
        appendLog(
            String.format(
                Locale.US,
                "已确认高德%s方案 %d：%s%s | 总距=%.0fm | 耗时=%.0fs | 分段=%d",
                route.travelMode.displayName,
                idx + 1,
                poi.name,
                if (route.usedLongDistanceFallback) "(远距离不走高速回退)" else "",
                route.totalDistanceMeters,
                route.totalDurationSeconds,
                route.steps.size
            ),
            "NAV"
        )
        return true
    }

    fun startNavigation(poi: NavigationPOI, autoSwitchTheme: Boolean = true) {
        val key = storedAmapKey
        if (key.isEmpty()) {
            _uiState.update { it.copy(navErrorMessage = "请先配置高德地图 Key") }
            return
        }
        val originGcj = currentRiderGcj02()
        if (originGcj == null) {
            _uiState.update { it.copy(navErrorMessage = "暂未获取到当前位置，请确认已开启定位权限并等待定位成功") }
            appendLog("发起导航失败：尚无有效 GPS 坐标", "NAV")
            return
        }

        cancelNavigationSearch(clearResults = false)
        activeRouteFuture?.cancel(true)
        val sessionId = navSessionId.incrementAndGet()
        val reqId = navRouteRequestId.incrementAndGet()
        val mode = _uiState.value.navTravelMode
        val avoidHighway = _uiState.value.navMotorcycleAvoidHighway

        activeDestinationPoi = poi
        isReroutingInFlight = false
        navEngine.markPlanning(poi.name, mode)
        _uiState.update {
            it.copy(
                isPlanningNavRoute = true,
                navHudState = NavigationHUDState(status = NavigationStatus.PLANNING, travelMode = mode, destinationName = poi.name),
                navErrorMessage = null,
                navInfoMessage = null
            )
        }
        if (autoSwitchTheme) {
            if (!_uiState.value.activeThemeDescriptor.capabilities.supportsNavigation) {
                selectTheme(DashboardTheme.NAV_HUD)
            }
            if (_uiState.value.isDemoMode) {
                setDemoMode(false)
            }
        }
        activeRouteFuture = navRouteExecutor.submit {
            try {
                val route = amapClient.planCyclingRoute(
                    rawKey = key,
                    originGcj02 = originGcj,
                    destinationGcj02 = poi.coordinate,
                    destinationName = poi.name,
                    mode = mode,
                    avoidHighwayForMotorcycle = avoidHighway
                )
                if (Thread.currentThread().isInterrupted ||
                    navSessionId.get() != sessionId ||
                    navRouteRequestId.get() != reqId ||
                    storedAmapKey.isEmpty() ||
                    _uiState.value.isDemoMode
                ) {
                    return@submit
                }
                navEngine.startRoute(route, uptimeSec(), isReroute = false)
                voiceCoach.isEnabled = _uiState.value.navVoiceEnabled
                voiceCoach.beginSession(route.destinationName, route.totalDistanceMeters, isReroute = false)
                recordRecentDestination(poi)
                val readyMsg = if (route.usedLongDistanceFallback) {
                    "路线已就绪：${poi.name}（超出${mode.shortLabel}单次距离上限，已自动切换不走高速远距离路线，请注意限行标志）"
                } else {
                    "路线已就绪：${poi.name}"
                }
                _uiState.update {
                    it.copy(
                        isPlanningNavRoute = false,
                        navSearchResults = emptyList(),
                        navInfoMessage = readyMsg
                    )
                }
                appendLog(
                    String.format(
                        Locale.US,
                        "高德%s规划成功%s：%s | 总距=%.0fm | 耗时=%.0fs | 分段=%d",
                        mode.displayName,
                        if (route.usedLongDistanceFallback) "(远距离不走高速回退)" else "",
                        poi.name,
                        route.totalDistanceMeters,
                        route.totalDurationSeconds,
                        route.steps.size
                    ),
                    "NAV"
                )
            } catch (t: Throwable) {
                if (t is InterruptedException || Thread.currentThread().isInterrupted) {
                    if (navSessionId.get() == sessionId && navRouteRequestId.get() == reqId) {
                        _uiState.update { it.copy(isPlanningNavRoute = false) }
                    }
                    return@submit
                }
                if (navSessionId.get() != sessionId || navRouteRequestId.get() != reqId) return@submit
                navEngine.markPlanningFailed()
                if (navEngine.currentRoute == null) {
                    activeDestinationPoi = null
                }
                val msg = uiMessageForNavError(t, "路线规划失败，请稍后重试")
                _uiState.update {
                    it.copy(
                        isPlanningNavRoute = false,
                        navHudState = if (navEngine.currentRoute == null) NavigationHUDState(status = NavigationStatus.ERROR, travelMode = mode) else it.navHudState,
                        navErrorMessage = msg
                    )
                }
                appendLog("高德${mode.displayName}算路失败（code=${diagnosticCategoryForNavError(t)}）", "NAV")
            }
        }
    }

    fun stopNavigation() {
        navSessionId.incrementAndGet()
        navRouteRequestId.incrementAndGet()
        activeRouteFuture?.cancel(true)
        activeRouteFuture = null
        activeDestinationPoi = null
        navEngine.stopNavigation()
        voiceCoach.endSession(keepSpeaking = false)
        darkMapTiles.clearCache()
        renderer.setDynamicMapBackdrop(null)
        renderExecutor.execute { frameGate.reset() }
        isReroutingInFlight = false
        _uiState.update {
            it.copy(
                isPlanningNavRoute = false,
                navHudState = NavigationHUDState(travelMode = it.navTravelMode),
                navInfoMessage = null
            )
        }
        appendLog("已结束高德骑行导航", "NAV")
    }

    private fun stopNavigationOnArrival(
        destinationName: String,
        expectedSessionId: Long,
        keepMapBackdrop: Boolean = false
    ) {
        val label = if (destinationName.isEmpty()) "目的地" else "「$destinationName」"
        appendLog("已到达终点$label，已自动停止导航", "NAV")
        if (!navSessionId.compareAndSet(expectedSessionId, expectedSessionId + 1L)) {
            return
        }
        navRouteRequestId.incrementAndGet()
        activeRouteFuture?.cancel(true)
        activeRouteFuture = null
        activeDestinationPoi = null
        navEngine.stopNavigation()
        voiceCoach.announceArrival(destinationName)
        voiceCoach.endSession(keepSpeaking = true)
        if (!keepMapBackdrop) {
            darkMapTiles.clearCache()
            renderer.setDynamicMapBackdrop(null)
        }
        isReroutingInFlight = false
        _uiState.update {
            it.copy(
                isPlanningNavRoute = false,
                navHudState = NavigationHUDState(travelMode = it.navTravelMode),
                navInfoMessage = "已到达$label，导航已自动结束"
            )
        }
    }

    fun clearRecentNavDestinations() {
        prefs.edit().remove("nd_nav_recent_pois").apply()
        _uiState.update { it.copy(navRecentDestinations = emptyList()) }
    }

    private fun triggerAutomaticReroute(originGcj: NavigationGeoPoint) {
        if (isReroutingInFlight || _uiState.value.isPlanningNavRoute || _uiState.value.isDemoMode) return
        val key = storedAmapKey
        val current = navEngine.currentRoute ?: return
        if (key.isEmpty()) return
        val sessionId = navSessionId.get()
        val reqId = navRouteRequestId.incrementAndGet()
        isReroutingInFlight = true
        appendLog("检测到偏航，自动重新规划至「${current.destinationName}」", "NAV")
        val avoidHighway = _uiState.value.navMotorcycleAvoidHighway
        activeRouteFuture?.cancel(true)
        activeRouteFuture = navRouteExecutor.submit {
            try {
                val route = amapClient.planCyclingRoute(
                    rawKey = key,
                    originGcj02 = originGcj,
                    destinationGcj02 = current.destination,
                    destinationName = current.destinationName,
                    mode = current.travelMode,
                    avoidHighwayForMotorcycle = avoidHighway
                )
                if (Thread.currentThread().isInterrupted ||
                    navSessionId.get() != sessionId ||
                    navRouteRequestId.get() != reqId ||
                    storedAmapKey.isEmpty() ||
                    _uiState.value.isDemoMode ||
                    navEngine.currentRoute == null
                ) {
                    return@submit
                }
                navEngine.startRoute(route, uptimeSec(), isReroute = true)
                voiceCoach.beginSession(route.destinationName, route.totalDistanceMeters, isReroute = true)
                appendLog(String.format(Locale.US, "偏航重算成功：新距离=%.0fm", route.totalDistanceMeters), "NAV")
            } catch (t: Throwable) {
                if (t is InterruptedException || Thread.currentThread().isInterrupted) return@submit
                if (navSessionId.get() != sessionId || navRouteRequestId.get() != reqId) return@submit
                if (navEngine.currentRoute != null) {
                    navEngine.markRerouteFailed()
                }
                appendLog("偏航重算失败（保留原路线等待恢复，code=${diagnosticCategoryForNavError(t)}）", "NAV")
            } finally {
                if (navSessionId.get() == sessionId && navRouteRequestId.get() == reqId) {
                    isReroutingInFlight = false
                }
            }
        }
    }

    private fun currentRiderGcj02(): NavigationGeoPoint? {
        val coord = sensorProvider.latestCoordinate ?: return null
        return GeoCoordMath.wgs84ToGcj02(NavigationGeoPoint(coord.latitude, coord.longitude))
    }

    private fun loadRecentDestinations(): List<NavigationPOI> {
        val raw = prefs.getString("nd_nav_recent_pois", null) ?: return emptyList()
        return runCatching {
            val arr = JSONArray(raw)
            val list = ArrayList<NavigationPOI>(arr.length())
            for (i in 0 until arr.length()) {
                val o = arr.getJSONObject(i)
                list.add(
                    NavigationPOI(
                        id = o.optString("id"),
                        name = o.optString("name"),
                        address = o.optString("address"),
                        district = o.optString("district"),
                        coordinate = NavigationGeoPoint(o.getDouble("lat"), o.getDouble("lng")),
                        distanceMeters = null
                    )
                )
            }
            list
        }.getOrDefault(emptyList())
    }

    private fun recentDedupKey(poi: NavigationPOI): String {
        val trimmedId = poi.id.trim()
        if (trimmedId.isNotEmpty() && !trimmedId.startsWith("replan_") && !trimmedId.startsWith("tip_") && !trimmedId.startsWith("poi_")) {
            return "id:$trimmedId"
        }
        return String.format(Locale.US, "geo:%.4f,%.4f|%s", poi.coordinate.latitude, poi.coordinate.longitude, poi.name)
    }

    private fun recordRecentDestination(poi: NavigationPOI) {
        val sanitized = poi.copy(distanceMeters = null)
        val targetKey = recentDedupKey(sanitized)
        val next = ArrayList<NavigationPOI>(8)
        next.add(sanitized)
        for (old in _uiState.value.navRecentDestinations) {
            if (recentDedupKey(old) != targetKey && next.size < 8) {
                next.add(old.copy(distanceMeters = null))
            }
        }
        val arr = JSONArray()
        for (p in next) {
            arr.put(
                JSONObject().apply {
                    put("id", p.id)
                    put("name", p.name)
                    put("address", p.address)
                    put("district", p.district)
                    put("lat", p.coordinate.latitude)
                    put("lng", p.coordinate.longitude)
                }
            )
        }
        prefs.edit().putString("nd_nav_recent_pois", arr.toString()).apply()
        _uiState.update { it.copy(navRecentDestinations = next) }
    }
}
