// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.renderer

import com.zyfzsi.ninebotdash.core.stream.NinebotDashboardModel
import com.zyfzsi.ninebotdash.core.telemetry.CustomWallpaperConfig
import com.zyfzsi.ninebotdash.core.telemetry.DashboardBrand
import com.zyfzsi.ninebotdash.core.telemetry.DashboardScreenSize
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot
import com.zyfzsi.ninebotdash.core.telemetry.ThemeCompatibility
import java.util.Locale
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

// Cross-Platform DashCanvas Primitives (Kotlin Twin of Sources/NinebotDashCore/Themes/DashCanvas.swift)
// Keep signatures strictly synchronized with DashCanvas.swift so auto-generated themes compile untouched.

const val DASH_WIDTH: Double = 848.0
const val DASH_HEIGHT: Double = 480.0
const val DASH_PI: Double = 3.141592653589793

val NINEBOT_TOP_BAR = DashRect(x = 0.0, y = 0.0, width = 848.0, height = 44.0)
val NINEBOT_RIGHT_BOX = DashRect(x = 642.0, y = 44.0, width = 202.0, height = 216.0)
val NINEBOT_LEFT_NAV_BOX = DashRect(x = 4.0, y = 44.0, width = 202.0, height = 216.0)

data class DashColor(
    val r: Double,
    val g: Double,
    val b: Double,
    val a: Double = 1.0
)

data class DashPoint(
    val x: Double,
    val y: Double
)

data class DashRect(
    val x: Double,
    val y: Double,
    val width: Double,
    val height: Double
) {
    val minX: Double get() = x
    val minY: Double get() = y
    val maxX: Double get() = x + width
    val maxY: Double get() = y + height
    val midX: Double get() = x + width * 0.5
    val midY: Double get() = y + height * 0.5

    fun insetBy(dx: Double, dy: Double): DashRect =
        DashRect(x = x + dx, y = y + dy, width = width - dx * 2.0, height = height - dy * 2.0)
}

enum class KeepoutAnchor {
    NONE,
    TOP_RIGHT,
    TOP_LEFT,
    BOTTOM_RIGHT,
    BOTTOM_LEFT
}

