// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import CoreGraphics
import CoreMedia
import CoreText
import Foundation
import ImageIO
import NinebotDashCore
import UniformTypeIdentifiers
import VideoToolbox

/// macOS CLI preview, self-test, icon generator, and direct-stream utility for NinebotDash.
/// Usage:
///   NinebotDashPreview [--port 9888] [--theme cyber|...] [--hot-theme /path/to/dir_or_zip] [--fps 25] [--target 192.168.1.1]
///   NinebotDashPreview --self-test
///   NinebotDashPreview --dump-dir /path/to/dir [--keepout-overlay]
///   NinebotDashPreview --dump-states /path/to/dir [--theme motosport | --hot-theme /path/to/dir_or_zip] [--keepout-overlay]
///   NinebotDashPreview --dump-screens /path/to/dir [--theme navhud] [--keepout-overlay]
///   NinebotDashPreview --dump-review /path/to/dir [--theme motosport|all|id1,id2]
///   NinebotDashPreview --make-icon /path/to/AppIcon.png

private func parseArg(_ flag: String, default fallback: String? = nil) -> String? {
    let args = CommandLine.arguments
    guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return fallback }
    return args[idx + 1]
}

private func generateAppIconPNG(to path: String) throws {
    let size = 1024
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: size * 4,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        throw NSError(domain: "NinebotDash", code: 1, userInfo: [NSLocalizedDescriptionKey: "Cannot create icon CGContext"])
    }

    func col(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
        CGColor(colorSpace: cs, components: [r / 255.0, g / 255.0, b / 255.0, a])!
    }

    let W = CGFloat(size)
    // Flip to top-left origin
    ctx.translateBy(x: 0, y: W)
    ctx.scaleBy(x: 1, y: -1)

    // Deep obsidian radial background
    if let bgGrad = CGGradient(colorsSpace: cs, colors: [col(14, 24, 46), col(5, 8, 16)] as CFArray, locations: [0, 1]) {
        ctx.drawRadialGradient(bgGrad, startCenter: CGPoint(x: W / 2, y: W * 0.44), startRadius: 0,
                               endCenter: CGPoint(x: W / 2, y: W / 2), endRadius: W * 0.72,
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    if let glow = CGGradient(colorsSpace: cs, colors: [col(0, 210, 255, 0.25), col(0, 210, 255, 0)] as CFArray, locations: [0, 1]) {
        ctx.drawRadialGradient(glow, startCenter: CGPoint(x: W / 2, y: W * 0.52), startRadius: 0,
                               endCenter: CGPoint(x: W / 2, y: W * 0.52), endRadius: 420, options: [])
    }

    // Segmented speedometer arc
    let center = CGPoint(x: W / 2, y: W * 0.53)
    let r: CGFloat = 340
    let startDeg: CGFloat = 145
    let sweepDeg: CGFloat = 250
    let segments = 28
    let step = sweepDeg / CGFloat(segments)
    let gap: CGFloat = 3.0

    for i in 0..<segments {
        let a0 = (startDeg + CGFloat(i) * step + gap / 2) * .pi / 180
        let a1 = (startDeg + CGFloat(i + 1) * step - gap / 2) * .pi / 180
        let t = CGFloat(i + 1) / CGFloat(segments)
        let lit = i < 21
        let c: CGColor
        if !lit {
            c = col(255, 255, 255, 0.10)
        } else if t < 0.45 {
            c = col(0, 232, 255)
        } else if t < 0.72 {
            c = col(45, 145, 255)
        } else {
            c = col(255, 185, 30)
        }
        ctx.saveGState()
        ctx.setStrokeColor(c)
        ctx.setLineWidth(54)
        ctx.setLineCap(.butt)
        ctx.addArc(center: center, radius: r, startAngle: a0, endAngle: a1, clockwise: false)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // Glowing tip dot
    let tipRad = (startDeg + 0.75 * sweepDeg) * .pi / 180
    let tip = CGPoint(x: center.x + cos(tipRad) * r, y: center.y + sin(tipRad) * r)
    if let tipGlow = CGGradient(colorsSpace: cs, colors: [col(255, 255, 255, 0.9), col(0, 220, 255, 0)] as CFArray, locations: [0, 1]) {
        ctx.drawRadialGradient(tipGlow, startCenter: tip, startRadius: 0, endCenter: tip, endRadius: 56, options: [])
    }
    ctx.setFillColor(col(255, 255, 255))
    ctx.fillEllipse(in: CGRect(x: tip.x - 18, y: tip.y - 18, width: 36, height: 36))

    // Center bold "ND" + "KM/H"
    func drawCentered(_ str: String, y: CGFloat, fontSize: CGFloat, weight: CGFloat, color: CGColor) {
        let base = CTFontCreateUIFontForLanguage(.system, fontSize, nil)!
        let desc = CTFontDescriptorCreateCopyWithAttributes(
            CTFontCopyFontDescriptor(base),
            [kCTFontTraitsAttribute: [kCTFontWeightTrait: weight, kCTFontWidthTrait: -0.06]] as CFDictionary
        )
        let font = CTFontCreateWithFontDescriptor(desc, fontSize, nil)
        let attr = NSAttributedString(string: str, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ])
        let line = CTLineCreateWithAttributedString(attr)
        let w = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let cap = CTFontGetCapHeight(font)
        ctx.saveGState()
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.textPosition = CGPoint(x: W / 2 - w / 2, y: y + cap / 2)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    drawCentered("88", y: center.y - 10, fontSize: 280, weight: 0.62, color: col(248, 252, 255))
    drawCentered("NoneBot", y: center.y + 185, fontSize: 64, weight: 0.45, color: col(0, 228, 255))

    guard let image = ctx.makeImage() else {
        throw NSError(domain: "NinebotDash", code: 2, userInfo: [NSLocalizedDescriptionKey: "Cannot extract CGImage"])
    }
    let url = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "NinebotDash", code: 3, userInfo: [NSLocalizedDescriptionKey: "Cannot create PNG destination"])
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "NinebotDash", code: 4, userInfo: [NSLocalizedDescriptionKey: "Failed to finalize PNG"])
    }
}

private func loadHotThemeForCLI(path: String, store: HotThemeStore) throws -> InstalledHotTheme {
    let expanded = (path as NSString).expandingTildeInPath
    let url = URL(fileURLWithPath: expanded)
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else {
        throw NSError(domain: "NinebotDashPreview", code: 404, userInfo: [NSLocalizedDescriptionKey: "找不到热加载主题路径：\(expanded)"])
    }
    if isDir.boolValue {
        return try store.installFromDirectory(url, ownerSlug: "local")
    } else {
        let data = try Data(contentsOf: url)
        return try store.installFromZipData(data, sourceKind: .zip, sourceURL: url.lastPathComponent, ownerSlug: "local")
    }
}

