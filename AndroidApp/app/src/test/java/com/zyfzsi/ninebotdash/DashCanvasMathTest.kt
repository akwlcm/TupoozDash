// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash

import com.zyfzsi.ninebotdash.core.battery.BatterySourceKind
import com.zyfzsi.ninebotdash.core.telemetry.DashboardBrand
import com.zyfzsi.ninebotdash.core.telemetry.DashboardScreenSize
import com.zyfzsi.ninebotdash.core.telemetry.DashboardTheme
import com.zyfzsi.ninebotdash.core.telemetry.NitroReading
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySource
import com.zyfzsi.ninebotdash.core.telemetry.ThemeCompatibility
import com.zyfzsi.ninebotdash.core.telemetry.ThemeStyleTag
import com.zyfzsi.ninebotdash.core.telemetry.ThemeTier
import com.zyfzsi.ninebotdash.core.telemetry.TirePressureReading
import com.zyfzsi.ninebotdash.core.telemetry.VehicleGearReading
import com.zyfzsi.ninebotdash.renderer.*
import com.zyfzsi.ninebotdash.renderer.generated.*
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Verifies cross-platform math parity, single-file auto-registry dispatch, Spec v3.1 priority
 * tire pressure rendering, and mandatory telemetry invariants across all 10 registered themes on JVM.
 */
class DashCanvasMathTest {

    @Test
    fun hashUnitMatches32BitUnsignedDistribution() {
        for (i in 0 until 64) {
            val h1 = hashUnit(i, 11)
            val h2 = hashUnit(i, 11)
            assertEquals(h1, h2, 0.0)
            assertTrue("hashUnit($i, 11)=$h1 out of [0,1)", h1 in 0.0..<1.0)
        }
        val x0 = hashUnit(0, 11)
        val x1 = hashUnit(1, 23)
        assertTrue(x0 != x1)
    }

    @Test
    fun powerFXComputesLevelsAndPeakHold() {
        val state = PowerFXState()
        val snapHigh = TelemetrySnapshot(
            speedKmh = 65.0,
            vehiclePowerWatts = 2400.0,
            peakPowerWatts = 2400.0,
            timestampMs = 10_000L
        )
        val r1 = computePowerReading(state, snapHigh)
        assertEquals(PowerLevel.MAX, r1.level)
        assertTrue(r1.isOutput)
        assertTrue(r1.holdFrac > 0.9)

        val snapRegen = TelemetrySnapshot(
            speedKmh = 45.0,
            vehiclePowerWatts = -350.0,
            peakPowerWatts = 2400.0,
            peakRegenWatts = -350.0,
            timestampMs = 10_500L
        )
        val r2 = computePowerReading(state, snapRegen)
        assertEquals(PowerLevel.REGEN, r2.level)
        assertTrue(r2.isRegen)
        assertTrue(r2.holdFrac > 0.9)

        assertEquals(500.0, adaptivePowerOutputScale(0.0), 0.01)
        assertEquals(800.0, adaptivePowerOutputScale(780.0), 0.01)
        assertEquals(1500.0, adaptivePowerOutputScale(1450.0), 0.01)
        assertEquals(3000.0, adaptivePowerOutputScale(2800.0), 0.01)
        assertEquals(13000.0, adaptivePowerOutputScale(12400.0), 0.01)
        assertEquals(200.0, adaptivePowerRegenScale(160.0), 0.01)
        assertEquals(400.0, adaptivePowerRegenScale(350.0), 0.01)
    }

