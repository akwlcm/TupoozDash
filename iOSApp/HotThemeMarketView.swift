// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import SwiftUI
import UIKit
import UniformTypeIdentifiers

#if canImport(NinebotDashCore)
import NinebotDashCore
#endif

private enum HotMarketTab: String, CaseIterable, Identifiable {
    case market = "market"
    case git = "git"
    case zip = "zip"
    case acceleration = "acceleration"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .market: return "官方市场"
        case .git: return "Git 导入"
        case .zip: return "ZIP 包"
        case .acceleration: return "国内加速"
        }
    }

    var icon: String {
        switch self {
        case .market: return "sparkles.rectangle.stack"
        case .git: return "link"
        case .zip: return "archivebox"
        case .acceleration: return "bolt.shield"
        }
    }
}

/// 4-tab hot-loaded theme center: Official Registry Market, Direct Git Import, Local ZIP Import, and Domestic Acceleration.
struct HotThemeMarketView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @ObservedObject var controller: DashboardController
    var onInstalledAndInspect: ((ThemeSelection) -> Void)? = nil

    @State private var activeTab: HotMarketTab = .market

    // Market state
    @State private var registryEntries: [ThemeRegistryEntry] = []
    @State private var isLoadingRegistry: Bool = false
    @State private var registrySourceBadge: String = ""
    @State private var registryError: String? = nil
    @State private var searchQuery: String = ""
    @State private var selectedTag: ThemeStyleTag? = nil
    @State private var previewImages: [String: UIImage] = [:]
    @State private var installingId: String? = nil

    // Git import state
    @State private var gitURLInput: String = ""
    @State private var gitSubpathInput: String = ""
    @State private var isImportingGit: Bool = false
    @State private var gitStatusMessage: String? = nil
    @State private var gitIsError: Bool = false
    @State private var monorepoChoices: (source: ParsedGitSource, ref: String, subpaths: [String])? = nil

    // ZIP import state
    @State private var showFileImporter: Bool = false
    @State private var zipStatusMessage: String? = nil
    @State private var zipIsError: Bool = false

    // Acceleration probe state
    @State private var customProxyDraft: String = ""
    @State private var registryRepoDraft: String = ""
    @State private var isProbingNodes: Bool = false
    @State private var probeResults: [AccelerationNodeProbeResult] = []

    // Feedback banner
    @State private var toastMessage: String? = nil
    @State private var toastIsError: Bool = false
    @State private var pendingUninstallTheme: (installId: String, name: String)? = nil

    private var filteredMarketEntries: [ThemeRegistryEntry] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return registryEntries.filter { entry in
            if let tag = selectedTag, !entry.resolvedStyleTags.contains(tag) {
                return false
            }
            if q.isEmpty { return true }
            return entry.name.lowercased().contains(q)
                || entry.author.lowercased().contains(q)
                || entry.subtitle.lowercased().contains(q)
                || entry.id.lowercased().contains(q)
        }
    }

    private var allowedArchiveTypes: [UTType] {
        var types: [UTType] = [.zip]
        if let ndtheme = UTType(filenameExtension: "ndtheme") {
            types.append(ndtheme)
        }
        return types
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                tabPickerBar
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(DS.surface)

                if let toastMessage {
                    HStack(spacing: 8) {
                        Image(systemName: toastIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(toastIsError ? DS.amber : DS.green)
                        Text(toastMessage)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(DS.textPrimary)
                            .lineLimit(3)
                        Spacer()
                        Button {
                            self.toastMessage = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(DS.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background((toastIsError ? DS.amber : DS.green).opacity(0.14))
                }

                Divider().overlay(DS.border)

                Group {
                    switch activeTab {
                    case .market:
                        marketTabView
                    case .git:
                        gitImportTabView
                    case .zip:
                        zipImportTabView
                    case .acceleration:
                        accelerationTabView
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DS.bg)
            }
            .navigationTitle("热加载主题中心")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if activeTab == .market {
                        Button {
                            Task { await loadRegistry(force: true) }
                        } label: {
                            if isLoadingRegistry {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                        }
                        .disabled(isLoadingRegistry)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .tint(DS.accent)
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: allowedArchiveTypes,
            allowsMultipleSelection: false
        ) { result in
            handleZipFileSelection(result)
        }
        .confirmationDialog(
            "确认删除主题「\(pendingUninstallTheme?.name ?? "")」？",
            isPresented: Binding(
                get: { pendingUninstallTheme != nil },
                set: { if !$0 { pendingUninstallTheme = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除主题", role: .destructive) {
                if let target = pendingUninstallTheme {
                    controller.uninstallHotTheme(installId: target.installId)
                    showToast("已删除主题「\(target.name)」", isError: false)
                }
                pendingUninstallTheme = nil
            }
            Button("取消", role: .cancel) {
                pendingUninstallTheme = nil
            }
        } message: {
            Text("将从本地删除该主题源码、贴图与缓存；如当前正在使用，会自动切回默认主题。")
        }
        .onAppear {
            customProxyDraft = controller.gitAccelerationConfig.customProxyURL
            registryRepoDraft = controller.gitAccelerationConfig.registryRepo
            if let cached = controller.themeRegistryClient.loadCachedIndex() {
                registryEntries = cached.themes
                registrySourceBadge = "本地缓存"
            }
            Task { await loadRegistry(force: false) }
        }
    }

    // MARK: - Top Tab Bar

    private var tabPickerBar: some View {
        HStack(spacing: 6) {
            ForEach(HotMarketTab.allCases) { tab in
                let isSel = tab == activeTab
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        activeTab = tab
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 13, weight: .semibold))
                        Text(tab.title)
                            .font(.caption2.weight(isSel ? .bold : .medium))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .foregroundStyle(isSel ? DS.accentText : DS.textSecondary)
                    .background(isSel ? DS.accent.opacity(0.14) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(isSel ? DS.accent.opacity(0.45) : Color.clear, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Tab 1: Official Registry Market

    private var marketTabView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // Search & Source Status
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(DS.textTertiary)
                            .font(.caption)
                        TextField("搜索主题名称、作者或 ID", text: $searchQuery)
                            .font(.subheadline)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                        if !searchQuery.isEmpty {
                            Button { searchQuery = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(DS.textTertiary)
                                    .font(.caption)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(DS.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(DS.border, lineWidth: 1))
                }

                // Style Tag Filter
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        tagChip(title: "全部风格", selected: selectedTag == nil) { selectedTag = nil }
                        ForEach(ThemeStyleTag.allCases) { tag in
                            tagChip(title: tag.displayName, selected: selectedTag == tag) {
                                selectedTag = (selectedTag == tag) ? nil : tag
                            }
                        }
                    }
                }

                HStack {
                    Text("索引源：\(controller.gitAccelerationConfig.registryRepo)")
                        .font(.caption2)
                        .foregroundStyle(DS.textTertiary)
                        .lineLimit(1)
                    Spacer()
                    if !registrySourceBadge.isEmpty {
                        Text(registrySourceBadge)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(DS.accentText)
                    }
                }

                if let registryError, registryEntries.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: "wifi.exclamationmark")
                                .foregroundStyle(DS.amber)
                                .font(.title3)
                            Text("暂未拉取到官方市场索引")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(DS.textPrimary)
                        }
                        Text(registryError)
                            .font(.caption)
                            .foregroundStyle(DS.textSecondary)
                        Text("提示：可先切换至「国内加速」页测速或填写代理，也可以直接通过「Git 导入」或「ZIP 包」加载任意主题。")
                            .font(.caption)
                            .foregroundStyle(DS.textTertiary)
                        HStack(spacing: 8) {
                            Button("重试拉取") { Task { await loadRegistry(force: true) } }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            Button("去配置加速") { activeTab = .acceleration }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DS.surface)
                    .clipShape(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous).stroke(DS.border, lineWidth: 1))
                } else if isLoadingRegistry && registryEntries.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView("正在通过国内加速节点拉取主题列表…")
                            .font(.caption)
                            .padding(.vertical, 36)
                        Spacer()
                    }
                } else if filteredMarketEntries.isEmpty {
                    VStack(spacing: 8) {
                        Text("未找到匹配的主题")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DS.textPrimary)
                        Text("社区作者只需向 NinebotDash-Themes 提交仓库链接 PR 即可在此展示。")
                            .font(.caption)
                            .foregroundStyle(DS.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(filteredMarketEntries) { entry in
                            marketEntryCard(entry)
                        }
                    }
                }
            }
            .padding(14)
        }
    }

    private func marketEntryCard(_ entry: ThemeRegistryEntry) -> some View {
        let installed = controller.hotThemeStore.installedTheme(for: entry.installId)
        let hasUpdate = installed.map { ThemeRegistryClient.isRemoteEntryNewer(remote: entry, installed: $0) } ?? false
        let isActive = controller.activeThemeSelection == .hot(entry.installId)
        let isCompatibleApp = ThemeRegistryClient.isAppVersionCompatible(
            minAppVersion: entry.minAppVersion,
            currentAppVersion: controller.currentAppShortVersion
        )
        let isBusy = installingId == entry.installId

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.black)
                    if let img = previewImages[entry.installId] {
                        Image(uiImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        VStack(spacing: 4) {
                            Image(systemName: "gauge.with.dots.needle.67percent")
                                .font(.title3)
                                .foregroundStyle(DS.accent.opacity(0.7))
                            Text(entry.shortTag)
                                .font(.caption2.monospaced().weight(.bold))
                                .foregroundStyle(DS.textSecondary)
                        }
                    }
                }
                .frame(width: 112, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(DS.border, lineWidth: 1))
                .task(id: entry.installId) {
                    if previewImages[entry.installId] == nil,
                       let data = await controller.themeRegistryClient.fetchPreviewImage(for: entry),
                       let img = UIImage(data: data) {
                        previewImages[entry.installId] = img
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(entry.name)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(DS.textPrimary)
                            .lineLimit(1)
                        Text("v\(entry.version)")
                            .font(.caption2.monospaced().weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(DS.surfaceHigh)
                            .foregroundStyle(DS.accentText)
                            .clipShape(Capsule())
                        Spacer()
                    }
                    Text(entry.subtitle.isEmpty ? entry.description : entry.subtitle)
                        .font(.caption)
                        .foregroundStyle(DS.textSecondary)
                        .lineLimit(2)
                    HStack(spacing: 8) {
                        Text("作者：\(entry.author)")
                        Text("·")
                        Text("\(max(1, entry.packageSizeBytes / 1024)) KB")
                        if !entry.mirrors.isEmpty {
                            Text("· 国内镜像")
                                .foregroundStyle(DS.green)
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(DS.textTertiary)
                }
            }

            if !isCompatibleApp, let minVer = entry.minAppVersion {
                Text("需要 NinebotDash v\(minVer) 或更高版本（当前 v\(controller.currentAppShortVersion)）")
                    .font(.caption2)
                    .foregroundStyle(DS.amber)
            }

            HStack(spacing: 8) {
                if let repoURL = URL(string: entry.repo) {
                    Button {
                        openURL(repoURL)
                    } label: {
                        Label("仓库", systemImage: "arrow.up.right.square")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(DS.textSecondary)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                if isBusy {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("下载校验中…")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(DS.accentText)
                    }
                } else if !isCompatibleApp {
                    Text("版本不兼容")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(DS.amber)
                } else if installed != nil && !hasUpdate {
                    Button {
                        pendingUninstallTheme = (entry.installId, entry.name)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "trash")
                                .font(.caption2.weight(.bold))
                            Text("删除")
                                .font(.caption.weight(.bold))
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(DS.red.opacity(0.15))
                        .foregroundStyle(DS.red)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        controller.selectThemeSelection(.hot(entry.installId))
                        onInstalledAndInspect?(.hot(entry.installId))
                        dismiss()
                    } label: {
                        Text(isActive ? "使用中" : "切换使用")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(isActive ? DS.surfaceHigh : DS.green.opacity(0.18))
                            .foregroundStyle(isActive ? DS.textSecondary : DS.green)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                } else {
                    if installed != nil {
                        Button {
                            pendingUninstallTheme = (entry.installId, entry.name)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "trash")
                                    .font(.caption2.weight(.bold))
                                Text("删除")
                                    .font(.caption.weight(.bold))
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(DS.red.opacity(0.15))
                            .foregroundStyle(DS.red)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        Task { await installEntry(entry) }
                    } label: {
                        Text(hasUpdate ? "更新到 v\(entry.version)" : "安装并应用")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(DS.accent)
                            .foregroundStyle(DS.onAccent)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .background(DS.surface)
        .clipShape(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous).stroke(DS.border, lineWidth: 1))
    }

    // MARK: - Tab 2: Direct Git Import

    private var gitImportTabView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("从 Git 仓库或直链导入")
                        .font(.headline)
                        .foregroundStyle(DS.textPrimary)
                    Text("支持 GitHub、Gitee、GitCode、AtomGit 仓库链接（含分支与子目录）、`owner/repo` 简写，或远程 `.zip` / `.ndtheme` HTTPS 直链。")
                        .font(.caption)
                        .foregroundStyle(DS.textSecondary)

                    TextField("https://github.com/owner/repo 或 gitee.com/...", text: $gitURLInput)
                        .font(.subheadline)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .keyboardType(.URL)
                        .padding(10)
                        .background(DS.bg)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(DS.border, lineWidth: 1))

                    TextField("可选：多主题仓库子目录（如 themes/neon_pulse）", text: $gitSubpathInput)
                        .font(.subheadline)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .padding(10)
                        .background(DS.bg)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(DS.border, lineWidth: 1))

                    Button {
                        Task { await runGitImport(overrideSubpath: nil) }
                    } label: {
                        HStack(spacing: 8) {
                            if isImportingGit {
                                ProgressView().controlSize(.small).tint(DS.onAccent)
                            } else {
                                Image(systemName: "arrow.down.circle.fill")
                            }
                            Text(isImportingGit ? "正在拉取并编译沙盒校验…" : "拉取并安装主题")
                                .font(.subheadline.weight(.bold))
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(gitURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isImportingGit ? DS.surfaceHigh : DS.accent)
                        .foregroundStyle(gitURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isImportingGit ? DS.textTertiary : DS.onAccent)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .disabled(gitURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isImportingGit)
                    .buttonStyle(.plain)

                    if let gitStatusMessage {
                        Text(gitStatusMessage)
                            .font(.caption)
                            .foregroundStyle(gitIsError ? DS.amber : DS.green)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(14)
                .background(DS.surface)
                .clipShape(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous).stroke(DS.border, lineWidth: 1))

                if let mono = monorepoChoices {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("检测到多主题合集仓库，请选择要导入的子主题：")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(DS.textPrimary)
                        ForEach(mono.subpaths, id: \.self) { sub in
                            Button {
                                gitSubpathInput = sub
                                Task { await runGitImport(overrideSubpath: sub) }
                            } label: {
                                HStack {
                                    Image(systemName: "folder.fill")
                                        .foregroundStyle(DS.accent)
                                    Text(sub)
                                        .font(.subheadline.monospaced())
                                        .foregroundStyle(DS.textPrimary)
                                    Spacer()
                                    Image(systemName: "arrow.down.circle")
                                        .foregroundStyle(DS.accentText)
                                }
                                .padding(10)
                                .background(DS.bg)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(14)
                    .background(DS.surface)
                    .clipShape(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous).stroke(DS.accent.opacity(0.45), lineWidth: 1))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("支持的链接示例")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DS.textSecondary)
                    Text("• https://github.com/author/my-dash-theme")
                    Text("• https://gitee.com/author/my-dash-theme（国内直连）")
                    Text("• https://gitcode.com/author/my-dash-theme/tree/main/themes/demo")
                    Text("• author/my-dash-theme@v1.0.0")
                    Text("• https://example.com/my_theme.ndtheme")
                }
                .font(.caption2.monospaced())
                .foregroundStyle(DS.textTertiary)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.surface.opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous))

                if !controller.installedHotThemes.isEmpty {
                    installedHotThemesSection
                }
            }
            .padding(14)
        }
    }

    // MARK: - Tab 3: Local ZIP / .ndtheme Import

    private var zipImportTabView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: "archivebox.fill")
                            .font(.title2)
                            .foregroundStyle(DS.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("导入本地 ZIP / .ndtheme 主题包")
                                .font(.headline)
                                .foregroundStyle(DS.textPrimary)
                            Text("从「文件」App、微信/QQ 转发或隔空投送导入离线主题压缩包")
                                .font(.caption)
                                .foregroundStyle(DS.textSecondary)
                        }
                    }

                    Button {
                        showFileImporter = true
                    } label: {
                        Label("从「文件」选择 .zip / .ndtheme", systemImage: "folder.badge.plus")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(DS.accent)
                            .foregroundStyle(DS.onAccent)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    if let zipStatusMessage {
                        Text(zipStatusMessage)
                            .font(.caption)
                            .foregroundStyle(zipIsError ? DS.amber : DS.green)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(14)
                .background(DS.surface)
                .clipShape(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous).stroke(DS.border, lineWidth: 1))

                VStack(alignment: .leading, spacing: 6) {
                    Text("安全沙盒与体积配额")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(DS.textSecondary)
                    Text("• 单个压缩包上限 12 MB，解压上限 25 MB，最多 64 个文件")
                    Text("• 禁止路径穿越、符号链接与外部字体文件（.ttf/.otf）")
                    Text("• 单张贴图尺寸 ≤ 2048×2048，总贴图解码内存 ≤ 24 MB")
                    Text("• 所有脚本在本地 FluxVM 纯矢量沙盒运行，无网络/文件/硬件访问权限")
                }
                .font(.caption)
                .foregroundStyle(DS.textTertiary)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.surface.opacity(0.6))
                .clipShape(RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous))

                if !controller.installedHotThemes.isEmpty {
                    installedHotThemesSection
                }
            }
            .padding(14)
        }
    }

    private var installedHotThemesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("本地已安装热加载主题（\(controller.installedHotThemes.count)）")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(DS.textPrimary)
            ForEach(controller.installedHotThemes) { item in
                let isActive = controller.activeThemeSelection == .hot(item.installId)
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(item.manifest.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DS.textPrimary)
                                .lineLimit(1)
                            Text("v\(item.manifest.version)")
                                .font(.caption2.monospaced())
                                .foregroundStyle(DS.accentText)
                        }
                        Text("\(item.sourceKind.displayName) · \(item.manifest.author)")
                            .font(.caption2)
                            .foregroundStyle(DS.textTertiary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button {
                        controller.selectThemeSelection(.hot(item.installId))
                        onInstalledAndInspect?(.hot(item.installId))
                        dismiss()
                    } label: {
                        Text(isActive ? "使用中" : "使用")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(isActive ? DS.surfaceHigh : DS.green.opacity(0.16))
                            .foregroundStyle(isActive ? DS.textSecondary : DS.green)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    Button {
                        pendingUninstallTheme = (item.installId, item.manifest.name)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "trash")
                                .font(.caption2.weight(.bold))
                            Text("删除")
                                .font(.caption.weight(.bold))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(DS.red.opacity(0.15))
                        .foregroundStyle(DS.red)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(10)
                .background(DS.bg)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(14)
        .background(DS.surface)
        .clipShape(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous).stroke(DS.border, lineWidth: 1))
    }

    // MARK: - Tab 4: Domestic Git Acceleration

    private var accelerationTabView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("GitHub 国内加速策略")
                        .font(.headline)
                        .foregroundStyle(DS.textPrimary)

                    ForEach(GitAccelerationMode.allCases, id: \.self) { mode in
                        let isSel = controller.gitAccelerationConfig.mode == mode
                        Button {
                            var cfg = controller.gitAccelerationConfig
                            cfg.mode = mode
                            controller.gitAccelerationConfig = cfg
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: isSel ? "largecircle.fill.circle" : "circle")
                                    .foregroundStyle(isSel ? DS.accent : DS.textTertiary)
                                    .padding(.top, 2)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mode.displayName)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(DS.textPrimary)
                                    Text(mode.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(DS.textSecondary)
                                }
                                Spacer()
                            }
                            .padding(10)
                            .background(isSel ? DS.accent.opacity(0.10) : DS.bg)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(isSel ? DS.accent.opacity(0.5) : DS.border, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(14)
                .background(DS.surface)
                .clipShape(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous).stroke(DS.border, lineWidth: 1))

                VStack(alignment: .leading, spacing: 10) {
                    Text("自定义代理前缀 / 市场源")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DS.textPrimary)

                    TextField("自定义代理，如 https://gh-proxy.com/ 或含 {url} 模板", text: $customProxyDraft)
                        .font(.caption)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .padding(10)
                        .background(DS.bg)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(DS.border, lineWidth: 1))

                    TextField("官方市场仓库（默认 zyfzsi/NinebotDash-Themes）", text: $registryRepoDraft)
                        .font(.caption)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .padding(10)
                        .background(DS.bg)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(DS.border, lineWidth: 1))

                    HStack(spacing: 10) {
                        Button("保存配置") {
                            var cfg = controller.gitAccelerationConfig
                            cfg.customProxyURL = customProxyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            let repo = registryRepoDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            cfg.registryRepo = repo.isEmpty ? GitAccelerationConfig.defaultRegistryRepo : repo
                            controller.gitAccelerationConfig = cfg
                            controller.themeRegistryClient.accelerator.healthTracker.reset()
                            showToast("已保存加速与市场源配置", isError: false)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button("恢复默认") {
                            customProxyDraft = ""
                            registryRepoDraft = GitAccelerationConfig.defaultRegistryRepo
                            controller.gitAccelerationConfig = GitAccelerationConfig()
                            controller.themeRegistryClient.accelerator.healthTracker.reset()
                            showToast("已恢复默认国内加速配置", isError: false)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(14)
                .background(DS.surface)
                .clipShape(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous).stroke(DS.border, lineWidth: 1))

                // 1-Tap Node Speed Probe
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("节点连通性与延迟测速")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(DS.textPrimary)
                        Spacer()
                        Button {
                            Task { await runNodeProbe() }
                        } label: {
                            HStack(spacing: 5) {
                                if isProbingNodes {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: "speedometer")
                                }
                                Text(isProbingNodes ? "测速中…" : "一键测速")
                                    .font(.caption.weight(.bold))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(DS.accent.opacity(0.16))
                            .foregroundStyle(DS.accentText)
                            .clipShape(Capsule())
                        }
                        .disabled(isProbingNodes)
                        .buttonStyle(.plain)
                    }

                    if probeResults.isEmpty {
                        Text("点击「一键测速」探测 jsDelivr 多域名、gh-proxy 节点池、自定义代理及 GitHub 直连的真实耗时，自动优选最快节点。")
                            .font(.caption)
                            .foregroundStyle(DS.textSecondary)
                    } else {
                        ForEach(probeResults) { res in
                            HStack {
                                Circle()
                                    .fill(res.reachable ? DS.green : DS.red)
                                    .frame(width: 8, height: 8)
                                Text(res.displayName)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(DS.textPrimary)
                                Spacer()
                                Text(res.detail)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(res.reachable ? DS.green : DS.textTertiary)
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
                .padding(14)
                .background(DS.surface)
                .clipShape(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous).stroke(DS.border, lineWidth: 1))
            }
            .padding(14)
        }
    }

    // MARK: - Actions

    private func tagChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(selected ? .bold : .medium))
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(selected ? DS.accent.opacity(0.18) : DS.surface)
                .foregroundStyle(selected ? DS.accentText : DS.textSecondary)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(selected ? DS.accent.opacity(0.5) : DS.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func showToast(_ message: String, isError: Bool) {
        toastMessage = message
        toastIsError = isError
    }

    private func loadRegistry(force: Bool) async {
        isLoadingRegistry = true
        registryError = nil
        do {
            let res = try await controller.refreshThemeRegistry(force: force)
            registryEntries = res.index.themes
            registrySourceBadge = res.fromCache ? "离线缓存" : "已同步 · \(res.usedNodeName)"
        } catch {
            registryError = error.localizedDescription
        }
        isLoadingRegistry = false
    }

    private func installEntry(_ entry: ThemeRegistryEntry) async {
        installingId = entry.installId
        do {
            let installed = try await controller.installHotThemeFromRegistry(entry, activate: true)
            showToast("已安装并切换「\(installed.manifest.name)」v\(installed.manifest.version)", isError: false)
            onInstalledAndInspect?(.hot(installed.installId))
        } catch {
            showToast("安装失败：\(error.localizedDescription)", isError: true)
        }
        installingId = nil
    }

    private func runGitImport(overrideSubpath: String?) async {
        let raw = gitURLInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        let subTrim = (overrideSubpath ?? gitSubpathInput).trimmingCharacters(in: .whitespacesAndNewlines)
        let subParam = subTrim.isEmpty ? nil : subTrim

        isImportingGit = true
        gitStatusMessage = nil
        gitIsError = false
        monorepoChoices = nil
        do {
            let outcome = try await controller.importHotThemeFromGitURL(raw, selectedSubpath: subParam, activate: true)
            switch outcome {
            case .installed(let installed, let node):
                gitStatusMessage = "导入成功：「\(installed.manifest.name)」v\(installed.manifest.version)（经由 \(node)）"
                gitIsError = false
                showToast("已安装并切换「\(installed.manifest.name)」", isError: false)
                onInstalledAndInspect?(.hot(installed.installId))
            case .monorepoSelection(let source, let ref, let subpaths):
                monorepoChoices = (source, ref, subpaths)
                gitStatusMessage = "检测到 \(subpaths.count) 个子主题，请在下方点击选择导入。"
                gitIsError = false
            }
        } catch {
            gitStatusMessage = "导入失败：\(error.localizedDescription)"
            gitIsError = true
            showToast(error.localizedDescription, isError: true)
        }
        isImportingGit = false
    }

    private func handleZipFileSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let err):
            zipStatusMessage = "选择文件失败：\(err.localizedDescription)"
            zipIsError = true
        case .success(let urls):
            guard let url = urls.first else { return }
            do {
                let installed = try controller.importHotThemeFromLocalFileURL(url, activate: true)
                zipStatusMessage = "导入成功：「\(installed.manifest.name)」v\(installed.manifest.version)"
                zipIsError = false
                showToast("已安装并切换「\(installed.manifest.name)」", isError: false)
                onInstalledAndInspect?(.hot(installed.installId))
            } catch {
                zipStatusMessage = "导入失败：\(error.localizedDescription)"
                zipIsError = true
                showToast(error.localizedDescription, isError: true)
            }
        }
    }

    private func runNodeProbe() async {
        isProbingNodes = true
        probeResults = await controller.themeRegistryClient.accelerator.probeAccelerationNodes()
        isProbingNodes = false
    }
}
#endif
