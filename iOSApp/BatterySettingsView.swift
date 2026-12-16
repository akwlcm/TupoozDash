// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).
// Modified 2026-12-04 by chang797 for upstream review.

#if os(iOS)
import SwiftUI

#if canImport(NinebotDashCore)
import NinebotDashCore
#endif

/// Dedicated battery source & voltage-simulation configuration sheet:
/// - Live resolved battery status (no phone-battery fallback when disconnected)
/// - Bluetooth Smart BMS & metering module (JK / JBD / ANT / Daly / TianPower / Yanyang / Lanbao / LuXing, strictly read-only)
/// - Xiaoha lithium battery periodic BLE broadcast scanner (`HBB...SOCxxx`) + optional binding
/// - Voltage-based SOC simulation for vehicles without a metering module (auto 48V/72V + Ah input)
struct BatterySettingsView: View {
    @ObservedObject var controller: DashboardController
    var embedsInNavigationStack: Bool = true
    var onDone: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    @State private var capacityDraft: String = ""
    @State private var lanbaoMatchCodeDraft: String = ""
    @State private var showBMSScanner = false
    @State private var showXiaohaScanner = false

    private let capacityPresets: [Double] = [20, 24, 32, 45, 50, 60, 100]

    private var bmsCfg: BMSConfig {
        controller.bmsConfig
    }

