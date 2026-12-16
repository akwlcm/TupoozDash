// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.ui

import android.graphics.Bitmap
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AddPhotoAlternate
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.DeleteOutline
import androidx.compose.material.icons.filled.PhotoLibrary
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.filled.WbSunny
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.zyfzsi.ninebotdash.core.battery.BatterySourceKind
import com.zyfzsi.ninebotdash.core.hottheme.AnyThemeDescriptor
import com.zyfzsi.ninebotdash.core.hottheme.ThemeSelection
import com.zyfzsi.ninebotdash.core.telemetry.CustomWallpaperConfig
import com.zyfzsi.ninebotdash.core.telemetry.DashboardTheme
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySource
import com.zyfzsi.ninebotdash.core.telemetry.TirePressureReading
import com.zyfzsi.ninebotdash.core.telemetry.VehicleGearReading
import com.zyfzsi.ninebotdash.renderer.AndroidDashboardRenderer
import com.zyfzsi.ninebotdash.renderer.DashRect
import com.zyfzsi.ninebotdash.renderer.DashScreenProfile
import com.zyfzsi.ninebotdash.renderer.computeWallpaperDrawRect
import com.zyfzsi.ninebotdash.renderer.screenProfile
import com.zyfzsi.ninebotdash.service.DashboardRuntime
import java.util.Locale
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/**
 * Interactive per-theme static wallpaper editor dialog with pinned WYSIWYG dashboard preview,
 * 1-finger drag + 2-finger pinch framing (conflict-free from scrolling), keepout guide overlay,
 * parked/riding readability preview toggle, and safety-floored dimming controls.
 */
