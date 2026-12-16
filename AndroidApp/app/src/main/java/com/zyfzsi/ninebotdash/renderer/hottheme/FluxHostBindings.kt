// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.renderer.hottheme

import com.zyfzsi.ninebotdash.core.battery.BatterySourceKind
import com.zyfzsi.ninebotdash.core.navigation.NavigationHUDState
import com.zyfzsi.ninebotdash.core.navigation.NavigationManeuver
import com.zyfzsi.ninebotdash.core.navigation.NavigationMapPoint
import com.zyfzsi.ninebotdash.core.navigation.NavigationStatus
import com.zyfzsi.ninebotdash.core.navigation.NavigationTravelMode
import com.zyfzsi.ninebotdash.core.telemetry.NitroReading
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot
import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySource
import com.zyfzsi.ninebotdash.core.telemetry.TirePressureReading
import com.zyfzsi.ninebotdash.core.telemetry.VehicleGearReading
import com.zyfzsi.ninebotdash.core.telemetry.VehicleGearSource
import com.zyfzsi.ninebotdash.core.telemetry.WallpaperPresentation
import com.zyfzsi.ninebotdash.core.telemetry.WeatherReading
import com.zyfzsi.ninebotdash.renderer.*
import com.zyfzsi.ninebotdash.renderer.generated.*

class FluxArrayBox(val elements: MutableList<FluxValue> = ArrayList())

class FluxInstanceBox(
    val typeId: Int,
    val isClass: Boolean,
    val isMutableStruct: Boolean,
    val fields: Array<FluxValue>
) {
    fun copyIfStruct(): FluxInstanceBox =
        if (!isMutableStruct) this else FluxInstanceBox(typeId, false, true, fields.copyOf())
}

sealed class FluxValue {
    object Null : FluxValue()
    data class BoolVal(val v: Boolean) : FluxValue()
    data class IntVal(val v: Int) : FluxValue()
    data class DoubleVal(val v: Double) : FluxValue()
    data class StringVal(val v: String) : FluxValue()
    data class HostEnumVal(val typeName: String, val caseName: String) : FluxValue()
    data class UserEnumVal(val enumTypeId: Int, val caseIndex: Int) : FluxValue()
    data class ArrayVal(val box: FluxArrayBox) : FluxValue()
    data class InstanceVal(val box: FluxInstanceBox) : FluxValue()
    data class HostVal(val obj: Any) : FluxValue()

    val isNull: Boolean get() = this === Null

    fun asBool(line: Int): Boolean =
        (this as? BoolVal)?.v ?: throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：期望 Bool 类型")

    fun asInt(line: Int): Int = when (this) {
        is IntVal -> v
        is DoubleVal -> v.toInt()
        else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：期望 Int 类型")
    }

    fun asDouble(line: Int): Double = when (this) {
        is DoubleVal -> v
        is IntVal -> v.toDouble()
        else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：期望 Double 类型")
    }

    fun asOptionalDouble(line: Int): Double? = if (this === Null) null else asDouble(line)

    fun asString(line: Int): String =
        (this as? StringVal)?.v ?: throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：期望 String 类型")

    fun stringify(): String = when (this) {
        Null -> "nil"
        is BoolVal -> if (v) "true" else "false"
        is IntVal -> v.toString()
        is DoubleVal -> v.toString()
        is StringVal -> v
        is HostEnumVal -> caseName
        is UserEnumVal -> caseIndex.toString()
        is ArrayVal -> "[${box.elements.size}]"
        is InstanceVal -> "struct#${box.typeId}"
        is HostVal -> "<host>"
    }

    fun copyForValueSemantics(): FluxValue =
        if (this is InstanceVal && box.isMutableStruct) InstanceVal(box.copyIfStruct()) else this

    companion object {
        @JvmField val TRUE: BoolVal = BoolVal(true)
        @JvmField val FALSE: BoolVal = BoolVal(false)
        @JvmField val DOUBLE_ZERO: DoubleVal = DoubleVal(0.0)
        @JvmField val DOUBLE_ONE: DoubleVal = DoubleVal(1.0)
        @JvmField val DOUBLE_NEG_ONE: DoubleVal = DoubleVal(-1.0)

        private const val INT_CACHE_LOW = -32
        private const val INT_CACHE_HIGH = 512
        private val INT_CACHE: Array<IntVal> = Array(INT_CACHE_HIGH - INT_CACHE_LOW + 1) { i ->
            IntVal(i + INT_CACHE_LOW)
        }

        fun boolOf(v: Boolean): BoolVal = if (v) TRUE else FALSE

        fun intOf(v: Int): IntVal =
            if (v in INT_CACHE_LOW..INT_CACHE_HIGH) INT_CACHE[v - INT_CACHE_LOW] else IntVal(v)

        fun doubleOf(v: Double): DoubleVal {
            val bits = java.lang.Double.doubleToRawLongBits(v)
            return when (bits) {
                0L -> DOUBLE_ZERO
                0x3FF0000000000000L -> DOUBLE_ONE
                -0x4010000000000000L -> DOUBLE_NEG_ONE
                else -> DoubleVal(v)
            }
        }

        fun isEqual(lhs: FluxValue, rhs: FluxValue): Boolean = when {
            lhs === Null && rhs === Null -> true
            lhs is BoolVal && rhs is BoolVal -> lhs.v == rhs.v
            lhs is IntVal && rhs is IntVal -> lhs.v == rhs.v
            lhs is DoubleVal && rhs is DoubleVal -> lhs.v == rhs.v
            lhs is IntVal && rhs is DoubleVal -> lhs.v.toDouble() == rhs.v
            lhs is DoubleVal && rhs is IntVal -> lhs.v == rhs.v.toDouble()
            lhs is StringVal && rhs is StringVal -> lhs.v == rhs.v
            lhs is HostEnumVal && rhs is HostEnumVal -> lhs.typeName == rhs.typeName && lhs.caseName == rhs.caseName
            lhs is UserEnumVal && rhs is UserEnumVal -> lhs.enumTypeId == rhs.enumTypeId && lhs.caseIndex == rhs.caseIndex
            lhs is HostVal && rhs is HostVal -> lhs.obj == rhs.obj
            else -> false
        }
    }
}

data class FluxHostParamSpec(
    val label: String?,
    val defaultExpr: FluxResolvedExpr? = null,
    val expectedEnumType: String? = null
)

object FluxHostSchema {
    val hostEnumCases: Map<String, Set<String>> = mapOf(
        "DashFontWeight" to setOf("medium", "semibold", "bold", "heavy"),
        "DashFontDesign" to setOf("standard", "mecha", "serifOS"),
        "DashTextAlign" to setOf("left", "center", "right"),
        "DashLineCap" to setOf("butt", "round", "square"),
        "DashLineJoin" to setOf("miter", "round", "bevel"),
        "PowerLevel" to setOf("unavailable", "idle", "regen", "eco", "sport", "boost", "max"),
        "TelemetrySource" to setOf("demo", "gpsIMU", "vehicleBLE", "externalController"),
        "VehicleGearSource" to setOf("none", "ninebotBLE", "externalController", "demo"),
        "BatterySourceKind" to setOf("none", "demo", "vehicleBLE", "smartBMS", "xiaohaBLE", "voltageEstimated"),
        "NavigationStatus" to setOf("idle", "planning", "navigating", "rerouting", "arrived", "error"),
        "NavigationTravelMode" to setOf("electrobike", "motorcycle", "bicycling"),
        "NavigationManeuver" to setOf("straight", "left", "right", "slightLeft", "slightRight", "sharpLeft", "sharpRight", "uTurn", "roundabout", "arrive", "unknown"),
        "KeepoutAnchor" to setOf("none", "topRight", "topLeft", "bottomRight", "bottomLeft"),
        "UpperLayoutPolicy" to setOf("expandHeroWhenNoNav", "swapUpperLeftWidget"),
        "NavFrameStyle" to setOf("seamlessVignette", "sportBezel"),
        "MetricKind" to setOf(
            "tripDistance", "maxSpeed", "avgSpeed", "vehicleBattery", "batteryVoltage",
            "vehicleRange", "peakPower", "clock", "sourceStatus", "compassHeading", "phoneBattery"
        )
    )

    val hostConstants: Map<String, FluxHostConstant> = mapOf(
        "DASH_WIDTH" to FluxHostConstant.DASH_WIDTH,
        "DASH_HEIGHT" to FluxHostConstant.DASH_HEIGHT,
        "DASH_PI" to FluxHostConstant.DASH_PI,
        "NINEBOT_TOP_BAR" to FluxHostConstant.NINEBOT_TOP_BAR,
        "NINEBOT_RIGHT_BOX" to FluxHostConstant.NINEBOT_RIGHT_BOX,
        "NINEBOT_LEFT_NAV_BOX" to FluxHostConstant.NINEBOT_LEFT_NAV_BOX
    )

    private fun p(label: String?, def: FluxResolvedExpr? = null, enumType: String? = null) =
        FluxHostParamSpec(label, def, enumType)

