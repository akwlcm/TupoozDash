// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.renderer.hottheme

class FluxVMException(
    val kind: Kind,
    override val message: String
) : Exception(message) {
    enum class Kind {
        COMPILE_ERROR,
        RUNTIME_ERROR,
        INSTRUCTION_LIMIT,
        TIME_LIMIT,
        CALL_DEPTH,
        DRAW_CALL_LIMIT,
        ARRAY_SIZE_LIMIT,
        MISSING_ENTRY
    }
}

// MARK: - Lexer Tokens

sealed class FluxTokenKind {
    data class Ident(val name: String) : FluxTokenKind()
    data class IntLit(val value: Int) : FluxTokenKind()
    data class DoubleLit(val value: Double) : FluxTokenKind()
    data class StringLit(val value: String) : FluxTokenKind()
    data class StringTemplate(val parts: List<FluxStringTemplatePart>) : FluxTokenKind()

    object KwImport : FluxTokenKind()
    object KwPublic : FluxTokenKind()
    object KwPrivate : FluxTokenKind()
    object KwInternal : FluxTokenKind()
    object KwFinal : FluxTokenKind()
    object KwStruct : FluxTokenKind()
    object KwClass : FluxTokenKind()
    object KwEnum : FluxTokenKind()
    object KwCase : FluxTokenKind()
    object KwFunc : FluxTokenKind()
    object KwInit : FluxTokenKind()
    object KwLet : FluxTokenKind()
    object KwVar : FluxTokenKind()
    object KwIf : FluxTokenKind()
    object KwElse : FluxTokenKind()
    object KwGuard : FluxTokenKind()
    object KwSwitch : FluxTokenKind()
    object KwDefault : FluxTokenKind()
    object KwFor : FluxTokenKind()
    object KwIn : FluxTokenKind()
    object KwWhile : FluxTokenKind()
    object KwBreak : FluxTokenKind()
    object KwContinue : FluxTokenKind()
    object KwReturn : FluxTokenKind()
    object KwTrue : FluxTokenKind()
    object KwFalse : FluxTokenKind()
    object KwNil : FluxTokenKind()

    object LParen : FluxTokenKind()
    object RParen : FluxTokenKind()
    object LBrace : FluxTokenKind()
    object RBrace : FluxTokenKind()
    object LBracket : FluxTokenKind()
    object RBracket : FluxTokenKind()
    object Comma : FluxTokenKind()
    object Colon : FluxTokenKind()
    object Semicolon : FluxTokenKind()
    object Dot : FluxTokenKind()
    object QuestionDot : FluxTokenKind()
    object Question : FluxTokenKind()
    object QuestionQuestion : FluxTokenKind()
    object Arrow : FluxTokenKind()
    object RangeHalfOpen : FluxTokenKind()
    object RangeClosed : FluxTokenKind()

    object Plus : FluxTokenKind()
    object Minus : FluxTokenKind()
    object Star : FluxTokenKind()
    object Slash : FluxTokenKind()
    object Percent : FluxTokenKind()
    object Eq : FluxTokenKind()
    object EqEq : FluxTokenKind()
    object NotEq : FluxTokenKind()
    object Lt : FluxTokenKind()
    object LtEq : FluxTokenKind()
    object Gt : FluxTokenKind()
    object GtEq : FluxTokenKind()
    object PlusEq : FluxTokenKind()
    object MinusEq : FluxTokenKind()
    object StarEq : FluxTokenKind()
    object SlashEq : FluxTokenKind()
    object AndAnd : FluxTokenKind()
    object OrOr : FluxTokenKind()
    object Bang : FluxTokenKind()
    object BitAnd : FluxTokenKind()
    object BitOr : FluxTokenKind()
    object BitXor : FluxTokenKind()
    object Shl : FluxTokenKind()
    object Shr : FluxTokenKind()

    object Newline : FluxTokenKind()
    object Eof : FluxTokenKind()
}

sealed class FluxStringTemplatePart {
    data class Literal(val text: String) : FluxStringTemplatePart()
    data class ExprSource(val source: String, val line: Int) : FluxStringTemplatePart()
}

data class FluxToken(val kind: FluxTokenKind, val line: Int, val col: Int)

// MARK: - Parsed AST

data class FluxModuleAST(
    val structs: List<FluxStructDecl>,
    val enums: List<FluxEnumDecl>,
    val functions: List<FluxFuncDecl>,
    val globals: List<FluxGlobalDecl>
)

data class FluxFieldDecl(
    val name: String,
    val isVar: Boolean,
    val typeName: String,
    val defaultExpr: FluxExpr?,
    val computedBody: FluxExpr?,
    val line: Int
)