data class DashScreenProfile(
    val id: String,
    val displayName: String,
    val width: Double,
    val height: Double,
    val physicalInches: Double,
    val topInset: Double = 0.0,
    val bottomInset: Double = 0.0,
    val leftInset: Double = 0.0,
    val rightInset: Double = 0.0,
    val floatingAnchor: KeepoutAnchor = KeepoutAnchor.NONE,
    val floatingKeepout: DashRect? = null,
    val extraKeepouts: List<DashRect> = emptyList(),
    val brand: DashboardBrand? = null,
    val screenSize: DashboardScreenSize? = null,
    /** HiDPI rasterization scale for local phone rendering (`1.0` for all vehicle casting profiles). */
    val backingScale: Double = 1.0
) {
    val normalizedBackingScale: Double
        get() = if (backingScale.isFinite() && backingScale > 0.0) min(3.0, max(1.0, backingScale)) else 1.0

    val backingPixelWidth: Int
        get() = max(64, ((width * normalizedBackingScale) / 2.0).roundToInt() * 2)

    val backingPixelHeight: Int
        get() = max(64, ((height * normalizedBackingScale) / 2.0).roundToInt() * 2)

    fun isCoveredBy(compatibility: ThemeCompatibility): Boolean {
        val brandOk = brand?.let { compatibility.supports(it) } ?: compatibility.supportsAllBrands
        val sizeOk = screenSize?.let { compatibility.supports(it) } ?: compatibility.supportsAllScreens
        return brandOk && sizeOk
    }

    companion object {
        val FIVE_INCH = DashScreenProfile(
            id = "5inch",
            displayName = "九号 5 寸 (848×480)",
            width = 848.0,
            height = 480.0,
            physicalInches = 5.0,
            topInset = 44.0,
            floatingAnchor = KeepoutAnchor.TOP_RIGHT,
            floatingKeepout = NINEBOT_RIGHT_BOX,
            brand = DashboardBrand.NINEBOT,
            screenSize = DashboardScreenSize.FIVE_INCH
        )

        val FOUR_THREE_INCH = DashScreenProfile(
            id = "4.3inch",
            displayName = "九号 4.3 寸 (480×272)",
            width = 480.0,
            height = 272.0,
            physicalInches = 4.3,
            topInset = 28.0,
            floatingAnchor = KeepoutAnchor.TOP_RIGHT,
            floatingKeepout = DashRect(x = 348.0, y = 28.0, width = 130.0, height = 124.0),
            brand = DashboardBrand.NINEBOT,
            screenSize = DashboardScreenSize.FOUR_THREE_INCH
        )

        val SEVEN_INCH = DashScreenProfile(
            id = "7inch",
            displayName = "九号 7 寸 (1024×600)",
            width = 1024.0,
            height = 600.0,
            physicalInches = 7.0,
            topInset = 58.0,
            floatingAnchor = KeepoutAnchor.TOP_RIGHT,
            floatingKeepout = DashRect(x = 744.0, y = 58.0, width = 276.0, height = 274.0),
            brand = DashboardBrand.NINEBOT,
            screenSize = DashboardScreenSize.SEVEN_INCH
        )

        val ZEEHO_SIX_TWO_INCH = DashScreenProfile(
            id = "zeeho_6.2inch",
            displayName = "极核 6.2 寸 (1024×480)",
            width = 1024.0,
            height = 480.0,
            physicalInches = 6.2,
            topInset = 0.0,
            floatingAnchor = KeepoutAnchor.NONE,
            floatingKeepout = null,
            brand = DashboardBrand.ZEEHO,
            screenSize = DashboardScreenSize.SIX_TWO_INCH
        )

        val ZEEHO_AE3_FIVE_INCH = DashScreenProfile(
            id = "zeeho_ae3",
            displayName = "极核 AE3 5 寸 (1600×770)",
            width = 1600.0,
            height = 770.0,
            physicalInches = 5.0,
            topInset = 0.0,
            floatingAnchor = KeepoutAnchor.NONE,
            floatingKeepout = null,
            brand = DashboardBrand.ZEEHO,
            screenSize = DashboardScreenSize.SIX_TWO_INCH
        )

        val TUPOOZ_M12_PRO = DashScreenProfile(
            id = "tupoozm12pro",
            displayName = "突破者 M12 Pro (1024×512)",
            width = 1024.0,
            height = 512.0,
            physicalInches = 7.2,
            topInset = 0.0,
            floatingAnchor = KeepoutAnchor.NONE,
            floatingKeepout = null,
            brand = DashboardBrand.TUPOOZ,
            screenSize = DashboardScreenSize.SEVEN_INCH
        )

        val CLEAN_FULL_SCREEN = DashScreenProfile(
            id = "clean_full",
            displayName = "全宽无悬浮框 / 极核预适配 (1024×600)",
            width = 1024.0,
            height = 600.0,
            physicalInches = 7.0,
            topInset = 36.0,
            floatingAnchor = KeepoutAnchor.NONE,
            floatingKeepout = null,
            brand = DashboardBrand.ZEEHO,
            screenSize = DashboardScreenSize.SEVEN_INCH
        )

        val TOP_LEFT_KEEPOUT = DashScreenProfile(
            id = "top_left_dock",
            displayName = "左上遮挡+底栏 (960×540)",
            width = 960.0,
            height = 540.0,
            physicalInches = 6.0,
            topInset = 44.0,
            bottomInset = 34.0,
            floatingAnchor = KeepoutAnchor.TOP_LEFT,
            floatingKeepout = DashRect(x = 4.0, y = 44.0, width = 248.0, height = 236.0)
        )

        val BOTTOM_RIGHT_KEEPOUT = DashScreenProfile(
            id = "bottom_right_card",
            displayName = "右下遮挡 (960×540)",
            width = 960.0,
            height = 540.0,
            physicalInches = 6.0,
            topInset = 44.0,
            floatingAnchor = KeepoutAnchor.BOTTOM_RIGHT,
            floatingKeepout = DashRect(x = 704.0, y = 312.0, width = 252.0, height = 224.0)
        )

        val ULTRA_WIDE_SIDE_BAR = DashScreenProfile(
            id = "wide_sidebar",
            displayName = "超宽双侧栏 (1024×420)",
            width = 1024.0,
            height = 420.0,
            physicalInches = 6.5,
            topInset = 36.0,
            leftInset = 48.0,
            rightInset = 48.0,
            floatingAnchor = KeepoutAnchor.NONE,
            floatingKeepout = null
        )

        /**
         * Full-screen landscape phone dashboard preset (zero vehicle overlay keepouts;
         * dynamically adapts canvas width and safe-area margins to the mounted phone screen).
         * When [targetPixelHeight] exceeds the `540` logical height, [backingScale] scales vector
         * rasterization up to native screen sharpness (capped at 1440px height) with zero layout drift.
         */
        fun phoneFullScreen(
            aspectRatio: Double = 16.0 / 9.0,
            leftSafeFraction: Double = 0.0,
            rightSafeFraction: Double = 0.0,
            topSafeFraction: Double = 0.0,
            bottomSafeFraction: Double = 0.0,
            targetPixelHeight: Double? = null
        ): DashScreenProfile {
            val safeAspect = if (aspectRatio.isFinite()) aspectRatio else (16.0 / 9.0)
            val clampedAspect = min(2.25, max(1.55, safeAspect))
            val baseH = 540.0
            val evenW = max(840.0, floor((baseH * clampedAspect) / 2.0 + 0.5) * 2.0)
            val lFrac = min(0.085, max(0.0, if (leftSafeFraction.isFinite()) leftSafeFraction else 0.0))
            val rFrac = min(0.085, max(0.0, if (rightSafeFraction.isFinite()) rightSafeFraction else 0.0))
            val tFrac = min(0.05, max(0.0, if (topSafeFraction.isFinite()) topSafeFraction else 0.0))
            val bFrac = min(0.06, max(0.0, if (bottomSafeFraction.isFinite()) bottomSafeFraction else 0.0))
            val leftInset = max(12.0, floor(evenW * lFrac + 0.5))
            val rightInset = max(12.0, floor(evenW * rFrac + 0.5))
            val topInset = max(8.0, floor(baseH * tFrac + 0.5))
            val bottomInset = max(10.0, floor(baseH * bFrac + 0.5))
            val maxPhonePixelH = 1440.0
            val resolvedScale = if (targetPixelHeight != null && targetPixelHeight.isFinite() && targetPixelHeight > baseH) {
                min(maxPhonePixelH, targetPixelHeight) / baseH
            } else {
                1.0
            }
            val pixW = max(64, ((evenW * resolvedScale) / 2.0).roundToInt() * 2)
            val pixH = max(64, ((baseH * resolvedScale) / 2.0).roundToInt() * 2)
            return DashScreenProfile(
                id = "phone_full",
                displayName = "手机全屏仪表 (${pixW}×${pixH})",
                width = evenW,
                height = baseH,
                physicalInches = 6.1,
                topInset = topInset,
                bottomInset = bottomInset,
                leftInset = leftInset,
                rightInset = rightInset,
                floatingAnchor = KeepoutAnchor.NONE,
                floatingKeepout = null,
                backingScale = resolvedScale
            )
        }

        val ALL_PREVIEW_PROFILES: List<DashScreenProfile> = listOf(
            FIVE_INCH,
            FOUR_THREE_INCH,
            SEVEN_INCH,
            ZEEHO_SIX_TWO_INCH,
            ZEEHO_AE3_FIVE_INCH,
            TUPOOZ_M12_PRO,
            CLEAN_FULL_SCREEN,
            TOP_LEFT_KEEPOUT,
            BOTTOM_RIGHT_KEEPOUT,
            ULTRA_WIDE_SIDE_BAR
        )

        fun fromKey(raw: String?): DashScreenProfile? {
            val k = raw?.trim()?.lowercase(Locale.US)?.takeIf { it.isNotEmpty() } ?: return null
            return when (k) {
                "5inch", "5", "848x480" -> FIVE_INCH
                "4.3inch", "4.3", "480x272" -> FOUR_THREE_INCH
                "7inch", "7", "1024x600" -> SEVEN_INCH
                "zeeho6.2inch", "zeeho_6.2inch", "zeeho62", "6.2inch", "6.2", "1024x480" -> ZEEHO_SIX_TWO_INCH
                "zeehoae3", "zeeho_ae3", "ae3", "1600x770" -> ZEEHO_AE3_FIVE_INCH
                "tupoozm12pro", "tupooz_m12pro", "tupooz", "m12pro", "1024x512" -> TUPOOZ_M12_PRO
                "clean", "clean_full", "fullscreen", "zeeho" -> CLEAN_FULL_SCREEN
                "phone", "phone_full", "phone_fullscreen" -> phoneFullScreen()
                "topleft", "top_left", "top_left_dock" -> TOP_LEFT_KEEPOUT
                "bottomright", "bottom_right", "bottom_right_card" -> BOTTOM_RIGHT_KEEPOUT
                "wide", "wide_sidebar", "ultrawide" -> ULTRA_WIDE_SIDE_BAR
                else -> ALL_PREVIEW_PROFILES.firstOrNull { it.id == k }
            }
        }
    }
}