    val hostFunctions: Map<String, Pair<FluxHostFunc, List<FluxHostParamSpec>>> = mapOf(
        "rgba" to (FluxHostFunc.RGBA to listOf(p(null), p(null), p(null), p(null, FluxResolvedExpr.DoubleLit(1.0)))),
        "withAlpha" to (FluxHostFunc.WITH_ALPHA to listOf(p(null), p(null))),
        "mixColor" to (FluxHostFunc.MIX_COLOR to listOf(p(null), p(null), p(null))),
        "lightenColor" to (FluxHostFunc.LIGHTEN_COLOR to listOf(p(null), p(null))),
        "dMin" to (FluxHostFunc.D_MIN to listOf(p(null), p(null))),
        "dMax" to (FluxHostFunc.D_MAX to listOf(p(null), p(null))),
        "dClamp" to (FluxHostFunc.D_CLAMP to listOf(p(null), p(null), p(null))),
        "dLerp" to (FluxHostFunc.D_LERP to listOf(p(null), p(null), p(null))),
        "smoothstep" to (FluxHostFunc.SMOOTHSTEP to listOf(p(null))),
        "lerpPoint" to (FluxHostFunc.LERP_POINT to listOf(p(null), p(null), p(null))),
        "lerpRect" to (FluxHostFunc.LERP_RECT to listOf(p(null), p(null), p(null))),
        "strLen" to (FluxHostFunc.STR_LEN to listOf(p(null))),
        "iMin" to (FluxHostFunc.I_MIN to listOf(p(null), p(null))),
        "iMax" to (FluxHostFunc.I_MAX to listOf(p(null), p(null))),
        "iClamp" to (FluxHostFunc.I_CLAMP to listOf(p(null), p(null), p(null))),
        "dAbs" to (FluxHostFunc.D_ABS to listOf(p(null))),
        "dSin" to (FluxHostFunc.D_SIN to listOf(p(null))),
        "dCos" to (FluxHostFunc.D_COS to listOf(p(null))),
        "dExp" to (FluxHostFunc.D_EXP to listOf(p(null))),
        "dRem" to (FluxHostFunc.D_REM to listOf(p(null), p(null))),
        "roundInt" to (FluxHostFunc.ROUND_INT to listOf(p(null))),
        "ceilInt" to (FluxHostFunc.CEIL_INT to listOf(p(null))),
        "ceilDouble" to (FluxHostFunc.CEIL_DOUBLE to listOf(p(null))),
        "floorInt" to (FluxHostFunc.FLOOR_INT to listOf(p(null))),
        "toDouble" to (FluxHostFunc.TO_DOUBLE to listOf(p(null))),
        "toInt" to (FluxHostFunc.TO_INT to listOf(p(null))),
        "fmt0" to (FluxHostFunc.FMT0 to listOf(p(null))),
        "fmt1" to (FluxHostFunc.FMT1 to listOf(p(null))),
        "fmt2" to (FluxHostFunc.FMT2 to listOf(p(null))),
        "fmtSigned2" to (FluxHostFunc.FMT_SIGNED2 to listOf(p(null))),
        "fmtInt2" to (FluxHostFunc.FMT_INT2 to listOf(p(null))),
        "fmtDeg3" to (FluxHostFunc.FMT_DEG3 to listOf(p(null))),
        "formatPowerCompact" to (FluxHostFunc.FORMAT_POWER_COMPACT to listOf(p(null))),
        "snapshotClockSec" to (FluxHostFunc.SNAPSHOT_CLOCK_SEC to listOf(p(null))),
        "snapshotClockText" to (FluxHostFunc.SNAPSHOT_CLOCK_TEXT to listOf(p(null))),
        "listMaxDouble" to (FluxHostFunc.LIST_MAX_DOUBLE to listOf(p(null), p(null))),
        "truncateLabel" to (FluxHostFunc.TRUNCATE_LABEL to listOf(p(null), p(null))),
        "hashUnit" to (FluxHostFunc.HASH_UNIT to listOf(p(null), p(null))),
        "computeWallpaperDrawRect" to (FluxHostFunc.COMPUTE_WALLPAPER_DRAW_RECT to listOf(
            p("imageWidth"), p("imageHeight"), p("target"), p("zoom"), p("offsetX"), p("offsetY")
        )),
        "DashColor" to (FluxHostFunc.MAKE_DASH_COLOR to listOf(p("r"), p("g"), p("b"), p("a", FluxResolvedExpr.DoubleLit(1.0)))),
        "DashPoint" to (FluxHostFunc.MAKE_DASH_POINT to listOf(p("x"), p("y"))),
        "DashRect" to (FluxHostFunc.MAKE_DASH_RECT to listOf(p("x"), p("y"), p("width"), p("height"))),
        "DashPath" to (FluxHostFunc.MAKE_DASH_PATH to emptyList()),
        "DashThemePalette" to (FluxHostFunc.MAKE_DASH_THEME_PALETTE to listOf(
            p("isDark"), p("bgPrimary"), p("surfaceFill"), p("surfaceStroke"), p("trackFill"),
            p("textPrimary"), p("textSecondary"), p("textMuted"), p("accentPrimary"),
            p("accentSecondary"), p("accentWarn"), p("accentDanger"), p("accentRegen")
        )),
        "SlotPlacement" to (FluxHostFunc.MAKE_SLOT_PLACEMENT to listOf(p("rect"), p("alpha"), p("scale"))),
        "ColorStop" to (FluxHostFunc.MAKE_COLOR_STOP to listOf(p("pos"), p("r"), p("g"), p("b"))),
        "PowerFXState" to (FluxHostFunc.MAKE_POWER_FX_STATE to emptyList()),
        "ReactiveThemeState" to (FluxHostFunc.MAKE_REACTIVE_THEME_STATE to emptyList()),
        "NavigationHUDState" to (FluxHostFunc.MAKE_NAV_HUD_STATE to emptyList()),
        "NavigationMapPoint" to (FluxHostFunc.MAKE_NAV_MAP_POINT to listOf(p("x"), p("y"))),
        "TirePressureReading" to (FluxHostFunc.MAKE_TIRE_PRESSURE_READING to emptyList()),
        "VehicleGearReading" to (FluxHostFunc.MAKE_VEHICLE_GEAR_READING to emptyList()),
        "adaptivePowerOutputScale" to (FluxHostFunc.ADAPTIVE_POWER_OUTPUT_SCALE to listOf(p(null))),
        "adaptivePowerRegenScale" to (FluxHostFunc.ADAPTIVE_POWER_REGEN_SCALE to listOf(p(null))),
        "computePowerReading" to (FluxHostFunc.COMPUTE_POWER_READING to listOf(p("state"), p("s"))),
        "splitPowerValue" to (FluxHostFunc.SPLIT_POWER_VALUE to listOf(p(null))),
        "powerRegenColor" to (FluxHostFunc.POWER_REGEN_COLOR to listOf(
            p("dark", FluxResolvedExpr.BoolLit(true)), p("alpha", FluxResolvedExpr.DoubleLit(1.0))
        )),
        "powerHeatColor" to (FluxHostFunc.POWER_HEAT_COLOR to listOf(
            p(null), p("dark", FluxResolvedExpr.BoolLit(true)), p("alpha", FluxResolvedExpr.DoubleLit(1.0))
        )),
        "powerAccent" to (FluxHostFunc.POWER_ACCENT to listOf(p(null), p("dark", FluxResolvedExpr.BoolLit(true)))),
        "drawPowerArc" to (FluxHostFunc.DRAW_POWER_ARC to listOf(
            p("canvas"), p("cx"), p("cy"), p("radius"), p("lineWidth"), p("startDeg"),
            p("regenSweep"), p("outputSweep"), p("segments"), p("reading"), p("dark", FluxResolvedExpr.BoolLit(true))
        )),
        "drawPowerBar" to (FluxHostFunc.DRAW_POWER_BAR to listOf(
            p("canvas"), p("rect"), p("segments"), p("reading"),
            p("dark", FluxResolvedExpr.BoolLit(true)),
            p("regenShare", FluxResolvedExpr.DoubleLit(0.13)),
            p("skew", FluxResolvedExpr.DoubleLit(3.0))
        )),
        "computeScaleMetrics" to (FluxHostFunc.COMPUTE_SCALE_METRICS to listOf(p("screen"))),
        "dashboardSpeedText" to (FluxHostFunc.DASHBOARD_SPEED_TEXT to listOf(p(null))),
        "mPx" to (FluxHostFunc.M_PX to listOf(p(null), p(null))),
        "mWx" to (FluxHostFunc.M_WX to listOf(p(null), p(null))),
        "mHy" to (FluxHostFunc.M_HY to listOf(p(null), p(null))),
        "mSp" to (FluxHostFunc.M_SP to listOf(p(null), p(null))),
        "mLine" to (FluxHostFunc.M_LINE to listOf(p(null), p(null))),
        "isNavigationSessionActive" to (FluxHostFunc.IS_NAVIGATION_SESSION_ACTIVE to listOf(p(null))),
        "evaluateReactiveSignals" to (FluxHostFunc.EVALUATE_REACTIVE_SIGNALS to listOf(p("s"), p("bat"))),
        "reactiveExpEase" to (FluxHostFunc.REACTIVE_EXP_EASE to listOf(p(null), p(null), p(null), p(null))),
        "beginReactiveThemeFrame" to (FluxHostFunc.BEGIN_REACTIVE_THEME_FRAME to listOf(
            p("themeKey"), p("canvas"), p("state"), p("powerFX"), p("s")
        )),
        "slotX" to (FluxHostFunc.SLOT_X to listOf(p(null), p(null))),
        "slotY" to (FluxHostFunc.SLOT_Y to listOf(p(null), p(null))),
        "resolveResponsiveStage" to (FluxHostFunc.RESOLVE_RESPONSIVE_STAGE to listOf(
            p("ctx"), p("policy", enumType = "UpperLayoutPolicy")
        )),
        "formatSingleMetric" to (FluxHostFunc.FORMAT_SINGLE_METRIC to listOf(
            p("kind", enumType = "MetricKind"), p("ctx"), p("pal")
        )),
        "resolveMetricSlot" to (FluxHostFunc.RESOLVE_METRIC_SLOT to listOf(
            p("blePrimary", enumType = "MetricKind"), p("gpsFallback", enumType = "MetricKind"), p("ctx"), p("pal")
        )),
        "drawSharedLoadReadoutWidget" to (FluxHostFunc.DRAW_SHARED_LOAD_READOUT_WIDGET to listOf(
            p("canvas"), p("slot"), p("ctx"), p("pal"),
            p("skew", FluxResolvedExpr.DoubleLit(0.0)), p("showSubtitle", FluxResolvedExpr.BoolLit(true))
        )),
        "drawCruiseWingWidget" to (FluxHostFunc.DRAW_CRUISE_WING_WIDGET to listOf(p("canvas"), p("slot"), p("ctx"), p("pal"))),
        "hasPriorityTirePressure" to (FluxHostFunc.HAS_PRIORITY_TIRE_PRESSURE to listOf(p(null))),
        "drawTirePressureWidget" to (FluxHostFunc.DRAW_TIRE_PRESSURE_WIDGET to listOf(
            p("canvas"), p("rect"), p("ctx"), p("pal"), p("showFrame", FluxResolvedExpr.BoolLit(false))
        )),
        "resolveBatteryPresentation" to (FluxHostFunc.RESOLVE_BATTERY_PRESENTATION to listOf(p("s"))),
        "sourceIndicator" to (FluxHostFunc.SOURCE_INDICATOR to listOf(p("s"), p("darkStyle"))),
        "drawSubTopStatusPill" to (FluxHostFunc.DRAW_SUB_TOP_STATUS_PILL to listOf(p("canvas"), p("rect"), p("s"), p("darkStyle"))),
        "drawGForceMiniBar" to (FluxHostFunc.DRAW_G_FORCE_MINI_BAR to listOf(p("canvas"), p("centerX"), p("y"), p("width"), p("g"), p("dark"))),
        "speedZoneColor" to (FluxHostFunc.SPEED_ZONE_COLOR to listOf(p(null))),
        "drawKeepoutDebugOverlay" to (FluxHostFunc.DRAW_KEEPOUT_DEBUG_OVERLAY to listOf(p("canvas"))),
        "drawThemeBackdrop" to (FluxHostFunc.DRAW_THEME_BACKDROP to listOf(p("canvas"), p("ctx"), p("fallbackOuterColor"))),
        "drawNavViewportWidget" to (FluxHostFunc.DRAW_NAV_VIEWPORT_WIDGET to listOf(
            p("canvas"), p("slot"), p("slideOffsetX"), p("ctx"), p("pal"),
            p("frameStyle", FluxResolvedExpr.HostEnum("NavFrameStyle", "seamlessVignette"), "NavFrameStyle")
        )),
        "drawNavTurnGlyph" to (FluxHostFunc.DRAW_NAV_TURN_GLYPH to listOf(
            p("canvas"), p("cx"), p("cy"), p("scale"), p("maneuver", enumType = "NavigationManeuver"), p("color")
        )),
        "navManeuverActionLabel" to (FluxHostFunc.NAV_MANEUVER_ACTION_LABEL to listOf(p(null, enumType = "NavigationManeuver"))),
        "navFormatLargeTurnDist" to (FluxHostFunc.NAV_FORMAT_LARGE_TURN_DIST to listOf(p(null))),
        "navFormatRemainingDist" to (FluxHostFunc.NAV_FORMAT_REMAINING_DIST to listOf(p(null))),
        "navFormatRemainingTime" to (FluxHostFunc.NAV_FORMAT_REMAINING_TIME to listOf(p(null))),
        "makeNitroEffectContext" to (FluxHostFunc.MAKE_NITRO_EFFECT_CONTEXT to listOf(
            p("canvas"), p("nitroFX"), p("powerFX"), p("reactiveFX"), p("s"), p("isLightTheme")
        )),
        "isNitroOverlayFXVisible" to (FluxHostFunc.IS_NITRO_OVERLAY_FX_VISIBLE to listOf(p(null))),
        "defaultNitroEffectIsFullyOpaque" to (FluxHostFunc.DEFAULT_NITRO_EFFECT_IS_FULLY_OPAQUE to listOf(p(null))),
        "nitroPrismColor" to (FluxHostFunc.NITRO_PRISM_COLOR to listOf(p("hueTurn"), p("sat"), p("bri"))),
        "resolveNitroColorScheme" to (FluxHostFunc.RESOLVE_NITRO_COLOR_SCHEME to listOf(p("colorId"))),
        "nitroStrobePulseWave" to (FluxHostFunc.NITRO_STROBE_PULSE_WAVE to listOf(p("phase"))),
        "hasNitroTankWidget" to (FluxHostFunc.HAS_NITRO_TANK_WIDGET to listOf(p("s"))),
        "drawNitroGaugeWidget" to (FluxHostFunc.DRAW_NITRO_GAUGE_WIDGET to listOf(
            p("canvas"), p("rect"), p("m"), p("pal"), p("s"), p("showLabel", FluxResolvedExpr.BoolLit(true))
        )),
        "drawDefaultNitroEdgeStrobes" to (FluxHostFunc.DRAW_DEFAULT_NITRO_EDGE_STROBES to listOf(p("canvas"), p("ctx"))),
        "drawDefaultNitroEffect" to (FluxHostFunc.DRAW_DEFAULT_NITRO_EFFECT to listOf(p("canvas"), p("ctx"))),
        "weatherAlertBannerAlpha" to (FluxHostFunc.WEATHER_ALERT_BANNER_ALPHA to listOf(p("s"))),
        "drawWeatherAlertBanner" to (FluxHostFunc.DRAW_WEATHER_ALERT_BANNER to listOf(p("canvas"), p("s"))),
        "drawMotoGearBadge" to (FluxHostFunc.DRAW_MOTO_GEAR_BADGE to listOf(
            p("canvas"), p("badgeX"), p("badgeY"), p("badgeW"), p("badgeH"), p("compact"), p("ctx")
        ))
    )

    val canvasMethods: Map<String, Pair<FluxCanvasMethod, List<FluxHostParamSpec>>> = mapOf(
        "save" to (FluxCanvasMethod.SAVE to emptyList()),
        "restore" to (FluxCanvasMethod.RESTORE to emptyList()),
        "translate" to (FluxCanvasMethod.TRANSLATE to listOf(p("dx"), p("dy"))),
        "scale" to (FluxCanvasMethod.SCALE to listOf(p("sx"), p("sy"))),
        "clipRect" to (FluxCanvasMethod.CLIP_RECT to listOf(p("rect"))),
        "clipPath" to (FluxCanvasMethod.CLIP_PATH to listOf(p("path"), p("evenOdd", FluxResolvedExpr.BoolLit(false)))),
        "clipStrokedPath" to (FluxCanvasMethod.CLIP_STROKED_PATH to listOf(
            p("path"), p("lineWidth"),
            p("cap", FluxResolvedExpr.HostEnum("DashLineCap", "butt"), "DashLineCap"),
            p("join", FluxResolvedExpr.HostEnum("DashLineJoin", "miter"), "DashLineJoin")
        )),
        "clipOutKeepouts" to (FluxCanvasMethod.CLIP_OUT_KEEPOUTS to emptyList()),
        "clipOutNinebotKeepouts" to (FluxCanvasMethod.CLIP_OUT_NINEBOT_KEEPOUTS to emptyList()),
        "setShadow" to (FluxCanvasMethod.SET_SHADOW to listOf(p("blur"), p("color"))),
        "clearShadow" to (FluxCanvasMethod.CLEAR_SHADOW to emptyList()),
        "setFontDesign" to (FluxCanvasMethod.SET_FONT_DESIGN to listOf(p("design", enumType = "DashFontDesign"))),
        "fillRect" to (FluxCanvasMethod.FILL_RECT to listOf(p("rect"), p("color"))),
        "fillPath" to (FluxCanvasMethod.FILL_PATH to listOf(p("path"), p("color"))),
        "strokePath" to (FluxCanvasMethod.STROKE_PATH to listOf(
            p("path"), p("color"), p("lineWidth"),
            p("cap", FluxResolvedExpr.HostEnum("DashLineCap", "butt"), "DashLineCap"),
            p("join", FluxResolvedExpr.HostEnum("DashLineJoin", "miter"), "DashLineJoin"),
            p("dash", FluxResolvedExpr.NilLit)
        )),
        "fillCircle" to (FluxCanvasMethod.FILL_CIRCLE to listOf(p("cx"), p("cy"), p("radius"), p("color"))),
        "drawLine" to (FluxCanvasMethod.DRAW_LINE to listOf(
            p("x1"), p("y1"), p("x2"), p("y2"), p("color"), p("width"),
            p("cap", FluxResolvedExpr.HostEnum("DashLineCap", "round"), "DashLineCap")
        )),
        "drawArc" to (FluxCanvasMethod.DRAW_ARC to listOf(
            p("cx"), p("cy"), p("radius"), p("startDeg"), p("endDeg"), p("color"), p("lineWidth"),
            p("cap", FluxResolvedExpr.HostEnum("DashLineCap", "round"), "DashLineCap")
        )),
        "drawPill" to (FluxCanvasMethod.DRAW_PILL to listOf(p("rect"), p("fill"), p("stroke"), p("radius"))),
        "drawSolidCard" to (FluxCanvasMethod.DRAW_SOLID_CARD to listOf(p("rect"), p("fill"), p("stroke"), p("radius", FluxResolvedExpr.DoubleLit(14.0)))),
        "drawGlassCard" to (FluxCanvasMethod.DRAW_GLASS_CARD to listOf(p("rect"))),
        "fillLinearGradient" to (FluxCanvasMethod.FILL_LINEAR_GRADIENT to listOf(
            p("rect"), p("x1"), p("y1"), p("x2"), p("y2"), p("colors"), p("locations", FluxResolvedExpr.NilLit)
        )),
        "drawRadialGlow" to (FluxCanvasMethod.DRAW_RADIAL_GLOW to listOf(p("cx"), p("cy"), p("radius"), p("innerColor"), p("outerColor"))),
        "drawRadialGradient" to (FluxCanvasMethod.DRAW_RADIAL_GRADIENT to listOf(p("cx"), p("cy"), p("radius"), p("colors"), p("locations"))),
        "drawText" to (FluxCanvasMethod.DRAW_TEXT to listOf(
            p("text"), p("x"), p("y"), p("size"), p("weight", enumType = "DashFontWeight"),
            p("color"), p("align", enumType = "DashTextAlign"),
            p("monoDigits", FluxResolvedExpr.BoolLit(false)),
            p("glowColor", FluxResolvedExpr.NilLit),
            p("skew", FluxResolvedExpr.DoubleLit(0.0)),
            p("kern", FluxResolvedExpr.DoubleLit(0.0)),
            p("strokeColor", FluxResolvedExpr.NilLit),
            p("strokeWidthPercent", FluxResolvedExpr.DoubleLit(0.0))
        )),
        "drawGradientText" to (FluxCanvasMethod.DRAW_GRADIENT_TEXT to listOf(
            p("text"), p("x"), p("y"), p("size"), p("colors"), p("glowColor"),
            p("skew", FluxResolvedExpr.DoubleLit(0.0)),
            p("align", FluxResolvedExpr.HostEnum("DashTextAlign", "center"), "DashTextAlign"),
            p("kern", FluxResolvedExpr.DoubleLit(0.0)),
            p("horizontal", FluxResolvedExpr.BoolLit(false))
        )),
        "drawImage" to (FluxCanvasMethod.DRAW_IMAGE to listOf(
            p("name"), p("cx"), p("cy"), p("width"), p("height"),
            p("anchorX", FluxResolvedExpr.DoubleLit(0.5)),
            p("anchorY", FluxResolvedExpr.DoubleLit(0.5)),
            p("rotationDeg", FluxResolvedExpr.DoubleLit(0.0)),
            p("scaleX", FluxResolvedExpr.DoubleLit(1.0)),
            p("scaleY", FluxResolvedExpr.DoubleLit(1.0)),
            p("alpha", FluxResolvedExpr.DoubleLit(1.0)),
            p("additive", FluxResolvedExpr.BoolLit(false))
        )),
        "drawCustomWallpaper" to (FluxCanvasMethod.DRAW_CUSTOM_WALLPAPER to listOf(p("rect")))
    )