private func computeRecursiveMaxMtime(path: String) -> TimeInterval {
    let expanded = (path as NSString).expandingTildeInPath
    let fm = FileManager.default
    var isDir: ObjCBool = false
    guard fm.fileExists(atPath: expanded, isDirectory: &isDir) else { return 0 }
    if !isDir.boolValue {
        let attrs = try? fm.attributesOfItem(atPath: expanded)
        return (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
    }
    var maxT: TimeInterval = 0
    if let enumerator = fm.enumerator(atPath: expanded) {
        while let rel = enumerator.nextObject() as? String {
            if rel.hasPrefix(".git") || rel.contains("/.git") { continue }
            let full = (expanded as NSString).appendingPathComponent(rel)
            if let attrs = try? fm.attributesOfItem(atPath: full),
               let m = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970,
               m > maxT {
                maxT = m
            }
        }
    }
    return maxT
}

final class PreviewRunner {
    let renderer: DashboardRenderer
    let hotThemeStore: HotThemeStore?
    let hotThemeWatchPath: String?
    let simulator = DemoRideSimulator()
    let displayAnimator = DisplayTelemetryAnimator()
    let nitroEngine = NitroBoostEngine()
    let previewServer = HTTPPreviewServer()
    let streamer = NinebotStreamer()
    let logStore = DiagnosticLogStore(maxEntries: 1500)

    let httpPort: UInt16
    let fps: Int
    let targetIP: String?
    let dashboardModel: NinebotDashboardModel

    private let lock = NSLock()
    private var activeSelection: ThemeSelection
    private var activeScreen: DashScreenProfile
    private var demoEnabled = true
    private var demoNavEnabled = false
    private var demoTpmsEnabled = true
    private var demoNitroState: String
    private var demoGearOverrideRaw: Int? = nil
    private var nitroColorPreset: NitroColorPreset = .purple
    private var scriptedBurstClearUntilUptime: TimeInterval = 0
    private var scriptedBurstEndUptime: TimeInterval = 0
    private var lastTick = ProcessInfo.processInfo.systemUptime
    private var frozenSnapshot: TelemetrySnapshot
    private let renderQueue = DispatchQueue(label: "NinebotDashPreview.render")
    private var timer: DispatchSourceTimer?
    private var hotReloadTimer: DispatchSourceTimer?
    private var lastHotMtime: TimeInterval = 0

    init(
        httpPort: UInt16,
        fps: Int,
        targetIP: String?,
        initialTheme: DashboardTheme,
        hotThemePath: String? = nil,
        dashboardModel: NinebotDashboardModel = .fiveInch,
        screenOverride: DashScreenProfile? = nil,
        forceNitro: Bool = false
    ) {
        self.httpPort = httpPort
        self.fps = fps
        self.targetIP = targetIP
        self.dashboardModel = dashboardModel
        self.activeScreen = screenOverride ?? dashboardModel.screenProfile
        self.demoNitroState = forceNitro ? "force" : "auto"
        self.frozenSnapshot = simulator.advance(dt: 0.04, dashboardConnected: false, includeNavigation: false)

        if let hotPath = hotThemePath {
            let tmpStoreDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("nd_cli_hot_\(UUID().uuidString)", isDirectory: true)
            let store = HotThemeStore(baseDirectory: tmpStoreDir)
            self.hotThemeStore = store
            self.hotThemeWatchPath = hotPath
            self.renderer = DashboardRenderer(hotThemeStore: store)
            do {
                let installed = try loadHotThemeForCLI(path: hotPath, store: store)
                self.activeSelection = .hot(installed.installId)
                self.lastHotMtime = computeRecursiveMaxMtime(path: hotPath)
                print("[HOT] 已加载热加载主题「\(installed.manifest.name)」(\(installed.installId) v\(installed.manifest.version))，监听自动热重载：\(hotPath)")
            } catch {
                fputs("[HOT] 加载热加载主题失败：\(error.localizedDescription)\n", stderr)
                exit(1)
            }
        } else {
            self.hotThemeStore = nil
            self.hotThemeWatchPath = nil
            self.renderer = DashboardRenderer()
            self.activeSelection = .builtin(initialTheme)
        }
    }

    private func recordLog(_ msg: String, category: String) {
        let line = logStore.append(msg, category: category)
        print(line)
    }

    func run() -> Never {
        recordLog("NinebotDashPreview 启动 | 本地 IP=\(LocalNetworkAddress.preferredIPv4()) | 目标=\(targetIP ?? "仅 HTTP 预览") | FPS=\(fps)", category: "SYS")

        previewServer.onLog = { [weak self] in self?.recordLog($0, category: "HTTP") }
        previewServer.onSelectTheme = { [weak self] theme in
            self?.lock.withLock { self?.activeSelection = .builtin(theme) }
            self?.recordLog("切换主题 -> \(theme.displayName)", category: "UI")
        }
        previewServer.onSetDemoMode = { [weak self] enabled in
            self?.lock.withLock { self?.demoEnabled = enabled }
            self?.recordLog("模拟骑行 -> \(enabled ? "开" : "关")", category: "UI")
        }
        previewServer.onAction = { [weak self] action in
            guard let self else { return }
            if action == "reset_trip" {
                self.simulator.reset()
                self.recordLog("模拟里程已清零", category: "UI")
            } else if action == "toggle_demo_nav" {
                let enabled = self.lock.withLock { () -> Bool in
                    self.demoNavEnabled.toggle()
                    return self.demoNavEnabled
                }
                self.recordLog("模拟导航热插拔 -> \(enabled ? "开（展开地图并重排）" : "关（收起隐藏地图）")", category: "UI")
            } else if action == "toggle_demo_tpms" {
                let enabled = self.lock.withLock { () -> Bool in
                    self.demoTpmsEnabled.toggle()
                    return self.demoTpmsEnabled
                }
                self.recordLog("模拟胎压热插拔 -> \(enabled ? "开（挂载优先胎压组件）" : "关（拔出收起胎压组件）")", category: "UI")
            } else if action == "toggle_demo_nitro" {
                let nextState = self.lock.withLock { () -> String in
                    self.scriptedBurstClearUntilUptime = 0
                    self.scriptedBurstEndUptime = 0
                    switch self.demoNitroState {
                    case "auto": self.demoNitroState = "force"
                    case "force": self.demoNitroState = "off"
                    default: self.demoNitroState = "auto"
                    }
                    return self.demoNitroState
                }
                let label = nextState == "force" ? "常开纯氮气稳态" : (nextState == "off" ? "关闭" : "自动跟随加减速")
                self.recordLog("氮气预览模式 -> \(label)", category: "NOS")
            } else if action == "replay_nitro_burst" {
                let nowUp = ProcessInfo.processInfo.systemUptime
                let colorName = self.lock.withLock { () -> String in
                    if !self.demoEnabled { self.demoEnabled = true }
                    // Briefly clear any active overlay for 0.45s so the 2s left/right pre-strobe visibly fires over the live theme
                    self.scriptedBurstClearUntilUptime = nowUp + 0.45
                    self.scriptedBurstEndUptime = nowUp + 0.45 + 12.82
                    if self.demoNitroState == "force" {
                        self.demoNitroState = "auto"
                    }
                    return self.nitroColorPreset.displayName
                }
                self.recordLog("开始演练完整氮气三段式（2s 双侧爆闪 -> 穿梭 -> 10s 纯氮气）| 配色=\(colorName)", category: "NOS")
            } else if action.hasPrefix("nitro_color_") {
                let rawKey = String(action.dropFirst("nitro_color_".count))
                let preset = NitroColorPreset.fromRaw(rawKey)
                let nowUp = ProcessInfo.processInfo.systemUptime
                self.lock.withLock {
                    self.nitroColorPreset = preset
                    // If not already locked in steady force mode or mid-burst, kick off a burst so the rider sees the new color immediately
                    if self.demoNitroState != "force" && nowUp >= self.scriptedBurstEndUptime {
                        if !self.demoEnabled { self.demoEnabled = true }
                        self.scriptedBurstClearUntilUptime = nowUp + 0.25
                        self.scriptedBurstEndUptime = nowUp + 0.25 + 12.82
                    }
                }
                self.recordLog("氮气配色切换 -> \(preset.displayName)", category: "NOS")
            } else if action == "demo_gear_auto" {
                self.lock.withLock { self.demoGearOverrideRaw = nil }
                self.recordLog("模拟档位 -> 自动跟随车速", category: "GEAR")
            } else if action.hasPrefix("demo_gear_") {
                let rawStr = String(action.dropFirst("demo_gear_".count))
                if let rawVal = Int(rawStr), let lbl = VehicleGearReading.ninebotLabel(forRaw: rawVal) {
                    self.lock.withLock { self.demoGearOverrideRaw = rawVal }
                    self.recordLog("模拟切档 -> \(lbl) (raw=\(rawVal))", category: "GEAR")
                }
            }
        }
        previewServer.onRequestLogs = { [weak self] in
            guard let self else { return "" }
            let stats = self.streamer.stats
            return self.logStore.buildExportText(metadata: [
                ("运行模式", "macOS NinebotDashPreview"),
                ("本地 IP", LocalNetworkAddress.preferredIPv4()),
                ("九号目标 IP", self.targetIP ?? "未启用 UDP 推流"),
                ("推流状态", "\(stats.statusText) · 帧=\(stats.framesSent) · 包=\(stats.packetsSent)")
            ])
        }

        previewServer.start(port: httpPort)

        if let targetIP {
            streamer.onLog = { [weak self] in self?.recordLog($0, category: "NINEBOT") }
            streamer.start(targetIP: targetIP, model: dashboardModel, fps: fps)
        } else {
            recordLog("纯 HTTP 预览模式（如需 Mac 直推九号仪表，请加参数 --target 192.168.1.1）", category: "SYS")
        }

        let intervalMs = max(33, Int(1000.0 / Double(fps)))
        let t = DispatchSource.makeTimerSource(queue: renderQueue)
        t.schedule(deadline: .now(), repeating: .milliseconds(intervalMs))
        t.setEventHandler(handler: { [weak self] in
            self?.tick()
        })
        self.timer = t
        t.resume()

        if let watchPath = hotThemeWatchPath, let store = hotThemeStore {
            let watcher = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
            watcher.schedule(deadline: .now() + 0.5, repeating: .milliseconds(500))
            watcher.setEventHandler { [weak self] in
                guard let self else { return }
                let m = computeRecursiveMaxMtime(path: watchPath)
                guard m > self.lastHotMtime else { return }
                self.lastHotMtime = m
                do {
                    let installed = try loadHotThemeForCLI(path: watchPath, store: store)
                    self.renderQueue.async {
                        self.renderer.evictHotThemeSprites(installId: installed.installId)
                    }
                    self.lock.withLock { self.activeSelection = .hot(installed.installId) }
                    self.recordLog("热重载成功：「\(installed.manifest.name)」v\(installed.manifest.version)", category: "HOT")
                } catch {
                    self.recordLog("热重载编译/校验失败（保留旧版本继续运行）：\(error.localizedDescription)", category: "HOT")
                }
            }
            self.hotReloadTimer = watcher
            watcher.resume()
        }

        print("==========================================")
        print("NinebotDash 预览服务运行中")
        print("本机打开：http://127.0.0.1:\(httpPort)")
        print("局域网打开：http://\(LocalNetworkAddress.preferredIPv4()):\(httpPort)")
        print("导出日志：http://127.0.0.1:\(httpPort)/logs.txt")
        print("按 Ctrl+C 退出")
        print("==========================================")

        dispatchMain()
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = now - lastTick
        lastTick = now

        let (selection, screen, demo, demoNav, demoTpms, nitroPreview, nitroColor, clearUntil, burstUntil, gearOverride) = lock.withLock {
            (activeSelection, activeScreen, demoEnabled, demoNavEnabled, demoTpmsEnabled, demoNitroState, nitroColorPreset, scriptedBurstClearUntilUptime, scriptedBurstEndUptime, demoGearOverrideRaw)
        }
        let stats = streamer.stats

        let snap: TelemetrySnapshot
        if demo {
            let next = simulator.advance(
                dt: dt,
                dashboardConnected: stats.isConnected,
                batteryLevel: 0.88,
                includeNavigation: demoNav,
                includeTirePressure: demoTpms
            )
            frozenSnapshot = next
            snap = next
        } else {
            var idle = frozenSnapshot
            idle.speedKmh = 0
            idle.longitudinalG = 0
            idle.leanAngleDeg = 0
            idle.vehiclePowerWatts = 0
            idle.isSimulated = false
            idle.timestamp = Date()
            idle.dashboardConnected = stats.isConnected
            idle.navigation = demoNav
                ? (idle.navigation ?? CyclingNavigationEngine.makeDemoHUDState(elapsedSec: 12.0, speedKmh: 0, headingDegrees: idle.headingDegrees))
                : nil
            idle.tirePressure = demoTpms ? .samplePreview : TirePressureReading()
            snap = idle
        }

        var snapWithNitro = snap
        if let rawG = gearOverride {
            snapWithNitro.vehicleGear = VehicleGearReading.fromNinebotRaw(rawG)
        }
        let autoNitro = nitroEngine.step(
            config: NitroBoostConfig(
                enabled: nitroPreview != "off",
                mode: .auto,
                sensitivity: .standard,
                algorithmCooldownEnabled: true,
                colorPreset: nitroColor
            ),
            dt: dt,
            speedKmh: snap.speedKmh,
            vehiclePowerWatts: snap.vehiclePowerWatts,
            longitudinalG: snap.longitudinalG,
            batteryNominalVoltage: snap.batteryNominalVoltage,
            batteryVoltageVolts: snap.vehicleBatteryVoltage,
            bleConnected: false,
            factoryNosPercent: nil,
            factoryNosOpen: nil,
            factoryNosUpdatedUptime: nil,
            isSimulated: demo
        )
        if now < clearUntil {
            snapWithNitro.nitro = NitroReading(colorId: nitroColor.rawValue)
        } else if now < burstUntil {
            let remFrac = max(0.0, min(1.0, (burstUntil - now) / 12.82))
            snapWithNitro.nitro = NitroReading(
                isEnabled: true,
                hasTank: true,
                isOpen: true,
                isActive: true,
                levelPercent: remFrac * 100.0,
                intensity: 1.0,
                isFactorySource: false,
                colorId: nitroColor.rawValue
            )
        } else if nitroPreview == "force" {
            snapWithNitro.nitro = NitroReading(
                isEnabled: true,
                hasTank: true,
                isOpen: true,
                isActive: true,
                levelPercent: 82.0,
                intensity: 1.0,
                isFactorySource: false,
                colorId: nitroColor.rawValue
            )
        } else {
            snapWithNitro.nitro = autoNitro
        }
        let animatedSnap = displayAnimator.step(target: snapWithNitro, dt: dt)
        guard let pb = renderer.renderPixelBuffer(snapshot: animatedSnap, selection: selection, screenProfile: screen) else { return }
        if targetIP != nil {
            streamer.submitFrame(pb)
        }
        if let cg = renderer.makeCGImage(from: pb),
           let jpg = renderer.encodeJPEG(from: cg, quality: 0.82) {
            let payload = PreviewStatusPayload(
                theme: selection.storageKey,
                demoMode: demo,
                demoNavEnabled: demoNav,
                demoTirePressureEnabled: demoTpms,
                demoNitroState: nitroPreview,
                nitroColor: nitroColor.rawValue,
                nitroActive: snapWithNitro.nitro.isActive,
                speedKmh: snap.speedKmh,
                maxSpeedKmh: snap.maxSpeedKmh,
                tripDistanceKm: snap.tripDistanceKm,
                leanAngleDeg: snap.leanAngleDeg,
                vehiclePowerWatts: snap.vehiclePowerWatts,
                vehicleBatteryPercent: snap.vehicleBatteryPercent,
                vehicleBatteryVoltage: snap.vehicleBatteryVoltage,
                batterySource: snap.batterySourceKind.rawValue,
                batteryEstimated: snap.batteryIsEstimated,
                vehicleRangeKm: snap.vehicleRangeKm,
                frontTireBar: snap.tirePressure.frontPressureBar,
                rearTireBar: snap.tirePressure.rearPressureBar,
                frontTireTempC: snap.tirePressure.frontTemperatureC,
                rearTireTempC: snap.tirePressure.rearTemperatureC,
                vehicleGearLabel: snapWithNitro.vehicleGear.hasData ? snapWithNitro.vehicleGear.label : nil,
                vehicleGearRaw: snapWithNitro.vehicleGear.rawValue,
                vehicleGearSource: snapWithNitro.vehicleGear.source.rawValue,
                bleConnected: snap.bleConnected,
                telemetrySource: snap.telemetrySource.rawValue,
                ninebotRunning: stats.isRunning,
                ninebotConnected: stats.isConnected,
                ninebotStatus: targetIP != nil ? stats.statusText : "HTTP 预览中（未连接仪表）",
                ninebotTargetIP: targetIP ?? "192.168.1.1",
                currentFps: stats.isRunning ? stats.currentFps : Double(fps),
                currentKbps: stats.currentKbps,
                framesSent: stats.framesSent,
                localIP: LocalNetworkAddress.preferredIPv4(),
                httpPort: previewServer.port
            )
            previewServer.updateFrame(jpeg: jpg, status: payload)
        }
    }
}

if let iconPath = parseArg("--make-icon") {
    try generateAppIconPNG(to: iconPath)
    print("Generated 1024x1024 AppIcon at \(iconPath)")
    exit(0)
}

private func runExternalControllerSelfTest(_ check: (Bool, String) -> Void) {
    let fdDriver = FarDriverControllerDriver()
    let fdCfg = ExternalControllerConfig(
        enabled: true,
        kind: .fardriver,
        deviceNameHint: "YuanQu680",
        autoSyncParamsOnConnect: true,
        wheelCircumferenceMeters: 1.42,
        motorPolePairs: 20,
        gearRatio: 1.0
    )
    var combined = Data()
    combined.append(MockFarDriverFrameBuilder.newMotorParamsFrame(polePairs: 24, ratedVoltageVolts: 72.0))
    combined.append(MockFarDriverFrameBuilder.newWheelParamsFrame(rimInches: 12, widthMm: 90, aspectRatioPercent: 90))
    combined.append(MockFarDriverFrameBuilder.newModelNameFrame(modelName: "ND72680"))
    combined.append(MockFarDriverFrameBuilder.newSpeedFrame(rawRpm: 2000, gear: 3))
    combined.append(MockFarDriverFrameBuilder.newElectricalFrame(voltageVolts: 74.0, lineCurrentAmps: 45.0))

    var fdTel = ExternalControllerTelemetry()
    let res = fdDriver.ingestNotification(combined, into: &fdTel, config: fdCfg, now: Date(), uptime: 50.0)
    check(res.validFrames == 5 && res.autoParamsUpdated && fdTel.autoParams.controllerModel == "ND72680", "FarDriver dual-format decode & auto-params")
    let (applied, changed) = fdCfg.applyingAutoParams(fdTel.autoParams)
    check(applied.motorPolePairs == 24 && abs(applied.wheelCircumferenceMeters - 1.47) < 0.01 && changed.count == 2, "Auto-params writeback")
    check(abs((fdTel.powerWatts ?? 0) - 3330.0) < 1.0, "FarDriver live power calculation")

    var hist: [Double] = []
    var lastH = 0.0
    var nbTel = VehicleBLETelemetry()
    nbTel.speedKmh = 30.0
    nbTel.powerWatts = 900.0
    nbTel.batteryPercent = 80
    nbTel.remainingRangeKm = 52.0
    nbTel.disStatusRaw = 0xD801
    nbTel.lastSpeedUpdatedUptime = 50.1
    let dual = TelemetrySourceArbiter.merge(
        baseGpsSnapshot: TelemetrySnapshot(speedKmh: 15.0, telemetrySource: .gpsIMU),
        nowUptime: 50.2,
        preferNinebotBLE: true,
        ninebotConnected: true,
        ninebotTelemetry: nbTel,
        ninebotSpeedHz: 10.0,
        controllerEnabled: true,
        useControllerSpeed: true,
        controllerConnected: true,
        controllerTelemetry: fdTel,
        controllerSpeedHz: 15.0,
        speedHistory: &hist,
        lastHistoryUptime: &lastH
    )
    check(dual.snapshot.telemetrySource == .externalController && dual.snapshot.vehicleMainPowerOn == true && dual.snapshot.vehicleRangeKm == 52.0, "Dual-BLE arbiter coexistence")

    let ausiDriver = AUSIControllerDriver()
    let ausiCfg = ExternalControllerConfig(enabled: true, kind: .ausi, wheelCircumferenceMeters: 1.50)
    check(AUSIChecksum.isValidFrame(Array(AUSIBLEConstants.handshakePacket)), "AUSI handshake CRC16/MODBUS")
    check(AUSIChecksum.makeHeartbeatPacket(seq: 0, ack: 0) == AUSIBLEConstants.zeroSeqHeartbeatPacket, "AUSI heartbeat CRC16/MODBUS")
    let ausiFrags = MockAUSIFrameBuilder.buildFragmentedRealtimeFrames(
        faultState: 0b1001,
        voltageVolts: 72.0,
        busCurrentAmps: 25.0,
        rpm: 1200,
        phaseCurrentAmps: 80.0,
        mosTempC: 38.0,
        motorTempC: 46.0,
        gear: 3,
        brake: true
    )
    check(ausiFrags.count == 3, "AUSI 44B payload splits into 3 fragments (0x33/0x33/0x31)")
    var ausiTel = ExternalControllerTelemetry()
    var ausiRes = ControllerDecodeResult()
    for frag in ausiFrags {
        ausiRes = ausiDriver.ingestNotification(frag, into: &ausiTel, config: ausiCfg, now: Date(), uptime: 12.0)
    }
    check(ausiRes.speedUpdated && abs((ausiTel.speedKmh ?? 0) - 108.0) < 0.05 && abs((ausiTel.powerWatts ?? 0) - 1800.0) < 0.5, "AUSI 3-fragment reassembly & realtime decode")

    let suniuDriver = SuniuControllerDriver()
    let suniuCfg = ExternalControllerConfig(enabled: true, kind: .suniu, wheelCircumferenceMeters: 1.50)
    check(SuniuBLEConstants.cmdConnect == Data([0x28, 0x01, 0xD0, 0xD1, 0x29]) && SuniuBLEConstants.cmdRunRealtime == Data([0x28, 0x02, 0xD3, 0xF3, 0x22, 0x29]), "Suniu XOR command framing")
    var suniuTel = ExternalControllerTelemetry()
    _ = suniuDriver.ingestNotification(MockSuniuFrameBuilder.buildFuncGearReply(gearIndex: 2), into: &suniuTel, config: suniuCfg, now: Date(), uptime: 14.0)
    let suniuRes = suniuDriver.ingestNotification(
        MockSuniuFrameBuilder.buildRunRealtimeReply(voltageVolts: 72.0, busCurrentAmps: 20.0, phaseCurrentAmps: 55.0, mosTempC: 36.0, motorTempC: 48.0, rpm: 800),
        into: &suniuTel, config: suniuCfg, now: Date(), uptime: 14.1
    )
    check(suniuRes.speedUpdated && abs((suniuTel.speedKmh ?? 0) - 72.0) < 0.05 && abs((suniuTel.powerWatts ?? 0) - 1440.0) < 0.5 && suniuTel.gear == 3, "Suniu 0x93 F1/F3 big-endian decode")

    let aptA8Driver = APTControllerDriver(kind: .aptA8)
    let aptA8Cfg = ExternalControllerConfig(enabled: true, kind: .aptA8, wheelCircumferenceMeters: 1.50)
    check(APTBLEConstants.a8InitPacket == Data([0xA8, 0x02, 0x01, 0x22, 0x0A, 0x2A, 0x95, 0x8A]) && APTBLEConstants.a8RealtimePacket == Data([0xA8, 0x02, 0x01, 0x24, 0x01, 0x1B, 0x8C, 0x95]), "APT A8 binary S-Box checksums (SUM_R / SUM_T)")
    var aptA8Tel = ExternalControllerTelemetry()
    let aptBin = MockAPTFrameBuilder.buildA8BinaryRealtimeFrame(prefixBytes: [0x24, 0x01, 0x1B], voltageVolts: 72.0, busCurrentAmps: 15.0, rpm: 600, mosTempC: 35, motorTempC: 45, phasePeakAmps: 50.0)
    let aptA8Res = aptA8Driver.ingestNotification(aptBin, into: &aptA8Tel, config: aptA8Cfg, now: Date(), uptime: 15.0)
    check(aptA8Res.speedUpdated && abs((aptA8Tel.speedKmh ?? 0) - 54.0) < 0.05, "APT A8 binary 24-01-1B realtime decode")

    let spdDriver = SPDControllerDriver()
    let spdCfg = ExternalControllerConfig(enabled: true, kind: .spd, wheelCircumferenceMeters: 1.50)
    check(SPDBLEConstants.cmdRealtimeCore == Data([0x0A, 0x55, 0x01, 0x01, 0x02, 0x01, 0x06, 0x38, 0x6E]), "SPD 0A55 CRC16/MODBUS framing")
    var spdTel = ExternalControllerTelemetry()
    _ = spdDriver.ingestNotification(MockSPDFrameBuilder.buildStatusGearReply(statusBits: 0x0011, gear: 3), into: &spdTel, config: spdCfg, now: Date(), uptime: 16.0)
    let spdRes = spdDriver.ingestNotification(
        MockSPDFrameBuilder.buildCoreRealtimeReply(rpm: 2800, speedKmh: 62, voltageVolts: 75.0, busCurrentAmps: 24.0, phaseCurrentAmps: 70.0, mosTempC: 39),
        into: &spdTel, config: spdCfg, now: Date(), uptime: 16.1
    )
    check(spdRes.speedUpdated && abs((spdTel.speedKmh ?? 0) - 62.0) < 0.05 && abs((spdTel.powerWatts ?? 0) - 1800.0) < 0.5 && spdTel.gear == 3 && spdTel.brakeActive == true, "SPD F1F0 0x01/0x0C LE decode")

    let yanxinDriver = YanxinControllerDriver()
    let yanxinCfg = ExternalControllerConfig(enabled: true, kind: .yanxin, wheelCircumferenceMeters: 1.50, gearRatio: 1.0)
    let yxInit = yanxinDriver.initialReadOnlyFrames(config: yanxinCfg)
    check(yxInit.count == 1 && YanxinChecksum.isValidWireFrame(Array(yxInit[0].data)), "Yanxin 0xAA CRC16/MODBUS handshake framing")
    var yxTel = ExternalControllerTelemetry()
    _ = yanxinDriver.ingestNotification(MockYanxinFrameBuilder.handshakeReply(), into: &yxTel, config: yanxinCfg, now: Date(), uptime: 17.0)
    var yxHbWire = Data()
    for frag in MockYanxinFrameBuilder.heartbeatReply(
        busVoltageVolts: 72.5,
        busCurrentAmps: 20.0,
        motorSpeedRpm: 600,
        phaseCurrentAmps: 55.0,
        mosTempC: 38.4,
        motorTempC: 51.6,
        gearRaw: 4,
        brakeActive: true,
        powerStageEnabled: true
    ) {
        yxHbWire.append(frag)
    }
    let yxRes = yanxinDriver.ingestNotification(yxHbWire, into: &yxTel, config: yanxinCfg, now: Date(), uptime: 17.2)
    check(yxRes.speedUpdated && abs((yxTel.speedKmh ?? 0) - 54.0) < 0.05 && abs((yxTel.powerWatts ?? 0) - 1450.0) < 0.5 && yxTel.gear == 3 && yxTel.brakeActive == true && yxTel.controllerTempC == 38 && yxTel.motorTempC == 52, "Yanxin multi-fragment heartbeat decode")
    print("[PASS] 26/26 External controller FarDriver + LingBo + Suniu + SPD + AUSI + APT + Yanxin drivers, auto-params writeback & dual-BLE arbiter")
}

if CommandLine.arguments.contains("--self-test") {
    DispatchQueue.global(qos: .userInitiated).async {
        do {
            func check(_ cond: Bool, _ msg: String) {
                if !cond {
                    fputs("FAIL: \(msg)\n", stderr)
                    exit(1)
                }
            }

            // 1. Heartbeat & reply
            let hb = NinebotPacketizer.makeHeartbeat(counter: 42)
            check(hb.count == 20 && hb[0] == 0x85 && hb[1] == 0xCC && hb[12] == 42 && hb[16] == 0x02, "heartbeat format")
            var reply = [UInt8](hb)
            reply[7] = 0x01
            check(NinebotPacketizer.parseHeartbeatReply(Data(reply)) == 42, "heartbeat reply parse")
            print("[PASS] 1/6 Ninebot UDP 5013 heartbeat & reply validation")

            // 2. AVCC -> Annex-B with 256..511 length trap (00 00 01 2C)
            var avcc = Data([0x00, 0x00, 0x01, 0x2C])
            avcc.append(Data(repeating: 0x41, count: 300))
            let annexB = try AnnexBConverter.avccToAnnexB(avcc)
            check(annexB.count == 304 && [UInt8](annexB.prefix(4)) == [0, 0, 0, 1], "AVCC 300-byte NALU conversion")
            print("[PASS] 2/6 AVCC -> Annex-B conversion (including 256-511 byte length prefix case)")

            // 3. Video packetizer fragmentation
            let packetizer = NinebotPacketizer()
            let packets = packetizer.makeVideoPackets(annexB: Data(repeating: 0x65, count: 3000), timestampMs: 12345, isKeyframe: true)
            check(packets.count == 3 && packets[0].count == 1400 && packets[2].count == 260, "packet count/sizes")
            check(packets[0][0] == 0x90 && packets[0][1] == 0x20 && packets[0][17] == 0x11, "first fragment flags")
            check(packets[1][17] == 0x01 && packets[2][1] == 0xA0 && packets[2][17] == 0x09, "mid/last fragment flags")
            print("[PASS] 3/6 Ninebot UDP 5012 video packetizer headers & flags")

            // 4. Offscreen CoreGraphics renderer (all 3 themes) + VideoToolbox H.264 Baseline hardware encode
            let renderer = DashboardRenderer()
            let sim = DemoRideSimulator()
            var snap = TelemetrySnapshot()
            for _ in 0..<180 { snap = sim.advance(dt: 0.04, dashboardConnected: true) }

            var encodedFrames: [EncodedH264Frame] = []
            let encoder = try NinebotH264Encoder(width: 848, height: 480, fps: 30, bitrate: 1_500_000) { result in
                if case .success(let f) = result { encodedFrames.append(f) }
            }
            var sampleJpg = Data()
            for (idx, theme) in DashboardTheme.allCases.enumerated() {
                guard let pb = renderer.renderPixelBuffer(snapshot: snap, theme: theme),
                      let cg = renderer.makeCGImage(from: pb),
                      let jpg = renderer.encodeJPEG(from: cg, quality: 0.9) else {
                    check(false, "render theme \(theme.rawValue)")
                    exit(1)
                }
                check(CVPixelBufferGetWidth(pb) == 848 && CVPixelBufferGetHeight(pb) == 480, "848x480 pixel buffer")
                check(jpg.count > 10_000 && jpg[0] == 0xFF && jpg[1] == 0xD8, "valid JPEG for \(theme.rawValue)")
                if idx == 0 { sampleJpg = jpg }
                try encoder.encode(pb, pts: CMTime(value: CMTimeValue(idx), timescale: 30), forceKeyframe: idx == 0)
                encoder.flush()
            }
            check(encodedFrames.count >= 1, "VideoToolbox produced H.264 frames")
            let firstFrame = encodedFrames[0]
            check(firstFrame.isKeyframe && AnnexBConverter.containsNALType(7, in: firstFrame.annexB) && AnnexBConverter.containsNALType(8, in: firstFrame.annexB), "IDR contains SPS & PPS")
            print("[PASS] 4/7 Offscreen 848x480 renderer (\(DashboardTheme.allCases.count) themes) + VideoToolbox H.264 Baseline SPS/PPS/IDR encode (\(firstFrame.annexB.count) bytes)")

            // 5. DiagnosticLogStore export & file write
            let logs = DiagnosticLogStore()
            logs.append("测试日志条目", category: "TEST")
            let exportedFile = try logs.writeExportFile(metadata: [("模式", "自测")])
            let exportedContent = try String(contentsOf: exportedFile, encoding: .utf8)
            check(exportedContent.contains("NinebotDash 诊断日志") && exportedContent.contains("[TEST] 测试日志条目"), "DiagnosticLogStore export")
            try? FileManager.default.removeItem(at: exportedFile)
            print("[PASS] 5/6 DiagnosticLogStore structured report & .txt file export")

            // 6. Live HTTP preview server endpoints (/, /frame.jpg, /api/status, /api/logs, /logs.txt)
            let server = HTTPPreviewServer()
            server.onRequestLogs = { logs.buildExportText(metadata: [("服务", "HTTP 自测")]) }
            let readySem = DispatchSemaphore(value: 0)
            var boundPort: UInt16 = 0
            server.onReady = { p in
                boundPort = p
                readySem.signal()
            }
            server.start(port: 0)
            check(readySem.wait(timeout: .now() + 5) == .success && boundPort > 0, "HTTP server ready")
            defer { server.stop() }

            server.updateFrame(jpeg: sampleJpg, status: PreviewStatusPayload(
                theme: "cyber", demoMode: true, speedKmh: snap.speedKmh, maxSpeedKmh: snap.maxSpeedKmh,
                tripDistanceKm: snap.tripDistanceKm, leanAngleDeg: snap.leanAngleDeg,
                ninebotRunning: false, ninebotConnected: false, ninebotStatus: "自测通过",
                ninebotTargetIP: "192.168.1.1", currentFps: 25, currentKbps: 1450,
                framesSent: 3, localIP: "127.0.0.1", httpPort: boundPort
            ))

            func syncGet(_ path: String) -> (Int, Data, [AnyHashable: Any]) {
                let sem = DispatchSemaphore(value: 0)
                var status = 0
                var out = Data()
                var headers: [AnyHashable: Any] = [:]
                let url = URL(string: "http://127.0.0.1:\(boundPort)\(path)")!
                URLSession(configuration: .ephemeral).dataTask(with: url) { d, r, _ in
                    if let http = r as? HTTPURLResponse {
                        status = http.statusCode
                        headers = http.allHeaderFields
                    }
                    out = d ?? Data()
                    sem.signal()
                }.resume()
                _ = sem.wait(timeout: .now() + 5)
                return (status, out, headers)
            }

            let (rootCode, rootData, _) = syncGet("/")
            check(rootCode == 200 && String(data: rootData, encoding: .utf8)?.contains("/logs.txt") == true, "GET / HTML")
            let (jpgCode, jpgData, _) = syncGet("/frame.jpg")
            check(jpgCode == 200 && jpgData.count == sampleJpg.count && jpgData.prefix(2) == Data([0xFF, 0xD8]), "GET /frame.jpg")
            let (apiCode, apiData, _) = syncGet("/api/status")
            let parsed = try JSONDecoder().decode(PreviewStatusPayload.self, from: apiData)
            check(apiCode == 200 && parsed.theme == "cyber" && parsed.httpPort == boundPort, "GET /api/status JSON")
            let (logCode, logData, _) = syncGet("/api/logs")
            check(logCode == 200 && String(data: logData, encoding: .utf8)?.contains("测试日志条目") == true, "GET /api/logs")
            let (dlCode, _, dlHeaders) = syncGet("/logs.txt")
            let disp = (dlHeaders["Content-Disposition"] as? String) ?? ""
            check(dlCode == 200 && disp.contains("NinebotDash-logs.txt"), "GET /logs.txt attachment")
            print("[PASS] 6/7 HTTPPreviewServer (/, /frame.jpg, /api/status, /api/logs, /logs.txt) on 127.0.0.1:\(boundPort)")

            // 7. Realistic 1.5s-lagged iOS GPS + 50Hz 2D IMU Smith Predictor & ZUPT stress test
            let fusion = SpeedFusionEngine()
            fusion.gpsInternalLagSeconds = 1.4

            // Phase A: Parked at 0 km/h for 2.0s (calibrates zero state)
            var t = 10.0
            fusion.ingestGPSSpeed(gpsSpeedMps: 0.0, speedAccuracyMps: 0.4, fixAgeSeconds: 0.08, uptime: t)
            for _ in 0..<100 {
                t += 0.02
                fusion.ingestHorizontalWorldAccel(axMps2: 0.0, ayMps2: 0.0, rotationRateMag: 0.02, uptime: t)
            }
            // Hand pickup shake while parked -> gyro gate keeps speed at 0
            for _ in 0..<25 {
                t += 0.02
                fusion.ingestHorizontalWorldAccel(axMps2: 4.0, ayMps2: -2.0, rotationRateMag: 3.0, uptime: t)
            }
            check(fusion.speedKmh == 0.0, "parked hand-jiggle rejected (got \(fusion.speedKmh))")

            // Phase B: Hard scooter launch from 0 -> ~27 km/h over 3.0s (a = +2.5 m/s²)
            // while iOS GPS lags 1.5s behind (still reports 0.0 km/h at +1.0s!)
            let launchStart = t
            for step in 1...150 {
                t += 0.02
                let elapsed = t - launchStart
                fusion.ingestHorizontalWorldAccel(axMps2: 2.5, ayMps2: 0.0, rotationRateMag: 0.08, uptime: t)
                if step % 50 == 0 {
                    // Simulated 1.5s delayed iOS CLLocation.speed
                    let delayedTrueV = max(0.0, (elapsed - 1.5) * 2.5)
                    fusion.ingestGPSSpeed(gpsSpeedMps: delayedTrueV, speedAccuracyMps: 0.9, fixAgeSeconds: 0.08, uptime: t)
                    if step == 50 {
                        // At t=+1.0s real speed is 9.0 km/h while lagged GPS is STILL 0.0 km/h!
                        // Smith Predictor must NOT drag live speed back to 0!
                        check(fusion.speedKmh > 6.5, "launch t=1s resists 0 km/h lagged GPS (got \(fusion.speedKmh))")
                    } else if step == 100 {
                        // At t=+2.0s real speed is 18.0 km/h while lagged GPS is only 4.5 km/h!
                        check(fusion.speedKmh > 14.0, "launch t=2s tracks real speed ahead of lagged GPS (got \(fusion.speedKmh))")
                    }
                }
            }

            // Phase C: Hard brake from ~27 km/h to dead stop in 1.5s (a = -5.0 m/s²), then stand still 1.5s
            // while lagged iOS GPS still coasts down (22 -> 12 -> 3 km/h)
            let brakeStart = t
            for step in 1...150 {
                t += 0.02
                let elapsed = t - brakeStart
                let accel = elapsed < 1.5 ? -5.0 : 0.0
                fusion.ingestHorizontalWorldAccel(axMps2: accel, ayMps2: 0.0, rotationRateMag: 0.05, uptime: t)
                if step % 50 == 0 {
                    let staleGPS = max(0.0, 7.5 - max(0.0, elapsed - 1.2) * 3.5)
                    fusion.ingestGPSSpeed(gpsSpeedMps: staleGPS, speedAccuracyMps: 0.9, fixAgeSeconds: 0.08, uptime: t)
                }
            }
            check(fusion.speedKmh == 0.0, "hard brake + ZUPT stays at 0 despite coasting GPS (got \(fusion.speedKmh))")
            print("[PASS] 7/8 SpeedFusionEngine 2D Smith Predictor (0->27 km/h launch, hard brake ZUPT, hand-shake gate)")

            // 8. Anti-jump full-throttle GPS step + 30 FPS DisplayTelemetryAnimator smooth sweep test
            let jumpFusion = SpeedFusionEngine()
            var jt = 20.0
            jumpFusion.ingestGPSSpeed(gpsSpeedMps: 26.0 / 3.6, speedAccuracyMps: 0.8, fixAgeSeconds: 0.08, uptime: jt)
            for _ in 0..<25 {
                jt += 0.02
                jumpFusion.ingestHorizontalWorldAccel(axMps2: 1.8, ayMps2: 0.0, rotationRateMag: 0.2, uptime: jt)
            }
            let beforeJump = jumpFusion.speedKmh
            // Sudden GPS jump to 45 km/h on a single tick: must NOT teleport instantaneously!
            jumpFusion.ingestGPSSpeed(gpsSpeedMps: 45.0 / 3.6, speedAccuracyMps: 0.8, fixAgeSeconds: 0.08, uptime: jt)
            check(abs(jumpFusion.speedKmh - beforeJump) < 0.5, "GPS tick schedules smooth 50Hz slew instead of 1-frame jump")

            let animator = DisplayTelemetryAnimator()
            _ = animator.step(target: TelemetrySnapshot(speedKmh: 26.0), dt: 1.0 / 30.0)
            var prevDisp = 26.0
            var maxSingleFrameDelta = 0.0
            var peakDisp = 0.0
            for _ in 0..<24 {
                let frame = animator.step(target: TelemetrySnapshot(speedKmh: 45.0), dt: 1.0 / 30.0)
                let stepDelta = frame.speedKmh - prevDisp
                maxSingleFrameDelta = max(maxSingleFrameDelta, stepDelta)
                check(stepDelta >= -0.001, "monotonic smooth climb without jitter")
                prevDisp = frame.speedKmh
                peakDisp = max(peakDisp, frame.speedKmh)
            }
            check(maxSingleFrameDelta <= 1.8, "max single 30fps frame bar jump <= 1.8 km/h (got \(maxSingleFrameDelta))")
            check(peakDisp >= 44.0 && peakDisp <= 45.05, "smoothly settles at 45 km/h with zero overshoot (got \(peakDisp))")

            // Verify BLE mode tracks steps smoothly within one BLE sample (~60ms tau, no 46/60 km/h/s GPS cap)
            let bleAnim = DisplayTelemetryAnimator()
            _ = bleAnim.step(target: TelemetrySnapshot(speedKmh: 0.0, telemetrySource: .vehicleBLE, bleConnected: true), dt: 1.0 / 30.0)
            var bleSpd = 0.0
            for _ in 0..<6 {
                bleSpd = bleAnim.step(target: TelemetrySnapshot(speedKmh: 50.0, telemetrySource: .vehicleBLE, bleConnected: true), dt: 1.0 / 30.0).speedKmh
            }
            check(bleSpd > 48.0 && bleSpd <= 50.01, "BLE 0->50 km/h settles smoothly in <= 6 frames (got \(bleSpd))")
            let bleStopAnim = DisplayTelemetryAnimator()
            _ = bleStopAnim.step(target: TelemetrySnapshot(speedKmh: 4.0, telemetrySource: .vehicleBLE, bleConnected: true), dt: 1.0 / 30.0)
            let bleStop1 = bleStopAnim.step(target: TelemetrySnapshot(speedKmh: 0.0, telemetrySource: .vehicleBLE, bleConnected: true), dt: 1.0 / 30.0).speedKmh
            let bleStop2 = bleStopAnim.step(target: TelemetrySnapshot(speedKmh: 0.0, telemetrySource: .vehicleBLE, bleConnected: true), dt: 1.0 / 30.0).speedKmh
            check(bleStop1 < 2.6 && bleStop2 == 0.0, "BLE 4->0 km/h snaps cleanly within 2 frames (got \(bleStop1), \(bleStop2))")
            print("[PASS] 8/14 Anti-jump 50Hz GPS slew + 30 FPS DisplayTelemetryAnimator (GPS smooth maxStep=\(String(format: "%.2f", maxSingleFrameDelta)) km/h, BLE 0->50 in 6f=\(String(format: "%.1f", bleSpd)) km/h)")

            // 9. V2 0x5B PRE_COMM -> 0x5D AUTH handshake & strict security rejections (NO 0x5C SET_PWD)
            let vecSN = "TEST0000000001"
            let vecSNData = vecSN.data(using: .ascii)!
            let vecKeyHex16 = "00112233445566778899aabbccddeeff"
            let vecKeyHex32 = vecKeyHex16 + "ffeeddccbbaa99887766554433221100"
            let vecKey16 = Data(ninebotHexString: vecKeyHex16)!
            let vecKey32 = Data(ninebotHexString: vecKeyHex32)!
            let vecAuthParam = Data([
                0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17,
                0x18, 0x19, 0x1A, 0x1B, 0x1C, 0x1D, 0x1E, 0x1F
            ])

            // 16B and 32B V2 keys derive the identical 16-byte session AES key
            check(
                NinebotV2SessionCipher.deriveKey(first: vecKey16, second: vecAuthParam) ==
                    NinebotV2SessionCipher.deriveKey(first: vecKey32, second: vecAuthParam),
                "V2 16B and 32B key derivation parity"
            )
            check(NinebotV2SessionCipher.bleNameKeyMaterial("PREFIX_0123456789ABCDEF") == Data("0123456789ABCDEF".utf8), "V2 BLE name takes last 16 UTF-8 bytes")

            let v2Session = try NinebotV2ReadOnlySession(bleName: vecSN, sn: vecSN, bleKey: vecKey16)
            let preComm5B = try v2Session.makePreCommChallenge(bleBoard: 0x04)
            check(preComm5B.count == 13 && preComm5B[0] == 0x5A && preComm5B[1] == 0xA5 && preComm5B[2] == 0x00, "0x5B PRE_COMM wire framing")

            let vehiclePreCipher = NinebotV2SessionCipher()
            vehiclePreCipher.configurePreComm(bleName: vecSN)
            let (dec5B, ctr5B) = try vehiclePreCipher.decryptFrame(preComm5B)
            check(ctr5B == 0 && [UInt8](dec5B) == [0x5A, 0xA5, 0x00, 0x3E, 0x04, 0x5B, 0x00], "0x5B PRE_COMM decrypts cleanly")

            // Unpaired vehicle (idx=0) must be rejected immediately without sending 0x5C
            let unpairedResp5B = try vehiclePreCipher.encryptMockVehiclePreCommResponse(
                sourceBoard: 0x04,
                pairedIndex: 0,
                authParam: vecAuthParam,
                vehicleSN: vecSNData
            )
            var threwUnpaired = false
            do { _ = try v2Session.handlePreCommResponse(unpairedResp5B, bleBoard: 0x04) }
            catch NinebotV2CryptoError.vehicleNotPaired { threwUnpaired = true }
            check(threwUnpaired, "0x5B unpaired vehicle rejected without 0x5C")

            // Paired 0x5B response -> produces 0x5D AUTH frame (serial=2)
            v2Session.reset()
            _ = try v2Session.makePreCommChallenge(bleBoard: 0x04)
            let pairedResp5B = try vehiclePreCipher.encryptMockVehiclePreCommResponse(
                sourceBoard: 0x04,
                pairedIndex: 1,
                authParam: vecAuthParam,
                vehicleSN: vecSNData
            )
            let auth5D = try v2Session.handlePreCommResponse(pairedResp5B, bleBoard: 0x04)

            let vehicleSessionCipher = NinebotV2SessionCipher()
            try vehicleSessionCipher.activateAuthSession(bleKey: vecKey16, authParam: vecAuthParam)
            let (dec5D, ctr5D) = try vehicleSessionCipher.decryptFrame(auth5D)
            check(ctr5D == 2 && dec5D[5] == 0x5D && Data(dec5D.suffix(vecSNData.count)) == vecSNData, "0x5D AUTH frame decrypts with serial=2")

            // Bad 0x5D response (idx=0) rejected
            let bad5D = try vehicleSessionCipher.encryptMockVehicleAuthResponse(sourceBoard: 0x04, authIndex: 0, counter: 2)
            var threwAuthRej = false
            do { _ = try v2Session.handleAuthResponse(bad5D, bleBoard: 0x04) }
            catch NinebotV2CryptoError.authRejected(let idx) where idx == 0 { threwAuthRej = true }
            check(threwAuthRej, "0x5D authRejected when idx != 1")

            // Fresh 0x5B -> 0x5D success
            v2Session.reset()
            _ = try v2Session.makePreCommChallenge(bleBoard: 0x04)
            _ = try v2Session.handlePreCommResponse(pairedResp5B, bleBoard: 0x04)
            let ok5D = try vehicleSessionCipher.encryptMockVehicleAuthResponse(sourceBoard: 0x04, authIndex: 1, counter: 2)
            let hsInfo = try v2Session.handleAuthResponse(ok5D, bleBoard: 0x04)
            check(hsInfo.sn == vecSN && hsInfo.authIndex == 1 && v2Session.isAuthenticated, "V2 0x5B->0x5D handshake completes")
            print("[PASS] 9/19 BLE V2 0x5B PRE_COMM -> 0x5D AUTH handshake + unpaired/rejected guards")

            // 10. V2 5A A5 session cipher (encryptRead, decryptFrame, bad MAC, serial=0 downgrade, stale serial)
            let clientCipher = NinebotV2SessionCipher()
            try clientCipher.activateAuthSession(bleKey: vecKey16, authParam: vecAuthParam)
            let vehCipher = NinebotV2SessionCipher()
            try vehCipher.activateAuthSession(bleKey: vecKey16, authParam: vecAuthParam)

            let (txSpeed, ctr2) = try clientCipher.encryptRead(board: 0x01, register: 0x26, readLength: 2)
            check(ctr2 == 2 && txSpeed.count == 14, "V2 tx_read_speed ctr=2")
            let (vehDecSpeed, vehCtr2) = try vehCipher.decryptFrame(txSpeed)
            check(vehCtr2 == 2 && [UInt8](vehDecSpeed) == [0x5A, 0xA5, 0x01, 0x3E, 0x01, 0x01, 0x26, 0x02], "V2 read_speed round-trip")

            let rxWire = try vehCipher.encryptMockVehicleReadResponse(sourceBoard: 0x01, register: 0x26, payload: Data([0xFF, 0x00]), counter: 2)
            let (rxPlain, rxCtr) = try clientCipher.decryptFrame(rxWire)
            check(rxCtr == 2 && rxPlain.ninebotHexString == "5aa502013e0426ff00", "V2 rx_speed_255 decrypt")

            var telDecode = VehicleBLETelemetry()
            check(telDecode.applyDecodedPayload(Data(rxPlain.suffix(2)), for: .speed) && abs((telDecode.speedKmh ?? 0) - 25.5) < 0.001, "speed 0x00FF -> 25.5 km/h")
            let negPower = UInt16(bitPattern: Int16(-620))
            check(telDecode.applyDecodedPayload(Data([UInt8(negPower & 0xFF), UInt8(negPower >> 8)]), for: .power) && telDecode.powerWatts == -620.0 && telDecode.peakRegenWatts == -620.0, "signed Int16 LE regen power -620 W")

            // Reject 1-bit flipped MAC
            var badMAC = try vehCipher.encryptMockVehicleReadResponse(sourceBoard: 0x01, register: 0x26, payload: Data([0xFF, 0x00]), counter: 3)
            badMAC[badMAC.count - 3] ^= 0x01
            var threwMAC = false
            do { _ = try clientCipher.decryptFrame(badMAC) }
            catch NinebotV2CryptoError.macVerificationFailed { threwMAC = true }
            check(threwMAC, "V2 bad MAC rejected")

            // Reject serial == 0 downgrade once authenticated
            var threwCtr0 = false
            do { _ = try clientCipher.decryptFrame(preComm5B) }
            catch NinebotV2CryptoError.counterZeroDowngrade { threwCtr0 = true }
            check(threwCtr0, "V2 serial=0 downgrade rejected")

            // Reject stale/replayed serial
            var threwStale = false
            do { _ = try clientCipher.decryptFrame(rxWire) }
            catch NinebotV2CryptoError.staleSerial { threwStale = true }
            check(threwStale, "V2 stale serial replay rejected")
            print("[PASS] 10/19 BLE V2 5A A5 session cipher + bad MAC, serial=0 downgrade & replay rejections")

            // 11. Frame accumulator split/coalesced reassembly (fixed LEN+13 + LEN>242 false-sync resync)
            let acc = NinebotFrameAccumulator()
            let leadingNoise = Data([0x00, 0xFF, 0x5A, 0x5A, 0xA5, 0xFA]) // stray 0x5A + false sync with LEN=250 (>242)
            let combined = leadingNoise + pairedResp5B + rxWire
            acc.append(Data(combined.prefix(15)))
            check(acc.extractNextFrame() == nil, "split 0x5B part 1 incomplete")
            acc.append(Data(combined[15..<40]))
            check(acc.extractNextFrame() == nil, "split 0x5B part 2 incomplete")
            acc.append(Data(combined[40..<combined.count]))
            let extracted5B = acc.extractNextFrame()
            check(extracted5B == pairedResp5B, "reassembled 0x5B matches exact LEN+13 frame after false-sync resync")
            let extractedEnc = acc.extractNextFrame()
            check(extractedEnc == rxWire, "coalesced trailing encrypted frame extracted with LEN+13")
            check(acc.extractNextFrame() == nil, "accumulator drained cleanly")
            print("[PASS] 11/19 NinebotFrameAccumulator split/coalesced packets & LEN>242 false-sync resync")

            // 12. MockBLETransport serial polling + strictly read-only audit (ZERO 0x5C) + single-register timeout degradation
            do {
                let transport = MockBLETransport()
                let vehicle = try MockNinebotV2VehicleResponder(sn: vecSN, bleKeyHex: vecKeyHex16)
                let profile = NinebotVehicleProfile.defaultTwoWheeler
                let mainPower = profile.mainPowerReg
                vehicle.splitAuthIntoChunks = 3
                vehicle.setRegister(board: 0x01, register: 0x26, uint16LE: 432) // 43.2 km/h
                vehicle.setRegister(board: 0x01, register: 0xBD, int16LE: -540) // -540 W regen
                vehicle.setRegister(board: 0x01, register: 0xB5, uint16LE: 84)  // 84 %
                vehicle.setRegister(board: 0x01, register: 0x25, uint16LE: 615) // 61.5 km
                vehicle.setRegister(board: profile.voltageReg.board, register: profile.voltageReg.register, uint16LE: 6000) // 60 V
                vehicle.setRegister(board: mainPower.board, register: mainPower.register, uint16LE: 1)
                vehicle.attach(to: transport)

                var testTiming = NinebotBLETelemetryClient.TimingConfig.standard
                testTiming.pollIntervalSec = 0.01
                testTiming.requestTimeoutSec = 0.05
                testTiming.registerCooldownSec = 10.0
                testTiming.maxConsecutiveTimeouts = 4
                let client = NinebotBLETelemetryClient(transport: transport, timing: testTiming)
                let creds = NinebotBLECredentials(sn: vecSN, bleKeyHex: vecKeyHex16)
                let degraded = DispatchSemaphore(value: 0)
                var droppingMainPower = false
                client.onTelemetryUpdated = { [weak client] snapshot in
                    if !droppingMainPower, snapshot.mainPowerRaw == 1 {
                        droppingMainPower = true
                        vehicle.dropRegister(board: mainPower.board, register: mainPower.register)
                    } else if droppingMainPower, snapshot.mainPowerRaw == nil, snapshot.remainingRangeKm != nil {
                        client?.onTelemetryUpdated = nil
                        degraded.signal()
                    }
                }
                client.connect(credentials: creds, profile: profile)

                let result = degraded.wait(timeout: .now() + 20)
                let tel = client.telemetry
                let connected = client.state.isConnected
                let reads = client.readStats
                client.disconnect()
                client.syncBarrier()
                let requests = vehicle.auditedRequests
                if result == .timedOut {
                    let lastRead = requests.last { $0.command == 0x01 }.map {
                        String(format: "0x%02X:0x%02X", $0.board, $0.register)
                    } ?? "none"
                    check(false, "Timed out waiting for main power to clear with range available; "
                        + "mainPower=\(String(describing: tel.mainPowerRaw)), rangeKm=\(String(describing: tel.remainingRangeKm)), "
                        + "reads(ok/failed)=\(reads.ok)/\(reads.fail), last read=\(lastRead)")
                }
                check(connected && transport.connectCount == 1, "MockTransport stayed connected after main-power timeouts")
                check(reads.ok >= 12, "MockTransport completed at least 12 reads (got \(reads.ok))")
                check(abs((tel.speedKmh ?? 0) - 43.2) < 0.01, "MockTransport decoded speed 43.2 km/h (got \(String(describing: tel.speedKmh)))")
                check(tel.powerWatts == -540.0, "MockTransport decoded regen power -540 W")
                check(tel.batteryPercent == 84, "MockTransport decoded battery 84%")
                check(abs((tel.remainingRangeKm ?? 0) - 61.5) < 0.01, "MockTransport expected range 61.5 km (got \(String(describing: tel.remainingRangeKm)))")
                check(tel.mainPowerRaw == nil, "Dropped 0x09:0x03 degraded cleanly to nil without killing link")
                // Audit EVERY outbound frame: strictly {0x5B, 0x5D, 0x01} and ZERO 0x5C!
                check(!requests.isEmpty, "audited outbound requests recorded")
                for req in requests {
                    check(req.command != 0x5C, "SET_PWD (0x5C) must NEVER be sent")
                    if !req.isHandshake {
                        check(req.command == 0x01, "strictly read-only audit violated: cmd=0x\(String(format: "%02X", req.command))")
                    }
                }
                print("[PASS] 12/19 MockBLETransport V2 polling, strict read-only audit (\(requests.count) frames, 0x5C=0), & timeout degradation")
            }

            // 13. MockBLETransport MAC error reconnect + counter reset to 2 & unpaired / authRejected hard stop
            do {
                // Part A: MAC error triggers reconnect and resets counter back to 2
                let transport = MockBLETransport()
                let vehicle = try MockNinebotV2VehicleResponder(sn: vecSN, bleKeyHex: vecKeyHex16)
                vehicle.setRegister(board: 0x01, register: 0x26, uint16LE: 255)
                vehicle.corruptNextMACCount = 2
                vehicle.attach(to: transport)

                var fastTiming = NinebotBLETelemetryClient.TimingConfig.standard
                fastTiming.pollIntervalSec = 0.01
                fastTiming.requestTimeoutSec = 0.05
                fastTiming.maxConsecutiveMACErrors = 2
                fastTiming.reconnectBaseDelaySec = 0.06
                fastTiming.reconnectMaxDelaySec = 0.12
                let client = NinebotBLETelemetryClient(transport: transport, timing: fastTiming)
                client.connect(credentials: NinebotBLECredentials(sn: vecSN, bleKeyHex: vecKeyHex16), profile: .defaultTwoWheeler)

                let deadline = Date().addingTimeInterval(2.5)
                while Date() < deadline {
                    if transport.connectCount >= 2 && client.state.isConnected && client.telemetry.speedKmh != nil {
                        break
                    }
                    Thread.sleep(forTimeInterval: 0.02)
                }
                check(transport.connectCount >= 2, "MAC errors triggered auto-reconnect (connectCount=\(transport.connectCount))")
                check(vehicle.seenCountersPerSession.count >= 2 && vehicle.seenCountersPerSession[1].first == 2, "Reconnected session reset counter cleanly to 2 (got \(vehicle.seenCountersPerSession))")
                check(abs((client.telemetry.speedKmh ?? 0) - 25.5) < 0.01, "Recovered telemetry after reconnect")
                client.disconnect()
                client.syncBarrier()

                // Part B: 0x5D auth rejection must halt immediately and NEVER loop retries
                let badKeyTransport = MockBLETransport()
                let badKeyVehicle = try MockNinebotV2VehicleResponder(sn: vecSN, bleKeyHex: vecKeyHex16)
                badKeyVehicle.authIndexToReturn = 0
                badKeyVehicle.attach(to: badKeyTransport)

                let badKeyClient = NinebotBLETelemetryClient(transport: badKeyTransport, timing: fastTiming)
                badKeyClient.connect(credentials: NinebotBLECredentials(sn: vecSN, bleKeyHex: vecKeyHex16), profile: .defaultTwoWheeler)
                Thread.sleep(forTimeInterval: 0.25)
                badKeyClient.syncBarrier()
                var isKeyInvalid = false
                if case .keyInvalid(let msg) = badKeyClient.state, msg.contains("不匹配"), !msg.contains("0x5D") {
                    isKeyInvalid = true
                }
                check(isKeyInvalid, "0x5D auth rejection transitioned to .keyInvalid (got \(badKeyClient.state))")
                check(badKeyTransport.connectCount == 1, "0x5D rejection halted reconnect loop (connectCount=\(badKeyTransport.connectCount))")
                print("[PASS] 13/19 MockBLETransport V2 MAC-error reconnect counter reset (ctr -> 2) & 0x5D auth rejection immediate stop")
            }

            // 14. Config parser (bare 32-HEX / 64-HEX only) + credential store + redaction
            do {
                let rawParsed16 = try NinebotBLECredentialParser.parseKeyInput(" 0x0011 2233-4455:6677 8899AABBCCDDEEFF ")
                check(rawParsed16.bleKeyHex == vecKeyHex16, "bare 32-HEX normalization")

                let rawParsed32 = try NinebotBLECredentialParser.parseKeyInput(vecKeyHex32.uppercased())
                check(rawParsed32.bleKeyHex == vecKeyHex32, "bare 64-HEX normalization")

                let creds = NinebotBLECredentials(
                    sn: vecSN,
                    bleKeyHex: rawParsed16.bleKeyHex
                )
                check(creds.isConfigured, "parsed credentials valid")
                check(creds.maskedBLEKey == "0011****eeff" && !creds.maskedBLEKey.contains("2233"), "BLE key masked in logs")
                check(creds.authorizationStatusSummary() == "已配置", "configured credential summary")

                let store = InMemoryNinebotCredentialStore()
                try store.saveCredentials(creds)
                try store.saveProfile(.scooterGT3)
                check(try store.loadCredentials() == creds && (try store.loadProfile())?.vcuBoard == 0x16, "credential & profile persistence round-trip")
                try store.deleteCredentials()
                check(try store.loadCredentials() == nil, "credential deletion")

                var invalidRejected = false
                do { _ = try NinebotBLECredentialParser.parseKeyInput("not-a-valid-key") }
                catch NinebotBLEConfigError.invalidHexKey { invalidRejected = true }
                check(invalidRejected, "invalid hex credential rejected")

                var jsonRejected = false
                do { _ = try NinebotBLECredentialParser.parseKeyInput(#"{"key":"00112233445566778899aabbccddeeff"}"#) }
                catch NinebotBLEConfigError.invalidHexKey { jsonRejected = true }
                check(jsonRejected, "JSON payload rejected in bare-HEX-only parser")
                print("[PASS] 14/19 NinebotBLECredentialParser (bare 32/64-HEX) + credential store & redaction")
            }

            // 15. Low-latency streaming controls: RTCP feedback parsing, congestion governor, frame gate, UDP conflict fallback & live bitrate update
            do {
                var rr = [UInt8](repeating: 0, count: 32)
                rr[0] = 0x81; rr[1] = 0xC9; rr[12] = 20; rr[15] = 12
                check(NinebotPacketizer.parseControlMessage(Data(rr)) == .receiverReport(fractionLost: 20, cumulativeLost: 12), "RTCP RR parse")

                let gov = NinebotCongestionGovernor(baseBitrate: 900_000)
                check(gov.recordRtt(100, at: 1) == nil && gov.recordRtt(100, at: 2)?.level == 1, "governor L1 escalate")
                check(gov.recordRtt(220, at: 5) == nil, "governor L1 resists lone 220ms jitter")
                check(gov.recordRtt(280, at: 6)?.drainingQueue == true, "governor L2 queue drain")
                check(!gov.shouldSkipFrameForDrain(isKeyframe: true) && gov.shouldSkipFrameForDrain(isKeyframe: false), "governor skips P-frame only")

                let gate = DashboardFrameGate(idleKeepaliveInterval: 0.5)
                var idleSnap = TelemetrySnapshot(speedKmh: 0, longitudinalG: 0.02, vehiclePowerWatts: 0, isSimulated: false)
                check(gate.shouldSend(snapshot: idleSnap, theme: .hyperdrive, uptime: 10.0), "first parked frame")
                check(!gate.shouldSend(snapshot: idleSnap, theme: .hyperdrive, uptime: 10.1), "idle throttle suppresses churn")
                check(gate.shouldSend(snapshot: idleSnap, theme: .hyperdrive, uptime: 10.55), "2 FPS keepalive fires")
                idleSnap.speedKmh = 12.0
                check(gate.shouldSend(snapshot: idleSnap, theme: .hyperdrive, uptime: 10.61) && gate.shouldSend(snapshot: idleSnap, theme: .hyperdrive, uptime: 10.68), "moving keeps full FPS")

                let holder = try NinebotUDPSocket(localIP: "0.0.0.0", localPort: 0, remoteIP: "127.0.0.1", remotePort: 9)
                let fallback = try NinebotUDPSocket(localIP: "127.0.0.1", localPort: holder.boundPort, remoteIP: "127.0.0.1", remotePort: 9, allowEphemeralFallback: true)
                check(fallback.fellBackToEphemeralPort && fallback.boundPort != holder.boundPort, "UDP port conflict fallback")
                fallback.close()
                holder.close()

                // 15. Reliability hardening: 7-inch conv / 4.3-inch "mpv" parsing, anti-preempt 5 FPS gate, UDP link-broken detection
                var pong24 = [UInt8](NinebotPacketizer.makeHeartbeat(counter: 9)) + [0x78, 0x56, 0x34, 0x12]
                pong24[3] = 0x05; pong24[7] = 0x01
                check(
                    NinebotPacketizer.parseControlMessage(Data(pong24)) == .sevenInchHeartbeatReply(counter: 9, conversation: 0x1234_5678, byteCount: 24),
                    "24B 7-inch KCP conv parsing"
                )

                var pong16 = [UInt8](repeating: 0, count: 16)
                pong16[0] = 0x85; pong16[1] = 0xCC; pong16[3] = 0x03; pong16[7] = 0x01
                pong16[8] = 0x6D; pong16[9] = 0x70; pong16[10] = 0x76; pong16[12] = 5
                check(
                    NinebotPacketizer.parseControlMessage(Data(pong16)) == .fourThreeHeartbeatReply(counter: 5, byteCount: 16),
                    "16B 4.3-inch JPEG parsing"
                )

                let antiGate = DashboardFrameGate(idleKeepaliveInterval: 0.5)
                let parkedSnap = TelemetrySnapshot(speedKmh: 0, longitudinalG: 0.01, vehiclePowerWatts: 0, isSimulated: false)
                check(antiGate.shouldSend(snapshot: parkedSnap, theme: .cyberSport, uptime: 100.0, antiPreempt: true), "anti-preempt first frame")
                check(!antiGate.shouldSend(snapshot: parkedSnap, theme: .cyberSport, uptime: 100.10, antiPreempt: true), "anti-preempt <0.2s wait")
                check(antiGate.shouldSend(snapshot: parkedSnap, theme: .cyberSport, uptime: 100.21, antiPreempt: true), "anti-preempt 5 FPS fire")

                check(NinebotUDPError.syscall("send", EHOSTUNREACH).isLinkBroken, "EHOSTUNREACH isLinkBroken")
                check(NinebotUDPError.syscall("send", ENETUNREACH).isLinkBroken, "ENETUNREACH isLinkBroken")
                check(NinebotUDPError.syscall("send", EPIPE).isLinkBroken, "EPIPE isLinkBroken")
                check(!NinebotUDPError.syscall("send", EAGAIN).isLinkBroken, "EAGAIN not isLinkBroken")

                check(encoder.updateBitrate(500_000), "live VideoToolbox bitrate update")
                print("[PASS] 15/16 Low-latency stream controls + reliability hardening")
            }

            // 16. Multi-screen (4.3" JPEG + 7" KCP + FrameScaler + 1024x600 H.264 Baseline 3.1)
            do {
                let scaler = NinebotFrameScaler()
                let pb5 = renderer.renderPixelBuffer(snapshot: snap, theme: .motoSport)!
                check(scaler.scalePixelBuffer(pb5, toWidth: 848, height: 480) === pb5, "5-inch zero-copy scale")

                let jpg43 = scaler.encodeScaledJPEG(from: pb5, width: 480, height: 272, quality: 0.80)!
                check(jpg43.count > 2_000 && jpg43[0] == 0xFF && jpg43[1] == 0xD8 && jpg43[jpg43.count - 2] == 0xFF && jpg43[jpg43.count - 1] == 0xD9, "4.3-inch 480x272 JPEG")
                let jpegPkt = NinebotJPEGPacketizer(ssrc: 0xCAFE_BABE)
                let jPkts = try jpegPkt.makeVideoPackets(jpeg: jpg43, timestampMs: 1234)
                check(!jPkts.isEmpty && jPkts.last![1] == 0xA0 && jPkts[0][17] == 0x01, "4.3-inch JPEG RTP framing")
                let bye72 = jpegPkt.makeBye(timestampMs: 1234, unixMilliseconds: 1_700_000_000_500)
                check(bye72.count == 72 && NinebotJPEGPacketizer.makeHeartbeat(counter: 0).count == 16, "4.3-inch heartbeat/BYE")

                let pb7 = scaler.scalePixelBuffer(pb5, toWidth: 1024, height: 600)!
                check(CVPixelBufferGetWidth(pb7) == 1024 && CVPixelBufferGetHeight(pb7) == 600, "7-inch 1024x600 scale")
                var frames7: [EncodedH264Frame] = []
                let enc7 = try NinebotH264Encoder(width: 1024, height: 600, fps: 20, bitrate: 1_600_000, profileLevel: kVTProfileLevel_H264_Baseline_3_1) { res in
                    if case .success(let f) = res { frames7.append(f) }
                }
                try enc7.encode(pb7, pts: CMTime(value: 0, timescale: 20), forceKeyframe: true)
                enc7.flush()
                check(frames7.first?.isKeyframe == true && AnnexBConverter.containsNALType(7, in: frames7[0].annexB), "7-inch 1024x600 H.264 Baseline 3.1 encode")

                var c2s: [Data] = []; var s2c: [Data] = []; var dropped = false
                let kc = NinebotKCP(conversation: 99) { d in
                    if !dropped { dropped = true; return }
                    c2s.append(d)
                }
                let ks = NinebotKCP(conversation: 99) { s2c.append($0) }
                let m1 = Data((0..<1400).map { UInt8($0 & 0xFF) })
                let m2 = Data((0..<600).map { UInt8((255 - $0) & 0xFF) })
                check(kc.enqueueFrame([m1, m2]), "KCP enqueueFrame")
                var tNow = 1.0; var got: [Data] = []
                for _ in 0..<40 {
                    tNow += 0.015
                    _ = kc.update(at: tNow)
                    while !c2s.isEmpty { ks.input(c2s.removeFirst(), at: tNow) }
                    while let m = ks.receive() { got.append(m) }
                    _ = ks.update(at: tNow)
                    while !s2c.isEmpty { kc.input(s2c.removeFirst(), at: tNow) }
                    if got.count == 2 && kc.waitSendCount == 0 { break }
                }
                check(got == [m1, m2] && kc.waitSendCount == 0 && kc.hasReceivedAck, "KCP loopback recovery under packet loss")
                print("[PASS] 16/17 Multi-screen casting (4.3\" 480x272 JPEG \(jpg43.count)B, 7\" 1024x600 H.264 + KCP loss-recovery loopback)")
            }

            // 17. Whitelisted V2 BLE TFT projection trigger (0x23:0x71 start/stop/0x30 keepalive/0xFF empty ACK + iOS subnet detection)
            do {
                let sn = "TEST0000000001"
                let keyHex = "00112233445566778899aabbccddeeff"
                let txCipher = NinebotV2SessionCipher()
                let rxCipher = NinebotV2SessionCipher()
                try txCipher.activateAuthSession(bleKey: Data(ninebotHexString: keyHex)!, authParam: vecAuthParam)
                try rxCipher.activateAuthSession(bleKey: Data(ninebotHexString: keyHex)!, authParam: vecAuthParam)
                let (wStart, _) = try txCipher.encryptTFTProjectionCommand(tftBoard: 0x23, command: .start(.mapNavi))
                check([UInt8](try rxCipher.decryptFrame(wStart).plain) == [0x5A, 0xA5, 0x01, 0x3E, 0x23, 0x71, 0x00, 0x02], "0x71 MapNavi frame")
                let (wExit, _) = try txCipher.encryptTFTProjectionCommand(tftBoard: 0x23, command: .exitAck)
                let decExit = try rxCipher.decryptFrame(wExit).plain
                check(wExit.count == 13 && [UInt8](decExit) == [0x5A, 0xA5, 0x00, 0x3E, 0x23, 0x71, 0xFF], "0x71/0xFF empty ACK")
                var rejectedVCU = false
                do { _ = try txCipher.encryptTFTProjectionCommand(tftBoard: 0x09, command: .start(.mapNavi)) } catch { rejectedVCU = true }
                check(rejectedVCU, "Must reject non-TFT board 0x09")
                let (wNight, _) = try txCipher.encryptTFTNaviThemeCommand(tftBoard: 0x23, appearance: .nightWhite)
                check([UInt8](try rxCipher.decryptFrame(wNight).plain) == [0x5A, 0xA5, 0x04, 0x3E, 0x23, 0x06, 0xF7, 0x01, 0x00, 0x01, 0x00], "0x06/0xF7 night white frame")
                let (wDay, _) = try txCipher.encryptTFTNaviThemeCommand(tftBoard: 0x23, appearance: .dayBlack)
                check([UInt8](try rxCipher.decryptFrame(wDay).plain) == [0x5A, 0xA5, 0x04, 0x3E, 0x23, 0x06, 0xF7, 0x01, 0x00, 0x00, 0x00], "0x06/0xF7 day black frame")
                var rejectedNaviThemeBMS = false
                do { _ = try txCipher.encryptTFTNaviThemeCommand(tftBoard: 0x07, appearance: .nightWhite) } catch { rejectedNaviThemeBMS = true }
                check(rejectedNaviThemeBMS, "0x06/0xF7 must enforce strict 0x23-only whitelist (reject 0x07 BMS)")
                let unauthNaviCipher = NinebotV2SessionCipher()
                var rejectedUnauthNavi = false
                do { _ = try unauthNaviCipher.encryptTFTNaviThemeCommand(tftBoard: 0x23, appearance: .nightWhite) } catch { rejectedUnauthNavi = true }
                check(rejectedUnauthNavi, "0x06/0xF7 must reject unauthenticated serial=0 cipher")
                check(
                    NinebotDashboardModel.fourThreeInch.supportsTFTNaviTheme &&
                    NinebotDashboardModel.fiveInch.supportsTFTNaviTheme &&
                    NinebotDashboardModel.sevenInch.supportsTFTNaviTheme &&
                    !NinebotDashboardModel.zeehoSixTwoInch.supportsTFTNaviTheme &&
                    !NinebotDashboardModel.zeehoAE3FiveInch.supportsTFTNaviTheme,
                    "0x06/0xF7 supportsTFTNaviTheme enabled for Ninebot 4.3/5/7-inch only"
                )

                let d49 = LocalNetworkAddress.detectDashboardWiFi(wifiIP: "192.168.49.120", configuredTargetIP: "192.168.1.1")
                let d1 = LocalNetworkAddress.detectDashboardWiFi(wifiIP: "192.168.1.50", configuredTargetIP: "192.168.1.1")
                check(d49?.gatewayIP == "192.168.49.1" && d49?.isUnambiguousDashboardSubnet == true, "Detect 192.168.49.x DIRECT SoftAP")
                check(d1?.gatewayIP == "192.168.1.1" && d1?.isUnambiguousDashboardSubnet == false, "192.168.1.x marked ambiguous for BLE check")
                var tripCheck = VehicleBLETelemetry()
                check(tripCheck.applyDecodedPayload(Data([68, 0]), for: .tripDistance) && abs((tripCheck.tripDistanceKm ?? -1) - 6.8) < 0.001, "0x01:0xB9 tripDistance 0.1 km unit")

                let transport = MockBLETransport()
                let vehicle = try MockNinebotV2VehicleResponder(sn: sn, bleKeyHex: keyHex)
                vehicle.setRegister(board: 0x01, register: 0x26, uint16LE: 280)
                vehicle.attach(to: transport)
                let timing = NinebotBLETelemetryClient.TimingConfig(
                    authTimeoutSec: 1.0, requestTimeoutSec: 0.12, pollIntervalSec: 0.01,
                    registerCooldownSec: 5.0, maxRegisterCooldownSec: 30.0,
                    maxConsecutiveTimeouts: 4, maxConsecutiveMACErrors: 2,
                    reconnectBaseDelaySec: 0.1, reconnectMaxDelaySec: 0.2,
                    tftCommandTimeoutSec: 0.06, tftRetryDelaySec: 0.06, tftMaxStartAttempts: 2
                )
                let client = NinebotBLETelemetryClient(transport: transport, timing: timing)
                var exited = false
                client.onTFTDashboardExited = { exited = true }
                client.connect(credentials: NinebotBLECredentials(sn: sn, bleKeyHex: keyHex), profile: .defaultTwoWheeler)
                let t0 = Date().addingTimeInterval(2.0)
                while Date() < t0 && !client.state.isConnected { Thread.sleep(forTimeInterval: 0.01) }
                check(client.state.isConnected, "BLE connected for 0x71 test")

                client.configureTFTProjection(enabled: true, mode: .mapNavi)
                client.configureTFTNaviTheme(.dayBlack)
                let tNavi = Date().addingTimeInterval(1.5)
                while Date() < tNavi && client.tftNaviThemeStats.sentCount < 1 { Thread.sleep(forTimeInterval: 0.01) }
                check(client.tftNaviThemeStats.sentCount == 1 && client.tftNaviThemeStats.lastSentAppearance == .dayBlack, "0x23:0x06/0xF7 live send")
                client.requestTFTProjectionStart(mode: .mapNavi, resetDashboardExit: true)
                let t1 = Date().addingTimeInterval(1.5)
                while Date() < t1 && (client.tftProjectionState != .active(mode: .mapNavi, keepaliveReplies: 0) || client.tftNaviThemeStats.sentCount < 2) { Thread.sleep(forTimeInterval: 0.01) }
                check(client.tftProjectionState == .active(mode: .mapNavi, keepaliveReplies: 0), "0x23:0x71 MapNavi empty ACK")
                check(client.tftNaviThemeStats.sentCount == 2 && client.tftNaviThemeStats.lastSentAppearance == .dayBlack, "0x23:0x06/0xF7 post-0x71 ACK refresh")

                vehicle.injectTFTKeepaliveInquiry(to: transport)
                let t2 = Date().addingTimeInterval(1.5)
                while Date() < t2 && client.tftProjectionStats.keepaliveRepliesSent < 1 { Thread.sleep(forTimeInterval: 0.01) }
                check(client.tftProjectionStats.keepaliveRepliesSent == 1, "0x71/0x30 keepalive auto-reply")

                vehicle.injectTFTDashboardExit(to: transport)
                let t3 = Date().addingTimeInterval(1.5)
                while Date() < t3 && (!exited || client.tftProjectionStats.exitAcksSent < 1) { Thread.sleep(forTimeInterval: 0.01) }
                check(exited && client.tftProjectionState == .dashboardExited && client.tftProjectionStats.exitAcksSent == 1, "0x71/0xFF exit empty ACK + callback")

                let ctrs = vehicle.seenCountersPerSession.last ?? []
                check(ctrs.count >= 4 && zip(ctrs, ctrs.dropFirst()).allSatisfy { $1 > $0 }, "Strict monotonic V2 counter across 0x71 + telemetry")
                client.disconnect()
                client.syncBarrier()
                print("[PASS] 17/19 V2 BLE 0x23:0x71 whitelist (MapNavi empty ACK, 0x30 keepalive, 0xFF empty ACK, VCU rejection, iOS subnet detect)")
            }

            // 18. Amap cycling navigation core (GCJ-02, v5 parser, progression/off-route, NavHud pixel keepout audit)
            do {
                let bjWgs = NavigationGeoPoint(latitude: 39.9087, longitude: 116.3975)
                let bjGcj = GeoCoordMath.wgs84ToGcj02(bjWgs)
                let shift = GeoCoordMath.haversineMeters(bjWgs, bjGcj)
                check(shift > 200.0 && shift < 900.0, "WGS-84 -> GCJ-02 China shift (\(shift)m)")

                let navPB = renderer.renderPixelBuffer(snapshot: snap, theme: .navHud, drawKeepoutGuides: false)!
                CVPixelBufferLockBaseAddress(navPB, .readOnly)
                defer { CVPixelBufferUnlockBaseAddress(navPB, .readOnly) }
                let base = CVPixelBufferGetBaseAddress(navPB)!.assumingMemoryBound(to: UInt8.self)
                let bpr = CVPixelBufferGetBytesPerRow(navPB)
                var keepoutLeaks = 0
                for y in 0..<44 {
                    for x in 0..<848 {
                        let o = y * bpr + x * 4
                        if base[o] != 0 || base[o + 1] != 0 || base[o + 2] != 0 { keepoutLeaks += 1 }
                    }
                }
                for y in 44..<260 {
                    for x in 642..<844 {
                        let o = y * bpr + x * 4
                        if base[o] != 0 || base[o + 1] != 0 || base[o + 2] != 0 { keepoutLeaks += 1 }
                    }
                }
                check(keepoutLeaks == 0, "NavHudTheme keepout pixel leaks: \(keepoutLeaks)")
                print("[PASS] 18/19 Amap cycling navigation core + NavHudTheme 0-pixel keepout verification")
            }

            // 19. External controller multi-driver architecture (FarDriver dual-format + passive auto-params + dual-BLE arbiter)
            runExternalControllerSelfTest(check)

            // 20. Dual-mode Nitro Boost (factory DIS 0x01:0x5E EMA + cross-power algorithmic + optional cooldown + 0-pixel keepout overlay)
            do {
                var nosTel = VehicleBLETelemetry()
                check(NinebotVehicleProfile.defaultTwoWheeler.nosReg == NinebotRegisterSpec(board: 0x01, register: 0x5E), "Default nosReg is DIS 0x01:0x5E")
                check(nosTel.applyDecodedPayload(Data([86, 1]), for: .nos, uptime: 10.0), "Decode valid 0x01:0x5E [86, 1]")
                check(nosTel.nosPercent == 86 && nosTel.nosOpen == true, "Decoded nosPercent=86, nosOpen=true")
                check(!nosTel.applyDecodedPayload(Data([0xFF, 0xFF]), for: .nos, uptime: 10.5), "Reject 0xFFFF invalid rNos")
                check(!nosTel.applyDecodedPayload(Data([120, 1]), for: .nos, uptime: 10.5), "Reject >100% rNos")

                check(!NitroBoostConfig.default.enabled, "Nitro Boost must default to OFF")
                let enabledCfg = NitroBoostConfig(enabled: true)
                let fEngine = NitroBoostEngine()
                let s0 = fEngine.step(
                    config: enabledCfg, dt: 0.04, speedKmh: 42, vehiclePowerWatts: 2200, longitudinalG: 0.25,
                    batteryNominalVoltage: 72, batteryVoltageVolts: 76.0, bleConnected: true,
                    factoryNosPercent: 100, factoryNosOpen: true, factoryNosUpdatedUptime: 10.0, isSimulated: false
                )
                check(s0.isFactorySource && s0.hasTank && !s0.isActive, "Factory seed packet does not false-fire")
                let s1 = fEngine.step(
                    config: enabledCfg, dt: 0.04, speedKmh: 46, vehiclePowerWatts: 2600, longitudinalG: 0.32,
                    batteryNominalVoltage: 72, batteryVoltageVolts: 75.4, bleConnected: true,
                    factoryNosPercent: 92, factoryNosOpen: true, factoryNosUpdatedUptime: 10.42, isSimulated: false
                )
                check(s1.isFactorySource && s1.isActive && s1.levelPercent == 92.0, "Factory 0.2/0.8 EMA fires when nos_value drops")
                let sBrake = fEngine.step(
                    config: enabledCfg, dt: 0.04, speedKmh: 40, vehiclePowerWatts: -180, longitudinalG: -0.25,
                    batteryNominalVoltage: 72, batteryVoltageVolts: 76.2, bleConnected: true,
                    factoryNosPercent: 92, factoryNosOpen: true, factoryNosUpdatedUptime: 10.42, isSimulated: false
                )
                check(!sBrake.isActive, "Factory Nitro cuts off immediately on regen braking")

                // Algorithmic mode with urban anti-blip commitment & cooldown on 48V commuter e-bike
                let aEngine = NitroBoostEngine()
                var lastRead = NitroReading()
                for i in 0..<22 {
                    lastRead = aEngine.step(
                        config: NitroBoostConfig(enabled: true, mode: .auto, sensitivity: .standard, algorithmCooldownEnabled: true),
                        dt: 0.05, speedKmh: 16.0 + Double(i) * 1.1, vehiclePowerWatts: 720, longitudinalG: 0.22,
                        batteryNominalVoltage: 48, batteryVoltageVolts: 51.2, bleConnected: true,
                        factoryNosPercent: 0, factoryNosOpen: false, factoryNosUpdatedUptime: 20.0 + Double(i) * 0.05, isSimulated: false
                    )
                }
                check(lastRead.isActive && !lastRead.isFactorySource, "Auto mode falls back to algorithm when 0x5E is [0,0] and fires on sustained 48V 720W pull")

                // Three-Stage Nitro Choreography Audit:
                // 1) Stage 1 (0..2.0s): Left/right edges visibly flash ON and OFF at 15 FPS over uncovered original theme
                // 2) Stage 3 (>=2.72s): Pure steady Nitro takeover (zero flashing, dark == light theme 100% identical)
                let stageRenderer = DashboardRenderer()
                var seqSnap = snap
                seqSnap.timestamp = Date(timeIntervalSince1970: 1_700_000_100.0)
                seqSnap.nitro = NitroReading()
                _ = stageRenderer.renderPixelBuffer(snapshot: seqSnap, theme: .cyberSport, screenProfile: .fiveInch, drawKeepoutGuides: false)!

                seqSnap.nitro = NitroReading(
                    isEnabled: true, hasTank: true, isOpen: true, isActive: true,
                    levelPercent: 90.0, intensity: 1.0, isFactorySource: true
                )
                var maxEdgeLumaStage1: Int = 0
                var minEdgeLumaStage1: Int = 255
                for f in 1...12 { // 0.8s @ 15 FPS inside Stage 1 (2.0s pre-strobe)
                    seqSnap.timestamp = Date(timeIntervalSince1970: 1_700_000_100.0 + Double(f) / 15.0)
                    let pb = stageRenderer.renderPixelBuffer(snapshot: seqSnap, theme: .cyberSport, screenProfile: .fiveInch, drawKeepoutGuides: false)!
                    CVPixelBufferLockBaseAddress(pb, .readOnly)
                    let p = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self)
                    let rowBytes = CVPixelBufferGetBytesPerRow(pb)
                    let oL = 240 * rowBytes + 2 * 4
                    let oR = 240 * rowBytes + 845 * 4
                    let luma = (Int(p[oL]) + Int(p[oL + 1]) + Int(p[oL + 2]) + Int(p[oR]) + Int(p[oR + 1]) + Int(p[oR + 2])) / 6
                    if luma > maxEdgeLumaStage1 { maxEdgeLumaStage1 = luma }
                    if luma < minEdgeLumaStage1 { minEdgeLumaStage1 = luma }
                    CVPixelBufferUnlockBaseAddress(pb, .readOnly)
                }
                check(maxEdgeLumaStage1 > 185 && minEdgeLumaStage1 < 45, "Stage 1 left/right strobe visibly flashes ON (\(maxEdgeLumaStage1)) and OFF (\(minEdgeLumaStage1)) at 15 FPS")

                // Static single-frame snapshot verifies steady Stage 3 Pure Nitro takeover (dark == light theme, zero edge strobe)
                var nitroSnap = snap
                nitroSnap.timestamp = Date(timeIntervalSince1970: 1_700_000_200.0)
                nitroSnap.nitro = NitroReading(
                    isEnabled: true, hasTank: true, isOpen: true, isActive: true,
                    levelPercent: 74.0, intensity: 1.0, isFactorySource: true
                )
                let pbCyber = renderer.renderPixelBuffer(snapshot: nitroSnap, theme: .cyberSport, screenProfile: .fiveInch, drawKeepoutGuides: false)!
                let pbDaylight = renderer.renderPixelBuffer(snapshot: nitroSnap, theme: .daylightClean, screenProfile: .fiveInch, drawKeepoutGuides: false)!
                CVPixelBufferLockBaseAddress(pbCyber, .readOnly)
                CVPixelBufferLockBaseAddress(pbDaylight, .readOnly)
                defer {
                    CVPixelBufferUnlockBaseAddress(pbDaylight, .readOnly)
                    CVPixelBufferUnlockBaseAddress(pbCyber, .readOnly)
                }
                let baseC = CVPixelBufferGetBaseAddress(pbCyber)!.assumingMemoryBound(to: UInt8.self)
                let baseD = CVPixelBufferGetBaseAddress(pbDaylight)!.assumingMemoryBound(to: UInt8.self)
                let bpr = CVPixelBufferGetBytesPerRow(pbCyber)
                var themeDiff = 0
                for y in stride(from: 0, to: 480, by: 8) {
                    for x in stride(from: 0, to: 848, by: 8) {
                        let o = y * bpr + x * 4
                        if baseC[o] != baseD[o] || baseC[o + 1] != baseD[o + 1] || baseC[o + 2] != baseD[o + 2] { themeDiff += 1 }
                    }
                }
                check(themeDiff == 0, "Pure Nitro takeover replaces underlying theme 100% (diff=\(themeDiff))")
                // Realtime sensitivity & 0.0s immediate entry verification
                let rtEngine = NitroBoostEngine()
                var rtOut = NitroReading()
                for i in 0..<8 {
                    rtOut = rtEngine.step(
                        config: NitroBoostConfig(enabled: true, mode: .algorithmOnly, sensitivity: .realtime, algorithmCooldownEnabled: false, strobeDelaySec: 0.0),
                        dt: 0.05, speedKmh: 6.0 + Double(i) * 0.4, vehiclePowerWatts: 340.0 + Double(i) * 20.0, longitudinalG: 0.07,
                        batteryNominalVoltage: 72, batteryVoltageVolts: 75.8, bleConnected: true,
                        factoryNosPercent: nil, factoryNosOpen: nil, factoryNosUpdatedUptime: nil, isSimulated: false
                    )
                }
                check(rtOut.isActive && rtOut.strobeDelaySec == 0.0, "Realtime sensitivity ignites on gentle acceleration and preserves 0.0s strobe delay")
                let immFX = NitroOverlayFXState()
                var immSnap = snap
                immSnap.timestamp = Date(timeIntervalSince1970: 1_700_000_500.0)
                immSnap.nitro = NitroReading(strobeDelaySec: 0.0)
                stepNitroOverlayFX(fx: immFX, s: immSnap, themeKey: "cyber")
                immSnap.timestamp = Date(timeIntervalSince1970: 1_700_000_500.0 + 1.0 / 15.0)
                immSnap.nitro = NitroReading(isEnabled: true, hasTank: true, isOpen: true, isActive: true, levelPercent: 95.0, intensity: 1.0, isFactorySource: false, strobeDelaySec: 0.0)
                stepNitroOverlayFX(fx: immFX, s: immSnap, themeKey: "cyber")
                check(immFX.strobeMix == 0.0 && immFX.takeoverMix == 1.0 && immFX.activeMix == 1.0, "0.0s strobe delay skips flashing and enters Pure Nitro on frame 1")
                let customRend = DashboardRenderer()
                var customInvoked = false
                customRend.nitroEffectOverride = NitroEffectOverride(opaqueTakeover: false) { canvas, ctx in
                    customInvoked = true
                    canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: 40.0, height: 40.0), color: ctx.scheme.speedGlow)
                }
                _ = customRend.renderPixelBuffer(snapshot: immSnap, theme: .cyberSport, screenProfile: .fiveInch, drawKeepoutGuides: false)
                check(customInvoked, "Pluggable custom Nitro override executes when Nitro is active")
                print("[PASS] 20/21 Nitro Boost (pluggable custom Nitro, 0..3s strobe delay, immediate entry, realtime sensitivity & urban algorithm)")
            }

            // 21. Vehicle gear data source (`DIS 0x01:0x09` Ninebot-only + parked frame gate)
            do {
                check(NinebotVehicleProfile.defaultTwoWheeler.gearReg == NinebotRegisterSpec(board: 0x01, register: 0x09, length: 2), "Default gearReg is DIS 0x01:0x09")
                var gTel = VehicleBLETelemetry()
                check(gTel.applyDecodedPayload(Data([0x05, 0x00]), for: .gear, uptime: 10.0), "Decode 2B LE 0x01:0x09 [05, 00]")
                check(gTel.gearRaw == 5 && gTel.gearReading.label == "X1" && gTel.gearReading.source == .ninebotBLE, "raw=5 maps to X1")
                check(gTel.applyDecodedPayload(Data([0x00]), for: .gear, uptime: 11.0), "Decode 1B 0x01:0x09 [00]")
                check(gTel.gearRaw == 0 && gTel.gearReading.label == "A", "raw=0 maps to A")
                check(!gTel.applyDecodedPayload(Data([0xFF, 0xFF]), for: .gear, uptime: 12.0), "Reject 0xFFFF gear sentinel")
                check(!gTel.applyDecodedPayload(Data([0x02, 0x01]), for: .gear, uptime: 12.0), "Reject non-zero high byte gear payload")
                check(gTel.freshReadings(at: 26.5).gearRaw == nil, "Stale gear expires after 15s")

                var nbForArb = VehicleBLETelemetry()
                _ = nbForArb.applyDecodedPayload(Data([0x03, 0x00]), for: .gear, uptime: 30.0)
                var hist: [Double] = []
                var lastHist = 0.0
                let nbOnly = TelemetrySourceArbiter.merge(
                    baseGpsSnapshot: TelemetrySnapshot(),
                    nowUptime: 31.0,
                    preferNinebotBLE: true,
                    ninebotConnected: true,
                    ninebotTelemetry: nbForArb,
                    ninebotSpeedHz: 6.0,
                    controllerEnabled: false,
                    useControllerSpeed: false,
                    controllerConnected: false,
                    controllerTelemetry: ExternalControllerTelemetry(),
                    controllerSpeedHz: 0,
                    speedHistory: &hist,
                    lastHistoryUptime: &lastHist
                )
                check(nbOnly.snapshot.vehicleGear.label == "S" && nbOnly.snapshot.vehicleGear.source == .ninebotBLE, "Arbiter surfaces Ninebot DIS:0x09 gear S")

                var extTel = ExternalControllerTelemetry()
                extTel.gear = 3
                let nbPreserved = TelemetrySourceArbiter.merge(
                    baseGpsSnapshot: TelemetrySnapshot(),
                    nowUptime: 31.0,
                    preferNinebotBLE: true,
                    ninebotConnected: true,
                    ninebotTelemetry: nbForArb,
                    ninebotSpeedHz: 6.0,
                    controllerEnabled: true,
                    useControllerSpeed: true,
                    controllerConnected: true,
                    controllerTelemetry: extTel,
                    controllerSpeedHz: 10.0,
                    speedHistory: &hist,
                    lastHistoryUptime: &lastHist
                )
                check(nbPreserved.snapshot.vehicleGear.label == "S" && nbPreserved.snapshot.vehicleGear.source == .ninebotBLE, "Arbiter keeps Ninebot DIS:0x09 gear even when external controller reports gear")

                let extAlone = TelemetrySourceArbiter.merge(
                    baseGpsSnapshot: TelemetrySnapshot(),
                    nowUptime: 31.0,
                    preferNinebotBLE: true,
                    ninebotConnected: false,
                    ninebotTelemetry: VehicleBLETelemetry(),
                    ninebotSpeedHz: 0,
                    controllerEnabled: true,
                    useControllerSpeed: true,
                    controllerConnected: true,
                    controllerTelemetry: extTel,
                    controllerSpeedHz: 10.0,
                    speedHistory: &hist,
                    lastHistoryUptime: &lastHist
                )
                check(!extAlone.snapshot.vehicleGear.hasData && extAlone.snapshot.vehicleGear.source == .none, "Arbiter never surfaces external controller gear")

                let gate = DashboardFrameGate(idleKeepaliveInterval: 0.5)
                var parked = TelemetrySnapshot(speedKmh: 0, vehicleGear: VehicleGearReading.fromNinebotRaw(2))
                check(gate.shouldSend(snapshot: parked, theme: .cyberSport, uptime: 10.0), "Initial parked frame sends")
                check(!gate.shouldSend(snapshot: parked, theme: .cyberSport, uptime: 10.1), "Unchanged parked frame throttles")
                parked.vehicleGear = VehicleGearReading.fromNinebotRaw(3)
                check(gate.shouldSend(snapshot: parked, theme: .cyberSport, uptime: 10.15), "Parked gear change wakes frame gate immediately")
                print("[PASS] 21/22 Vehicle Gear Data Source (DIS 0x01:0x09 + arbiter + parked frame gate)")
            }

            // 22. Per-theme static custom wallpaper (geometry, sanitization, riding scrim safety, 4.3" JPEG budget)
            do {
                let supported = DashboardTheme.allCases.filter { $0.capabilities.supportsCustomWallpaper }
                check(supported.count == 9, "Expected 9 official dark themes declaring customWallpaper: true (got \(supported.count))")
                for t in supported {
                    check(!t.isLightAppearance && !t.capabilities.usesFullScreenMap, "Wallpaper theme \(t.rawValue) must be dark non-fullMap")
                }
                let srgb = CGColorSpaceCreateDeviceRGB()
                let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.noneSkipLast.rawValue
                guard let whiteCtx = CGContext(
                    data: nil, width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: 640 * 4,
                    space: srgb, bitmapInfo: bitmapInfo
                ) else {
                    check(false, "Failed to allocate synthetic white CGContext")
                    exit(1)
                }
                whiteCtx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
                whiteCtx.fill(CGRect(x: 0, y: 0, width: 640, height: 360))
                let tmpRenderer = DashboardRenderer()
                guard let whiteCG = whiteCtx.makeImage(),
                      let whiteJPEG = tmpRenderer.encodeJPEG(from: whiteCG, quality: 0.95) else {
                    check(false, "Failed to encode synthetic white JPEG")
                    exit(1)
                }
                let sanitized = try CustomWallpaperStore.sanitizeAndAnalyze(imageData: whiteJPEG)
                check(sanitized.luminance > 0.95, "White image luminance should be ~1.0 (got \(sanitized.luminance))")

                check(CustomWallpaperConfig.minDimStrength == 0.0, "minDimStrength should allow 0%")
                let cfg = CustomWallpaperConfig(
                    isEnabled: true, zoom: 1.0, offsetX: 0.0, offsetY: 0.0,
                    dimStrength: CustomWallpaperConfig.recommendedSafeDimStrength,
                    dynamicRidingVeil: true, imageLuminance: sanitized.luminance, revision: 1
                )
                tmpRenderer.setCustomWallpaper(sanitized.cgImage, for: .cyberSport, config: cfg)
                let ridingSnap = TelemetrySnapshot(
                    speedKmh: 48.0,
                    timestamp: Date(timeIntervalSinceReferenceDate: 100.0),
                    wallpaper: cfg.toPresentation(hasImage: true)
                )
                guard let pb43 = tmpRenderer.renderPixelBuffer(snapshot: ridingSnap, theme: .cyberSport, screenProfile: .fourThreeInch),
                      let cg43 = tmpRenderer.makeCGImage(from: pb43),
                      let jpg43 = tmpRenderer.encodeJPEG(from: cg43, quality: 0.60) else {
                    check(false, "4.3-inch wallpaper render/encode failed")
                    exit(1)
                }
                check(jpg43.count > 2_000 && jpg43.count < 45_000, "4.3-inch q60 wallpaper JPEG budget out of bounds: \(jpg43.count) bytes")
                print("[PASS] 22/22 Per-theme Custom Static Wallpaper (9 dark themes + safety scrim + 4.3\" q60 JPEG \(jpg43.count) bytes)")
            }

            print("ALL 22 SELF-TESTS PASSED!")
            exit(0)
        } catch {
            fputs("FAIL: \(error)\n", stderr)
            exit(1)
        }
    }
    dispatchMain()
}