data class FluxStructDecl(
    val name: String,
    val isClass: Boolean,
    val fields: List<FluxFieldDecl>,
    val line: Int
)

data class FluxEnumComputedProp(
    val name: String,
    val returnType: String,
    val body: List<FluxStmt>,
    val line: Int
)

data class FluxEnumDecl(
    val name: String,
    val cases: List<String>,
    val computedProps: List<FluxEnumComputedProp>,
    val line: Int
)

data class FluxParamDecl(
    val label: String?,
    val name: String,
    val typeName: String,
    val defaultExpr: FluxExpr?
)

data class FluxFuncDecl(
    val name: String,
    val params: List<FluxParamDecl>,
    val returnType: String?,
    val body: List<FluxStmt>,
    val line: Int
)

data class FluxGlobalDecl(
    val name: String,
    val isVar: Boolean,
    val typeName: String?,
    val initExpr: FluxExpr?,
    val line: Int
)

data class FluxCallArg(val label: String?, val expr: FluxExpr)

enum class FluxBinOp {
    ADD, SUB, MUL, DIV, MOD,
    EQ, NOT_EQ, LT, LT_EQ, GT, GT_EQ,
    AND, OR,
    BIT_AND, BIT_OR, BIT_XOR, SHL, SHR,
    NIL_COALESCE
}

enum class FluxUnaryOp { NEG, NOT }

enum class FluxAssignOp { ASSIGN, ADD_ASSIGN, SUB_ASSIGN, MUL_ASSIGN, DIV_ASSIGN }

sealed class FluxExpr {
    data class NilLit(val line: Int) : FluxExpr()
    data class BoolLit(val value: Boolean, val line: Int) : FluxExpr()
    data class IntLit(val value: Int, val line: Int) : FluxExpr()
    data class DoubleLit(val value: Double, val line: Int) : FluxExpr()
    data class StringLit(val value: String, val line: Int) : FluxExpr()
    data class StringInterp(val parts: List<FluxExpr>, val line: Int) : FluxExpr()
    data class Ident(val name: String, val line: Int) : FluxExpr()
    data class ImplicitMember(val member: String, val line: Int) : FluxExpr()
    data class ArrayLit(val items: List<FluxExpr>, val line: Int) : FluxExpr()
    data class Unary(val op: FluxUnaryOp, val inner: FluxExpr, val line: Int) : FluxExpr()
    data class Binary(val op: FluxBinOp, val lhs: FluxExpr, val rhs: FluxExpr, val line: Int) : FluxExpr()
    data class Ternary(val cond: FluxExpr, val thenExpr: FluxExpr, val elseExpr: FluxExpr, val line: Int) : FluxExpr()
    data class Call(val callee: FluxExpr, val args: List<FluxCallArg>, val line: Int) : FluxExpr()
    data class Member(val receiver: FluxExpr, val member: String, val line: Int) : FluxExpr()
    data class OptionalMember(val receiver: FluxExpr, val member: String, val line: Int) : FluxExpr()
    data class Index(val receiver: FluxExpr, val index: FluxExpr, val line: Int) : FluxExpr()
}

data class FluxBindingCondition(val name: String?, val expr: FluxExpr, val line: Int)

data class FluxSwitchCase(val patterns: List<FluxExpr>, val body: List<FluxStmt>, val line: Int)

sealed class FluxStmt {
    data class VarDecl(val name: String, val isVar: Boolean, val typeName: String?, val initExpr: FluxExpr?, val line: Int) : FluxStmt()
    data class Assign(val target: FluxExpr, val op: FluxAssignOp, val value: FluxExpr, val line: Int) : FluxStmt()
    data class ExprStmt(val expr: FluxExpr, val line: Int) : FluxStmt()
    data class IfStmt(val conditions: List<FluxBindingCondition>, val thenBody: List<FluxStmt>, val elseBody: List<FluxStmt>?, val line: Int) : FluxStmt()
    data class GuardStmt(val conditions: List<FluxBindingCondition>, val elseBody: List<FluxStmt>, val line: Int) : FluxStmt()
    data class SwitchStmt(val subject: FluxExpr, val cases: List<FluxSwitchCase>, val line: Int) : FluxStmt()
    data class ForRange(val varName: String, val start: FluxExpr, val end: FluxExpr, val inclusive: Boolean, val body: List<FluxStmt>, val line: Int) : FluxStmt()
    data class ForEach(val varName: String, val iterable: FluxExpr, val body: List<FluxStmt>, val line: Int) : FluxStmt()
    data class WhileStmt(val cond: FluxExpr, val body: List<FluxStmt>, val line: Int) : FluxStmt()
    data class BreakStmt(val line: Int) : FluxStmt()
    data class ContinueStmt(val line: Int) : FluxStmt()
    data class ReturnStmt(val expr: FluxExpr?, val line: Int) : FluxStmt()
}

