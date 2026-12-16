// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

public enum FluxVMError: LocalizedError, Equatable, Sendable {
    case compileError(line: Int, message: String)
    case runtimeError(line: Int, message: String)
    case instructionLimitExceeded(limit: Int, phase: String)
    case timeLimitExceeded(seconds: Double, phase: String)
    case callDepthExceeded(limit: Int)
    case drawCallLimitExceeded(limit: Int)
    case arraySizeLimitExceeded(limit: Int)
    case missingEntryFunction(String)

    public var errorDescription: String? {
        switch self {
        case .compileError(let line, let message):
            return "第 \(line) 行编译错误：\(message)"
        case .runtimeError(let line, let message):
            return "第 \(line) 行运行错误：\(message)"
        case .instructionLimitExceeded(let limit, let phase):
            return "\(phase)指令数超出安全配额上限（\(limit)），疑似死循环已拦截"
        case .timeLimitExceeded(let seconds, let phase):
            return "\(phase)耗时超出安全配额（\(String(format: "%.1f", seconds))s），已安全中止"
        case .callDepthExceeded(let limit):
            return "函数递归调用深度超出上限（\(limit) 层）"
        case .drawCallLimitExceeded(let limit):
            return "单帧画布绘制调用次数超出上限（\(limit) 次）"
        case .arraySizeLimitExceeded(let limit):
            return "数组元素数量超出沙箱内存上限（\(limit) 项）"
        case .missingEntryFunction(let name):
            return "主题源码中未找到声明的入口函数：\(name)"
        }
    }
}

// MARK: - Lexer Tokens

public enum FluxTokenKind: Equatable, Sendable {
    case ident(String)
    case intLit(Int)
    case doubleLit(Double)
    case stringLit(String)
    /// String template parts: alternating literal segments and expression token streams are parsed during lexing/parsing.
    case stringTemplate([FluxStringTemplatePart])

    case kwImport, kwPublic, kwPrivate, kwInternal, kwFinal
    case kwStruct, kwClass, kwEnum, kwCase, kwFunc, kwInit
    case kwLet, kwVar
    case kwIf, kwElse, kwGuard, kwSwitch, kwDefault
    case kwFor, kwIn, kwWhile, kwBreak, kwContinue, kwReturn
    case kwTrue, kwFalse, kwNil

    case lParen, rParen, lBrace, rBrace, lBracket, rBracket
    case comma, colon, semicolon, dot, questionDot, question, questionQuestion
    case arrow // ->
    case rangeHalfOpen // ..<
    case rangeClosed   // ...

    case plus, minus, star, slash, percent
    case eq, eqEq, notEq, lt, ltEq, gt, gtEq
    case plusEq, minusEq, starEq, slashEq
    case andAnd, orOr, bang
    case bitAnd, bitOr, bitXor, shl, shr

    case newline
    case eof
}

public enum FluxStringTemplatePart: Equatable, Sendable {
    case literal(String)
    case exprSource(String, Int)
}

public struct FluxToken: Equatable, Sendable {
    public let kind: FluxTokenKind
    public let line: Int
    public let col: Int
}

// MARK: - Parsed AST

public struct FluxModuleAST: Sendable {
    public let structs: [FluxStructDecl]
    public let enums: [FluxEnumDecl]
    public let functions: [FluxFuncDecl]
    public let globals: [FluxGlobalDecl]
}

public struct FluxFieldDecl: Sendable {
    public let name: String
    public let isVar: Bool
    public let typeName: String
    public let defaultExpr: FluxExpr?
    public let computedBody: FluxExpr?
    public let line: Int
}

public struct FluxStructDecl: Sendable {
    public let name: String
    public let isClass: Bool
    public let fields: [FluxFieldDecl]
    public let line: Int
}

public struct FluxEnumComputedProp: Sendable {
    public let name: String
    public let returnType: String
    public let body: [FluxStmt]
    public let line: Int
}

public struct FluxEnumDecl: Sendable {
    public let name: String
    public let cases: [String]
    public let computedProps: [FluxEnumComputedProp]
    public let line: Int
}

public struct FluxParamDecl: Sendable {
    public let label: String? // nil means `_` (positional)
    public let name: String
    public let typeName: String
    public let defaultExpr: FluxExpr?
}

public struct FluxFuncDecl: Sendable {
    public let name: String
    public let params: [FluxParamDecl]
    public let returnType: String?
    public let body: [FluxStmt]
    public let line: Int
}