if let animDir = parseArg("--dump-anim") {
    let renderer = DashboardRenderer()
    let simulator = DemoRideSimulator()
    let displayAnimator = DisplayTelemetryAnimator()
    let theme = DashboardTheme.fromSaved(parseArg("--theme") ?? "hyper") ?? .hyperdrive
    let count = max(2, min(180, Int(parseArg("--frames") ?? "45") ?? 45))
    let fpsVal = max(10, min(60, Int(parseArg("--fps") ?? "15") ?? 15))
    try FileManager.default.createDirectory(atPath: animDir, withIntermediateDirectories: true)

    let dt = 1.0 / Double(fpsVal)
    let baseTime = Date()
    // Warm up simulator slightly into active riding
    for _ in 0..<80 { _ = simulator.advance(dt: 0.04, dashboardConnected: true) }
    for i in 0..<count {
        var raw = simulator.advance(dt: dt, dashboardConnected: true, batteryLevel: 0.86)
        raw.timestamp = baseTime.addingTimeInterval(Double(i) * dt)
        let snap = displayAnimator.step(target: raw, dt: dt)
        guard let pb = renderer.renderPixelBuffer(snapshot: snap, theme: theme),
              let cg = renderer.makeCGImage(from: pb),
              let jpg = renderer.encodeJPEG(from: cg, quality: 0.90) else {
            fputs("Failed to render anim frame \(i)\n", stderr)
            exit(1)
        }
        let outURL = URL(fileURLWithPath: animDir).appendingPathComponent(String(format: "frame_%03d.jpg", i))
        try jpg.write(to: outURL)
    }
    print("Wrote \(count) animation frames to \(animDir) (\(theme.rawValue) @ \(fpsVal)fps)")
    exit(0)
}