val NinebotDashboardModel.screenProfile: DashScreenProfile
    get() = when (this) {
        NinebotDashboardModel.FIVE_INCH -> DashScreenProfile.FIVE_INCH
        NinebotDashboardModel.FOUR_THREE_INCH -> DashScreenProfile.FOUR_THREE_INCH
        NinebotDashboardModel.SEVEN_INCH -> DashScreenProfile.SEVEN_INCH
        NinebotDashboardModel.ZEEHO_SIX_TWO_INCH -> DashScreenProfile.ZEEHO_SIX_TWO_INCH
        NinebotDashboardModel.ZEEHO_AE3_FIVE_INCH -> DashScreenProfile.ZEEHO_AE3_FIVE_INCH
        NinebotDashboardModel.TUPOOZ_M12_PRO -> DashScreenProfile.TUPOOZ_M12_PRO
    }

enum class DashFontWeight {
    MEDIUM,
    SEMIBOLD,
    BOLD,
    HEAVY
}

enum class DashFontDesign {
    STANDARD,
    MECHA,
    SERIF_OS
}

enum class DashTextAlign {
    LEFT,
    CENTER,
    RIGHT
}

enum class DashLineCap {
    BUTT,
    ROUND,
    SQUARE
}

enum class DashLineJoin {
    MITER,
    ROUND,
    BEVEL
}