    val pathMethods: Map<String, Pair<FluxPathMethod, List<FluxHostParamSpec>>> = mapOf(
        "moveTo" to (FluxPathMethod.MOVE_TO to listOf(p(null), p(null))),
        "lineTo" to (FluxPathMethod.LINE_TO to listOf(p(null), p(null))),
        "quadTo" to (FluxPathMethod.QUAD_TO to listOf(p(null), p(null), p(null), p(null))),
        "addRect" to (FluxPathMethod.ADD_RECT to listOf(p(null))),
        "addRoundedRect" to (FluxPathMethod.ADD_ROUNDED_RECT to listOf(p(null), p(null))),
        "addPath" to (FluxPathMethod.ADD_PATH to listOf(p(null))),
        "close" to (FluxPathMethod.CLOSE to emptyList())
    )
}

object FluxHostBindings {
    private val CONST_DASH_WIDTH = FluxValue.DoubleVal(DASH_WIDTH)
    private val CONST_DASH_HEIGHT = FluxValue.DoubleVal(DASH_HEIGHT)
    private val CONST_DASH_PI = FluxValue.DoubleVal(DASH_PI)
    private val CONST_NINEBOT_TOP_BAR = FluxValue.HostVal(NINEBOT_TOP_BAR)
    private val CONST_NINEBOT_RIGHT_BOX = FluxValue.HostVal(NINEBOT_RIGHT_BOX)
    private val CONST_NINEBOT_LEFT_NAV_BOX = FluxValue.HostVal(NINEBOT_LEFT_NAV_BOX)

    fun evalConstant(c: FluxHostConstant): FluxValue = when (c) {
        FluxHostConstant.DASH_WIDTH -> CONST_DASH_WIDTH
        FluxHostConstant.DASH_HEIGHT -> CONST_DASH_HEIGHT
        FluxHostConstant.DASH_PI -> CONST_DASH_PI
        FluxHostConstant.NINEBOT_TOP_BAR -> CONST_NINEBOT_TOP_BAR
        FluxHostConstant.NINEBOT_RIGHT_BOX -> CONST_NINEBOT_RIGHT_BOX
        FluxHostConstant.NINEBOT_LEFT_NAV_BOX -> CONST_NINEBOT_LEFT_NAV_BOX
    }