public struct FluxGlobalDecl: Sendable {
    public let name: String
    public let isVar: Bool
    public let typeName: String?
    public let initExpr: FluxExpr?
    public let line: Int
}

public struct FluxCallArg: Sendable {
    public let label: String?
    public let expr: FluxExpr
}

public enum FluxBinOp: String, Codable, Equatable, Sendable {
    case add, sub, mul, div, mod
    case eq, notEq, lt, ltEq, gt, gtEq
    case and, or
    case bitAnd, bitOr, bitXor, shl, shr
    case nilCoalesce
}

public enum FluxUnaryOp: String, Codable, Equatable, Sendable {
    case neg, not
}

public enum FluxAssignOp: String, Codable, Equatable, Sendable {
    case assign, addAssign, subAssign, mulAssign, divAssign
}

public indirect enum FluxExpr: Sendable {
    case nilLit(Int)
    case boolLit(Bool, Int)
    case intLit(Int, Int)
    case doubleLit(Double, Int)
    case stringLit(String, Int)
    case stringInterp([FluxExpr], Int)
    case ident(String, Int)
    case implicitMember(String, Int) // `.center`
    case arrayLit([FluxExpr], Int)
    case unary(FluxUnaryOp, FluxExpr, Int)
    case binary(FluxBinOp, FluxExpr, FluxExpr, Int)
    case ternary(FluxExpr, FluxExpr, FluxExpr, Int)
    case call(FluxExpr, [FluxCallArg], Int)
    case member(FluxExpr, String, Int)
    case optionalMember(FluxExpr, String, Int)
    case index(FluxExpr, FluxExpr, Int)
}

public struct FluxBindingCondition: Sendable {
    public let name: String? // nil = boolean condition
    public let expr: FluxExpr
    public let line: Int
}

public struct FluxSwitchCase: Sendable {
    public let patterns: [FluxExpr] // empty means default
    public let body: [FluxStmt]
    public let line: Int
}

public indirect enum FluxStmt: Sendable {
    case varDecl(name: String, isVar: Bool, typeName: String?, initExpr: FluxExpr?, line: Int)
    case assign(target: FluxExpr, op: FluxAssignOp, value: FluxExpr, line: Int)
    case exprStmt(FluxExpr, Int)
    case ifStmt(conditions: [FluxBindingCondition], thenBody: [FluxStmt], elseBody: [FluxStmt]?, line: Int)
    case guardStmt(conditions: [FluxBindingCondition], elseBody: [FluxStmt], line: Int)
    case switchStmt(subject: FluxExpr, cases: [FluxSwitchCase], line: Int)
    case forRange(varName: String, start: FluxExpr, end: FluxExpr, inclusive: Bool, body: [FluxStmt], line: Int)
    case forEach(varName: String, iterable: FluxExpr, body: [FluxStmt], line: Int)
    case whileStmt(cond: FluxExpr, body: [FluxStmt], line: Int)
    case breakStmt(Int)
    case continueStmt(Int)
    case returnStmt(FluxExpr?, Int)
}

// MARK: - Resolved Compiled IR (`FluxProgram`, Codable for `.fluxbc` Disk Cache)