@Composable
fun CustomWallpaperEditorSheet(
    runtime: DashboardRuntime,
    initialSelection: ThemeSelection,
    initialScreenProfile: DashScreenProfile? = null,
    allowThemeSwitching: Boolean = false,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val state by runtime.uiState.collectAsState()
    val bounds = rememberModalDialogBounds()

    val supportedDescriptors = remember(state.allThemeDescriptors) {
        state.allThemeDescriptors.filter { it.capabilities.supportsCustomWallpaper }
    }
    var targetSelection by remember {
        mutableStateOf(
            if (supportedDescriptors.any { it.selection == initialSelection }) initialSelection
            else supportedDescriptors.firstOrNull()?.selection ?: ThemeSelection.Builtin(DashboardTheme.CYBER_SPORT)
        )
    }
    val targetDescriptor = remember(supportedDescriptors, targetSelection) {
        supportedDescriptors.firstOrNull { it.selection == targetSelection }
            ?: supportedDescriptors.firstOrNull()
            ?: AnyThemeDescriptor.fromBuiltin(DashboardTheme.CYBER_SPORT)
    }
    val screenProfile = initialScreenProfile ?: state.dashboardModel.screenProfile
    val previewAspect = (screenProfile.width / max(1.0, screenProfile.height)).toFloat()

    var loadedBitmap by remember { mutableStateOf<Bitmap?>(null) }
    var draftConfig by remember { mutableStateOf(runtime.wallpaperConfigFor(targetDescriptor)) }
    var previewBitmap by remember { mutableStateOf<Bitmap?>(null) }
    var showKeepoutGuides by remember {
        mutableStateOf(screenProfile.topInset > 0.0 || screenProfile.floatingKeepout != null)
    }
    var previewRiding by remember { mutableStateOf(true) }
    var isImporting by remember { mutableStateOf(false) }
    var errorMessage by remember { mutableStateOf<String?>(null) }
    var renderTrigger by remember { mutableIntStateOf(0) }
    var canvasPxSize by remember { mutableStateOf(IntSize.Zero) }

    val editorRenderer = remember(context, runtime) {
        AndroidDashboardRenderer(
            context.applicationContext,
            spriteCacheByteLimit = 4 * 1024 * 1024,
            hotThemeStore = runtime.hotThemeStore
        )
    }
    val renderMutex = remember { Mutex() }

    val hasImage = loadedBitmap != null
    val isDefaultFraming = abs(draftConfig.zoom - 1.0) < 0.01 &&
        abs(draftConfig.offsetX) < 0.01 &&
        abs(draftConfig.offsetY) < 0.01

    val latestConfig by rememberUpdatedState(draftConfig)
    val latestBitmap by rememberUpdatedState(loadedBitmap)
    val latestDescriptor by rememberUpdatedState(targetDescriptor)

    fun commitDraft(cfg: CustomWallpaperConfig = draftConfig) {
        draftConfig = cfg.clamped()
        runtime.updateCustomWallpaperConfig(draftConfig, targetDescriptor, loadedBitmap)
        renderTrigger++
    }

    val photoPickerLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.PickVisualMedia()
    ) { uri: Uri? ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            isImporting = true
            errorMessage = null
            val res = runtime.importCustomWallpaper(uri, targetDescriptor)
            res.onSuccess { (bmp, cfg) ->
                loadedBitmap = bmp
                draftConfig = cfg
                renderTrigger++
            }.onFailure { err ->
                errorMessage = err.message ?: "导入图片失败，请选择常规静态照片"
            }
            isImporting = false
        }
    }

    fun launchPhotoPicker() {
        photoPickerLauncher.launch(
            PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)
        )
    }

    // Load persisted per-theme bitmap & config when switching targetDescriptor
    LaunchedEffect(targetDescriptor.id) {
        errorMessage = null
        draftConfig = runtime.wallpaperConfigFor(targetDescriptor)
        loadedBitmap = runtime.loadCustomWallpaperBitmap(targetDescriptor)
        renderTrigger++
    }

    // Re-render WYSIWYG preview on background thread whenever state changes
    LaunchedEffect(targetDescriptor.id, loadedBitmap, draftConfig, showKeepoutGuides, previewRiding, renderTrigger) {
        val descNow = targetDescriptor
        val bmpNow = loadedBitmap
        val cfgNow = draftConfig.clamped()
        val keepoutNow = showKeepoutGuides
        val ridingNow = previewRiding
        val speed = if (ridingNow) 48.2 else 0.0
        val snap = TelemetrySnapshot(
            speedKmh = speed,
            maxSpeedKmh = 64.5,
            avgSpeedKmh = 36.8,
            tripDistanceKm = 12.64,
            tripDurationSec = 1245.0,
            altitudeMeters = 42.0,
            headingDegrees = 128.0,
            gpsAccuracyMeters = 3.2,
            hasGPSFix = true,
            longitudinalG = if (ridingNow) 0.32 else 0.0,
            telemetrySource = TelemetrySource.VEHICLE_BLE,
            vehiclePowerWatts = if (ridingNow) 1480.0 else 0.0,
            peakPowerWatts = 2850.0,
            peakRegenWatts = -720.0,
            vehicleBatteryPercent = 84,
            vehicleBatteryVoltage = 79.4,
            batterySourceKind = BatterySourceKind.VEHICLE_BLE,
            batteryNominalVoltage = 72,
            vehicleRangeKm = 61.2,
            vehicleMainPowerOn = true,
            bleConnected = true,
            batteryLevel = 0.84,
            speedHistory = listOf(12.0, 22.0, 31.0, 38.0, 44.0, 48.0, 52.0, 49.0, 46.0, speed),
            timestampMs = System.currentTimeMillis(),
            isSimulated = false,
            dashboardConnected = true,
            maxScaleKmh = state.maxScaleKmh,
            tirePressure = TirePressureReading.SAMPLE_PREVIEW,
            vehicleGear = VehicleGearReading.SAMPLE_PREVIEW,
            wallpaper = cfgNow.toPresentation(hasImage = bmpNow != null)
        )
        val rendered = withContext(Dispatchers.Default) {
            renderMutex.withLock {
                editorRenderer.setCustomWallpaper(bmpNow, descNow.id, descNow.capabilities.supportsCustomWallpaper, cfgNow)
                editorRenderer.renderStandaloneBitmap(
                    snapshot = snap,
                    selection = descNow.selection,
                    screenProfile = screenProfile,
                    drawKeepoutGuides = keepoutNow
                )
            }
        }
        previewBitmap = rendered
    }

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(
            dismissOnBackPress = true,
            dismissOnClickOutside = false,
            usePlatformDefaultWidth = false
        )
    ) {
        Surface(
            modifier = Modifier
                .widthIn(max = bounds.maxWidth)
                .fillMaxWidth()
                .heightIn(max = bounds.maxHeight),
            color = DashColors.BgObsidian,
            shape = RoundedCornerShape(24.dp),
            border = BorderStroke(1.dp, DashColors.CardBorder)
        ) {
            Column(modifier = Modifier.fillMaxWidth()) {
                // Header bar
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            "自定义静态壁纸",
                            color = DashColors.TextPrimary,
                            fontWeight = FontWeight.Bold,
                            fontSize = 18.sp
                        )
                        Text(
                            "${targetDescriptor.displayName} · ${screenProfile.displayName}",
                            color = DashColors.TextSecondary,
                            fontSize = 12.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    Box(
                        modifier = Modifier
                            .size(32.dp)
                            .clip(CircleShape)
                            .background(DashColors.CardSurfaceHigh)
                            .clickable(onClick = onDismiss),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            Icons.Default.Close,
                            contentDescription = "关闭",
                            tint = DashColors.TextSecondary,
                            modifier = Modifier.size(18.dp)
                        )
                    }
                }

                // Theme switcher strip when opened from Settings
                if (allowThemeSwitching) {
                    LazyRow(
                        contentPadding = PaddingValues(horizontal = 16.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.padding(bottom = 8.dp)
                    ) {
                        items(supportedDescriptors, key = { it.id }) { desc ->
                            val isSel = desc.selection == targetDescriptor.selection
                            val hasImg = desc.id in state.wallpaperThemeIdsWithImage
                            val isAct = hasImg && (state.wallpaperConfigsById[desc.id]?.isEnabled != false)
                            Surface(
                                color = if (isSel) DashColors.Cyan else DashColors.CardSurface,
                                shape = DashShapes.Pill,
                                border = BorderStroke(
                                    1.dp,
                                    if (isSel) Color.Transparent else DashColors.CardBorder
                                ),
                                modifier = Modifier.clickable { targetSelection = desc.selection }
                            ) {
                                Row(
                                    modifier = Modifier.padding(horizontal = 11.dp, vertical = 6.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(5.dp)
                                ) {
                                    if (hasImg) {
                                        Box(
                                            Modifier
                                                .size(6.dp)
                                                .clip(CircleShape)
                                                .background(if (isAct) DashColors.Green else DashColors.Amber)
                                        )
                                    }
                                    Text(
                                        desc.displayName,
                                        color = if (isSel) DashColors.OnCyan else DashColors.TextPrimary,
                                        fontSize = 12.sp,
                                        fontWeight = if (isSel) FontWeight.Bold else FontWeight.Medium
                                    )
                                }
                            }
                        }
                    }
                }

                // Pinned interactive WYSIWYG framing preview (isolated from vertical scroll!)
                Surface(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp),
                    color = DashColors.CardSurface,
                    shape = DashShapes.Card,
                    border = BorderStroke(1.dp, DashColors.CardBorder)
                ) {
                    Column(
                        modifier = Modifier.padding(10.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .heightIn(max = 220.dp)
                                .aspectRatio(previewAspect)
                                .clip(DashShapes.Inner)
                                .background(Color.Black)
                                .onSizeChanged { canvasPxSize = it }
                                .pointerInput(targetDescriptor.id) {
                                    detectTapGestures(
                                        onDoubleTap = {
                                            if (latestBitmap != null && latestConfig.isEnabled) {
                                                commitDraft(
                                                    latestConfig.copy(zoom = 1.0, offsetX = 0.0, offsetY = 0.0)
                                                )
                                            }
                                        }
                                    )
                                }
                                .pointerInput(targetDescriptor.id) {
                                    detectTransformGestures { _, pan, zoomChange, _ ->
                                        val bmp = latestBitmap ?: return@detectTransformGestures
                                        val cfg = latestConfig
                                        if (!cfg.isEnabled) return@detectTransformGestures
                                        val viewW = max(1.0, canvasPxSize.width.toDouble())
                                        val viewH = max(1.0, canvasPxSize.height.toDouble())
                                        val nextZoom = (cfg.zoom * zoomChange.toDouble()).coerceIn(
                                            CustomWallpaperConfig.MIN_ZOOM,
                                            CustomWallpaperConfig.MAX_ZOOM
                                        )
                                        val baseRect = computeWallpaperDrawRect(
                                            imageWidth = bmp.width.toDouble(),
                                            imageHeight = bmp.height.toDouble(),
                                            target = DashRect(0.0, 0.0, viewW, viewH),
                                            zoom = nextZoom,
                                            offsetX = 0.0,
                                            offsetY = 0.0
                                        )
                                        val maxShiftX = max(0.0, (baseRect.width - viewW) * 0.5)
                                        val maxShiftY = max(0.0, (baseRect.height - viewH) * 0.5)
                                        val nextOx = if (maxShiftX > 0.5) {
                                            (cfg.offsetX + pan.x.toDouble() / maxShiftX).coerceIn(-1.0, 1.0)
                                        } else {
                                            cfg.offsetX
                                        }
                                        val nextOy = if (maxShiftY > 0.5) {
                                            (cfg.offsetY + pan.y.toDouble() / maxShiftY).coerceIn(-1.0, 1.0)
                                        } else {
                                            cfg.offsetY
                                        }
                                        val updated = cfg.copy(
                                            zoom = nextZoom,
                                            offsetX = nextOx,
                                            offsetY = nextOy
                                        ).clamped()
                                        draftConfig = updated
                                        runtime.updateCustomWallpaperConfig(updated, latestDescriptor, bmp)
                                    }
                                },
                            contentAlignment = Alignment.Center
                        ) {
                            val bmp = previewBitmap
                            if (bmp != null) {
                                Image(
                                    bitmap = bmp.asImageBitmap(),
                                    contentDescription = "壁纸预览",
                                    contentScale = ContentScale.Fit,
                                    modifier = Modifier.fillMaxSize()
                                )
                            } else {
                                CircularProgressIndicator(
                                    color = DashColors.Cyan,
                                    strokeWidth = 2.dp,
                                    modifier = Modifier.size(24.dp)
                                )
                            }

                            if (!hasImage && !isImporting) {
                                Surface(
                                    color = Color.Black.copy(alpha = 0.68f),
                                    shape = RoundedCornerShape(14.dp),
                                    border = BorderStroke(1.dp, Color.White.copy(alpha = 0.28f)),
                                    modifier = Modifier.clickable(onClick = ::launchPhotoPicker)
                                ) {
                                    Column(
                                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 10.dp),
                                        horizontalAlignment = Alignment.CenterHorizontally,
                                        verticalArrangement = Arrangement.spacedBy(4.dp)
                                    ) {
                                        Icon(
                                            Icons.Default.AddPhotoAlternate,
                                            contentDescription = null,
                                            tint = Color.White,
                                            modifier = Modifier.size(24.dp)
                                        )
                                        Text(
                                            "选择「${targetDescriptor.displayName}」专属照片",
                                            color = Color.White,
                                            fontSize = 12.5.sp,
                                            fontWeight = FontWeight.SemiBold
                                        )
                                    }
                                }
                            }

                            if (isImporting) {
                                Surface(
                                    color = Color.Black.copy(alpha = 0.76f),
                                    shape = RoundedCornerShape(12.dp)
                                ) {
                                    Column(
                                        modifier = Modifier.padding(14.dp),
                                        horizontalAlignment = Alignment.CenterHorizontally,
                                        verticalArrangement = Arrangement.spacedBy(8.dp)
                                    ) {
                                        CircularProgressIndicator(
                                            color = Color.White,
                                            strokeWidth = 2.dp,
                                            modifier = Modifier.size(22.dp)
                                        )
                                        Text("正在优化分辨率并去 EXIF…", color = Color.White, fontSize = 11.5.sp)
                                    }
                                }
                            }

                            // Top-left parked/riding preview toggle
                            EditorOverlayChip(
                                text = if (previewRiding) "骑行 48 km/h" else "驻车 0 km/h",
                                dotColor = if (previewRiding) DashColors.Cyan else DashColors.Green,
                                onClick = { previewRiding = !previewRiding },
                                modifier = Modifier
                                    .align(Alignment.TopStart)
                                    .padding(8.dp)
                            )

                            // Top-right keepout guides toggle
                            EditorOverlayChip(
                                text = if (showKeepoutGuides) "避让框：开" else "避让框",
                                dotColor = if (showKeepoutGuides) DashColors.Red else DashColors.TextTertiary,
                                onClick = { showKeepoutGuides = !showKeepoutGuides },
                                modifier = Modifier
                                    .align(Alignment.TopEnd)
                                    .padding(8.dp)
                            )

                            // Bottom-left zoom badge
                            if (hasImage && draftConfig.isEnabled && draftConfig.zoom > 1.02) {
                                EditorOverlayChip(
                                    text = String.format(Locale.US, "%.2f×", draftConfig.zoom),
                                    dotColor = DashColors.Cyan,
                                    onClick = null,
                                    modifier = Modifier
                                        .align(Alignment.BottomStart)
                                        .padding(8.dp)
                                )
                            }
                        }

                        Text(
                            if (hasImage) "单指拖动位置、双指缩放大小、双击还原构图"
                            else "导入后支持单指拖动与双指缩放，方便避开红框遮挡区",
                            color = DashColors.TextSecondary,
                            fontSize = 11.sp
                        )
                    }
                }

                // Scrollable controls below preview
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .weight(1f, fill = false)
                        .verticalScroll(rememberScrollState())
                        .padding(horizontal = 16.dp, vertical = 12.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    // Action buttons row
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Button(
                            onClick = ::launchPhotoPicker,
                            enabled = !isImporting,
                            shape = DashShapes.Small,
                            colors = ButtonDefaults.buttonColors(
                                containerColor = DashColors.Cyan,
                                contentColor = DashColors.OnCyan
                            ),
                            modifier = Modifier
                                .weight(1f)
                                .height(44.dp)
                        ) {
                            Icon(
                                Icons.Default.PhotoLibrary,
                                contentDescription = null,
                                modifier = Modifier.size(18.dp)
                            )
                            Spacer(Modifier.width(6.dp))
                            Text(
                                if (hasImage) "更换照片" else "选择静态照片",
                                fontWeight = FontWeight.SemiBold,
                                fontSize = 14.sp
                            )
                        }

                        if (hasImage) {
                            Surface(
                                color = DashColors.CardSurface,
                                shape = DashShapes.Small,
                                border = BorderStroke(1.dp, DashColors.CardBorder),
                                modifier = Modifier
                                    .height(44.dp)
                                    .clip(DashShapes.Small)
                                    .clickable(enabled = !isDefaultFraming) {
                                        commitDraft(
                                            draftConfig.copy(zoom = 1.0, offsetX = 0.0, offsetY = 0.0)
                                        )
                                    }
                            ) {
                                Box(
                                    modifier = Modifier.padding(horizontal = 12.dp),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Text(
                                        "重置构图",
                                        color = if (isDefaultFraming) DashColors.TextTertiary else DashColors.TextPrimary,
                                        fontSize = 13.sp,
                                        fontWeight = FontWeight.SemiBold
                                    )
                                }
                            }

                            Surface(
                                color = DashColors.Red.copy(alpha = 0.14f),
                                shape = DashShapes.Small,
                                modifier = Modifier
                                    .size(44.dp)
                                    .clip(DashShapes.Small)
                                    .clickable {
                                        loadedBitmap = null
                                        draftConfig = CustomWallpaperConfig()
                                        runtime.clearCustomWallpaper(targetDescriptor)
                                        renderTrigger++
                                    }
                            ) {
                                Box(contentAlignment = Alignment.Center) {
                                    Icon(
                                        Icons.Default.DeleteOutline,
                                        contentDescription = "清除壁纸",
                                        tint = DashColors.Red,
                                        modifier = Modifier.size(20.dp)
                                    )
                                }
                            }
                        }
                    }

                    if (errorMessage != null) {
                        Surface(
                            color = DashColors.Amber.copy(alpha = 0.12f),
                            shape = DashShapes.Small
                        ) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(10.dp),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Icon(
                                    Icons.Default.Warning,
                                    contentDescription = null,
                                    tint = DashColors.Amber,
                                    modifier = Modifier.size(16.dp)
                                )
                                Text(
                                    errorMessage.orEmpty(),
                                    color = DashColors.Amber,
                                    fontSize = 12.sp
                                )
                            }
                        }
                    }

                    // Readability & safety controls card
                    Surface(
                        color = DashColors.CardSurface,
                        shape = DashShapes.Card,
                        border = BorderStroke(1.dp, DashColors.CardBorder)
                    ) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(14.dp),
                            verticalArrangement = Arrangement.spacedBy(12.dp)
                        ) {
                            if (hasImage) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                                ) {
                                    Column(modifier = Modifier.weight(1f)) {
                                        Text(
                                            "启用「${targetDescriptor.displayName}」自定义壁纸",
                                            color = DashColors.TextPrimary,
                                            fontWeight = FontWeight.SemiBold,
                                            fontSize = 14.sp
                                        )
                                        Text(
                                            "关闭可临时恢复纯黑背景，保留已裁切照片",
                                            color = DashColors.TextSecondary,
                                            fontSize = 12.sp
                                        )
                                    }
                                    Switch(
                                        checked = draftConfig.isEnabled,
                                        onCheckedChange = { enabled ->
                                            commitDraft(draftConfig.copy(isEnabled = enabled))
                                        },
                                        colors = SwitchDefaults.colors(
                                            checkedThumbColor = DashColors.OnCyan,
                                            checkedTrackColor = DashColors.Cyan,
                                            checkedBorderColor = DashColors.Cyan,
                                            uncheckedThumbColor = DashColors.TextSecondary,
                                            uncheckedTrackColor = DashColors.CardSurfaceHigh,
                                            uncheckedBorderColor = Color(0x33FFFFFF)
                                        )
                                    )
                                }
                                HorizontalDivider(color = DashColors.CardBorder)
                            }

                            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Text(
                                        "骑行护读压暗强度",
                                        color = DashColors.TextPrimary,
                                        fontWeight = FontWeight.SemiBold,
                                        fontSize = 14.sp
                                    )
                                    Text(
                                        "${(draftConfig.dimStrength * 100.0).roundToInt()}%",
                                        color = DashColors.Cyan,
                                        fontWeight = FontWeight.Bold,
                                        fontSize = 14.sp,
                                        fontFamily = FontFamily.Monospace
                                    )
                                }
                                Slider(
                                    value = draftConfig.dimStrength.toFloat(),
                                    onValueChange = { v ->
                                        val snapped = ((v * 100f).roundToInt() / 100.0).coerceIn(
                                            CustomWallpaperConfig.MIN_DIM_STRENGTH,
                                            CustomWallpaperConfig.MAX_DIM_STRENGTH
                                        )
                                        draftConfig = draftConfig.copy(dimStrength = snapped)
                                    },
                                    onValueChangeFinished = {
                                        if (hasImage) commitDraft()
                                    },
                                    valueRange = CustomWallpaperConfig.MIN_DIM_STRENGTH.toFloat()..CustomWallpaperConfig.MAX_DIM_STRENGTH.toFloat(),
                                    enabled = hasImage && draftConfig.isEnabled,
                                    colors = SliderDefaults.colors(
                                        thumbColor = DashColors.Cyan,
                                        activeTrackColor = DashColors.Cyan,
                                        inactiveTrackColor = DashColors.CardSurfaceHigh
                                    )
                                )
                                Text(
                                    "支持 0%–85% 调节；压暗过低（尤其是低于 38%）可能会影响骑行时车速、电量与导航等仪表盘信息的阅读。",
                                    color = DashColors.TextSecondary,
                                    fontSize = 11.5.sp
                                )
                                if (draftConfig.dimStrength < CustomWallpaperConfig.RECOMMENDED_SAFE_DIM_STRENGTH) {
                                    Row(
                                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                                        verticalAlignment = Alignment.Top
                                    ) {
                                        Icon(
                                            Icons.Default.Warning,
                                            contentDescription = null,
                                            tint = DashColors.Amber,
                                            modifier = Modifier.size(14.dp).padding(top = 1.dp)
                                        )
                                        Text(
                                            "当前压暗低于 38%，在强光或浅色画面下可能严重影响仪表盘文字与车速的辨识度，请结合实车观感谨慎设置。",
                                            color = DashColors.Amber,
                                            fontSize = 11.5.sp
                                        )
                                    }
                                }
                                if (hasImage && draftConfig.imageLuminance > 0.55) {
                                    Row(
                                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                                        verticalAlignment = Alignment.Top
                                    ) {
                                        Icon(
                                            Icons.Default.WbSunny,
                                            contentDescription = null,
                                            tint = DashColors.Amber,
                                            modifier = Modifier.size(14.dp).padding(top = 1.dp)
                                        )
                                        Text(
                                            if (draftConfig.dimStrength < CustomWallpaperConfig.RECOMMENDED_SAFE_DIM_STRENGTH) {
                                                "检测到画面整体偏亮，调低压暗会同步减弱对比度保护，建议适当调高以免影响阅读。"
                                            } else {
                                                "检测到画面整体偏亮，骑行时已自动叠加对比度保护。"
                                            },
                                            color = DashColors.Amber,
                                            fontSize = 11.5.sp
                                        )
                                    }
                                }
                            }

                            HorizontalDivider(color = DashColors.CardBorder)

                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(10.dp)
                            ) {
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(
                                        "驻车通透 · 骑行护读",
                                        color = DashColors.TextPrimary,
                                        fontWeight = FontWeight.SemiBold,
                                        fontSize = 14.sp
                                    )
                                    Text(
                                        "停车时柔和提亮展示壁纸，起步（≥ 3 km/h）后平滑加深遮罩确保读数清晰",
                                        color = DashColors.TextSecondary,
                                        fontSize = 12.sp
                                    )
                                }
                                Switch(
                                    checked = draftConfig.dynamicRidingVeil,
                                    enabled = hasImage && draftConfig.isEnabled,
                                    onCheckedChange = { enabled ->
                                        if (hasImage) {
                                            commitDraft(draftConfig.copy(dynamicRidingVeil = enabled))
                                        } else {
                                            draftConfig = draftConfig.copy(dynamicRidingVeil = enabled)
                                        }
                                    },
                                    colors = SwitchDefaults.colors(
                                        checkedThumbColor = DashColors.OnCyan,
                                        checkedTrackColor = DashColors.Cyan,
                                        checkedBorderColor = DashColors.Cyan,
                                        uncheckedThumbColor = DashColors.TextSecondary,
                                        uncheckedTrackColor = DashColors.CardSurfaceHigh,
                                        uncheckedBorderColor = Color(0x33FFFFFF)
                                    )
                                )
                            }
                        }
                    }

                    Text(
                        "仅支持静态图片（JPG / PNG / WebP / HEIC），不支持 GIF 与视频以防分散骑行注意力；照片自动去 EXIF 缩放到合适分辨率并按主题独立存于本机私有目录，兼容九号 4.3 寸、5 寸、7 寸、极核及手机全屏仪表。",
                        color = DashColors.TextTertiary,
                        fontSize = 11.sp,
                        lineHeight = 16.sp
                    )
                }

                // Footer done button
                HorizontalDivider(color = DashColors.CardBorder)
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp, vertical = 10.dp)
                ) {
                    Button(
                        onClick = onDismiss,
                        shape = DashShapes.Small,
                        colors = ButtonDefaults.buttonColors(
                            containerColor = DashColors.CardSurfaceHigh,
                            contentColor = DashColors.TextPrimary
                        ),
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(44.dp)
                    ) {
                        Text("完成", fontWeight = FontWeight.SemiBold, fontSize = 15.sp)
                    }
                }
            }
        }
    }
}

@Composable
private fun EditorOverlayChip(
    text: String,
    dotColor: Color,
    onClick: (() -> Unit)?,
    modifier: Modifier = Modifier
) {
    val baseMod = modifier
        .clip(DashShapes.Pill)
        .background(Color.Black.copy(alpha = 0.62f))
        .then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
        .padding(horizontal = 8.dp, vertical = 4.dp)
    Row(
        modifier = baseMod,
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(5.dp)
    ) {
        Box(
            Modifier
                .size(6.dp)
                .clip(CircleShape)
                .background(dotColor)
        )
        Text(
            text,
            color = Color.White.copy(alpha = 0.92f),
            fontSize = 11.sp,
            fontWeight = FontWeight.SemiBold
        )
    }
}