    @Test
    fun allAutoRegisteredThemesDrawAcrossDeclaredScreenProfilesWithoutThrowing() {
        assertEquals(16, DashboardTheme.officialThemes.size)
        assertEquals(ThemeTier.COMMUNITY, DashboardTheme.HAJIMIAO.tier)
        assertEquals(ThemeTier.COMMUNITY, DashboardTheme.BIG_FISH.tier)
        assertEquals(ThemeTier.COMMUNITY, DashboardTheme.CLAUDE_NOBLE.tier)
        assertTrue(DashboardTheme.HAJIMIAO.isContinuousDynamic)
        assertTrue(DashboardTheme.BIG_FISH.isContinuousDynamic)
        assertTrue(DashboardTheme.CLAUDE_NOBLE.isContinuousDynamic)
        assertEquals(
            DashboardTheme.entries.size,
            DashboardTheme.officialThemes.size + DashboardTheme.communityThemes.size
        )
        for (theme in DashboardTheme.entries) {
            assertTrue("${theme.rawValue} must declare author", theme.author.isNotBlank())
            assertTrue("${theme.rawValue} must declare gallery themeDescription", theme.themeDescription.length >= 10)
            assertTrue("${theme.rawValue} must declare compatible brands", theme.compatibility.brands.isNotEmpty())
            assertTrue("${theme.rawValue} must declare compatible screens", theme.compatibility.screens.isNotEmpty())
            theme.authorUrl?.let { url ->
                assertTrue("${theme.rawValue} authorUrl must be GitHub URL", url.startsWith("https://github.com/"))
            }
            if (theme.compatibility.supportsAllBrands || theme.compatibility.supportsAllScreens || theme.compatibility.screens.size > 1) {
                assertTrue("${theme.rawValue} must be reactive for multi-screen/cross-brand", theme.capabilities.isReactiveLayout)
            }
            assertTrue("${theme.rawValue} must support pluggable navigation", theme.capabilities.supportsNavigation)
            assertTrue("${theme.rawValue} must advertise map backdrop", theme.capabilities.usesMapBackdrop)
            if (theme.tier == ThemeTier.OFFICIAL) {
                assertEquals(
                    theme == DashboardTheme.WARP_TUNNEL ||
                        theme == DashboardTheme.FIREFLY ||
                        theme == DashboardTheme.AURORA_CHORD ||
                        theme == DashboardTheme.PURE_MAP ||
                        theme == DashboardTheme.GEAR_SHIFT ||
                        theme == DashboardTheme.FREEDOM,
                    theme.isContinuousDynamic
                )
            }
            assertTrue("${theme.rawValue} may declare at most 3 style tags", theme.styleTags.size <= 3)
            assertEquals("${theme.rawValue} styleTags must be unique", theme.styleTags.toSet().size, theme.styleTags.size)
            assertTrue("${theme.rawValue} primaryStyleLabel must be non-empty", theme.primaryStyleLabel.isNotBlank())
        }
        for (styleTag in ThemeStyleTag.entries) {
            assertTrue(
                "Every ThemeStyleTag (${styleTag.rawValue}) must match at least one registered theme",
                DashboardTheme.entries.any { styleTag in it.styleTags }
            )
        }
        assertEquals("像素", DashboardTheme.POCKET_ARCADE.primaryStyleLabel)
        assertEquals("机械", DashboardTheme.VIRTUAL_COCKPIT.primaryStyleLabel)
        assertEquals("极简", DashboardTheme.MOON.primaryStyleLabel)
        assertEquals("导航", DashboardTheme.NAV_HUD.primaryStyleLabel)
        assertEquals("科幻", DashboardTheme.WARP_TUNNEL.primaryStyleLabel)
        assertEquals("科幻", DashboardTheme.FIREFLY.primaryStyleLabel)
        assertEquals("竞速", DashboardTheme.TRACK_PRO.primaryStyleLabel)

        val ninebot5Only = ThemeCompatibility(
            brands = listOf(DashboardBrand.NINEBOT),
            screens = listOf(DashboardScreenSize.FIVE_INCH),
            supportsAllBrands = false,
            supportsAllScreens = false
        )
        assertTrue(DashScreenProfile.FIVE_INCH.isCoveredBy(ninebot5Only))
        assertEquals(44.0, DashScreenProfile.FIVE_INCH.topInset, 0.001)
        assertEquals(DashRect(0.0, 0.0, 848.0, 44.0), NINEBOT_TOP_BAR)
        assertEquals(DashRect(642.0, 44.0, 202.0, 216.0), NINEBOT_RIGHT_BOX)
        assertEquals(DashRect(4.0, 44.0, 202.0, 216.0), NINEBOT_LEFT_NAV_BOX)
        assertEquals(NINEBOT_RIGHT_BOX, DashScreenProfile.FIVE_INCH.floatingKeepout)
        assertFalse(DashScreenProfile.FOUR_THREE_INCH.isCoveredBy(ninebot5Only))
        assertFalse(DashScreenProfile.CLEAN_FULL_SCREEN.isCoveredBy(ninebot5Only))
        assertFalse(DashScreenProfile.ULTRA_WIDE_SIDE_BAR.isCoveredBy(ninebot5Only))

        val recordingCanvas = object : DashCanvas {
            override var screen: DashScreenProfile = DashScreenProfile.FIVE_INCH
            var ops = 0
            override fun save() { ops++ }
            override fun restore() { ops++ }
            override fun translate(dx: Double, dy: Double) { ops++ }
            override fun scale(sx: Double, sy: Double) { ops++ }
            override fun clipRect(rect: DashRect) { ops++ }
            override fun clipPath(path: DashPath, evenOdd: Boolean) { ops++ }
            override fun clipStrokedPath(path: DashPath, lineWidth: Double, cap: DashLineCap, join: DashLineJoin) { ops++ }
            override fun clipOutKeepouts() { ops++ }
            override fun setShadow(blur: Double, color: DashColor) { ops++ }
            override fun clearShadow() { ops++ }
            override fun fillRect(rect: DashRect, color: DashColor) { ops++ }
            override fun fillPath(path: DashPath, color: DashColor) { ops++ }
            override fun strokePath(path: DashPath, color: DashColor, lineWidth: Double, cap: DashLineCap, join: DashLineJoin, dash: List<Double>?) { ops++ }
            override fun fillCircle(cx: Double, cy: Double, radius: Double, color: DashColor) { ops++ }
            override fun drawLine(x1: Double, y1: Double, x2: Double, y2: Double, color: DashColor, width: Double, cap: DashLineCap) { ops++ }
            override fun drawArc(cx: Double, cy: Double, radius: Double, startDeg: Double, endDeg: Double, color: DashColor, lineWidth: Double, cap: DashLineCap) { ops++ }
            override fun drawPill(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) { ops++ }
            override fun drawSolidCard(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) { ops++ }
            override fun drawGlassCard(rect: DashRect) { ops++ }
            override fun fillLinearGradient(rect: DashRect, x1: Double, y1: Double, x2: Double, y2: Double, colors: List<DashColor>, locations: List<Double>?) { ops++ }
            override fun drawRadialGlow(cx: Double, cy: Double, radius: Double, innerColor: DashColor, outerColor: DashColor) { ops++ }
            override fun drawRadialGradient(cx: Double, cy: Double, radius: Double, colors: List<DashColor>, locations: List<Double>) { ops++ }
            override fun drawText(text: String, x: Double, y: Double, size: Double, weight: DashFontWeight, color: DashColor, align: DashTextAlign, monoDigits: Boolean, glowColor: DashColor?, skew: Double, kern: Double, strokeColor: DashColor?, strokeWidthPercent: Double) { ops++ }
            override fun drawGradientText(text: String, x: Double, y: Double, size: Double, colors: List<DashColor>, glowColor: DashColor, skew: Double, align: DashTextAlign, kern: Double, horizontal: Boolean) { ops++ }
            override fun drawImage(name: String, cx: Double, cy: Double, width: Double, height: Double, anchorX: Double, anchorY: Double, rotationDeg: Double, scaleX: Double, scaleY: Double, alpha: Double, additive: Boolean) { ops++ }
        }
        val snap = TelemetrySnapshot(
            speedKmh = 68.5,
            maxSpeedKmh = 79.0,
            avgSpeedKmh = 41.2,
            tripDistanceKm = 12.34,
            tripDurationSec = 945.0,
            longitudinalG = 0.38,
            vehiclePowerWatts = 2200.0,
            peakPowerWatts = 2800.0,
            peakRegenWatts = -420.0,
            vehicleBatteryPercent = 82,
            vehicleRangeKm = 54.0,
            tirePressure = TirePressureReading.SAMPLE_PREVIEW,
            bleConnected = true,
            speedHistory = listOf(10.0, 25.0, 48.0, 68.5),
            timestampMs = 50_000L
        )
        val fx = PowerFXState()
        for (theme in DashboardTheme.entries) {
            val coveredProfiles = DashScreenProfile.ALL_PREVIEW_PROFILES.filter { it.isCoveredBy(theme.compatibility) }
            assertTrue("Theme ${theme.rawValue} must cover at least one screen profile", coveredProfiles.isNotEmpty())
            for (profile in coveredProfiles) {
                recordingCanvas.screen = profile
                recordingCanvas.ops = 0
                dispatchGeneratedTheme(theme, recordingCanvas, fx, ReactiveThemeState(), snap)
                assertTrue("Theme ${theme.rawValue} on ${profile.id} drew too few ops: ${recordingCanvas.ops}", recordingCanvas.ops > 30)
            }
        }
    }