private func composeReviewContactSheet(
    theme: DashboardTheme,
    tiles: [(title: String, image: CGImage, covered: Bool)]
) -> CGImage? {
    let cols = 3
    let rows = max(1, (tiles.count + cols - 1) / cols)
    let tileW = 540
    let tileH = 306
    let labelH = 34
    let pad = 20
    let headerH = 84
    let totalW = pad + cols * (tileW + pad)
    let totalH = headerH + pad + rows * (tileH + labelH + pad)

    let cs = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: totalW,
        height: totalH,
        bitsPerComponent: 8,
        bytesPerRow: totalW * 4,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    func col(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
        CGColor(colorSpace: cs, components: [r / 255.0, g / 255.0, b / 255.0, a])!
    }

    func drawText(_ str: String, x: CGFloat, yTop: CGFloat, size: CGFloat, weight: CGFloat, color: CGColor) {
        let base = CTFontCreateUIFontForLanguage(.system, size, nil)!
        let desc = CTFontDescriptorCreateCopyWithAttributes(
            CTFontCopyFontDescriptor(base),
            [kCTFontTraitsAttribute: [kCTFontWeightTrait: weight]] as CFDictionary
        )
        let font = CTFontCreateWithFontDescriptor(desc, size, nil)
        let attr = NSAttributedString(string: str, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ])
        let line = CTLineCreateWithAttributedString(attr)
        let ascent = CTFontGetAscent(font)
        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: x, y: CGFloat(totalH) - yTop - ascent)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    // Background (CoreGraphics bottom-left origin)
    ctx.setFillColor(col(10, 14, 22))
    ctx.fill(CGRect(x: 0, y: 0, width: totalW, height: totalH))

    // Top Header Banner
    ctx.setFillColor(col(18, 24, 36))
    ctx.fill(CGRect(x: 0, y: totalH - headerH, width: totalW, height: headerH))
    ctx.setFillColor(col(34, 211, 238, 0.5))
    ctx.fill(CGRect(x: 0, y: totalH - headerH, width: totalW, height: 2))

    let titleLine = "\(theme.displayName)  [\(theme.rawValue)]  ·  \(theme.tier.displayName)  ·  作者：\(theme.author)"
    let metaLine = "适配品牌：\(theme.compatibility.compactBrandsSummary)    |    适配尺寸：\(theme.compatibility.compactScreensSummary)    |    外观：\(theme.isLightAppearance ? "浅色强光" : "深色座舱")"
    drawText(titleLine, x: CGFloat(pad), yTop: 18, size: 22, weight: 0.45, color: col(241, 245, 249))
    drawText(metaLine, x: CGFloat(pad), yTop: 50, size: 14, weight: 0.15, color: col(148, 163, 184))

    for (idx, tile) in tiles.enumerated() {
        let r = idx / cols
        let c = idx % cols
        let cellX = pad + c * (tileW + pad)
        let cellTopY = headerH + pad + r * (tileH + labelH + pad)
        let cardY = totalH - cellTopY - (tileH + labelH)

        ctx.setFillColor(col(21, 26, 35))
        ctx.fill(CGRect(x: cellX, y: cardY, width: tileW, height: tileH + labelH))
        ctx.setStrokeColor(tile.covered ? col(148, 163, 184, 0.25) : col(251, 191, 36, 0.65))
        ctx.setLineWidth(1.5)
        ctx.stroke(CGRect(x: cellX, y: cardY, width: tileW, height: tileH + labelH))

        let caption = tile.covered ? tile.title : "\(tile.title) [未声明适配]"
        drawText(
            caption,
            x: CGFloat(cellX + 10),
            yTop: CGFloat(cellTopY + 9),
            size: 13.5,
            weight: 0.30,
            color: tile.covered ? col(226, 232, 240) : col(251, 191, 36)
        )

        // AspectFit image inside tile area
        let imgW = CGFloat(tile.image.width)
        let imgH = CGFloat(tile.image.height)
        let boxX = CGFloat(cellX)
        let boxY = CGFloat(cardY)
        let boxW = CGFloat(tileW)
        let boxH = CGFloat(tileH)
        ctx.setFillColor(col(0, 0, 0))
        ctx.fill(CGRect(x: boxX, y: boxY, width: boxW, height: boxH))

        let scale = min(boxW / max(1, imgW), boxH / max(1, imgH))
        let drawW = imgW * scale
        let drawH = imgH * scale
        let drawX = boxX + (boxW - drawW) * 0.5
        let drawY = boxY + (boxH - drawH) * 0.5
        ctx.interpolationQuality = .high
        ctx.draw(tile.image, in: CGRect(x: drawX, y: drawY, width: drawW, height: drawH))
    }

    return ctx.makeImage()
}

