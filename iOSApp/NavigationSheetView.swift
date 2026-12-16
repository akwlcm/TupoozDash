// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

#if os(iOS)
import SwiftUI

#if canImport(NinebotDashCore)
import NinebotDashCore
#endif

struct NavigationSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @ObservedObject var controller: DashboardController
    var embedsInNavigationStack: Bool = true
    var onDone: (() -> Void)? = nil

    @State private var searchQuery: String = ""
    @State private var keyInput: String = ""
    @State private var showKeyPlain: Bool = false
    @State private var showKeySection: Bool = false
    @State private var searchDebounceTask: Task<Void, Never>?

    var body: some View {
        if embedsInNavigationStack {
            NavigationStack {
                formContent
            }
        } else {
            formContent
        }
    }

    private var formContent: some View {
        Form {
            if controller.isDemoMode {
                Section("离线动态插拔演示") {
                    Toggle("模拟导航路线（预览地图展开与改布局）", isOn: $controller.demoNavigationEnabled)
                }
            }

            if controller.isNavigationActive {
                activeNavigationSection
            }

            if controller.navCandidateDestination != nil {
                routeOptionsSection
            }

            destinationSearchSection

            if !controller.navSearchResults.isEmpty && controller.navCandidateDestination == nil {
                searchResultsSection
            }

            if !controller.navRecentDestinations.isEmpty
                && controller.navCandidateDestination == nil
                && searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                recentDestinationsSection
            }

            travelPreferencesSection
            voiceGuidanceSection
            keyConfigurationSection
        }
        .navigationTitle("高德骑行导航")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("完成") { closeView() }
            }
        }
        .onAppear {
            showKeySection = !controller.amapKeyConfigured
            controller.clearNavigationMessages()
        }
        .onDisappear {
            searchDebounceTask?.cancel()
            controller.cancelNavigationSearch(clearResults: false)
            if controller.isLoadingCandidateRoutes {
                controller.clearNavigationCandidates()
            }
        }
    }

    private func closeView() {
        if let onDone {
            onDone()
        } else {
            dismiss()
        }
    }

    // MARK: - Active Navigation Banner

    private var activeNavigationSection: some View {
        Section("当前导航") {
            let nav = controller.navHUDState
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: nav.status == .arrived ? "flag.checkered.circle.fill" : "location.north.circle.fill")
                        .font(.title3)
                        .foregroundStyle(nav.status == .rerouting ? DS.amber : (nav.status == .arrived ? DS.green : DS.accentText))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(nav.destinationName.isEmpty ? "目的地" : nav.destinationName)
                            .font(.subheadline.weight(.bold))
                        Text(controller.navigationSummaryLine)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                HStack(spacing: 10) {
                    if !controller.selectedTheme.capabilities.supportsNavigation {
                        Button {
                            controller.selectedTheme = .navHud
                            closeView()
                        } label: {
                            Label("切换到战机导航仪表", systemImage: "map")
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(DS.accent)
                        .foregroundStyle(DS.onAccent)
                    }

                    Button(role: .destructive) {
                        controller.stopNavigation()
                    } label: {
                        Label("结束导航", systemImage: "xmark.circle")
                            .font(.caption.weight(.bold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Multi-Route Selection (up to 3 options)

    private var routeOptionsSection: some View {
        Section {
            if let dest = controller.navCandidateDestination {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "flag.fill")
                        .font(.subheadline)
                        .foregroundStyle(DS.accentText)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(dest.name)
                            .font(.subheadline.weight(.bold))
                            .lineLimit(1)
                        Text(dest.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(controller.navTravelMode.shortLabel)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(DS.accent.opacity(0.18), in: Capsule())
                        .foregroundStyle(DS.accentText)
                }

                if controller.isLoadingCandidateRoutes {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在规划\(controller.navTravelMode.displayName)路线（最多 3 条方案）…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                } else if !controller.navCandidateRoutes.isEmpty {
                    let routes = controller.navCandidateRoutes
                    let selectedIdx = max(0, min(routes.count - 1, controller.navSelectedCandidateIndex))
                    let labels = NavigationRoute.assignCandidateLabels(for: routes)

                    if routes[selectedIdx].usedLongDistanceFallback {
                        Text("超出\(controller.navTravelMode.shortLabel)单次规划上限，已自动切换为不走高速远距离路线（请注意限行标志）")
                            .font(.caption2)
                            .foregroundStyle(DS.amber)
                    }

                    RouteOptionsOverviewMap(routes: routes, selectedIndex: selectedIdx)
                        .frame(height: 152)
                        .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))

                    ForEach(Array(routes.enumerated()), id: \.offset) { idx, route in
                        let isSelected = idx == selectedIdx
                        Button {
                            controller.selectCandidateRoute(index: idx)
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Text("\(idx + 1)")
                                    .font(.caption.weight(.bold).monospacedDigit())
                                    .frame(width: 22, height: 22)
                                    .background(isSelected ? DS.accent : Color.secondary.opacity(0.22), in: Circle())
                                    .foregroundStyle(isSelected ? DS.onAccent : .primary)
                                    .padding(.top, 2)

                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        Text(labels[idx])
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(
                                                (isSelected ? DS.accent : Color.secondary).opacity(0.18),
                                                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            )
                                            .foregroundStyle(isSelected ? DS.accentText : .secondary)

                                        Text(formatDuration(route.totalDurationSeconds))
                                            .font(.subheadline.weight(.bold).monospacedDigit())
                                            .foregroundStyle(.primary)

                                        Text("· \(formatMeters(route.totalDistanceMeters))")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }

                                    let meta = routeMetaLine(route)
                                    if !meta.isEmpty {
                                        Text(meta)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                }
                                Spacer(minLength: 4)
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .font(.body)
                                    .foregroundStyle(isSelected ? DS.accentText : Color.secondary.opacity(0.45))
                                    .padding(.top, 2)
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        if controller.confirmCandidateRouteSelection(autoSwitchTheme: true) {
                            closeView()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "location.north.fill")
                            Text(routes.count > 1 ? "开始导航（方案 \(selectedIdx + 1)）" : "开始导航")
                                .fontWeight(.bold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DS.accent)
                    .foregroundStyle(DS.onAccent)
                }
            }
        } header: {
            HStack {
                Text(
                    controller.navCandidateRoutes.count > 1
                        ? "选择路线方案（共 \(controller.navCandidateRoutes.count) 条）"
                        : "路线方案确认"
                )
                Spacer()
                Button("重新选点") {
                    controller.clearNavigationCandidates()
                }
                .font(.caption)
            }
        }
    }

    // MARK: - Search Destination

    private var destinationSearchSection: some View {
        Section("搜索目的地") {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("输入目的地名称，如 望京SOHO", text: $searchQuery)
                    .submitLabel(.search)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit {
                        triggerExplicitSearch()
                    }
                    .onChange(of: searchQuery) { newVal in
                        scheduleDebouncedSuggestions(newVal)
                    }
                if !searchQuery.isEmpty {
                    Button {
                        searchDebounceTask?.cancel()
                        searchQuery = ""
                        controller.cancelNavigationSearch(clearResults: true)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            Button {
                triggerExplicitSearch()
            } label: {
                HStack {
                    if controller.isSearchingNavPOI || controller.isPlanningNavRoute || controller.isLoadingCandidateRoutes {
                        ProgressView()
                            .scaleEffect(0.85)
                    } else {
                        Image(systemName: "magnifyingglass.circle.fill")
                    }
                    Text(
                        (controller.isPlanningNavRoute || controller.isLoadingCandidateRoutes)
                            ? "正在规划\(controller.navTravelMode.displayName)路线…"
                            : "搜索地点"
                    )
                    .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
            }
            .disabled(
                !controller.amapKeyConfigured
                    || searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || controller.isSearchingNavPOI
                    || controller.isPlanningNavRoute
                    || controller.isLoadingCandidateRoutes
            )

            if !controller.amapKeyConfigured {
                Text("请先在下方配置您自己的高德地图 Key，即可搜索地点并规划导航路线。")
                    .font(.caption)
                    .foregroundStyle(DS.amber)
            }

            if let err = controller.navErrorMessage {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(DS.red)
            }
            if let info = controller.navInfoMessage {
                Text(info)
                    .font(.caption)
                    .foregroundStyle(DS.green)
            }
        }
    }

    private var searchResultsSection: some View {
        Section("搜索结果（点击查看路线方案）") {
            ForEach(controller.navSearchResults) { poi in
                Button {
                    controller.previewNavigationRoutes(to: poi)
                } label: {
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: "mappin.circle.fill")
                            .font(.title3)
                            .foregroundStyle(DS.accentText)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(poi.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(poi.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if let dist = poi.distanceMeters {
                            Text(formatMeters(dist))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(DS.accentText)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .disabled(controller.isPlanningNavRoute || controller.isLoadingCandidateRoutes)
            }
        }
    }

    private var recentDestinationsSection: some View {
        Section {
            ForEach(controller.navRecentDestinations) { poi in
                Button {
                    controller.previewNavigationRoutes(to: poi)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "clock.arrow.circlepath")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(poi.name)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(poi.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                            .font(.caption)
                            .foregroundStyle(DS.accentText)
                    }
                }
                .disabled(!controller.amapKeyConfigured || controller.isPlanningNavRoute || controller.isLoadingCandidateRoutes)
            }
        } header: {
            HStack {
                Text("最近目的地")
                Spacer()
                Button("清空") {
                    controller.clearRecentNavDestinations()
                }
                .font(.caption)
            }
        }
    }

    // MARK: - Travel Mode & Map Backdrop

    private var travelPreferencesSection: some View {
        Section("路线与显示偏好") {
            Picker("导航路线档位", selection: $controller.navTravelMode) {
                Text("电动车骑行（推荐）").tag(NavigationTravelMode.electrobike)
                Text("摩托车导航").tag(NavigationTravelMode.motorcycle)
                Text("自行车骑行").tag(NavigationTravelMode.bicycling)
            }

            if controller.navTravelMode == .motorcycle {
                Toggle(isOn: $controller.navMotorcycleAvoidHighway) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("摩托车避开高速")
                        Text("默认不走高速公路、优先国道/省道并支持长途跨城算路；使用高德机动车道规划，请注意当地禁摩与限行标志")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("电动车/自行车档位若遇超远距离超出高德单次骑行上限，将自动切换为不走高速远距离路线")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Toggle(isOn: $controller.navSimpleModeEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("简易导航模式")
                    Text("仅显示超大转向箭头与剩余距离，适合小屏或强光下快速查看")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Toggle(isOn: $controller.navDarkMapBackdropEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("显示暗黑街道底图")
                    Text(
                        controller.navSimpleModeEnabled
                            ? "关闭简易导航模式后可显示街道底图"
                            : "联网时加载暗黑风格实时街道底图，断网或信号弱时自动切换为路线图"
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
            .disabled(controller.navSimpleModeEnabled)

            Toggle(isOn: $controller.navNorthUpEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("北向朝上")
                    Text(
                        controller.navNorthUpEnabled
                            ? "地图固定正北朝上，自车箭头随实际骑行方向旋转"
                            : "车头朝上（默认）：地图随骑行方向旋转，前进方向始终朝上"
                    )
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var voiceGuidanceSection: some View {
        Section {
            Toggle(isOn: $controller.voiceNavEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("语音播报")
                    Text("转向与到达提示。默认关闭，开启后才会在导航时播报")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            if controller.voiceNavEnabled {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("播报音量")
                        Spacer()
                        Text("\(Int(controller.voiceVolume * 100))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $controller.voiceVolume, in: 0.3...1.0)
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("播报语速")
                        Spacer()
                        Text(String(format: "%.2fx", controller.voiceSpeechRate * 2.0))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $controller.voiceSpeechRate, in: 0.42...0.60)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Picker("播报密度", selection: $controller.voiceDensity) {
                        ForEach(VoiceAnnounceDensity.allCases) { d in
                            Text(d.displayName).tag(d)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text(controller.voiceDensity.summary)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Button {
                    controller.playVoiceSample()
                } label: {
                    Label("试听播报", systemImage: "speaker.wave.2.fill")
                }
            }
        } header: {
            Text("语音导航")
        }
    }

    // MARK: - User-Provided Amap Key Setup

    private var keyConfigurationSection: some View {
        Section {
            DisclosureGroup(isExpanded: $showKeySection) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        if showKeyPlain {
                            TextField("粘贴您的高德地图 Key", text: $keyInput)
                                .font(.footnote.monospaced())
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            SecureField("粘贴您的高德地图 Key", text: $keyInput)
                                .font(.footnote.monospaced())
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        Button {
                            showKeyPlain.toggle()
                        } label: {
                            Image(systemName: showKeyPlain ? "eye.slash" : "eye")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 10) {
                        Button {
                            let toSave = keyInput
                            controller.saveAndValidateAmapKey(toSave) { ok in
                                if ok {
                                    keyInput = ""
                                    showKeySection = false
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                if controller.isValidatingAmapKey {
                                    ProgressView().scaleEffect(0.8)
                                }
                                Text(controller.isValidatingAmapKey ? "验证中…" : "保存并验证 Key")
                                    .font(.caption.weight(.bold))
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(DS.accent)
                        .foregroundStyle(DS.onAccent)
                        .disabled(keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || controller.isValidatingAmapKey)

                        if controller.amapKeyConfigured {
                            Button(role: .destructive) {
                                controller.clearAmapKey()
                                keyInput = ""
                            } label: {
                                Text("清除")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("如何准备自己的高德地图 Key（免费）：")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("1. 前往高德开放平台控制台，完成个人实名认证并创建应用；")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text("2. 点击添加 Key，服务平台务必选择「Web服务」；")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text("3. 复制生成的 Key 粘贴到上方保存即可（密钥加密保存在本机，仅在使用高德地图服务时发送给高德）。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 2)

                    Button {
                        if let url = URL(string: "https://console.amap.com/dev/key/app") {
                            openURL(url)
                        }
                    } label: {
                        Label("打开高德开放平台控制台", systemImage: "arrow.up.right.square")
                            .font(.caption.weight(.semibold))
                    }
                }
                .padding(.vertical, 4)
            } label: {
                HStack {
                    Label("高德地图 Key", systemImage: "key.fill")
                    Spacer()
                    Text(controller.amapKeyConfigured ? "已配置（\(controller.amapKeyMasked)）" : "未配置")
                        .font(.caption.monospaced())
                        .foregroundStyle(controller.amapKeyConfigured ? DS.green : DS.amber)
                }
            }
        } header: {
            Text("高德地图配置")
        }
    }

    // MARK: - Helpers

    private func scheduleDebouncedSuggestions(_ text: String) {
        searchDebounceTask?.cancel()
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleaned.isEmpty && controller.navCandidateDestination != nil {
            controller.clearNavigationCandidates()
        }
        guard controller.amapKeyConfigured, cleaned.count >= 2 else {
            if cleaned.isEmpty {
                controller.cancelNavigationSearch(clearResults: true)
            } else {
                controller.cancelNavigationSearch(clearResults: false)
            }
            return
        }
        searchDebounceTask = Task {
            try? await Task.sleep(nanoseconds: 380_000_000)
            guard !Task.isCancelled else { return }
            controller.searchNavigationSuggestions(cleaned)
        }
    }

    private func triggerExplicitSearch() {
        searchDebounceTask?.cancel()
        let cleaned = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        controller.clearNavigationCandidates()
        controller.searchNavigationPlaces(cleaned)
    }

    private func formatMeters(_ meters: Double) -> String {
        if meters < 1000.0 {
            return "\(Int(meters.rounded()))m"
        }
        return String(format: "%.1fkm", meters / 1000.0)
    }

    private func formatDuration(_ seconds: Double) -> String {
        let mins = max(1, Int(ceil(max(0.0, seconds) / 60.0)))
        if mins >= 60 {
            let h = mins / 60
            let m = mins % 60
            return m == 0 ? "\(h)小时" : "\(h)小时\(m)分"
        }
        return "\(mins)分钟"
    }

    private func routeMetaLine(_ route: NavigationRoute) -> String {
        var parts: [String] = []
        if let lights = route.trafficLightsCount, lights > 0 {
            parts.append("红绿灯 \(lights) 个")
        }
        if let tolls = route.tollsYuan, tolls >= 0.5 {
            parts.append("约收费 ¥\(Int(tolls.rounded()))")
        }
        if !route.viaRoadsSummary.isEmpty {
            parts.append("途经 \(route.viaRoadsSummary)")
        }
        return parts.joined(separator: " · ")
    }
}

/// Lightweight zero-API-cost vector comparison preview for up to 3 Amap candidate routes.
private struct RouteOptionsOverviewMap: View {
    let routes: [NavigationRoute]
    let selectedIndex: Int

    var body: some View {
        Canvas { ctx, size in
            let rect = CGRect(origin: .zero, size: size)
            ctx.fill(
                Path(roundedRect: rect, cornerRadius: 12),
                with: .color(Color(red: 0.05, green: 0.07, blue: 0.11))
            )

            // Subtle tactical reference grid
            var gridPath = Path()
            let cols = 6
            let rows = 4
            for i in 1..<cols {
                let x = size.width * CGFloat(i) / CGFloat(cols)
                gridPath.move(to: CGPoint(x: x, y: 0))
                gridPath.addLine(to: CGPoint(x: x, y: size.height))
            }
            for j in 1..<rows {
                let y = size.height * CGFloat(j) / CGFloat(rows)
                gridPath.move(to: CGPoint(x: 0, y: y))
                gridPath.addLine(to: CGPoint(x: size.width, y: y))
            }
            ctx.stroke(gridPath, with: .color(.white.opacity(0.06)), lineWidth: 0.8)

            let sampled = routes.map { $0.sampledOverviewPoints(maxPoints: 140) }
            let allPoints = sampled.flatMap { $0 }
            guard let firstPt = allPoints.first else { return }

            var minLat = firstPt.latitude
            var maxLat = firstPt.latitude
            var minLng = firstPt.longitude
            var maxLng = firstPt.longitude
            for p in allPoints {
                minLat = min(minLat, p.latitude)
                maxLat = max(maxLat, p.latitude)
                minLng = min(minLng, p.longitude)
                maxLng = max(maxLng, p.longitude)
            }
            let midLat = (minLat + maxLat) * 0.5
            let cosLat = max(0.15, cos(midLat * .pi / 180.0))
            let spanX = max(1e-5, (maxLng - minLng) * cosLat)
            let spanY = max(1e-5, maxLat - minLat)
            let pad: CGFloat = 22.0
            let availW = max(10.0, size.width - pad * 2.0)
            let availH = max(10.0, size.height - pad * 2.0)
            let scale = min(availW / CGFloat(spanX), availH / CGFloat(spanY))
            let usedW = CGFloat(spanX) * scale
            let usedH = CGFloat(spanY) * scale
            let offsetX = (size.width - usedW) * 0.5
            let offsetY = (size.height - usedH) * 0.5

            func project(_ pt: NavigationGeoPoint) -> CGPoint {
                let x = offsetX + CGFloat((pt.longitude - minLng) * cosLat) * scale
                let y = offsetY + CGFloat(maxLat - pt.latitude) * scale
                return CGPoint(x: x, y: y)
            }

            let projected = sampled.map { $0.map(project) }
            let safeSel = max(0, min(projected.count - 1, selectedIndex))

            // Draw unselected routes first
            for (idx, pts) in projected.enumerated() where idx != safeSel && pts.count >= 2 {
                var path = Path()
                path.addLines(pts)
                ctx.stroke(
                    path,
                    with: .color(Color(red: 0.56, green: 0.67, blue: 0.80).opacity(0.45)),
                    style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round)
                )
            }

            // Draw selected route on top with subtle glow
            if safeSel < projected.count, projected[safeSel].count >= 2 {
                var selPath = Path()
                selPath.addLines(projected[safeSel])
                ctx.stroke(
                    selPath,
                    with: .color(DS.accent.opacity(0.28)),
                    style: StrokeStyle(lineWidth: 8.0, lineCap: .round, lineJoin: .round)
                )
                ctx.stroke(
                    selPath,
                    with: .color(DS.accent),
                    style: StrokeStyle(lineWidth: 3.4, lineCap: .round, lineJoin: .round)
                )
            }

            // Draw numbered route pills when multiple routes exist
            if projected.count > 1 {
                let order = projected.indices.filter { $0 != safeSel } + [safeSel]
                for idx in order {
                    let pts = projected[idx]
                    guard pts.count >= 2 else { continue }
                    let anchor = bestSeparatedPoint(for: idx, in: projected)
                    let isSel = idx == safeSel
                    let r: CGFloat = isSel ? 9.5 : 8.0
                    let circle = Path(ellipseIn: CGRect(x: anchor.x - r, y: anchor.y - r, width: r * 2, height: r * 2))
                    ctx.fill(circle, with: .color(isSel ? DS.accent : Color(red: 0.16, green: 0.22, blue: 0.30)))
                    ctx.stroke(circle, with: .color(.white.opacity(isSel ? 0.95 : 0.45)), lineWidth: 1.2)
                    let label = Text("\(idx + 1)")
                        .font(.system(size: isSel ? 10 : 9, weight: .bold, design: .rounded))
                        .foregroundColor(isSel ? .black : .white.opacity(0.85))
                    ctx.draw(label, at: anchor)
                }
            }

            // Draw origin (green) and destination (coral-red) markers
            if let selPts = projected.indices.contains(safeSel) ? projected[safeSel] : projected.first,
               let startPt = selPts.first,
               let endPt = selPts.last {
                let endpoints: [(CGPoint, Color, String)] = [
                    (startPt, Color(red: 0.16, green: 0.78, blue: 0.44), "起"),
                    (endPt, Color(red: 0.94, green: 0.32, blue: 0.28), "终")
                ]
                for (pt, fillCol, glyph) in endpoints {
                    let r: CGFloat = 9.0
                    let c = Path(ellipseIn: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2))
                    ctx.fill(c, with: .color(fillCol))
                    ctx.stroke(c, with: .color(.white), lineWidth: 1.6)
                    ctx.draw(
                        Text(glyph).font(.system(size: 9, weight: .heavy)).foregroundColor(.white),
                        at: pt
                    )
                }
            }

            ctx.stroke(
                Path(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 12),
                with: .color(.white.opacity(0.12)),
                lineWidth: 1.0
            )
        }
    }

    private func bestSeparatedPoint(for routeIdx: Int, in all: [[CGPoint]]) -> CGPoint {
        let pts = all[routeIdx]
        let lo = max(1, pts.count / 5)
        let hi = max(lo, min(pts.count - 2, (pts.count * 4) / 5))
        var bestPt = pts[pts.count / 2]
        var bestMinDistSq: CGFloat = -1.0
        for i in lo...hi {
            let p = pts[i]
            var minDistSq: CGFloat = .greatestFiniteMagnitude
            for (otherIdx, otherPts) in all.enumerated() where otherIdx != routeIdx {
                let step = max(1, otherPts.count / 28)
                var j = 0
                while j < otherPts.count {
                    let q = otherPts[j]
                    let dx = p.x - q.x
                    let dy = p.y - q.y
                    let d2 = dx * dx + dy * dy
                    if d2 < minDistSq { minDistSq = d2 }
                    j += step
                }
            }
            if minDistSq > bestMinDistSq {
                bestMinDistSq = minDistSq
                bestPt = p
            }
        }
        return bestPt
    }
}
#endif
