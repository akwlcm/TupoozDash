// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash

import com.zyfzsi.ninebotdash.core.battery.BatterySourceKind
import com.zyfzsi.ninebotdash.core.hottheme.HotThemePackageParser
import com.zyfzsi.ninebotdash.core.navigation.NavigationHUDState
import com.zyfzsi.ninebotdash.core.navigation.NavigationManeuver
import com.zyfzsi.ninebotdash.core.navigation.NavigationMapPoint
import com.zyfzsi.ninebotdash.core.navigation.NavigationStatus
import com.zyfzsi.ninebotdash.core.navigation.NavigationTravelMode
import com.zyfzsi.ninebotdash.core.telemetry.DashboardTheme
import com.zyfzsi.ninebotdash.core.telemetry.NitroReading
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySource
import com.zyfzsi.ninebotdash.core.telemetry.TirePressureReading
import com.zyfzsi.ninebotdash.core.telemetry.VehicleGearReading
import com.zyfzsi.ninebotdash.core.telemetry.WallpaperPresentation
import com.zyfzsi.ninebotdash.renderer.*
import com.zyfzsi.ninebotdash.renderer.generated.*
import com.zyfzsi.ninebotdash.renderer.hottheme.FluxCompiler
import com.zyfzsi.ninebotdash.renderer.hottheme.FluxRuntime
import com.zyfzsi.ninebotdash.renderer.hottheme.FluxVMException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.util.Locale
import kotlin.math.round