    fun evalHostFunc(fn: FluxHostFunc, args: Array<FluxValue>, off: Int, line: Int): FluxValue = when (fn) {
        FluxHostFunc.RGBA -> FluxValue.HostVal(rgba(args[off].asDouble(line), args[off + 1].asDouble(line), args[off + 2].asDouble(line), args[off + 3].asDouble(line)))
        FluxHostFunc.WITH_ALPHA -> FluxValue.HostVal(withAlpha(asColor(args[off], line), args[off + 1].asDouble(line)))
        FluxHostFunc.MIX_COLOR -> FluxValue.HostVal(mixColor(asColor(args[off], line), asColor(args[off + 1], line), args[off + 2].asDouble(line)))
        FluxHostFunc.LIGHTEN_COLOR -> FluxValue.HostVal(lightenColor(asColor(args[off], line), args[off + 1].asDouble(line)))
        FluxHostFunc.D_MIN -> FluxValue.doubleOf(dMin(args[off].asDouble(line), args[off + 1].asDouble(line)))
        FluxHostFunc.D_MAX -> FluxValue.doubleOf(dMax(args[off].asDouble(line), args[off + 1].asDouble(line)))
        FluxHostFunc.D_CLAMP -> FluxValue.doubleOf(dClamp(args[off].asDouble(line), args[off + 1].asDouble(line), args[off + 2].asDouble(line)))
        FluxHostFunc.D_LERP -> FluxValue.doubleOf(dLerp(args[off].asDouble(line), args[off + 1].asDouble(line), args[off + 2].asDouble(line)))
        FluxHostFunc.SMOOTHSTEP -> FluxValue.doubleOf(smoothstep(args[off].asDouble(line)))
        FluxHostFunc.LERP_POINT -> FluxValue.HostVal(lerpPoint(asPoint(args[off], line), asPoint(args[off + 1], line), args[off + 2].asDouble(line)))
        FluxHostFunc.LERP_RECT -> FluxValue.HostVal(lerpRect(asRect(args[off], line), asRect(args[off + 1], line), args[off + 2].asDouble(line)))
        FluxHostFunc.STR_LEN -> FluxValue.intOf(strLen(args[off].asString(line)))
        FluxHostFunc.I_MIN -> FluxValue.intOf(iMin(args[off].asInt(line), args[off + 1].asInt(line)))
        FluxHostFunc.I_MAX -> FluxValue.intOf(iMax(args[off].asInt(line), args[off + 1].asInt(line)))
        FluxHostFunc.I_CLAMP -> FluxValue.intOf(iClamp(args[off].asInt(line), args[off + 1].asInt(line), args[off + 2].asInt(line)))
        FluxHostFunc.D_ABS -> FluxValue.doubleOf(dAbs(args[off].asDouble(line)))
        FluxHostFunc.D_SIN -> FluxValue.doubleOf(dSin(args[off].asDouble(line)))
        FluxHostFunc.D_COS -> FluxValue.doubleOf(dCos(args[off].asDouble(line)))
        FluxHostFunc.D_EXP -> FluxValue.doubleOf(dExp(args[off].asDouble(line)))
        FluxHostFunc.D_REM -> {
            val denom = args[off + 1].asDouble(line)
            FluxValue.doubleOf(if (denom == 0.0) 0.0 else dRem(args[off].asDouble(line), denom))
        }
        FluxHostFunc.ROUND_INT -> FluxValue.intOf(roundInt(args[off].asDouble(line)))
        FluxHostFunc.CEIL_INT -> FluxValue.intOf(ceilInt(args[off].asDouble(line)))
        FluxHostFunc.CEIL_DOUBLE -> FluxValue.doubleOf(ceilDouble(args[off].asDouble(line)))
        FluxHostFunc.FLOOR_INT -> FluxValue.intOf(floorInt(args[off].asDouble(line)))
        FluxHostFunc.TO_DOUBLE -> FluxValue.doubleOf(args[off].asDouble(line))
        FluxHostFunc.TO_INT -> FluxValue.intOf(args[off].asInt(line))
        FluxHostFunc.FMT0 -> FluxValue.StringVal(fmt0(args[off].asDouble(line)))
        FluxHostFunc.FMT1 -> FluxValue.StringVal(fmt1(args[off].asDouble(line)))
        FluxHostFunc.FMT2 -> FluxValue.StringVal(fmt2(args[off].asDouble(line)))
        FluxHostFunc.FMT_SIGNED2 -> FluxValue.StringVal(fmtSigned2(args[off].asDouble(line)))
        FluxHostFunc.FMT_INT2 -> FluxValue.StringVal(fmtInt2(args[off].asInt(line)))
        FluxHostFunc.FMT_DEG3 -> FluxValue.StringVal(fmtDeg3(args[off].asDouble(line)))
        FluxHostFunc.FORMAT_POWER_COMPACT -> FluxValue.StringVal(formatPowerCompact(args[off].asOptionalDouble(line)))
        FluxHostFunc.SNAPSHOT_CLOCK_SEC -> FluxValue.doubleOf(snapshotClockSec(asTelemetry(args[off], line)))
        FluxHostFunc.SNAPSHOT_CLOCK_TEXT -> FluxValue.StringVal(snapshotClockText(asTelemetry(args[off], line)))
        FluxHostFunc.LIST_MAX_DOUBLE -> FluxValue.doubleOf(listMaxDouble(asDoubleList(args[off], line), args[off + 1].asDouble(line)))
        FluxHostFunc.TRUNCATE_LABEL -> FluxValue.StringVal(truncateLabel(args[off].asString(line), args[off + 1].asInt(line)))
        FluxHostFunc.HASH_UNIT -> FluxValue.doubleOf(hashUnit(args[off].asInt(line), args[off + 1].asInt(line)))
        FluxHostFunc.COMPUTE_WALLPAPER_DRAW_RECT -> FluxValue.HostVal(
            computeWallpaperDrawRect(
                imageWidth = args[off].asDouble(line),
                imageHeight = args[off + 1].asDouble(line),
                target = asRect(args[off + 2], line),
                zoom = args[off + 3].asDouble(line),
                offsetX = args[off + 4].asDouble(line),
                offsetY = args[off + 5].asDouble(line)
            )
        )
        FluxHostFunc.MAKE_DASH_COLOR -> FluxValue.HostVal(DashColor(args[off].asDouble(line), args[off + 1].asDouble(line), args[off + 2].asDouble(line), args[off + 3].asDouble(line)))
        FluxHostFunc.MAKE_DASH_POINT -> FluxValue.HostVal(DashPoint(args[off].asDouble(line), args[off + 1].asDouble(line)))
        FluxHostFunc.MAKE_DASH_RECT -> FluxValue.HostVal(DashRect(args[off].asDouble(line), args[off + 1].asDouble(line), args[off + 2].asDouble(line), args[off + 3].asDouble(line)))
        FluxHostFunc.MAKE_DASH_PATH -> FluxValue.HostVal(DashPath())
        FluxHostFunc.MAKE_DASH_SCREEN_PROFILE -> FluxValue.HostVal(DashScreenProfile.FIVE_INCH)
        FluxHostFunc.MAKE_DASH_THEME_PALETTE -> FluxValue.HostVal(
            DashThemePalette(
                isDark = args[off].asBool(line),
                bgPrimary = asColor(args[off + 1], line),
                surfaceFill = asColor(args[off + 2], line),
                surfaceStroke = asColor(args[off + 3], line),
                trackFill = asColor(args[off + 4], line),
                textPrimary = asColor(args[off + 5], line),
                textSecondary = asColor(args[off + 6], line),
                textMuted = asColor(args[off + 7], line),
                accentPrimary = asColor(args[off + 8], line),
                accentSecondary = asColor(args[off + 9], line),
                accentWarn = asColor(args[off + 10], line),
                accentDanger = asColor(args[off + 11], line),
                accentRegen = asColor(args[off + 12], line)
            )
        )
        FluxHostFunc.MAKE_SLOT_PLACEMENT -> FluxValue.HostVal(SlotPlacement(asRect(args[off], line), args[off + 1].asDouble(line), args[off + 2].asDouble(line)))
        FluxHostFunc.MAKE_COLOR_STOP -> FluxValue.HostVal(ColorStop(args[off].asDouble(line), args[off + 1].asDouble(line), args[off + 2].asDouble(line), args[off + 3].asDouble(line)))
        FluxHostFunc.MAKE_POWER_FX_STATE -> FluxValue.HostVal(PowerFXState())
        FluxHostFunc.MAKE_REACTIVE_THEME_STATE -> FluxValue.HostVal(ReactiveThemeState())
        FluxHostFunc.MAKE_NAV_HUD_STATE -> FluxValue.HostVal(NavigationHUDState())
        FluxHostFunc.MAKE_NAV_MAP_POINT -> FluxValue.HostVal(NavigationMapPoint(args[off].asDouble(line), args[off + 1].asDouble(line)))
        FluxHostFunc.MAKE_TIRE_PRESSURE_READING -> FluxValue.HostVal(TirePressureReading())
        FluxHostFunc.MAKE_VEHICLE_GEAR_READING -> FluxValue.HostVal(VehicleGearReading())
        FluxHostFunc.ADAPTIVE_POWER_OUTPUT_SCALE -> FluxValue.doubleOf(adaptivePowerOutputScale(args[off].asDouble(line)))
        FluxHostFunc.ADAPTIVE_POWER_REGEN_SCALE -> FluxValue.doubleOf(adaptivePowerRegenScale(args[off].asDouble(line)))
        FluxHostFunc.COMPUTE_POWER_READING -> FluxValue.HostVal(computePowerReading(asPowerFX(args[off], line), asTelemetry(args[off + 1], line)))
        FluxHostFunc.SPLIT_POWER_VALUE -> FluxValue.HostVal(splitPowerValue(args[off].asOptionalDouble(line)))
        FluxHostFunc.POWER_REGEN_COLOR -> FluxValue.HostVal(powerRegenColor(args[off].asBool(line), args[off + 1].asDouble(line)))
        FluxHostFunc.POWER_HEAT_COLOR -> FluxValue.HostVal(powerHeatColor(args[off].asDouble(line), args[off + 1].asBool(line), args[off + 2].asDouble(line)))
        FluxHostFunc.POWER_ACCENT -> FluxValue.HostVal(powerAccent(asPowerReading(args[off], line), args[off + 1].asBool(line)))
        FluxHostFunc.DRAW_POWER_ARC -> {
            drawPowerArc(
                asCanvas(args[off], line), args[off + 1].asDouble(line), args[off + 2].asDouble(line), args[off + 3].asDouble(line),
                args[off + 4].asDouble(line), args[off + 5].asDouble(line), args[off + 6].asDouble(line), args[off + 7].asDouble(line),
                args[off + 8].asInt(line), asPowerReading(args[off + 9], line), args[off + 10].asBool(line)
            )
            FluxValue.Null
        }
        FluxHostFunc.DRAW_POWER_BAR -> {
            drawPowerBar(
                asCanvas(args[off], line), asRect(args[off + 1], line), args[off + 2].asInt(line), asPowerReading(args[off + 3], line),
                args[off + 4].asBool(line), args[off + 5].asDouble(line), args[off + 6].asDouble(line)
            )
            FluxValue.Null
        }
        FluxHostFunc.COMPUTE_SCALE_METRICS -> FluxValue.HostVal(computeScaleMetrics(asScreen(args[off], line)))
        FluxHostFunc.DASHBOARD_SPEED_TEXT -> FluxValue.StringVal(dashboardSpeedText(asTelemetry(args[off], line)))
        FluxHostFunc.M_PX -> FluxValue.doubleOf(mPx(asMetrics(args[off], line), args[off + 1].asDouble(line)))
        FluxHostFunc.M_WX -> FluxValue.doubleOf(mWx(asMetrics(args[off], line), args[off + 1].asDouble(line)))
        FluxHostFunc.M_HY -> FluxValue.doubleOf(mHy(asMetrics(args[off], line), args[off + 1].asDouble(line)))
        FluxHostFunc.M_SP -> FluxValue.doubleOf(mSp(asMetrics(args[off], line), args[off + 1].asDouble(line)))
        FluxHostFunc.M_LINE -> FluxValue.doubleOf(mLine(asMetrics(args[off], line), args[off + 1].asDouble(line)))
        FluxHostFunc.IS_NAVIGATION_SESSION_ACTIVE -> FluxValue.boolOf(isNavigationSessionActive(if (args[off].isNull) null else asNavHUD(args[off], line)))
        FluxHostFunc.EVALUATE_REACTIVE_SIGNALS -> FluxValue.HostVal(evaluateReactiveSignals(asTelemetry(args[off], line), asBattery(args[off + 1], line)))
        FluxHostFunc.REACTIVE_EXP_EASE -> FluxValue.doubleOf(reactiveExpEase(args[off].asDouble(line), args[off + 1].asDouble(line), args[off + 2].asDouble(line), args[off + 3].asDouble(line)))
        FluxHostFunc.BEGIN_REACTIVE_THEME_FRAME -> FluxValue.HostVal(
            beginReactiveThemeFrame(
                themeKey = args[off].asString(line),
                canvas = asCanvas(args[off + 1], line),
                state = asReactiveState(args[off + 2], line),
                powerFX = asPowerFX(args[off + 3], line),
                s = asTelemetry(args[off + 4], line)
            )
        )
        FluxHostFunc.SLOT_X -> FluxValue.doubleOf(slotX(asSlot(args[off], line), args[off + 1].asDouble(line)))
        FluxHostFunc.SLOT_Y -> FluxValue.doubleOf(slotY(asSlot(args[off], line), args[off + 1].asDouble(line)))
        FluxHostFunc.RESOLVE_RESPONSIVE_STAGE -> FluxValue.HostVal(resolveResponsiveStage(asThemeCtx(args[off], line), asUpperPolicy(args[off + 1], line)))
        FluxHostFunc.FORMAT_SINGLE_METRIC -> FluxValue.HostVal(formatSingleMetric(asMetricKind(args[off], line), asThemeCtx(args[off + 1], line), asPalette(args[off + 2], line)))
        FluxHostFunc.RESOLVE_METRIC_SLOT -> FluxValue.HostVal(resolveMetricSlot(asMetricKind(args[off], line), asMetricKind(args[off + 1], line), asThemeCtx(args[off + 2], line), asPalette(args[off + 3], line)))
        FluxHostFunc.DRAW_SHARED_LOAD_READOUT_WIDGET -> {
            drawSharedLoadReadoutWidget(asCanvas(args[off], line), asSlot(args[off + 1], line), asThemeCtx(args[off + 2], line), asPalette(args[off + 3], line), args[off + 4].asDouble(line), args[off + 5].asBool(line))
            FluxValue.Null
        }
        FluxHostFunc.DRAW_CRUISE_WING_WIDGET -> {
            drawCruiseWingWidget(asCanvas(args[off], line), asSlot(args[off + 1], line), asThemeCtx(args[off + 2], line), asPalette(args[off + 3], line))
            FluxValue.Null
        }
        FluxHostFunc.HAS_PRIORITY_TIRE_PRESSURE -> FluxValue.boolOf(hasPriorityTirePressure(asThemeCtx(args[off], line)))
        FluxHostFunc.DRAW_TIRE_PRESSURE_WIDGET -> {
            drawTirePressureWidget(asCanvas(args[off], line), asRect(args[off + 1], line), asThemeCtx(args[off + 2], line), asPalette(args[off + 3], line), args[off + 4].asBool(line))
            FluxValue.Null
        }
        FluxHostFunc.RESOLVE_BATTERY_PRESENTATION -> FluxValue.HostVal(resolveBatteryPresentation(asTelemetry(args[off], line)))
        FluxHostFunc.SOURCE_INDICATOR -> FluxValue.HostVal(sourceIndicator(asTelemetry(args[off], line), args[off + 1].asBool(line)))
        FluxHostFunc.DRAW_SUB_TOP_STATUS_PILL -> {
            drawSubTopStatusPill(asCanvas(args[off], line), asRect(args[off + 1], line), asTelemetry(args[off + 2], line), args[off + 3].asBool(line))
            FluxValue.Null
        }
        FluxHostFunc.DRAW_G_FORCE_MINI_BAR -> {
            drawGForceMiniBar(asCanvas(args[off], line), args[off + 1].asDouble(line), args[off + 2].asDouble(line), args[off + 3].asDouble(line), args[off + 4].asDouble(line), args[off + 5].asBool(line))
            FluxValue.Null
        }
        FluxHostFunc.SPEED_ZONE_COLOR -> FluxValue.HostVal(speedZoneColor(args[off].asDouble(line)))
        FluxHostFunc.DRAW_KEEPOUT_DEBUG_OVERLAY -> { drawKeepoutDebugOverlay(asCanvas(args[off], line)); FluxValue.Null }
        FluxHostFunc.DRAW_THEME_BACKDROP -> FluxValue.boolOf(drawThemeBackdrop(asCanvas(args[off], line), asThemeCtx(args[off + 1], line), asColor(args[off + 2], line)))
        FluxHostFunc.DRAW_NAV_VIEWPORT_WIDGET -> {
            drawNavViewportWidget(asCanvas(args[off], line), asSlot(args[off + 1], line), args[off + 2].asDouble(line), asThemeCtx(args[off + 3], line), asPalette(args[off + 4], line), asNavFrameStyle(args[off + 5], line))
            FluxValue.Null
        }
        FluxHostFunc.DRAW_NAV_TURN_GLYPH -> {
            drawNavTurnGlyph(asCanvas(args[off], line), args[off + 1].asDouble(line), args[off + 2].asDouble(line), args[off + 3].asDouble(line), asManeuver(args[off + 4], line), asColor(args[off + 5], line))
            FluxValue.Null
        }
        FluxHostFunc.NAV_MANEUVER_ACTION_LABEL -> FluxValue.StringVal(navManeuverActionLabel(asManeuver(args[off], line)))
        FluxHostFunc.NAV_FORMAT_LARGE_TURN_DIST -> FluxValue.StringVal(navFormatLargeTurnDist(args[off].asDouble(line)))
        FluxHostFunc.NAV_FORMAT_REMAINING_DIST -> FluxValue.StringVal(navFormatRemainingDist(args[off].asDouble(line)))
        FluxHostFunc.NAV_FORMAT_REMAINING_TIME -> FluxValue.StringVal(navFormatRemainingTime(args[off].asDouble(line)))
        FluxHostFunc.MAKE_NITRO_EFFECT_CONTEXT -> FluxValue.HostVal(
            makeNitroEffectContext(
                asCanvas(args[off], line), asNitroFX(args[off + 1], line), asPowerFX(args[off + 2], line),
                asReactiveState(args[off + 3], line), asTelemetry(args[off + 4], line), args[off + 5].asBool(line)
            )
        )
        FluxHostFunc.IS_NITRO_OVERLAY_FX_VISIBLE -> FluxValue.boolOf(isNitroOverlayFXVisible(asNitroFX(args[off], line)))
        FluxHostFunc.DEFAULT_NITRO_EFFECT_IS_FULLY_OPAQUE -> FluxValue.boolOf(defaultNitroEffectIsFullyOpaque(asNitroFX(args[off], line)))
        FluxHostFunc.NITRO_PRISM_COLOR -> FluxValue.HostVal(nitroPrismColor(args[off].asDouble(line), args[off + 1].asDouble(line), args[off + 2].asDouble(line)))
        FluxHostFunc.RESOLVE_NITRO_COLOR_SCHEME -> FluxValue.HostVal(resolveNitroColorScheme(args[off].asString(line)))
        FluxHostFunc.NITRO_STROBE_PULSE_WAVE -> FluxValue.doubleOf(nitroStrobePulseWave(args[off].asDouble(line)))
        FluxHostFunc.HAS_NITRO_TANK_WIDGET -> FluxValue.boolOf(hasNitroTankWidget(asTelemetry(args[off], line)))
        FluxHostFunc.DRAW_NITRO_GAUGE_WIDGET -> {
            drawNitroGaugeWidget(asCanvas(args[off], line), asRect(args[off + 1], line), asMetrics(args[off + 2], line), asPalette(args[off + 3], line), asTelemetry(args[off + 4], line), args[off + 5].asBool(line))
            FluxValue.Null
        }
        FluxHostFunc.DRAW_DEFAULT_NITRO_EDGE_STROBES -> { drawDefaultNitroEdgeStrobes(asCanvas(args[off], line), asNitroCtx(args[off + 1], line)); FluxValue.Null }
        FluxHostFunc.DRAW_DEFAULT_NITRO_EFFECT -> { drawDefaultNitroEffect(asCanvas(args[off], line), asNitroCtx(args[off + 1], line)); FluxValue.Null }
        FluxHostFunc.TELEMETRY_FORMAT_POWER -> FluxValue.StringVal(TelemetrySnapshot.formatPower(args[off].asOptionalDouble(line), args[off + 1].asBool(line)))
        FluxHostFunc.WEATHER_ALERT_BANNER_ALPHA -> FluxValue.doubleOf(weatherAlertBannerAlpha(asTelemetry(args[off], line)))
        FluxHostFunc.DRAW_WEATHER_ALERT_BANNER -> { drawWeatherAlertBanner(asCanvas(args[off], line), asTelemetry(args[off + 1], line)); FluxValue.Null }
        FluxHostFunc.DRAW_MOTO_GEAR_BADGE -> {
            drawMotoGearBadge(
                asCanvas(args[off], line), args[off + 1].asDouble(line), args[off + 2].asDouble(line),
                args[off + 3].asDouble(line), args[off + 4].asDouble(line), args[off + 5].asBool(line), asThemeCtx(args[off + 6], line)
            )
            FluxValue.Null
        }
    }

    fun evalCanvasMethod(canvas: DashCanvas, method: FluxCanvasMethod, args: Array<FluxValue>, off: Int, line: Int): FluxValue {
        when (method) {
            FluxCanvasMethod.SAVE -> canvas.save()
            FluxCanvasMethod.RESTORE -> canvas.restore()
            FluxCanvasMethod.TRANSLATE -> canvas.translate(args[off].asDouble(line), args[off + 1].asDouble(line))
            FluxCanvasMethod.SCALE -> canvas.scale(args[off].asDouble(line), args[off + 1].asDouble(line))
            FluxCanvasMethod.CLIP_RECT -> canvas.clipRect(asRect(args[off], line))
            FluxCanvasMethod.CLIP_PATH -> canvas.clipPath(asPath(args[off], line), args[off + 1].asBool(line))
            FluxCanvasMethod.CLIP_STROKED_PATH -> canvas.clipStrokedPath(asPath(args[off], line), args[off + 1].asDouble(line), asLineCap(args[off + 2], line), asLineJoin(args[off + 3], line))
            FluxCanvasMethod.CLIP_OUT_KEEPOUTS -> canvas.clipOutKeepouts()
            FluxCanvasMethod.CLIP_OUT_NINEBOT_KEEPOUTS -> canvas.clipOutNinebotKeepouts()
            FluxCanvasMethod.SET_SHADOW -> canvas.setShadow(args[off].asDouble(line), asColor(args[off + 1], line))
            FluxCanvasMethod.CLEAR_SHADOW -> canvas.clearShadow()
            FluxCanvasMethod.SET_FONT_DESIGN -> canvas.setFontDesign(asFontDesign(args[off], line))
            FluxCanvasMethod.FILL_RECT -> canvas.fillRect(asRect(args[off], line), asColor(args[off + 1], line))
            FluxCanvasMethod.FILL_PATH -> canvas.fillPath(asPath(args[off], line), asColor(args[off + 1], line))
            FluxCanvasMethod.STROKE_PATH -> canvas.strokePath(
                asPath(args[off], line), asColor(args[off + 1], line), args[off + 2].asDouble(line),
                asLineCap(args[off + 3], line), asLineJoin(args[off + 4], line),
                if (args[off + 5].isNull) null else asDoubleList(args[off + 5], line)
            )
            FluxCanvasMethod.FILL_CIRCLE -> canvas.fillCircle(args[off].asDouble(line), args[off + 1].asDouble(line), args[off + 2].asDouble(line), asColor(args[off + 3], line))
            FluxCanvasMethod.DRAW_LINE -> canvas.drawLine(args[off].asDouble(line), args[off + 1].asDouble(line), args[off + 2].asDouble(line), args[off + 3].asDouble(line), asColor(args[off + 4], line), args[off + 5].asDouble(line), asLineCap(args[off + 6], line))
            FluxCanvasMethod.DRAW_ARC -> canvas.drawArc(args[off].asDouble(line), args[off + 1].asDouble(line), args[off + 2].asDouble(line), args[off + 3].asDouble(line), args[off + 4].asDouble(line), asColor(args[off + 5], line), args[off + 6].asDouble(line), asLineCap(args[off + 7], line))
            FluxCanvasMethod.DRAW_PILL -> canvas.drawPill(asRect(args[off], line), asColor(args[off + 1], line), asColor(args[off + 2], line), args[off + 3].asDouble(line))
            FluxCanvasMethod.DRAW_SOLID_CARD -> canvas.drawSolidCard(asRect(args[off], line), asColor(args[off + 1], line), asColor(args[off + 2], line), args[off + 3].asDouble(line))
            FluxCanvasMethod.DRAW_GLASS_CARD -> canvas.drawGlassCard(asRect(args[off], line))
            FluxCanvasMethod.FILL_LINEAR_GRADIENT -> canvas.fillLinearGradient(
                asRect(args[off], line), args[off + 1].asDouble(line), args[off + 2].asDouble(line), args[off + 3].asDouble(line), args[off + 4].asDouble(line),
                asColorList(args[off + 5], line), if (args[off + 6].isNull) null else asDoubleList(args[off + 6], line)
            )
            FluxCanvasMethod.DRAW_RADIAL_GLOW -> canvas.drawRadialGlow(args[off].asDouble(line), args[off + 1].asDouble(line), args[off + 2].asDouble(line), asColor(args[off + 3], line), asColor(args[off + 4], line))
            FluxCanvasMethod.DRAW_RADIAL_GRADIENT -> canvas.drawRadialGradient(args[off].asDouble(line), args[off + 1].asDouble(line), args[off + 2].asDouble(line), asColorList(args[off + 3], line), asDoubleList(args[off + 4], line))
            FluxCanvasMethod.DRAW_TEXT -> canvas.drawText(
                text = args[off].asString(line), x = args[off + 1].asDouble(line), y = args[off + 2].asDouble(line),
                size = args[off + 3].asDouble(line), weight = asFontWeight(args[off + 4], line),
                color = asColor(args[off + 5], line), align = asTextAlign(args[off + 6], line),
                monoDigits = args[off + 7].asBool(line),
                glowColor = if (args[off + 8].isNull) null else asColor(args[off + 8], line),
                skew = args[off + 9].asDouble(line), kern = args[off + 10].asDouble(line),
                strokeColor = if (args[off + 11].isNull) null else asColor(args[off + 11], line),
                strokeWidthPercent = args[off + 12].asDouble(line)
            )
            FluxCanvasMethod.DRAW_GRADIENT_TEXT -> canvas.drawGradientText(
                text = args[off].asString(line), x = args[off + 1].asDouble(line), y = args[off + 2].asDouble(line),
                size = args[off + 3].asDouble(line), colors = asColorList(args[off + 4], line),
                glowColor = asColor(args[off + 5], line), skew = args[off + 6].asDouble(line),
                align = asTextAlign(args[off + 7], line), kern = args[off + 8].asDouble(line), horizontal = args[off + 9].asBool(line)
            )
            FluxCanvasMethod.DRAW_IMAGE -> canvas.drawImage(
                name = args[off].asString(line), cx = args[off + 1].asDouble(line), cy = args[off + 2].asDouble(line),
                width = args[off + 3].asDouble(line), height = args[off + 4].asDouble(line),
                anchorX = args[off + 5].asDouble(line), anchorY = args[off + 6].asDouble(line),
                rotationDeg = args[off + 7].asDouble(line), scaleX = args[off + 8].asDouble(line),
                scaleY = args[off + 9].asDouble(line), alpha = args[off + 10].asDouble(line), additive = args[off + 11].asBool(line)
            )
            FluxCanvasMethod.DRAW_CUSTOM_WALLPAPER -> canvas.drawCustomWallpaper(asRect(args[off], line))
        }
        return FluxValue.Null
    }