sealed class DashPathOp {
    data class MoveTo(val x: Double, val y: Double) : DashPathOp()
    data class LineTo(val x: Double, val y: Double) : DashPathOp()
    data class QuadTo(val cpx: Double, val cpy: Double, val x: Double, val y: Double) : DashPathOp()
    data class AddRect(val rect: DashRect) : DashPathOp()
    data class AddRoundedRect(val rect: DashRect, val radius: Double) : DashPathOp()
    data object Close : DashPathOp()
}

class DashPath {
    private val _ops = mutableListOf<DashPathOp>()
    val ops: List<DashPathOp> get() = _ops

    fun moveTo(x: Double, y: Double) {
        _ops.add(DashPathOp.MoveTo(x, y))
    }

    fun lineTo(x: Double, y: Double) {
        _ops.add(DashPathOp.LineTo(x, y))
    }

    fun quadTo(cpx: Double, cpy: Double, x: Double, y: Double) {
        _ops.add(DashPathOp.QuadTo(cpx, cpy, x, y))
    }

    fun addRect(rect: DashRect) {
        _ops.add(DashPathOp.AddRect(rect))
    }

    fun addRoundedRect(rect: DashRect, radius: Double) {
        _ops.add(DashPathOp.AddRoundedRect(rect, radius))
    }