private class RecordingDashCanvas(
    override val screen: DashScreenProfile = DashScreenProfile.FIVE_INCH,
    override val hasCustomWallpaper: Boolean = false
) : DashCanvas {
    val ops = ArrayList<String>()
    var saveDepth = 0

    private fun q(v: Double): String {
        if (!v.isFinite()) return "nan"
        val r = round(v * 100.0) / 100.0
        return String.format(Locale.US, "%.2f", if (r == 0.0) 0.0 else r)
    }

    private fun qc(c: DashColor) = "${q(c.r)},${q(c.g)},${q(c.b)},${q(c.a)}"
    private fun qr(r: DashRect) = "${q(r.x)},${q(r.y)},${q(r.width)},${q(r.height)}"

    override fun save() { saveDepth++; ops.add("save") }
    override fun restore() { saveDepth--; ops.add("restore") }
    override fun translate(dx: Double, dy: Double) { ops.add("translate:${q(dx)},${q(dy)}") }
    override fun scale(sx: Double, sy: Double) { ops.add("scale:${q(sx)},${q(sy)}") }
    override fun clipRect(rect: DashRect) { ops.add("clipRect:${qr(rect)}") }
    override fun clipPath(path: DashPath, evenOdd: Boolean) { ops.add("clipPath:${path.ops.size}:$evenOdd") }
    override fun clipStrokedPath(path: DashPath, lineWidth: Double, cap: DashLineCap, join: DashLineJoin) {
        ops.add("clipStrokedPath:${path.ops.size}:${q(lineWidth)}:$cap:$join")
    }
    override fun clipOutKeepouts() { ops.add("clipOutKeepouts") }
    override fun setShadow(blur: Double, color: DashColor) { ops.add("setShadow:${q(blur)}:${qc(color)}") }
    override fun clearShadow() { ops.add("clearShadow") }
    override fun setFontDesign(design: DashFontDesign) { ops.add("setFontDesign:$design") }
    override fun fillRect(rect: DashRect, color: DashColor) { ops.add("fillRect:${qr(rect)}:${qc(color)}") }
    override fun fillPath(path: DashPath, color: DashColor) { ops.add("fillPath:${path.ops.size}:${qc(color)}") }
    override fun strokePath(path: DashPath, color: DashColor, lineWidth: Double, cap: DashLineCap, join: DashLineJoin, dash: List<Double>?) {
        ops.add("strokePath:${path.ops.size}:${qc(color)}:${q(lineWidth)}:$cap:$join:${dash?.size ?: -1}")
    }
    override fun fillCircle(cx: Double, cy: Double, radius: Double, color: DashColor) {
        ops.add("fillCircle:${q(cx)},${q(cy)},${q(radius)}:${qc(color)}")
    }
    override fun drawLine(x1: Double, y1: Double, x2: Double, y2: Double, color: DashColor, width: Double, cap: DashLineCap) {
        ops.add("drawLine:${q(x1)},${q(y1)},${q(x2)},${q(y2)}:${qc(color)}:${q(width)}:$cap")
    }
    override fun drawArc(cx: Double, cy: Double, radius: Double, startDeg: Double, endDeg: Double, color: DashColor, lineWidth: Double, cap: DashLineCap) {
        ops.add("drawArc:${q(cx)},${q(cy)},${q(radius)},${q(startDeg)},${q(endDeg)}:${qc(color)}:${q(lineWidth)}:$cap")
    }
    override fun drawPill(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {
        ops.add("drawPill:${qr(rect)}:${qc(fill)}:${qc(stroke)}:${q(radius)}")
    }
    override fun drawSolidCard(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {
        ops.add("drawSolidCard:${qr(rect)}:${qc(fill)}:${qc(stroke)}:${q(radius)}")
    }
    override fun drawGlassCard(rect: DashRect) { ops.add("drawGlassCard:${qr(rect)}") }
    override fun fillLinearGradient(rect: DashRect, x1: Double, y1: Double, x2: Double, y2: Double, colors: List<DashColor>, locations: List<Double>?) {
        ops.add("fillLinearGradient:${qr(rect)}:${q(x1)},${q(y1)},${q(x2)},${q(y2)}:${colors.size}:${locations?.size ?: -1}")
    }
    override fun drawRadialGlow(cx: Double, cy: Double, radius: Double, innerColor: DashColor, outerColor: DashColor) {
        ops.add("drawRadialGlow:${q(cx)},${q(cy)},${q(radius)}:${qc(innerColor)}:${qc(outerColor)}")
    }
    override fun drawRadialGradient(cx: Double, cy: Double, radius: Double, colors: List<DashColor>, locations: List<Double>) {
        ops.add("drawRadialGradient:${q(cx)},${q(cy)},${q(radius)}:${colors.size}:${locations.size}")
    }
    override fun drawText(
        text: String, x: Double, y: Double, size: Double, weight: DashFontWeight, color: DashColor,
        align: DashTextAlign, monoDigits: Boolean, glowColor: DashColor?, skew: Double, kern: Double,
        strokeColor: DashColor?, strokeWidthPercent: Double
    ) {
        ops.add("drawText:$text:${q(x)},${q(y)},${q(size)}:$weight:${qc(color)}:$align:$monoDigits")
    }
    override fun drawGradientText(
        text: String, x: Double, y: Double, size: Double, colors: List<DashColor>, glowColor: DashColor,
        skew: Double, align: DashTextAlign, kern: Double, horizontal: Boolean
    ) {
        ops.add("drawGradientText:$text:${q(x)},${q(y)},${q(size)}:${colors.size}:$align:$horizontal")
    }
    override fun drawImage(
        name: String, cx: Double, cy: Double, width: Double, height: Double,
        anchorX: Double, anchorY: Double, rotationDeg: Double, scaleX: Double, scaleY: Double,
        alpha: Double, additive: Boolean
    ) {
        ops.add("drawImage:$name:${q(cx)},${q(cy)},${q(width)},${q(height)}:${q(rotationDeg)}:${q(alpha)}:$additive")
    }
    override fun drawCustomWallpaper(rect: DashRect) { ops.add("drawCustomWallpaper:${qr(rect)}") }
}

class FluxVmParityTest {
    @Test
    fun dashboardSpeedLimitOnlyCapsCurrentSpeedIn25Mode() {
        val snapshot = TelemetrySnapshot(speedKmh = 47.0, maxSpeedKmh = 52.0, maxScaleKmh = 25.0)
        val display = snapshot.withDashboardSpeedLimit()
        assertEquals(25.0, display.speedKmh, 0.0)
        assertEquals(52.0, display.maxSpeedKmh, 0.0)
        assertEquals(47.0, snapshot.speedKmh, 0.0)
        assertEquals(24.5, snapshot.copy(speedKmh = 24.5).withDashboardSpeedLimit().speedKmh, 0.0)
        assertEquals(25.0, snapshot.copy(speedKmh = 25.0).withDashboardSpeedLimit().speedKmh, 0.0)
        assertEquals(65.0, snapshot.copy(speedKmh = 65.0, maxScaleKmh = 60.0).withDashboardSpeedLimit().speedKmh, 0.0)
    }

    private fun findCommunityThemesDir(): File {
        var dir = File(System.getProperty("user.dir") ?: ".")
        repeat(5) {
            val cand = File(dir, "Sources/NinebotDashCore/Themes/Community")
            if (cand.isDirectory) return cand
            dir = dir.parentFile ?: return cand
        }
        error("Could not locate Sources/NinebotDashCore/Themes/Community from ${System.getProperty("user.dir")}")
    }

    private fun makeScenarios(): List<Pair<String, TelemetrySnapshot>> {
        val ts = 1_730_000_000_000L
        val ble = TelemetrySnapshot(
            speedKmh = 48.2, maxSpeedKmh = 64.5, avgSpeedKmh = 36.8, tripDistanceKm = 12.64,
            tripDurationSec = 1245.0, altitudeMeters = 42.0, headingDegrees = 128.0, gpsAccuracyMeters = 3.2,
            hasGPSFix = true, longitudinalG = 0.34, telemetrySource = TelemetrySource.VEHICLE_BLE,
            vehiclePowerWatts = 1480.0, peakPowerWatts = 2850.0, peakRegenWatts = -720.0,
            vehicleBatteryPercent = 84, vehicleBatteryVoltage = 79.4, batterySourceKind = BatterySourceKind.VEHICLE_BLE,
            batteryNominalVoltage = 72, vehicleRangeKm = 61.2, vehicleMainPowerOn = true, bleConnected = true,
            batteryLevel = 0.84, speedHistory = listOf(12.0, 22.0, 31.0, 38.0, 44.0, 48.0, 52.0, 49.0, 46.0, 48.2),
            timestampMs = ts, isSimulated = false, dashboardConnected = true, maxScaleKmh = 80.0,
            tirePressure = TirePressureReading.SAMPLE_PREVIEW, vehicleGear = VehicleGearReading.SAMPLE_PREVIEW
        )
        val gps = TelemetrySnapshot(
            speedKmh = 52.4, maxSpeedKmh = 61.8, avgSpeedKmh = 35.4, tripDistanceKm = 8.42,
            tripDurationSec = 856.0, altitudeMeters = 118.0, headingDegrees = 215.0, gpsAccuracyMeters = 4.2,
            hasGPSFix = true, longitudinalG = 0.36, telemetrySource = TelemetrySource.GPS_IMU,
            vehiclePowerWatts = null, peakPowerWatts = 0.0, peakRegenWatts = 0.0,
            vehicleBatteryPercent = null, vehicleRangeKm = null, vehicleMainPowerOn = null, bleConnected = false,
            batteryLevel = 0.88, speedHistory = listOf(18.0, 26.0, 35.0, 42.0, 49.0, 55.0, 51.0, 52.4),
            timestampMs = ts, isSimulated = false, dashboardConnected = true, maxScaleKmh = 80.0
        )
        val navState = NavigationHUDState(
            status = NavigationStatus.NAVIGATING, travelMode = NavigationTravelMode.ELECTROBIKE,
            destinationName = "王府井步行街", maneuver = NavigationManeuver.LEFT,
            nextTurnDistanceMeters = 120.0, nextRoadName = "阜荣街辅路",
            remainingDistanceMeters = 6400.0, remainingDurationSeconds = 1180.0, mapHeadingDeg = 311.0,
            upcomingPoints = listOf(NavigationMapPoint(0.0, 0.0), NavigationMapPoint(0.0, -56.0), NavigationMapPoint(-58.0, -56.0)),
            passedPoints = listOf(NavigationMapPoint(0.0, 52.0), NavigationMapPoint(0.0, 0.0)),
            hasNextTurnPoint = true, nextTurnX = 0.0, nextTurnY = -56.0, simpleMode = false
        )
        val nav = ble.copy(speedKmh = 43.2, navigation = navState)
        val nitro = ble.copy(
            nitro = NitroReading(
                isEnabled = true, hasTank = true, isOpen = true, isActive = true,
                levelPercent = 85.0, intensity = 1.0, isFactorySource = false, colorId = "purple", strobeDelaySec = 0.0
            )
        )
        return listOf("ble" to ble, "gps" to gps, "nav" to nav, "nitro" to nitro)
    }

    @Test
    fun allCommunityThemesCompileAndMatchNativeKotlinDrawCalls() {
        val dir = findCommunityThemesDir()
        val files = dir.listFiles { f -> f.isFile && f.name.endsWith(".swift") }?.sortedBy { it.name }.orEmpty()
        assertEquals("Expected every registered built-in community theme source file", DashboardTheme.communityThemes.size, files.size)
        assertTrue("Expected at least 15 built-in community themes", files.size >= 15)
        val scenarios = makeScenarios()

        for (file in files) {
            val source = file.readText(Charsets.UTF_8)
            val header = HotThemePackageParser.parseNinebotThemeHeader(source)
            assertNotNull("Missing header in ${file.name}", header)
            val id = header!!["id"]!!
            val entry = header["entry"]!!
            val nitroEntry = header["nitroEntry"]
            val builtin = DashboardTheme.fromRaw(id)
            assertNotNull("Unknown builtin $id", builtin)

            val prog = FluxCompiler.compile(source, entry, nitroEntry)
            val inst = FluxRuntime.instantiate(prog)

            for ((scenarioName, snap) in scenarios) {
                val nativeCanvas = RecordingDashCanvas()
                val nativePower = PowerFXState()
                val nativeReactive = ReactiveThemeState()
                dispatchGeneratedTheme(builtin!!, nativeCanvas, nativePower, nativeReactive, snap)

                val vmCanvas = RecordingDashCanvas()
                val vmPower = PowerFXState()
                val vmReactive = ReactiveThemeState()
                val err = FluxRuntime.renderTheme(inst, "", vmCanvas, vmPower, vmReactive, snap)
                assertNull("${file.name} [$scenarioName] fault: ${err?.message}", err)
                assertEquals("${file.name} unbalanced saveDepth", 0, vmCanvas.saveDepth)
                assertEquals("${file.name} [$scenarioName] draw call parity mismatch", nativeCanvas.ops, vmCanvas.ops)

                if (nitroEntry != null && scenarioName == "nitro") {
                    val nativeNitroFx = NitroOverlayFXState()
                    stepNitroOverlayFX(nativeNitroFx, snap, id)
                    val nativeNitroCanvas = RecordingDashCanvas()
                    dispatchGeneratedNitroEffect(builtin, nativeNitroCanvas, nativeNitroFx, nativePower, nativeReactive, snap)

                    val vmNitroFx = NitroOverlayFXState()
                    stepNitroOverlayFX(vmNitroFx, snap, id)
                    val vmNitroCanvas = RecordingDashCanvas()
                    val nitroCtx = makeNitroEffectContext(vmNitroCanvas, vmNitroFx, vmPower, vmReactive, snap, builtin.isLightAppearance)
                    val nErr = FluxRuntime.renderNitro(inst, "", vmNitroCanvas, nitroCtx)
                    assertNull("${file.name} nitroEntry fault: ${nErr?.message}", nErr)
                    assertEquals("${file.name} nitroEntry parity mismatch", nativeNitroCanvas.ops, vmNitroCanvas.ops)
                }
            }
        }
    }

    @Test
    fun sandboxBlocksInfiniteLoopAndUnwindsCanvasSaves() {
        val evil = """
            import Foundation
            public func drawEvil(canvas: DashCanvas, powerFX: PowerFXState, reactiveFX: ReactiveThemeState, s: TelemetrySnapshot) {
                canvas.save()
                canvas.save()
                var x = 0
                while true { x += 1 }
            }
        """.trimIndent()
        val prog = FluxCompiler.compile(evil, "drawEvil")
        val inst = FluxRuntime.instantiate(prog)
        val rec = RecordingDashCanvas()
        val err = FluxRuntime.renderTheme(inst, "hot.local.evil", rec, PowerFXState(), ReactiveThemeState(), TelemetrySnapshot(speedKmh = 42.0), instructionLimit = 5_000)
        assertNotNull(err)
        assertEquals(FluxVMException.Kind.INSTRUCTION_LIMIT, err!!.kind)
        assertEquals(0, rec.saveDepth)
        assertTrue(rec.ops.any { it.startsWith("drawText:42:") })
    }

    @Test
    fun hotThemeCustomWallpaperCallsDrawThemeBackdropAndDrawsWallpaper() {
        val src = """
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
        """.trimIndent()
        val parsed = HotThemePackageParser.parse(mapOf("WpProbeTheme.swift" to src.toByteArray(Charsets.UTF_8)))
        assertTrue(parsed.manifest.capabilities.customWallpaper)
        assertTrue(parsed.manifest.resolvedCapabilities.supportsCustomWallpaper)

        val prog = FluxCompiler.compile(parsed.swiftSource, parsed.manifest.entry)
        val inst = FluxRuntime.instantiate(prog)

        val noWpCanvas = RecordingDashCanvas(hasCustomWallpaper = false)
        val errNoWp = FluxRuntime.renderTheme(inst, "hot.tester.wp_probe", noWpCanvas, PowerFXState(), ReactiveThemeState(), TelemetrySnapshot(speedKmh = 20.0))
        assertNull(errNoWp)
        assertTrue(noWpCanvas.ops.none { it.startsWith("drawCustomWallpaper:") })

        val withWpCanvas = RecordingDashCanvas(hasCustomWallpaper = true)
        val wpSnap = TelemetrySnapshot(
            speedKmh = 20.0,
            wallpaper = WallpaperPresentation(hasWallpaper = true, dimStrength = 0.45, dynamicRidingVeil = true, imageLuminance = 0.45)
        )
        val errWithWp = FluxRuntime.renderTheme(inst, "hot.tester.wp_probe", withWpCanvas, PowerFXState(), ReactiveThemeState(), wpSnap)
        assertNull(errWithWp)
        assertTrue(withWpCanvas.ops.any { it.startsWith("drawCustomWallpaper:") })
    }

    @Test
    fun writableHostStateChannelsAndProtectedReadOnlyGuards() {
        val src = """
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
        """.trimIndent()
        val prog = FluxCompiler.compile(src, "drawWritable", "drawWritableNitro")
        val inst = FluxRuntime.instantiate(prog)
        val rfx = ReactiveThemeState().apply {
            gearShiftProgress = 0.10
            gearShiftPulse = 0.20
        }
        val pfx = PowerFXState()
        val canvas = RecordingDashCanvas()
        val snap = TelemetrySnapshot(speedKmh = 40.0)

        assertNull(FluxRuntime.renderTheme(inst, "hot.test.writable", canvas, pfx, rfx, snap))
        assertEquals(0.35, rfx.gearShiftProgress, 1e-4)
        assertEquals(0.70, rfx.gearShiftPulse, 1e-4)
        assertEquals(-1, rfx.gearShiftDirection)
        assertEquals(0.35, rfx.gearShiftElapsedSec, 1e-4)
        assertEquals(0.25, rfx.navMix, 1e-4)
        assertEquals(0.42, rfx.wallpaperRideMix, 1e-4)
        assertEquals(0.72, rfx.powerDialNeedleFrac, 1e-4)
        assertTrue(rfx.powerDialShiftReset)
        assertTrue(rfx.powerDialRegenActive)
        assertEquals(3, rfx.virtualPowerGear)
        assertEquals(2, rfx.rheoActiveTier)
        assertEquals(0.55, rfx.rheoSliderPos, 1e-4)
        assertEquals(2400.0, pfx.holdWatts, 1e-4)
        assertEquals(-900.0, pfx.lastPeakRegenWatts, 1e-4)

        assertNull(FluxRuntime.renderTheme(inst, "hot.test.writable", canvas, pfx, rfx, snap))
        assertEquals(0.60, rfx.gearShiftProgress, 1e-4)

        val nfx = NitroOverlayFXState()
        val nitroCtx = makeNitroEffectContext(canvas, nfx, pfx, rfx, snap, false)
        assertNull(FluxRuntime.renderNitro(inst, "hot.test.writable", canvas, nitroCtx))
        assertEquals(0.4, nfx.strobeMix, 1e-4)
        assertEquals(0.22, nfx.shuttlePhase, 1e-4)
        assertEquals(0.95, nfx.smoothedIntensity, 1e-4)

        val protectedCases = listOf(
            "reactiveFX.activeThemeKey = \"hijack\"",
            "reactiveFX.lastStamp = 0.0",
            "reactiveFX.activeGearLabel = \"X2\"",
            "powerFX.lastStamp = 0.0"
        )
        for (stmt in protectedCases) {
            val badSrc = """
                import Foundation
                public func drawBad(canvas: DashCanvas, powerFX: PowerFXState, reactiveFX: ReactiveThemeState, s: TelemetrySnapshot) {
                    $stmt
                }
            """.trimIndent()
            val badProg = FluxCompiler.compile(badSrc, "drawBad")
            val badInst = FluxRuntime.instantiate(badProg)
            val err = FluxRuntime.renderTheme(badInst, "hot.test.bad", RecordingDashCanvas(), PowerFXState(), ReactiveThemeState(), snap)
            assertNotNull("Protected statement should fail: $stmt", err)
        }

        val badNitroSrc = """
            import Foundation
            public func drawNoop(canvas: DashCanvas, powerFX: PowerFXState, reactiveFX: ReactiveThemeState, s: TelemetrySnapshot) {}
            public func drawBadNitro(canvas: DashCanvas, ctx: NitroEffectContext) {
                ctx.fx.activeMix = 1.0
            }
        """.trimIndent()
        val badNitroProg = FluxCompiler.compile(badNitroSrc, "drawNoop", "drawBadNitro")
        val badNitroInst = FluxRuntime.instantiate(badNitroProg)
        val badNitroErr = FluxRuntime.renderNitro(badNitroInst, "hot.test.bad", RecordingDashCanvas(), nitroCtx)
        assertNotNull("NitroOverlayFXState.activeMix should stay read-only", badNitroErr)
    }

    @Test
    fun mutableStructPreservesValueSemanticsWhileImmutableStructElidesCopies() {
        val src = """
            import Foundation
            private struct MutablePair {
                var x: Double
                let y: Double
            }
            private struct ImmutablePair {
                let x: Double
                let y: Double
            }
            private func mutateCopy(_ p: MutablePair) -> Double {
                var q = p
                q.x = q.x + 10.0
                return q.x + q.y
            }
            private func sumImmutable(_ p: ImmutablePair) -> Double {
                return p.x + p.y
            }
            public func drawSemantics(canvas: DashCanvas, powerFX: PowerFXState, reactiveFX: ReactiveThemeState, s: TelemetrySnapshot) {
                let a = MutablePair(x: 3.0, y: 4.0)
                let after = mutateCopy(a)
                let b = ImmutablePair(x: 5.0, y: 6.0)
                let imm = sumImmutable(b)
                reactiveFX.gearShiftProgress = a.x * 100.0 + after
                reactiveFX.gearShiftPulse = imm
            }
        """.trimIndent()
        val prog = FluxCompiler.compile(src, "drawSemantics")
        assertTrue(prog.structs.first { it.name == "MutablePair" }.hasMutableFields)
        assertTrue(!prog.structs.first { it.name == "ImmutablePair" }.hasMutableFields)
        val inst = FluxRuntime.instantiate(prog)
        val rfx = ReactiveThemeState()
        val err = FluxRuntime.renderTheme(inst, "hot.test.semantics", RecordingDashCanvas(), PowerFXState(), rfx, TelemetrySnapshot())
        assertNull(err)
        // a.x must stay 3.0 (not mutated to 13.0), after = 13.0 + 4.0 = 17.0 -> 317.0
        assertEquals(317.0, rfx.gearShiftProgress, 1e-4)
        assertEquals(11.0, rfx.gearShiftPulse, 1e-4)
    }

    @Test
    fun topLevelGlobalMutationsAreFrameScopedMatchingIOS() {
        val src = """
            import Foundation
            private var counter: Int = 10
            public func drawCounter(canvas: DashCanvas, powerFX: PowerFXState, reactiveFX: ReactiveThemeState, s: TelemetrySnapshot) {
                counter += 5
                reactiveFX.gearShiftProgress = toDouble(counter)
            }
        """.trimIndent()
        val prog = FluxCompiler.compile(src, "drawCounter")
        val inst = FluxRuntime.instantiate(prog)
        val rfx = ReactiveThemeState()
        assertNull(FluxRuntime.renderTheme(inst, "hot.test.globals", RecordingDashCanvas(), PowerFXState(), rfx, TelemetrySnapshot()))
        assertEquals(15.0, rfx.gearShiftProgress, 1e-4)
        // Next frame must start from the original initialized global (10), matching iOS value-copied globals
        assertNull(FluxRuntime.renderTheme(inst, "hot.test.globals", RecordingDashCanvas(), PowerFXState(), rfx, TelemetrySnapshot()))
        assertEquals(15.0, rfx.gearShiftProgress, 1e-4)
    }
}