    fun getHostDouble(obj: Any, name: String, line: Int): Double = when (obj) {
        is DashPoint -> when (name) {
            "x" -> obj.x; "y" -> obj.y
            else -> unknownProp(name, line)
        }
        is DashRect -> when (name) {
            "x" -> obj.x; "y" -> obj.y
            "width" -> obj.width; "height" -> obj.height
            "minX" -> obj.minX; "minY" -> obj.minY
            "maxX" -> obj.maxX; "maxY" -> obj.maxY
            "midX" -> obj.midX; "midY" -> obj.midY
            else -> unknownProp(name, line)
        }
        is DashColor -> when (name) {
            "r" -> obj.r; "g" -> obj.g; "b" -> obj.b; "a" -> obj.a
            else -> unknownProp(name, line)
        }
        is DashScaleMetrics -> when (name) {
            "widthScale" -> obj.widthScale; "heightScale" -> obj.heightScale
            "geomScale" -> obj.geomScale; "fontScale" -> obj.fontScale
            else -> getHostProperty(obj, name, line).asDouble(line)
        }
        is DashScreenProfile -> when (name) {
            "width" -> obj.width; "height" -> obj.height; "physicalInches" -> obj.physicalInches
            "topInset" -> obj.topInset; "bottomInset" -> obj.bottomInset
            "leftInset" -> obj.leftInset; "rightInset" -> obj.rightInset
            else -> getHostProperty(obj, name, line).asDouble(line)
        }
        is DashThemeContext -> when (name) {
            "now" -> obj.now
            else -> getHostProperty(obj, name, line).asDouble(line)
        }
        is SlotPlacement -> when (name) {
            "alpha" -> obj.alpha; "scale" -> obj.scale
            else -> getHostProperty(obj, name, line).asDouble(line)
        }
        is ResponsiveStage -> when (name) {
            "navMixEase" -> obj.navMixEase; "navSlideOffsetX" -> obj.navSlideOffsetX
            else -> getHostProperty(obj, name, line).asDouble(line)
        }
        is ReactiveThemeState -> when (name) {
            "lastStamp" -> obj.lastStamp; "dt" -> obj.dt
            "navMix" -> obj.navMix; "powerMix" -> obj.powerMix; "bleMix" -> obj.bleMix
            "batteryMix" -> obj.batteryMix; "tireMix" -> obj.tireMix; "gearMix" -> obj.gearMix; "nitroMix" -> obj.nitroMix
            "wallpaperRideMix" -> obj.wallpaperRideMix; "wallpaperRideTarget" -> obj.wallpaperRideTarget
            "gearShiftElapsedSec" -> obj.gearShiftElapsedSec; "gearShiftProgress" -> obj.gearShiftProgress; "gearShiftPulse" -> obj.gearShiftPulse
            "speedFrac" -> obj.speedFrac; "loadOutFrac" -> obj.loadOutFrac; "loadRegenFrac" -> obj.loadRegenFrac; "loadHoldFrac" -> obj.loadHoldFrac
            "scaleKW" -> obj.scaleKW; "redlineGlow" -> obj.redlineGlow; "batFrac" -> obj.batFrac; "deltaSpeedFrac" -> obj.deltaSpeedFrac
            "headingSmooth" -> obj.headingSmooth; "gPeak" -> obj.gPeak; "gPeakStamp" -> obj.gPeakStamp; "ambientPhase" -> obj.ambientPhase
            "warpPhase" -> obj.warpPhase; "starPhase" -> obj.starPhase; "railPulsePhase" -> obj.railPulsePhase
            "lastHeading" -> obj.lastHeading; "rollOffset" -> obj.rollOffset; "warpSurge" -> obj.warpSurge
            "lastValidPowerWatts" -> obj.lastValidPowerWatts
            "powerDialWattsSmooth" -> obj.powerDialWattsSmooth; "powerDialGSmooth" -> obj.powerDialGSmooth
            "powerDialNeedleFrac" -> obj.powerDialNeedleFrac; "powerDialGearHoldSec" -> obj.powerDialGearHoldSec
            "rheoPeakHoldSec" -> obj.rheoPeakHoldSec; "rheoW1" -> obj.rheoW1; "rheoW2" -> obj.rheoW2; "rheoW3" -> obj.rheoW3
            "rheoSliderPos" -> obj.rheoSliderPos
            else -> getHostProperty(obj, name, line).asDouble(line)
        }
        is PowerReading -> when (name) {
            "outputScale" -> obj.outputScale; "regenScale" -> obj.regenScale
            "outputFrac" -> obj.outputFrac; "regenFrac" -> obj.regenFrac; "holdFrac" -> obj.holdFrac
            "flash" -> obj.flash
            else -> getHostProperty(obj, name, line).asDouble(line)
        }
        is TelemetrySnapshot -> when (name) {
            "speedKmh" -> obj.speedKmh; "maxSpeedKmh" -> obj.maxSpeedKmh; "avgSpeedKmh" -> obj.avgSpeedKmh
            "tripDistanceKm" -> obj.tripDistanceKm; "tripDurationSec" -> obj.tripDurationSec
            "altitudeMeters" -> obj.altitudeMeters; "headingDegrees" -> obj.headingDegrees
            "gpsAccuracyMeters" -> obj.gpsAccuracyMeters; "longitudinalG" -> obj.longitudinalG
            "peakPowerWatts" -> obj.peakPowerWatts; "peakRegenWatts" -> obj.peakRegenWatts
            "batteryLevel" -> obj.batteryLevel; "maxScaleKmh" -> obj.maxScaleKmh
            "leanAngleDeg" -> obj.leanAngleDeg; "maxLeftLeanDeg" -> obj.maxLeftLeanDeg; "maxRightLeanDeg" -> obj.maxRightLeanDeg
            "displayedTripDistanceKm" -> obj.displayedTripDistanceKm; "displayedTripDurationSec" -> obj.displayedTripDurationSec
            else -> getHostProperty(obj, name, line).asDouble(line)
        }
        is NitroOverlayFXState -> when (name) {
            "lastStamp" -> obj.lastStamp; "dt" -> obj.dt; "activeMix" -> obj.activeMix
            "strobeMix" -> obj.strobeMix; "edgeSteadyMix" -> obj.edgeSteadyMix
            "shuttleMix" -> obj.shuttleMix; "takeoverMix" -> obj.takeoverMix
            "entryElapsed" -> obj.entryElapsed; "effectTime" -> obj.effectTime
            "ignitionFlash" -> obj.ignitionFlash; "shuttlePhase" -> obj.shuttlePhase
            "strobePhase" -> obj.strobePhase; "smoothedIntensity" -> obj.smoothedIntensity
            else -> getHostProperty(obj, name, line).asDouble(line)
        }
        else -> getHostProperty(obj, name, line).asDouble(line)
    }