    private var shouldShowLanbaoMatchCode: Bool {
        bmsCfg.kind == .lanbao
            || controller.bmsTelemetry.detectedKind == .lanbao
            || LanbaoBMSDriver.looksLikeLanbaoDeviceName(bmsCfg.deviceNameHint)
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
            liveStatusSection
            smartBMSSection
            xiaohaSection
            voltageSimulationSection
        }
        .navigationTitle("电量源与 BMS / 计量模块")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("完成") {
                    commitPendingDrafts()
                    closeView()
                }
            }
        }
        .onAppear {
            capacityDraft = formatCapacity(controller.batterySettings.batteryCapacityAh)
            lanbaoMatchCodeDraft = controller.bmsConfig.lanbaoMatchCode
        }
        .onDisappear {
            commitPendingDrafts()
        }
        .sheet(isPresented: $showBMSScanner) {
            BMSScannerSheet(scan: controller.bmsDeviceScan,
                            start: controller.startBMSScan, stop: controller.stopBMSScan) { device in
                controller.selectBMSDevice(device)
                showBMSScanner = false
            }
        }
        .sheet(isPresented: $showXiaohaScanner) {
            XiaohaScannerSheet(controller: controller) { reading in
                controller.bindXiaohaBattery(reading)
                showXiaohaScanner = false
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

    private func commitPendingDrafts() {
        commitCapacityDraftIfValid()
        commitLanbaoMatchCodeIfChanged()
    }

    private var liveStatusSection: some View {
        Section {
            let bat = controller.resolvedBattery
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(bat.summaryText)
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(bat.hasAnyData ? DS.accentText : .secondary)
                        if bat.isEstimated {
                            Text("估算")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(DS.amber.opacity(0.18))
                                .foregroundStyle(DS.amber)
                                .clipShape(Capsule())
                        }
                    }
                    if bat.sourceKind == .smartBMS {
                        let proto = bat.bmsProtocolLabel ?? bmsCfg.kind.displayName
                        if bat.isEstimated {
                            Text("已改用 App 能量积分估算电量（\(proto)，保留 BMS 电压/电流/单体）")
                                .font(.caption)
                                .foregroundStyle(DS.amber)
                        } else {
                            Text("蓝牙 BMS / 计量模块直连真电量（\(proto)）")
                                .font(.caption)
                                .foregroundStyle(DS.green)
                        }
                    } else if controller.bleTelemetry.activeVoltageSourceDesc != nil {
                        Text("已读取车机实时电压")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if controller.bleState.isConnected {
                        Text("车机已连接，正在等待电压数据…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if bmsCfg.enabled {
                        Text("蓝牙 BMS / 计量模块状态：\(controller.bmsState.statusText)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if controller.batterySettings.xiaohaEnabled {
                        Text("未连车机蓝牙，正按每 \(Int(controller.batterySettings.xiaohaScanIntervalSec)) 秒扫描小哈电量")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("未连接车机蓝牙且未开启独立电量源，仪表将显示无电量（--）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }

            if let xh = controller.latestXiaohaReading {
                HStack {
                    Label("最近小哈电量", systemImage: "bolt.batteryblock")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(xh.percent)%")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(DS.green)
                }
            }
        } header: {
            Text("当前生效电量")
        }
    }

    private var bmsStatusColor: Color {
        switch controller.bmsState {
        case .connected: return DS.green
        case .scanning, .connecting, .reconnecting: return DS.amber
        case .error: return DS.red
        case .disconnected: return .gray
        }
    }

    private var smartBMSSection: some View {
        Section {
            Toggle(
                "启用蓝牙 BMS / 计量模块直连",
                isOn: Binding(
                    get: { bmsCfg.enabled },
                    set: { enabled in
                        var next = bmsCfg
                        next.enabled = enabled
                        controller.updateBMSConfig(next)
                    }
                )
            )

            if bmsCfg.enabled {
                Picker(
                    "BMS / 计量模块协议",
                    selection: Binding(
                        get: { bmsCfg.kind },
                        set: { kind in
                            var next = bmsCfg
                            next.kind = kind
                            controller.updateBMSConfig(next)
                        }
                    )
                ) {
                    ForEach(BMSKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                Text(bmsCfg.kind.subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if shouldShowLanbaoMatchCode {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("蓝宝匹配码")
                            Spacer()
                            TextField("默认 666666", text: $lanbaoMatchCodeDraft)
                                .multilineTextAlignment(.trailing)
                                .textInputAutocapitalization(.characters)
                                .autocorrectionDisabled()
                                .frame(width: 132)
                                .font(.body.monospaced())
                            Button("应用") {
                                commitLanbaoMatchCodeIfChanged()
                            }
                            .buttonStyle(.bordered)
                            .tint(DS.accentText)
                            .font(.caption.weight(.bold))
                            .disabled(!LanbaoBMSDriver.isValidMatchCodeInput(lanbaoMatchCodeDraft))
                        }
                        Text("留空或填 666666 使用出厂默认匹配码；改过匹配码可输入 6 位数字或 12 位十六进制。")
                            .font(.caption2)
                            .foregroundStyle(
                                LanbaoBMSDriver.isValidMatchCodeInput(lanbaoMatchCodeDraft)
                                    ? Color.secondary
                                    : DS.red
                            )
                    }
                }

                HStack(spacing: 10) {
                    Circle()
                        .fill(bmsStatusColor)
                        .frame(width: 10, height: 10)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(controller.bmsState.statusText)
                            .font(.subheadline.weight(.semibold))
                        if !bmsCfg.deviceNameHint.isEmpty {
                            Text("目标设备：\(bmsCfg.deviceNameHint)")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        } else if let id = bmsCfg.preferredDeviceID, !id.isEmpty {
                            Text("目标设备：\(id.prefix(8))…")
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button(controller.isBMSActive ? "断开" : "连接") {
                        controller.toggleBMSConnection()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(controller.isBMSActive ? DS.red : DS.accent)
                    .foregroundStyle(DS.onAccent)
                    .disabled(!bmsCfg.isDeviceConfigured && !controller.isBMSActive)
                }

                HStack(spacing: 10) {
                    Button {
                        showBMSScanner = true
                    } label: {
                        Label(
                            bmsCfg.isDeviceConfigured ? "重新扫描 BMS / 计量模块" : "扫描并选择 BMS / 计量模块",
                            systemImage: "dot.radiowaves.left.and.right"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DS.accent)
                    .foregroundStyle(DS.onAccent)

                    Spacer()

                    if bmsCfg.isDeviceConfigured {
                        Button("清除设备", role: .destructive) {
                            var next = bmsCfg
                            next.deviceNameHint = ""
                            next.preferredDeviceID = nil
                            controller.disconnectBMS()
                            controller.updateBMSConfig(next)
                        }
                        .font(.caption.weight(.semibold))
                    }
                }

                Picker(
                    "轮询周期",
                    selection: Binding(
                        get: { Int(bmsCfg.pollIntervalSec.rounded()) },
                        set: { sec in
                            var next = bmsCfg
                            next.pollIntervalSec = Double(sec)
                            controller.updateBMSConfig(next)
                        }
                    )
                ) {
                    Text("2 秒").tag(2)
                    Text("3 秒（推荐）").tag(3)
                    Text("5 秒").tag(5)
                    Text("10 秒（省电）").tag(10)
                }

                Toggle(
                    "投屏时自动连接 BMS / 计量模块",
                    isOn: Binding(
                        get: { bmsCfg.autoConnectOnStream },
                        set: { v in
                            var next = bmsCfg
                            next.autoConnectOnStream = v
                            controller.updateBMSConfig(next)
                        }
                    )
                )

                Toggle(
                    "无车机/控制器时用 BMS / 计量电流算功率",
                    isOn: Binding(
                        get: { bmsCfg.usePowerFallbackWhenNoVehicleOrController },
                        set: { v in
                            var next = bmsCfg
                            next.usePowerFallbackWhenNoVehicleOrController = v
                            controller.updateBMSConfig(next)
                        }
                    )
                )

                Toggle(
                    "反转电流 / 功率方向",
                    isOn: Binding(
                        get: { bmsCfg.invertCurrentDirection },
                        set: { v in
                            var next = bmsCfg
                            next.invertCurrentDirection = v
                            controller.updateBMSConfig(next)
                        }
                    )
                )

                VStack(alignment: .leading, spacing: 4) {
                    Toggle(
                        "用 App 能量积分估算电量",
                        isOn: Binding(
                            get: { controller.batterySettings.preferIntegratedSOC },
                            set: { v in
                                var next = controller.batterySettings
                                next.preferIntegratedSOC = v
                                controller.updateBatterySettings(next)
                            }
                        )
                    )
                    Text("仅适合 BMS 电量靠电压查表易跳变时开启（如铁锂平台区）；保留 BMS 电压、电流、单体压差与温度，按下方电池平台/类型/容量积分估算。库仑计型 BMS（极空、蚂蚁等）请保持关闭。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if controller.batterySettings.preferIntegratedSOC {
                        let cfg = controller.batterySettings
                        Text("当前估算参数：\(cfg.voltagePlatform.displayName) · \(cfg.batteryChemistry.displayName) · \(formatCapacity(cfg.batteryCapacityAh))Ah（可在下方调整）")
                            .font(.caption2)
                            .foregroundStyle(DS.amber)
                    }
                }

                if controller.bmsState.isConnected && controller.bmsTelemetry.hasValidBatteryData {
                    bmsLiveDetailRows
                }
            }
        } header: {
            Text("蓝牙 BMS / 计量模块（独立通道 · 仅只读）")
        } footer: {
            Text("支持极空 (JK)、嘉佰达/小象 (JBD)、蚂蚁 (ANT 新旧双代)、达锂/百衡 (Daly 三代)、天邦达、彦阳 (YYBMS) 保护板及蓝宝 (Lanbao FA50) / 陆行 (LuXing EM02) 计量模块；与九号车机及远驱控制器蓝牙完全独立可同时在线，锁屏后台可持续刷新真实电量。全程仅发送只读状态查询帧，绝不修改保护板或计量模块参数。")
        }
    }

    @ViewBuilder
    private var bmsLiveDetailRows: some View {
        let t = controller.bmsTelemetry
        let detailText = Self.formatBMSDetailSummary(t)
        let thermalText = Self.formatBMSThermalSummary(t)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("已识别协议")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(t.detectedProtocolLabel ?? bmsCfg.kind.displayName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DS.accentText)
            }
            HStack {
                let soc = t.socPercent.map { "\($0)%" } ?? "--"
                let socLabel = (controller.batterySettings.preferIntegratedSOC && controller.resolvedBattery.isEstimated) ? "BMS原始" : "电量"
                let volt = t.packVoltageVolts.map { String(format: "%.2fV", $0) } ?? "--"
                let cur = t.currentAmps.map { String(format: "%+.1fA", $0) } ?? "--"
                let pwr = TelemetrySnapshot.formatPower(t.dischargePowerWatts)
                Text("\(socLabel) \(soc) | 总压 \(volt) | 电流 \(cur) | 功率 \(pwr)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(DS.green)
            }
            if !detailText.isEmpty {
                Text(detailText)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if !thermalText.isEmpty {
                Text(thermalText)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(t.faultSummary == nil ? Color.secondary : DS.amber)
            }
        }
        .padding(.vertical, 2)
    }

    private static func formatBMSDetailSummary(_ t: BMSTelemetry) -> String {
        var parts: [String] = []
        if let n = t.cellCount { parts.append("\(n)串") }
        if let lo = t.minCellVolts, let hi = t.maxCellVolts {
            parts.append(String(format: "单体 %.3f~%.3fV", lo, hi))
        }
        if let d = t.deltaCellMillivolts { parts.append("压差 \(d)mV") }
        if let rem = t.remainingCapacityAh {
            if let des = t.designCapacityAh, des > 0 {
                parts.append(String(format: "余量 %.1f/%.0fAh", rem, des))
            } else {
                parts.append(String(format: "余量 %.1fAh", rem))
            }
        }
        if let cyc = t.cycleCount, cyc > 0 { parts.append("循环 \(cyc)次") }
        return parts.joined(separator: " · ")
    }

    private static func formatBMSThermalSummary(_ t: BMSTelemetry) -> String {
        guard !t.temperaturesC.isEmpty || t.mosfetTempC != nil || t.faultSummary != nil else { return "" }
        var extra: [String] = []
        if let maxT = t.temperaturesC.max() {
            let label = (t.detectedKind == .lanbao || t.detectedKind == .luxing) ? "温度" : "电芯"
            extra.append(String(format: "%@ %.1f°C", label, maxT))
        }
        if let mos = t.mosfetTempC {
            extra.append(String(format: "MOS %.1f°C", mos))
        }
        if let fault = t.faultSummary {
            extra.append("告警：\(fault)")
        } else if t.detectedKind != .lanbao && t.detectedKind != .luxing {
            extra.append("保护状态正常")
        }
        return extra.joined(separator: " · ")
    }

    private var xiaohaSection: some View {
        Section {
            Toggle(
                "启用小哈锂电定时蓝牙扫描",
                isOn: Binding(
                    get: { controller.batterySettings.xiaohaEnabled },
                    set: { enabled in
                        var next = controller.batterySettings
                        next.xiaohaEnabled = enabled
                        controller.updateBatterySettings(next)
                    }
                )
            )

            if controller.batterySettings.xiaohaEnabled {
                Picker(
                    "扫描周期",
                    selection: Binding(
                        get: { Int(controller.batterySettings.xiaohaScanIntervalSec.rounded()) },
                        set: { sec in
                            var next = controller.batterySettings
                            next.xiaohaScanIntervalSec = Double(sec)
                            controller.updateBatterySettings(next)
                        }
                    )
                ) {
                    Text("15 秒").tag(15)
                    Text("20 秒（推荐）").tag(20)
                    Text("30 秒").tag(30)
                    Text("60 秒（省电）").tag(60)
                }

                if let bound = controller.batterySettings.xiaohaBoundPrefix {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("已绑定小哈电池")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(bound)
                                .font(.subheadline.weight(.semibold).monospaced())
                                .foregroundStyle(DS.accentText)
                        }
                        Spacer()
                        Button("解除绑定", role: .destructive) {
                            controller.unbindXiaohaBattery()
                        }
                        .font(.caption.weight(.semibold))
                    }
                } else {
                    Text("未绑定特定电池（当前自动匹配信号最强的小哈电池）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 10) {
                    Button {
                        showXiaohaScanner = true
                    } label: {
                        Label("扫描并绑定小哈", systemImage: "dot.radiowaves.left.and.right")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DS.accent)
                    .foregroundStyle(DS.onAccent)

                    Spacer()

                    Button("立即扫一次") {
                        controller.triggerXiaohaScanNow()
                    }
                    .buttonStyle(.bordered)
                }
            }
        } header: {
            Text("小哈锂电（独立于车机蓝牙）")
        } footer: {
            Text("自动识别附近小哈锂电的实时电量信号，无论是否连接九号车机蓝牙均可读取；若同时连接车机蓝牙，将同时展示小哈真实电量与车机实时电压。建议绑定自己的电池以防等红灯时受邻车干扰。")
        }
    }

    private var voltageSimulationSection: some View {
        Section {
            Picker(
                "电池电压平台",
                selection: Binding(
                    get: { controller.batterySettings.voltagePlatform },
                    set: { platform in
                        var next = controller.batterySettings
                        next.voltagePlatform = platform
                        controller.updateBatterySettings(next, resetEstimator: true)
                    }
                )
            ) {
                ForEach(BatteryVoltagePlatform.allCases) { p in
                    Text(p.displayName).tag(p)
                }
            }

            Picker(
                "电池类型曲线",
                selection: Binding(
                    get: { controller.batterySettings.batteryChemistry },
                    set: { chem in
                        var next = controller.batterySettings
                        next.batteryChemistry = chem
                        controller.updateBatterySettings(next, resetEstimator: true)
                    }
                )
            ) {
                ForEach(BatteryChemistry.allCases) { c in
                    Text(c.displayName).tag(c)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("电池容量 (Ah / 安时)")
                    Spacer()
                    TextField("32", text: $capacityDraft)
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.decimalPad)
                        .frame(width: 76)
                        .font(.body.monospacedDigit())
                    Text("Ah")
                        .foregroundStyle(.secondary)
                    Button("应用") {
                        commitCapacityDraftIfValid()
                    }
                    .buttonStyle(.bordered)
                    .tint(DS.accentText)
                    .font(.caption.weight(.bold))
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(capacityPresets, id: \.self) { ah in
                            let selected = abs(controller.batterySettings.batteryCapacityAh - ah) < 0.5
                            Button("\(Int(ah))Ah") {
                                capacityDraft = "\(Int(ah))"
                                applyCapacity(ah)
                            }
                            .font(.caption.weight(selected ? .bold : .medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(selected ? DS.accent.opacity(0.12) : DS.surfaceHigh)
                            .foregroundStyle(selected ? DS.accentText : .primary)
                            .clipShape(Capsule())
                        }
                    }
                }
            }

            Toggle(
                "始终优先使用电压模拟电量",
                isOn: Binding(
                    get: { controller.batterySettings.forceVoltageSimulation },
                    set: { force in
                        var next = controller.batterySettings
                        next.forceVoltageSimulation = force
                        controller.updateBatterySettings(next)
                    }
                )
            )
        } header: {
            Text("无原厂电量显示：实时电压估算电量")
        } footer: {
            Text("连接车机蓝牙后，若车辆无原厂电量显示（始终为 0%），会自动读取电池实时电压并在仪表显示；同时支持自动识别 48V / 60V / 72V 平台（亦可手动指定），结合电池容量智能估算平滑电量。若在上方 BMS 中开启「用 App 能量积分估算电量」，也会使用这里的平台、类型与容量参数。")
        }
    }

    private func commitLanbaoMatchCodeIfChanged() {
        let cleaned = lanbaoMatchCodeDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard LanbaoBMSDriver.isValidMatchCodeInput(cleaned) else {
            lanbaoMatchCodeDraft = controller.bmsConfig.lanbaoMatchCode
            return
        }
        let stored = (cleaned == "666666") ? "" : cleaned
        lanbaoMatchCodeDraft = stored
        guard stored != controller.bmsConfig.lanbaoMatchCode else { return }
        var next = controller.bmsConfig
        next.lanbaoMatchCode = stored
        controller.updateBMSConfig(next)
    }

    private func commitCapacityDraftIfValid() {
        let cleaned = capacityDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if let val = Double(cleaned), val >= 5.0, val <= 300.0 {
            let clamped = min(max(val, 5.0), 300.0)
            if abs(clamped - controller.batterySettings.batteryCapacityAh) >= 0.01 {
                applyCapacity(clamped)
            }
        } else {
            capacityDraft = formatCapacity(controller.batterySettings.batteryCapacityAh)
        }
    }

    private func applyCapacity(_ ah: Double) {
        var next = controller.batterySettings
        next.batteryCapacityAh = min(max(ah, 5.0), 300.0)
        controller.updateBatterySettings(next)
    }

    private func formatCapacity(_ ah: Double) -> String {
        if abs(ah.rounded() - ah) < 0.05 {
            return "\(Int(ah.rounded()))"
        }
        return String(format: "%.1f", ah)
    }
}

private struct BMSScannerSheet: View {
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
                Section {
                    Toggle("显示附近全部蓝牙设备（已改名设备请开启）", isOn: $showAllDevices)
                        .font(.caption)
                }

                Section {
                    if visibleDevices.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(scan.snapshot.devices.isEmpty ? "正在搜索附近蓝牙 BMS / 计量模块…" : "尚未识别到 BMS，可打开「显示附近全部蓝牙设备」查看。")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 12)
                    } else {
                        ForEach(visibleDevices) { device in
                            let inferred = BMSDriverRegistry.inferKind(for: device)
                            Button {
                                onSelect(device)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(device.name)
                                                .font(.subheadline.weight(.bold).monospaced())
                                                .foregroundStyle(.primary)
                                            if let inf = inferred {
                                                Text(inf.kind.shortBadge)
                                                    .font(.caption2.weight(.bold))
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(DS.accent.opacity(0.12))
                                                    .foregroundStyle(DS.accentText)
                                                    .clipShape(Capsule())
                                            }
                                        }
                                        let uuidSummary = device.advertisedServiceUUIDs.prefix(2).joined(separator: ", ")
                                        Text(uuidSummary.isEmpty ? device.id : "服务：\(uuidSummary)")
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text(device.rssi == 0 ? "已连" : (device.rssi == 127 ? "—" : "\(device.rssi) dBm"))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } header: {
                    Text("发现的设备")
                }
            }
            .navigationTitle("选择蓝牙 BMS / 计量模块")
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

private struct XiaohaScannerSheet: View {
    @ObservedObject var controller: DashboardController
    let onBind: (XiaohaBatteryReading) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if controller.discoveredXiaohaReadings.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在搜索附近小哈锂电…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 12)
                } else {
                    ForEach(controller.discoveredXiaohaReadings, id: \.devicePrefix) { item in
                        Button {
                            onBind(item)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.devicePrefix)
                                        .font(.subheadline.weight(.bold).monospaced())
                                        .foregroundStyle(.primary)
                                    Text("当前电量 \(item.percent)%")
                                        .font(.caption)
                                        .foregroundStyle(DS.green)
                                }
                                Spacer()
                                Text(item.rssi >= -65 ? "信号强" : (item.rssi >= -80 ? "信号中" : "信号弱"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("绑定小哈锂电")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
            .onAppear { controller.startBLEScan() }
            .onDisappear { controller.stopBLEScan() }
        }
    }
}
#endif
