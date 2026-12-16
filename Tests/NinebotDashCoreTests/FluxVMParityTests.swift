// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import CoreGraphics
import CoreVideo
import Foundation
import XCTest
@testable import NinebotDashCore

/// Deterministic recording `DashCanvas` used to prove 1:1 draw-call parity between
/// natively compiled Swift themes and dynamically hot-loaded `FluxVM` themes.
final class RecordingDashCanvas: DashCanvas {
    var screen: DashScreenProfile
    var ops: [String] = []
    var saveDepth: Int = 0
    var hasCustomWallpaper: Bool = false

    init(screen: DashScreenProfile = .fiveInch) {
        self.screen = screen
    }

    private func q(_ v: Double) -> String {
        if !v.isFinite { return "nan" }
        let rounded = (v * 100.0).rounded() / 100.0
        return String(format: "%.2f", rounded == 0 ? 0.0 : rounded)
    }

    private func qc(_ c: DashColor) -> String {
        "\(q(c.r)),\(q(c.g)),\(q(c.b)),\(q(c.a))"
    }

    private func qr(_ r: DashRect) -> String {
        "\(q(r.x)),\(q(r.y)),\(q(r.width)),\(q(r.height))"
    }

    func save() { saveDepth += 1; ops.append("save") }
    func restore() { saveDepth -= 1; ops.append("restore") }
    func translate(dx: Double, dy: Double) { ops.append("translate:\(q(dx)),\(q(dy))") }
    func scale(sx: Double, sy: Double) { ops.append("scale:\(q(sx)),\(q(sy))") }
    func clipRect(rect: DashRect) { ops.append("clipRect:\(qr(rect))") }
    func clipPath(path: DashPath, evenOdd: Bool) { ops.append("clipPath:\(path.ops.count):\(evenOdd)") }
    func clipStrokedPath(path: DashPath, lineWidth: Double, cap: DashLineCap, join: DashLineJoin) {
        ops.append("clipStrokedPath:\(path.ops.count):\(q(lineWidth)):\(cap.rawValue):\(join.rawValue)")
    }
    func clipOutKeepouts() { ops.append("clipOutKeepouts") }
    func setShadow(blur: Double, color: DashColor) { ops.append("setShadow:\(q(blur)):\(qc(color))") }
    func clearShadow() { ops.append("clearShadow") }
    func setFontDesign(design: DashFontDesign) { ops.append("setFontDesign:\(design.rawValue)") }
    func fillRect(rect: DashRect, color: DashColor) { ops.append("fillRect:\(qr(rect)):\(qc(color))") }
    func fillPath(path: DashPath, color: DashColor) { ops.append("fillPath:\(path.ops.count):\(qc(color))") }
    func strokePath(path: DashPath, color: DashColor, lineWidth: Double, cap: DashLineCap, join: DashLineJoin, dash: [Double]?) {
        ops.append("strokePath:\(path.ops.count):\(qc(color)):\(q(lineWidth)):\(cap.rawValue):\(join.rawValue):\(dash?.count ?? -1)")
    }
    func fillCircle(cx: Double, cy: Double, radius: Double, color: DashColor) {
        ops.append("fillCircle:\(q(cx)),\(q(cy)),\(q(radius)):\(qc(color))")
    }
    func drawLine(x1: Double, y1: Double, x2: Double, y2: Double, color: DashColor, width: Double, cap: DashLineCap) {
        ops.append("drawLine:\(q(x1)),\(q(y1)),\(q(x2)),\(q(y2)):\(qc(color)):\(q(width)):\(cap.rawValue)")
    }
    func drawArc(cx: Double, cy: Double, radius: Double, startDeg: Double, endDeg: Double, color: DashColor, lineWidth: Double, cap: DashLineCap) {
        ops.append("drawArc:\(q(cx)),\(q(cy)),\(q(radius)),\(q(startDeg)),\(q(endDeg)):\(qc(color)):\(q(lineWidth)):\(cap.rawValue)")
    }
    func drawPill(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {
        ops.append("drawPill:\(qr(rect)):\(qc(fill)):\(qc(stroke)):\(q(radius))")
    }
    func drawSolidCard(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {
        ops.append("drawSolidCard:\(qr(rect)):\(qc(fill)):\(qc(stroke)):\(q(radius))")
    }
    func drawGlassCard(rect: DashRect) { ops.append("drawGlassCard:\(qr(rect))") }
    func fillLinearGradient(rect: DashRect, x1: Double, y1: Double, x2: Double, y2: Double, colors: [DashColor], locations: [Double]?) {
        ops.append("fillLinearGradient:\(qr(rect)):\(q(x1)),\(q(y1)),\(q(x2)),\(q(y2)):\(colors.count):\(locations?.count ?? -1)")
    }
    func drawRadialGlow(cx: Double, cy: Double, radius: Double, innerColor: DashColor, outerColor: DashColor) {
        ops.append("drawRadialGlow:\(q(cx)),\(q(cy)),\(q(radius)):\(qc(innerColor)):\(qc(outerColor))")
    }
    func drawRadialGradient(cx: Double, cy: Double, radius: Double, colors: [DashColor], locations: [Double]) {
        ops.append("drawRadialGradient:\(q(cx)),\(q(cy)),\(q(radius)):\(colors.count):\(locations.count)")
    }
    func drawText(
        text: String, x: Double, y: Double, size: Double, weight: DashFontWeight, color: DashColor,
        align: DashTextAlign, monoDigits: Bool, glowColor: DashColor?, skew: Double, kern: Double,
        strokeColor: DashColor?, strokeWidthPercent: Double
    ) {
        ops.append("drawText:\(text):\(q(x)),\(q(y)),\(q(size)):\(weight.rawValue):\(qc(color)):\(align.rawValue):\(monoDigits)")
    }
    func drawGradientText(
        text: String, x: Double, y: Double, size: Double, colors: [DashColor], glowColor: DashColor,
        skew: Double, align: DashTextAlign, kern: Double, horizontal: Bool
    ) {
        ops.append("drawGradientText:\(text):\(q(x)),\(q(y)),\(q(size)):\(colors.count):\(align.rawValue):\(horizontal)")
    }
    func drawImage(
        name: String, cx: Double, cy: Double, width: Double, height: Double,
        anchorX: Double, anchorY: Double, rotationDeg: Double, scaleX: Double, scaleY: Double,
        alpha: Double, additive: Bool
    ) {
        ops.append("drawImage:\(name):\(q(cx)),\(q(cy)),\(q(width)),\(q(height)):\(q(rotationDeg)):\(q(alpha)):\(additive)")
    }
    func drawCustomWallpaper(rect: DashRect) { ops.append("drawCustomWallpaper:\(qr(rect))") }
}

final class SpeedScaleRenderingTests: XCTestCase {
    func testDashboardSpeedLimitOnlyCapsCurrentSpeedIn25Mode() {
        let snapshot = TelemetrySnapshot(speedKmh: 47, maxSpeedKmh: 52, maxScaleKmh: 25)
        let display = snapshot.withDashboardSpeedLimit()
        XCTAssertEqual(display.speedKmh, 25)
        XCTAssertEqual(display.maxSpeedKmh, 52)
        XCTAssertEqual(snapshot.speedKmh, 47)
        XCTAssertEqual(TelemetrySnapshot(speedKmh: 24.5, maxScaleKmh: 25).withDashboardSpeedLimit().speedKmh, 24.5)
        XCTAssertEqual(TelemetrySnapshot(speedKmh: 25, maxScaleKmh: 25).withDashboardSpeedLimit().speedKmh, 25)
        XCTAssertEqual(TelemetrySnapshot(speedKmh: 65, maxScaleKmh: 60).withDashboardSpeedLimit().speedKmh, 65)
    }

    func testLowRangeDialsRenderTheirFullScaleTick() {
        let dialThemes: [DashboardTheme] = [
            .apexDial, .virtualCockpit, .motoSport, .trackPro, .cyberSport,
            .daylightClean, .firefly, .hyperdrive, .bigFish, .claudeNoble, .hajimiao
        ]

        for theme in dialThemes {
            let canvas = RecordingDashCanvas(screen: .fiveInch)
            dispatchRegisteredTheme(
                theme: theme,
                canvas: canvas,
                powerFX: PowerFXState(),
                reactiveFX: ReactiveThemeState(),
                snapshot: TelemetrySnapshot(speedKmh: 47, maxScaleKmh: 25).withDashboardSpeedLimit()
            )

            XCTAssertTrue(canvas.ops.contains { $0.hasPrefix("drawText:25:") }, theme.rawValue)
            if theme == .apexDial {
                XCTAssertEqual(canvas.ops.filter { $0.hasPrefix("drawText:25:") }.count, 2)
                XCTAssertFalse(canvas.ops.contains { $0.hasPrefix("drawText:47:") })
            }
        }
    }
}

final class FluxVMParityTests: XCTestCase {
    private static func repoRootURL() -> URL {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        return url
    }

    private func makeScenarios() -> [(String, TelemetrySnapshot)] {
        let ts = Date(timeIntervalSinceReferenceDate: 750_000_000.0)
        let ble = TelemetrySnapshot(
            speedKmh: 48.2, maxSpeedKmh: 64.5, avgSpeedKmh: 36.8, tripDistanceKm: 12.64,
            tripDurationSec: 1245, altitudeMeters: 42, headingDegrees: 128, gpsAccuracyMeters: 3.2,
            hasGPSFix: true, longitudinalG: 0.34,
            telemetrySource: .vehicleBLE, vehiclePowerWatts: 1480, peakPowerWatts: 2850,
            peakRegenWatts: -720, vehicleBatteryPercent: 84, vehicleBatteryVoltage: 79.4,
            batterySourceKind: .vehicleBLE, batteryNominalVoltage: 72,
            vehicleRangeKm: 61.2, vehicleMainPowerOn: true, bleConnected: true, batteryLevel: 0.84,
            speedHistory: [12, 22, 31, 38, 44, 48, 52, 49, 46, 48.2],
            timestamp: ts, isSimulated: false, dashboardConnected: true, maxScaleKmh: 80,
            tirePressure: .samplePreview, vehicleGear: .samplePreview
        )
        let gps = TelemetrySnapshot(
            speedKmh: 52.4, maxSpeedKmh: 61.8, avgSpeedKmh: 35.4, tripDistanceKm: 8.42,
            tripDurationSec: 856, altitudeMeters: 118, headingDegrees: 215, gpsAccuracyMeters: 4.2,
            hasGPSFix: true, longitudinalG: 0.36,
            telemetrySource: .gpsIMU, vehiclePowerWatts: nil, peakPowerWatts: 0,
            peakRegenWatts: 0, vehicleBatteryPercent: nil, vehicleRangeKm: nil,
            vehicleMainPowerOn: nil, bleConnected: false, batteryLevel: 0.88,
            speedHistory: [18, 26, 35, 42, 49, 55, 51, 52.4],
            timestamp: ts, isSimulated: false, dashboardConnected: true, maxScaleKmh: 80
        )
        let navState = NavigationHUDState(
            status: .navigating, travelMode: .electrobike, destinationName: "王府井步行街",
            maneuver: .left, nextTurnDistanceMeters: 120.0, nextRoadName: "阜荣街辅路",
            remainingDistanceMeters: 6400.0, remainingDurationSeconds: 1180.0, mapHeadingDeg: 311.0,
            upcomingPoints: [NavigationMapPoint(x: 0, y: 0), NavigationMapPoint(x: 0, y: -56), NavigationMapPoint(x: -58, y: -56)],
            passedPoints: [NavigationMapPoint(x: 0, y: 52), NavigationMapPoint(x: 0, y: 0)],
            hasNextTurnPoint: true, nextTurnX: 0, nextTurnY: -56, simpleMode: false
        )
        let nav = TelemetrySnapshot(
            speedKmh: 43.2, maxSpeedKmh: 62.4, avgSpeedKmh: 34.8, tripDistanceKm: 6.84,
            tripDurationSec: 720, altitudeMeters: 44, headingDegrees: 311, gpsAccuracyMeters: 3.4,
            hasGPSFix: true, longitudinalG: 0.24,
            telemetrySource: .vehicleBLE, vehiclePowerWatts: 1620, peakPowerWatts: 2940,
            peakRegenWatts: -640, vehicleBatteryPercent: 84, vehicleBatteryVoltage: 79.4,
            batterySourceKind: .vehicleBLE, batteryNominalVoltage: 72,
            vehicleRangeKm: 56.4, vehicleMainPowerOn: true, bleConnected: true, batteryLevel: 0.86,
            speedHistory: [18, 24, 30, 34, 39, 44, 41, 43.2],
            timestamp: ts, isSimulated: false, dashboardConnected: true, maxScaleKmh: 80,
            navigation: navState, tirePressure: .samplePreview, vehicleGear: .samplePreview
        )
        var nitro = ble
        nitro.nitro = NitroReading(
            isEnabled: true, hasTank: true, isOpen: true, isActive: true,
            levelPercent: 85.0, intensity: 1.0, isFactorySource: false, colorId: "purple", strobeDelaySec: 0.0
        )
        return [("ble", ble), ("gps", gps), ("nav", nav), ("nitro", nitro)]
    }

    func testAllCommunityThemesCompileAndMatchNativeDrawCalls() throws {
        let commDir = Self.repoRootURL().appendingPathComponent("Sources/NinebotDashCore/Themes/Community")
        let fm = FileManager.default
        let files = try fm.contentsOfDirectory(at: commDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        XCTAssertEqual(files.count, DashboardTheme.communityThemes.count, "Expected every registered built-in community theme source file")
        XCTAssertGreaterThanOrEqual(files.count, 15, "Expected at least 15 built-in community themes")
        let scenarios = makeScenarios()

        for fileURL in files {
            let source = try String(contentsOf: fileURL, encoding: .utf8)
            let header = try XCTUnwrap(
                HotThemePackageParser.parseNinebotThemeHeader(from: source),
                "Missing @ninebot-theme header in \(fileURL.lastPathComponent)"
            )
            let id = try XCTUnwrap(header["id"])
            let entry = try XCTUnwrap(header["entry"])
            let nitroEntry = header["nitroEntry"]
            let builtinTheme = try XCTUnwrap(DashboardTheme(rawValue: id), "Unknown builtin id \(id)")

            let program = try FluxCompiler.compile(source: source, entryName: entry, nitroEntryName: nitroEntry)
            // Verify `.fluxbc` cache round-trip as well!
            let cacheData = try program.encodeCacheData()
            let decoded = try XCTUnwrap(FluxProgram.decodeCacheData(cacheData, expectedSha256: program.sourceSha256))
            XCTAssertEqual(decoded, program, "Cache round-trip mismatch for \(fileURL.lastPathComponent)")

            // Compare rendering even when shared CI runners are slower than the app's startup budget.
            // Keep the runtime instruction limit and the normal per-frame limits.
            let instance: FluxModuleInstance
            do {
                instance = try FluxRuntime.instantiate(program: decoded, timeoutSeconds: 45.0)
            } catch {
                XCTFail("\(fileURL.lastPathComponent) failed to initialize: \(error)")
                continue
            }

            for (scenarioName, snap) in scenarios {
                let nativeCanvas = RecordingDashCanvas(screen: .fiveInch)
                let nativePower = PowerFXState()
                let nativeReactive = ReactiveThemeState()
                dispatchRegisteredTheme(
                    theme: builtinTheme,
                    canvas: nativeCanvas,
                    powerFX: nativePower,
                    reactiveFX: nativeReactive,
                    snapshot: snap
                )

                let vmCanvas = RecordingDashCanvas(screen: .fiveInch)
                let vmPower = PowerFXState()
                let vmReactive = ReactiveThemeState()
                let err = FluxRuntime.renderTheme(
                    instance: instance,
                    installId: "", // Empty installId so drawImage names compare 1:1 with native!
                    canvas: vmCanvas,
                    powerFX: vmPower,
                    reactiveFX: vmReactive,
                    snapshot: snap
                )
                XCTAssertNil(err, "\(fileURL.lastPathComponent) [\(scenarioName)] runtime fault: \(err?.localizedDescription ?? "")")
                XCTAssertEqual(vmCanvas.saveDepth, 0, "\(fileURL.lastPathComponent) unbalanced save depth")
                XCTAssertEqual(
                    vmCanvas.ops.count,
                    nativeCanvas.ops.count,
                    "\(fileURL.lastPathComponent) [\(scenarioName)] draw op count mismatch: VM=\(vmCanvas.ops.count) vs Native=\(nativeCanvas.ops.count)"
                )
                XCTAssertEqual(
                    vmCanvas.ops,
                    nativeCanvas.ops,
                    "\(fileURL.lastPathComponent) [\(scenarioName)] draw call parity mismatch"
                )

                // Also verify custom nitroEntry parity if declared (e.g., OutProudTheme)
                if nitroEntry != nil && scenarioName == "nitro" {
                    let nativeNitroFX = NitroOverlayFXState()
                    stepNitroOverlayFX(fx: nativeNitroFX, s: snap, themeKey: id)
                    let nativeNitroCanvas = RecordingDashCanvas(screen: .fiveInch)
                    dispatchRegisteredNitroEffect(
                        theme: builtinTheme,
                        canvas: nativeNitroCanvas,
                        nitroFX: nativeNitroFX,
                        powerFX: nativePower,
                        reactiveFX: nativeReactive,
                        snapshot: snap
                    )

                    let vmNitroFX = NitroOverlayFXState()
                    stepNitroOverlayFX(fx: vmNitroFX, s: snap, themeKey: id)
                    let vmNitroCanvas = RecordingDashCanvas(screen: .fiveInch)
                    let nitroCtx = makeNitroEffectContext(
                        canvas: vmNitroCanvas,
                        nitroFX: vmNitroFX,
                        powerFX: vmPower,
                        reactiveFX: vmReactive,
                        s: snap,
                        isLightTheme: builtinTheme.isLightAppearance
                    )
                    let nErr = FluxRuntime.renderNitro(
                        instance: instance,
                        installId: "",
                        canvas: vmNitroCanvas,
                        ctx: nitroCtx
                    )
                    XCTAssertNil(nErr, "\(fileURL.lastPathComponent) nitroEntry fault: \(nErr?.localizedDescription ?? "")")
                    XCTAssertEqual(vmNitroCanvas.ops, nativeNitroCanvas.ops, "\(fileURL.lastPathComponent) nitroEntry parity mismatch")
                }
            }
        }
    }

    func testSandboxBlocksInfiniteLoopRecursionAndUnwindsSaveStack() throws {
        let evilLoop = """
        import Foundation
        public func drawEvil(canvas: DashCanvas, powerFX: PowerFXState, reactiveFX: ReactiveThemeState, s: TelemetrySnapshot) {
            canvas.save()
            canvas.save()
            var i = 0
            while true {
                i += 1
            }
        }
        """
        let prog = try FluxCompiler.compile(source: evilLoop, entryName: "drawEvil")
        let inst = try FluxRuntime.instantiate(program: prog)
        let rec = RecordingDashCanvas()
        let snap = TelemetrySnapshot(speedKmh: 36.0)
        let err = FluxRuntime.renderTheme(
            instance: inst,
            installId: "hot.local.evil",
            canvas: rec,
            powerFX: PowerFXState(),
            reactiveFX: ReactiveThemeState(),
            snapshot: snap,
            instructionLimit: 5_000
        )
        XCTAssertNotNil(err)
        if case .instructionLimitExceeded = err {
            // expected
        } else {
            XCTFail("Expected instructionLimitExceeded, got \(String(describing: err))")
        }
        XCTAssertEqual(rec.saveDepth, 0, "Unmatched save() calls must be unwound on sandbox fault")
        XCTAssertTrue(rec.ops.contains(where: { $0.hasPrefix("drawText:36:") }), "Fail-safe speed HUD must render speed")
    }

    func testSandboxBlocksInfiniteRecursionAndScopedSprites() throws {
        let src = """
        import Foundation
        private func recurse(_ n: Int) -> Int {
            return recurse(n + 1)
        }
        public func drawRec(canvas: DashCanvas, powerFX: PowerFXState, reactiveFX: ReactiveThemeState, s: TelemetrySnapshot) {
            let _ = recurse(0)
        }
        """
        let prog = try FluxCompiler.compile(source: src, entryName: "drawRec")
        let inst = try FluxRuntime.instantiate(program: prog)
        let err = FluxRuntime.renderTheme(
            instance: inst,
            installId: "hot.alice.rec",
            canvas: RecordingDashCanvas(),
            powerFX: PowerFXState(),
            reactiveFX: ReactiveThemeState(),
            snapshot: TelemetrySnapshot()
        )
        if case .callDepthExceeded = err {
            // expected
        } else {
            XCTFail("Expected callDepthExceeded, got \(String(describing: err))")
        }

        // Verify drawImage sprite scoping
        let spriteSrc = """
        import Foundation
        public func drawSprite(canvas: DashCanvas, powerFX: PowerFXState, reactiveFX: ReactiveThemeState, s: TelemetrySnapshot) {
            canvas.drawImage(name: "cat_idle", cx: 100.0, cy: 100.0, width: 64.0, height: 64.0)
            canvas.drawImage(name: "__nav_map_backdrop", cx: 100.0, cy: 100.0, width: 64.0, height: 64.0)
        }
        """
        let spProg = try FluxCompiler.compile(source: spriteSrc, entryName: "drawSprite")
        let spInst = try FluxRuntime.instantiate(program: spProg)
        let spRec = RecordingDashCanvas()
        let spErr = FluxRuntime.renderTheme(
            instance: spInst,
            installId: "hot.alice.cat",
            canvas: spRec,
            powerFX: PowerFXState(),
            reactiveFX: ReactiveThemeState(),
            snapshot: TelemetrySnapshot()
        )
        XCTAssertNil(spErr)
        XCTAssertTrue(spRec.ops.contains(where: { $0.hasPrefix("drawImage:__hot__/hot.alice.cat/cat_idle:") }))
        XCTAssertTrue(spRec.ops.contains(where: { $0.hasPrefix("drawImage:__nav_map_backdrop:") }))
    }

    func testHotThemeCustomWallpaperRendersThroughDashboardRenderer() throws {
        let src = """
        import Foundation
        // @ninebot-theme
        // id: wp_probe
        // name: WP Probe
        // shortTag: WP
        // subtitle: Custom wallpaper probe
        // author: Tester
        // entry: drawWpProbe
        // reactive: true
        // navigation: true
        // mapBackdrop: true
        // customWallpaper: true
        public func drawWpProbe(canvas: DashCanvas, powerFX: PowerFXState, reactiveFX: ReactiveThemeState, s: TelemetrySnapshot) {
            let ctx = beginReactiveThemeFrame(themeKey: "wp_probe", canvas: canvas, state: reactiveFX, powerFX: powerFX, s: s)
            let _ = drawThemeBackdrop(canvas: canvas, ctx: ctx, fallbackOuterColor: rgba(0.0, 0.0, 0.0))
        }
        """
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("nd_hot_wp_test_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = HotThemeStore(baseDirectory: tempDir)
        let installed = try store.installFromFileMap(
            ["WpProbeTheme.swift": Data(src.utf8)],
            sourceKind: .directory,
            ownerSlug: "tester"
        )
        XCTAssertTrue(installed.manifest.capabilities.customWallpaper)
        XCTAssertTrue(AnyThemeDescriptor(hot: installed).capabilities.supportsCustomWallpaper)

        let renderer = DashboardRenderer(hotThemeStore: store)
        let snap = TelemetrySnapshot(speedKmh: 0.0)

        func samplePixel(_ pb: CVPixelBuffer, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
            CVPixelBufferLockBaseAddress(pb, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
            let base = CVPixelBufferGetBaseAddress(pb)!.assumingMemoryBound(to: UInt8.self)
            let stride = CVPixelBufferGetBytesPerRow(pb)
            let offset = y * stride + x * 4
            return (r: base[offset + 2], g: base[offset + 1], b: base[offset])
        }

        // Without custom wallpaper -> pure black fallback
        let pbNoWp = try XCTUnwrap(renderer.renderPixelBuffer(snapshot: snap, selection: .hot(installed.installId), screenProfile: .fiveInch))
        let pxOff = samplePixel(pbNoWp, x: 160, y: 160)
        XCTAssertEqual(pxOff.r, 0)
        XCTAssertEqual(pxOff.g, 0)
        XCTAssertEqual(pxOff.b, 0)

        // Create solid bright cyan wallpaper image (64x64)
        let cs = CGColorSpaceCreateDeviceRGB()
        let wpCtx = try XCTUnwrap(CGContext(
            data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 64 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        wpCtx.setFillColor(red: 0.0, green: 0.85, blue: 1.0, alpha: 1.0)
        wpCtx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        let wpImg = try XCTUnwrap(wpCtx.makeImage())

        let cfg = CustomWallpaperConfig(isEnabled: true, dimStrength: 0.40, dynamicRidingVeil: false, imageLuminance: 0.40)
        renderer.setCustomWallpaper(wpImg, forThemeId: installed.installId, supportsCustomWallpaper: true, config: cfg)
        let pbWithWp = try XCTUnwrap(renderer.renderPixelBuffer(snapshot: snap, selection: .hot(installed.installId), screenProfile: .fiveInch))
        let pxOn = samplePixel(pbWithWp, x: 160, y: 160)
        XCTAssertGreaterThan(Int(pxOn.b), 60, "Bound custom wallpaper should visibly illuminate hot-theme backdrop")
        XCTAssertGreaterThan(Int(pxOn.g), 40, "Bound custom wallpaper green channel should be visible")
    }

    func testWritableHostStateChannelsAndProtectedReadOnlyGuards() throws {
        let src = """
        import Foundation
        public func drawWritable(canvas: DashCanvas, powerFX: PowerFXState, reactiveFX: ReactiveThemeState, s: TelemetrySnapshot) {
            let prevProgress = reactiveFX.gearShiftProgress
            let prevPulse = reactiveFX.gearShiftPulse
            reactiveFX.navMix = 0.25
            reactiveFX.powerMix = 0.75
            reactiveFX.bleMix = 0.5
            reactiveFX.batteryMix = 0.6
            reactiveFX.tireMix = 0.4
            reactiveFX.gearMix = 0.9
            reactiveFX.nitroMix = 0.3
            reactiveFX.wallpaperRideMix = 0.42
            reactiveFX.wallpaperRideTarget = 0.84
            reactiveFX.gearShiftDirection = -1
            reactiveFX.gearShiftElapsedSec = 0.35
            reactiveFX.gearShiftProgress = prevProgress + 0.25
            reactiveFX.gearShiftPulse = prevPulse + 0.5
            reactiveFX.speedFrac = 0.62
            reactiveFX.scaleKW = 2.5
            reactiveFX.batFrac = 0.88
            reactiveFX.deltaSpeedFrac = 0.12
            reactiveFX.headingSmooth = 145.0
            reactiveFX.gPeak = 0.75
            reactiveFX.gPeakStamp = 12.5
            reactiveFX.lastHeading = 140.0
            reactiveFX.lastValidPowerWatts = 1950.0
            reactiveFX.powerDialWattsSmooth = 1800.0
            reactiveFX.powerDialGSmooth = 0.45
            reactiveFX.powerDialNeedleFrac = 0.72
            reactiveFX.powerDialShiftReset = true
            reactiveFX.powerDialGearHoldSec = 0.8
            reactiveFX.powerDialRegenActive = true
            reactiveFX.virtualPowerGear = 3
            reactiveFX.rheoActiveTier = 2
            reactiveFX.rheoPeakHoldSec = 0.6
            reactiveFX.rheoW1 = 0.1
            reactiveFX.rheoW2 = 0.8
            reactiveFX.rheoW3 = 0.1
            reactiveFX.rheoSliderPos = 0.55
            powerFX.holdWatts = 2400.0
            powerFX.holdStamp = 88.0
            powerFX.lastPeakWatts = 3200.0
            powerFX.lastPeakRegenWatts = -900.0
        }
        public func drawWritableNitro(canvas: DashCanvas, ctx: NitroEffectContext) {
            ctx.fx.strobeMix = 0.4
            ctx.fx.edgeSteadyMix = 0.5
            ctx.fx.shuttleMix = 0.6
            ctx.fx.takeoverMix = 0.7
            ctx.fx.entryElapsed = 1.2
            ctx.fx.effectTime = 3.4
            ctx.fx.ignitionFlash = 0.8
            ctx.fx.shuttlePhase = 0.22
            ctx.fx.strobePhase = 0.33
            ctx.fx.smoothedIntensity = 0.95
        }
        """
        let prog = try FluxCompiler.compile(source: src, entryName: "drawWritable", nitroEntryName: "drawWritableNitro")
        let inst = try FluxRuntime.instantiate(program: prog)
        let rfx = ReactiveThemeState()
        rfx.gearShiftProgress = 0.10
        rfx.gearShiftPulse = 0.20
        let pfx = PowerFXState()
        let canvas = RecordingDashCanvas()
        let snap = TelemetrySnapshot(speedKmh: 40.0)

        XCTAssertNil(FluxRuntime.renderTheme(instance: inst, installId: "hot.test.writable", canvas: canvas, powerFX: pfx, reactiveFX: rfx, snapshot: snap))
        XCTAssertEqual(rfx.gearShiftProgress, 0.35, accuracy: 0.0001)
        XCTAssertEqual(rfx.gearShiftPulse, 0.70, accuracy: 0.0001)
        XCTAssertEqual(rfx.gearShiftDirection, -1)
        XCTAssertEqual(rfx.gearShiftElapsedSec, 0.35, accuracy: 0.0001)
        XCTAssertEqual(rfx.navMix, 0.25, accuracy: 0.0001)
        XCTAssertEqual(rfx.wallpaperRideMix, 0.42, accuracy: 0.0001)
        XCTAssertEqual(rfx.powerDialNeedleFrac, 0.72, accuracy: 0.0001)
        XCTAssertTrue(rfx.powerDialShiftReset)
        XCTAssertTrue(rfx.powerDialRegenActive)
        XCTAssertEqual(rfx.virtualPowerGear, 3)
        XCTAssertEqual(rfx.rheoActiveTier, 2)
        XCTAssertEqual(rfx.rheoSliderPos, 0.55, accuracy: 0.0001)
        XCTAssertEqual(pfx.holdWatts, 2400.0, accuracy: 0.0001)
        XCTAssertEqual(pfx.lastPeakRegenWatts, -900.0, accuracy: 0.0001)

        // Second frame verifies cross-frame persistence
        XCTAssertNil(FluxRuntime.renderTheme(instance: inst, installId: "hot.test.writable", canvas: canvas, powerFX: pfx, reactiveFX: rfx, snapshot: snap))
        XCTAssertEqual(rfx.gearShiftProgress, 0.60, accuracy: 0.0001)

        let nfx = NitroOverlayFXState()
        let nitroCtx = makeNitroEffectContext(canvas: canvas, nitroFX: nfx, powerFX: pfx, reactiveFX: rfx, s: snap, isLightTheme: false)
        XCTAssertNil(FluxRuntime.renderNitro(instance: inst, installId: "hot.test.writable", canvas: canvas, ctx: nitroCtx))
        XCTAssertEqual(nfx.strobeMix, 0.4, accuracy: 0.0001)
        XCTAssertEqual(nfx.shuttlePhase, 0.22, accuracy: 0.0001)
        XCTAssertEqual(nfx.smoothedIntensity, 0.95, accuracy: 0.0001)

        // Protected lifecycle/clock/detection fields must remain read-only
        let protectedCases: [(String, String)] = [
            ("reactiveFX.activeThemeKey = \"hijack\"", "activeThemeKey"),
            ("reactiveFX.lastStamp = 0.0", "lastStamp"),
            ("reactiveFX.activeGearLabel = \"X2\"", "activeGearLabel"),
            ("powerFX.lastStamp = 0.0", "lastStamp"),
        ]
        for (stmt, field) in protectedCases {
            let badSrc = """
            import Foundation
            public func drawBad(canvas: DashCanvas, powerFX: PowerFXState, reactiveFX: ReactiveThemeState, s: TelemetrySnapshot) {
                \(stmt)
            }
            """
            let badProg = try FluxCompiler.compile(source: badSrc, entryName: "drawBad")
            let badInst = try FluxRuntime.instantiate(program: badProg)
            let err = FluxRuntime.renderTheme(instance: badInst, installId: "hot.test.bad", canvas: RecordingDashCanvas(), powerFX: PowerFXState(), reactiveFX: ReactiveThemeState(), snapshot: snap)
            XCTAssertNotNil(err, "Protected field \(field) should stay read-only")
        }

        let badNitroSrc = """
        import Foundation
        public func drawNoop(canvas: DashCanvas, powerFX: PowerFXState, reactiveFX: ReactiveThemeState, s: TelemetrySnapshot) {}
        public func drawBadNitro(canvas: DashCanvas, ctx: NitroEffectContext) {
            ctx.fx.activeMix = 1.0
        }
        """
        let badNitroProg = try FluxCompiler.compile(source: badNitroSrc, entryName: "drawNoop", nitroEntryName: "drawBadNitro")
        let badNitroInst = try FluxRuntime.instantiate(program: badNitroProg)
        let badNitroErr = FluxRuntime.renderNitro(instance: badNitroInst, installId: "hot.test.bad", canvas: RecordingDashCanvas(), ctx: nitroCtx)
        XCTAssertNotNil(badNitroErr, "NitroOverlayFXState.activeMix should stay read-only")
    }

    func testTopLevelGlobalMutationsAreFrameScoped() throws {
        let src = """
        import Foundation
        private var counter: Int = 10
        public func drawCounter(canvas: DashCanvas, powerFX: PowerFXState, reactiveFX: ReactiveThemeState, s: TelemetrySnapshot) {
            counter += 5
            reactiveFX.gearShiftProgress = toDouble(counter)
        }
        """
        let prog = try FluxCompiler.compile(source: src, entryName: "drawCounter")
        let inst = try FluxRuntime.instantiate(program: prog)
        let rfx = ReactiveThemeState()
        XCTAssertNil(FluxRuntime.renderTheme(instance: inst, installId: "hot.test.globals", canvas: RecordingDashCanvas(), powerFX: PowerFXState(), reactiveFX: rfx, snapshot: TelemetrySnapshot()))
        XCTAssertEqual(rfx.gearShiftProgress, 15.0, accuracy: 0.0001)
        // Next frame must start from original initialized global (10)
        XCTAssertNil(FluxRuntime.renderTheme(instance: inst, installId: "hot.test.globals", canvas: RecordingDashCanvas(), powerFX: PowerFXState(), reactiveFX: rfx, snapshot: TelemetrySnapshot()))
        XCTAssertEqual(rfx.gearShiftProgress, 15.0, accuracy: 0.0001)
    }
}
