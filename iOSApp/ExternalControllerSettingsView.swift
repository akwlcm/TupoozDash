// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).
// Modified 2026-12-04 by chang797 for upstream review.

#if os(iOS)
import SwiftUI

#if canImport(NinebotDashCore)
import NinebotDashCore
#endif

/// Dedicated settings sheet for external motor controllers (FarDriver, and future Votol/VESC/Lingbo...).
/// Independent from Ninebot vehicle BLE so both connections stay online simultaneously.
struct ExternalControllerSettingsView: View {
    @ObservedObject var controller: DashboardController
    var embedsInNavigationStack: Bool = true
    var onDone: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    @State private var deviceNameDraft: String = ""
    @State private var lingboPasswordDraft: String = ""
    @State private var yanxinPasswordDraft: String = ""
    @State private var wheelCircText: String = "1.42"
    @State private var polePairsText: String = "20"
    @State private var gearRatioText: String = "1.0"
    @State private var calibrationPercent: Double = 100.0
    @State private var feedbackText: String?
    @State private var feedbackIsError: Bool = false
    @State private var pinFeedbackText: String?
    @State private var pinFeedbackIsError: Bool = false
    @State private var showScannerSheet = false
    @State private var showGuide = false

    private var cfg: ExternalControllerConfig {
        controller.externalControllerConfig
    }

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
            enableAndKindSection
            if cfg.enabled {
                connectionSection
                deviceSelectionSection
                speedCalibrationSection
                guideSection
            }
        }
        .navigationTitle("外接控制器")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("完成") { closeView() }
            }
        }
        .onAppear { syncDraftsFromConfig() }
        .onChange(of: controller.externalControllerConfig) { _ in
            syncDraftsFromConfig()
        }
        .sheet(isPresented: $showScannerSheet) {
            ExternalControllerScannerSheet(scan: controller.controllerDeviceScan,
                                           start: controller.startExternalControllerScan,
                                           stop: controller.stopExternalControllerScan) { device in
                controller.selectExternalControllerDevice(device)
                deviceNameDraft = device.nameSource == .placeholder ? "" : device.name
                feedbackText = "已选择控制器：\(device.name)"
                feedbackIsError = false
                showScannerSheet = false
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

    private var enableAndKindSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { cfg.enabled },
                set: { enabled in
                    var next = cfg
                    next.enabled = enabled
                    controller.updateExternalControllerConfig(next)
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("启用外接控制器连接")
                    Text("与九号车辆蓝牙完全独立，可同时连接互不冲突")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            if cfg.enabled {
                Picker("控制器品牌", selection: Binding(
                    get: { cfg.kind },
                    set: { kind in
                        var next = cfg
                        next.kind = kind
                        controller.updateExternalControllerConfig(next)
                    }
                )) {
                    ForEach(ExternalControllerKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                Text(cfg.kind.subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if cfg.kind.isAPTVariant {
                    Text("F300、F750 等销售型号可能只显示 APT。协议不明时请选择「APT 自动识别」，也可手动指定已知协议。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if cfg.kind == .ausi {
                    Text("部分早期或安沛代工的 AUSI 型号使用 APT 协议；若连接后无车速，可切换至「APT（AUSI 版）」尝试。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if cfg.kind == .lingbo {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("连接密码（可选）")
                            Text("6 位数字，无密码车型留空即可")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        SecureField("留空跳过", text: $lingboPasswordDraft)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numberPad)
                            .autocorrectionDisabled()
                            .textContentType(.oneTimeCode)
                            .frame(width: 96)
                            .font(.body.monospacedDigit())
                            .onChange(of: lingboPasswordDraft) { newVal in
                                if newVal.count > 16 {
                                    lingboPasswordDraft = String(newVal.prefix(16))
                                }
                            }
                    }
                    HStack {
                        Button("保存密码") {
                            let trimmed = lingboPasswordDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            let isExactSixDigits = trimmed.count == 6 && trimmed.allSatisfy { $0 >= "0" && $0 <= "9" }
                            guard trimmed.isEmpty || isExactSixDigits else {
                                pinFeedbackText = "密码必须为精确 6 位数字（当前输入 \(trimmed.count) 位），或留空表示无密码"
                                pinFeedbackIsError = true
                                return
                            }
                            var next = cfg
                            next.lingboBondPassword = trimmed
                            controller.updateExternalControllerConfig(next)
                            pinFeedbackText = trimmed.isEmpty ? "已清除凌博连接密码" : "已保存凌博连接密码"
                            pinFeedbackIsError = false
                        }
                        .buttonStyle(.bordered)
                        .tint(DS.accentText)

                        if !cfg.lingboBondPassword.isEmpty {
                            Spacer()
                            Text("已设置 6 位密码")
                                .font(.caption)
                                .foregroundStyle(DS.green)
                        }
                    }
                    if let pinFb = pinFeedbackText {
                        Text(pinFb)
                            .font(.caption)
                            .foregroundStyle(pinFeedbackIsError ? DS.red : DS.green)
                    }
                } else if cfg.kind == .yanxin {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("连接密码（可选）")
                            Text("4 位字母/数字/符号，无密码车型留空即可")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        SecureField("留空跳过", text: $yanxinPasswordDraft)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.asciiCapable)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .textContentType(.oneTimeCode)
                            .frame(width: 96)
                            .font(.body.monospaced())
                            .onChange(of: yanxinPasswordDraft) { newVal in
                                if newVal.count > 16 {
                                    yanxinPasswordDraft = String(newVal.prefix(16))
                                }
                            }
                    }
                    HStack {
                        Button("保存密码") {
                            let trimmed = yanxinPasswordDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            let sanitized = YanxinBLEConstants.sanitizePassword(trimmed)
                            guard trimmed.isEmpty || sanitized.count == 4 else {
                                pinFeedbackText = "密码必须为精确 4 位可见 ASCII 字符（当前输入 \(trimmed.count) 位），或留空表示无密码"
                                pinFeedbackIsError = true
                                return
                            }
                            var next = cfg
                            next.yanxinPassword = sanitized
                            controller.updateExternalControllerConfig(next)
                            pinFeedbackText = sanitized.isEmpty ? "已清除雁鑫连接密码" : "已保存雁鑫连接密码"
                            pinFeedbackIsError = false
                        }
                        .buttonStyle(.bordered)
                        .tint(DS.accentText)

                        if !cfg.yanxinPassword.isEmpty {
                            Spacer()
                            Text("已设置 4 位密码")
                                .font(.caption)
                                .foregroundStyle(DS.green)
                        }
                    }
                    if let pinFb = pinFeedbackText {
                        Text(pinFb)
                            .font(.caption)
                            .foregroundStyle(pinFeedbackIsError ? DS.red : DS.green)
                    }
                }
            }
        } header: {
            Text("基础开关")
        } footer: {
            if !cfg.enabled {
                Text("适用于加装或改装第三方控制器（如远驱、凌博、速牛、SPD、AUSI、APT、雁鑫 等）的车辆；关闭后不会扫描或占用蓝牙资源。")
            }
        }
    }

    private var connectionSection: some View {
        Section {
            HStack {
                Circle()
                    .fill(statusColor)
                    .frame(width: 10, height: 10)
                Text(controller.controllerState.statusText)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button(controller.isControllerActive ? "断开" : "连接控制器") {
                    controller.toggleExternalControllerConnection()
                }
                .buttonStyle(.borderedProminent)
                .tint(controller.isControllerActive ? DS.red : DS.accent)
                .foregroundStyle(DS.onAccent)
                .disabled(!cfg.isDeviceConfigured && !controller.isControllerActive)
            }

            LabeledContent("仪表当前车速来源", value: speedSourceName)

            if controller.controllerState.isConnected {
                let t = controller.controllerTelemetry
                let pwr = TelemetrySnapshot.formatPower(t.powerWatts)
                let volt = t.packVoltageVolts.map { String(format: "%.1fV", $0) } ?? "--"
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let speed = t.freshSpeedKmh(at: ProcessInfo.processInfo.systemUptime, now: context.date)
                    let spd = speed.map { String(format: "%.1f km/h", $0) } ?? "等待车速"
                    VStack(alignment: .leading) {
                        Text("控制器 \(spd) | 功率 \(pwr) | 电压 \(volt)")
                        if cfg.kind == .aptAuto, speed != nil, let label = t.detectedProtocolLabel {
                            Text("实时协议 \(label)")
                        }
                    }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(DS.accentText)
            }

            Toggle(isOn: Binding(
                get: { cfg.useControllerSpeed },
                set: { v in
                    var next = cfg
                    next.useControllerSpeed = v
                    controller.updateExternalControllerConfig(next)
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("使用控制器实时车速")
                    Text("关闭后车速改用九号蓝牙或手机测速，仍保留实时功率与电压")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            if cfg.useControllerSpeed {
                Toggle(isOn: Binding(
                    get: { cfg.imuLeadCompensationEnabled },
                    set: { v in
                        var next = cfg
                        next.imuLeadCompensationEnabled = v
                        controller.updateExternalControllerConfig(next)
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("加速防延迟补偿")
                        Text("默认关闭。仅在感觉起步或刹车明显滞后时开启，正常情况下开启可能导致急加速表显偏高")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Toggle("开始投屏时自动连接控制器", isOn: Binding(
                get: { cfg.autoConnectOnStream },
                set: { v in
                    var next = cfg
                    next.autoConnectOnStream = v
                    controller.updateExternalControllerConfig(next)
                }
            ))
        } header: {
            Text("连接状态（仅读取数据，绝不改参数）")
        }
    }

    private var deviceSelectionSection: some View {
        Section {
            HStack {
                Text("控制器名称")
                Spacer()
                TextField("扫描自动填入或输入名称", text: $deviceNameDraft)
                    .multilineTextAlignment(.trailing)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
            }

            Button {
                showScannerSheet = true
            } label: {
                Label("扫描附近控制器并选择", systemImage: "dot.radiowaves.left.and.right")
            }

            HStack {
                Button("保存设备名") {
                    let trimmed = deviceNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else {
                        feedbackText = "请输入控制器蓝牙名称，或点击上方扫描选择"
                        feedbackIsError = true
                        return
                    }
                    if BLEDiscoveredDevice(id: "", name: trimmed, rssi: 0, advertisesNUS: false).looksLikeNinebotSN {
                        feedbackText = "不可将九号车辆主蓝牙 SN 作为外接控制器设备"
                        feedbackIsError = true
                        return
                    }
                    var next = cfg
                    if next.deviceNameHint.caseInsensitiveCompare(trimmed) != .orderedSame {
                        next.preferredDeviceID = nil
                        next.lingboBondPassword = ""
                        next.yanxinPassword = ""
                        next.lastAutoSyncedSummary = nil
                        lingboPasswordDraft = ""
                        yanxinPasswordDraft = ""
                    }
                    next.deviceNameHint = trimmed
                    controller.updateExternalControllerConfig(next)
                    feedbackText = "已保存控制器名称：\(trimmed)"
                    feedbackIsError = false
                }
                .buttonStyle(.borderedProminent)
                .tint(DS.accent)
                .foregroundStyle(DS.onAccent)

                Spacer()

                if cfg.isDeviceConfigured {
                    Button("清除设备", role: .destructive) {
                        controller.disconnectExternalController()
                        var next = cfg
                        next.deviceNameHint = ""
                        next.preferredDeviceID = nil
                        next.lingboBondPassword = ""
                        next.yanxinPassword = ""
                        next.lastAutoSyncedSummary = nil
                        controller.updateExternalControllerConfig(next)
                        deviceNameDraft = ""
                        lingboPasswordDraft = ""
                        yanxinPasswordDraft = ""
                        pinFeedbackText = nil
                        feedbackText = "已清除已保存的控制器设备"
                        feedbackIsError = false
                    }
                }
            }
        } header: {
            Text("目标控制器设备")
        } footer: {
            Text("部分控制器每次重新通电都会更换地址，按名称保存即可在通电后自动识别重连。")
        }
    }

    private var speedCalibrationSection: some View {
        Section {
            if cfg.kind.supportsAutoReadParams {
                Toggle(isOn: Binding(
                    get: { cfg.autoSyncParamsOnConnect },
                    set: { v in
                        var next = cfg
                        next.autoSyncParamsOnConnect = v
                        controller.updateExternalControllerConfig(next)
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("连上后自动读取并写入参数")
                        Text("自动从控制器读取轮胎周长、传动比等规格并保存，手动微调后不会被覆盖")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                if let summary = cfg.lastAutoSyncedSummary, !summary.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(DS.green)
                        Text("已自动读取：\(summary)")
                            .font(.caption)
                            .foregroundStyle(DS.green)
                    }
                }

                if controller.controllerState.isConnected {
                    Button {
                        controller.requestReSyncControllerParams()
                        feedbackText = "已重新从控制器读取并写入最新参数"
                        feedbackIsError = false
                    } label: {
                        Label("重新读取控制器参数并覆盖", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("常用轮径快捷选择")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    ForEach(ExternalControllerWheelPreset.allCases) { preset in
                        let selected = ExternalControllerWheelPreset.matching(circumferenceMeters: cfg.wheelCircumferenceMeters) == preset
                        Button(preset.displayName) {
                            var next = cfg
                            next.wheelCircumferenceMeters = preset.circumferenceMeters
                            next.manualOverrideWheelCircumference = true
                            controller.updateExternalControllerConfig(next)
                            wheelCircText = String(format: "%.2f", preset.circumferenceMeters)
                            feedbackText = "已设为 \(preset.displayName)（周长 \(String(format: "%.2f", preset.circumferenceMeters)) 米）"
                            feedbackIsError = false
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                        .tint(selected ? DS.accentText : .secondary)
                    }
                }
            }

            HStack {
                Text("轮胎周长（米）")
                Spacer()
                TextField("1.42", text: $wheelCircText)
                    .multilineTextAlignment(.trailing)
                    .keyboardType(.decimalPad)
                    .frame(width: 80)
                    .font(.body.monospacedDigit())
            }

            if cfg.kind.usesPolePairsForSpeed {
                HStack {
                    Text("电机极对数")
                    Spacer()
                    TextField("20", text: $polePairsText)
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.numberPad)
                        .frame(width: 80)
                        .font(.body.monospacedDigit())
                }
            } else {
                Text("当前控制器直接输出电机转速，车速按轮胎周长、传动比与微调比例换算，无需设置极对数。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("传动比")
                    Text("直驱轮毂电机保持 1.0，中置电机按实际减速比填写")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                TextField("1.0", text: $gearRatioText)
                    .multilineTextAlignment(.trailing)
                    .keyboardType(.decimalPad)
                    .frame(width: 72)
                    .font(.body.monospacedDigit())
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("车速微调比例")
                    Spacer()
                    Text("\(Int(calibrationPercent.rounded()))%")
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .foregroundStyle(DS.accentText)
                }
                Slider(value: $calibrationPercent, in: 70...130, step: 1) { editing in
                    if !editing {
                        var next = cfg
                        next.speedCalibrationFactor = calibrationPercent / 100.0
                        controller.updateExternalControllerConfig(next)
                    }
                }
            }

            if let fb = feedbackText {
                Text(fb)
                    .font(.caption)
                    .foregroundStyle(feedbackIsError ? DS.red : DS.green)
            }

            Button("保存车速换算参数") {
                applyManualSpeedParams()
            }
            .buttonStyle(.borderedProminent)
            .tint(DS.accent)
            .foregroundStyle(DS.onAccent)
        } header: {
            Text("参数自动同步与车速校准")
        } footer: {
            Text("首次骑行若车速与手机测速有偏差，可按比例微调一次即可精准对齐。")
        }
    }

    private var guideSection: some View {
        Section {
            DisclosureGroup("外接控制器使用说明与安全提示", isExpanded: $showGuide) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("1. 支持与九号蓝牙同时在线：九号蓝牙负责仪表自动开屏与车辆状态，外接控制器负责同步实时车速、实时功率与电池电压。")
                        .font(.caption)
                    Text("2. 严格只读安全保障：本应用仅读取控制器发出的实时运行数据与基础规格，绝不修改任何限流、弱磁或保护参数。")
                        .font(.caption)
                    Text("3. 防抢连提醒：多数控制器同一时间仅允许一台手机连接，骑行使用前请彻底关闭官方控制器 App 后台。")
                        .font(.caption)
                    Text("4. 电量显示说明：若控制器未接电池电量信息，会自动联动「电量与电压」里的实时电压模拟或小哈锂电显示电量。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text("帮助与安全提示")
        }
    }

    private var speedSourceName: String {
        switch controller.activeTelemetrySource {
        case .externalController: return "外接控制器"
        case .vehicleBLE: return "九号车辆蓝牙"
        case .gpsIMU: return "手机 GPS / IMU"
        case .demo: return "模拟骑行"
        }
    }

    private var statusColor: Color {
        switch controller.controllerState {
        case .connected: return DS.green
        case .scanning, .connecting, .reconnecting: return DS.amber
        case .error: return DS.red
        case .disconnected: return .gray
        }
    }

    private func syncDraftsFromConfig() {
        deviceNameDraft = cfg.deviceNameHint
        lingboPasswordDraft = cfg.lingboBondPassword
        yanxinPasswordDraft = cfg.yanxinPassword
        wheelCircText = String(format: "%.2f", cfg.wheelCircumferenceMeters)
        polePairsText = "\(cfg.motorPolePairs)"
        gearRatioText = String(format: "%.2f", cfg.gearRatio)
        calibrationPercent = (cfg.speedCalibrationFactor * 100.0).rounded()
    }

    private func applyManualSpeedParams() {
        guard let circ = Double(wheelCircText.trimmingCharacters(in: .whitespaces)),
              circ >= 0.50 && circ <= 3.00 else {
            feedbackText = "请输入 0.50 ~ 3.00 米之间的有效轮胎周长"
            feedbackIsError = true
            return
        }
        let poles: Int
        if cfg.kind.usesPolePairsForSpeed {
            guard let parsed = Int(polePairsText.trimmingCharacters(in: .whitespaces)),
                  parsed >= 1 && parsed <= 64 else {
                feedbackText = "请输入 1 ~ 64 之间的有效电机极对数"
                feedbackIsError = true
                return
            }
            poles = parsed
        } else {
            poles = cfg.motorPolePairs
        }
        guard let ratio = Double(gearRatioText.trimmingCharacters(in: .whitespaces)),
              ratio >= 0.2 && ratio <= 20.0 else {
            feedbackText = "请输入 0.2 ~ 20.0 之间的有效传动比"
            feedbackIsError = true
            return
        }
        var next = cfg
        if abs(next.wheelCircumferenceMeters - circ) >= 0.005 {
            next.manualOverrideWheelCircumference = true
        }
        if next.motorPolePairs != poles {
            next.manualOverridePolePairs = true
        }
        if abs(next.gearRatio - ratio) >= 0.01 {
            next.manualOverrideGearRatio = true
        }
        next.wheelCircumferenceMeters = circ
        next.motorPolePairs = poles
        next.gearRatio = ratio
        next.speedCalibrationFactor = calibrationPercent / 100.0
        controller.updateExternalControllerConfig(next)
        feedbackText = "车速换算参数已保存并生效"
        feedbackIsError = false
    }
}

private struct ExternalControllerScannerSheet: View {
    @ObservedObject var scan: AccessoryDeviceScan
    let start: () -> Void
    let stop: () -> Void
    let onSelect: (BLEDiscoveredDevice) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showAllDevices = false

    private var visibleDevices: [BLEDiscoveredDevice] {
        showAllDevices ? scan.snapshot.devices : scan.snapshot.matchingDevices
    }

    var body: some View {
        NavigationStack {
            List {
                Toggle("显示未识别的设备", isOn: $showAllDevices)
                if visibleDevices.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(scan.snapshot.devices.isEmpty ? "正在扫描附近控制器…（请确保车辆已通电，并关闭官方控制器 App）" : "尚未识别到控制器，可打开「显示未识别的设备」查看。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 12)
                } else {
                    ForEach(visibleDevices) { device in
                        let badgeText = ExternalControllerRegistry.scannerBadgeText(for: device)
                        Button {
                            onSelect(device)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(device.name)
                                            .font(.subheadline.weight(.bold).monospaced())
                                            .foregroundStyle(.primary)
                                        if let badgeText {
                                            Text(badgeText)
                                                .font(.caption2.weight(.bold))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(DS.accent.opacity(0.12))
                                                .foregroundStyle(DS.accentText)
                                                .clipShape(Capsule())
                                        }
                                    }
                                }
                                Spacer()
                                if device.rssi == 0 {
                                    Text("系统已连")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(DS.accentText)
                                } else {
                                    Text(device.rssi == 127 ? "—" : (device.rssi >= -65 ? "信号强" : (device.rssi >= -80 ? "信号中" : "信号弱")))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("扫描附近控制器")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
            .onAppear(perform: start)
            .onDisappear(perform: stop)
        }
    }
}
#endif
