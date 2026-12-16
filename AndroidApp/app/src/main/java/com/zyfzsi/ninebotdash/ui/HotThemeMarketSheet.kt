// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.ui

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.FolderOpen
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.zyfzsi.ninebotdash.BuildConfig
import com.zyfzsi.ninebotdash.core.hottheme.AccelerationNodeProbeResult
import com.zyfzsi.ninebotdash.core.hottheme.GitAccelerationConfig
import com.zyfzsi.ninebotdash.core.hottheme.GitAccelerationMode
import com.zyfzsi.ninebotdash.core.hottheme.InstalledHotTheme
import com.zyfzsi.ninebotdash.core.hottheme.ThemeRegistryClient
import com.zyfzsi.ninebotdash.core.hottheme.ThemeRegistryEntry
import com.zyfzsi.ninebotdash.core.hottheme.ThemeSelection
import com.zyfzsi.ninebotdash.core.telemetry.ThemeStyleTag
import com.zyfzsi.ninebotdash.service.AndroidGitImportOutcome
import com.zyfzsi.ninebotdash.service.DashboardRuntime
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private enum class HotMarketTab(val title: String) {
    MARKET("官方市场"),
    GIT("Git 导入"),
    ZIP("ZIP 包"),
    ACCELERATION("国内加速")
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HotThemeMarketSheet(
    runtime: DashboardRuntime,
    onOpenUrl: (String) -> Unit,
    onInstalledAndInspect: (ThemeSelection) -> Unit,
    onDismiss: () -> Unit
) {
    val state by runtime.uiState.collectAsState()
    val scope = rememberCoroutineScope()
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    var activeTab by remember { mutableStateOf(HotMarketTab.MARKET) }

    // Official registry market state
    var registryEntries by remember { mutableStateOf<List<ThemeRegistryEntry>>(emptyList()) }
    var isLoadingRegistry by remember { mutableStateOf(false) }
    var registrySourceBadge by remember { mutableStateOf("") }
    var registryError by remember { mutableStateOf<String?>(null) }
    var searchQuery by remember { mutableStateOf("") }
    var selectedTag by remember { mutableStateOf<ThemeStyleTag?>(null) }
    val previewBitmaps = remember { mutableStateMapOf<String, Bitmap>() }
    var installingId by remember { mutableStateOf<String?>(null) }

    // Direct Git import state
    var gitUrlInput by remember { mutableStateOf("") }
    var gitSubpathInput by remember { mutableStateOf("") }
    var isImportingGit by remember { mutableStateOf(false) }
    var gitStatusMsg by remember { mutableStateOf<String?>(null) }
    var gitIsError by remember { mutableStateOf(false) }
    var monorepoSubpaths by remember { mutableStateOf<List<String>>(emptyList()) }

    // Local ZIP / .ndtheme import state
    var zipStatusMsg by remember { mutableStateOf<String?>(null) }
    var zipIsError by remember { mutableStateOf(false) }
    var isImportingZip by remember { mutableStateOf(false) }

    // Acceleration state
    var customProxyDraft by remember(state.gitAccelerationConfig.customProxyUrl) {
        mutableStateOf(state.gitAccelerationConfig.customProxyUrl)
    }
    var registryRepoDraft by remember(state.gitAccelerationConfig.registryRepo) {
        mutableStateOf(state.gitAccelerationConfig.registryRepo)
    }
    var isProbing by remember { mutableStateOf(false) }
    var probeResults by remember { mutableStateOf<List<AccelerationNodeProbeResult>>(emptyList()) }

    // Toast banner
    var toastMsg by remember { mutableStateOf<String?>(null) }
    var toastError by remember { mutableStateOf(false) }
    var pendingUninstall by remember { mutableStateOf<Pair<String, String>?>(null) }

    fun showToast(msg: String, isErr: Boolean) {
        toastMsg = msg
        toastError = isErr
    }

    fun loadRegistry(force: Boolean) {
        scope.launch {
            isLoadingRegistry = true
            registryError = null
            runCatching { runtime.refreshThemeRegistry(force = force) }
                .onSuccess { res ->
                    registryEntries = res.index.themes
                    registrySourceBadge = if (res.fromCache) "离线缓存" else "已同步 · ${res.usedNodeName}"
                }
                .onFailure { err ->
                    registryError = err.message ?: "无法连接主题市场索引"
                }
            isLoadingRegistry = false
        }
    }

    fun runGitImport(overrideSubpath: String?) {
        val raw = gitUrlInput.trim()
        if (raw.isEmpty() || isImportingGit) return
        val sub = (overrideSubpath ?: gitSubpathInput).trim().takeIf { it.isNotEmpty() }
        scope.launch {
            isImportingGit = true
            gitStatusMsg = null
            gitIsError = false
            monorepoSubpaths = emptyList()
            runCatching { runtime.importHotThemeFromGitUrl(raw, sub, activate = true) }
                .onSuccess { outcome ->
                    when (outcome) {
                        is AndroidGitImportOutcome.Installed -> {
                            gitStatusMsg = "导入成功：「${outcome.theme.manifest.name}」v${outcome.theme.manifest.version}（经由 ${outcome.usedNodeName}）"
                            gitIsError = false
                            showToast("已安装并切换「${outcome.theme.manifest.name}」", false)
                            onInstalledAndInspect(ThemeSelection.Hot(outcome.theme.installId))
                        }
                        is AndroidGitImportOutcome.MonorepoSelection -> {
                            monorepoSubpaths = outcome.subpaths
                            gitStatusMsg = "检测到 ${outcome.subpaths.size} 个子主题，请在下方点击选择导入。"
                            gitIsError = false
                        }
                    }
                }
                .onFailure { err ->
                    val msg = err.message ?: "导入失败"
                    gitStatusMsg = "导入失败：$msg"
                    gitIsError = true
                    showToast(msg, true)
                }
            isImportingGit = false
        }
    }

    val zipPickerLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenDocument()
    ) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            isImportingZip = true
            zipStatusMsg = null
            zipIsError = false
            runCatching { runtime.importHotThemeFromUri(uri, activate = true) }
                .onSuccess { installed ->
                    zipStatusMsg = "导入成功：「${installed.manifest.name}」v${installed.manifest.version}"
                    zipIsError = false
                    showToast("已安装并切换「${installed.manifest.name}」", false)
                    onInstalledAndInspect(ThemeSelection.Hot(installed.installId))
                }
                .onFailure { err ->
                    val msg = err.message ?: "导入失败"
                    zipStatusMsg = "导入失败：$msg"
                    zipIsError = true
                    showToast(msg, true)
                }
            isImportingZip = false
        }
    }

    LaunchedEffect(Unit) {
        val cached = withContext(Dispatchers.IO) { runtime.themeRegistryClient.loadCachedIndex() }
        if (cached != null) {
            registryEntries = cached.themes
            registrySourceBadge = "本地缓存"
        }
        loadRegistry(force = false)
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        containerColor = DashColors.BgObsidian,
        dragHandle = null
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .fillMaxHeight(0.92f)
                .navigationBarsPadding()
        ) {
            // Top bar
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(DashColors.CardSurface)
                    .padding(horizontal = 14.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    "热加载主题中心",
                    color = DashColors.TextPrimary,
                    fontSize = 17.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.weight(1f)
                )
                if (activeTab == HotMarketTab.MARKET) {
                    IconButton(onClick = { loadRegistry(force = true) }, enabled = !isLoadingRegistry) {
                        if (isLoadingRegistry) {
                            CircularProgressIndicator(
                                modifier = Modifier.size(18.dp),
                                strokeWidth = 2.dp,
                                color = DashColors.Cyan
                            )
                        } else {
                            Icon(Icons.Default.Refresh, contentDescription = "刷新", tint = DashColors.Cyan)
                        }
                    }
                }
                IconButton(onClick = onDismiss) {
                    Icon(Icons.Default.Close, contentDescription = "关闭", tint = DashColors.TextSecondary)
                }
            }

            // 4-tab bar
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(DashColors.CardSurface)
                    .padding(horizontal = 12.dp, vertical = 6.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                HotMarketTab.entries.forEach { tab ->
                    val isSel = tab == activeTab
                    Surface(
                        color = if (isSel) DashColors.CyanMuted else Color.Transparent,
                        shape = RoundedCornerShape(10.dp),
                        border = if (isSel) BorderStroke(1.dp, DashColors.Cyan.copy(alpha = 0.45f)) else null,
                        modifier = Modifier
                            .weight(1f)
                            .clip(RoundedCornerShape(10.dp))
                            .clickable { activeTab = tab }
                    ) {
                        Box(
                            modifier = Modifier.padding(vertical = 8.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                tab.title,
                                color = if (isSel) DashColors.Cyan else DashColors.TextSecondary,
                                fontSize = 12.sp,
                                fontWeight = if (isSel) FontWeight.Bold else FontWeight.Medium,
                                maxLines = 1
                            )
                        }
                    }
                }
            }

            toastMsg?.let { msg ->
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background((if (toastError) DashColors.Amber else DashColors.Green).copy(alpha = 0.14f))
                        .padding(horizontal = 14.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        msg,
                        color = if (toastError) DashColors.Amber else DashColors.Green,
                        fontSize = 12.sp,
                        modifier = Modifier.weight(1f),
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                    Icon(
                        Icons.Default.Close,
                        contentDescription = "关闭提示",
                        tint = DashColors.TextTertiary,
                        modifier = Modifier
                            .size(16.dp)
                            .clickable { toastMsg = null }
                    )
                }
            }

            HorizontalDivider(color = DashColors.Separator)

            when (activeTab) {
                HotMarketTab.MARKET -> {
                    val q = searchQuery.trim().lowercase()
                    val filtered = remember(registryEntries, searchQuery, selectedTag) {
                        registryEntries.filter { entry ->
                            if (selectedTag != null && selectedTag !in entry.resolvedStyleTags) return@filter false
                            if (q.isEmpty()) return@filter true
                            entry.name.lowercase().contains(q) ||
                                entry.author.lowercase().contains(q) ||
                                entry.subtitle.lowercase().contains(q) ||
                                entry.id.lowercase().contains(q)
                        }
                    }

                    LazyColumn(
                        modifier = Modifier.fillMaxSize(),
                        contentPadding = PaddingValues(14.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        item {
                            OutlinedTextField(
                                value = searchQuery,
                                onValueChange = { searchQuery = it },
                                placeholder = { Text("搜索主题名称、作者或 ID", fontSize = 13.sp, color = DashColors.TextTertiary) },
                                leadingIcon = { Icon(Icons.Default.Search, contentDescription = null, tint = DashColors.TextTertiary) },
                                singleLine = true,
                                modifier = Modifier.fillMaxWidth(),
                                shape = RoundedCornerShape(10.dp),
                                colors = OutlinedTextFieldDefaults.colors(
                                    focusedBorderColor = DashColors.Cyan,
                                    unfocusedBorderColor = DashColors.CardBorder,
                                    focusedTextColor = DashColors.TextPrimary,
                                    unfocusedTextColor = DashColors.TextPrimary
                                )
                            )
                        }

                        item {
                            LazyRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                item {
                                    MarketTagChip("全部风格", selectedTag == null) { selectedTag = null }
                                }
                                items(ThemeStyleTag.entries) { tag ->
                                    MarketTagChip(tag.displayName, selectedTag == tag) {
                                        selectedTag = if (selectedTag == tag) null else tag
                                    }
                                }
                            }
                        }

                        item {
                            Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                Text(
                                    "索引源：${state.gitAccelerationConfig.registryRepo}",
                                    color = DashColors.TextTertiary,
                                    fontSize = 11.sp,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f)
                                )
                                if (registrySourceBadge.isNotEmpty()) {
                                    Text(
                                        registrySourceBadge,
                                        color = DashColors.Cyan,
                                        fontSize = 11.sp,
                                        fontWeight = FontWeight.SemiBold
                                    )
                                }
                            }
                        }

                        if (registryError != null && registryEntries.isEmpty()) {
                            item {
                                Surface(
                                    color = DashColors.CardSurface,
                                    shape = RoundedCornerShape(14.dp),
                                    border = BorderStroke(1.dp, DashColors.CardBorder)
                                ) {
                                    Column(
                                        modifier = Modifier.fillMaxWidth().padding(14.dp),
                                        verticalArrangement = Arrangement.spacedBy(8.dp)
                                    ) {
                                        Text("暂未拉取到官方市场索引", color = DashColors.Amber, fontWeight = FontWeight.Bold, fontSize = 14.sp)
                                        Text(registryError.orEmpty(), color = DashColors.TextSecondary, fontSize = 12.sp)
                                        Text(
                                            "提示：可先切换至「国内加速」页测速或配置代理，也可直接通过「Git 导入」或「ZIP 包」安装任意主题。",
                                            color = DashColors.TextTertiary,
                                            fontSize = 11.sp
                                        )
                                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                            Button(
                                                onClick = { loadRegistry(force = true) },
                                                colors = ButtonDefaults.buttonColors(containerColor = DashColors.Cyan, contentColor = DashColors.OnCyan)
                                            ) { Text("重试拉取", fontSize = 12.sp, fontWeight = FontWeight.Bold) }
                                            OutlinedButton(onClick = { activeTab = HotMarketTab.ACCELERATION }) {
                                                Text("去配置加速", fontSize = 12.sp, color = DashColors.Cyan)
                                            }
                                        }
                                    }
                                }
                            }
                        } else if (isLoadingRegistry && registryEntries.isEmpty()) {
                            item {
                                Box(modifier = Modifier.fillMaxWidth().padding(vertical = 36.dp), contentAlignment = Alignment.Center) {
                                    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                        CircularProgressIndicator(color = DashColors.Cyan, strokeWidth = 2.5.dp)
                                        Text("正在通过国内加速节点拉取主题列表…", color = DashColors.TextSecondary, fontSize = 12.sp)
                                    }
                                }
                            }
                        } else if (filtered.isEmpty()) {
                            item {
                                Box(modifier = Modifier.fillMaxWidth().padding(vertical = 28.dp), contentAlignment = Alignment.Center) {
                                    Text("未找到匹配的主题，社区作者可向官方索引库提交 PR 收录。", color = DashColors.TextSecondary, fontSize = 12.sp)
                                }
                            }
                        } else {
                            items(filtered, key = { it.installId }) { entry ->
                                val installed = state.installedHotThemes.firstOrNull { it.installId == entry.installId }
                                val hasUpdate = installed != null && ThemeRegistryClient.isRemoteEntryNewer(entry, installed)
                                val isActive = state.activeThemeSelection == ThemeSelection.Hot(entry.installId)
                                val appCompatible = ThemeRegistryClient.isAppVersionCompatible(entry.minAppVersion, BuildConfig.VERSION_NAME)
                                val isBusy = installingId == entry.installId

                                LaunchedEffect(entry.installId) {
                                    if (!previewBitmaps.containsKey(entry.installId) && !entry.previewPath.isNullOrBlank()) {
                                        val bmp = withContext(Dispatchers.IO) {
                                            runtime.themeRegistryClient.fetchPreviewImage(entry)?.let { bytes ->
                                                BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
                                            }
                                        }
                                        if (bmp != null) previewBitmaps[entry.installId] = bmp
                                    }
                                }

                                Surface(
                                    color = DashColors.CardSurface,
                                    shape = RoundedCornerShape(14.dp),
                                    border = BorderStroke(1.dp, DashColors.CardBorder)
                                ) {
                                    Column(
                                        modifier = Modifier.fillMaxWidth().padding(12.dp),
                                        verticalArrangement = Arrangement.spacedBy(8.dp)
                                    ) {
                                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.Top) {
                                            Box(
                                                modifier = Modifier
                                                    .size(width = 112.dp, height = 64.dp)
                                                    .clip(RoundedCornerShape(8.dp))
                                                    .background(Color.Black),
                                                contentAlignment = Alignment.Center
                                            ) {
                                                val bmp = previewBitmaps[entry.installId]
                                                if (bmp != null) {
                                                    Image(
                                                        bitmap = bmp.asImageBitmap(),
                                                        contentDescription = entry.name,
                                                        contentScale = ContentScale.Crop,
                                                        modifier = Modifier.fillMaxSize()
                                                    )
                                                } else {
                                                    Text(
                                                        entry.shortTag,
                                                        color = DashColors.Cyan,
                                                        fontFamily = FontFamily.Monospace,
                                                        fontWeight = FontWeight.Bold,
                                                        fontSize = 11.sp
                                                    )
                                                }
                                            }

                                            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                                    Text(
                                                        entry.name,
                                                        color = DashColors.TextPrimary,
                                                        fontWeight = FontWeight.Bold,
                                                        fontSize = 14.sp,
                                                        maxLines = 1,
                                                        overflow = TextOverflow.Ellipsis
                                                    )
                                                    Surface(color = DashColors.CardSurfaceHigh, shape = CircleShape) {
                                                        Text(
                                                            "v${entry.version}",
                                                            color = DashColors.Cyan,
                                                            fontSize = 10.sp,
                                                            fontFamily = FontFamily.Monospace,
                                                            modifier = Modifier.padding(horizontal = 6.dp, vertical = 2.dp)
                                                        )
                                                    }
                                                }
                                                Text(
                                                    entry.subtitle.ifBlank { entry.description },
                                                    color = DashColors.TextSecondary,
                                                    fontSize = 12.sp,
                                                    maxLines = 2,
                                                    overflow = TextOverflow.Ellipsis
                                                )
                                                val kb = maxOf(1, entry.packageSizeBytes / 1024)
                                                Text(
                                                    "作者：${entry.author} · ${kb} KB" + if (entry.mirrors.isNotEmpty()) " · 国内镜像" else "",
                                                    color = DashColors.TextTertiary,
                                                    fontSize = 11.sp
                                                )
                                            }
                                        }

                                        if (!appCompatible && !entry.minAppVersion.isNullOrBlank()) {
                                            Text(
                                                "需要 NinebotDash v${entry.minAppVersion} 或更高版本（当前 v${BuildConfig.VERSION_NAME}）",
                                                color = DashColors.Amber,
                                                fontSize = 11.sp
                                            )
                                        }

                                        Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                            Row(
                                                modifier = Modifier
                                                    .clip(RoundedCornerShape(8.dp))
                                                    .clickable { onOpenUrl(entry.repo) }
                                                    .padding(horizontal = 6.dp, vertical = 4.dp),
                                                verticalAlignment = Alignment.CenterVertically,
                                                horizontalArrangement = Arrangement.spacedBy(4.dp)
                                            ) {
                                                Icon(Icons.AutoMirrored.Filled.OpenInNew, contentDescription = null, tint = DashColors.TextSecondary, modifier = Modifier.size(14.dp))
                                                Text("仓库", color = DashColors.TextSecondary, fontSize = 12.sp)
                                            }

                                            Spacer(Modifier.weight(1f))

                                            when {
                                                isBusy -> {
                                                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                                        CircularProgressIndicator(modifier = Modifier.size(16.dp), strokeWidth = 2.dp, color = DashColors.Cyan)
                                                        Text("下载校验中…", color = DashColors.Cyan, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                                                    }
                                                }
                                                !appCompatible -> {
                                                    Text("版本不兼容", color = DashColors.Amber, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                                                }
                                                installed != null && !hasUpdate -> {
                                                    Row(
                                                        verticalAlignment = Alignment.CenterVertically,
                                                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                                                    ) {
                                                        Surface(
                                                            color = DashColors.Red.copy(alpha = 0.15f),
                                                            shape = CircleShape,
                                                            modifier = Modifier
                                                                .clip(CircleShape)
                                                                .clickable {
                                                                    pendingUninstall = entry.installId to entry.name
                                                                }
                                                        ) {
                                                            Row(
                                                                modifier = Modifier.padding(horizontal = 10.dp, vertical = 7.dp),
                                                                verticalAlignment = Alignment.CenterVertically,
                                                                horizontalArrangement = Arrangement.spacedBy(4.dp)
                                                            ) {
                                                                Icon(
                                                                    Icons.Default.Delete,
                                                                    contentDescription = "删除主题",
                                                                    tint = DashColors.Red,
                                                                    modifier = Modifier.size(13.dp)
                                                                )
                                                                Text(
                                                                    "删除",
                                                                    color = DashColors.Red,
                                                                    fontSize = 12.sp,
                                                                    fontWeight = FontWeight.Bold
                                                                )
                                                            }
                                                        }

                                                        Surface(
                                                            color = if (isActive) DashColors.CardSurfaceHigh else DashColors.Green.copy(alpha = 0.16f),
                                                            shape = CircleShape,
                                                            modifier = Modifier
                                                                .clip(CircleShape)
                                                                .clickable {
                                                                    runtime.selectThemeSelection(ThemeSelection.Hot(entry.installId))
                                                                    onInstalledAndInspect(ThemeSelection.Hot(entry.installId))
                                                                    onDismiss()
                                                                }
                                                        ) {
                                                            Text(
                                                                if (isActive) "使用中" else "切换使用",
                                                                color = if (isActive) DashColors.TextSecondary else DashColors.Green,
                                                                fontSize = 12.sp,
                                                                fontWeight = FontWeight.Bold,
                                                                modifier = Modifier.padding(horizontal = 14.dp, vertical = 7.dp)
                                                            )
                                                        }
                                                    }
                                                }
                                                else -> {
                                                    Row(
                                                        verticalAlignment = Alignment.CenterVertically,
                                                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                                                    ) {
                                                        if (installed != null) {
                                                            Surface(
                                                                color = DashColors.Red.copy(alpha = 0.15f),
                                                                shape = CircleShape,
                                                                modifier = Modifier
                                                                    .clip(CircleShape)
                                                                    .clickable {
                                                                        pendingUninstall = entry.installId to entry.name
                                                                    }
                                                            ) {
                                                                Row(
                                                                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 7.dp),
                                                                    verticalAlignment = Alignment.CenterVertically,
                                                                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                                                                ) {
                                                                    Icon(
                                                                        Icons.Default.Delete,
                                                                        contentDescription = "删除主题",
                                                                        tint = DashColors.Red,
                                                                        modifier = Modifier.size(13.dp)
                                                                    )
                                                                    Text(
                                                                        "删除",
                                                                        color = DashColors.Red,
                                                                        fontSize = 12.sp,
                                                                        fontWeight = FontWeight.Bold
                                                                    )
                                                                }
                                                            }
                                                        }
                                                        Surface(
                                                            color = DashColors.Cyan,
                                                            shape = CircleShape,
                                                            modifier = Modifier
                                                                .clip(CircleShape)
                                                                .clickable {
                                                                    scope.launch {
                                                                        installingId = entry.installId
                                                                        runCatching { runtime.installHotThemeFromRegistry(entry, activate = true) }
                                                                            .onSuccess { inst ->
                                                                                showToast("已安装并切换「${inst.manifest.name}」v${inst.manifest.version}", false)
                                                                                onInstalledAndInspect(ThemeSelection.Hot(inst.installId))
                                                                            }
                                                                            .onFailure { err ->
                                                                                showToast("安装失败：${err.message}", true)
                                                                            }
                                                                        installingId = null
                                                                    }
                                                                }
                                                        ) {
                                                            Text(
                                                                if (hasUpdate) "更新到 v${entry.version}" else "安装并应用",
                                                                color = DashColors.OnCyan,
                                                                fontSize = 12.sp,
                                                                fontWeight = FontWeight.Bold,
                                                                modifier = Modifier.padding(horizontal = 14.dp, vertical = 7.dp)
                                                            )
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                HotMarketTab.GIT -> {
                    Column(
                        modifier = Modifier
                            .fillMaxSize()
                            .verticalScroll(rememberScrollState())
                            .padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        Surface(
                            color = DashColors.CardSurface,
                            shape = RoundedCornerShape(14.dp),
                            border = BorderStroke(1.dp, DashColors.CardBorder)
                        ) {
                            Column(
                                modifier = Modifier.fillMaxWidth().padding(14.dp),
                                verticalArrangement = Arrangement.spacedBy(10.dp)
                            ) {
                                Text("从 Git 仓库或直链导入", color = DashColors.TextPrimary, fontWeight = FontWeight.Bold, fontSize = 15.sp)
                                Text(
                                    "支持 GitHub、Gitee、GitCode、AtomGit 仓库链接（含分支与子目录）、owner/repo 简写，或远程 .zip / .ndtheme HTTPS 直链。",
                                    color = DashColors.TextSecondary,
                                    fontSize = 12.sp
                                )
                                OutlinedTextField(
                                    value = gitUrlInput,
                                    onValueChange = { gitUrlInput = it },
                                    label = { Text("Git 仓库地址或直链", fontSize = 12.sp) },
                                    singleLine = true,
                                    modifier = Modifier.fillMaxWidth()
                                )
                                OutlinedTextField(
                                    value = gitSubpathInput,
                                    onValueChange = { gitSubpathInput = it },
                                    label = { Text("可选：多主题合集子目录（如 themes/neon_pulse）", fontSize = 12.sp) },
                                    singleLine = true,
                                    modifier = Modifier.fillMaxWidth()
                                )
                                Button(
                                    onClick = { runGitImport(null) },
                                    enabled = gitUrlInput.isNotBlank() && !isImportingGit,
                                    colors = ButtonDefaults.buttonColors(containerColor = DashColors.Cyan, contentColor = DashColors.OnCyan),
                                    modifier = Modifier.fillMaxWidth().height(46.dp),
                                    shape = RoundedCornerShape(12.dp)
                                ) {
                                    if (isImportingGit) {
                                        CircularProgressIndicator(modifier = Modifier.size(16.dp), strokeWidth = 2.dp, color = DashColors.OnCyan)
                                        Spacer(Modifier.width(8.dp))
                                        Text("正在拉取并编译沙盒校验…", fontWeight = FontWeight.Bold)
                                    } else {
                                        Text("拉取并安装主题", fontWeight = FontWeight.Bold)
                                    }
                                }
                                gitStatusMsg?.let { msg ->
                                    Text(msg, color = if (gitIsError) DashColors.Amber else DashColors.Green, fontSize = 12.sp)
                                }
                            }
                        }

                        if (monorepoSubpaths.isNotEmpty()) {
                            Surface(
                                color = DashColors.CardSurface,
                                shape = RoundedCornerShape(14.dp),
                                border = BorderStroke(1.dp, DashColors.Cyan.copy(alpha = 0.45f))
                            ) {
                                Column(
                                    modifier = Modifier.fillMaxWidth().padding(14.dp),
                                    verticalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    Text("检测到多主题合集仓库，请选择子主题：", color = DashColors.TextPrimary, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                                    monorepoSubpaths.forEach { sub ->
                                        Surface(
                                            color = DashColors.BgObsidian,
                                            shape = RoundedCornerShape(10.dp),
                                            modifier = Modifier
                                                .fillMaxWidth()
                                                .clip(RoundedCornerShape(10.dp))
                                                .clickable {
                                                    gitSubpathInput = sub
                                                    runGitImport(sub)
                                                }
                                        ) {
                                            Row(
                                                modifier = Modifier.padding(10.dp),
                                                verticalAlignment = Alignment.CenterVertically
                                            ) {
                                                Text(sub, color = DashColors.TextPrimary, fontFamily = FontFamily.Monospace, fontSize = 13.sp, modifier = Modifier.weight(1f))
                                                Text("导入", color = DashColors.Cyan, fontWeight = FontWeight.Bold, fontSize = 12.sp)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Surface(
                            color = DashColors.CardSurface.copy(alpha = 0.65f),
                            shape = RoundedCornerShape(12.dp)
                        ) {
                            Column(
                                modifier = Modifier.fillMaxWidth().padding(12.dp),
                                verticalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                Text("支持的链接示例", color = DashColors.TextSecondary, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                                Text("• https://github.com/author/my-dash-theme", color = DashColors.TextTertiary, fontSize = 11.sp, fontFamily = FontFamily.Monospace)
                                Text("• https://gitee.com/author/my-dash-theme（国内直连）", color = DashColors.TextTertiary, fontSize = 11.sp, fontFamily = FontFamily.Monospace)
                                Text("• https://gitcode.com/author/my-dash-theme/tree/main/pkg", color = DashColors.TextTertiary, fontSize = 11.sp, fontFamily = FontFamily.Monospace)
                                Text("• author/my-dash-theme@v1.0.0", color = DashColors.TextTertiary, fontSize = 11.sp, fontFamily = FontFamily.Monospace)
                                Text("• https://example.com/my_theme.ndtheme", color = DashColors.TextTertiary, fontSize = 11.sp, fontFamily = FontFamily.Monospace)
                            }
                        }

                        if (state.installedHotThemes.isNotEmpty()) {
                            InstalledHotThemesManageCard(
                                installed = state.installedHotThemes,
                                activeSelection = state.activeThemeSelection,
                                onUse = { installId ->
                                    runtime.selectThemeSelection(ThemeSelection.Hot(installId))
                                    onInstalledAndInspect(ThemeSelection.Hot(installId))
                                    onDismiss()
                                },
                                onRequestUninstall = { id, name -> pendingUninstall = id to name }
                            )
                        }
                    }
                }

                HotMarketTab.ZIP -> {
                    Column(
                        modifier = Modifier
                            .fillMaxSize()
                            .verticalScroll(rememberScrollState())
                            .padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        Surface(
                            color = DashColors.CardSurface,
                            shape = RoundedCornerShape(14.dp),
                            border = BorderStroke(1.dp, DashColors.CardBorder)
                        ) {
                            Column(
                                modifier = Modifier.fillMaxWidth().padding(14.dp),
                                verticalArrangement = Arrangement.spacedBy(10.dp)
                            ) {
                                Text("导入本地 ZIP / .ndtheme 主题包", color = DashColors.TextPrimary, fontWeight = FontWeight.Bold, fontSize = 15.sp)
                                Text(
                                    "从手机文件管理器、微信/QQ 下载目录选择 .zip 或 .ndtheme 离线主题压缩包，安全校验并编译后立即生效。",
                                    color = DashColors.TextSecondary,
                                    fontSize = 12.sp
                                )
                                Button(
                                    onClick = {
                                        zipPickerLauncher.launch(arrayOf("application/zip", "application/octet-stream", "*/*"))
                                    },
                                    enabled = !isImportingZip,
                                    colors = ButtonDefaults.buttonColors(containerColor = DashColors.Cyan, contentColor = DashColors.OnCyan),
                                    modifier = Modifier.fillMaxWidth().height(46.dp),
                                    shape = RoundedCornerShape(12.dp)
                                ) {
                                    Icon(Icons.Default.FolderOpen, contentDescription = null, modifier = Modifier.size(18.dp))
                                    Spacer(Modifier.width(8.dp))
                                    Text(if (isImportingZip) "正在校验并导入…" else "选择本地 .zip / .ndtheme 文件", fontWeight = FontWeight.Bold)
                                }
                                zipStatusMsg?.let { msg ->
                                    Text(msg, color = if (zipIsError) DashColors.Amber else DashColors.Green, fontSize = 12.sp)
                                }
                            }
                        }

                        Surface(
                            color = DashColors.CardSurface.copy(alpha = 0.65f),
                            shape = RoundedCornerShape(12.dp)
                        ) {
                            Column(
                                modifier = Modifier.fillMaxWidth().padding(12.dp),
                                verticalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                Text("安全沙盒与体积配额", color = DashColors.TextSecondary, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                                Text("• 单个压缩包上限 12 MB，解压上限 25 MB，最多 64 个文件", color = DashColors.TextTertiary, fontSize = 11.sp)
                                Text("• 禁止路径穿越、符号链接与外部字体文件（.ttf/.otf）", color = DashColors.TextTertiary, fontSize = 11.sp)
                                Text("• 单张贴图尺寸 ≤ 2048×2048，总贴图解码内存 ≤ 24 MB", color = DashColors.TextTertiary, fontSize = 11.sp)
                                Text("• 所有脚本运行于纯矢量 FluxVM 沙盒，无网络与硬件权限", color = DashColors.TextTertiary, fontSize = 11.sp)
                            }
                        }

                        if (state.installedHotThemes.isNotEmpty()) {
                            InstalledHotThemesManageCard(
                                installed = state.installedHotThemes,
                                activeSelection = state.activeThemeSelection,
                                onUse = { installId ->
                                    runtime.selectThemeSelection(ThemeSelection.Hot(installId))
                                    onInstalledAndInspect(ThemeSelection.Hot(installId))
                                    onDismiss()
                                },
                                onRequestUninstall = { id, name -> pendingUninstall = id to name }
                            )
                        }
                    }
                }

                HotMarketTab.ACCELERATION -> {
                    Column(
                        modifier = Modifier
                            .fillMaxSize()
                            .verticalScroll(rememberScrollState())
                            .padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        Surface(
                            color = DashColors.CardSurface,
                            shape = RoundedCornerShape(14.dp),
                            border = BorderStroke(1.dp, DashColors.CardBorder)
                        ) {
                            Column(
                                modifier = Modifier.fillMaxWidth().padding(14.dp),
                                verticalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                Text("GitHub 国内加速策略", color = DashColors.TextPrimary, fontWeight = FontWeight.Bold, fontSize = 15.sp)
                                GitAccelerationMode.entries.forEach { mode ->
                                    val isSel = state.gitAccelerationConfig.mode == mode
                                    Surface(
                                        color = if (isSel) DashColors.CyanMuted else DashColors.BgObsidian,
                                        shape = RoundedCornerShape(10.dp),
                                        border = BorderStroke(1.dp, if (isSel) DashColors.Cyan.copy(alpha = 0.5f) else DashColors.CardBorder),
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .clip(RoundedCornerShape(10.dp))
                                            .clickable {
                                                runtime.updateGitAccelerationConfig(state.gitAccelerationConfig.copy(mode = mode))
                                            }
                                    ) {
                                        Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                            Text(
                                                mode.displayName,
                                                color = if (isSel) DashColors.Cyan else DashColors.TextPrimary,
                                                fontWeight = FontWeight.SemiBold,
                                                fontSize = 13.sp
                                            )
                                            Text(mode.subtitle, color = DashColors.TextSecondary, fontSize = 11.sp)
                                        }
                                    }
                                }
                            }
                        }

                        Surface(
                            color = DashColors.CardSurface,
                            shape = RoundedCornerShape(14.dp),
                            border = BorderStroke(1.dp, DashColors.CardBorder)
                        ) {
                            Column(
                                modifier = Modifier.fillMaxWidth().padding(14.dp),
                                verticalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                Text("自定义代理前缀 / 市场源", color = DashColors.TextPrimary, fontWeight = FontWeight.Bold, fontSize = 14.sp)
                                OutlinedTextField(
                                    value = customProxyDraft,
                                    onValueChange = { customProxyDraft = it },
                                    label = { Text("自定义代理（如 https://gh-proxy.com/ 或 {url}）", fontSize = 11.sp) },
                                    singleLine = true,
                                    modifier = Modifier.fillMaxWidth()
                                )
                                OutlinedTextField(
                                    value = registryRepoDraft,
                                    onValueChange = { registryRepoDraft = it },
                                    label = { Text("官方市场仓库（默认 zyfzsi/NinebotDash-Themes）", fontSize = 11.sp) },
                                    singleLine = true,
                                    modifier = Modifier.fillMaxWidth()
                                )
                                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Button(
                                        onClick = {
                                            val repo = registryRepoDraft.trim().ifEmpty { GitAccelerationConfig.DEFAULT_REGISTRY_REPO }
                                            runtime.updateGitAccelerationConfig(
                                                state.gitAccelerationConfig.copy(
                                                    customProxyUrl = customProxyDraft.trim(),
                                                    registryRepo = repo
                                                )
                                            )
                                            showToast("已保存加速与市场源配置", false)
                                        },
                                        colors = ButtonDefaults.buttonColors(containerColor = DashColors.Cyan, contentColor = DashColors.OnCyan)
                                    ) { Text("保存配置", fontSize = 12.sp, fontWeight = FontWeight.Bold) }
                                    OutlinedButton(onClick = {
                                        customProxyDraft = ""
                                        registryRepoDraft = GitAccelerationConfig.DEFAULT_REGISTRY_REPO
                                        runtime.updateGitAccelerationConfig(GitAccelerationConfig())
                                        showToast("已恢复默认国内加速配置", false)
                                    }) { Text("恢复默认", fontSize = 12.sp, color = DashColors.TextSecondary) }
                                }
                            }
                        }

                        Surface(
                            color = DashColors.CardSurface,
                            shape = RoundedCornerShape(14.dp),
                            border = BorderStroke(1.dp, DashColors.CardBorder)
                        ) {
                            Column(
                                modifier = Modifier.fillMaxWidth().padding(14.dp),
                                verticalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                    Text("节点连通性与延迟测速", color = DashColors.TextPrimary, fontWeight = FontWeight.Bold, fontSize = 14.sp, modifier = Modifier.weight(1f))
                                    Surface(
                                        color = DashColors.CyanMuted,
                                        shape = CircleShape,
                                        modifier = Modifier
                                            .clip(CircleShape)
                                            .clickable(enabled = !isProbing) {
                                                scope.launch {
                                                    isProbing = true
                                                    probeResults = runtime.probeGitAccelerationNodes()
                                                    isProbing = false
                                                }
                                            }
                                    ) {
                                        Row(
                                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 6.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(5.dp)
                                        ) {
                                            if (isProbing) {
                                                CircularProgressIndicator(modifier = Modifier.size(13.dp), strokeWidth = 2.dp, color = DashColors.Cyan)
                                            } else {
                                                Icon(Icons.Default.Speed, contentDescription = null, tint = DashColors.Cyan, modifier = Modifier.size(14.dp))
                                            }
                                            Text(if (isProbing) "测速中…" else "一键测速", color = DashColors.Cyan, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                                        }
                                    }
                                }

                                if (probeResults.isEmpty()) {
                                    Text(
                                        "点击「一键测速」探测 jsDelivr 多域名、gh-proxy 节点池、自定义代理及 GitHub 直连延迟，自动优选最快节点。",
                                        color = DashColors.TextSecondary,
                                        fontSize = 12.sp
                                    )
                                } else {
                                    probeResults.forEach { r ->
                                        Row(
                                            modifier = Modifier.fillMaxWidth().padding(vertical = 2.dp),
                                            verticalAlignment = Alignment.CenterVertically
                                        ) {
                                            Box(
                                                modifier = Modifier
                                                    .size(8.dp)
                                                    .clip(CircleShape)
                                                    .background(if (r.reachable) DashColors.Green else DashColors.Red)
                                            )
                                            Spacer(Modifier.width(8.dp))
                                            Text(r.displayName, color = DashColors.TextPrimary, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                                            Text(
                                                r.detail,
                                                color = if (r.reachable) DashColors.Green else DashColors.TextTertiary,
                                                fontSize = 12.sp,
                                                fontFamily = FontFamily.Monospace
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    pendingUninstall?.let { (targetId, targetName) ->
        AlertDialog(
            onDismissRequest = { pendingUninstall = null },
            containerColor = DashColors.CardSurface,
            title = {
                Text(
                    "确认删除主题「$targetName」？",
                    color = DashColors.TextPrimary,
                    fontWeight = FontWeight.Bold
                )
            },
            text = {
                Text(
                    "将从本地删除该主题源码、贴图与缓存；如当前正在使用，会自动切回默认主题。",
                    color = DashColors.TextSecondary,
                    fontSize = 13.sp
                )
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        runtime.uninstallHotTheme(targetId)
                        showToast("已删除主题「$targetName」", false)
                        pendingUninstall = null
                    }
                ) {
                    Text("删除", color = DashColors.Red, fontWeight = FontWeight.Bold)
                }
            },
            dismissButton = {
                TextButton(onClick = { pendingUninstall = null }) {
                    Text("取消", color = DashColors.TextSecondary)
                }
            }
        )
    }
}

@Composable
private fun InstalledHotThemesManageCard(
    installed: List<InstalledHotTheme>,
    activeSelection: ThemeSelection,
    onUse: (String) -> Unit,
    onRequestUninstall: (String, String) -> Unit
) {
    Surface(
        color = DashColors.CardSurface,
        shape = RoundedCornerShape(14.dp),
        border = BorderStroke(1.dp, DashColors.CardBorder)
    ) {
        Column(
            modifier = Modifier.fillMaxWidth().padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Text(
                "本地已安装热加载主题（${installed.size}）",
                color = DashColors.TextPrimary,
                fontWeight = FontWeight.Bold,
                fontSize = 14.sp
            )
            installed.forEach { item ->
                val isActive = activeSelection == ThemeSelection.Hot(item.installId)
                Surface(
                    color = DashColors.BgObsidian,
                    shape = RoundedCornerShape(10.dp)
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 10.dp, vertical = 9.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                Text(
                                    item.manifest.name,
                                    color = DashColors.TextPrimary,
                                    fontWeight = FontWeight.SemiBold,
                                    fontSize = 13.sp,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                                Text(
                                    "v${item.manifest.version}",
                                    color = DashColors.Cyan,
                                    fontFamily = FontFamily.Monospace,
                                    fontSize = 10.5.sp
                                )
                            }
                            Text(
                                "${item.sourceKind.displayName} · ${item.manifest.author}",
                                color = DashColors.TextTertiary,
                                fontSize = 11.sp,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }

                        Surface(
                            color = if (isActive) DashColors.CardSurfaceHigh else DashColors.Green.copy(alpha = 0.16f),
                            shape = CircleShape,
                            modifier = Modifier
                                .clip(CircleShape)
                                .clickable { onUse(item.installId) }
                        ) {
                            Text(
                                if (isActive) "使用中" else "使用",
                                color = if (isActive) DashColors.TextSecondary else DashColors.Green,
                                fontSize = 11.5.sp,
                                fontWeight = FontWeight.Bold,
                                modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp)
                            )
                        }

                        Surface(
                            color = DashColors.Red.copy(alpha = 0.15f),
                            shape = CircleShape,
                            modifier = Modifier
                                .clip(CircleShape)
                                .clickable { onRequestUninstall(item.installId, item.manifest.name) }
                        ) {
                            Row(
                                modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(3.dp)
                            ) {
                                Icon(
                                    Icons.Default.Delete,
                                    contentDescription = "删除主题",
                                    tint = DashColors.Red,
                                    modifier = Modifier.size(13.dp)
                                )
                                Text(
                                    "删除",
                                    color = DashColors.Red,
                                    fontSize = 11.5.sp,
                                    fontWeight = FontWeight.Bold
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun MarketTagChip(title: String, selected: Boolean, onClick: () -> Unit) {
    Surface(
        color = if (selected) DashColors.CyanMuted else DashColors.CardSurface,
        shape = CircleShape,
        border = BorderStroke(1.dp, if (selected) DashColors.Cyan.copy(alpha = 0.5f) else DashColors.CardBorder),
        modifier = Modifier.clip(CircleShape).clickable(onClick = onClick)
    ) {
        Text(
            title,
            color = if (selected) DashColors.Cyan else DashColors.TextSecondary,
            fontSize = 11.sp,
            fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
            modifier = Modifier.padding(horizontal = 11.dp, vertical = 5.dp)
        )
    }
}