    fun addPath(other: DashPath) {
        _ops.addAll(other.ops)
    }

    fun close() {
        _ops.add(DashPathOp.Close)
    }
}

interface DashCanvas {
    val screen: DashScreenProfile
    fun save()
    fun restore()
    fun translate(dx: Double, dy: Double)
    fun scale(sx: Double, sy: Double)
    fun clipRect(rect: DashRect)
    fun clipPath(path: DashPath, evenOdd: Boolean = false)
    fun clipStrokedPath(
        path: DashPath,
        lineWidth: Double,
        cap: DashLineCap = DashLineCap.BUTT,
        join: DashLineJoin = DashLineJoin.MITER
    )
    fun clipOutKeepouts()
    fun clipOutNinebotKeepouts() {
        clipOutKeepouts()
    }
    fun setShadow(blur: Double, color: DashColor)
    fun clearShadow()
    fun setFontDesign(design: DashFontDesign) {}
    fun fillRect(rect: DashRect, color: DashColor)
    fun fillPath(path: DashPath, color: DashColor)
    fun strokePath(
        path: DashPath,
        color: DashColor,
        lineWidth: Double,
        cap: DashLineCap = DashLineCap.BUTT,
        join: DashLineJoin = DashLineJoin.MITER,
        dash: List<Double>? = null
    )
    fun fillCircle(cx: Double, cy: Double, radius: Double, color: DashColor)
    fun drawLine(
        x1: Double,
        y1: Double,
        x2: Double,
        y2: Double,
        color: DashColor,
        width: Double,
        cap: DashLineCap = DashLineCap.ROUND
    )
    fun drawArc(
        cx: Double,
        cy: Double,
        radius: Double,
        startDeg: Double,
        endDeg: Double,
        color: DashColor,
        lineWidth: Double,
        cap: DashLineCap = DashLineCap.BUTT
    )
    fun drawPill(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double)
    fun drawSolidCard(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double = 14.0)
    fun drawGlassCard(rect: DashRect)
    fun fillLinearGradient(
        rect: DashRect,
        x1: Double,
        y1: Double,
        x2: Double,
        y2: Double,
        colors: List<DashColor>,
        locations: List<Double>? = null
    )
    fun drawRadialGlow(cx: Double, cy: Double, radius: Double, innerColor: DashColor, outerColor: DashColor)
    fun drawRadialGradient(
        cx: Double,
        cy: Double,
        radius: Double,
        colors: List<DashColor>,
        locations: List<Double>
    )
    fun drawText(
        text: String,
        x: Double,
        y: Double,
        size: Double,
        weight: DashFontWeight,
        color: DashColor,
        align: DashTextAlign,
        monoDigits: Boolean = false,
        glowColor: DashColor? = null,
        skew: Double = 0.0,
        kern: Double = 0.0,
        strokeColor: DashColor? = null,
        strokeWidthPercent: Double = 0.0
    )
    fun drawGradientText(
        text: String,
        x: Double,
        y: Double,
        size: Double,
        colors: List<DashColor>,
        glowColor: DashColor,
        skew: Double = 0.0,
        align: DashTextAlign = DashTextAlign.CENTER,
        kern: Double = 0.0,
        horizontal: Boolean = false
    )
    fun drawImage(
        name: String,
        cx: Double,
        cy: Double,
        width: Double,
        height: Double,
        anchorX: Double = 0.5,
        anchorY: Double = 0.5,
        rotationDeg: Double = 0.0,
        scaleX: Double = 1.0,
        scaleY: Double = 1.0,
        alpha: Double = 1.0,
        additive: Boolean = false
    )
    /** True when the renderer has an active static custom wallpaper bound for this frame. */
    val hasCustomWallpaper: Boolean
        get() = false
    /** Draws the active custom wallpaper full-bleed inside [rect] with bounded AspectFill pan/zoom. */
    fun drawCustomWallpaper(rect: DashRect) {}
}