    fun getHostProperty(obj: Any, name: String, line: Int): FluxValue = when (obj) {
        is DashCanvas -> when (name) {
            "screen" -> FluxValue.HostVal(obj.screen)
            "hasCustomWallpaper" -> FluxValue.BoolVal(obj.hasCustomWallpaper)
            else -> unknownProp(name, line)
        }
        is DashColor -> when (name) {
            "r" -> FluxValue.DoubleVal(obj.r); "g" -> FluxValue.DoubleVal(obj.g)
            "b" -> FluxValue.DoubleVal(obj.b); "a" -> FluxValue.DoubleVal(obj.a)
            else -> unknownProp(name, line)
        }
        is DashPoint -> when (name) {
            "x" -> FluxValue.DoubleVal(obj.x); "y" -> FluxValue.DoubleVal(obj.y)
            else -> unknownProp(name, line)
        }
        is DashRect -> when (name) {
            "x" -> FluxValue.DoubleVal(obj.x); "y" -> FluxValue.DoubleVal(obj.y)
            "width" -> FluxValue.DoubleVal(obj.width); "height" -> FluxValue.DoubleVal(obj.height)
            "minX" -> FluxValue.DoubleVal(obj.minX); "minY" -> FluxValue.DoubleVal(obj.minY)
            "maxX" -> FluxValue.DoubleVal(obj.maxX); "maxY" -> FluxValue.DoubleVal(obj.maxY)
            "midX" -> FluxValue.DoubleVal(obj.midX); "midY" -> FluxValue.DoubleVal(obj.midY)
            else -> unknownProp(name, line)
        }
        is DashScreenProfile -> when (name) {
            "id" -> FluxValue.StringVal(obj.id)
            "displayName" -> FluxValue.StringVal(obj.displayName)
            "width" -> FluxValue.DoubleVal(obj.width); "height" -> FluxValue.DoubleVal(obj.height)
            "physicalInches" -> FluxValue.DoubleVal(obj.physicalInches)
            "topInset" -> FluxValue.DoubleVal(obj.topInset); "bottomInset" -> FluxValue.DoubleVal(obj.bottomInset)
            "leftInset" -> FluxValue.DoubleVal(obj.leftInset); "rightInset" -> FluxValue.DoubleVal(obj.rightInset)
            "floatingAnchor" -> FluxValue.HostEnumVal("KeepoutAnchor", keepoutCaseName(obj.floatingAnchor))
            "floatingKeepout" -> obj.floatingKeepout?.let { FluxValue.HostVal(it) } ?: FluxValue.Null
            "extraKeepouts" -> FluxValue.ArrayVal(FluxArrayBox(obj.extraKeepouts.mapTo(ArrayList()) { FluxValue.HostVal(it) }))
            else -> unknownProp(name, line)
        }
        is DashScaleMetrics -> when (name) {
            "widthScale" -> FluxValue.DoubleVal(obj.widthScale); "heightScale" -> FluxValue.DoubleVal(obj.heightScale)
            "geomScale" -> FluxValue.DoubleVal(obj.geomScale); "fontScale" -> FluxValue.DoubleVal(obj.fontScale)
            "isCompactScreen" -> FluxValue.BoolVal(obj.isCompactScreen); "isWideScreen" -> FluxValue.BoolVal(obj.isWideScreen)
            else -> unknownProp(name, line)
        }
        is DashReactiveSignals -> when (name) {
            "isNavActive" -> FluxValue.BoolVal(obj.isNavActive); "isSimpleNav" -> FluxValue.BoolVal(obj.isSimpleNav)
            "hasMapBackdrop" -> FluxValue.BoolVal(obj.hasMapBackdrop); "hasPower" -> FluxValue.BoolVal(obj.hasPower)
            "hasBLEMode" -> FluxValue.BoolVal(obj.hasBLEMode); "hasVehicleBattery" -> FluxValue.BoolVal(obj.hasVehicleBattery)
            "hasRange" -> FluxValue.BoolVal(obj.hasRange); "hasVoltage" -> FluxValue.BoolVal(obj.hasVoltage)
            "hasTirePressure" -> FluxValue.BoolVal(obj.hasTirePressure); "hasVehicleGear" -> FluxValue.BoolVal(obj.hasVehicleGear)
            "isNitroActive" -> FluxValue.BoolVal(obj.isNitroActive)
            else -> unknownProp(name, line)
        }
        is ReactiveThemeState -> when (name) {
            "activeThemeKey" -> FluxValue.StringVal(obj.activeThemeKey)
            "activeScreenId" -> FluxValue.StringVal(obj.activeScreenId)
            "lastStamp" -> FluxValue.DoubleVal(obj.lastStamp); "dt" -> FluxValue.DoubleVal(obj.dt)
            "didSnap" -> FluxValue.BoolVal(obj.didSnap)
            "navMix" -> FluxValue.DoubleVal(obj.navMix); "powerMix" -> FluxValue.DoubleVal(obj.powerMix)
            "bleMix" -> FluxValue.DoubleVal(obj.bleMix); "batteryMix" -> FluxValue.DoubleVal(obj.batteryMix)
            "tireMix" -> FluxValue.DoubleVal(obj.tireMix); "gearMix" -> FluxValue.DoubleVal(obj.gearMix)
            "nitroMix" -> FluxValue.DoubleVal(obj.nitroMix)
            "wallpaperRideMix" -> FluxValue.DoubleVal(obj.wallpaperRideMix)
            "wallpaperRideTarget" -> FluxValue.DoubleVal(obj.wallpaperRideTarget)
            "activeGearLabel" -> FluxValue.StringVal(obj.activeGearLabel)
            "activeGearRaw" -> FluxValue.IntVal(obj.activeGearRaw)
            "previousGearLabel" -> FluxValue.StringVal(obj.previousGearLabel)
            "gearShiftDirection" -> FluxValue.IntVal(obj.gearShiftDirection)
            "gearShiftElapsedSec" -> FluxValue.DoubleVal(obj.gearShiftElapsedSec)
            "gearShiftProgress" -> FluxValue.DoubleVal(obj.gearShiftProgress)
            "gearShiftPulse" -> FluxValue.DoubleVal(obj.gearShiftPulse)
            "speedFrac" -> FluxValue.DoubleVal(obj.speedFrac)
            "loadOutFrac" -> FluxValue.DoubleVal(obj.loadOutFrac)
            "loadRegenFrac" -> FluxValue.DoubleVal(obj.loadRegenFrac)
            "loadHoldFrac" -> FluxValue.DoubleVal(obj.loadHoldFrac)
            "scaleKW" -> FluxValue.DoubleVal(obj.scaleKW)
            "redlineGlow" -> FluxValue.DoubleVal(obj.redlineGlow)
            "batFrac" -> FluxValue.DoubleVal(obj.batFrac)
            "deltaSpeedFrac" -> FluxValue.DoubleVal(obj.deltaSpeedFrac)
            "headingSmooth" -> FluxValue.DoubleVal(obj.headingSmooth)
            "gPeak" -> FluxValue.DoubleVal(obj.gPeak); "gPeakStamp" -> FluxValue.DoubleVal(obj.gPeakStamp)
            "ambientPhase" -> FluxValue.DoubleVal(obj.ambientPhase)
            "warpPhase" -> FluxValue.DoubleVal(obj.warpPhase)
            "starPhase" -> FluxValue.DoubleVal(obj.starPhase)
            "railPulsePhase" -> FluxValue.DoubleVal(obj.railPulsePhase)
            "lastHeading" -> FluxValue.DoubleVal(obj.lastHeading)
            "rollOffset" -> FluxValue.DoubleVal(obj.rollOffset)
            "warpSurge" -> FluxValue.DoubleVal(obj.warpSurge)
            "lastValidPowerWatts" -> FluxValue.DoubleVal(obj.lastValidPowerWatts)
            "lastActiveNav" -> FluxValue.HostVal(obj.lastActiveNav)
            "lastValidTires" -> FluxValue.HostVal(obj.lastValidTires)
            "lastValidGear" -> FluxValue.HostVal(obj.lastValidGear)
            "powerDialWattsSmooth" -> FluxValue.DoubleVal(obj.powerDialWattsSmooth)
            "powerDialGSmooth" -> FluxValue.DoubleVal(obj.powerDialGSmooth)
            "powerDialNeedleFrac" -> FluxValue.DoubleVal(obj.powerDialNeedleFrac)
            "powerDialShiftReset" -> FluxValue.BoolVal(obj.powerDialShiftReset)
            "powerDialGearHoldSec" -> FluxValue.DoubleVal(obj.powerDialGearHoldSec)
            "powerDialRegenActive" -> FluxValue.BoolVal(obj.powerDialRegenActive)
            "virtualPowerGear" -> FluxValue.IntVal(obj.virtualPowerGear)
            "rheoActiveTier" -> FluxValue.IntVal(obj.rheoActiveTier)
            "rheoPeakHoldSec" -> FluxValue.DoubleVal(obj.rheoPeakHoldSec)
            "rheoW1" -> FluxValue.DoubleVal(obj.rheoW1); "rheoW2" -> FluxValue.DoubleVal(obj.rheoW2); "rheoW3" -> FluxValue.DoubleVal(obj.rheoW3)
            "rheoSliderPos" -> FluxValue.DoubleVal(obj.rheoSliderPos)
            else -> unknownProp(name, line)
        }
        is DashThemePalette -> when (name) {
            "isDark" -> FluxValue.BoolVal(obj.isDark); "bgPrimary" -> FluxValue.HostVal(obj.bgPrimary)
            "surfaceFill" -> FluxValue.HostVal(obj.surfaceFill); "surfaceStroke" -> FluxValue.HostVal(obj.surfaceStroke)
            "trackFill" -> FluxValue.HostVal(obj.trackFill); "textPrimary" -> FluxValue.HostVal(obj.textPrimary)
            "textSecondary" -> FluxValue.HostVal(obj.textSecondary); "textMuted" -> FluxValue.HostVal(obj.textMuted)
            "accentPrimary" -> FluxValue.HostVal(obj.accentPrimary); "accentSecondary" -> FluxValue.HostVal(obj.accentSecondary)
            "accentWarn" -> FluxValue.HostVal(obj.accentWarn); "accentDanger" -> FluxValue.HostVal(obj.accentDanger)
            "accentRegen" -> FluxValue.HostVal(obj.accentRegen)
            else -> unknownProp(name, line)
        }
        is DashThemeContext -> when (name) {
            "screen" -> FluxValue.HostVal(obj.screen); "metrics" -> FluxValue.HostVal(obj.metrics)
            "s" -> FluxValue.HostVal(obj.s); "signals" -> FluxValue.HostVal(obj.signals)
            "power" -> FluxValue.HostVal(obj.power); "battery" -> FluxValue.HostVal(obj.battery)
            "effectiveNav" -> FluxValue.HostVal(obj.effectiveNav)
            "effectiveTires" -> FluxValue.HostVal(obj.effectiveTires)
            "effectiveGear" -> FluxValue.HostVal(obj.effectiveGear)
            "fx" -> FluxValue.HostVal(obj.fx); "now" -> FluxValue.DoubleVal(obj.now)
            else -> unknownProp(name, line)
        }
        is SlotPlacement -> when (name) {
            "rect" -> FluxValue.HostVal(obj.rect); "alpha" -> FluxValue.DoubleVal(obj.alpha)
            "scale" -> FluxValue.DoubleVal(obj.scale); "isVisible" -> FluxValue.BoolVal(obj.isVisible)
            else -> unknownProp(name, line)
        }
        is ResponsiveStage -> when (name) {
            "workRect" -> FluxValue.HostVal(obj.workRect); "upperFreeRect" -> FluxValue.HostVal(obj.upperFreeRect)
            "navMixEase" -> FluxValue.DoubleVal(obj.navMixEase); "navDockedLeft" -> FluxValue.BoolVal(obj.navDockedLeft)
            "navSlideOffsetX" -> FluxValue.DoubleVal(obj.navSlideOffsetX)
            "navSlot" -> FluxValue.HostVal(obj.navSlot); "upperAltSlot" -> FluxValue.HostVal(obj.upperAltSlot)
            "upperHeroSlot" -> FluxValue.HostVal(obj.upperHeroSlot); "midLoadSlot" -> FluxValue.HostVal(obj.midLoadSlot)
            "lowerLeftSlot" -> FluxValue.HostVal(obj.lowerLeftSlot); "lowerRightSlot" -> FluxValue.HostVal(obj.lowerRightSlot)
            else -> unknownProp(name, line)
        }
        is PowerFXState -> when (name) {
            "holdWatts" -> FluxValue.DoubleVal(obj.holdWatts); "holdStamp" -> FluxValue.DoubleVal(obj.holdStamp)
            "lastStamp" -> FluxValue.DoubleVal(obj.lastStamp)
            "lastWatts" -> obj.lastWatts?.let { FluxValue.DoubleVal(it) } ?: FluxValue.Null
            "lastPeakWatts" -> FluxValue.DoubleVal(obj.lastPeakWatts)
            "lastPeakRegenWatts" -> FluxValue.DoubleVal(obj.lastPeakRegenWatts)
            "cached" -> obj.cached?.let { FluxValue.HostVal(it) } ?: FluxValue.Null
            else -> unknownProp(name, line)
        }
        is PowerReading -> when (name) {
            "watts" -> obj.watts?.let { FluxValue.DoubleVal(it) } ?: FluxValue.Null
            "outputScale" -> FluxValue.DoubleVal(obj.outputScale); "regenScale" -> FluxValue.DoubleVal(obj.regenScale)
            "outputFrac" -> FluxValue.DoubleVal(obj.outputFrac); "regenFrac" -> FluxValue.DoubleVal(obj.regenFrac)
            "holdFrac" -> FluxValue.DoubleVal(obj.holdFrac)
            "level" -> FluxValue.HostEnumVal("PowerLevel", obj.level.name.lowercase())
            "flash" -> FluxValue.DoubleVal(obj.flash)
            "isRegen" -> FluxValue.BoolVal(obj.isRegen); "isOutput" -> FluxValue.BoolVal(obj.isOutput)
            else -> unknownProp(name, line)
        }
        is PowerValueText -> when (name) {
            "value" -> FluxValue.StringVal(obj.value); "unit" -> FluxValue.StringVal(obj.unit)
            else -> unknownProp(name, line)
        }
        is ColorStop -> when (name) {
            "pos" -> FluxValue.DoubleVal(obj.pos); "r" -> FluxValue.DoubleVal(obj.r)
            "g" -> FluxValue.DoubleVal(obj.g); "b" -> FluxValue.DoubleVal(obj.b)
            else -> unknownProp(name, line)
        }
        is ResolvedMetricSlot -> when (name) {
            "kind" -> FluxValue.HostEnumVal("MetricKind", metricKindCaseName(obj.kind))
            "label" -> FluxValue.StringVal(obj.label); "value" -> FluxValue.StringVal(obj.value)
            "unit" -> FluxValue.StringVal(obj.unit); "color" -> FluxValue.HostVal(obj.color)
            "isPlaceholder" -> FluxValue.BoolVal(obj.isPlaceholder)
            else -> unknownProp(name, line)
        }
        is SourceIndicatorInfo -> when (name) {
            "color" -> FluxValue.HostVal(obj.color); "label" -> FluxValue.StringVal(obj.label)
            else -> unknownProp(name, line)
        }
        is BatteryPresentation -> when (name) {
            "hasData" -> FluxValue.BoolVal(obj.hasData)
            "percent" -> obj.percent?.let { FluxValue.IntVal(it) } ?: FluxValue.Null
            "voltageVolts" -> obj.voltageVolts?.let { FluxValue.DoubleVal(it) } ?: FluxValue.Null
            "isEstimated" -> FluxValue.BoolVal(obj.isEstimated)
            "tag" -> FluxValue.StringVal(obj.tag); "percentText" -> FluxValue.StringVal(obj.percentText)
            "voltageText" -> obj.voltageText?.let { FluxValue.StringVal(it) } ?: FluxValue.Null
            "compactLabel" -> FluxValue.StringVal(obj.compactLabel)
            else -> unknownProp(name, line)
        }
        is TelemetrySnapshot -> when (name) {
            "speedKmh" -> FluxValue.DoubleVal(obj.speedKmh)
            "maxSpeedKmh" -> FluxValue.DoubleVal(obj.maxSpeedKmh)
            "avgSpeedKmh" -> FluxValue.DoubleVal(obj.avgSpeedKmh)
            "tripDistanceKm" -> FluxValue.DoubleVal(obj.tripDistanceKm)
            "tripDurationSec" -> FluxValue.DoubleVal(obj.tripDurationSec)
            "altitudeMeters" -> FluxValue.DoubleVal(obj.altitudeMeters)
            "headingDegrees" -> FluxValue.DoubleVal(obj.headingDegrees)
            "gpsAccuracyMeters" -> FluxValue.DoubleVal(obj.gpsAccuracyMeters)
            "hasGPSFix" -> FluxValue.BoolVal(obj.hasGPSFix)
            "longitudinalG" -> FluxValue.DoubleVal(obj.longitudinalG)
            "telemetrySource" -> FluxValue.HostEnumVal("TelemetrySource", telemetrySourceCaseName(obj.telemetrySource))
            "vehiclePowerWatts" -> obj.vehiclePowerWatts?.let { FluxValue.DoubleVal(it) } ?: FluxValue.Null
            "peakPowerWatts" -> FluxValue.DoubleVal(obj.peakPowerWatts)
            "peakRegenWatts" -> FluxValue.DoubleVal(obj.peakRegenWatts)
            "vehicleBatteryPercent" -> obj.vehicleBatteryPercent?.let { FluxValue.IntVal(it) } ?: FluxValue.Null
            "vehicleBatteryVoltage" -> obj.vehicleBatteryVoltage?.let { FluxValue.DoubleVal(it) } ?: FluxValue.Null
            "batterySourceKind" -> FluxValue.HostEnumVal("BatterySourceKind", batterySourceCaseName(obj.batterySourceKind))
            "batteryNominalVoltage" -> obj.batteryNominalVoltage?.let { FluxValue.IntVal(it) } ?: FluxValue.Null
            "batteryIsEstimated" -> FluxValue.BoolVal(obj.batteryIsEstimated)
            "vehicleRangeKm" -> obj.vehicleRangeKm?.let { FluxValue.DoubleVal(it) } ?: FluxValue.Null
            "vehicleMainPowerOn" -> obj.vehicleMainPowerOn?.let { FluxValue.BoolVal(it) } ?: FluxValue.Null
            "bleConnected" -> FluxValue.BoolVal(obj.bleConnected)
            "batteryLevel" -> FluxValue.DoubleVal(obj.batteryLevel)
            "isCharging" -> FluxValue.BoolVal(obj.isCharging)
            "speedHistory" -> FluxValue.ArrayVal(FluxArrayBox(obj.speedHistory.mapTo(ArrayList()) { FluxValue.DoubleVal(it) }))
            "isSimulated" -> FluxValue.BoolVal(obj.isSimulated)
            "dashboardConnected" -> FluxValue.BoolVal(obj.dashboardConnected)
            "maxScaleKmh" -> FluxValue.DoubleVal(obj.maxScaleKmh)
            "leanAngleDeg" -> FluxValue.DoubleVal(obj.leanAngleDeg)
            "maxLeftLeanDeg" -> FluxValue.DoubleVal(obj.maxLeftLeanDeg)
            "maxRightLeanDeg" -> FluxValue.DoubleVal(obj.maxRightLeanDeg)
            "navigation" -> obj.navigation?.let { FluxValue.HostVal(it) } ?: FluxValue.Null
            "tirePressure" -> FluxValue.HostVal(obj.tirePressure)
            "vehicleTripDistanceKm" -> obj.vehicleTripDistanceKm?.let { FluxValue.DoubleVal(it) } ?: FluxValue.Null
            "vehicleRunningTimeSec" -> obj.vehicleRunningTimeSec?.let { FluxValue.DoubleVal(it) } ?: FluxValue.Null
            "weather" -> FluxValue.HostVal(obj.weather)
            "nitro" -> FluxValue.HostVal(obj.nitro)
            "vehicleGear" -> FluxValue.HostVal(obj.vehicleGear)
            "wallpaper" -> FluxValue.HostVal(obj.wallpaper)
            "displayedTripDistanceKm" -> FluxValue.DoubleVal(obj.displayedTripDistanceKm)
            "usesVehicleTripDistance" -> FluxValue.BoolVal(obj.usesVehicleTripDistance)
            "displayedTripDurationSec" -> FluxValue.DoubleVal(obj.displayedTripDurationSec)
            "usesVehicleRunningTime" -> FluxValue.BoolVal(obj.usesVehicleRunningTime)
            "rideDurationLabel" -> FluxValue.StringVal(obj.rideDurationLabel)
            "compassLabel" -> FluxValue.StringVal(obj.compassLabel)
            "formattedDuration" -> FluxValue.StringVal(obj.formattedDuration)
            else -> unknownProp(name, line)
        }
        is NavigationHUDState -> when (name) {
            "status" -> FluxValue.HostEnumVal("NavigationStatus", obj.status.name.lowercase())
            "travelMode" -> FluxValue.HostEnumVal("NavigationTravelMode", obj.travelMode.name.lowercase())
            "destinationName" -> FluxValue.StringVal(obj.destinationName)
            "maneuver" -> FluxValue.HostEnumVal("NavigationManeuver", maneuverCaseName(obj.maneuver))
            "nextTurnDistanceMeters" -> FluxValue.DoubleVal(obj.nextTurnDistanceMeters)
            "nextRoadName" -> FluxValue.StringVal(obj.nextRoadName)
            "instructionText" -> FluxValue.StringVal(obj.instructionText)
            "remainingDistanceMeters" -> FluxValue.DoubleVal(obj.remainingDistanceMeters)
            "remainingDurationSeconds" -> FluxValue.DoubleVal(obj.remainingDurationSeconds)
            "routeProgress" -> FluxValue.DoubleVal(obj.routeProgress)
            "offRouteMeters" -> FluxValue.DoubleVal(obj.offRouteMeters)
            "hasMapBackdrop" -> FluxValue.BoolVal(obj.hasMapBackdrop)
            "mapBackdropOffsetX" -> FluxValue.DoubleVal(obj.mapBackdropOffsetX)
            "mapBackdropOffsetY" -> FluxValue.DoubleVal(obj.mapBackdropOffsetY)
            "mapBackdropScale" -> FluxValue.DoubleVal(obj.mapBackdropScale)
            "mapBackdropTilePx" -> FluxValue.DoubleVal(obj.mapBackdropTilePx)
            "mapBackdropToken" -> FluxValue.IntVal(obj.mapBackdropToken)
            "mapHeadingDeg" -> FluxValue.DoubleVal(obj.mapHeadingDeg)
            "riderHeadingDeg" -> FluxValue.DoubleVal(obj.riderHeadingDeg)
            "isNorthUp" -> FluxValue.BoolVal(obj.isNorthUp)
            "mapScaleMetersPerPx" -> FluxValue.DoubleVal(obj.mapScaleMetersPerPx)
            "upcomingPoints" -> FluxValue.ArrayVal(FluxArrayBox(obj.upcomingPoints.mapTo(ArrayList()) { FluxValue.HostVal(it) }))
            "passedPoints" -> FluxValue.ArrayVal(FluxArrayBox(obj.passedPoints.mapTo(ArrayList()) { FluxValue.HostVal(it) }))
            "hasNextTurnPoint" -> FluxValue.BoolVal(obj.hasNextTurnPoint)
            "nextTurnX" -> FluxValue.DoubleVal(obj.nextTurnX); "nextTurnY" -> FluxValue.DoubleVal(obj.nextTurnY)
            "hasDestPoint" -> FluxValue.BoolVal(obj.hasDestPoint)
            "destX" -> FluxValue.DoubleVal(obj.destX); "destY" -> FluxValue.DoubleVal(obj.destY)
            "isDemoRoute" -> FluxValue.BoolVal(obj.isDemoRoute); "simpleMode" -> FluxValue.BoolVal(obj.simpleMode)
            else -> unknownProp(name, line)
        }
        is NavigationMapPoint -> when (name) {
            "x" -> FluxValue.DoubleVal(obj.x); "y" -> FluxValue.DoubleVal(obj.y)
            else -> unknownProp(name, line)
        }
        is TirePressureReading -> when (name) {
            "frontPressureBar" -> obj.frontPressureBar?.let { FluxValue.DoubleVal(it) } ?: FluxValue.Null
            "frontTemperatureC" -> obj.frontTemperatureC?.let { FluxValue.DoubleVal(it) } ?: FluxValue.Null
            "rearPressureBar" -> obj.rearPressureBar?.let { FluxValue.DoubleVal(it) } ?: FluxValue.Null
            "rearTemperatureC" -> obj.rearTemperatureC?.let { FluxValue.DoubleVal(it) } ?: FluxValue.Null
            "isSamplePreview" -> FluxValue.BoolVal(obj.isSamplePreview)
            "hasSamples" -> FluxValue.BoolVal(obj.hasSamples)
            else -> unknownProp(name, line)
        }
        is VehicleGearReading -> when (name) {
            "rawValue" -> obj.rawValue?.let { FluxValue.IntVal(it) } ?: FluxValue.Null
            "label" -> FluxValue.StringVal(obj.label)
            "source" -> FluxValue.HostEnumVal("VehicleGearSource", gearSourceCaseName(obj.source))
            "isSamplePreview" -> FluxValue.BoolVal(obj.isSamplePreview)
            "hasData" -> FluxValue.BoolVal(obj.hasData)
            else -> unknownProp(name, line)
        }
        is NitroReading -> when (name) {
            "isEnabled" -> FluxValue.BoolVal(obj.isEnabled); "hasTank" -> FluxValue.BoolVal(obj.hasTank)
            "isOpen" -> FluxValue.BoolVal(obj.isOpen); "isActive" -> FluxValue.BoolVal(obj.isActive)
            "levelPercent" -> FluxValue.DoubleVal(obj.levelPercent); "intensity" -> FluxValue.DoubleVal(obj.intensity)
            "isFactorySource" -> FluxValue.BoolVal(obj.isFactorySource)
            "colorId" -> FluxValue.StringVal(obj.colorId); "strobeDelaySec" -> FluxValue.DoubleVal(obj.strobeDelaySec)
            else -> unknownProp(name, line)
        }
        is WeatherReading -> when (name) {
            "conditionText" -> FluxValue.StringVal(obj.conditionText)
            "temperatureC" -> obj.temperatureC?.let { FluxValue.DoubleVal(it) } ?: FluxValue.Null
            "rainAlert" -> FluxValue.IntVal(obj.rainAlert)
            "alertText" -> FluxValue.StringVal(obj.alertText)
            "alertSinceSec" -> FluxValue.DoubleVal(obj.alertSinceSec)
            "hasData" -> FluxValue.BoolVal(obj.hasData)
            else -> unknownProp(name, line)
        }
        is WallpaperPresentation -> when (name) {
            "hasWallpaper" -> FluxValue.BoolVal(obj.hasWallpaper)
            "dimStrength" -> FluxValue.DoubleVal(obj.dimStrength)
            "dynamicRidingVeil" -> FluxValue.BoolVal(obj.dynamicRidingVeil)
            "imageLuminance" -> FluxValue.DoubleVal(obj.imageLuminance)
            "revision" -> FluxValue.IntVal(obj.revision)
            else -> unknownProp(name, line)
        }
        is NitroOverlayFXState -> when (name) {
            "lastStamp" -> FluxValue.DoubleVal(obj.lastStamp); "dt" -> FluxValue.DoubleVal(obj.dt)
            "didSnap" -> FluxValue.BoolVal(obj.didSnap)
            "activeMix" -> FluxValue.DoubleVal(obj.activeMix); "strobeMix" -> FluxValue.DoubleVal(obj.strobeMix)
            "edgeSteadyMix" -> FluxValue.DoubleVal(obj.edgeSteadyMix)
            "shuttleMix" -> FluxValue.DoubleVal(obj.shuttleMix); "takeoverMix" -> FluxValue.DoubleVal(obj.takeoverMix)
            "entryElapsed" -> FluxValue.DoubleVal(obj.entryElapsed); "effectTime" -> FluxValue.DoubleVal(obj.effectTime)
            "ignitionFlash" -> FluxValue.DoubleVal(obj.ignitionFlash)
            "shuttlePhase" -> FluxValue.DoubleVal(obj.shuttlePhase); "strobePhase" -> FluxValue.DoubleVal(obj.strobePhase)
            "smoothedIntensity" -> FluxValue.DoubleVal(obj.smoothedIntensity)
            "wasActive" -> FluxValue.BoolVal(obj.wasActive); "lastThemeKey" -> FluxValue.StringVal(obj.lastThemeKey)
            else -> unknownProp(name, line)
        }
        is NitroColorScheme -> when (name) {
            "isPrism" -> FluxValue.BoolVal(obj.isPrism)
            "voidR" -> FluxValue.DoubleVal(obj.voidR); "voidG" -> FluxValue.DoubleVal(obj.voidG); "voidB" -> FluxValue.DoubleVal(obj.voidB)
            "nebulaInner" -> FluxValue.HostVal(obj.nebulaInner)
            "strobeDeepDark" -> FluxValue.HostVal(obj.strobeDeepDark); "strobeDeepLight" -> FluxValue.HostVal(obj.strobeDeepLight)
            "strobeBloomDark" -> FluxValue.HostVal(obj.strobeBloomDark); "strobeBloomLight" -> FluxValue.HostVal(obj.strobeBloomLight)
            "strobeAuraDark" -> FluxValue.HostVal(obj.strobeAuraDark); "strobeAuraLight" -> FluxValue.HostVal(obj.strobeAuraLight)
            "strobeCoreDark" -> FluxValue.HostVal(obj.strobeCoreDark); "strobeCoreLight" -> FluxValue.HostVal(obj.strobeCoreLight)
            "streakDeepDark" -> FluxValue.HostVal(obj.streakDeepDark); "streakDeepLight" -> FluxValue.HostVal(obj.streakDeepLight)
            "streakSecDark" -> FluxValue.HostVal(obj.streakSecDark); "streakSecLight" -> FluxValue.HostVal(obj.streakSecLight)
            "streakPriDark" -> FluxValue.HostVal(obj.streakPriDark); "streakPriLight" -> FluxValue.HostVal(obj.streakPriLight)
            "streakCoreDark" -> FluxValue.HostVal(obj.streakCoreDark); "streakCoreLight" -> FluxValue.HostVal(obj.streakCoreLight)
            "speedGlow" -> FluxValue.HostVal(obj.speedGlow)
            "powerText" -> FluxValue.HostVal(obj.powerText); "powerGlow" -> FluxValue.HostVal(obj.powerGlow)
            "regenText" -> FluxValue.HostVal(obj.regenText); "regenGlow" -> FluxValue.HostVal(obj.regenGlow)
            "gaugeStartDark" -> FluxValue.HostVal(obj.gaugeStartDark); "gaugeStartLight" -> FluxValue.HostVal(obj.gaugeStartLight)
            "gaugeEndDark" -> FluxValue.HostVal(obj.gaugeEndDark); "gaugeEndLight" -> FluxValue.HostVal(obj.gaugeEndLight)
            "gaugeAccumDark" -> FluxValue.HostVal(obj.gaugeAccumDark); "gaugeAccumLight" -> FluxValue.HostVal(obj.gaugeAccumLight)
            else -> unknownProp(name, line)
        }
        is NitroEffectContext -> when (name) {
            "screen" -> FluxValue.HostVal(obj.screen); "metrics" -> FluxValue.HostVal(obj.metrics)
            "fx" -> FluxValue.HostVal(obj.fx); "powerFX" -> FluxValue.HostVal(obj.powerFX)
            "reactiveFX" -> FluxValue.HostVal(obj.reactiveFX); "s" -> FluxValue.HostVal(obj.s)
            "isLightTheme" -> FluxValue.BoolVal(obj.isLightTheme); "scheme" -> FluxValue.HostVal(obj.scheme)
            "now" -> FluxValue.DoubleVal(obj.now)
            else -> unknownProp(name, line)
        }
        else -> unknownProp(name, line)
    }