public enum FluxHostFunc: String, Codable, Equatable, Sendable {
    // DashCanvas helpers
    case rgba, withAlpha, mixColor, lightenColor
    case dMin, dMax, dClamp, dLerp, smoothstep, lerpPoint, lerpRect
    case strLen, iMin, iMax, iClamp
    case dAbs, dSin, dCos, dExp, dRem
    case roundInt, ceilInt, ceilDouble, floorInt, toDouble, toInt
    case fmt0, fmt1, fmt2, fmtSigned2, fmtInt2, fmtDeg3
    case formatPowerCompact, snapshotClockSec, snapshotClockText
    case listMaxDouble, truncateLabel, hashUnit, computeWallpaperDrawRect
    // Host constructors
    case makeDashColor, makeDashPoint, makeDashRect, makeDashPath, makeDashScreenProfile
    case makeDashThemePalette, makeSlotPlacement, makeColorStop, makePowerFXState, makeReactiveThemeState
    case makeNavigationHUDState, makeNavigationMapPoint, makeTirePressureReading, makeVehicleGearReading
    // PowerFXTheme
    case adaptivePowerOutputScale, adaptivePowerRegenScale, computePowerReading, splitPowerValue
    case powerRegenColor, powerHeatColor, powerAccent, drawPowerArc, drawPowerBar
    // ReactiveThemeCore & ReactiveLayout
    case computeScaleMetrics, dashboardSpeedText, mPx, mWx, mHy, mSp, mLine
    case isNavigationSessionActive, evaluateReactiveSignals, reactiveExpEase, beginReactiveThemeFrame
    case slotX, slotY, resolveResponsiveStage
    // ReactiveWidgets & SharedThemeComponents & NavViewportWidget
    case formatSingleMetric, resolveMetricSlot, drawSharedLoadReadoutWidget, drawCruiseWingWidget
    case hasPriorityTirePressure, drawTirePressureWidget
    case resolveBatteryPresentation, sourceIndicator, drawSubTopStatusPill, drawGForceMiniBar
    case speedZoneColor, drawKeepoutDebugOverlay, drawThemeBackdrop
    case drawNavViewportWidget, drawNavTurnGlyph, navManeuverActionLabel
    case navFormatLargeTurnDist, navFormatRemainingDist, navFormatRemainingTime
    // NitroEffectCore & NitroWarpOverlay
    case makeNitroEffectContext, isNitroOverlayFXVisible, defaultNitroEffectIsFullyOpaque
    case nitroPrismColor, resolveNitroColorScheme, nitroStrobePulseWave
    case hasNitroTankWidget, drawNitroGaugeWidget, drawDefaultNitroEdgeStrobes, drawDefaultNitroEffect
    // Static TelemetrySnapshot helper, WeatherAlertBanner & shared badges
    case telemetryFormatPower, weatherAlertBannerAlpha, drawWeatherAlertBanner, drawMotoGearBadge
}

public enum FluxCanvasMethod: String, Codable, Equatable, Sendable {
    case save, restore, translate, scale
    case clipRect, clipPath, clipStrokedPath, clipOutKeepouts, clipOutNinebotKeepouts
    case setShadow, clearShadow, setFontDesign
    case fillRect, fillPath, strokePath, fillCircle
    case drawLine, drawArc, drawPill, drawSolidCard, drawGlassCard
    case fillLinearGradient, drawRadialGlow, drawRadialGradient
    case drawText, drawGradientText, drawImage, drawCustomWallpaper
}

public enum FluxPathMethod: String, Codable, Equatable, Sendable {
    case moveTo, lineTo, quadTo, addRect, addRoundedRect, addPath, close
}

public enum FluxHostConstant: String, Codable, Equatable, Sendable {
    case dashWidth, dashHeight, dashPi
    case ninebotTopBar, ninebotRightBox, ninebotLeftNavBox
}

public struct FluxCompiledStruct: Codable, Equatable, Sendable {
    public let name: String
    public let isClass: Bool
    public let fieldNames: [String]
    public let defaultExprs: [FluxResolvedExpr?]
    public let computedPropFuncs: [String: Int]
}

public struct FluxCompiledEnum: Codable, Equatable, Sendable {
    public let name: String
    public let cases: [String]
    public let computedPropFuncs: [String: Int]
}

public struct FluxCompiledGlobal: Codable, Equatable, Sendable {
    public let name: String
    public let slot: Int
    public let initExpr: FluxResolvedExpr?
}

public struct FluxCompiledFunc: Codable, Equatable, Sendable {
    public let name: String
    public let paramCount: Int
    public let localCount: Int
    public let body: [FluxResolvedStmt]
}

public indirect enum FluxResolvedExpr: Codable, Equatable, Sendable {
    case nilLit
    case boolLit(Bool)
    case intLit(Int)
    case doubleLit(Double)
    case stringLit(String)
    case hostEnum(typeName: String, caseName: String)
    case userEnum(enumTypeId: Int, caseIndex: Int)
    case hostConst(FluxHostConstant)
    case loadLocal(Int)
    case loadGlobal(Int)
    case stringInterp([FluxResolvedExpr])
    case arrayLit([FluxResolvedExpr])
    case unary(FluxUnaryOp, FluxResolvedExpr, Int)
    case binary(FluxBinOp, FluxResolvedExpr, FluxResolvedExpr, Int)
    case ternary(FluxResolvedExpr, FluxResolvedExpr, FluxResolvedExpr)
    case callUserFunc(funcId: Int, args: [FluxResolvedExpr], line: Int)
    case constructStruct(structTypeId: Int, fieldArgs: [FluxResolvedExpr], line: Int)
    case callHostFunc(funcId: FluxHostFunc, args: [FluxResolvedExpr], line: Int)
    case callCanvasMethod(receiver: FluxResolvedExpr, method: FluxCanvasMethod, args: [FluxResolvedExpr], line: Int)
    case callPathMethod(receiver: FluxResolvedExpr, method: FluxPathMethod, args: [FluxResolvedExpr], line: Int)
    case callRectInsetBy(receiver: FluxResolvedExpr, dx: FluxResolvedExpr, dy: FluxResolvedExpr, line: Int)
    case callArrayAppend(targetSlot: Int, isGlobal: Bool, value: FluxResolvedExpr, line: Int)
    case callArrayAppendExpr(receiver: FluxResolvedExpr, value: FluxResolvedExpr, line: Int)
    case callContains(receiver: FluxResolvedExpr, value: FluxResolvedExpr, line: Int)
    case getField(receiver: FluxResolvedExpr, name: String, fieldIndex: Int?, optional: Bool, line: Int)
    case getIndex(receiver: FluxResolvedExpr, index: FluxResolvedExpr, line: Int)
}

