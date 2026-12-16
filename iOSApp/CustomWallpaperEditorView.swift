// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import CoreGraphics
import PhotosUI
import SwiftUI
import UIKit

#if canImport(NinebotDashCore)
import NinebotDashCore
#endif

/// Interactive per-theme static wallpaper editor with WYSIWYG dashboard rendering,
/// 1-finger drag + 2-finger pinch framing, vehicle keepout guide overlay, parked/riding
/// readability preview toggle, and safety-floored dimming controls.
struct CustomWallpaperEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: DashboardController
    @State private var targetSelection: ThemeSelection
    let initialScreenProfile: DashScreenProfile
    var embedsInNavigationStack: Bool = true
    var allowThemeSwitching: Bool = false
    var onDone: (() -> Void)? = nil

    @State private var loadedImage: CGImage?
    @State private var draftConfig: CustomWallpaperConfig = CustomWallpaperConfig()
    @State private var previewImage: CGImage?
    @State private var showKeepoutGuides: Bool = true
    @State private var previewRiding: Bool = true
    @State private var pickedItem: PhotosPickerItem?
    @State private var isImporting: Bool = false
    @State private var errorMessage: String?

    @State private var gestureStartOffsetX: Double = 0.0
    @State private var gestureStartOffsetY: Double = 0.0
    @State private var gestureStartZoom: Double = 1.0
    @State private var isDragging: Bool = false
    @State private var isPinching: Bool = false

    @StateObject private var renderHost = EditorPreviewRendererHost()

    private var supportedDescriptors: [AnyThemeDescriptor] {
        controller.allThemeDescriptors.filter { $0.capabilities.supportsCustomWallpaper }
    }

    private var targetDescriptor: AnyThemeDescriptor {
        supportedDescriptors.first { $0.selection == targetSelection }
            ?? supportedDescriptors.first
            ?? AnyThemeDescriptor(builtin: .cyberSport)
    }

    init(
        controller: DashboardController,
        initialSelection: ThemeSelection,
        initialScreenProfile: DashScreenProfile? = nil,
        embedsInNavigationStack: Bool = true,
        allowThemeSwitching: Bool = false,
        onDone: (() -> Void)? = nil
    ) {
        self.controller = controller
        let supported = controller.allThemeDescriptors.filter { $0.capabilities.supportsCustomWallpaper }
        let resolvedSelection: ThemeSelection
        if supported.contains(where: { $0.selection == initialSelection }) {
            resolvedSelection = initialSelection
        } else {
            resolvedSelection = supported.first?.selection ?? .builtin(.cyberSport)
        }
        _targetSelection = State(initialValue: resolvedSelection)
        let profile = initialScreenProfile ?? controller.dashboardModel.screenProfile
        self.initialScreenProfile = profile
        self.embedsInNavigationStack = embedsInNavigationStack
        self.allowThemeSwitching = allowThemeSwitching
        self.onDone = onDone
        let hasKeepout = profile.topInset > 0 || profile.floatingKeepout != nil
        _showKeepoutGuides = State(initialValue: hasKeepout)
    }

    init(
        controller: DashboardController,
        theme: DashboardTheme,
        initialScreenProfile: DashScreenProfile? = nil,
        embedsInNavigationStack: Bool = true,
        allowThemeSwitching: Bool = false,
        onDone: (() -> Void)? = nil
    ) {
        self.init(
            controller: controller,
            initialSelection: .builtin(theme),
            initialScreenProfile: initialScreenProfile,
            embedsInNavigationStack: embedsInNavigationStack,
            allowThemeSwitching: allowThemeSwitching,
            onDone: onDone
        )
    }

    private var previewAspect: CGFloat {
        CGFloat(initialScreenProfile.width / max(1.0, initialScreenProfile.height))
    }

    private var hasImage: Bool {
        loadedImage != nil
    }

    private var isDefaultFraming: Bool {
        abs(draftConfig.zoom - 1.0) < 0.01
            && abs(draftConfig.offsetX) < 0.01
            && abs(draftConfig.offsetY) < 0.01
    }

    var body: some View {
        Group {
            if embedsInNavigationStack {
                NavigationStack {
                    editorContent
                        .navigationTitle("自定义静态壁纸")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .navigationBarTrailing) {
                                Button("完成") {
                                    if let onDone { onDone() } else { dismiss() }
                                }
                                .fontWeight(.semibold)
                            }
                        }
                }
                .tint(DS.accent)
            } else {
                editorContent
                    .navigationTitle("自定义静态壁纸")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .task(id: targetDescriptor.id) {
            await loadStateForDescriptor(targetDescriptor)
        }
        .onChange(of: pickedItem) { newItem in
            guard let newItem else { return }
            Task { await handlePickedPhoto(newItem) }
        }
    }

    private var editorContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if allowThemeSwitching {
                    themeSelectorStrip
                } else {
                    themeIdentityBanner
                }

                previewStageCard

                photoActionRow

                if let err = errorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(DS.amber)
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(DS.amber)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DS.amber.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: DS.smallRadius, style: .continuous))
                }

                readabilityControlsCard

                safetyAndScopeFootnote
            }
            .padding(16)
        }
        .background(DS.bg.ignoresSafeArea())
    }

    private var themeIdentityBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(DS.accentText)
            VStack(alignment: .leading, spacing: 2) {
                Text("为「\(targetDescriptor.displayName)」独立配置背景")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(DS.textPrimary)
                Text("预览机型：\(initialScreenProfile.displayName) · 单指拖拽、双指缩放调整构图")
                    .font(.caption)
                    .foregroundStyle(DS.textSecondary)
            }
            Spacer()
        }
    }

    private var themeSelectorStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("选择要配置壁纸的主题（每套独立存图）")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DS.textSecondary)
                Spacer()
                Text("\(supportedDescriptors.count) 款支持")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(DS.textTertiary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(supportedDescriptors) { desc in
                        let isSel = desc.selection == targetDescriptor.selection
                        let hasImg = controller.hasCustomWallpaperImage(for: desc)
                        let active = controller.isCustomWallpaperActive(for: desc)
                        Button {
                            targetSelection = desc.selection
                        } label: {
                            HStack(spacing: 5) {
                                if hasImg {
                                    Circle()
                                        .fill(active ? DS.green : DS.amber)
                                        .frame(width: 6, height: 6)
                                }
                                Text(desc.displayName)
                                    .font(.caption.weight(isSel ? .bold : .medium))
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(isSel ? DS.accent : DS.surface)
                            .foregroundStyle(isSel ? DS.onAccent : DS.textPrimary)
                            .clipShape(Capsule())
                            .overlay(
                                Capsule()
                                    .stroke(isSel ? Color.clear : DS.border, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var previewStageCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                let canvasSize = geo.size
                ZStack {
                    RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous)
                        .fill(Color.black)

                    if let cg = renderHost.previewImage ?? previewImage {
                        Image(decorative: cg, scale: 1.0)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: DS.innerRadius, style: .continuous))
                    } else {
                        ProgressView().tint(DS.accent)
                    }

                    if !hasImage && !isImporting {
                        PhotosPicker(selection: $pickedItem, matching: .images, photoLibrary: .shared()) {
                            VStack(spacing: 6) {
                                Image(systemName: "photo.badge.plus")
                                    .font(.title2.weight(.semibold))
                                Text("选择「\(targetDescriptor.displayName)」专属照片")
                                    .font(.footnote.weight(.semibold))
                            }
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(Color.black.opacity(0.68))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(Color.white.opacity(0.28), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    if isImporting {
                        VStack(spacing: 8) {
                            ProgressView().tint(.white)
                            Text("正在优化分辨率并去 EXIF…")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white)
                        }
                        .padding(14)
                        .background(Color.black.opacity(0.75))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .contentShape(Rectangle())
                .gesture(framingGesture(viewSize: canvasSize))
                .onTapGesture(count: 2) {
                    guard hasImage, draftConfig.isEnabled else { return }
                    resetFraming()
                }
                .overlay(alignment: .topLeading) {
                    Button {
                        previewRiding.toggle()
                        scheduleRender()
                    } label: {
                        editorOverlayChip(
                            text: previewRiding ? "骑行 48 km/h" : "驻车 0 km/h",
                            dotColor: previewRiding ? DS.accent : DS.green
                        )
                    }
                    .buttonStyle(.plain)
                    .padding(8)
                }
                .overlay(alignment: .topTrailing) {
                    Button {
                        showKeepoutGuides.toggle()
                        scheduleRender()
                    } label: {
                        editorOverlayChip(
                            text: showKeepoutGuides ? "避让框：开" : "避让框",
                            dotColor: showKeepoutGuides ? DS.red : DS.textTertiary
                        )
                    }
                    .buttonStyle(.plain)
                    .padding(8)
                }
                .overlay(alignment: .bottomLeading) {
                    if hasImage && draftConfig.isEnabled && draftConfig.zoom > 1.02 {
                        editorOverlayChip(
                            text: String(format: "%.2f×", draftConfig.zoom),
                            dotColor: DS.accent
                        )
                        .padding(8)
                        .allowsHitTesting(false)
                    }
                }
                .environment(\.colorScheme, .dark)
            }
            .aspectRatio(previewAspect, contentMode: .fit)

            HStack {
                Text(hasImage ? "在预览图上单指拖动位置、双指缩放大小，双击还原" : "导入后支持单指拖动与双指缩放，轻松避开红框遮挡区")
                    .font(.caption2)
                    .foregroundStyle(DS.textSecondary)
                Spacer()
            }
        }
        .padding(10)
        .background(DS.surface)
        .clipShape(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                .stroke(DS.border, lineWidth: 1)
        )
    }

    private var photoActionRow: some View {
        HStack(spacing: 10) {
            PhotosPicker(selection: $pickedItem, matching: .images, photoLibrary: .shared()) {
                Label(hasImage ? "更换照片" : "选择静态照片", systemImage: "photo.on.rectangle")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(DS.accent)
                    .foregroundStyle(DS.onAccent)
                    .clipShape(RoundedRectangle(cornerRadius: DS.smallRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(isImporting)

            if hasImage {
                Button {
                    resetFraming()
                } label: {
                    Text("重置构图")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(DS.surface)
                        .foregroundStyle(isDefaultFraming ? DS.textTertiary : DS.textPrimary)
                        .clipShape(RoundedRectangle(cornerRadius: DS.smallRadius, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: DS.smallRadius, style: .continuous)
                                .stroke(DS.border, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .disabled(isDefaultFraming)

                Button(role: .destructive) {
                    clearCurrentWallpaper()
                } label: {
                    Image(systemName: "trash")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .background(DS.red.opacity(0.14))
                        .foregroundStyle(DS.red)
                        .clipShape(RoundedRectangle(cornerRadius: DS.smallRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除当前主题壁纸")
            }
        }
    }

    private var readabilityControlsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            if hasImage {
                Toggle(isOn: Binding(
                    get: { draftConfig.isEnabled },
                    set: { newValue in
                        draftConfig.isEnabled = newValue
                        commitDraftConfig()
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("启用「\(targetDescriptor.displayName)」自定义壁纸")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(DS.textPrimary)
                        Text("关闭可临时恢复纯黑背景，保留已裁切照片")
                            .font(.caption)
                            .foregroundStyle(DS.textSecondary)
                    }
                }
                .tint(DS.accent)

                Divider()
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("骑行护读压暗强度")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DS.textPrimary)
                    Spacer()
                    Text("\(Int((draftConfig.dimStrength * 100.0).rounded()))%")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(DS.accentText)
                }
                Slider(
                    value: Binding(
                        get: { draftConfig.dimStrength },
                        set: { newVal in
                            draftConfig.dimStrength = min(
                                max((newVal * 100.0).rounded() / 100.0, CustomWallpaperConfig.minDimStrength),
                                CustomWallpaperConfig.maxDimStrength
                            )
                            scheduleRender()
                        }
                    ),
                    in: CustomWallpaperConfig.minDimStrength...CustomWallpaperConfig.maxDimStrength,
                    step: 0.01,
                    onEditingChanged: { editing in
                        if !editing && hasImage {
                            commitDraftConfig()
                        }
                    }
                )
                .tint(DS.accent)
                .disabled(!hasImage || !draftConfig.isEnabled)

                Text("支持 0%–85% 调节；压暗过低（尤其是低于 38%）可能会影响骑行时车速、电量与导航等仪表盘信息的阅读。")
                    .font(.caption)
                    .foregroundStyle(DS.textSecondary)

                if draftConfig.dimStrength < CustomWallpaperConfig.recommendedSafeDimStrength {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(DS.amber)
                            .padding(.top, 1)
                        Text("当前压暗低于 38%，在强光或浅色画面下可能严重影响仪表盘文字与车速的辨识度，请结合实车观感谨慎设置。")
                            .font(.caption)
                            .foregroundStyle(DS.amber)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if hasImage && draftConfig.imageLuminance > 0.55 {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "sun.max.trianglebadge.exclamationmark")
                            .font(.caption)
                            .foregroundStyle(DS.amber)
                            .padding(.top, 1)
                        Text(draftConfig.dimStrength < CustomWallpaperConfig.recommendedSafeDimStrength
                             ? "检测到画面整体偏亮，调低压暗会同步减弱对比度保护，建议适当调高以免影响阅读。"
                             : "检测到画面整体偏亮，骑行时已自动叠加对比度保护。")
                            .font(.caption)
                            .foregroundStyle(DS.amber)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            Divider()

            Toggle(isOn: Binding(
                get: { draftConfig.dynamicRidingVeil },
                set: { newValue in
                    draftConfig.dynamicRidingVeil = newValue
                    if hasImage {
                        commitDraftConfig()
                    } else {
                        scheduleRender()
                    }
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("驻车通透 · 骑行护读")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DS.textPrimary)
                    Text("停车时柔和提亮展示壁纸，起步（≥ 3 km/h）后平滑加深遮罩确保读数清晰")
                        .font(.caption)
                        .foregroundStyle(DS.textSecondary)
                }
            }
            .tint(DS.accent)
            .disabled(!hasImage || !draftConfig.isEnabled)
        }
        .padding(14)
        .background(DS.surface)
        .clipShape(RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                .stroke(DS.border, lineWidth: 1)
        )
    }

    private var safetyAndScopeFootnote: some View {
        Text("仅支持静态图片（JPG / PNG / HEIC / WebP），不支持 GIF 与视频以防分散骑行注意力；照片自动去 EXIF 缩放到合适分辨率并按主题独立存于本机私有目录，兼容九号 4.3 寸、5 寸、7 寸、极核及手机全屏仪表。")
            .font(.caption2)
            .foregroundStyle(DS.textTertiary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
    }

    private func editorOverlayChip(text: String, dotColor: Color) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(dotColor)
                .frame(width: 6, height: 6)
            Text(text)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.white.opacity(0.92))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.black.opacity(0.62))
        .clipShape(Capsule())
    }

    // MARK: - Gestures

    private func framingGesture(viewSize: CGSize) -> some Gesture {
        let drag = DragGesture(minimumDistance: 1)
            .onChanged { value in
                guard hasImage, draftConfig.isEnabled, let img = loadedImage else { return }
                if !isDragging {
                    isDragging = true
                    gestureStartOffsetX = draftConfig.offsetX
                    gestureStartOffsetY = draftConfig.offsetY
                }
                let viewW = max(1.0, Double(viewSize.width))
                let viewH = max(1.0, Double(viewSize.height))
                let baseRect = computeWallpaperDrawRect(
                    imageWidth: Double(img.width),
                    imageHeight: Double(img.height),
                    target: DashRect(x: 0, y: 0, width: viewW, height: viewH),
                    zoom: draftConfig.zoom,
                    offsetX: 0.0,
                    offsetY: 0.0
                )
                let maxShiftX = max(0.0, (baseRect.width - viewW) * 0.5)
                let maxShiftY = max(0.0, (baseRect.height - viewH) * 0.5)
                if maxShiftX > 0.5 {
                    draftConfig.offsetX = min(max(gestureStartOffsetX + Double(value.translation.width) / maxShiftX, -1.0), 1.0)
                }
                if maxShiftY > 0.5 {
                    draftConfig.offsetY = min(max(gestureStartOffsetY + Double(value.translation.height) / maxShiftY, -1.0), 1.0)
                }
                scheduleRender()
            }
            .onEnded { _ in
                guard isDragging else { return }
                isDragging = false
                commitDraftConfig()
            }

        let pinch = MagnificationGesture()
            .onChanged { scale in
                guard hasImage, draftConfig.isEnabled else { return }
                if !isPinching {
                    isPinching = true
                    gestureStartZoom = draftConfig.zoom
                }
                draftConfig.zoom = min(
                    max(gestureStartZoom * Double(scale), CustomWallpaperConfig.minZoom),
                    CustomWallpaperConfig.maxZoom
                )
                scheduleRender()
            }
            .onEnded { _ in
                guard isPinching else { return }
                isPinching = false
                commitDraftConfig()
            }

        return drag.simultaneously(with: pinch)
    }

    // MARK: - Actions

    private func loadStateForDescriptor(_ descriptor: AnyThemeDescriptor) async {
        errorMessage = nil
        draftConfig = controller.wallpaperConfig(forThemeId: descriptor.id)
        loadedImage = await controller.loadCustomWallpaperImage(for: descriptor)
        scheduleRender()
    }

    private func handlePickedPhoto(_ item: PhotosPickerItem) async {
        isImporting = true
        errorMessage = nil
        defer {
            isImporting = false
            pickedItem = nil
        }
        do {
            guard let data = try await item.loadTransferable(type: Data.self), !data.isEmpty else {
                errorMessage = CustomWallpaperError.emptyImageData.localizedDescription
                return
            }
            let (cg, cfg) = try await controller.importCustomWallpaper(data: data, for: targetDescriptor)
            loadedImage = cg
            draftConfig = cfg
            scheduleRender()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func resetFraming() {
        draftConfig.zoom = 1.0
        draftConfig.offsetX = 0.0
        draftConfig.offsetY = 0.0
        commitDraftConfig()
    }

    private func clearCurrentWallpaper() {
        loadedImage = nil
        draftConfig = CustomWallpaperConfig()
        controller.clearCustomWallpaper(for: targetDescriptor)
        scheduleRender()
    }

    private func commitDraftConfig() {
        controller.updateCustomWallpaperConfig(draftConfig, for: targetDescriptor, loadedImage: loadedImage)
        scheduleRender()
    }

    private func scheduleRender() {
        let speed = previewRiding ? 48.2 : 0.0
        let snap = TelemetrySnapshot(
            speedKmh: speed,
            maxSpeedKmh: 64.5,
            avgSpeedKmh: 36.8,
            tripDistanceKm: 12.64,
            tripDurationSec: 1245,
            altitudeMeters: 42,
            headingDegrees: 128,
            gpsAccuracyMeters: 3.2,
            hasGPSFix: true,
            longitudinalG: previewRiding ? 0.32 : 0.0,
            telemetrySource: .vehicleBLE,
            vehiclePowerWatts: previewRiding ? 1480 : 0,
            peakPowerWatts: 2850,
            peakRegenWatts: -720,
            vehicleBatteryPercent: 84,
            vehicleBatteryVoltage: 79.4,
            batterySourceKind: .vehicleBLE,
            batteryNominalVoltage: 72,
            vehicleRangeKm: 61.2,
            vehicleMainPowerOn: true,
            bleConnected: true,
            batteryLevel: 0.84,
            speedHistory: [12, 22, 31, 38, 44, 48, 52, 49, 46, speed],
            timestamp: Date(),
            isSimulated: false,
            dashboardConnected: true,
            maxScaleKmh: controller.maxScaleKmh,
            tirePressure: .samplePreview,
            vehicleGear: .samplePreview,
            wallpaper: draftConfig.toPresentation(hasImage: loadedImage != nil)
        )
        renderHost.render(
            snapshot: snap,
            descriptor: targetDescriptor,
            hotThemeStore: controller.hotThemeStore,
            screenProfile: initialScreenProfile,
            keepoutGuides: showKeepoutGuides,
            wallpaperImage: loadedImage,
            wallpaperConfig: draftConfig
        )
    }
}

private final class EditorPreviewRendererHost: ObservableObject {
    @Published var previewImage: CGImage?
    private let queue = DispatchQueue(label: "NinebotDash.wallpaperEditorPreview", qos: .userInteractive)
    private let renderer = DashboardRenderer(spriteCacheByteLimit: 4 * 1024 * 1024)
    private var latestSeq: UInt64 = 0

    func render(
        snapshot: TelemetrySnapshot,
        descriptor: AnyThemeDescriptor,
        hotThemeStore: HotThemeStore,
        screenProfile: DashScreenProfile,
        keepoutGuides: Bool,
        wallpaperImage: CGImage?,
        wallpaperConfig: CustomWallpaperConfig
    ) {
        latestSeq &+= 1
        let seq = latestSeq
        queue.async { [weak self] in
            guard let self else { return }
            self.renderer.hotThemeStore = hotThemeStore
            self.renderer.setCustomWallpaper(
                wallpaperImage,
                forThemeId: descriptor.id,
                supportsCustomWallpaper: descriptor.capabilities.supportsCustomWallpaper,
                config: wallpaperConfig
            )
            guard let pb = self.renderer.renderPixelBuffer(
                snapshot: snapshot,
                selection: descriptor.selection,
                screenProfile: screenProfile,
                drawKeepoutGuides: keepoutGuides
            ),
                  let cg = self.renderer.makeCGImage(from: pb) else { return }
            DispatchQueue.main.async {
                guard self.latestSeq == seq else { return }
                self.previewImage = cg
            }
        }
    }
}
#endif