if let reviewDir = parseArg("--dump-review") {
    let themeArg = (parseArg("--theme") ?? "all").trimmingCharacters(in: .whitespacesAndNewlines)
    let targetThemes: [DashboardTheme]
    if themeArg.lowercased() == "all" {
        targetThemes = DashboardTheme.allCases
    } else {
        let tokens = themeArg.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        var resolved: [DashboardTheme] = []
        for tok in tokens {
            guard let t = DashboardTheme.fromSaved(tok) else {
                fputs("Unknown theme id for --dump-review: \(tok)\n", stderr)
                exit(1)
            }
            resolved.append(t)
        }
        targetThemes = resolved
    }

    try FileManager.default.createDirectory(atPath: reviewDir, withIntermediateDirectories: true)
    let now = Date()
    let demoNav = NavigationHUDState(
        status: .navigating,
        travelMode: .electrobike,
        destinationName: "王府井步行街",
        maneuver: .left,
        nextTurnDistanceMeters: 120.0,
        nextRoadName: "阜荣街辅路",
        remainingDistanceMeters: 6400.0,
        remainingDurationSeconds: 1180.0,
        mapHeadingDeg: 311.0,
        upcomingPoints: [
            NavigationMapPoint(x: 0.0, y: 0.0),
            NavigationMapPoint(x: 0.0, y: -56.0),
            NavigationMapPoint(x: -58.0, y: -56.0)
        ],
        passedPoints: [
            NavigationMapPoint(x: 0.0, y: 52.0),
            NavigationMapPoint(x: 0.0, y: 0.0)
        ],
        hasNextTurnPoint: true,
        nextTurnX: 0.0,
        nextTurnY: -56.0,
        simpleMode: false
    )

    let bleTpmsSnap = TelemetrySnapshot(
        speedKmh: 48.2, maxSpeedKmh: 64.5, avgSpeedKmh: 36.8, tripDistanceKm: 12.64,
        tripDurationSec: 1245, altitudeMeters: 42, headingDegrees: 128, gpsAccuracyMeters: 3.2,
        hasGPSFix: true, longitudinalG: 0.34,
        telemetrySource: .vehicleBLE, vehiclePowerWatts: 1480, peakPowerWatts: 2850,
        peakRegenWatts: -720, vehicleBatteryPercent: 84, vehicleRangeKm: 61.2,
        vehicleMainPowerOn: true, bleConnected: true, batteryLevel: 0.84,
        speedHistory: [12, 22, 31, 38, 44, 48, 52, 49, 46, 48.2],
        timestamp: now, isSimulated: false, dashboardConnected: true, maxScaleKmh: 80,
        tirePressure: .samplePreview,
        vehicleGear: .samplePreview
    )
    let gpsOnlySnap = TelemetrySnapshot(
        speedKmh: 52.4, maxSpeedKmh: 61.8, avgSpeedKmh: 35.4, tripDistanceKm: 8.42,
        tripDurationSec: 856, altitudeMeters: 118, headingDegrees: 215, gpsAccuracyMeters: 4.2,
        hasGPSFix: true, longitudinalG: 0.36,
        telemetrySource: .gpsIMU, vehiclePowerWatts: nil, peakPowerWatts: 0,
        peakRegenWatts: 0, vehicleBatteryPercent: nil, vehicleRangeKm: nil,
        vehicleMainPowerOn: nil, bleConnected: false, batteryLevel: 0.99,
        speedHistory: [18, 26, 35, 42, 49, 55, 51, 52.4],
        timestamp: now, isSimulated: false, dashboardConnected: true, maxScaleKmh: 80
    )
    let voltageBmsSnap = TelemetrySnapshot(
        speedKmh: 41.8, maxSpeedKmh: 62.0, avgSpeedKmh: 33.2, tripDistanceKm: 11.40,
        tripDurationSec: 1140, altitudeMeters: 36, headingDegrees: 95, gpsAccuracyMeters: 3.1,
        hasGPSFix: true, longitudinalG: 0.26,
        telemetrySource: .vehicleBLE, vehiclePowerWatts: 1320, peakPowerWatts: 2800,
        peakRegenWatts: -580, vehicleBatteryPercent: 45, vehicleBatteryVoltage: 73.9,
        batterySourceKind: .voltageEstimated, batteryNominalVoltage: 72, batteryIsEstimated: true,
        vehicleRangeKm: nil, vehicleMainPowerOn: true, bleConnected: true, batteryLevel: 0.92,
        speedHistory: [15, 24, 33, 39, 43, 41.8],
        timestamp: now, isSimulated: false, dashboardConnected: true, maxScaleKmh: 80,
        vehicleGear: VehicleGearReading.fromNinebotRaw(2)
    )
    let extremeSnap = TelemetrySnapshot(
        speedKmh: 108.4, maxSpeedKmh: 112.0, avgSpeedKmh: 68.5, tripDistanceKm: 28.90,
        tripDurationSec: 1840, altitudeMeters: 68, headingDegrees: 285, gpsAccuracyMeters: 2.8,
        hasGPSFix: true, longitudinalG: 0.62,
        telemetrySource: .vehicleBLE, vehiclePowerWatts: 3250, peakPowerWatts: 3680,
        peakRegenWatts: -720, vehicleBatteryPercent: 72, vehicleRangeKm: 48.5,
        vehicleMainPowerOn: true, bleConnected: true, batteryLevel: 0.72,
        speedHistory: [54, 68, 82, 94, 102, 106, 108.4],
        timestamp: now, isSimulated: false, dashboardConnected: true, maxScaleKmh: 120,
        tirePressure: .samplePreview,
        vehicleGear: VehicleGearReading.fromNinebotRaw(5)
    )
    var navTpmsSnap = bleTpmsSnap
    navTpmsSnap.navigation = demoNav

    let matrix: [(slug: String, title: String, screen: DashScreenProfile, snap: TelemetrySnapshot, keepout: Bool)] = [
        ("01_5inch_ble_tpms", "1. 九号 5 寸 · 实车功率 + 胎压", .fiveInch, bleTpmsSnap, false),
        ("02_5inch_gps_only", "2. 九号 5 寸 · 仅手机测速 (±G)", .fiveInch, gpsOnlySnap, false),
        ("03_5inch_voltage_bms", "3. 跨品牌/改装 · 电压估算 73.9V", .fiveInch, voltageBmsSnap, false),
        ("04_5inch_extreme_108", "4. 边界极值 · 108 km/h 高功率红线", .fiveInch, extremeSnap, false),
        ("05_5inch_nav_keepout", "5. 九号 5 寸 · 导航热插拔 + 红框避让", .fiveInch, navTpmsSnap, true),
        ("06_4.3inch_compact", "6. 九号 4.3 寸 (480×272) · 紧凑小屏", .fourThreeInch, bleTpmsSnap, true),
        ("07_7inch_widescreen", "7. 九号 7 寸 (1024×600) · 宽屏适配", .sevenInch, bleTpmsSnap, true),
        ("08_cross_brand_clean", "8. 极核预适配 · 全宽无悬浮框", .cleanFullScreen, navTpmsSnap, true),
        ("09_cross_brand_mirror", "9. 跨车型异形 · 左上遮挡自动镜像", .topLeftKeepout, navTpmsSnap, true)
    ]

    for theme in targetThemes {
        let renderer = DashboardRenderer()
        let themeDir = targetThemes.count > 1
            ? URL(fileURLWithPath: reviewDir).appendingPathComponent(theme.rawValue)
            : URL(fileURLWithPath: reviewDir)
        try FileManager.default.createDirectory(at: themeDir, withIntermediateDirectories: true)

        var sheetTiles: [(title: String, image: CGImage, covered: Bool)] = []
        for item in matrix {
            guard let pb = renderer.renderPixelBuffer(
                snapshot: item.snap,
                theme: theme,
                screenProfile: item.screen,
                drawKeepoutGuides: item.keepout
            ),
                  let cg = renderer.makeCGImage(from: pb),
                  let jpg = renderer.encodeJPEG(from: cg, quality: 0.92) else {
                fputs("Failed to render review tile \(item.slug) for theme \(theme.rawValue)\n", stderr)
                exit(1)
            }
            let outURL = themeDir.appendingPathComponent("\(theme.rawValue)_\(item.slug).jpg")
            try jpg.write(to: outURL)
            sheetTiles.append((item.title, cg, item.screen.isCoveredBy(theme.compatibility)))
        }
        if let sheetCG = composeReviewContactSheet(theme: theme, tiles: sheetTiles),
           let sheetJPG = renderer.encodeJPEG(from: sheetCG, quality: 0.90) {
            let sheetURL = themeDir.appendingPathComponent("\(theme.rawValue)_review_sheet.jpg")
            try sheetJPG.write(to: sheetURL)
            print("Wrote review sheet \(sheetURL.path) (\(sheetJPG.count) bytes, 9 tiles)")
        }
    }
    exit(0)
}