    fun setHostProperty(obj: Any, name: String, value: FluxValue, line: Int) {
        when (obj) {
            is ReactiveThemeState -> when (name) {
                // Smooth component presence channels
                "navMix" -> { obj.navMix = value.asDouble(line); return }
                "powerMix" -> { obj.powerMix = value.asDouble(line); return }
                "bleMix" -> { obj.bleMix = value.asDouble(line); return }
                "batteryMix" -> { obj.batteryMix = value.asDouble(line); return }
                "tireMix" -> { obj.tireMix = value.asDouble(line); return }
                "gearMix" -> { obj.gearMix = value.asDouble(line); return }
                "nitroMix" -> { obj.nitroMix = value.asDouble(line); return }
                // Custom wallpaper veil channels
                "wallpaperRideMix" -> { obj.wallpaperRideMix = value.asDouble(line); return }
                "wallpaperRideTarget" -> { obj.wallpaperRideTarget = value.asDouble(line); return }
                // Gear-shift animation outputs (activeGearLabel / activeGearRaw stay read-only to preserve shift detection)
                "gearShiftDirection" -> { obj.gearShiftDirection = value.asInt(line); return }
                "gearShiftElapsedSec" -> { obj.gearShiftElapsedSec = value.asDouble(line); return }
                "gearShiftProgress" -> { obj.gearShiftProgress = value.asDouble(line); return }
                "gearShiftPulse" -> { obj.gearShiftPulse = value.asDouble(line); return }
                // Normalized continuous telemetry & shuttle channels
                "speedFrac" -> { obj.speedFrac = value.asDouble(line); return }
                "loadOutFrac" -> { obj.loadOutFrac = value.asDouble(line); return }
                "loadRegenFrac" -> { obj.loadRegenFrac = value.asDouble(line); return }
                "loadHoldFrac" -> { obj.loadHoldFrac = value.asDouble(line); return }
                "scaleKW" -> { obj.scaleKW = value.asDouble(line); return }
                "redlineGlow" -> { obj.redlineGlow = value.asDouble(line); return }
                "batFrac" -> { obj.batFrac = value.asDouble(line); return }
                "deltaSpeedFrac" -> { obj.deltaSpeedFrac = value.asDouble(line); return }
                "headingSmooth" -> { obj.headingSmooth = value.asDouble(line); return }
                "gPeak" -> { obj.gPeak = value.asDouble(line); return }
                "gPeakStamp" -> { obj.gPeakStamp = value.asDouble(line); return }
                "ambientPhase" -> { obj.ambientPhase = value.asDouble(line); return }
                "warpPhase" -> { obj.warpPhase = value.asDouble(line); return }
                "starPhase" -> { obj.starPhase = value.asDouble(line); return }
                "railPulsePhase" -> { obj.railPulsePhase = value.asDouble(line); return }
                "lastHeading" -> { obj.lastHeading = value.asDouble(line); return }
                "rollOffset" -> { obj.rollOffset = value.asDouble(line); return }
                "warpSurge" -> { obj.warpSurge = value.asDouble(line); return }
                "lastValidPowerWatts" -> { obj.lastValidPowerWatts = value.asDouble(line); return }
                // Power dial & virtual-gear tachometer kinematics
                "powerDialWattsSmooth" -> { obj.powerDialWattsSmooth = value.asDouble(line); return }
                "powerDialGSmooth" -> { obj.powerDialGSmooth = value.asDouble(line); return }
                "powerDialNeedleFrac" -> { obj.powerDialNeedleFrac = value.asDouble(line); return }
                "powerDialShiftReset" -> { obj.powerDialShiftReset = value.asBool(line); return }
                "powerDialGearHoldSec" -> { obj.powerDialGearHoldSec = value.asDouble(line); return }
                "powerDialRegenActive" -> { obj.powerDialRegenActive = value.asBool(line); return }
                "virtualPowerGear" -> { obj.virtualPowerGear = value.asInt(line); return }
                // 3-tier sliding rheostat channels
                "rheoActiveTier" -> { obj.rheoActiveTier = value.asInt(line); return }
                "rheoPeakHoldSec" -> { obj.rheoPeakHoldSec = value.asDouble(line); return }
                "rheoW1" -> { obj.rheoW1 = value.asDouble(line); return }
                "rheoW2" -> { obj.rheoW2 = value.asDouble(line); return }
                "rheoW3" -> { obj.rheoW3 = value.asDouble(line); return }
                "rheoSliderPos" -> { obj.rheoSliderPos = value.asDouble(line); return }
            }
            is NitroOverlayFXState -> when (name) {
                // Visual phase/mix channels for custom nitroEntry effects; activeMix/wasActive/clock stay read-only
                "strobeMix" -> { obj.strobeMix = value.asDouble(line); return }
                "edgeSteadyMix" -> { obj.edgeSteadyMix = value.asDouble(line); return }
                "shuttleMix" -> { obj.shuttleMix = value.asDouble(line); return }
                "takeoverMix" -> { obj.takeoverMix = value.asDouble(line); return }
                "entryElapsed" -> { obj.entryElapsed = value.asDouble(line); return }
                "effectTime" -> { obj.effectTime = value.asDouble(line); return }
                "ignitionFlash" -> { obj.ignitionFlash = value.asDouble(line); return }
                "shuttlePhase" -> { obj.shuttlePhase = value.asDouble(line); return }
                "strobePhase" -> { obj.strobePhase = value.asDouble(line); return }
                "smoothedIntensity" -> { obj.smoothedIntensity = value.asDouble(line); return }
            }
            is PowerFXState -> when (name) {
                // Peak/hold power channels; lastStamp/lastWatts/cached stay read-only to preserve frame cache integrity
                "holdWatts" -> { obj.holdWatts = value.asDouble(line); return }
                "holdStamp" -> { obj.holdStamp = value.asDouble(line); return }
                "lastPeakWatts" -> { obj.lastPeakWatts = value.asDouble(line); return }
                "lastPeakRegenWatts" -> { obj.lastPeakRegenWatts = value.asDouble(line); return }
            }
        }
        throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：不支持修改宿主属性 .$name")
    }