// MARK: - Platform-Agnostic Helpers (Exact Twin of DashCanvas.swift)

fun rgba(r: Double, g: Double, b: Double, a: Double = 1.0): DashColor =
    DashColor(r = r, g = g, b = b, a = a)

fun withAlpha(c: DashColor, a: Double): DashColor =
    DashColor(r = c.r, g = c.g, b = c.b, a = a)

fun mixColor(a: DashColor, b: DashColor, k: Double): DashColor {
    val t = dClamp(k, 0.0, 1.0)
    return DashColor(
        r = a.r + (b.r - a.r) * t,
        g = a.g + (b.g - a.g) * t,
        b = a.b + (b.b - a.b) * t,
        a = a.a + (b.a - a.a) * t
    )
}

fun lightenColor(c: DashColor, k: Double): DashColor {
    val t = dClamp(k, 0.0, 1.0)
    return DashColor(
        r = c.r + (255.0 - c.r) * t,
        g = c.g + (255.0 - c.g) * t,
        b = c.b + (255.0 - c.b) * t,
        a = c.a
    )
}

fun dMin(a: Double, b: Double): Double = min(a, b)
fun dMax(a: Double, b: Double): Double = max(a, b)
fun dClamp(v: Double, lo: Double, hi: Double): Double = min(max(v, lo), hi)
fun dLerp(a: Double, b: Double, t: Double): Double =
    a + (b - a) * dClamp(t, 0.0, 1.0)
fun smoothstep(t: Double): Double {
    val u = dClamp(t, 0.0, 1.0)
    return u * u * (3.0 - 2.0 * u)
}
fun lerpPoint(a: DashPoint, b: DashPoint, t: Double): DashPoint =
    DashPoint(x = dLerp(a.x, b.x, t), y = dLerp(a.y, b.y, t))
fun lerpRect(a: DashRect, b: DashRect, t: Double): DashRect =
    DashRect(
        x = dLerp(a.x, b.x, t),
        y = dLerp(a.y, b.y, t),
        width = dLerp(a.width, b.width, t),
        height = dLerp(a.height, b.height, t)
    )
fun strLen(s: String): Int = s.length
fun iMin(a: Int, b: Int): Int = min(a, b)
fun iMax(a: Int, b: Int): Int = max(a, b)
fun iClamp(v: Int, lo: Int, hi: Int): Int = min(max(v, lo), hi)
fun dAbs(v: Double): Double = abs(v)
fun dSin(rad: Double): Double = sin(rad)
fun dCos(rad: Double): Double = cos(rad)
fun dExp(v: Double): Double = exp(v)
fun dRem(a: Double, b: Double): Double = a % b
fun roundInt(v: Double): Int = if (v >= 0.0) floor(v + 0.5).toInt() else ceil(v - 0.5).toInt()
fun ceilInt(v: Double): Int = ceil(v).toInt()
fun ceilDouble(v: Double): Double = ceil(v)
fun floorInt(v: Double): Int = floor(v).toInt()
fun toDouble(v: Int): Double = v.toDouble()
fun toInt(v: Double): Int = v.toInt()

fun fmt0(v: Double): String = String.format(Locale.US, "%.0f", v)
fun fmt1(v: Double): String = String.format(Locale.US, "%.1f", v)
fun fmt2(v: Double): String = String.format(Locale.US, "%.2f", v)
fun fmtSigned2(v: Double): String = String.format(Locale.US, "%+.2f", v)
fun fmtInt2(v: Int): String = String.format(Locale.US, "%02d", v)
fun fmtDeg3(v: Double): String = String.format(Locale.US, "%03.0f", v)