    @Test
    fun allTenThemesHandleNoBatteryVoltageIntegerWattsAndPriorityTirePressure() {
        val texts = mutableListOf<String>()
        val unclippedTexts = mutableListOf<String>()
        val clipStack = mutableListOf(false)
        val scaleYStack = mutableListOf(1.0)
        var measureScaledTPMS = false
        var solidCardCount = 0
        var glassCardCount = 0
        var borderedPillCount = 0
        val tpmsSizes = mutableListOf<Double>()
        val recordingCanvas = object : DashCanvas {
            override var screen: DashScreenProfile = DashScreenProfile.FIVE_INCH
            override fun save() {
                clipStack.add(clipStack.last())
                scaleYStack.add(scaleYStack.last())
            }
            override fun restore() {
                if (clipStack.size > 1) {
                    clipStack.removeAt(clipStack.lastIndex)
                    scaleYStack.removeAt(scaleYStack.lastIndex)
                }
            }
            override fun translate(dx: Double, dy: Double) {}
            override fun scale(sx: Double, sy: Double) {
                scaleYStack[scaleYStack.lastIndex] *= sy
            }
            override fun clipRect(rect: DashRect) {}
            override fun clipPath(path: DashPath, evenOdd: Boolean) {}
            override fun clipStrokedPath(path: DashPath, lineWidth: Double, cap: DashLineCap, join: DashLineJoin) {}
            override fun clipOutKeepouts() { clipStack[clipStack.lastIndex] = true }
            override fun setShadow(blur: Double, color: DashColor) {}
            override fun clearShadow() {}
            override fun fillRect(rect: DashRect, color: DashColor) {}
            override fun fillPath(path: DashPath, color: DashColor) {}
            override fun strokePath(path: DashPath, color: DashColor, lineWidth: Double, cap: DashLineCap, join: DashLineJoin, dash: List<Double>?) {}
            override fun fillCircle(cx: Double, cy: Double, radius: Double, color: DashColor) {}
            override fun drawLine(x1: Double, y1: Double, x2: Double, y2: Double, color: DashColor, width: Double, cap: DashLineCap) {}
            override fun drawArc(cx: Double, cy: Double, radius: Double, startDeg: Double, endDeg: Double, color: DashColor, lineWidth: Double, cap: DashLineCap) {}
            override fun drawPill(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {
                if (fill != stroke) borderedPillCount++
            }
            override fun drawSolidCard(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {
                solidCardCount++
            }
            override fun drawGlassCard(rect: DashRect) {
                glassCardCount++
            }
            override fun fillLinearGradient(rect: DashRect, x1: Double, y1: Double, x2: Double, y2: Double, colors: List<DashColor>, locations: List<Double>?) {}
            override fun drawRadialGlow(cx: Double, cy: Double, radius: Double, innerColor: DashColor, outerColor: DashColor) {}
            override fun drawRadialGradient(cx: Double, cy: Double, radius: Double, colors: List<DashColor>, locations: List<Double>) {}
            override fun drawText(text: String, x: Double, y: Double, size: Double, weight: DashFontWeight, color: DashColor, align: DashTextAlign, monoDigits: Boolean, glowColor: DashColor?, skew: Double, kern: Double, strokeColor: DashColor?, strokeWidthPercent: Double) {
                texts.add(text)
                if (!clipStack.last()) unclippedTexts.add(text)
                if (text == "2.4" || text == "2.6") {
                    tpmsSizes.add(if (measureScaledTPMS) size * scaleYStack.last() else size)
                }
            }
            override fun drawGradientText(text: String, x: Double, y: Double, size: Double, colors: List<DashColor>, glowColor: DashColor, skew: Double, align: DashTextAlign, kern: Double, horizontal: Boolean) {
                texts.add(text)
                if (!clipStack.last()) unclippedTexts.add(text)
            }
            override fun drawImage(name: String, cx: Double, cy: Double, width: Double, height: Double, anchorX: Double, anchorY: Double, rotationDeg: Double, scaleX: Double, scaleY: Double, alpha: Double, additive: Boolean) {}
        }

        // 1. Pure GPS disconnected -> must NEVER leak 99% phone battery (except navhud explicit GPS fallback) and zero `-- bar` TPMS placeholders!
        val noBatSnap = TelemetrySnapshot(
            speedKmh = 35.0,
            telemetrySource = TelemetrySource.GPS_IMU,
            vehicleBatteryPercent = null,
            vehicleBatteryVoltage = null,
            batterySourceKind = BatterySourceKind.NONE,
            bleConnected = false,
            batteryLevel = 0.99,
            timestampMs = 60_000L
        )
        val noBatPres = resolveBatteryPresentation(noBatSnap)
        assertFalse(noBatPres.hasData)
        assertNull(noBatPres.percent)
        assertEquals("--", noBatPres.percentText)

        // 1b. Smart BMS native vs App energy-integrated estimated SOC presentation
        val bmsNativePres = resolveBatteryPresentation(
            TelemetrySnapshot(
                vehicleBatteryPercent = 82,
                vehicleBatteryVoltage = 76.4,
                batterySourceKind = BatterySourceKind.SMART_BMS,
                batteryIsEstimated = false
            )
        )
        assertFalse(bmsNativePres.isEstimated)
        assertEquals("BMS", bmsNativePres.tag)
        assertEquals("82%", bmsNativePres.percentText)
        assertEquals("BMS 82%", bmsNativePres.compactLabel)

        val bmsEstPres = resolveBatteryPresentation(
            TelemetrySnapshot(
                vehicleBatteryPercent = 70,
                vehicleBatteryVoltage = 79.4,
                batterySourceKind = BatterySourceKind.SMART_BMS,
                batteryIsEstimated = true
            )
        )
        assertTrue(bmsEstPres.isEstimated)
        assertEquals("估算", bmsEstPres.tag)
        assertEquals("~70%", bmsEstPres.percentText)
        assertEquals("估 70%", bmsEstPres.compactLabel)

        // 2. Voltage-simulated BLE -> EVERY theme MUST render "73.9V"!
        val voltSnap = TelemetrySnapshot(
            speedKmh = 42.0,
            telemetrySource = TelemetrySource.VEHICLE_BLE,
            vehiclePowerWatts = 1200.0,
            vehicleBatteryPercent = 45,
            vehicleBatteryVoltage = 73.9,
            batterySourceKind = BatterySourceKind.VOLTAGE_ESTIMATED,
            batteryNominalVoltage = 72,
            batteryIsEstimated = true,
            bleConnected = true,
            batteryLevel = 0.99,
            timestampMs = 61_000L
        )

        // 3. Priority TPMS active -> EVERY theme MUST prioritize & render Front 2.4 bar / Rear 2.6 bar!
        val tpmsSnap = voltSnap.copy(
            tirePressure = TirePressureReading.SAMPLE_PREVIEW,
            timestampMs = 65_000L
        )

        val fx = PowerFXState()
        for (theme in DashboardTheme.entries) {
            val name = theme.rawValue

            texts.clear()
            dispatchGeneratedTheme(theme, recordingCanvas, fx, ReactiveThemeState(), noBatSnap)
            if (theme != DashboardTheme.NAV_HUD) {
                assertFalse("$name leaked phone battery 99%! texts=$texts", texts.any { it.contains("99%") })
            }
            assertFalse("$name must hide TPMS widget when hasSamples == false! texts=$texts", texts.any { it.contains("bar") })

            texts.clear()
            dispatchGeneratedTheme(theme, recordingCanvas, fx, ReactiveThemeState(), voltSnap)
            assertTrue("$name did not render live voltage 73.9V! texts=$texts", texts.any { it.contains("73.9V") })
            if (theme == DashboardTheme.KINETIK_RACE) {
                assertTrue("kinetik must render full integer watts (1200 W)! texts=$texts", texts.any { it == "1200 W" })
                assertFalse("kinetik must not render decimal kW! texts=$texts", texts.any { it.contains("kW") })
            }
            if (theme == DashboardTheme.VIRTUAL_COCKPIT) {
                assertTrue("cockpit must render full integer watts (1200 & 1200 W)! texts=$texts", texts.any { it == "1200" } && texts.any { it == "1200 W" })
                assertFalse("cockpit must not render decimal kW! texts=$texts", texts.any { it.contains("kW") })
            }
            if (theme == DashboardTheme.APEX_DIAL) {
                assertTrue("apex must render full integer watts (1200 & W)! texts=$texts", texts.any { it == "1200" } && texts.any { it == "W" })
                assertFalse("apex must not render decimal kW! texts=$texts", texts.any { it.contains("kW") })
            }

            texts.clear()
            unclippedTexts.clear()
            clipStack.clear()
            clipStack.add(false)
            scaleYStack.clear()
            scaleYStack.add(1.0)
            solidCardCount = 0
            glassCardCount = 0
            borderedPillCount = 0
            tpmsSizes.clear()
            // SIX STARS authors text in a 1024×600 grid and scales it to the physical 5-inch canvas.
            measureScaledTPMS = theme == DashboardTheme.SIX_STARS
            dispatchGeneratedTheme(theme, recordingCanvas, fx, ReactiveThemeState(), tpmsSnap)
            assertTrue("$name did not prioritize Front 2.4 TPMS! texts=$texts", texts.any { it.contains("2.4") })
            assertTrue("$name did not prioritize Rear 2.6 TPMS! texts=$texts", texts.any { it.contains("2.6") })
            assertTrue("$name did not render tire temperature! texts=$texts", texts.any { it.contains("25°C") } && texts.any { it.contains("30°C") })
            assertFalse("$name must omit all 'bar' units from TPMS per Spec v3.3! texts=$texts", texts.any { it.equals("bar", ignoreCase = true) || it.contains(" bar", ignoreCase = true) || it.lowercase().endsWith("bar") })
            assertTrue("$name must draw all readable text inside clipOutKeepouts()! unclipped=$unclippedTexts", unclippedTexts.isEmpty())
            assertEquals("$name must not draw web-style solidCards in Spec v3.3", 0, solidCardCount)
            assertEquals("$name must not draw web-style glassCards in Spec v3.3", 0, glassCardCount)
            assertEquals("$name must not draw bordered pills in Spec v3.3", 0, borderedPillCount)
            assertTrue("$name TPMS font sizes must be enlarged yet subordinate (16..19pt): $tpmsSizes", tpmsSizes.size == 2 && tpmsSizes.all { it in 16.0..19.0 })
        }

        // Verify multi-screen topology auto-mirroring & idle navigation collapse on JVM
        recordingCanvas.screen = DashScreenProfile.TOP_LEFT_KEEPOUT
        val rfx = ReactiveThemeState()
        val ctxIdle = beginReactiveThemeFrame("blade", recordingCanvas, rfx, fx, noBatSnap)
        val stageIdle = resolveResponsiveStage(ctxIdle, UpperLayoutPolicy.EXPAND_HERO_WHEN_NO_NAV)
        assertFalse(stageIdle.navSlot.isVisible)
        assertFalse(stageIdle.navDockedLeft)
        assertTrue(stageIdle.navSlot.rect.minX > 680.0)
        assertEquals(540.0 - 34.0, stageIdle.workRect.maxY, 0.01)
    }

    @Test
    fun nitroStrobeDelayAndImmediateEntryStateMachine() {
        // 0.0s delay -> immediate Pure Nitro takeover on first active frame (zero strobe, zero NaN)
        val fxImm = NitroOverlayFXState()
        val baseMs = 1_700_001_000_000L
        stepNitroOverlayFX(
            fxImm,
            TelemetrySnapshot(
                speedKmh = 56.0,
                vehiclePowerWatts = 2000.0,
                timestampMs = baseMs,
                nitro = NitroReading(strobeDelaySec = 0.0)
            ),
            "cyber"
        )
        assertEquals(0.0, fxImm.takeoverMix, 1e-6)

        stepNitroOverlayFX(
            fxImm,
            TelemetrySnapshot(
                speedKmh = 58.0,
                vehiclePowerWatts = 2100.0,
                timestampMs = baseMs + 67L,
                nitro = NitroReading(
                    isEnabled = true, hasTank = true, isOpen = true, isActive = true,
                    levelPercent = 95.0, intensity = 1.0, strobeDelaySec = 0.0
                )
            ),
            "cyber"
        )
        assertEquals(0.0, fxImm.strobeMix, 1e-6)
        assertEquals(1.0, fxImm.edgeSteadyMix, 1e-6)
        assertEquals(1.0, fxImm.shuttleMix, 1e-6)
        assertEquals(1.0, fxImm.takeoverMix, 1e-6)
        assertFalse(fxImm.strobePhase.isNaN())

        // 0.8s custom delay -> Stage 1 strobe at 0.5s, Stage 2 dissolve at 1.25s
        val fxShort = NitroOverlayFXState()
        val shortBase = 1_700_002_000_000L
        stepNitroOverlayFX(
            fxShort,
            TelemetrySnapshot(speedKmh = 52.0, timestampMs = shortBase, nitro = NitroReading(strobeDelaySec = 0.8)),
            "cyber"
        )
        val activeShort = NitroReading(
            isEnabled = true, hasTank = true, isOpen = true, isActive = true,
            levelPercent = 90.0, intensity = 1.0, strobeDelaySec = 0.8
        )
        for (i in 1..10) {
            stepNitroOverlayFX(
                fxShort,
                TelemetrySnapshot(speedKmh = 52.0, timestampMs = shortBase + i * 50L, nitro = activeShort),
                "cyber"
            )
        }
        assertEquals(1.0, fxShort.strobeMix, 1e-6)
        assertEquals(0.0, fxShort.takeoverMix, 1e-6)

        for (i in 11..25) {
            stepNitroOverlayFX(
                fxShort,
                TelemetrySnapshot(speedKmh = 52.0, timestampMs = shortBase + i * 50L, nitro = activeShort),
                "cyber"
            )
        }
        assertTrue(fxShort.takeoverMix > 0.4)

        // 3.0s max delay -> Stage 1 strobe at 2.5s, locked Stage 3 at 4.0s
        val fxLong = NitroOverlayFXState()
        val longBase = 1_700_003_000_000L
        stepNitroOverlayFX(
            fxLong,
            TelemetrySnapshot(speedKmh = 52.0, timestampMs = longBase, nitro = NitroReading(strobeDelaySec = 3.0)),
            "cyber"
        )
        val activeLong = activeShort.copy(strobeDelaySec = 3.0)
        for (i in 1..50) {
            stepNitroOverlayFX(
                fxLong,
                TelemetrySnapshot(speedKmh = 52.0, timestampMs = longBase + i * 50L, nitro = activeLong),
                "cyber"
            )
        }
        assertEquals(1.0, fxLong.strobeMix, 1e-6)
        assertEquals(0.0, fxLong.takeoverMix, 1e-6)

        for (i in 51..80) {
            stepNitroOverlayFX(
                fxLong,
                TelemetrySnapshot(speedKmh = 52.0, timestampMs = longBase + i * 50L, nitro = activeLong),
                "cyber"
            )
        }
        assertEquals(1.0, fxLong.takeoverMix, 1e-6)
        assertEquals(0.0, fxLong.strobeMix, 1e-6)
    }

    @Test
    fun pluggableNitroEffectDispatchAndActiveMixChannels() {
        val customNitroThemes = setOf(DashboardTheme.FREEDOM, DashboardTheme.OUT_PROUD, DashboardTheme.SIX_STARS)
        for (theme in DashboardTheme.entries) {
            if (theme in customNitroThemes) {
                assertTrue("${theme.rawValue} declares custom nitroEntry", theme.capabilities.hasCustomNitroEffect)
                assertEquals(theme.rawValue, theme == DashboardTheme.FREEDOM, theme.capabilities.nitroOpaqueTakeover)
            } else {
                assertFalse("${theme.rawValue} without nitroEntry must default to built-in Nitro", theme.capabilities.hasCustomNitroEffect)
                assertFalse(theme.capabilities.nitroOpaqueTakeover)
            }
        }

        val fx = NitroOverlayFXState()
        assertFalse(isNitroOverlayFXVisible(fx))
        assertFalse(shouldSkipBaseThemeForNitro(DashboardTheme.CYBER_SPORT, fx))

        val baseMs = 1_700_004_000_000L
        stepNitroOverlayFX(
            fx,
            TelemetrySnapshot(speedKmh = 56.0, vehiclePowerWatts = 2200.0, timestampMs = baseMs),
            "cyber"
        )
        assertTrue(fx.didSnap)
        assertEquals(0.0, fx.activeMix, 1e-6)
        assertFalse(isNitroOverlayFXVisible(fx))

        val activeReading = NitroReading(
            isEnabled = true, hasTank = true, isOpen = true, isActive = true,
            levelPercent = 88.0, intensity = 1.0, colorId = "gold", strobeDelaySec = 2.0
        )
        for (i in 1..6) {
            stepNitroOverlayFX(
                fx,
                TelemetrySnapshot(speedKmh = 58.0, vehiclePowerWatts = 2400.0, timestampMs = baseMs + i * 50L, nitro = activeReading),
                "cyber"
            )
        }
        assertFalse(fx.didSnap)
        assertEquals(0.05, fx.dt, 1e-6)
        assertEquals(1.0, fx.strobeMix, 1e-6)
        assertEquals(0.0, fx.takeoverMix, 1e-6)
        assertTrue("Immediate activeMix must rise promptly during Stage 1", fx.activeMix > 0.85)
        assertEquals(0.30, fx.effectTime, 1e-4)
        assertTrue(isNitroOverlayFXVisible(fx))
        assertFalse(shouldSkipBaseThemeForNitro(DashboardTheme.CYBER_SPORT, fx))

        // Static active snapshot snaps to Stage 3 and skips base theme for default Nitro
        val fxStatic = NitroOverlayFXState()
        val staticSnap = TelemetrySnapshot(speedKmh = 64.0, vehiclePowerWatts = 2600.0, timestampMs = baseMs, nitro = activeReading)
        stepNitroOverlayFX(fxStatic, staticSnap, "cyber")
        assertTrue(fxStatic.didSnap)
        assertEquals(1.0, fxStatic.activeMix, 1e-6)
        assertEquals(1.0, fxStatic.takeoverMix, 1e-6)
        assertTrue(shouldSkipBaseThemeForNitro(DashboardTheme.CYBER_SPORT, fxStatic))
        assertTrue(shouldSkipBaseThemeForNitro(DashboardTheme.FREEDOM, fxStatic))

        // Verify dispatchGeneratedNitroEffect skips drawing when idle and draws default Nitro when active
        var drawOps = 0
        val spyCanvas = object : DashCanvas {
            override var screen: DashScreenProfile = DashScreenProfile.FIVE_INCH
            override fun save() {}
            override fun restore() {}
            override fun translate(dx: Double, dy: Double) {}
            override fun scale(sx: Double, sy: Double) {}
            override fun clipRect(rect: DashRect) {}
            override fun clipPath(path: DashPath, evenOdd: Boolean) {}
            override fun clipStrokedPath(path: DashPath, lineWidth: Double, cap: DashLineCap, join: DashLineJoin) {}
            override fun clipOutKeepouts() {}
            override fun setShadow(blur: Double, color: DashColor) {}
            override fun clearShadow() {}
            override fun fillRect(rect: DashRect, color: DashColor) { drawOps += 1 }
            override fun fillPath(path: DashPath, color: DashColor) { drawOps += 1 }
            override fun strokePath(path: DashPath, color: DashColor, lineWidth: Double, cap: DashLineCap, join: DashLineJoin, dash: List<Double>?) { drawOps += 1 }
            override fun fillCircle(cx: Double, cy: Double, radius: Double, color: DashColor) { drawOps += 1 }
            override fun drawLine(x1: Double, y1: Double, x2: Double, y2: Double, color: DashColor, width: Double, cap: DashLineCap) { drawOps += 1 }
            override fun drawArc(cx: Double, cy: Double, radius: Double, startDeg: Double, endDeg: Double, color: DashColor, lineWidth: Double, cap: DashLineCap) { drawOps += 1 }
            override fun drawPill(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) { drawOps += 1 }
            override fun drawSolidCard(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) { drawOps += 1 }
            override fun drawGlassCard(rect: DashRect) { drawOps += 1 }
            override fun fillLinearGradient(rect: DashRect, x1: Double, y1: Double, x2: Double, y2: Double, colors: List<DashColor>, locations: List<Double>?) { drawOps += 1 }
            override fun drawRadialGlow(cx: Double, cy: Double, radius: Double, innerColor: DashColor, outerColor: DashColor) { drawOps += 1 }
            override fun drawRadialGradient(cx: Double, cy: Double, radius: Double, colors: List<DashColor>, locations: List<Double>) { drawOps += 1 }
            override fun drawText(text: String, x: Double, y: Double, size: Double, weight: DashFontWeight, color: DashColor, align: DashTextAlign, monoDigits: Boolean, glowColor: DashColor?, skew: Double, kern: Double, strokeColor: DashColor?, strokeWidthPercent: Double) { drawOps += 1 }
            override fun drawGradientText(text: String, x: Double, y: Double, size: Double, colors: List<DashColor>, glowColor: DashColor, skew: Double, align: DashTextAlign, kern: Double, horizontal: Boolean) { drawOps += 1 }
            override fun drawImage(name: String, cx: Double, cy: Double, width: Double, height: Double, anchorX: Double, anchorY: Double, rotationDeg: Double, scaleX: Double, scaleY: Double, alpha: Double, additive: Boolean) { drawOps += 1 }
        }
        val powerFX = PowerFXState()
        val reactiveFX = ReactiveThemeState()
        val fxIdle = NitroOverlayFXState()
        dispatchGeneratedNitroEffect(DashboardTheme.CYBER_SPORT, spyCanvas, fxIdle, powerFX, reactiveFX, staticSnap)
        assertEquals(0, drawOps)

        dispatchGeneratedNitroEffect(DashboardTheme.CYBER_SPORT, spyCanvas, fxStatic, powerFX, reactiveFX, staticSnap)
        assertTrue("Active default Nitro must emit draw primitives", drawOps > 50)

        // Verify ReactiveThemeState.nitroMix & DashReactiveSignals.isNitroActive
        val ctx = beginReactiveThemeFrame("cyber", spyCanvas, reactiveFX, powerFX, staticSnap)
        assertTrue(ctx.signals.isNitroActive)
        assertEquals(1.0, ctx.fx.nitroMix, 1e-6)
    }

    @Test
    fun gearShiftThemeExcludesZeehoAndEmitsClippedGiantCenteredShiftEmblem() {
        assertTrue(DashboardTheme.GEAR_SHIFT.capabilities.requiresNinebotBLE)
        assertTrue(DashboardTheme.GEAR_SHIFT.capabilities.isContinuousDynamic)
        assertTrue(DashboardTheme.GEAR_SHIFT.compatibility.supports(DashboardBrand.NINEBOT))
        assertFalse(DashboardTheme.GEAR_SHIFT.compatibility.supports(DashboardBrand.ZEEHO))

        val clipStack = mutableListOf(false)
        val unclipped = mutableListOf<String>()
        val texts = mutableListOf<String>()
        val giantGradients = mutableListOf<Triple<String, Double, Double>>()
        val canvas = object : DashCanvas {
            override var screen: DashScreenProfile = DashScreenProfile.FIVE_INCH
            override fun save() { clipStack.add(clipStack.last()) }
            override fun restore() { if (clipStack.size > 1) clipStack.removeAt(clipStack.lastIndex) }
            override fun translate(dx: Double, dy: Double) {}
            override fun scale(sx: Double, sy: Double) {}
            override fun clipRect(rect: DashRect) {}
            override fun clipPath(path: DashPath, evenOdd: Boolean) {}
            override fun clipStrokedPath(path: DashPath, lineWidth: Double, cap: DashLineCap, join: DashLineJoin) {}
            override fun clipOutKeepouts() { clipStack[clipStack.lastIndex] = true }
            override fun setShadow(blur: Double, color: DashColor) {}
            override fun clearShadow() {}
            override fun fillRect(rect: DashRect, color: DashColor) {}
            override fun fillPath(path: DashPath, color: DashColor) {}
            override fun strokePath(path: DashPath, color: DashColor, lineWidth: Double, cap: DashLineCap, join: DashLineJoin, dash: List<Double>?) {}
            override fun fillCircle(cx: Double, cy: Double, radius: Double, color: DashColor) {}
            override fun drawLine(x1: Double, y1: Double, x2: Double, y2: Double, color: DashColor, width: Double, cap: DashLineCap) {}
            override fun drawArc(cx: Double, cy: Double, radius: Double, startDeg: Double, endDeg: Double, color: DashColor, lineWidth: Double, cap: DashLineCap) {}
            override fun drawPill(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {}
            override fun drawSolidCard(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {}
            override fun drawGlassCard(rect: DashRect) {}
            override fun fillLinearGradient(rect: DashRect, x1: Double, y1: Double, x2: Double, y2: Double, colors: List<DashColor>, locations: List<Double>?) {}
            override fun drawRadialGlow(cx: Double, cy: Double, radius: Double, innerColor: DashColor, outerColor: DashColor) {}
            override fun drawRadialGradient(cx: Double, cy: Double, radius: Double, colors: List<DashColor>, locations: List<Double>) {}
            override fun drawText(text: String, x: Double, y: Double, size: Double, weight: DashFontWeight, color: DashColor, align: DashTextAlign, monoDigits: Boolean, glowColor: DashColor?, skew: Double, kern: Double, strokeColor: DashColor?, strokeWidthPercent: Double) {
                texts.add(text)
                if (!clipStack.last()) unclipped.add(text)
            }
            override fun drawGradientText(text: String, x: Double, y: Double, size: Double, colors: List<DashColor>, glowColor: DashColor, skew: Double, align: DashTextAlign, kern: Double, horizontal: Boolean) {
                giantGradients.add(Triple(text, size, x))
                if (!clipStack.last()) unclipped.add(text)
            }
            override fun drawImage(name: String, cx: Double, cy: Double, width: Double, height: Double, anchorX: Double, anchorY: Double, rotationDeg: Double, scaleX: Double, scaleY: Double, alpha: Double, additive: Boolean) {}
        }

        val pfx = PowerFXState()
        val rfx = ReactiveThemeState()
        val t0 = 1_700_005_000_000L
        var snap = TelemetrySnapshot(
            speedKmh = 48.0,
            telemetrySource = TelemetrySource.VEHICLE_BLE,
            vehiclePowerWatts = 1480.0,
            vehicleBatteryPercent = 84,
            vehicleBatteryVoltage = 78.8,
            bleConnected = true,
            tirePressure = TirePressureReading.SAMPLE_PREVIEW,
            vehicleGear = VehicleGearReading.fromNinebotRaw(2),
            timestampMs = t0
        )
        drawGearShiftTheme(canvas, pfx, rfx, snap)
        assertTrue(unclipped.isEmpty())

        snap = snap.copy(vehicleGear = VehicleGearReading.fromNinebotRaw(5))
        for (i in 1..8) {
            texts.clear()
            giantGradients.clear()
            unclipped.clear()
            clipStack.clear()
            clipStack.add(false)
            drawGearShiftTheme(canvas, pfx, rfx, snap.copy(timestampMs = t0 + i * 33L))
        }
        assertTrue("Shift overlay text must remain inside clipOutKeepouts(): $unclipped", unclipped.isEmpty())
        val giantX1 = giantGradients.firstOrNull { it.first == "X1" && it.second >= 130.0 }
        assertTrue("Expected giant centered X1 glyph, got $giantGradients", giantX1 != null)
        assertEquals(424.0, giantX1!!.third, 2.0)
        assertTrue("Expected spaced CUSTOM X1 callout, got $texts", texts.any { it.contains("C U S T O M   X 1") })
    }

    @Test
    fun communityAiTrioRheostatTiersAndSpritesDrawCleanly() {
        val drawnSprites = LinkedHashSet<String>()
        val probe = object : DashCanvas {
            override var screen: DashScreenProfile = DashScreenProfile.FIVE_INCH
            override fun save() {}
            override fun restore() {}
            override fun translate(dx: Double, dy: Double) {}
            override fun scale(sx: Double, sy: Double) {}
            override fun clipRect(rect: DashRect) {}
            override fun clipPath(path: DashPath, evenOdd: Boolean) {}
            override fun clipStrokedPath(path: DashPath, lineWidth: Double, cap: DashLineCap, join: DashLineJoin) {}
            override fun clipOutKeepouts() {}
            override fun clipOutNinebotKeepouts() {}
            override fun setShadow(blur: Double, color: DashColor) {}
            override fun clearShadow() {}
            override fun fillRect(rect: DashRect, color: DashColor) {}
            override fun fillPath(path: DashPath, color: DashColor) {}
            override fun strokePath(path: DashPath, color: DashColor, lineWidth: Double, cap: DashLineCap, join: DashLineJoin, dash: List<Double>?) {}
            override fun fillCircle(cx: Double, cy: Double, radius: Double, color: DashColor) {}
            override fun drawLine(x1: Double, y1: Double, x2: Double, y2: Double, color: DashColor, width: Double, cap: DashLineCap) {}
            override fun drawArc(cx: Double, cy: Double, radius: Double, startDeg: Double, endDeg: Double, color: DashColor, lineWidth: Double, cap: DashLineCap) {}
            override fun drawPill(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {}
            override fun drawSolidCard(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {}
            override fun drawGlassCard(rect: DashRect) {}
            override fun fillLinearGradient(rect: DashRect, x1: Double, y1: Double, x2: Double, y2: Double, colors: List<DashColor>, locations: List<Double>?) {}
            override fun drawRadialGlow(cx: Double, cy: Double, radius: Double, innerColor: DashColor, outerColor: DashColor) {}
            override fun drawRadialGradient(cx: Double, cy: Double, radius: Double, colors: List<DashColor>, locations: List<Double>) {}
            override fun drawText(text: String, x: Double, y: Double, size: Double, weight: DashFontWeight, color: DashColor, align: DashTextAlign, monoDigits: Boolean, glowColor: DashColor?, skew: Double, kern: Double, strokeColor: DashColor?, strokeWidthPercent: Double) {}
            override fun drawGradientText(text: String, x: Double, y: Double, size: Double, colors: List<DashColor>, glowColor: DashColor, skew: Double, align: DashTextAlign, kern: Double, horizontal: Boolean) {}
            override fun drawImage(name: String, cx: Double, cy: Double, width: Double, height: Double, anchorX: Double, anchorY: Double, rotationDeg: Double, scaleX: Double, scaleY: Double, alpha: Double, additive: Boolean) {
                drawnSprites.add(name)
            }
        }

        val themes = listOf(DashboardTheme.HAJIMIAO, DashboardTheme.BIG_FISH, DashboardTheme.CLAUDE_NOBLE)
        val speeds = listOf(10.0, 38.0, 62.0)
        var t = 1_760_000_000_000L
        for (theme in themes) {
            val pfx = PowerFXState()
            val rfx = ReactiveThemeState()
            for ((idx, spd) in speeds.withIndex()) {
                t += 3_000L
                val watts = when (idx) {
                    0 -> 180.0
                    1 -> 950.0
                    else -> 2600.0
                }
                val snap = TelemetrySnapshot(
                    speedKmh = spd,
                    telemetrySource = TelemetrySource.VEHICLE_BLE,
                    vehiclePowerWatts = watts,
                    peakPowerWatts = 2600.0,
                    vehicleBatteryPercent = 82,
                    bleConnected = true,
                    timestampMs = t
                )
                dispatchGeneratedTheme(theme, probe, pfx, rfx, snap)
                assertEquals(idx + 1, rfx.rheoActiveTier)
                assertEquals(1.0, rfx.rheoW1 + rfx.rheoW2 + rfx.rheoW3, 1e-4)
            }
        }
        assertTrue("Expected Gemini/DeepSeek/Claude logos and multi-tier sprites", drawnSprites.containsAll(listOf("logo_gemini", "logo_deepseek", "logo_claude", "hajimiao_body", "hm2_body", "hm3_body", "bigfish_body", "bf2_body", "bf3_body", "claude_body", "cn2_body", "cn3_body")))
    }

    @Test
    fun motoSportGearBadgeRendersAllGearsParkHiddenAndShiftAnimation() {
        val texts = ArrayList<String>()
        val probe = object : DashCanvas {
            override var screen: DashScreenProfile = DashScreenProfile.FIVE_INCH
            override fun save() {}
            override fun restore() {}
            override fun translate(dx: Double, dy: Double) {}
            override fun scale(sx: Double, sy: Double) {}
            override fun clipRect(rect: DashRect) {}
            override fun clipPath(path: DashPath, evenOdd: Boolean) {}
            override fun clipStrokedPath(path: DashPath, lineWidth: Double, cap: DashLineCap, join: DashLineJoin) {}
            override fun clipOutKeepouts() {}
            override fun clipOutNinebotKeepouts() {}
            override fun setShadow(blur: Double, color: DashColor) {}
            override fun clearShadow() {}
            override fun fillRect(rect: DashRect, color: DashColor) {}
            override fun fillPath(path: DashPath, color: DashColor) {}
            override fun strokePath(path: DashPath, color: DashColor, lineWidth: Double, cap: DashLineCap, join: DashLineJoin, dash: List<Double>?) {}
            override fun fillCircle(cx: Double, cy: Double, radius: Double, color: DashColor) {}
            override fun drawLine(x1: Double, y1: Double, x2: Double, y2: Double, color: DashColor, width: Double, cap: DashLineCap) {}
            override fun drawArc(cx: Double, cy: Double, radius: Double, startDeg: Double, endDeg: Double, color: DashColor, lineWidth: Double, cap: DashLineCap) {}
            override fun drawPill(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {}
            override fun drawSolidCard(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {}
            override fun drawGlassCard(rect: DashRect) {}
            override fun fillLinearGradient(rect: DashRect, x1: Double, y1: Double, x2: Double, y2: Double, colors: List<DashColor>, locations: List<Double>?) {}
            override fun drawRadialGlow(cx: Double, cy: Double, radius: Double, innerColor: DashColor, outerColor: DashColor) {}
            override fun drawRadialGradient(cx: Double, cy: Double, radius: Double, colors: List<DashColor>, locations: List<Double>) {}
            override fun drawText(text: String, x: Double, y: Double, size: Double, weight: DashFontWeight, color: DashColor, align: DashTextAlign, monoDigits: Boolean, glowColor: DashColor?, skew: Double, kern: Double, strokeColor: DashColor?, strokeWidthPercent: Double) {
                texts.add(text)
            }
            override fun drawGradientText(text: String, x: Double, y: Double, size: Double, colors: List<DashColor>, glowColor: DashColor, skew: Double, align: DashTextAlign, kern: Double, horizontal: Boolean) {}
            override fun drawImage(name: String, cx: Double, cy: Double, width: Double, height: Double, anchorX: Double, anchorY: Double, rotationDeg: Double, scaleX: Double, scaleY: Double, alpha: Double, additive: Boolean) {}
        }

        val pfx = PowerFXState()
        val rfx = ReactiveThemeState()
        var tMs = 1_760_000_000_000L

        // 1. GPS-only mode hides badge completely
        texts.clear()
        drawMotoSportTheme(probe, pfx, rfx, TelemetrySnapshot(speedKmh = 48.0, telemetrySource = TelemetrySource.GPS_IMU, bleConnected = false, timestampMs = tMs))
        for (tok in listOf("P", "A", "E", "D", "S", "X1", "X2")) {
            assertFalse("GPS-only MotoSport must hide gear $tok", texts.contains(tok))
        }

        // 2. Locked/parked vehicle at 0 km/h shows "P"
        tMs += 3_000L
        texts.clear()
        drawMotoSportTheme(
            probe, pfx, rfx,
            TelemetrySnapshot(
                speedKmh = 0.0,
                telemetrySource = TelemetrySource.VEHICLE_BLE,
                vehicleMainPowerOn = false,
                bleConnected = true,
                timestampMs = tMs,
                vehicleGear = VehicleGearReading.fromNinebotRaw(2)
            )
        )
        assertTrue("Expected Park badge P, got $texts", texts.contains("P"))

        // 3. All live Ninebot gears A / E / D / S / X1 / X2 render cleanly
        for ((raw, expected) in listOf(0 to "A", 1 to "E", 2 to "D", 3 to "S", 5 to "X1", 6 to "X2")) {
            tMs += 3_000L
            texts.clear()
            drawMotoSportTheme(
                probe, pfx, rfx,
                TelemetrySnapshot(
                    speedKmh = 48.0,
                    telemetrySource = TelemetrySource.VEHICLE_BLE,
                    vehiclePowerWatts = 1200.0,
                    vehicleMainPowerOn = true,
                    bleConnected = true,
                    timestampMs = tMs,
                    vehicleGear = VehicleGearReading.fromNinebotRaw(raw)
                )
            )
            assertTrue("Expected MotoSport gear $expected, got $texts", texts.contains(expected))
        }

        // 4. Upshift D -> S animates outgoing D + incoming S then settles cleanly
        tMs += 3_000L
        val baseD = TelemetrySnapshot(
            speedKmh = 48.0,
            telemetrySource = TelemetrySource.VEHICLE_BLE,
            vehiclePowerWatts = 1200.0,
            vehicleMainPowerOn = true,
            bleConnected = true,
            timestampMs = tMs,
            vehicleGear = VehicleGearReading.fromNinebotRaw(2)
        )
        drawMotoSportTheme(probe, pfx, rfx, baseD)

        val shiftedS = baseD.copy(vehicleGear = VehicleGearReading.fromNinebotRaw(3))
        for (step in 1..2) {
            tMs += 33L
            texts.clear()
            drawMotoSportTheme(probe, pfx, rfx, shiftedS.copy(timestampMs = tMs))
            if (step == 2) {
                assertEquals(1, rfx.gearShiftDirection)
                assertTrue("Expected outgoing D during shift, got $texts", texts.contains("D"))
                assertTrue("Expected incoming S during shift, got $texts", texts.contains("S"))
            }
        }
        tMs += 750L
        texts.clear()
        drawMotoSportTheme(probe, pfx, rfx, shiftedS.copy(timestampMs = tMs))
        assertTrue(texts.contains("S"))
        assertFalse(texts.contains("D"))
    }

    @Test
    fun testPhoneFullScreenProfileClampingAndParity() {
        val p169 = DashScreenProfile.phoneFullScreen()
        assertEquals("phone_full", p169.id)
        assertEquals(960.0, p169.width, 0.001)
        assertEquals(540.0, p169.height, 0.001)
        assertEquals(KeepoutAnchor.NONE, p169.floatingAnchor)
        assertNull(p169.floatingKeepout)
        assertEquals(12.0, p169.leftInset, 0.001)
        assertEquals(12.0, p169.rightInset, 0.001)
        assertEquals(8.0, p169.topInset, 0.001)
        assertEquals(10.0, p169.bottomInset, 0.001)
        assertEquals(p169, DashScreenProfile.fromKey("phone"))
        assertEquals(p169, DashScreenProfile.fromKey("phone_full"))

        val pNotch = DashScreenProfile.phoneFullScreen(
            aspectRatio = 19.5 / 9.0,
            leftSafeFraction = 0.07,
            rightSafeFraction = 0.02,
            topSafeFraction = 0.0,
            bottomSafeFraction = 0.05
        )
        assertEquals(1170.0, pNotch.width, 0.001)
        assertEquals(540.0, pNotch.height, 0.001)
        assertEquals(0, pNotch.width.toInt() % 2)
        assertEquals(82.0, pNotch.leftInset, 0.001)
        assertEquals(23.0, pNotch.rightInset, 0.001)
        assertEquals(27.0, pNotch.bottomInset, 0.001)
        assertNull(pNotch.floatingKeepout)

        val pClamped = DashScreenProfile.phoneFullScreen(
            aspectRatio = 4.5,
            leftSafeFraction = 0.5,
            rightSafeFraction = Double.NaN,
            topSafeFraction = -1.0,
            bottomSafeFraction = 0.5
        )
        assertEquals(1216.0, pClamped.width, 0.001)
        assertEquals(540.0, pClamped.height, 0.001)
        assertEquals(12.0, pClamped.rightInset, 0.001)
        assertEquals(960.0, DashScreenProfile.phoneFullScreen(aspectRatio = Double.NaN).width, 0.001)

        // Native HiDPI backing scale (Issue #117): preserves 540px logical layout while rasterizing up to 1440px
        assertEquals(1.0, p169.backingScale, 0.0001)
        assertEquals(960, p169.backingPixelWidth)
        assertEquals(540, p169.backingPixelHeight)
        for (castProfile in listOf(
            DashScreenProfile.FOUR_THREE_INCH,
            DashScreenProfile.FIVE_INCH,
            DashScreenProfile.SEVEN_INCH,
            DashScreenProfile.ZEEHO_SIX_TWO_INCH,
            DashScreenProfile.ZEEHO_AE3_FIVE_INCH
        )) {
            assertEquals(1.0, castProfile.backingScale, 0.0001)
            assertEquals(castProfile.width.toInt(), castProfile.backingPixelWidth)
            assertEquals(castProfile.height.toInt(), castProfile.backingPixelHeight)
        }

        val p1080 = DashScreenProfile.phoneFullScreen(
            aspectRatio = 2400.0 / 1080.0,
            targetPixelHeight = 1080.0
        )
        assertEquals(1200.0, p1080.width, 0.001)
        assertEquals(540.0, p1080.height, 0.001)
        assertEquals(2.0, p1080.backingScale, 0.0001)
        assertEquals(2400, p1080.backingPixelWidth)
        assertEquals(1080, p1080.backingPixelHeight)

        val pCapped4K = DashScreenProfile.phoneFullScreen(
            aspectRatio = 16.0 / 9.0,
            targetPixelHeight = 2400.0
        )
        assertEquals(1440, pCapped4K.backingPixelHeight)
        assertEquals(2560, pCapped4K.backingPixelWidth)

        assertEquals(1.0, DashScreenProfile.phoneFullScreen(targetPixelHeight = 320.0).backingScale, 0.0001)
        assertEquals(1.0, DashScreenProfile.phoneFullScreen(targetPixelHeight = Double.NaN).backingScale, 0.0001)
    }

    @Test
    fun testCustomWallpaperDrawRectAndGeneratedThemesBackdropContract() {
        val imageDims = listOf(1600.0 to 900.0, 900.0 to 1600.0, 1000.0 to 1000.0, 480.0 to 272.0)
        val profiles = listOf(
            DashScreenProfile.FOUR_THREE_INCH,
            DashScreenProfile.FIVE_INCH,
            DashScreenProfile.SEVEN_INCH,
            DashScreenProfile.ZEEHO_SIX_TWO_INCH,
            DashScreenProfile.ZEEHO_AE3_FIVE_INCH,
            DashScreenProfile.phoneFullScreen(aspectRatio = 21.0 / 9.0)
        )
        for ((iw, ih) in imageDims) {
            for (sp in profiles) {
                val target = DashRect(0.0, 0.0, sp.width, sp.height)
                for (z in listOf(1.0, 1.75, 4.0)) {
                    for (ox in listOf(-1.0, 0.0, 1.0)) {
                        for (oy in listOf(-1.0, 0.0, 1.0)) {
                            val r = computeWallpaperDrawRect(iw, ih, target, z, ox, oy)
                            assertTrue(r.minX <= target.minX + 1e-6)
                            assertTrue(r.minY <= target.minY + 1e-6)
                            assertTrue(r.maxX >= target.maxX - 1e-6)
                            assertTrue(r.maxY >= target.maxY - 1e-6)
                            assertEquals(iw / ih, r.width / r.height, 1e-4)
                        }
                    }
                }
            }
        }

        // Verify all 9 opted-in generated Kotlin themes invoke drawCustomWallpaper when hasCustomWallpaper == true
        // and advance ReactiveThemeState.wallpaperRideMix smoothly between parked (0 km/h) and riding (48 km/h).
        var customWallpaperCalls = 0
        val probe = object : DashCanvas {
            override var screen: DashScreenProfile = DashScreenProfile.FOUR_THREE_INCH
            override val hasCustomWallpaper: Boolean = true
            override fun drawCustomWallpaper(rect: DashRect) {
                customWallpaperCalls += 1
            }
            override fun save() {}
            override fun restore() {}
            override fun translate(dx: Double, dy: Double) {}
            override fun scale(sx: Double, sy: Double) {}
            override fun clipRect(rect: DashRect) {}
            override fun clipPath(path: DashPath, evenOdd: Boolean) {}
            override fun clipStrokedPath(path: DashPath, lineWidth: Double, cap: DashLineCap, join: DashLineJoin) {}
            override fun clipOutKeepouts() {}
            override fun clipOutNinebotKeepouts() {}
            override fun setShadow(blur: Double, color: DashColor) {}
            override fun clearShadow() {}
            override fun fillRect(rect: DashRect, color: DashColor) {}
            override fun fillPath(path: DashPath, color: DashColor) {}
            override fun strokePath(path: DashPath, color: DashColor, lineWidth: Double, cap: DashLineCap, join: DashLineJoin, dash: List<Double>?) {}
            override fun fillCircle(cx: Double, cy: Double, radius: Double, color: DashColor) {}
            override fun drawLine(x1: Double, y1: Double, x2: Double, y2: Double, color: DashColor, width: Double, cap: DashLineCap) {}
            override fun drawArc(cx: Double, cy: Double, radius: Double, startDeg: Double, endDeg: Double, color: DashColor, lineWidth: Double, cap: DashLineCap) {}
            override fun drawPill(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {}
            override fun drawSolidCard(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {}
            override fun drawGlassCard(rect: DashRect) {}
            override fun fillLinearGradient(rect: DashRect, x1: Double, y1: Double, x2: Double, y2: Double, colors: List<DashColor>, locations: List<Double>?) {}
            override fun drawRadialGlow(cx: Double, cy: Double, radius: Double, innerColor: DashColor, outerColor: DashColor) {}
            override fun drawRadialGradient(cx: Double, cy: Double, radius: Double, colors: List<DashColor>, locations: List<Double>) {}
            override fun drawText(text: String, x: Double, y: Double, size: Double, weight: DashFontWeight, color: DashColor, align: DashTextAlign, monoDigits: Boolean, glowColor: DashColor?, skew: Double, kern: Double, strokeColor: DashColor?, strokeWidthPercent: Double) {}
            override fun drawGradientText(text: String, x: Double, y: Double, size: Double, colors: List<DashColor>, glowColor: DashColor, skew: Double, align: DashTextAlign, kern: Double, horizontal: Boolean) {}
            override fun drawImage(name: String, cx: Double, cy: Double, width: Double, height: Double, anchorX: Double, anchorY: Double, rotationDeg: Double, scaleX: Double, scaleY: Double, alpha: Double, additive: Boolean) {}
        }

        val optedIn = DashboardTheme.entries.filter { it.capabilities.supportsCustomWallpaper }
        assertEquals(9, optedIn.size)
        for (theme in optedIn) {
            customWallpaperCalls = 0
            val pfx = PowerFXState()
            val rfx = ReactiveThemeState()
            val parked = TelemetrySnapshot(
                speedKmh = 0.0,
                timestampMs = 1_760_000_000_000L,
                wallpaper = com.zyfzsi.ninebotdash.core.telemetry.WallpaperPresentation(
                    hasWallpaper = true, dimStrength = 0.55, dynamicRidingVeil = true, imageLuminance = 0.6, revision = 1
                )
            )
            dispatchGeneratedTheme(theme, probe, pfx, rfx, parked)
            assertEquals("Theme ${theme.rawValue} must invoke drawCustomWallpaper once", 1, customWallpaperCalls)
            assertEquals(0.0, rfx.wallpaperRideMix, 1e-4)

            val riding = parked.copy(speedKmh = 25.0, timestampMs = 1_760_000_000_500L)
            dispatchGeneratedTheme(theme, probe, pfx, rfx, riding)
            assertTrue("Riding must increase wallpaperRideMix smoothly", rfx.wallpaperRideMix > 0.5)
        }
    }
}