    private fun unknownProp(name: String, line: Int): Nothing =
        throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：宿主对象不包含属性 .$name")

    private inline fun <reified T> unwrap(v: FluxValue, label: String, line: Int): T =
        ((v as? FluxValue.HostVal)?.obj as? T)
            ?: throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：期望 $label 参数")

    internal fun asCanvas(v: FluxValue, line: Int): DashCanvas = unwrap(v, "DashCanvas", line)
    internal fun asPath(v: FluxValue, line: Int): DashPath = unwrap(v, "DashPath", line)
    internal fun asColor(v: FluxValue, line: Int): DashColor = unwrap(v, "DashColor", line)
    internal fun asPoint(v: FluxValue, line: Int): DashPoint = unwrap(v, "DashPoint", line)
    internal fun asRect(v: FluxValue, line: Int): DashRect = unwrap(v, "DashRect", line)
    internal fun asScreen(v: FluxValue, line: Int): DashScreenProfile = unwrap(v, "DashScreenProfile", line)
    internal fun asMetrics(v: FluxValue, line: Int): DashScaleMetrics = unwrap(v, "DashScaleMetrics", line)
    internal fun asReactiveState(v: FluxValue, line: Int): ReactiveThemeState = unwrap(v, "ReactiveThemeState", line)
    internal fun asPowerFX(v: FluxValue, line: Int): PowerFXState = unwrap(v, "PowerFXState", line)
    internal fun asPowerReading(v: FluxValue, line: Int): PowerReading = unwrap(v, "PowerReading", line)
    internal fun asPalette(v: FluxValue, line: Int): DashThemePalette = unwrap(v, "DashThemePalette", line)
    internal fun asThemeCtx(v: FluxValue, line: Int): DashThemeContext = unwrap(v, "DashThemeContext", line)
    internal fun asSlot(v: FluxValue, line: Int): SlotPlacement = unwrap(v, "SlotPlacement", line)
    internal fun asBattery(v: FluxValue, line: Int): BatteryPresentation = unwrap(v, "BatteryPresentation", line)
    internal fun asTelemetry(v: FluxValue, line: Int): TelemetrySnapshot = unwrap(v, "TelemetrySnapshot", line)
    internal fun asNavHUD(v: FluxValue, line: Int): NavigationHUDState = unwrap(v, "NavigationHUDState", line)
    internal fun asNitroFX(v: FluxValue, line: Int): NitroOverlayFXState = unwrap(v, "NitroOverlayFXState", line)
    internal fun asNitroCtx(v: FluxValue, line: Int): NitroEffectContext = unwrap(v, "NitroEffectContext", line)

    internal fun asDoubleList(v: FluxValue, line: Int): List<Double> {
        val box = (v as? FluxValue.ArrayVal)?.box
            ?: throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：期望 [Double]")
        val elems = box.elements
        val out = ArrayList<Double>(elems.size)
        for (i in 0 until elems.size) out.add(elems[i].asDouble(line))
        return out
    }

    internal fun asColorList(v: FluxValue, line: Int): List<DashColor> {
        val box = (v as? FluxValue.ArrayVal)?.box
            ?: throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：期望 [DashColor]")
        val elems = box.elements
        val out = ArrayList<DashColor>(elems.size)
        for (i in 0 until elems.size) out.add(asColor(elems[i], line))
        return out
    }

    internal fun asFontWeight(v: FluxValue, line: Int): DashFontWeight = when ((v as? FluxValue.HostEnumVal)?.caseName) {
        "medium" -> DashFontWeight.MEDIUM; "semibold" -> DashFontWeight.SEMIBOLD
        "bold" -> DashFontWeight.BOLD; "heavy" -> DashFontWeight.HEAVY
        else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：期望 DashFontWeight")
    }
    internal fun asFontDesign(v: FluxValue, line: Int): DashFontDesign = when ((v as? FluxValue.HostEnumVal)?.caseName) {
        "standard" -> DashFontDesign.STANDARD; "mecha" -> DashFontDesign.MECHA; "serifOS" -> DashFontDesign.SERIF_OS
        else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：期望 DashFontDesign")
    }
    internal fun asTextAlign(v: FluxValue, line: Int): DashTextAlign = when ((v as? FluxValue.HostEnumVal)?.caseName) {
        "left" -> DashTextAlign.LEFT; "center" -> DashTextAlign.CENTER; "right" -> DashTextAlign.RIGHT
        else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：期望 DashTextAlign")
    }
    internal fun asLineCap(v: FluxValue, line: Int): DashLineCap = when ((v as? FluxValue.HostEnumVal)?.caseName) {
        "butt" -> DashLineCap.BUTT; "round" -> DashLineCap.ROUND; "square" -> DashLineCap.SQUARE
        else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：期望 DashLineCap")
    }
    internal fun asLineJoin(v: FluxValue, line: Int): DashLineJoin = when ((v as? FluxValue.HostEnumVal)?.caseName) {
        "miter" -> DashLineJoin.MITER; "round" -> DashLineJoin.ROUND; "bevel" -> DashLineJoin.BEVEL
        else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：期望 DashLineJoin")
    }
    private fun asUpperPolicy(v: FluxValue, line: Int): UpperLayoutPolicy = when ((v as? FluxValue.HostEnumVal)?.caseName) {
        "expandHeroWhenNoNav" -> UpperLayoutPolicy.EXPAND_HERO_WHEN_NO_NAV
        "swapUpperLeftWidget" -> UpperLayoutPolicy.SWAP_UPPER_LEFT_WIDGET
        else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：期望 UpperLayoutPolicy")
    }
    private fun asNavFrameStyle(v: FluxValue, line: Int): NavFrameStyle = when ((v as? FluxValue.HostEnumVal)?.caseName) {
        "seamlessVignette" -> NavFrameStyle.SEAMLESS_VIGNETTE
        "sportBezel" -> NavFrameStyle.SPORT_BEZEL
        else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：期望 NavFrameStyle")
    }
    private fun asMetricKind(v: FluxValue, line: Int): MetricKind = when ((v as? FluxValue.HostEnumVal)?.caseName) {
        "tripDistance" -> MetricKind.TRIP_DISTANCE; "maxSpeed" -> MetricKind.MAX_SPEED
        "avgSpeed" -> MetricKind.AVG_SPEED; "vehicleBattery" -> MetricKind.VEHICLE_BATTERY
        "batteryVoltage" -> MetricKind.BATTERY_VOLTAGE; "vehicleRange" -> MetricKind.VEHICLE_RANGE
        "peakPower" -> MetricKind.PEAK_POWER; "clock" -> MetricKind.CLOCK
        "sourceStatus" -> MetricKind.SOURCE_STATUS; "compassHeading" -> MetricKind.COMPASS_HEADING
        "phoneBattery" -> MetricKind.PHONE_BATTERY
        else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：期望 MetricKind")
    }
    private fun asManeuver(v: FluxValue, line: Int): NavigationManeuver = when ((v as? FluxValue.HostEnumVal)?.caseName) {
        "straight" -> NavigationManeuver.STRAIGHT; "left" -> NavigationManeuver.LEFT
        "right" -> NavigationManeuver.RIGHT; "slightLeft" -> NavigationManeuver.SLIGHT_LEFT
        "slightRight" -> NavigationManeuver.SLIGHT_RIGHT; "sharpLeft" -> NavigationManeuver.SHARP_LEFT
        "sharpRight" -> NavigationManeuver.SHARP_RIGHT; "uTurn" -> NavigationManeuver.U_TURN
        "roundabout" -> NavigationManeuver.ROUNDABOUT; "arrive" -> NavigationManeuver.ARRIVE
        "unknown" -> NavigationManeuver.UNKNOWN
        else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：期望 NavigationManeuver")
    }

    private fun keepoutCaseName(k: KeepoutAnchor): String = when (k) {
        KeepoutAnchor.NONE -> "none"; KeepoutAnchor.TOP_RIGHT -> "topRight"
        KeepoutAnchor.TOP_LEFT -> "topLeft"; KeepoutAnchor.BOTTOM_RIGHT -> "bottomRight"
        KeepoutAnchor.BOTTOM_LEFT -> "bottomLeft"
    }
    private fun metricKindCaseName(k: MetricKind): String = when (k) {
        MetricKind.TRIP_DISTANCE -> "tripDistance"; MetricKind.MAX_SPEED -> "maxSpeed"
        MetricKind.AVG_SPEED -> "avgSpeed"; MetricKind.VEHICLE_BATTERY -> "vehicleBattery"
        MetricKind.BATTERY_VOLTAGE -> "batteryVoltage"; MetricKind.VEHICLE_RANGE -> "vehicleRange"
        MetricKind.PEAK_POWER -> "peakPower"; MetricKind.CLOCK -> "clock"
        MetricKind.SOURCE_STATUS -> "sourceStatus"; MetricKind.COMPASS_HEADING -> "compassHeading"
        MetricKind.PHONE_BATTERY -> "phoneBattery"
    }
    private fun telemetrySourceCaseName(s: TelemetrySource): String = when (s) {
        TelemetrySource.DEMO -> "demo"; TelemetrySource.GPS_IMU -> "gpsIMU"
        TelemetrySource.VEHICLE_BLE -> "vehicleBLE"; TelemetrySource.EXTERNAL_CONTROLLER -> "externalController"
    }
    private fun batterySourceCaseName(s: BatterySourceKind): String = when (s) {
        BatterySourceKind.NONE -> "none"; BatterySourceKind.DEMO -> "demo"
        BatterySourceKind.VEHICLE_BLE -> "vehicleBLE"; BatterySourceKind.SMART_BMS -> "smartBMS"
        BatterySourceKind.XIAOHA_BLE -> "xiaohaBLE"; BatterySourceKind.VOLTAGE_ESTIMATED -> "voltageEstimated"
    }
    private fun gearSourceCaseName(s: VehicleGearSource): String = when (s) {
        VehicleGearSource.NONE -> "none"; VehicleGearSource.NINEBOT_BLE -> "ninebotBLE"
        VehicleGearSource.EXTERNAL_CONTROLLER -> "externalController"; VehicleGearSource.DEMO -> "demo"
    }
    private fun maneuverCaseName(m: NavigationManeuver): String = when (m) {
        NavigationManeuver.STRAIGHT -> "straight"; NavigationManeuver.LEFT -> "left"
        NavigationManeuver.RIGHT -> "right"; NavigationManeuver.SLIGHT_LEFT -> "slightLeft"
        NavigationManeuver.SLIGHT_RIGHT -> "slightRight"; NavigationManeuver.SHARP_LEFT -> "sharpLeft"
        NavigationManeuver.SHARP_RIGHT -> "sharpRight"; NavigationManeuver.U_TURN -> "uTurn"
        NavigationManeuver.ROUNDABOUT -> "roundabout"; NavigationManeuver.ARRIVE -> "arrive"
        NavigationManeuver.UNKNOWN -> "unknown"
    }
}
