// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import SwiftUI
import UIKit

#if canImport(NinebotDashCore)
import NinebotDashCore
#endif

/// Dedicated landscape full-screen dashboard mode that turns the mounted iPhone directly
/// into an edge-to-edge riding instrument cluster (with zero vehicle keepout boxes when
/// not casting to a scooter TFT).
struct PhoneFullScreenDashboardView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    @ObservedObject var controller: DashboardController

    @State private var showControls = true
    @State private var isTouchLocked = false
    @State private var showLockHint = false
    @State private var showNavigationSheet = false
    @State private var autoHideTask: Task<Void, Never>?
    @State private var lockHintTask: Task<Void, Never>?

    private var orderedThemes: [AnyThemeDescriptor] {
        let all = controller.allThemeDescriptors
        let favs = all.filter { controller.isFavorite(id: $0.id) }
        let rest = all.filter { !controller.isFavorite(id: $0.id) }
        return favs + rest
    }

    private var isNavigating: Bool {
        switch controller.navHUDState.status {
        case .planning, .navigating, .rerouting:
            return true
        default:
            return false
        }
    }

    private var sourceBadgeTitle: String {
        if controller.isDemoMode { return "模拟骑行" }
        if controller.activeTelemetrySource == .externalController && controller.controllerState.isConnected {
            return controller.externalControllerConfig.kind.shortBadge
        }
        if controller.activeTelemetrySource == .vehicleBLE && controller.bleState.isConnected {
            return "车辆蓝牙"
        }
        return "手机定位"
    }

    private var sourceBadgeColor: Color {
        if controller.isDemoMode { return DS.purple }
        if controller.activeTelemetrySource == .externalController && controller.controllerState.isConnected {
            return DS.accent
        }
        if controller.activeTelemetrySource == .vehicleBLE && controller.bleState.isConnected {
            return DS.accent
        }
        return DS.green
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()

                FullScreenDashboardCanvas(store: controller.previewStore)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        handleCanvasTap()
                    }

                if showControls && !isTouchLocked {
                    controlsOverlay
                        .transition(.opacity)
                }

                if isTouchLocked && showLockHint {
                    VStack {
                        Spacer()
                        touchUnlockPill
                            .padding(.bottom, 12)
                    }
                    .transition(.opacity)
                }
            }
            .onAppear {
                OrientationController.lockLandscape()
                let profile = makeProfile(size: geo.size, safeInsets: geo.safeAreaInsets)
                controller.setPhoneDashboardActive(true, profile: profile)
                scheduleAutoHide()
            }
            .onChange(of: geo.size) { newSize in
                let profile = makeProfile(size: newSize, safeInsets: geo.safeAreaInsets)
                controller.updatePhoneDashboardProfile(profile)
            }
            .onChange(of: geo.safeAreaInsets) { newInsets in
                let profile = makeProfile(size: geo.size, safeInsets: newInsets)
                controller.updatePhoneDashboardProfile(profile)
            }
            .onChange(of: controller.phoneDashboardHiDPIEnabled) { _ in
                let profile = makeProfile(size: geo.size, safeInsets: geo.safeAreaInsets)
                controller.updatePhoneDashboardProfile(profile)
            }
            .onChange(of: displayScale) { _ in
                let profile = makeProfile(size: geo.size, safeInsets: geo.safeAreaInsets)
                controller.updatePhoneDashboardProfile(profile)
            }
            .onDisappear {
                autoHideTask?.cancel()
                lockHintTask?.cancel()
                controller.setPhoneDashboardActive(false)
                OrientationController.unlockToDefault()
            }
        }
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all)
        .environment(\.colorScheme, .dark)
        .sheet(isPresented: $showNavigationSheet) {
            NavigationSheetView(controller: controller)
        }
        .onChange(of: showNavigationSheet) { presented in
            if presented {
                autoHideTask?.cancel()
            } else if showControls && !isTouchLocked {
                scheduleAutoHide()
            }
        }
    }

    private func makeProfile(size: CGSize, safeInsets: EdgeInsets) -> DashScreenProfile {
        let totalW = max(1.0, Double(size.width + safeInsets.leading + safeInsets.trailing))
        let totalH = max(1.0, Double(size.height + safeInsets.top + safeInsets.bottom))
        let landscapeW = max(totalW, totalH)
        let landscapeH = min(totalW, totalH)
        let aspect = landscapeW / max(1.0, landscapeH)
        let isLandscape = totalW >= totalH
        let leftFrac = isLandscape ? Double(safeInsets.leading) / landscapeW : 0.0
        let rightFrac = isLandscape ? Double(safeInsets.trailing) / landscapeW : 0.0
        let topFrac = isLandscape ? Double(safeInsets.top) / landscapeH : 0.0
        let bottomFrac = isLandscape ? Double(safeInsets.bottom) / landscapeH : 0.0
        let targetPxH: Double? = controller.phoneDashboardHiDPIEnabled
            ? (landscapeH * Double(max(1.0, displayScale)))
            : nil
        return DashScreenProfile.phoneFullScreen(
            aspectRatio: aspect,
            leftSafeFraction: leftFrac,
            rightSafeFraction: rightFrac,
            topSafeFraction: topFrac,
            bottomSafeFraction: bottomFrac,
            targetPixelHeight: targetPxH
        )
    }

    private func handleCanvasTap() {
        if isTouchLocked {
            withAnimation(.easeInOut(duration: 0.18)) {
                showLockHint = true
            }
            scheduleLockHintHide()
            return
        }
        withAnimation(.easeInOut(duration: 0.2)) {
            showControls.toggle()
        }
        if showControls {
            scheduleAutoHide()
        } else {
            autoHideTask?.cancel()
        }
    }

    private func scheduleAutoHide() {
        autoHideTask?.cancel()
        autoHideTask = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard !showNavigationSheet else { return }
                withAnimation(.easeOut(duration: 0.25)) {
                    showControls = false
                }
            }
        }
    }

    private func scheduleLockHintHide() {
        lockHintTask?.cancel()
        lockHintTask = Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.25)) {
                    showLockHint = false
                }
            }
        }
    }

    private func stepTheme(by delta: Int) {
        let list = orderedThemes
        guard !list.isEmpty else { return }
        let curId = controller.activeThemeDescriptor.id
        let idx = list.firstIndex(where: { $0.id == curId }) ?? 0
        let next = (idx + delta + list.count) % list.count
        UISelectionFeedbackGenerator().selectionChanged()
        controller.selectThemeSelection(list[next].selection)
        scheduleAutoHide()
    }

    private var controlsOverlay: some View {
        VStack {
            HStack(spacing: 10) {
                Button {
                    dismiss()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                        Text("退出全屏")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.66), in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 0.8))
                }
                .buttonStyle(.plain)

                HStack(spacing: 6) {
                    Circle()
                        .fill(sourceBadgeColor)
                        .frame(width: 7, height: 7)
                    Text(sourceBadgeTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                    if controller.isStreamingToNinebot {
                        Text("· 投屏中")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(DS.accent)
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(.black.opacity(0.58), in: Capsule())

                Spacer()

                if !controller.isStreamingToNinebot {
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        controller.phoneDashboardHiDPIEnabled.toggle()
                        scheduleAutoHide()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: controller.phoneDashboardHiDPIEnabled ? "sparkles" : "leaf.fill")
                                .font(.system(size: 12, weight: .semibold))
                            Text(controller.phoneDashboardHiDPIEnabled ? "原生高清" : "1x 省电")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(controller.phoneDashboardHiDPIEnabled ? DS.accent : .white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.66), in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    autoHideTask?.cancel()
                    showNavigationSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isNavigating ? "location.fill" : "location")
                            .font(.system(size: 12, weight: .semibold))
                        Text(isNavigating ? "导航中" : "导航")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(isNavigating ? DS.accent : .white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.66), in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 0.8))
                }
                .buttonStyle(.plain)

                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    autoHideTask?.cancel()
                    withAnimation(.easeInOut(duration: 0.18)) {
                        isTouchLocked = true
                        showControls = false
                        showLockHint = true
                    }
                    scheduleLockHintHide()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 12, weight: .semibold))
                        Text("防误触")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.66), in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.22), lineWidth: 0.8))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)

            Spacer()

            themeSwitcherBar
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
        }
    }

    private var themeSwitcherBar: some View {
        let favIds = controller.favoriteThemeIds
        let themes = orderedThemes
        let activeId = controller.activeThemeDescriptor.id
        return HStack(spacing: 8) {
            Button {
                stepTheme(by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(.black.opacity(0.66), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 0.8))
            }
            .buttonStyle(.plain)

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(themes) { item in
                            let selected = item.id == activeId
                            Button {
                                UISelectionFeedbackGenerator().selectionChanged()
                                controller.selectThemeSelection(item.selection)
                                scheduleAutoHide()
                            } label: {
                                HStack(spacing: 4) {
                                    if favIds.contains(item.id) {
                                        Image(systemName: "star.fill")
                                            .font(.system(size: 9))
                                            .foregroundStyle(selected ? .black : DS.amber)
                                    }
                                    Text(item.displayName)
                                        .font(.system(size: 12.5, weight: selected ? .bold : .medium))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(selected ? .black : .white.opacity(0.92))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(
                                    selected ? DS.accent : Color.black.opacity(0.64),
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule().stroke(
                                        selected ? DS.accent : Color.white.opacity(0.20),
                                        lineWidth: 0.8
                                    )
                                )
                            }
                            .buttonStyle(.plain)
                            .id(item.id)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .onAppear {
                    proxy.scrollTo(activeId, anchor: .center)
                }
                .onChange(of: controller.activeThemeSelection) { _ in
                    withAnimation(.easeInOut(duration: 0.2)) {
                        proxy.scrollTo(controller.activeThemeDescriptor.id, anchor: .center)
                    }
                }
            }

            Button {
                stepTheme(by: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(.black.opacity(0.66), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 0.8))
            }
            .buttonStyle(.plain)
        }
    }

    private var touchUnlockPill: some View {
        HStack(spacing: 7) {
            Image(systemName: "lock.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(DS.amber)
            Text("防误触已锁定 · 长按此处解锁")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.black.opacity(0.76), in: Capsule())
        .overlay(Capsule().stroke(DS.amber.opacity(0.55), lineWidth: 1.0))
        .onLongPressGesture(minimumDuration: 0.7) {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            lockHintTask?.cancel()
            withAnimation(.easeInOut(duration: 0.2)) {
                isTouchLocked = false
                showLockHint = false
                showControls = true
            }
            scheduleAutoHide()
        }
    }
}

private struct FullScreenDashboardCanvas: View {
    @ObservedObject var store: DashboardPreviewStore

    var body: some View {
        ZStack {
            Color.black
            if let cg = store.image {
                Image(decorative: cg, scale: 1.0)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
    }
}
#endif