// MARK: - Resolved IR (`FluxProgram`)

enum class FluxHostFunc {
    RGBA, WITH_ALPHA, MIX_COLOR, LIGHTEN_COLOR,
    D_MIN, D_MAX, D_CLAMP, D_LERP, SMOOTHSTEP, LERP_POINT, LERP_RECT,
    STR_LEN, I_MIN, I_MAX, I_CLAMP,
    D_ABS, D_SIN, D_COS, D_EXP, D_REM,
    ROUND_INT, CEIL_INT, CEIL_DOUBLE, FLOOR_INT, TO_DOUBLE, TO_INT,
    FMT0, FMT1, FMT2, FMT_SIGNED2, FMT_INT2, FMT_DEG3,
    FORMAT_POWER_COMPACT, SNAPSHOT_CLOCK_SEC, SNAPSHOT_CLOCK_TEXT,
    LIST_MAX_DOUBLE, TRUNCATE_LABEL, HASH_UNIT, COMPUTE_WALLPAPER_DRAW_RECT,
    MAKE_DASH_COLOR, MAKE_DASH_POINT, MAKE_DASH_RECT, MAKE_DASH_PATH, MAKE_DASH_SCREEN_PROFILE,
    MAKE_DASH_THEME_PALETTE, MAKE_SLOT_PLACEMENT, MAKE_COLOR_STOP, MAKE_POWER_FX_STATE, MAKE_REACTIVE_THEME_STATE,
    MAKE_NAV_HUD_STATE, MAKE_NAV_MAP_POINT, MAKE_TIRE_PRESSURE_READING, MAKE_VEHICLE_GEAR_READING,
    ADAPTIVE_POWER_OUTPUT_SCALE, ADAPTIVE_POWER_REGEN_SCALE, COMPUTE_POWER_READING, SPLIT_POWER_VALUE,
    POWER_REGEN_COLOR, POWER_HEAT_COLOR, POWER_ACCENT, DRAW_POWER_ARC, DRAW_POWER_BAR,
    COMPUTE_SCALE_METRICS, DASHBOARD_SPEED_TEXT, M_PX, M_WX, M_HY, M_SP, M_LINE,
    IS_NAVIGATION_SESSION_ACTIVE, EVALUATE_REACTIVE_SIGNALS, REACTIVE_EXP_EASE, BEGIN_REACTIVE_THEME_FRAME,
    SLOT_X, SLOT_Y, RESOLVE_RESPONSIVE_STAGE,
    FORMAT_SINGLE_METRIC, RESOLVE_METRIC_SLOT, DRAW_SHARED_LOAD_READOUT_WIDGET, DRAW_CRUISE_WING_WIDGET,
    HAS_PRIORITY_TIRE_PRESSURE, DRAW_TIRE_PRESSURE_WIDGET,
    RESOLVE_BATTERY_PRESENTATION, SOURCE_INDICATOR, DRAW_SUB_TOP_STATUS_PILL, DRAW_G_FORCE_MINI_BAR,
    SPEED_ZONE_COLOR, DRAW_KEEPOUT_DEBUG_OVERLAY, DRAW_THEME_BACKDROP,
    DRAW_NAV_VIEWPORT_WIDGET, DRAW_NAV_TURN_GLYPH, NAV_MANEUVER_ACTION_LABEL,
    NAV_FORMAT_LARGE_TURN_DIST, NAV_FORMAT_REMAINING_DIST, NAV_FORMAT_REMAINING_TIME,
    MAKE_NITRO_EFFECT_CONTEXT, IS_NITRO_OVERLAY_FX_VISIBLE, DEFAULT_NITRO_EFFECT_IS_FULLY_OPAQUE,
    NITRO_PRISM_COLOR, RESOLVE_NITRO_COLOR_SCHEME, NITRO_STROBE_PULSE_WAVE,
    HAS_NITRO_TANK_WIDGET, DRAW_NITRO_GAUGE_WIDGET, DRAW_DEFAULT_NITRO_EDGE_STROBES, DRAW_DEFAULT_NITRO_EFFECT,
    TELEMETRY_FORMAT_POWER, WEATHER_ALERT_BANNER_ALPHA, DRAW_WEATHER_ALERT_BANNER, DRAW_MOTO_GEAR_BADGE
}