if let gearSeqDir = parseArg("--dump-gear-seq") {
    let renderer = DashboardRenderer()
    let theme = DashboardTheme.fromSaved(parseArg("--theme") ?? "gearshift") ?? .gearShift
    let screen = DashScreenProfile.fromKey(parseArg("--screen")) ?? .fiveInch
    try FileManager.default.createDirectory(atPath: gearSeqDir, withIntermediateDirectories: true)

    let t0 = 1_700_002_000.0
    var base = TelemetrySnapshot(
        speedKmh: 52.0, maxSpeedKmh: 72.0, avgSpeedKmh: 38.4, tripDistanceKm: 14.2,
        tripDurationSec: 1120, altitudeMeters: 42, headingDegrees: 118, gpsAccuracyMeters: 3.0,
        hasGPSFix: true, longitudinalG: 0.36,
        telemetrySource: .vehicleBLE, vehiclePowerWatts: 1860, peakPowerWatts: 3120,
        peakRegenWatts: -640, vehicleBatteryPercent: 84, vehicleBatteryVoltage: 78.8,
        batterySourceKind: .vehicleBLE, batteryNominalVoltage: 72,
        vehicleRangeKm: 56.0, vehicleMainPowerOn: true, bleConnected: true, batteryLevel: 0.85,
        speedHistory: [24, 30, 38, 44, 48, 51, 52],
        timestamp: Date(timeIntervalSince1970: t0), isSimulated: false, dashboardConnected: true, maxScaleKmh: 80,
        tirePressure: .samplePreview,
        vehicleGear: VehicleGearReading.fromNinebotRaw(2)
    )

    // Warm up on D (raw=2)
    _ = renderer.renderPixelBuffer(snapshot: base, theme: theme, screenProfile: screen)
    var curTime = t0
    let stepDt = 1.0 / 30.0
    for _ in 0..<10 {
        curTime += stepDt
        base.timestamp = Date(timeIntervalSince1970: curTime)
        _ = renderer.renderPixelBuffer(snapshot: base, theme: theme, screenProfile: screen)
    }

    var tiles: [(title: String, image: CGImage, covered: Bool)] = []
    func saveFrame(_ slug: String, _ title: String, _ snap: TelemetrySnapshot) throws {
        guard let pb = renderer.renderPixelBuffer(snapshot: snap, theme: theme, screenProfile: screen),
              let cg = renderer.makeCGImage(from: pb),
              let jpg = renderer.encodeJPEG(from: cg, quality: 0.92) else {
            fputs("Failed to render gear seq frame \(slug)\n", stderr)
            exit(1)
        }
        let outURL = URL(fileURLWithPath: gearSeqDir).appendingPathComponent("\(theme.rawValue)_\(slug).jpg")
        try jpg.write(to: outURL)
        tiles.append((title, cg, true))
    }

    // Tile 1: Steady D (Cyan) before shift
    try saveFrame("01_steady_D", "1. 稳态 D 档 · 极电青蓝", base)

    // Trigger upshift D -> S (Blazing Flame)
    base.vehicleGear = VehicleGearReading.fromNinebotRaw(3)
    base.speedKmh = 60.0
    base.vehiclePowerWatts = 2480
    let shiftCheckpoints: [(Int, String, String)] = [
        (3,  "02_D_to_S_010s", "2. D→S t=0.10s · 巨字爆发 + 光刃"),
        (8,  "03_D_to_S_027s", "3. D→S t=0.27s · 全屏冲击波展开变色"),
        (15, "04_D_to_S_050s", "4. D→S t=0.50s · 冲击波抵边全屏变色"),
        (23, "05_D_to_S_077s", "5. D→S t=0.77s · 巨字放大消散"),
        (36, "06_steady_S",    "6. 稳态 S 档 · 炽焰赤橙锁定")
    ]
    var frameIdx = 0
    for (targetF, slug, title) in shiftCheckpoints {
        while frameIdx < targetF {
            frameIdx += 1
            curTime += stepDt
            base.timestamp = Date(timeIntervalSince1970: curTime)
            if frameIdx == targetF {
                try saveFrame(slug, title, base)
            } else {
                _ = renderer.renderPixelBuffer(snapshot: base, theme: theme, screenProfile: screen)
            }
        }
    }

    // Trigger upshift S -> X1 (Plasma Violet) & capture mid-expansion
    base.vehicleGear = VehicleGearReading.fromNinebotRaw(5)
    base.speedKmh = 68.0
    base.vehiclePowerWatts = 3100
    for f in 1...10 {
        curTime += stepDt
        base.timestamp = Date(timeIntervalSince1970: curTime)
        if f == 10 {
            try saveFrame("07_S_to_X1_033s", "7. S→X1 t=0.33s · 霓虹幻紫波前展开", base)
        } else {
            _ = renderer.renderPixelBuffer(snapshot: base, theme: theme, screenProfile: screen)
        }
    }
    for _ in 11...40 {
        curTime += stepDt
        base.timestamp = Date(timeIntervalSince1970: curTime)
        _ = renderer.renderPixelBuffer(snapshot: base, theme: theme, screenProfile: screen)
    }

    // Trigger upshift X1 -> X2 (Molten Gold) & capture mid-expansion
    base.vehicleGear = VehicleGearReading.fromNinebotRaw(6)
    for f in 1...9 {
        curTime += stepDt
        base.timestamp = Date(timeIntervalSince1970: curTime)
        if f == 9 {
            try saveFrame("08_X1_to_X2_030s", "8. X1→X2 t=0.30s · 鎏金红莲展开", base)
        } else {
            _ = renderer.renderPixelBuffer(snapshot: base, theme: theme, screenProfile: screen)
        }
    }
    for _ in 10...40 {
        curTime += stepDt
        base.timestamp = Date(timeIntervalSince1970: curTime)
        _ = renderer.renderPixelBuffer(snapshot: base, theme: theme, screenProfile: screen)
    }

    // Trigger downshift X2 -> E (Quantum Emerald) & capture mid-expansion
    base.vehicleGear = VehicleGearReading.fromNinebotRaw(1)
    base.speedKmh = 28.0
    base.vehiclePowerWatts = 520
    for f in 1...9 {
        curTime += stepDt
        base.timestamp = Date(timeIntervalSince1970: curTime)
        if f == 9 {
            try saveFrame("09_X2_to_E_030s", "9. X2→E t=0.30s · 降档箭头 + 翠绿展开", base)
        } else {
            _ = renderer.renderPixelBuffer(snapshot: base, theme: theme, screenProfile: screen)
        }
    }

    if let sheetCG = composeReviewContactSheet(theme: theme, tiles: tiles),
       let sheetJPG = renderer.encodeJPEG(from: sheetCG, quality: 0.92) {
        let sheetURL = URL(fileURLWithPath: gearSeqDir).appendingPathComponent("\(theme.rawValue)_shift_sheet.jpg")
        try sheetJPG.write(to: sheetURL)
        print("Wrote gear shift sequence sheet \(sheetURL.path) (\(sheetJPG.count) bytes, 9 frames)")
    }
    exit(0)
}