public struct FluxResolvedBinding: Codable, Equatable, Sendable {
    public let localSlot: Int? // nil = boolean condition
    public let expr: FluxResolvedExpr
}

public struct FluxResolvedSwitchCase: Codable, Equatable, Sendable {
    public let patterns: [FluxResolvedExpr]
    public let body: [FluxResolvedStmt]
}

public indirect enum FluxResolvedStmt: Codable, Equatable, Sendable {
    case initLocal(slot: Int, expr: FluxResolvedExpr)
    case assignLocal(slot: Int, op: FluxAssignOp, expr: FluxResolvedExpr, line: Int)
    case assignGlobal(slot: Int, op: FluxAssignOp, expr: FluxResolvedExpr, line: Int)
    case assignField(receiver: FluxResolvedExpr, name: String, fieldIndex: Int?, op: FluxAssignOp, expr: FluxResolvedExpr, line: Int)
    case assignIndex(receiver: FluxResolvedExpr, index: FluxResolvedExpr, op: FluxAssignOp, expr: FluxResolvedExpr, line: Int)
    case exprStmt(FluxResolvedExpr)
    case ifStmt(conditions: [FluxResolvedBinding], thenBody: [FluxResolvedStmt], elseBody: [FluxResolvedStmt]?)
    case guardStmt(conditions: [FluxResolvedBinding], elseBody: [FluxResolvedStmt])
    case switchStmt(subject: FluxResolvedExpr, cases: [FluxResolvedSwitchCase])
    case forRange(varSlot: Int, start: FluxResolvedExpr, end: FluxResolvedExpr, inclusive: Bool, body: [FluxResolvedStmt], line: Int)
    case forEach(varSlot: Int, iterable: FluxResolvedExpr, body: [FluxResolvedStmt], line: Int)
    case whileStmt(cond: FluxResolvedExpr, body: [FluxResolvedStmt])
    case breakStmt
    case continueStmt
    case returnStmt(FluxResolvedExpr?)
}

/// Compiled, slot-indexed FluxVM module ready for execution or `.fluxbc` disk caching.
public struct FluxProgram: Codable, Equatable, Sendable {
    public static let cacheMagic: [UInt8] = [0x46, 0x58, 0x42, 0x43] // "FXBC"
    public static let engineVersion: Int = 1

    public let engineVersion: Int
    public let sourceSha256: String
    public let structs: [FluxCompiledStruct]
    public let enums: [FluxCompiledEnum]
    public let globals: [FluxCompiledGlobal]
    public let functions: [FluxCompiledFunc]
    public let entryFunctionId: Int
    public let nitroFunctionId: Int?

    public func encodeCacheData() throws -> Data {
        let json = try JSONEncoder().encode(self)
        var out = Data(Self.cacheMagic)
        out.append(UInt8(Self.engineVersion & 0xFF))
        out.append(json)
        return out
    }

    public static func decodeCacheData(_ data: Data, expectedSha256: String) -> FluxProgram? {
        guard data.count > 5 else { return nil }
        for i in 0..<4 where data[data.startIndex + i] != cacheMagic[i] { return nil }
        guard Int(data[data.startIndex + 4]) == engineVersion else { return nil }
        let body = data.dropFirst(5)
        guard let prog = try? JSONDecoder().decode(FluxProgram.self, from: body),
              prog.engineVersion == engineVersion,
              prog.sourceSha256 == expectedSha256 else {
            return nil
        }
        return prog
    }
}