fun formatPowerCompact(watts: Double?): String =
    TelemetrySnapshot.formatPower(watts, compact = true)

fun snapshotClockSec(s: TelemetrySnapshot): Double =
    s.timestampMs.toDouble() / 1000.0

/** Local wall-clock time of the snapshot formatted as `HH:mm` (24h). */
fun snapshotClockText(s: TelemetrySnapshot): String {
    val cal = java.util.Calendar.getInstance()
    cal.timeInMillis = s.timestampMs
    return String.format(
        Locale.US, "%02d:%02d",
        cal.get(java.util.Calendar.HOUR_OF_DAY), cal.get(java.util.Calendar.MINUTE)
    )
}

fun listMaxDouble(values: List<Double>, fallback: Double): Double =
    values.maxOrNull() ?: fallback

fun truncateLabel(text: String, maxChars: Int): String {
    if (maxChars <= 1) return text
    val cpCount = text.codePointCount(0, text.length)
    if (cpCount <= maxChars) return text
    val endIndex = text.offsetByCodePoints(0, maxChars - 1)
    return text.substring(0, endIndex) + "…"
}

/**
 * Deterministic hash in [0, 1) matching Swift's 32-bit unsigned wrapping math bit-for-bit.
 */
fun hashUnit(i: Int, salt: Int): Double {
    var x: UInt = i.toUInt() * 374_761_393u + salt.toUInt() * 668_265_263u
    x = (x xor (x shr 13)) * 1_274_126_177u
    x = x xor (x shr 16)
    return (x and 0xFFFFu).toDouble() / 65_536.0
}

/**
 * Computes a bounded AspectFill destination rectangle for drawing a custom wallpaper image
 * of size [imageWidth] x [imageHeight] inside [target] with [zoom] in `[1, 4]` and normalized
 * pan [offsetX]/[offsetY] in `[-1, 1]`. Guarantees zero uncovered black gaps on any aspect ratio.
 */
fun computeWallpaperDrawRect(
    imageWidth: Double,
    imageHeight: Double,
    target: DashRect,
    zoom: Double,
    offsetX: Double,
    offsetY: Double
): DashRect {
    val safeImgW = dMax(1.0, if (imageWidth.isFinite()) imageWidth else 1.0)
    val safeImgH = dMax(1.0, if (imageHeight.isFinite()) imageHeight else 1.0)
    val safeTargetW = dMax(1.0, if (target.width.isFinite()) target.width else 1.0)
    val safeTargetH = dMax(1.0, if (target.height.isFinite()) target.height else 1.0)
    val safeZoom = dClamp(
        if (zoom.isFinite()) zoom else 1.0,
        CustomWallpaperConfig.MIN_ZOOM,
        CustomWallpaperConfig.MAX_ZOOM
    )
    val safeOx = dClamp(if (offsetX.isFinite()) offsetX else 0.0, -1.0, 1.0)
    val safeOy = dClamp(if (offsetY.isFinite()) offsetY else 0.0, -1.0, 1.0)
    val baseScale = dMax(safeTargetW / safeImgW, safeTargetH / safeImgH)
    val scale = baseScale * safeZoom
    val drawW = safeImgW * scale
    val drawH = safeImgH * scale
    val maxShiftX = dMax(0.0, (drawW - safeTargetW) * 0.5)
    val maxShiftY = dMax(0.0, (drawH - safeTargetH) * 0.5)
    val drawX = target.minX + (safeTargetW - drawW) * 0.5 + safeOx * maxShiftX
    val drawY = target.minY + (safeTargetH - drawH) * 0.5 + safeOy * maxShiftY
    return DashRect(x = drawX, y = drawY, width = drawW, height = drawH)
}