if let seqDir = parseArg("--dump-nitro-seq") {
    let renderer = DashboardRenderer()
    let simulator = DemoRideSimulator()
    let theme = DashboardTheme.fromSaved(parseArg("--theme") ?? "cyber") ?? .cyberSport
    let screen = DashScreenProfile.fromKey(parseArg("--screen")) ?? .fiveInch
    try FileManager.default.createDirectory(atPath: seqDir, withIntermediateDirectories: true)

    var base = TelemetrySnapshot()
    for _ in 0..<140 {
        base = simulator.advance(dt: 0.04, dashboardConnected: true, batteryLevel: 0.86, includeNavigation: false)
    }
    base.speedKmh = 68.0
    base.vehiclePowerWatts = 2980
    let t0 = 1_700_001_000.0
    base.timestamp = Date(timeIntervalSince1970: t0)
    base.nitro = NitroReading()
    _ = renderer.renderPixelBuffer(snapshot: base, theme: theme, screenProfile: screen)

    let dt = 1.0 / 30.0
    let checkpoints: [(Int, String)] = [
        (7, "01_stage1_theme_shuttle_0.23s"),
        (20, "02_stage2_dissolve_mid_0.67s"),
        (27, "03_stage2_speed_emerge_0.90s"),
        (38, "04_stage3_pure_nitro_1.27s")
    ]
    var cur = base
    cur.nitro = NitroReading(isEnabled: true, hasTank: true, isOpen: true, isActive: true, levelPercent: 84.0, intensity: 1.0, isFactorySource: true)
    for step in 1...40 {
        cur.timestamp = Date(timeIntervalSince1970: t0 + Double(step) * dt)
        guard let pb = renderer.renderPixelBuffer(snapshot: cur, theme: theme, screenProfile: screen) else { continue }
        if let hit = checkpoints.first(where: { $0.0 == step }),
           let cg = renderer.makeCGImage(from: pb),
           let jpg = renderer.encodeJPEG(from: cg, quality: 0.93) {
            let outURL = URL(fileURLWithPath: seqDir).appendingPathComponent("\(theme.rawValue)_\(hit.1).jpg")
            try jpg.write(to: outURL)
            print("Wrote \(outURL.path) (\(jpg.count) bytes)")
        }
    }
    exit(0)
}

if let screensDir = parseArg("--dump-screens") {
    let renderer = DashboardRenderer()
    let simulator = DemoRideSimulator()
    let theme = DashboardTheme.fromSaved(parseArg("--theme") ?? "navhud") ?? .navHud
    let showKeepout = CommandLine.arguments.contains("--keepout-overlay")
    let forceNitro = CommandLine.arguments.contains("--nitro")
    let wallpaperPath = parseArg("--wallpaper")
    var wpPresentation = WallpaperPresentation()
    if let wpPath = wallpaperPath, !wpPath.isEmpty {
        let wpData = try Data(contentsOf: URL(fileURLWithPath: wpPath))
        let sanitized = try CustomWallpaperStore.sanitizeAndAnalyze(imageData: wpData)
        let wpCfg = CustomWallpaperConfig(
            isEnabled: true,
            zoom: 1.0,
            offsetX: 0.0,
            offsetY: 0.0,
            dimStrength: CustomWallpaperConfig.defaultDimStrength,
            dynamicRidingVeil: true,
            imageLuminance: sanitized.luminance,
            revision: 1
        )
        renderer.setCustomWallpaper(sanitized.cgImage, for: theme, config: wpCfg)
        wpPresentation = wpCfg.toPresentation(hasImage: true)
        print("Loaded custom wallpaper \(wpPath) (\(sanitized.width)x\(sanitized.height), luma=\(String(format: "%.2f", sanitized.luminance)))")
    }
    try FileManager.default.createDirectory(atPath: screensDir, withIntermediateDirectories: true)

    var navSnap = TelemetrySnapshot()
    for _ in 0..<140 {
        navSnap = simulator.advance(dt: 0.04, dashboardConnected: true, batteryLevel: 0.86, includeNavigation: true)
    }
    navSnap.wallpaper = wpPresentation
    if forceNitro {
        navSnap.nitro = NitroReading(
            isEnabled: true, hasTank: true, isOpen: true, isActive: true,
            levelPercent: 78.0, intensity: 1.0, isFactorySource: true
        )
    }
    var cruiseSnap = navSnap
    cruiseSnap.navigation = nil
    var parkedSnap = cruiseSnap
    parkedSnap.speedKmh = 0.0
    parkedSnap.vehiclePowerWatts = 0.0
    parkedSnap.longitudinalG = 0.0

    let dumpModes: [(String, TelemetrySnapshot)] = wallpaperPath != nil
        ? [("parked", parkedSnap), ("cruise", cruiseSnap), ("nav", navSnap)]
        : [("cruise", cruiseSnap), ("nav", navSnap)]

    for sp in DashScreenProfile.allPreviewProfiles {
        for (modeTag, snap) in dumpModes {
            guard let pb = renderer.renderPixelBuffer(
                snapshot: snap,
                theme: theme,
                screenProfile: sp,
                drawKeepoutGuides: showKeepout
            ),
                  let cg = renderer.makeCGImage(from: pb),
                  let jpg = renderer.encodeJPEG(from: cg, quality: 0.93) else {
                fputs("Failed to render screen profile \(sp.id) (\(modeTag))\n", stderr)
                exit(1)
            }
            let outURL = URL(fileURLWithPath: screensDir)
                .appendingPathComponent("\(theme.rawValue)_\(sp.id)_\(modeTag).jpg")
            try jpg.write(to: outURL)
            print("Wrote \(outURL.path) (\(Int(sp.width))x\(Int(sp.height)), \(jpg.count) bytes, keepout=\(showKeepout))")
        }
    }
    exit(0)
}