enum class FluxCanvasMethod {
    SAVE, RESTORE, TRANSLATE, SCALE,
    CLIP_RECT, CLIP_PATH, CLIP_STROKED_PATH, CLIP_OUT_KEEPOUTS, CLIP_OUT_NINEBOT_KEEPOUTS,
    SET_SHADOW, CLEAR_SHADOW, SET_FONT_DESIGN,
    FILL_RECT, FILL_PATH, STROKE_PATH, FILL_CIRCLE,
    DRAW_LINE, DRAW_ARC, DRAW_PILL, DRAW_SOLID_CARD, DRAW_GLASS_CARD,
    FILL_LINEAR_GRADIENT, DRAW_RADIAL_GLOW, DRAW_RADIAL_GRADIENT,
    DRAW_TEXT, DRAW_GRADIENT_TEXT, DRAW_IMAGE, DRAW_CUSTOM_WALLPAPER
}

enum class FluxPathMethod {
    MOVE_TO, LINE_TO, QUAD_TO, ADD_RECT, ADD_ROUNDED_RECT, ADD_PATH, CLOSE
}

enum class FluxHostConstant {
    DASH_WIDTH, DASH_HEIGHT, DASH_PI,
    NINEBOT_TOP_BAR, NINEBOT_RIGHT_BOX, NINEBOT_LEFT_NAV_BOX
}

data class FluxCompiledStruct(
    val name: String,
    val isClass: Boolean,
    val hasMutableFields: Boolean,
    val fieldNames: List<String>,
    val defaultExprs: List<FluxResolvedExpr?>,
    val computedPropFuncs: Map<String, Int>
)

data class FluxCompiledEnum(
    val name: String,
    val cases: List<String>,
    val computedPropFuncs: Map<String, Int>
)

data class FluxCompiledGlobal(
    val name: String,
    val slot: Int,
    val initExpr: FluxResolvedExpr?
)

data class FluxCompiledFunc(
    val name: String,
    val paramCount: Int,
    val localCount: Int,
    val body: List<FluxResolvedStmt>
)

sealed class FluxResolvedExpr {
    object NilLit : FluxResolvedExpr()
    data class BoolLit(val value: Boolean) : FluxResolvedExpr() {
        @JvmField val boxed: FluxValue = FluxValue.boolOf(value)
    }
    data class IntLit(val value: Int) : FluxResolvedExpr() {
        @JvmField val boxed: FluxValue = FluxValue.intOf(value)
    }
    data class DoubleLit(val value: Double) : FluxResolvedExpr() {
        @JvmField val boxed: FluxValue = FluxValue.doubleOf(value)
    }
    data class StringLit(val value: String) : FluxResolvedExpr() {
        @JvmField val boxed: FluxValue = FluxValue.StringVal(value)
    }
    data class HostEnum(val typeName: String, val caseName: String) : FluxResolvedExpr() {
        @JvmField val boxed: FluxValue = FluxValue.HostEnumVal(typeName, caseName)
    }
    data class UserEnum(val enumTypeId: Int, val caseIndex: Int) : FluxResolvedExpr() {
        @JvmField val boxed: FluxValue = FluxValue.UserEnumVal(enumTypeId, caseIndex)
    }
    data class HostConst(val constant: FluxHostConstant) : FluxResolvedExpr() {
        @JvmField val boxed: FluxValue = FluxHostBindings.evalConstant(constant)
    }
    data class LoadLocal(val slot: Int) : FluxResolvedExpr()
    data class LoadGlobal(val slot: Int) : FluxResolvedExpr()
    data class StringInterp(val parts: List<FluxResolvedExpr>) : FluxResolvedExpr()
    data class ArrayLit(val items: List<FluxResolvedExpr>) : FluxResolvedExpr()
    data class Unary(val op: FluxUnaryOp, val inner: FluxResolvedExpr, val line: Int) : FluxResolvedExpr()
    data class Binary(val op: FluxBinOp, val lhs: FluxResolvedExpr, val rhs: FluxResolvedExpr, val line: Int) : FluxResolvedExpr()
    data class Ternary(val cond: FluxResolvedExpr, val thenExpr: FluxResolvedExpr, val elseExpr: FluxResolvedExpr) : FluxResolvedExpr()
    data class CallUserFunc(val funcId: Int, val args: List<FluxResolvedExpr>, val line: Int) : FluxResolvedExpr()
    data class ConstructStruct(val structTypeId: Int, val fieldArgs: List<FluxResolvedExpr>, val line: Int) : FluxResolvedExpr()
    data class CallHostFunc(val funcId: FluxHostFunc, val args: List<FluxResolvedExpr>, val line: Int) : FluxResolvedExpr()
    data class CallCanvasMethod(val receiver: FluxResolvedExpr, val method: FluxCanvasMethod, val args: List<FluxResolvedExpr>, val line: Int) : FluxResolvedExpr()
    data class CallPathMethod(val receiver: FluxResolvedExpr, val method: FluxPathMethod, val args: List<FluxResolvedExpr>, val line: Int) : FluxResolvedExpr()
    data class CallRectInsetBy(val receiver: FluxResolvedExpr, val dx: FluxResolvedExpr, val dy: FluxResolvedExpr, val line: Int) : FluxResolvedExpr()
    data class CallArrayAppend(val targetSlot: Int, val isGlobal: Boolean, val value: FluxResolvedExpr, val line: Int) : FluxResolvedExpr()
    data class CallArrayAppendExpr(val receiver: FluxResolvedExpr, val value: FluxResolvedExpr, val line: Int) : FluxResolvedExpr()
    data class CallContains(val receiver: FluxResolvedExpr, val value: FluxResolvedExpr, val line: Int) : FluxResolvedExpr()
    data class GetField(val receiver: FluxResolvedExpr, val name: String, val fieldIndex: Int?, val optional: Boolean, val line: Int) : FluxResolvedExpr()
    data class GetIndex(val receiver: FluxResolvedExpr, val index: FluxResolvedExpr, val line: Int) : FluxResolvedExpr()
}