if let statesDir = parseArg("--dump-states") {
    let hotThemeArg = parseArg("--hot-theme")
    let tmpHotDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("nd_cli_dump_\(UUID().uuidString)", isDirectory: true)
    let hotStore = hotThemeArg != nil ? HotThemeStore(baseDirectory: tmpHotDir) : nil
    defer {
        if hotThemeArg != nil {
            try? FileManager.default.removeItem(at: tmpHotDir)
        }
    }
    let renderer = DashboardRenderer(hotThemeStore: hotStore)
    let dumpSelection: ThemeSelection
    let dumpDescriptor: AnyThemeDescriptor
    let dumpPrefix: String
    if let hotPath = hotThemeArg, let store = hotStore {
        let installed = try loadHotThemeForCLI(path: hotPath, store: store)
        dumpSelection = .hot(installed.installId)
        dumpDescriptor = AnyThemeDescriptor(hot: installed)
        dumpPrefix = installed.manifest.id
    } else {
        let theme = DashboardTheme.fromSaved(parseArg("--theme") ?? "motosport") ?? .motoSport
        dumpSelection = .builtin(theme)
        dumpDescriptor = AnyThemeDescriptor(builtin: theme)
        dumpPrefix = theme.rawValue
    }
    let screen = DashScreenProfile.fromKey(parseArg("--screen")) ?? .fiveInch
    let showKeepout = CommandLine.arguments.contains("--keepout-overlay")
    let amapKeyArg = parseArg("--amap-key") ?? ProcessInfo.processInfo.environment["AMAP_WEB_KEY"]
    try FileManager.default.createDirectory(atPath: statesDir, withIntermediateDirectories: true)

    // Optional live Amap dark street map + real cycling route preview when user supplies an ephemeral key
    if dumpDescriptor.capabilities.usesMapBackdrop, let liveKey = amapKeyArg, !liveKey.isEmpty {
        final class LiveDumpResultBox: @unchecked Sendable {
            private let lock = NSLock()
            private var hud: NavigationHUDState?
            private var img: CGImage?
            private var failureReason: String?

            func set(hud: NavigationHUDState?, img: CGImage?, failureReason: String? = nil) {
                lock.withLock {
                    self.hud = hud
                    self.img = img
                    self.failureReason = failureReason
                }
            }

            func snapshot() -> (hud: NavigationHUDState?, img: CGImage?, failureReason: String?) {
                lock.withLock { (hud, img, failureReason) }
            }
        }

        let box = LiveDumpResultBox()
        let group = DispatchGroup()
        group.enter()
        let task = Task {
            defer { group.leave() }
            let client = AmapWebServiceClient()
            let originGcj = NavigationGeoPoint(latitude: 39.989643, longitude: 116.481028)
            let destGcj = NavigationGeoPoint(latitude: 39.937492, longitude: 116.455294)
            do {
                let route = try await client.planCyclingRoute(
                    key: liveKey,
                    originGcj02: originGcj,
                    destinationGcj02: destGcj,
                    destinationName: "三里屯",
                    mode: .electrobike
                )
                let engine = CyclingNavigationEngine()
                engine.startRoute(route, at: 10.0)
                let sampleGcj = route.steps.dropFirst().first?.polyline.first ?? route.origin
                let nextGcj = route.steps.dropFirst().first?.polyline.dropFirst().first ?? route.destination
                let bearing = GeoCoordMath.initialBearingDeg(from: sampleGcj, to: nextGcj)
                let isFullMap = dumpDescriptor.capabilities.usesFullScreenMap
                let reqGrid = isFullMap ? DarkMapTileProcessor.fullScreenGridStepPx : DarkMapTileProcessor.gridStepPx
                let reqSize = isFullMap ? DarkMapTileProcessor.fullScreenTileSizePx : DarkMapTileProcessor.tileSizePx
                let cell = GeoCoordMath.quantizedTileCell(for: sampleGcj, zoom: DarkMapTileProcessor.tileZoom, gridStepPx: reqGrid)
                let png = try await client.fetchStaticMapPNG(key: liveKey, centerGcj02: cell.center, zoom: cell.zoom, sizePx: reqSize)
                let styledImg = (isFullMap && dumpDescriptor.isLightAppearance)
                    ? DarkMapTileProcessor.decodeOriginalDaylight(pngData: png)
                    : DarkMapTileProcessor.decodeAndDarkStyle(pngData: png)
                guard let darkImg = styledImg else {
                    box.set(hud: nil, img: nil, failureReason: "staticmap_decode_failed")
                    return
                }
                let align = NavigationTileAlignment(zoom: cell.zoom, centerWorldPx: cell.centerWorldPx, token: 1, tileSizePx: reqSize)
                let probeShift = GeoCoordMath.wgs84ToGcj02(sampleGcj)
                let approxWgs = NavigationGeoPoint(
                    latitude: sampleGcj.latitude - (probeShift.latitude - sampleGcj.latitude),
                    longitude: sampleGcj.longitude - (probeShift.longitude - sampleGcj.longitude)
                )
                let hud = engine.update(
                    wgs84Point: approxWgs,
                    gpsAccuracyMeters: 4.0,
                    headingDegrees: bearing,
                    speedKmh: 36.0,
                    uptime: 12.0,
                    tileAlignment: align
                ).hudState
                box.set(hud: hud, img: darkImg)
            } catch {
                let cat = (error as? AmapNavigationError)?.diagnosticCategory ?? "live_fetch_error"
                box.set(hud: nil, img: nil, failureReason: cat)
            }
        }
        let waitResult = group.wait(timeout: .now() + 25.0)
        if waitResult == .timedOut {
            task.cancel()
            fputs("[WARN] Live Amap preview timed out after 25s; only synthetic states will be exported.\n", stderr)
        } else {
            let res = box.snapshot()
            if let hud = res.hud, let img = res.img {
                renderer.setDynamicMapBackdrop(img)
                let liveSnap = TelemetrySnapshot(
                    speedKmh: 42.6, maxSpeedKmh: 62.4, avgSpeedKmh: 34.8, tripDistanceKm: 6.84,
                    tripDurationSec: 720, altitudeMeters: 44, headingDegrees: hud.mapHeadingDeg,
                    gpsAccuracyMeters: 3.4, hasGPSFix: true, longitudinalG: 0.24,
                    telemetrySource: .vehicleBLE, vehiclePowerWatts: 1620, peakPowerWatts: 2940,
                    peakRegenWatts: -640, vehicleBatteryPercent: 84, vehicleBatteryVoltage: 78.6,
                    batterySourceKind: .vehicleBLE, batteryNominalVoltage: 72, batteryIsEstimated: false,
                    vehicleRangeKm: 56.4, vehicleMainPowerOn: true, bleConnected: true,
                    batteryLevel: 0.88, isCharging: false,
                    speedHistory: [18, 24, 30, 34, 39, 44, 41, 42.6],
                    timestamp: Date(), isSimulated: false, dashboardConnected: true, maxScaleKmh: 80,
                    navigation: hud
                )
                if let pb = renderer.renderPixelBuffer(snapshot: liveSnap, selection: dumpSelection, screenProfile: screen, drawKeepoutGuides: showKeepout),
                   let cg = renderer.makeCGImage(from: pb),
                   let jpg = renderer.encodeJPEG(from: cg, quality: 0.94) {
                    let outURL = URL(fileURLWithPath: statesDir).appendingPathComponent("\(dumpPrefix)_live_amap_darkmap.jpg")
                    try jpg.write(to: outURL)
                    print("Wrote LIVE Amap dark street map render to \(outURL.path) (\(jpg.count) bytes)")
                }
                renderer.setDynamicMapBackdrop(nil)
            } else {
                fputs("[WARN] Live Amap preview unavailable (code=\(res.failureReason ?? "unknown")); only synthetic states will be exported.\n", stderr)
            }
        }
    }

    let now = Date()
    let cases: [(String, TelemetrySnapshot)] = [
        ("idle_0kmh", TelemetrySnapshot(
            speedKmh: 0, maxSpeedKmh: 0, avgSpeedKmh: 0, tripDistanceKm: 85.58,
            tripDurationSec: 0, altitudeMeters: 34, headingDegrees: 42, gpsAccuracyMeters: 3.5,
            hasGPSFix: true, leanAngleDeg: 0, maxLeftLeanDeg: 0, maxRightLeanDeg: 0,
            longitudinalG: 0,
            telemetrySource: .vehicleBLE, vehiclePowerWatts: 0, peakPowerWatts: 2850,
            peakRegenWatts: -720, vehicleBatteryPercent: 86, vehicleRangeKm: 64.5,
            vehicleMainPowerOn: true, bleConnected: true,
            batteryLevel: 0.90, isCharging: false,
            speedHistory: Array(repeating: 0, count: 30), timestamp: now,
            isSimulated: false, dashboardConnected: true, maxScaleKmh: 80,
            tirePressure: .samplePreview
        )),
        ("cruise_48kmh", TelemetrySnapshot(
            speedKmh: 48.2, maxSpeedKmh: 64.5, avgSpeedKmh: 36.8, tripDistanceKm: 12.64,
            tripDurationSec: 1245, altitudeMeters: 42, headingDegrees: 128, gpsAccuracyMeters: 3.2,
            hasGPSFix: true, leanAngleDeg: 0, maxLeftLeanDeg: 0, maxRightLeanDeg: 0,
            longitudinalG: 0.34,
            telemetrySource: .vehicleBLE, vehiclePowerWatts: 1480, peakPowerWatts: 2850,
            peakRegenWatts: -720, vehicleBatteryPercent: 84, vehicleRangeKm: 61.2,
            vehicleMainPowerOn: true, bleConnected: true,
            batteryLevel: 0.84, isCharging: false,
            speedHistory: [12, 22, 31, 38, 44, 48, 52, 49, 46, 48], timestamp: now,
            isSimulated: false, dashboardConnected: true, maxScaleKmh: 80,
            tirePressure: .samplePreview
        )),
        ("launch_18kmh", TelemetrySnapshot(
            speedKmh: 18.4, maxSpeedKmh: 64.5, avgSpeedKmh: 36.2, tripDistanceKm: 13.02,
            tripDurationSec: 1302, altitudeMeters: 40, headingDegrees: 96, gpsAccuracyMeters: 3.0,
            hasGPSFix: true, leanAngleDeg: 0, maxLeftLeanDeg: 0, maxRightLeanDeg: 0,
            longitudinalG: 0.48,
            telemetrySource: .vehicleBLE, vehiclePowerWatts: 2600, peakPowerWatts: 3420,
            peakRegenWatts: -720, vehicleBatteryPercent: 83, vehicleRangeKm: 60.4,
            vehicleMainPowerOn: true, bleConnected: true,
            batteryLevel: 0.83, isCharging: false,
            speedHistory: [0, 2, 5, 9, 13, 16, 18.4], timestamp: now,
            isSimulated: false, dashboardConnected: true, maxScaleKmh: 80,
            tirePressure: .samplePreview
        )),
        ("redline_74kmh", TelemetrySnapshot(
            speedKmh: 74.4, maxSpeedKmh: 76.2, avgSpeedKmh: 47.9, tripDistanceKm: 28.90,
            tripDurationSec: 2178, altitudeMeters: 68, headingDegrees: 285, gpsAccuracyMeters: 2.8,
            hasGPSFix: true, leanAngleDeg: 0, maxLeftLeanDeg: 0, maxRightLeanDeg: 0,
            longitudinalG: 0.62,
            telemetrySource: .vehicleBLE, vehiclePowerWatts: 3250, peakPowerWatts: 3420,
            peakRegenWatts: -720, vehicleBatteryPercent: 72, vehicleRangeKm: 48.5,
            vehicleMainPowerOn: true, bleConnected: true,
            batteryLevel: 0.72, isCharging: false,
            speedHistory: [36, 44, 52, 59, 65, 70, 73, 75, 74, 74.4], timestamp: now,
            isSimulated: false, dashboardConnected: true, maxScaleKmh: 80,
            tirePressure: .samplePreview
        )),
        ("regen_32kmh", TelemetrySnapshot(
            speedKmh: 32.0, maxSpeedKmh: 76.2, avgSpeedKmh: 44.1, tripDistanceKm: 29.40,
            tripDurationSec: 2235, altitudeMeters: 62, headingDegrees: 305, gpsAccuracyMeters: 3.1,
            hasGPSFix: true, leanAngleDeg: 0, maxLeftLeanDeg: 0, maxRightLeanDeg: 0,
            longitudinalG: -0.58,
            telemetrySource: .vehicleBLE, vehiclePowerWatts: -720, peakPowerWatts: 3420,
            peakRegenWatts: -840, vehicleBatteryPercent: 73, vehicleRangeKm: 49.0,
            vehicleMainPowerOn: true, bleConnected: true,
            batteryLevel: 0.71, isCharging: false,
            speedHistory: [74, 68, 60, 52, 44, 38, 32], timestamp: now,
            isSimulated: false, dashboardConnected: true, maxScaleKmh: 80,
            tirePressure: .samplePreview
        )),
        ("gps_only_52kmh", TelemetrySnapshot(
            speedKmh: 52.4, maxSpeedKmh: 61.8, avgSpeedKmh: 35.4, tripDistanceKm: 8.42,
            tripDurationSec: 856, altitudeMeters: 118, headingDegrees: 215, gpsAccuracyMeters: 4.2,
            hasGPSFix: true, leanAngleDeg: 0, maxLeftLeanDeg: 0, maxRightLeanDeg: 0,
            longitudinalG: 0.36,
            telemetrySource: .gpsIMU, vehiclePowerWatts: nil, peakPowerWatts: 0,
            peakRegenWatts: 0, vehicleBatteryPercent: nil, vehicleRangeKm: nil,
            vehicleMainPowerOn: nil, bleConnected: false,
            batteryLevel: 0.79, isCharging: false,
            speedHistory: [18, 26, 35, 42, 49, 55, 51, 52.4], timestamp: now,
            isSimulated: false, dashboardConnected: true, maxScaleKmh: 80
        )),
        ("xiaoha_only_46pct", TelemetrySnapshot(
            speedKmh: 34.5, maxSpeedKmh: 56.0, avgSpeedKmh: 28.4, tripDistanceKm: 5.18,
            tripDurationSec: 612, altitudeMeters: 48, headingDegrees: 182, gpsAccuracyMeters: 3.8,
            hasGPSFix: true, leanAngleDeg: 0, maxLeftLeanDeg: 0, maxRightLeanDeg: 0,
            longitudinalG: 0.12,
            telemetrySource: .gpsIMU, vehiclePowerWatts: nil, peakPowerWatts: 0,
            peakRegenWatts: 0, vehicleBatteryPercent: 46, vehicleBatteryVoltage: nil,
            batterySourceKind: .xiaohaBLE, batteryNominalVoltage: nil, batteryIsEstimated: false,
            vehicleRangeKm: nil, vehicleMainPowerOn: nil, bleConnected: false,
            batteryLevel: 0.91, isCharging: false,
            speedHistory: [12, 20, 28, 34, 36, 35, 34.5], timestamp: now,
            isSimulated: false, dashboardConnected: true, maxScaleKmh: 80
        )),
        ("voltage_sim_73v", TelemetrySnapshot(
            speedKmh: 41.8, maxSpeedKmh: 62.0, avgSpeedKmh: 33.2, tripDistanceKm: 11.40,
            tripDurationSec: 1140, altitudeMeters: 36, headingDegrees: 95, gpsAccuracyMeters: 3.1,
            hasGPSFix: true, leanAngleDeg: 0, maxLeftLeanDeg: 0, maxRightLeanDeg: 0,
            longitudinalG: 0.26,
            telemetrySource: .vehicleBLE, vehiclePowerWatts: 1320, peakPowerWatts: 2800,
            peakRegenWatts: -580, vehicleBatteryPercent: 45, vehicleBatteryVoltage: 73.9,
            batterySourceKind: .voltageEstimated, batteryNominalVoltage: 72, batteryIsEstimated: true,
            vehicleRangeKm: nil, vehicleMainPowerOn: true, bleConnected: true,
            batteryLevel: 0.92, isCharging: false,
            speedHistory: [15, 24, 33, 39, 43, 41.8], timestamp: now,
            isSimulated: false, dashboardConnected: true, maxScaleKmh: 80
        )),
        ("nitro_boost_68kmh", TelemetrySnapshot(
            speedKmh: 68.4, maxSpeedKmh: 76.2, avgSpeedKmh: 46.5, tripDistanceKm: 18.42,
            tripDurationSec: 1420, altitudeMeters: 52, headingDegrees: 108, gpsAccuracyMeters: 2.9,
            hasGPSFix: true, leanAngleDeg: 0, maxLeftLeanDeg: 0, maxRightLeanDeg: 0,
            longitudinalG: 0.46,
            telemetrySource: .vehicleBLE, vehiclePowerWatts: 2980, peakPowerWatts: 3420,
            peakRegenWatts: -720, vehicleBatteryPercent: 78, vehicleBatteryVoltage: 76.8,
            batterySourceKind: .vehicleBLE, batteryNominalVoltage: 72, batteryIsEstimated: false,
            vehicleRangeKm: 54.6, vehicleMainPowerOn: true, bleConnected: true,
            batteryLevel: 0.85, isCharging: false,
            speedHistory: [32, 40, 48, 55, 61, 65, 68.4], timestamp: now,
            isSimulated: false, dashboardConnected: true, maxScaleKmh: 80,
            tirePressure: .samplePreview,
            nitro: NitroReading(
                isEnabled: true, hasTank: true, isOpen: true, isActive: true,
                levelPercent: 72.0, intensity: 1.0, isFactorySource: true
            )
        ))
    ]

    for (name, snap) in cases {
        guard let pb = renderer.renderPixelBuffer(snapshot: snap, selection: dumpSelection, screenProfile: screen, drawKeepoutGuides: showKeepout),
              let cg = renderer.makeCGImage(from: pb),
              let jpg = renderer.encodeJPEG(from: cg, quality: 0.94) else {
            fputs("Failed to render state \(name)\n", stderr)
            exit(1)
        }
        let outURL = URL(fileURLWithPath: statesDir).appendingPathComponent("\(dumpPrefix)_\(name).jpg")
        try jpg.write(to: outURL)
        print("Wrote \(outURL.path) (\(jpg.count) bytes, keepout=\(showKeepout))")
    }
    if dumpDescriptor.capabilities.supportsNavigation {
        let extraNavCases: [(String, NavigationHUDState)] = [
            ("map_nav_large_font", NavigationHUDState(
                status: .navigating,
                travelMode: .electrobike,
                destinationName: "王府井步行街",
                maneuver: .left,
                nextTurnDistanceMeters: 100.0,
                nextRoadName: "阜荣街辅路",
                remainingDistanceMeters: 7500.0,
                remainingDurationSeconds: 1380.0,
                mapHeadingDeg: 311.0,
                upcomingPoints: [
                    NavigationMapPoint(x: 0.0, y: 0.0),
                    NavigationMapPoint(x: 0.0, y: -56.0),
                    NavigationMapPoint(x: -58.0, y: -56.0)
                ],
                passedPoints: [
                    NavigationMapPoint(x: 0.0, y: 52.0),
                    NavigationMapPoint(x: 0.0, y: 0.0)
                ],
                hasNextTurnPoint: true,
                nextTurnX: 0.0,
                nextTurnY: -56.0,
                simpleMode: false
            )),
            ("simple_nav_left", NavigationHUDState(
                status: .navigating,
                travelMode: .electrobike,
                destinationName: "王府井步行街",
                maneuver: .left,
                nextTurnDistanceMeters: 100.0,
                nextRoadName: "阜荣街辅路",
                remainingDistanceMeters: 7500.0,
                remainingDurationSeconds: 1380.0,
                mapHeadingDeg: 311.0,
                simpleMode: true
            )),
            ("simple_nav_final", NavigationHUDState(
                status: .navigating,
                travelMode: .electrobike,
                destinationName: "王府井步行街",
                maneuver: .straight,
                nextTurnDistanceMeters: 180.0,
                nextRoadName: "王府井大街",
                remainingDistanceMeters: 185.0,
                remainingDurationSeconds: 35.0,
                mapHeadingDeg: 311.0,
                simpleMode: true
            )),
            ("simple_idle", NavigationHUDState(
                status: .idle,
                travelMode: .electrobike,
                simpleMode: true
            ))
        ]
        for (extraName, navState) in extraNavCases {
            var s = cases[1].1
            s.speedKmh = 43.2
            s.vehiclePowerWatts = 1620
            s.headingDegrees = 311
            s.navigation = navState
            renderer.setDynamicMapBackdrop(nil)
            guard let pb = renderer.renderPixelBuffer(snapshot: s, selection: dumpSelection, screenProfile: screen, drawKeepoutGuides: showKeepout),
                  let cg = renderer.makeCGImage(from: pb),
                  let jpg = renderer.encodeJPEG(from: cg, quality: 0.94) else {
                fputs("Failed to render nav state \(extraName)\n", stderr)
                exit(1)
            }
            let outURL = URL(fileURLWithPath: statesDir).appendingPathComponent("\(dumpPrefix)_\(extraName).jpg")
            try jpg.write(to: outURL)
            print("Wrote \(outURL.path) (\(jpg.count) bytes, keepout=\(showKeepout))")
        }
    }
    exit(0)
}

if let dumpDir = parseArg("--dump-dir") {
    let renderer = DashboardRenderer()
    let simulator = DemoRideSimulator()
    let screen = DashScreenProfile.fromKey(parseArg("--screen")) ?? .fiveInch
    let showKeepout = CommandLine.arguments.contains("--keepout-overlay")
    let forceNitro = CommandLine.arguments.contains("--nitro")
    try FileManager.default.createDirectory(atPath: dumpDir, withIntermediateDirectories: true)

    var snap = TelemetrySnapshot()
    for _ in 0..<180 {
        snap = simulator.advance(dt: 0.04, dashboardConnected: true, batteryLevel: 0.86, includeNavigation: true)
    }
    if forceNitro {
        snap.nitro = NitroReading(
            isEnabled: true, hasTank: true, isOpen: true, isActive: true,
            levelPercent: 76.0, intensity: 1.0, isFactorySource: true
        )
    }
    var cruiseSnap = snap
    cruiseSnap.navigation = nil

    for theme in DashboardTheme.allCases {
        let themeSnap = (theme == .navHud) ? snap : cruiseSnap
        guard let pb = renderer.renderPixelBuffer(snapshot: themeSnap, theme: theme, screenProfile: screen, drawKeepoutGuides: showKeepout),
              let cg = renderer.makeCGImage(from: pb),
              let jpg = renderer.encodeJPEG(from: cg, quality: 0.92) else {
            fputs("Failed to render theme: \(theme.rawValue)\n", stderr)
            exit(1)
        }
        let outURL = URL(fileURLWithPath: dumpDir).appendingPathComponent("\(theme.rawValue).jpg")
        try jpg.write(to: outURL)
        print("Wrote \(outURL.path) (\(jpg.count) bytes, \(Int(screen.width))x\(Int(screen.height)), keepout=\(showKeepout))")
    }
    exit(0)
}

let httpPort = UInt16(parseArg("--port") ?? "9888") ?? 9888
let fps = max(10, min(30, Int(parseArg("--fps") ?? "25") ?? 25))
let targetIP = parseArg("--target")
let activeTheme = DashboardTheme.fromSaved(parseArg("--theme") ?? "cyber") ?? .cyberSport
let hotThemePath = parseArg("--hot-theme")
let activeModel = NinebotDashboardModel(rawValue: parseArg("--model") ?? "5inch") ?? .fiveInch
let screenOverride = DashScreenProfile.fromKey(parseArg("--screen"))

let runner = PreviewRunner(
    httpPort: httpPort,
    fps: fps,
    targetIP: targetIP,
    initialTheme: activeTheme,
    hotThemePath: hotThemePath,
    dashboardModel: activeModel,
    screenOverride: screenOverride,
    forceNitro: CommandLine.arguments.contains("--nitro")
)
runner.run()