data class FluxResolvedBinding(val localSlot: Int?, val expr: FluxResolvedExpr)
data class FluxResolvedSwitchCase(val patterns: List<FluxResolvedExpr>, val body: List<FluxResolvedStmt>)

sealed class FluxResolvedStmt {
    data class InitLocal(val slot: Int, val expr: FluxResolvedExpr) : FluxResolvedStmt()
    data class AssignLocal(val slot: Int, val op: FluxAssignOp, val expr: FluxResolvedExpr, val line: Int) : FluxResolvedStmt()
    data class AssignGlobal(val slot: Int, val op: FluxAssignOp, val expr: FluxResolvedExpr, val line: Int) : FluxResolvedStmt()
    data class AssignField(val receiver: FluxResolvedExpr, val name: String, val fieldIndex: Int?, val op: FluxAssignOp, val expr: FluxResolvedExpr, val line: Int) : FluxResolvedStmt()
    data class AssignIndex(val receiver: FluxResolvedExpr, val index: FluxResolvedExpr, val op: FluxAssignOp, val expr: FluxResolvedExpr, val line: Int) : FluxResolvedStmt()
    data class ExprStmt(val expr: FluxResolvedExpr) : FluxResolvedStmt()
    data class IfStmt(val conditions: List<FluxResolvedBinding>, val thenBody: List<FluxResolvedStmt>, val elseBody: List<FluxResolvedStmt>?) : FluxResolvedStmt()
    data class GuardStmt(val conditions: List<FluxResolvedBinding>, val elseBody: List<FluxResolvedStmt>) : FluxResolvedStmt()
    data class SwitchStmt(val subject: FluxResolvedExpr, val cases: List<FluxResolvedSwitchCase>) : FluxResolvedStmt()
    data class ForRange(val varSlot: Int, val start: FluxResolvedExpr, val end: FluxResolvedExpr, val inclusive: Boolean, val body: List<FluxResolvedStmt>, val line: Int) : FluxResolvedStmt()
    data class ForEach(val varSlot: Int, val iterable: FluxResolvedExpr, val body: List<FluxResolvedStmt>, val line: Int) : FluxResolvedStmt()
    data class WhileStmt(val cond: FluxResolvedExpr, val body: List<FluxResolvedStmt>) : FluxResolvedStmt()
    object BreakStmt : FluxResolvedStmt()
    object ContinueStmt : FluxResolvedStmt()
    data class ReturnStmt(val expr: FluxResolvedExpr?) : FluxResolvedStmt()
}

data class FluxProgram(
    val engineVersion: Int,
    val sourceSha256: String,
    val structs: List<FluxCompiledStruct>,
    val enums: List<FluxCompiledEnum>,
    val globals: List<FluxCompiledGlobal>,
    val functions: List<FluxCompiledFunc>,
    val entryFunctionId: Int,
    val nitroFunctionId: Int?
) {
    companion object {
        const val ENGINE_VERSION = 1
    }
}
