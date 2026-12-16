// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// MARK: - Runtime Value Types

public final class FluxArrayBox {
    public var elements: [FluxValue]
    public init(_ elements: [FluxValue] = []) {
        self.elements = elements
    }
}

public final class FluxInstanceBox {
    public let typeId: Int
    public let isClass: Bool
    public var fields: [FluxValue]

    public init(typeId: Int, isClass: Bool, fields: [FluxValue]) {
        self.typeId = typeId
        self.isClass = isClass
        self.fields = fields
    }

    public func copyIfStruct() -> FluxInstanceBox {
        if isClass { return self }
        return FluxInstanceBox(typeId: typeId, isClass: false, fields: fields)
    }
}

public enum FluxHostObject {
    case canvas(DashCanvas)
    case path(DashPath)
    case color(DashColor)
    case point(DashPoint)
    case rect(DashRect)
    case screenProfile(DashScreenProfile)
    case scaleMetrics(DashScaleMetrics)
    case reactiveSignals(DashReactiveSignals)
    case reactiveState(ReactiveThemeState)
    case themePalette(DashThemePalette)
    case themeContext(DashThemeContext)
    case slotPlacement(SlotPlacement)
    case responsiveStage(ResponsiveStage)
    case powerFXState(PowerFXState)
    case powerReading(PowerReading)
    case powerValueText(PowerValueText)
    case colorStop(ColorStop)
    case resolvedMetricSlot(ResolvedMetricSlot)
    case sourceIndicator(SourceIndicatorInfo)
    case batteryPresentation(BatteryPresentation)
    case telemetry(TelemetrySnapshot)
    case navigationHUD(NavigationHUDState)
    case navigationMapPoint(NavigationMapPoint)
    case tirePressure(TirePressureReading)
    case vehicleGear(VehicleGearReading)
    case nitroReading(NitroReading)
    case weatherReading(WeatherReading)
    case wallpaperPresentation(WallpaperPresentation)
    case nitroOverlayFX(NitroOverlayFXState)
    case nitroColorScheme(NitroColorScheme)
    case nitroEffectContext(NitroEffectContext)
}

public final class FluxHostBox {
    public let object: FluxHostObject
    public init(_ object: FluxHostObject) { self.object = object }
}

public enum FluxValue {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case hostEnum(String, String)
    case userEnum(Int, Int)
    case array(FluxArrayBox)
    case instance(FluxInstanceBox)
    case host(FluxHostBox)

    @inline(__always)
    public static func hostObj(_ obj: FluxHostObject) -> FluxValue {
        .host(FluxHostBox(obj))
    }

    public var isNull: Bool {
        if case .null = self { return true }
        return false
    }

    public func asBool(line: Int) throws -> Bool {
        if case .bool(let b) = self { return b }
        throw FluxVMError.runtimeError(line: line, message: "期望 Bool 类型值")
    }

    public func asInt(line: Int) throws -> Int {
        switch self {
        case .int(let i): return i
        case .double(let d): return Int(d)
        default: throw FluxVMError.runtimeError(line: line, message: "期望 Int 类型值")
        }
    }

    public func asDouble(line: Int) throws -> Double {
        switch self {
        case .double(let d): return d
        case .int(let i): return Double(i)
        default: throw FluxVMError.runtimeError(line: line, message: "期望 Double 类型值")
        }
    }

    public func asOptionalDouble(line: Int) throws -> Double? {
        if case .null = self { return nil }
        return try asDouble(line: line)
    }

    public func asString(line: Int) throws -> String {
        if case .string(let s) = self { return s }
        throw FluxVMError.runtimeError(line: line, message: "期望 String 类型值")
    }

    public func stringify() -> String {
        switch self {
        case .null: return "nil"
        case .bool(let b): return b ? "true" : "false"
        case .int(let i): return "\(i)"
        case .double(let d): return "\(d)"
        case .string(let s): return s
        case .hostEnum(_, let c): return c
        case .userEnum(_, let c): return "\(c)"
        case .array(let box): return "[\(box.elements.count)]"
        case .instance(let box): return "struct#\(box.typeId)"
        case .host: return "<host>"
        }
    }

    public func copyForValueSemantics() -> FluxValue {
        if case .instance(let box) = self, !box.isClass {
            return .instance(box.copyIfStruct())
        }
        return self
    }

    public static func isEqual(_ lhs: FluxValue, _ rhs: FluxValue) -> Bool {
        switch (lhs, rhs) {
        case (.null, .null): return true
        case (.bool(let a), .bool(let b)): return a == b
        case (.int(let a), .int(let b)): return a == b
        case (.double(let a), .double(let b)): return a == b
        case (.int(let a), .double(let b)): return Double(a) == b
        case (.double(let a), .int(let b)): return a == Double(b)
        case (.string(let a), .string(let b)): return a == b
        case (.hostEnum(let ta, let ca), .hostEnum(let tb, let cb)): return ta == tb && ca == cb
        case (.userEnum(let ta, let ca), .userEnum(let tb, let cb)): return ta == tb && ca == cb
        case (.host(let a), .host(let b)):
            switch (a.object, b.object) {
            case (.color(let ca), .color(let cb)): return ca == cb
            case (.point(let pa), .point(let pb)): return pa == pb
            case (.rect(let ra), .rect(let rb)): return ra == rb
            default: return false
            }
        default: return false
        }
    }
}

// MARK: - Compile-Time Host Parameter Schema

public struct FluxHostParamSpec: Sendable {
    public let label: String?
    public let defaultExpr: FluxResolvedExpr?
    public let expectedEnumType: String?

    public init(_ label: String?, defaultExpr: FluxResolvedExpr? = nil, enumType: String? = nil) {
        self.label = label
        self.defaultExpr = defaultExpr
        self.expectedEnumType = enumType
    }
}

public enum FluxHostSchema {
    public static let hostEnumCases: [String: Set<String>] = [
        "DashFontWeight": ["medium", "semibold", "bold", "heavy"],
        "DashFontDesign": ["standard", "mecha", "serifOS"],
        "DashTextAlign": ["left", "center", "right"],
        "DashLineCap": ["butt", "round", "square"],
        "DashLineJoin": ["miter", "round", "bevel"],
        "PowerLevel": ["unavailable", "idle", "regen", "eco", "sport", "boost", "max"],
        "TelemetrySource": ["demo", "gpsIMU", "vehicleBLE", "externalController"],
        "VehicleGearSource": ["none", "ninebotBLE", "externalController", "demo"],
        "BatterySourceKind": ["none", "demo", "vehicleBLE", "smartBMS", "xiaohaBLE", "voltageEstimated"],
        "NavigationStatus": ["idle", "planning", "navigating", "rerouting", "arrived", "error"],
        "NavigationTravelMode": ["electrobike", "motorcycle", "bicycling"],
        "NavigationManeuver": ["straight", "left", "right", "slightLeft", "slightRight", "sharpLeft", "sharpRight", "uTurn", "roundabout", "arrive", "unknown"],
        "KeepoutAnchor": ["none", "topRight", "topLeft", "bottomRight", "bottomLeft"],
        "UpperLayoutPolicy": ["expandHeroWhenNoNav", "swapUpperLeftWidget"],
        "NavFrameStyle": ["seamlessVignette", "sportBezel"],
        "MetricKind": [
            "tripDistance", "maxSpeed", "avgSpeed", "vehicleBattery", "batteryVoltage",
            "vehicleRange", "peakPower", "clock", "sourceStatus", "compassHeading", "phoneBattery"
        ]
    ]

    public static let hostConstants: [String: FluxHostConstant] = [
        "DASH_WIDTH": .dashWidth,
        "DASH_HEIGHT": .dashHeight,
        "DASH_PI": .dashPi,
        "NINEBOT_TOP_BAR": .ninebotTopBar,
        "NINEBOT_RIGHT_BOX": .ninebotRightBox,
        "NINEBOT_LEFT_NAV_BOX": .ninebotLeftNavBox
    ]

    public static let hostFunctions: [String: (FluxHostFunc, [FluxHostParamSpec])] = [
        // DashCanvas helpers
        "rgba": (.rgba, [.init(nil), .init(nil), .init(nil), .init(nil, defaultExpr: .doubleLit(1.0))]),
        "withAlpha": (.withAlpha, [.init(nil), .init(nil)]),
        "mixColor": (.mixColor, [.init(nil), .init(nil), .init(nil)]),
        "lightenColor": (.lightenColor, [.init(nil), .init(nil)]),
        "dMin": (.dMin, [.init(nil), .init(nil)]),
        "dMax": (.dMax, [.init(nil), .init(nil)]),
        "dClamp": (.dClamp, [.init(nil), .init(nil), .init(nil)]),
        "dLerp": (.dLerp, [.init(nil), .init(nil), .init(nil)]),
        "smoothstep": (.smoothstep, [.init(nil)]),
        "lerpPoint": (.lerpPoint, [.init(nil), .init(nil), .init(nil)]),
        "lerpRect": (.lerpRect, [.init(nil), .init(nil), .init(nil)]),
        "strLen": (.strLen, [.init(nil)]),
        "iMin": (.iMin, [.init(nil), .init(nil)]),
        "iMax": (.iMax, [.init(nil), .init(nil)]),
        "iClamp": (.iClamp, [.init(nil), .init(nil), .init(nil)]),
        "dAbs": (.dAbs, [.init(nil)]),
        "dSin": (.dSin, [.init(nil)]),
        "dCos": (.dCos, [.init(nil)]),
        "dExp": (.dExp, [.init(nil)]),
        "dRem": (.dRem, [.init(nil), .init(nil)]),
        "roundInt": (.roundInt, [.init(nil)]),
        "ceilInt": (.ceilInt, [.init(nil)]),
        "ceilDouble": (.ceilDouble, [.init(nil)]),
        "floorInt": (.floorInt, [.init(nil)]),
        "toDouble": (.toDouble, [.init(nil)]),
        "toInt": (.toInt, [.init(nil)]),
        "fmt0": (.fmt0, [.init(nil)]),
        "fmt1": (.fmt1, [.init(nil)]),
        "fmt2": (.fmt2, [.init(nil)]),
        "fmtSigned2": (.fmtSigned2, [.init(nil)]),
        "fmtInt2": (.fmtInt2, [.init(nil)]),
        "fmtDeg3": (.fmtDeg3, [.init(nil)]),
        "formatPowerCompact": (.formatPowerCompact, [.init(nil)]),
        "snapshotClockSec": (.snapshotClockSec, [.init(nil)]),
        "snapshotClockText": (.snapshotClockText, [.init(nil)]),
        "listMaxDouble": (.listMaxDouble, [.init(nil), .init(nil)]),
        "truncateLabel": (.truncateLabel, [.init(nil), .init(nil)]),
        "hashUnit": (.hashUnit, [.init(nil), .init(nil)]),
        "computeWallpaperDrawRect": (.computeWallpaperDrawRect, [
            .init("imageWidth"), .init("imageHeight"), .init("target"),
            .init("zoom"), .init("offsetX"), .init("offsetY")
        ]),
        // Host constructors
        "DashColor": (.makeDashColor, [.init("r"), .init("g"), .init("b"), .init("a", defaultExpr: .doubleLit(1.0))]),
        "DashPoint": (.makeDashPoint, [.init("x"), .init("y")]),
        "DashRect": (.makeDashRect, [.init("x"), .init("y"), .init("width"), .init("height")]),
        "DashPath": (.makeDashPath, []),
        "DashThemePalette": (.makeDashThemePalette, [
            .init("isDark"), .init("bgPrimary"), .init("surfaceFill"), .init("surfaceStroke"),
            .init("trackFill"), .init("textPrimary"), .init("textSecondary"), .init("textMuted"),
            .init("accentPrimary"), .init("accentSecondary"), .init("accentWarn"), .init("accentDanger"),
            .init("accentRegen")
        ]),
        "SlotPlacement": (.makeSlotPlacement, [.init("rect"), .init("alpha"), .init("scale")]),
        "ColorStop": (.makeColorStop, [.init("pos"), .init("r"), .init("g"), .init("b")]),
        "PowerFXState": (.makePowerFXState, []),
        "ReactiveThemeState": (.makeReactiveThemeState, []),
        "NavigationHUDState": (.makeNavigationHUDState, []),
        "NavigationMapPoint": (.makeNavigationMapPoint, [.init("x"), .init("y")]),
        "TirePressureReading": (.makeTirePressureReading, []),
        "VehicleGearReading": (.makeVehicleGearReading, []),
        // PowerFXTheme
        "adaptivePowerOutputScale": (.adaptivePowerOutputScale, [.init(nil)]),
        "adaptivePowerRegenScale": (.adaptivePowerRegenScale, [.init(nil)]),
        "computePowerReading": (.computePowerReading, [.init("state"), .init("s")]),
        "splitPowerValue": (.splitPowerValue, [.init(nil)]),
        "powerRegenColor": (.powerRegenColor, [
            .init("dark", defaultExpr: .boolLit(true)),
            .init("alpha", defaultExpr: .doubleLit(1.0))
        ]),
        "powerHeatColor": (.powerHeatColor, [
            .init(nil),
            .init("dark", defaultExpr: .boolLit(true)),
            .init("alpha", defaultExpr: .doubleLit(1.0))
        ]),
        "powerAccent": (.powerAccent, [.init(nil), .init("dark", defaultExpr: .boolLit(true))]),
        "drawPowerArc": (.drawPowerArc, [
            .init("canvas"), .init("cx"), .init("cy"), .init("radius"), .init("lineWidth"),
            .init("startDeg"), .init("regenSweep"), .init("outputSweep"),
            .init("segments"), .init("reading"), .init("dark", defaultExpr: .boolLit(true))
        ]),
        "drawPowerBar": (.drawPowerBar, [
            .init("canvas"), .init("rect"), .init("segments"), .init("reading"),
            .init("dark", defaultExpr: .boolLit(true)),
            .init("regenShare", defaultExpr: .doubleLit(0.13)),
            .init("skew", defaultExpr: .doubleLit(3.0))
        ]),
        // ReactiveThemeCore & ReactiveLayout
        "computeScaleMetrics": (.computeScaleMetrics, [.init("screen")]),
        "dashboardSpeedText": (.dashboardSpeedText, [.init(nil)]),
        "mPx": (.mPx, [.init(nil), .init(nil)]),
        "mWx": (.mWx, [.init(nil), .init(nil)]),
        "mHy": (.mHy, [.init(nil), .init(nil)]),
        "mSp": (.mSp, [.init(nil), .init(nil)]),
        "mLine": (.mLine, [.init(nil), .init(nil)]),
        "isNavigationSessionActive": (.isNavigationSessionActive, [.init(nil)]),
        "evaluateReactiveSignals": (.evaluateReactiveSignals, [.init("s"), .init("bat")]),
        "reactiveExpEase": (.reactiveExpEase, [.init(nil), .init(nil), .init(nil), .init(nil)]),
        "beginReactiveThemeFrame": (.beginReactiveThemeFrame, [
            .init("themeKey"), .init("canvas"), .init("state"), .init("powerFX"), .init("s")
        ]),
        "slotX": (.slotX, [.init(nil), .init(nil)]),
        "slotY": (.slotY, [.init(nil), .init(nil)]),
        "resolveResponsiveStage": (.resolveResponsiveStage, [
            .init("ctx"), .init("policy", enumType: "UpperLayoutPolicy")
        ]),
        // ReactiveWidgets, SharedThemeComponents & NavViewportWidget
        "formatSingleMetric": (.formatSingleMetric, [
            .init("kind", enumType: "MetricKind"), .init("ctx"), .init("pal")
        ]),
        "resolveMetricSlot": (.resolveMetricSlot, [
            .init("blePrimary", enumType: "MetricKind"),
            .init("gpsFallback", enumType: "MetricKind"),
            .init("ctx"), .init("pal")
        ]),
        "drawSharedLoadReadoutWidget": (.drawSharedLoadReadoutWidget, [
            .init("canvas"), .init("slot"), .init("ctx"), .init("pal"),
            .init("skew", defaultExpr: .doubleLit(0.0)),
            .init("showSubtitle", defaultExpr: .boolLit(true))
        ]),
        "drawCruiseWingWidget": (.drawCruiseWingWidget, [
            .init("canvas"), .init("slot"), .init("ctx"), .init("pal")
        ]),
        "hasPriorityTirePressure": (.hasPriorityTirePressure, [.init(nil)]),
        "drawTirePressureWidget": (.drawTirePressureWidget, [
            .init("canvas"), .init("rect"), .init("ctx"), .init("pal"),
            .init("showFrame", defaultExpr: .boolLit(false))
        ]),
        "resolveBatteryPresentation": (.resolveBatteryPresentation, [.init("s")]),
        "sourceIndicator": (.sourceIndicator, [.init("s"), .init("darkStyle")]),
        "drawSubTopStatusPill": (.drawSubTopStatusPill, [
            .init("canvas"), .init("rect"), .init("s"), .init("darkStyle")
        ]),
        "drawGForceMiniBar": (.drawGForceMiniBar, [
            .init("canvas"), .init("centerX"), .init("y"), .init("width"), .init("g"), .init("dark")
        ]),
        "speedZoneColor": (.speedZoneColor, [.init(nil)]),
        "drawKeepoutDebugOverlay": (.drawKeepoutDebugOverlay, [.init("canvas")]),
        "drawThemeBackdrop": (.drawThemeBackdrop, [
            .init("canvas"), .init("ctx"), .init("fallbackOuterColor")
        ]),
        "drawNavViewportWidget": (.drawNavViewportWidget, [
            .init("canvas"), .init("slot"), .init("slideOffsetX"), .init("ctx"), .init("pal"),
            .init("frameStyle", defaultExpr: .hostEnum(typeName: "NavFrameStyle", caseName: "seamlessVignette"), enumType: "NavFrameStyle")
        ]),
        "drawNavTurnGlyph": (.drawNavTurnGlyph, [
            .init("canvas"), .init("cx"), .init("cy"), .init("scale"),
            .init("maneuver", enumType: "NavigationManeuver"), .init("color")
        ]),
        "navManeuverActionLabel": (.navManeuverActionLabel, [.init(nil, enumType: "NavigationManeuver")]),
        "navFormatLargeTurnDist": (.navFormatLargeTurnDist, [.init(nil)]),
        "navFormatRemainingDist": (.navFormatRemainingDist, [.init(nil)]),
        "navFormatRemainingTime": (.navFormatRemainingTime, [.init(nil)]),
        // NitroEffectCore & NitroWarpOverlay
        "makeNitroEffectContext": (.makeNitroEffectContext, [
            .init("canvas"), .init("nitroFX"), .init("powerFX"), .init("reactiveFX"), .init("s"), .init("isLightTheme")
        ]),
        "isNitroOverlayFXVisible": (.isNitroOverlayFXVisible, [.init(nil)]),
        "defaultNitroEffectIsFullyOpaque": (.defaultNitroEffectIsFullyOpaque, [.init(nil)]),
        "nitroPrismColor": (.nitroPrismColor, [.init("hueTurn"), .init("sat"), .init("bri")]),
        "resolveNitroColorScheme": (.resolveNitroColorScheme, [.init("colorId")]),
        "nitroStrobePulseWave": (.nitroStrobePulseWave, [.init("phase")]),
        "hasNitroTankWidget": (.hasNitroTankWidget, [.init("s")]),
        "drawNitroGaugeWidget": (.drawNitroGaugeWidget, [
            .init("canvas"), .init("rect"), .init("m"), .init("pal"), .init("s"),
            .init("showLabel", defaultExpr: .boolLit(true))
        ]),
        "drawDefaultNitroEdgeStrobes": (.drawDefaultNitroEdgeStrobes, [.init("canvas"), .init("ctx")]),
        "drawDefaultNitroEffect": (.drawDefaultNitroEffect, [.init("canvas"), .init("ctx")]),
        "weatherAlertBannerAlpha": (.weatherAlertBannerAlpha, [.init("s")]),
        "drawWeatherAlertBanner": (.drawWeatherAlertBanner, [.init("canvas"), .init("s")]),
        "drawMotoGearBadge": (.drawMotoGearBadge, [
            .init("canvas"), .init("badgeX"), .init("badgeY"), .init("badgeW"), .init("badgeH"), .init("compact"), .init("ctx")
        ])
    ]

    public static let canvasMethods: [String: (FluxCanvasMethod, [FluxHostParamSpec])] = [
        "save": (.save, []),
        "restore": (.restore, []),
        "translate": (.translate, [.init("dx"), .init("dy")]),
        "scale": (.scale, [.init("sx"), .init("sy")]),
        "clipRect": (.clipRect, [.init("rect")]),
        "clipPath": (.clipPath, [.init("path"), .init("evenOdd", defaultExpr: .boolLit(false))]),
        "clipStrokedPath": (.clipStrokedPath, [
            .init("path"), .init("lineWidth"),
            .init("cap", defaultExpr: .hostEnum(typeName: "DashLineCap", caseName: "butt"), enumType: "DashLineCap"),
            .init("join", defaultExpr: .hostEnum(typeName: "DashLineJoin", caseName: "miter"), enumType: "DashLineJoin")
        ]),
        "clipOutKeepouts": (.clipOutKeepouts, []),
        "clipOutNinebotKeepouts": (.clipOutNinebotKeepouts, []),
        "setShadow": (.setShadow, [.init("blur"), .init("color")]),
        "clearShadow": (.clearShadow, []),
        "setFontDesign": (.setFontDesign, [.init("design", enumType: "DashFontDesign")]),
        "fillRect": (.fillRect, [.init("rect"), .init("color")]),
        "fillPath": (.fillPath, [.init("path"), .init("color")]),
        "strokePath": (.strokePath, [
            .init("path"), .init("color"), .init("lineWidth"),
            .init("cap", defaultExpr: .hostEnum(typeName: "DashLineCap", caseName: "butt"), enumType: "DashLineCap"),
            .init("join", defaultExpr: .hostEnum(typeName: "DashLineJoin", caseName: "miter"), enumType: "DashLineJoin"),
            .init("dash", defaultExpr: .nilLit)
        ]),
        "fillCircle": (.fillCircle, [.init("cx"), .init("cy"), .init("radius"), .init("color")]),
        "drawLine": (.drawLine, [
            .init("x1"), .init("y1"), .init("x2"), .init("y2"), .init("color"), .init("width"),
            .init("cap", defaultExpr: .hostEnum(typeName: "DashLineCap", caseName: "round"), enumType: "DashLineCap")
        ]),
        "drawArc": (.drawArc, [
            .init("cx"), .init("cy"), .init("radius"), .init("startDeg"), .init("endDeg"),
            .init("color"), .init("lineWidth"),
            .init("cap", defaultExpr: .hostEnum(typeName: "DashLineCap", caseName: "round"), enumType: "DashLineCap")
        ]),
        "drawPill": (.drawPill, [.init("rect"), .init("fill"), .init("stroke"), .init("radius")]),
        "drawSolidCard": (.drawSolidCard, [
            .init("rect"), .init("fill"), .init("stroke"), .init("radius", defaultExpr: .doubleLit(14.0))
        ]),
        "drawGlassCard": (.drawGlassCard, [.init("rect")]),
        "fillLinearGradient": (.fillLinearGradient, [
            .init("rect"), .init("x1"), .init("y1"), .init("x2"), .init("y2"),
            .init("colors"), .init("locations", defaultExpr: .nilLit)
        ]),
        "drawRadialGlow": (.drawRadialGlow, [.init("cx"), .init("cy"), .init("radius"), .init("innerColor"), .init("outerColor")]),
        "drawRadialGradient": (.drawRadialGradient, [.init("cx"), .init("cy"), .init("radius"), .init("colors"), .init("locations")]),
        "drawText": (.drawText, [
            .init("text"), .init("x"), .init("y"), .init("size"),
            .init("weight", enumType: "DashFontWeight"),
            .init("color"),
            .init("align", enumType: "DashTextAlign"),
            .init("monoDigits", defaultExpr: .boolLit(false)),
            .init("glowColor", defaultExpr: .nilLit),
            .init("skew", defaultExpr: .doubleLit(0.0)),
            .init("kern", defaultExpr: .doubleLit(0.0)),
            .init("strokeColor", defaultExpr: .nilLit),
            .init("strokeWidthPercent", defaultExpr: .doubleLit(0.0))
        ]),
        "drawGradientText": (.drawGradientText, [
            .init("text"), .init("x"), .init("y"), .init("size"),
            .init("colors"), .init("glowColor"),
            .init("skew", defaultExpr: .doubleLit(0.0)),
            .init("align", defaultExpr: .hostEnum(typeName: "DashTextAlign", caseName: "center"), enumType: "DashTextAlign"),
            .init("kern", defaultExpr: .doubleLit(0.0)),
            .init("horizontal", defaultExpr: .boolLit(false))
        ]),
        "drawImage": (.drawImage, [
            .init("name"), .init("cx"), .init("cy"), .init("width"), .init("height"),
            .init("anchorX", defaultExpr: .doubleLit(0.5)),
            .init("anchorY", defaultExpr: .doubleLit(0.5)),
            .init("rotationDeg", defaultExpr: .doubleLit(0.0)),
            .init("scaleX", defaultExpr: .doubleLit(1.0)),
            .init("scaleY", defaultExpr: .doubleLit(1.0)),
            .init("alpha", defaultExpr: .doubleLit(1.0)),
            .init("additive", defaultExpr: .boolLit(false))
        ]),
        "drawCustomWallpaper": (.drawCustomWallpaper, [.init("rect")])
    ]

    public static let pathMethods: [String: (FluxPathMethod, [FluxHostParamSpec])] = [
        "moveTo": (.moveTo, [.init(nil), .init(nil)]),
        "lineTo": (.lineTo, [.init(nil), .init(nil)]),
        "quadTo": (.quadTo, [.init(nil), .init(nil), .init(nil), .init(nil)]),
        "addRect": (.addRect, [.init(nil)]),
        "addRoundedRect": (.addRoundedRect, [.init(nil), .init(nil)]),
        "addPath": (.addPath, [.init(nil)]),
        "close": (.close, [])
    ]
}

// MARK: - Runtime Host Dispatcher

public enum FluxHostBindings {
    public static func evalConstant(_ c: FluxHostConstant) -> FluxValue {
        switch c {
        case .dashWidth: return .double(DASH_WIDTH)
        case .dashHeight: return .double(DASH_HEIGHT)
        case .dashPi: return .double(DASH_PI)
        case .ninebotTopBar: return .hostObj(.rect(NINEBOT_TOP_BAR))
        case .ninebotRightBox: return .hostObj(.rect(NINEBOT_RIGHT_BOX))
        case .ninebotLeftNavBox: return .hostObj(.rect(NINEBOT_LEFT_NAV_BOX))
        }
    }

    public static func evalHostFunc(_ fn: FluxHostFunc, args: [FluxValue], line: Int) throws -> FluxValue {
        switch fn {
        case .rgba:
            return .hostObj(.color(rgba(try args[0].asDouble(line: line), try args[1].asDouble(line: line), try args[2].asDouble(line: line), try args[3].asDouble(line: line))))
        case .withAlpha:
            return .hostObj(.color(withAlpha(try asColor(args[0], line), try args[1].asDouble(line: line))))
        case .mixColor:
            return .hostObj(.color(mixColor(try asColor(args[0], line), try asColor(args[1], line), try args[2].asDouble(line: line))))
        case .lightenColor:
            return .hostObj(.color(lightenColor(try asColor(args[0], line), try args[1].asDouble(line: line))))
        case .dMin:
            return .double(dMin(try args[0].asDouble(line: line), try args[1].asDouble(line: line)))
        case .dMax:
            return .double(dMax(try args[0].asDouble(line: line), try args[1].asDouble(line: line)))
        case .dClamp:
            return .double(dClamp(try args[0].asDouble(line: line), try args[1].asDouble(line: line), try args[2].asDouble(line: line)))
        case .dLerp:
            return .double(dLerp(try args[0].asDouble(line: line), try args[1].asDouble(line: line), try args[2].asDouble(line: line)))
        case .smoothstep:
            return .double(smoothstep(try args[0].asDouble(line: line)))
        case .lerpPoint:
            return .hostObj(.point(lerpPoint(try asPoint(args[0], line), try asPoint(args[1], line), try args[2].asDouble(line: line))))
        case .lerpRect:
            return .hostObj(.rect(lerpRect(try asRect(args[0], line), try asRect(args[1], line), try args[2].asDouble(line: line))))
        case .strLen:
            return .int(strLen(try args[0].asString(line: line)))
        case .iMin:
            return .int(iMin(try args[0].asInt(line: line), try args[1].asInt(line: line)))
        case .iMax:
            return .int(iMax(try args[0].asInt(line: line), try args[1].asInt(line: line)))
        case .iClamp:
            return .int(iClamp(try args[0].asInt(line: line), try args[1].asInt(line: line), try args[2].asInt(line: line)))
        case .dAbs:
            return .double(dAbs(try args[0].asDouble(line: line)))
        case .dSin:
            return .double(dSin(try args[0].asDouble(line: line)))
        case .dCos:
            return .double(dCos(try args[0].asDouble(line: line)))
        case .dExp:
            return .double(dExp(try args[0].asDouble(line: line)))
        case .dRem:
            let denom = try args[1].asDouble(line: line)
            if denom == 0.0 { return .double(0.0) }
            return .double(dRem(try args[0].asDouble(line: line), denom))
        case .roundInt:
            return .int(roundInt(try args[0].asDouble(line: line)))
        case .ceilInt:
            return .int(ceilInt(try args[0].asDouble(line: line)))
        case .ceilDouble:
            return .double(ceilDouble(try args[0].asDouble(line: line)))
        case .floorInt:
            return .int(floorInt(try args[0].asDouble(line: line)))
        case .toDouble:
            return .double(try args[0].asDouble(line: line))
        case .toInt:
            return .int(try args[0].asInt(line: line))
        case .fmt0:
            return .string(fmt0(try args[0].asDouble(line: line)))
        case .fmt1:
            return .string(fmt1(try args[0].asDouble(line: line)))
        case .fmt2:
            return .string(fmt2(try args[0].asDouble(line: line)))
        case .fmtSigned2:
            return .string(fmtSigned2(try args[0].asDouble(line: line)))
        case .fmtInt2:
            return .string(fmtInt2(try args[0].asInt(line: line)))
        case .fmtDeg3:
            return .string(fmtDeg3(try args[0].asDouble(line: line)))
        case .formatPowerCompact:
            return .string(formatPowerCompact(try args[0].asOptionalDouble(line: line)))
        case .snapshotClockSec:
            return .double(snapshotClockSec(try asTelemetry(args[0], line)))
        case .snapshotClockText:
            return .string(snapshotClockText(try asTelemetry(args[0], line)))
        case .listMaxDouble:
            let vals = try asDoubleArray(args[0], line)
            return .double(listMaxDouble(vals, try args[1].asDouble(line: line)))
        case .truncateLabel:
            return .string(truncateLabel(try args[0].asString(line: line), try args[1].asInt(line: line)))
        case .hashUnit:
            return .double(hashUnit(try args[0].asInt(line: line), try args[1].asInt(line: line)))
        case .computeWallpaperDrawRect:
            return .hostObj(.rect(computeWallpaperDrawRect(
                imageWidth: try args[0].asDouble(line: line),
                imageHeight: try args[1].asDouble(line: line),
                target: try asRect(args[2], line),
                zoom: try args[3].asDouble(line: line),
                offsetX: try args[4].asDouble(line: line),
                offsetY: try args[5].asDouble(line: line)
            )))
        case .makeDashColor:
            return .hostObj(.color(DashColor(r: try args[0].asDouble(line: line), g: try args[1].asDouble(line: line), b: try args[2].asDouble(line: line), a: try args[3].asDouble(line: line))))
        case .makeDashPoint:
            return .hostObj(.point(DashPoint(x: try args[0].asDouble(line: line), y: try args[1].asDouble(line: line))))
        case .makeDashRect:
            return .hostObj(.rect(DashRect(x: try args[0].asDouble(line: line), y: try args[1].asDouble(line: line), width: try args[2].asDouble(line: line), height: try args[3].asDouble(line: line))))
        case .makeDashPath:
            return .hostObj(.path(DashPath()))
        case .makeDashScreenProfile:
            return .hostObj(.screenProfile(.fiveInch))
        case .makeDashThemePalette:
            return .hostObj(.themePalette(DashThemePalette(
                isDark: try args[0].asBool(line: line),
                bgPrimary: try asColor(args[1], line),
                surfaceFill: try asColor(args[2], line),
                surfaceStroke: try asColor(args[3], line),
                trackFill: try asColor(args[4], line),
                textPrimary: try asColor(args[5], line),
                textSecondary: try asColor(args[6], line),
                textMuted: try asColor(args[7], line),
                accentPrimary: try asColor(args[8], line),
                accentSecondary: try asColor(args[9], line),
                accentWarn: try asColor(args[10], line),
                accentDanger: try asColor(args[11], line),
                accentRegen: try asColor(args[12], line)
            )))
        case .makeSlotPlacement:
            return .hostObj(.slotPlacement(SlotPlacement(
                rect: try asRect(args[0], line),
                alpha: try args[1].asDouble(line: line),
                scale: try args[2].asDouble(line: line)
            )))
        case .makeColorStop:
            return .hostObj(.colorStop(ColorStop(
                pos: try args[0].asDouble(line: line),
                r: try args[1].asDouble(line: line),
                g: try args[2].asDouble(line: line),
                b: try args[3].asDouble(line: line)
            )))
        case .makePowerFXState:
            return .hostObj(.powerFXState(PowerFXState()))
        case .makeReactiveThemeState:
            return .hostObj(.reactiveState(ReactiveThemeState()))
        case .makeNavigationHUDState:
            return .hostObj(.navigationHUD(NavigationHUDState()))
        case .makeNavigationMapPoint:
            return .hostObj(.navigationMapPoint(NavigationMapPoint(x: try args[0].asDouble(line: line), y: try args[1].asDouble(line: line))))
        case .makeTirePressureReading:
            return .hostObj(.tirePressure(TirePressureReading()))
        case .makeVehicleGearReading:
            return .hostObj(.vehicleGear(VehicleGearReading()))
        case .adaptivePowerOutputScale:
            return .double(adaptivePowerOutputScale(try args[0].asDouble(line: line)))
        case .adaptivePowerRegenScale:
            return .double(adaptivePowerRegenScale(try args[0].asDouble(line: line)))
        case .computePowerReading:
            return .hostObj(.powerReading(computePowerReading(state: try asPowerFX(args[0], line), s: try asTelemetry(args[1], line))))
        case .splitPowerValue:
            return .hostObj(.powerValueText(splitPowerValue(try args[0].asOptionalDouble(line: line))))
        case .powerRegenColor:
            return .hostObj(.color(powerRegenColor(dark: try args[0].asBool(line: line), alpha: try args[1].asDouble(line: line))))
        case .powerHeatColor:
            return .hostObj(.color(powerHeatColor(try args[0].asDouble(line: line), dark: try args[1].asBool(line: line), alpha: try args[2].asDouble(line: line))))
        case .powerAccent:
            return .hostObj(.color(powerAccent(try asPowerReading(args[0], line), dark: try args[1].asBool(line: line))))
        case .drawPowerArc:
            drawPowerArc(
                canvas: try asCanvas(args[0], line),
                cx: try args[1].asDouble(line: line), cy: try args[2].asDouble(line: line),
                radius: try args[3].asDouble(line: line), lineWidth: try args[4].asDouble(line: line),
                startDeg: try args[5].asDouble(line: line), regenSweep: try args[6].asDouble(line: line),
                outputSweep: try args[7].asDouble(line: line), segments: try args[8].asInt(line: line),
                reading: try asPowerReading(args[9], line), dark: try args[10].asBool(line: line)
            )
            return .null
        case .drawPowerBar:
            drawPowerBar(
                canvas: try asCanvas(args[0], line), rect: try asRect(args[1], line),
                segments: try args[2].asInt(line: line), reading: try asPowerReading(args[3], line),
                dark: try args[4].asBool(line: line), regenShare: try args[5].asDouble(line: line),
                skew: try args[6].asDouble(line: line)
            )
            return .null
        case .computeScaleMetrics:
            return .hostObj(.scaleMetrics(computeScaleMetrics(screen: try asScreen(args[0], line))))
        case .dashboardSpeedText:
            return .string(dashboardSpeedText(try asTelemetry(args[0], line)))
        case .mPx:
            return .double(mPx(try asMetrics(args[0], line), try args[1].asDouble(line: line)))
        case .mWx:
            return .double(mWx(try asMetrics(args[0], line), try args[1].asDouble(line: line)))
        case .mHy:
            return .double(mHy(try asMetrics(args[0], line), try args[1].asDouble(line: line)))
        case .mSp:
            return .double(mSp(try asMetrics(args[0], line), try args[1].asDouble(line: line)))
        case .mLine:
            return .double(mLine(try asMetrics(args[0], line), try args[1].asDouble(line: line)))
        case .isNavigationSessionActive:
            let nav: NavigationHUDState? = args[0].isNull ? nil : try asNavHUD(args[0], line)
            return .bool(isNavigationSessionActive(nav))
        case .evaluateReactiveSignals:
            return .hostObj(.reactiveSignals(evaluateReactiveSignals(s: try asTelemetry(args[0], line), bat: try asBattery(args[1], line))))
        case .reactiveExpEase:
            return .double(reactiveExpEase(try args[0].asDouble(line: line), try args[1].asDouble(line: line), try args[2].asDouble(line: line), try args[3].asDouble(line: line)))
        case .beginReactiveThemeFrame:
            return .hostObj(.themeContext(beginReactiveThemeFrame(
                themeKey: try args[0].asString(line: line),
                canvas: try asCanvas(args[1], line),
                state: try asReactiveState(args[2], line),
                powerFX: try asPowerFX(args[3], line),
                s: try asTelemetry(args[4], line)
            )))
        case .slotX:
            return .double(slotX(try asSlot(args[0], line), try args[1].asDouble(line: line)))
        case .slotY:
            return .double(slotY(try asSlot(args[0], line), try args[1].asDouble(line: line)))
        case .resolveResponsiveStage:
            return .hostObj(.responsiveStage(resolveResponsiveStage(
                ctx: try asThemeContext(args[0], line),
                policy: try asUpperPolicy(args[1], line)
            )))
        case .formatSingleMetric:
            return .hostObj(.resolvedMetricSlot(formatSingleMetric(
                kind: try asMetricKind(args[0], line),
                ctx: try asThemeContext(args[1], line),
                pal: try asPalette(args[2], line)
            )))
        case .resolveMetricSlot:
            return .hostObj(.resolvedMetricSlot(resolveMetricSlot(
                blePrimary: try asMetricKind(args[0], line),
                gpsFallback: try asMetricKind(args[1], line),
                ctx: try asThemeContext(args[2], line),
                pal: try asPalette(args[3], line)
            )))
        case .drawSharedLoadReadoutWidget:
            drawSharedLoadReadoutWidget(
                canvas: try asCanvas(args[0], line), slot: try asSlot(args[1], line),
                ctx: try asThemeContext(args[2], line), pal: try asPalette(args[3], line),
                skew: try args[4].asDouble(line: line), showSubtitle: try args[5].asBool(line: line)
            )
            return .null
        case .drawCruiseWingWidget:
            drawCruiseWingWidget(
                canvas: try asCanvas(args[0], line), slot: try asSlot(args[1], line),
                ctx: try asThemeContext(args[2], line), pal: try asPalette(args[3], line)
            )
            return .null
        case .hasPriorityTirePressure:
            return .bool(hasPriorityTirePressure(try asThemeContext(args[0], line)))
        case .drawTirePressureWidget:
            drawTirePressureWidget(
                canvas: try asCanvas(args[0], line), rect: try asRect(args[1], line),
                ctx: try asThemeContext(args[2], line), pal: try asPalette(args[3], line),
                showFrame: try args[4].asBool(line: line)
            )
            return .null
        case .resolveBatteryPresentation:
            return .hostObj(.batteryPresentation(resolveBatteryPresentation(s: try asTelemetry(args[0], line))))
        case .sourceIndicator:
            return .hostObj(.sourceIndicator(sourceIndicator(s: try asTelemetry(args[0], line), darkStyle: try args[1].asBool(line: line))))
        case .drawSubTopStatusPill:
            drawSubTopStatusPill(
                canvas: try asCanvas(args[0], line), rect: try asRect(args[1], line),
                s: try asTelemetry(args[2], line), darkStyle: try args[3].asBool(line: line)
            )
            return .null
        case .drawGForceMiniBar:
            drawGForceMiniBar(
                canvas: try asCanvas(args[0], line), centerX: try args[1].asDouble(line: line),
                y: try args[2].asDouble(line: line), width: try args[3].asDouble(line: line),
                g: try args[4].asDouble(line: line), dark: try args[5].asBool(line: line)
            )
            return .null
        case .speedZoneColor:
            return .hostObj(.color(speedZoneColor(try args[0].asDouble(line: line))))
        case .drawKeepoutDebugOverlay:
            drawKeepoutDebugOverlay(canvas: try asCanvas(args[0], line))
            return .null
        case .drawThemeBackdrop:
            return .bool(drawThemeBackdrop(
                canvas: try asCanvas(args[0], line),
                ctx: try asThemeContext(args[1], line),
                fallbackOuterColor: try asColor(args[2], line)
            ))
        case .drawNavViewportWidget:
            drawNavViewportWidget(
                canvas: try asCanvas(args[0], line), slot: try asSlot(args[1], line),
                slideOffsetX: try args[2].asDouble(line: line),
                ctx: try asThemeContext(args[3], line), pal: try asPalette(args[4], line),
                frameStyle: try asNavFrameStyle(args[5], line)
            )
            return .null
        case .drawNavTurnGlyph:
            drawNavTurnGlyph(
                canvas: try asCanvas(args[0], line), cx: try args[1].asDouble(line: line),
                cy: try args[2].asDouble(line: line), scale: try args[3].asDouble(line: line),
                maneuver: try asManeuver(args[4], line), color: try asColor(args[5], line)
            )
            return .null
        case .navManeuverActionLabel:
            return .string(navManeuverActionLabel(try asManeuver(args[0], line)))
        case .navFormatLargeTurnDist:
            return .string(navFormatLargeTurnDist(try args[0].asDouble(line: line)))
        case .navFormatRemainingDist:
            return .string(navFormatRemainingDist(try args[0].asDouble(line: line)))
        case .navFormatRemainingTime:
            return .string(navFormatRemainingTime(try args[0].asDouble(line: line)))
        case .makeNitroEffectContext:
            return .hostObj(.nitroEffectContext(makeNitroEffectContext(
                canvas: try asCanvas(args[0], line),
                nitroFX: try asNitroFX(args[1], line),
                powerFX: try asPowerFX(args[2], line),
                reactiveFX: try asReactiveState(args[3], line),
                s: try asTelemetry(args[4], line),
                isLightTheme: try args[5].asBool(line: line)
            )))
        case .isNitroOverlayFXVisible:
            return .bool(isNitroOverlayFXVisible(try asNitroFX(args[0], line)))
        case .defaultNitroEffectIsFullyOpaque:
            return .bool(defaultNitroEffectIsFullyOpaque(try asNitroFX(args[0], line)))
        case .nitroPrismColor:
            return .hostObj(.color(nitroPrismColor(
                hueTurn: try args[0].asDouble(line: line),
                sat: try args[1].asDouble(line: line),
                bri: try args[2].asDouble(line: line)
            )))
        case .resolveNitroColorScheme:
            return .hostObj(.nitroColorScheme(resolveNitroColorScheme(colorId: try args[0].asString(line: line))))
        case .nitroStrobePulseWave:
            return .double(nitroStrobePulseWave(phase: try args[0].asDouble(line: line)))
        case .hasNitroTankWidget:
            return .bool(hasNitroTankWidget(s: try asTelemetry(args[0], line)))
        case .drawNitroGaugeWidget:
            drawNitroGaugeWidget(
                canvas: try asCanvas(args[0], line), rect: try asRect(args[1], line),
                m: try asMetrics(args[2], line), pal: try asPalette(args[3], line),
                s: try asTelemetry(args[4], line), showLabel: try args[5].asBool(line: line)
            )
            return .null
        case .drawDefaultNitroEdgeStrobes:
            drawDefaultNitroEdgeStrobes(canvas: try asCanvas(args[0], line), ctx: try asNitroCtx(args[1], line))
            return .null
        case .drawDefaultNitroEffect:
            drawDefaultNitroEffect(canvas: try asCanvas(args[0], line), ctx: try asNitroCtx(args[1], line))
            return .null
        case .telemetryFormatPower:
            return .string(TelemetrySnapshot.formatPower(
                try args[0].asOptionalDouble(line: line),
                compact: try args[1].asBool(line: line)
            ))
        case .weatherAlertBannerAlpha:
            return .double(weatherAlertBannerAlpha(s: try asTelemetry(args[0], line)))
        case .drawWeatherAlertBanner:
            drawWeatherAlertBanner(canvas: try asCanvas(args[0], line), s: try asTelemetry(args[1], line))
            return .null
        case .drawMotoGearBadge:
            drawMotoGearBadge(
                canvas: try asCanvas(args[0], line),
                badgeX: try args[1].asDouble(line: line),
                badgeY: try args[2].asDouble(line: line),
                badgeW: try args[3].asDouble(line: line),
                badgeH: try args[4].asDouble(line: line),
                compact: try args[5].asBool(line: line),
                ctx: try asThemeContext(args[6], line)
            )
            return .null
        }
    }

    public static func evalCanvasMethod(
        canvas: DashCanvas,
        method: FluxCanvasMethod,
        args: [FluxValue],
        line: Int
    ) throws -> FluxValue {
        switch method {
        case .save: canvas.save()
        case .restore: canvas.restore()
        case .translate: canvas.translate(dx: try args[0].asDouble(line: line), dy: try args[1].asDouble(line: line))
        case .scale: canvas.scale(sx: try args[0].asDouble(line: line), sy: try args[1].asDouble(line: line))
        case .clipRect: canvas.clipRect(rect: try asRect(args[0], line))
        case .clipPath: canvas.clipPath(path: try asPath(args[0], line), evenOdd: try args[1].asBool(line: line))
        case .clipStrokedPath:
            canvas.clipStrokedPath(
                path: try asPath(args[0], line),
                lineWidth: try args[1].asDouble(line: line),
                cap: try asLineCap(args[2], line),
                join: try asLineJoin(args[3], line)
            )
        case .clipOutKeepouts: canvas.clipOutKeepouts()
        case .clipOutNinebotKeepouts: canvas.clipOutNinebotKeepouts()
        case .setShadow: canvas.setShadow(blur: try args[0].asDouble(line: line), color: try asColor(args[1], line))
        case .clearShadow: canvas.clearShadow()
        case .setFontDesign: canvas.setFontDesign(design: try asFontDesign(args[0], line))
        case .fillRect: canvas.fillRect(rect: try asRect(args[0], line), color: try asColor(args[1], line))
        case .fillPath: canvas.fillPath(path: try asPath(args[0], line), color: try asColor(args[1], line))
        case .strokePath:
            let dash: [Double]? = args[5].isNull ? nil : try asDoubleArray(args[5], line)
            canvas.strokePath(
                path: try asPath(args[0], line),
                color: try asColor(args[1], line),
                lineWidth: try args[2].asDouble(line: line),
                cap: try asLineCap(args[3], line),
                join: try asLineJoin(args[4], line),
                dash: dash
            )
        case .fillCircle:
            canvas.fillCircle(
                cx: try args[0].asDouble(line: line), cy: try args[1].asDouble(line: line),
                radius: try args[2].asDouble(line: line), color: try asColor(args[3], line)
            )
        case .drawLine:
            canvas.drawLine(
                x1: try args[0].asDouble(line: line), y1: try args[1].asDouble(line: line),
                x2: try args[2].asDouble(line: line), y2: try args[3].asDouble(line: line),
                color: try asColor(args[4], line), width: try args[5].asDouble(line: line),
                cap: try asLineCap(args[6], line)
            )
        case .drawArc:
            canvas.drawArc(
                cx: try args[0].asDouble(line: line), cy: try args[1].asDouble(line: line),
                radius: try args[2].asDouble(line: line), startDeg: try args[3].asDouble(line: line),
                endDeg: try args[4].asDouble(line: line), color: try asColor(args[5], line),
                lineWidth: try args[6].asDouble(line: line), cap: try asLineCap(args[7], line)
            )
        case .drawPill:
            canvas.drawPill(
                rect: try asRect(args[0], line), fill: try asColor(args[1], line),
                stroke: try asColor(args[2], line), radius: try args[3].asDouble(line: line)
            )
        case .drawSolidCard:
            canvas.drawSolidCard(
                rect: try asRect(args[0], line), fill: try asColor(args[1], line),
                stroke: try asColor(args[2], line), radius: try args[3].asDouble(line: line)
            )
        case .drawGlassCard:
            canvas.drawGlassCard(rect: try asRect(args[0], line))
        case .fillLinearGradient:
            let locs: [Double]? = args[6].isNull ? nil : try asDoubleArray(args[6], line)
            canvas.fillLinearGradient(
                rect: try asRect(args[0], line),
                x1: try args[1].asDouble(line: line), y1: try args[2].asDouble(line: line),
                x2: try args[3].asDouble(line: line), y2: try args[4].asDouble(line: line),
                colors: try asColorArray(args[5], line), locations: locs
            )
        case .drawRadialGlow:
            canvas.drawRadialGlow(
                cx: try args[0].asDouble(line: line), cy: try args[1].asDouble(line: line),
                radius: try args[2].asDouble(line: line), innerColor: try asColor(args[3], line),
                outerColor: try asColor(args[4], line)
            )
        case .drawRadialGradient:
            canvas.drawRadialGradient(
                cx: try args[0].asDouble(line: line), cy: try args[1].asDouble(line: line),
                radius: try args[2].asDouble(line: line),
                colors: try asColorArray(args[3], line), locations: try asDoubleArray(args[4], line)
            )
        case .drawText:
            let glow: DashColor? = args[8].isNull ? nil : try asColor(args[8], line)
            let stroke: DashColor? = args[11].isNull ? nil : try asColor(args[11], line)
            canvas.drawText(
                text: try args[0].asString(line: line),
                x: try args[1].asDouble(line: line), y: try args[2].asDouble(line: line),
                size: try args[3].asDouble(line: line), weight: try asFontWeight(args[4], line),
                color: try asColor(args[5], line), align: try asTextAlign(args[6], line),
                monoDigits: try args[7].asBool(line: line), glowColor: glow,
                skew: try args[9].asDouble(line: line), kern: try args[10].asDouble(line: line),
                strokeColor: stroke, strokeWidthPercent: try args[12].asDouble(line: line)
            )
        case .drawGradientText:
            canvas.drawGradientText(
                text: try args[0].asString(line: line),
                x: try args[1].asDouble(line: line), y: try args[2].asDouble(line: line),
                size: try args[3].asDouble(line: line), colors: try asColorArray(args[4], line),
                glowColor: try asColor(args[5], line), skew: try args[6].asDouble(line: line),
                align: try asTextAlign(args[7], line), kern: try args[8].asDouble(line: line),
                horizontal: try args[9].asBool(line: line)
            )
        case .drawImage:
            canvas.drawImage(
                name: try args[0].asString(line: line),
                cx: try args[1].asDouble(line: line), cy: try args[2].asDouble(line: line),
                width: try args[3].asDouble(line: line), height: try args[4].asDouble(line: line),
                anchorX: try args[5].asDouble(line: line), anchorY: try args[6].asDouble(line: line),
                rotationDeg: try args[7].asDouble(line: line),
                scaleX: try args[8].asDouble(line: line), scaleY: try args[9].asDouble(line: line),
                alpha: try args[10].asDouble(line: line), additive: try args[11].asBool(line: line)
            )
        case .drawCustomWallpaper:
            canvas.drawCustomWallpaper(rect: try asRect(args[0], line))
        }
        return .null
    }

    public static func evalPathMethod(path: DashPath, method: FluxPathMethod, args: [FluxValue], line: Int) throws -> FluxValue {
        switch method {
        case .moveTo: path.moveTo(try args[0].asDouble(line: line), try args[1].asDouble(line: line))
        case .lineTo: path.lineTo(try args[0].asDouble(line: line), try args[1].asDouble(line: line))
        case .quadTo:
            path.quadTo(
                try args[0].asDouble(line: line), try args[1].asDouble(line: line),
                try args[2].asDouble(line: line), try args[3].asDouble(line: line)
            )
        case .addRect: path.addRect(try asRect(args[0], line))
        case .addRoundedRect: path.addRoundedRect(try asRect(args[0], line), try args[1].asDouble(line: line))
        case .addPath: path.addPath(try asPath(args[0], line))
        case .close: path.close()
        }
        return .null
    }

    public static func getHostProperty(_ obj: FluxHostObject, name: String, line: Int) throws -> FluxValue {
        switch obj {
        case .canvas(let c):
            switch name {
            case "screen": return .hostObj(.screenProfile(c.screen))
            case "hasCustomWallpaper": return .bool(c.hasCustomWallpaper)
            default: break
            }
        case .color(let c):
            switch name {
            case "r": return .double(c.r)
            case "g": return .double(c.g)
            case "b": return .double(c.b)
            case "a": return .double(c.a)
            default: break
            }
        case .point(let p):
            switch name {
            case "x": return .double(p.x)
            case "y": return .double(p.y)
            default: break
            }
        case .rect(let r):
            switch name {
            case "x": return .double(r.x)
            case "y": return .double(r.y)
            case "width": return .double(r.width)
            case "height": return .double(r.height)
            case "minX": return .double(r.minX)
            case "minY": return .double(r.minY)
            case "maxX": return .double(r.maxX)
            case "maxY": return .double(r.maxY)
            case "midX": return .double(r.midX)
            case "midY": return .double(r.midY)
            default: break
            }
        case .screenProfile(let sp):
            switch name {
            case "id": return .string(sp.id)
            case "displayName": return .string(sp.displayName)
            case "width": return .double(sp.width)
            case "height": return .double(sp.height)
            case "physicalInches": return .double(sp.physicalInches)
            case "topInset": return .double(sp.topInset)
            case "bottomInset": return .double(sp.bottomInset)
            case "leftInset": return .double(sp.leftInset)
            case "rightInset": return .double(sp.rightInset)
            case "floatingAnchor": return .hostEnum("KeepoutAnchor", sp.floatingAnchor.rawValue)
            case "floatingKeepout": return sp.floatingKeepout.map { .hostObj(.rect($0)) } ?? .null
            case "extraKeepouts": return .array(FluxArrayBox(sp.extraKeepouts.map { .hostObj(.rect($0)) }))
            default: break
            }
        case .scaleMetrics(let m):
            switch name {
            case "widthScale": return .double(m.widthScale)
            case "heightScale": return .double(m.heightScale)
            case "geomScale": return .double(m.geomScale)
            case "fontScale": return .double(m.fontScale)
            case "isCompactScreen": return .bool(m.isCompactScreen)
            case "isWideScreen": return .bool(m.isWideScreen)
            default: break
            }
        case .reactiveSignals(let sig):
            switch name {
            case "isNavActive": return .bool(sig.isNavActive)
            case "isSimpleNav": return .bool(sig.isSimpleNav)
            case "hasMapBackdrop": return .bool(sig.hasMapBackdrop)
            case "hasPower": return .bool(sig.hasPower)
            case "hasBLEMode": return .bool(sig.hasBLEMode)
            case "hasVehicleBattery": return .bool(sig.hasVehicleBattery)
            case "hasRange": return .bool(sig.hasRange)
            case "hasVoltage": return .bool(sig.hasVoltage)
            case "hasTirePressure": return .bool(sig.hasTirePressure)
            case "hasVehicleGear": return .bool(sig.hasVehicleGear)
            case "isNitroActive": return .bool(sig.isNitroActive)
            default: break
            }
        case .reactiveState(let fx):
            switch name {
            case "activeThemeKey": return .string(fx.activeThemeKey)
            case "activeScreenId": return .string(fx.activeScreenId)
            case "lastStamp": return .double(fx.lastStamp)
            case "dt": return .double(fx.dt)
            case "didSnap": return .bool(fx.didSnap)
            case "navMix": return .double(fx.navMix)
            case "powerMix": return .double(fx.powerMix)
            case "bleMix": return .double(fx.bleMix)
            case "batteryMix": return .double(fx.batteryMix)
            case "tireMix": return .double(fx.tireMix)
            case "gearMix": return .double(fx.gearMix)
            case "nitroMix": return .double(fx.nitroMix)
            case "wallpaperRideMix": return .double(fx.wallpaperRideMix)
            case "wallpaperRideTarget": return .double(fx.wallpaperRideTarget)
            case "activeGearLabel": return .string(fx.activeGearLabel)
            case "activeGearRaw": return .int(fx.activeGearRaw)
            case "previousGearLabel": return .string(fx.previousGearLabel)
            case "gearShiftDirection": return .int(fx.gearShiftDirection)
            case "gearShiftElapsedSec": return .double(fx.gearShiftElapsedSec)
            case "gearShiftProgress": return .double(fx.gearShiftProgress)
            case "gearShiftPulse": return .double(fx.gearShiftPulse)
            case "speedFrac": return .double(fx.speedFrac)
            case "loadOutFrac": return .double(fx.loadOutFrac)
            case "loadRegenFrac": return .double(fx.loadRegenFrac)
            case "loadHoldFrac": return .double(fx.loadHoldFrac)
            case "scaleKW": return .double(fx.scaleKW)
            case "redlineGlow": return .double(fx.redlineGlow)
            case "batFrac": return .double(fx.batFrac)
            case "deltaSpeedFrac": return .double(fx.deltaSpeedFrac)
            case "headingSmooth": return .double(fx.headingSmooth)
            case "gPeak": return .double(fx.gPeak)
            case "gPeakStamp": return .double(fx.gPeakStamp)
            case "ambientPhase": return .double(fx.ambientPhase)
            case "warpPhase": return .double(fx.warpPhase)
            case "starPhase": return .double(fx.starPhase)
            case "railPulsePhase": return .double(fx.railPulsePhase)
            case "lastHeading": return .double(fx.lastHeading)
            case "rollOffset": return .double(fx.rollOffset)
            case "warpSurge": return .double(fx.warpSurge)
            case "lastValidPowerWatts": return .double(fx.lastValidPowerWatts)
            case "lastActiveNav": return .hostObj(.navigationHUD(fx.lastActiveNav))
            case "lastValidTires": return .hostObj(.tirePressure(fx.lastValidTires))
            case "lastValidGear": return .hostObj(.vehicleGear(fx.lastValidGear))
            case "powerDialWattsSmooth": return .double(fx.powerDialWattsSmooth)
            case "powerDialGSmooth": return .double(fx.powerDialGSmooth)
            case "powerDialNeedleFrac": return .double(fx.powerDialNeedleFrac)
            case "powerDialShiftReset": return .bool(fx.powerDialShiftReset)
            case "powerDialGearHoldSec": return .double(fx.powerDialGearHoldSec)
            case "powerDialRegenActive": return .bool(fx.powerDialRegenActive)
            case "virtualPowerGear": return .int(fx.virtualPowerGear)
            case "rheoActiveTier": return .int(fx.rheoActiveTier)
            case "rheoPeakHoldSec": return .double(fx.rheoPeakHoldSec)
            case "rheoW1": return .double(fx.rheoW1)
            case "rheoW2": return .double(fx.rheoW2)
            case "rheoW3": return .double(fx.rheoW3)
            case "rheoSliderPos": return .double(fx.rheoSliderPos)
            default: break
            }
        case .themePalette(let p):
            switch name {
            case "isDark": return .bool(p.isDark)
            case "bgPrimary": return .hostObj(.color(p.bgPrimary))
            case "surfaceFill": return .hostObj(.color(p.surfaceFill))
            case "surfaceStroke": return .hostObj(.color(p.surfaceStroke))
            case "trackFill": return .hostObj(.color(p.trackFill))
            case "textPrimary": return .hostObj(.color(p.textPrimary))
            case "textSecondary": return .hostObj(.color(p.textSecondary))
            case "textMuted": return .hostObj(.color(p.textMuted))
            case "accentPrimary": return .hostObj(.color(p.accentPrimary))
            case "accentSecondary": return .hostObj(.color(p.accentSecondary))
            case "accentWarn": return .hostObj(.color(p.accentWarn))
            case "accentDanger": return .hostObj(.color(p.accentDanger))
            case "accentRegen": return .hostObj(.color(p.accentRegen))
            default: break
            }
        case .themeContext(let ctx):
            switch name {
            case "screen": return .hostObj(.screenProfile(ctx.screen))
            case "metrics": return .hostObj(.scaleMetrics(ctx.metrics))
            case "s": return .hostObj(.telemetry(ctx.s))
            case "signals": return .hostObj(.reactiveSignals(ctx.signals))
            case "power": return .hostObj(.powerReading(ctx.power))
            case "battery": return .hostObj(.batteryPresentation(ctx.battery))
            case "effectiveNav": return .hostObj(.navigationHUD(ctx.effectiveNav))
            case "effectiveTires": return .hostObj(.tirePressure(ctx.effectiveTires))
            case "effectiveGear": return .hostObj(.vehicleGear(ctx.effectiveGear))
            case "fx": return .hostObj(.reactiveState(ctx.fx))
            case "now": return .double(ctx.now)
            default: break
            }
        case .slotPlacement(let sp):
            switch name {
            case "rect": return .hostObj(.rect(sp.rect))
            case "alpha": return .double(sp.alpha)
            case "scale": return .double(sp.scale)
            case "isVisible": return .bool(sp.isVisible)
            default: break
            }
        case .responsiveStage(let st):
            switch name {
            case "workRect": return .hostObj(.rect(st.workRect))
            case "upperFreeRect": return .hostObj(.rect(st.upperFreeRect))
            case "navMixEase": return .double(st.navMixEase)
            case "navDockedLeft": return .bool(st.navDockedLeft)
            case "navSlideOffsetX": return .double(st.navSlideOffsetX)
            case "navSlot": return .hostObj(.slotPlacement(st.navSlot))
            case "upperAltSlot": return .hostObj(.slotPlacement(st.upperAltSlot))
            case "upperHeroSlot": return .hostObj(.slotPlacement(st.upperHeroSlot))
            case "midLoadSlot": return .hostObj(.slotPlacement(st.midLoadSlot))
            case "lowerLeftSlot": return .hostObj(.slotPlacement(st.lowerLeftSlot))
            case "lowerRightSlot": return .hostObj(.slotPlacement(st.lowerRightSlot))
            default: break
            }
        case .powerFXState(let p):
            switch name {
            case "holdWatts": return .double(p.holdWatts)
            case "holdStamp": return .double(p.holdStamp)
            case "lastStamp": return .double(p.lastStamp)
            case "lastWatts": return p.lastWatts.map { .double($0) } ?? .null
            case "lastPeakWatts": return .double(p.lastPeakWatts)
            case "lastPeakRegenWatts": return .double(p.lastPeakRegenWatts)
            case "cached": return p.cached.map { .hostObj(.powerReading($0)) } ?? .null
            default: break
            }
        case .powerReading(let r):
            switch name {
            case "watts": return r.watts.map { .double($0) } ?? .null
            case "outputScale": return .double(r.outputScale)
            case "regenScale": return .double(r.regenScale)
            case "outputFrac": return .double(r.outputFrac)
            case "regenFrac": return .double(r.regenFrac)
            case "holdFrac": return .double(r.holdFrac)
            case "level": return .hostEnum("PowerLevel", r.level.rawValue)
            case "flash": return .double(r.flash)
            case "isRegen": return .bool(r.isRegen)
            case "isOutput": return .bool(r.isOutput)
            default: break
            }
        case .powerValueText(let p):
            switch name {
            case "value": return .string(p.value)
            case "unit": return .string(p.unit)
            default: break
            }
        case .colorStop(let c):
            switch name {
            case "pos": return .double(c.pos)
            case "r": return .double(c.r)
            case "g": return .double(c.g)
            case "b": return .double(c.b)
            default: break
            }
        case .resolvedMetricSlot(let m):
            switch name {
            case "kind": return .hostEnum("MetricKind", m.kind.rawValue)
            case "label": return .string(m.label)
            case "value": return .string(m.value)
            case "unit": return .string(m.unit)
            case "color": return .hostObj(.color(m.color))
            case "isPlaceholder": return .bool(m.isPlaceholder)
            default: break
            }
        case .sourceIndicator(let s):
            switch name {
            case "color": return .hostObj(.color(s.color))
            case "label": return .string(s.label)
            default: break
            }
        case .batteryPresentation(let b):
            switch name {
            case "hasData": return .bool(b.hasData)
            case "percent": return b.percent.map { .int($0) } ?? .null
            case "voltageVolts": return b.voltageVolts.map { .double($0) } ?? .null
            case "isEstimated": return .bool(b.isEstimated)
            case "tag": return .string(b.tag)
            case "percentText": return .string(b.percentText)
            case "voltageText": return b.voltageText.map { .string($0) } ?? .null
            case "compactLabel": return .string(b.compactLabel)
            default: break
            }
        case .telemetry(let s):
            switch name {
            case "speedKmh": return .double(s.speedKmh)
            case "maxSpeedKmh": return .double(s.maxSpeedKmh)
            case "avgSpeedKmh": return .double(s.avgSpeedKmh)
            case "tripDistanceKm": return .double(s.tripDistanceKm)
            case "tripDurationSec": return .double(s.tripDurationSec)
            case "altitudeMeters": return .double(s.altitudeMeters)
            case "headingDegrees": return .double(s.headingDegrees)
            case "gpsAccuracyMeters": return .double(s.gpsAccuracyMeters)
            case "hasGPSFix": return .bool(s.hasGPSFix)
            case "longitudinalG": return .double(s.longitudinalG)
            case "telemetrySource": return .hostEnum("TelemetrySource", telemetrySourceCaseName(s.telemetrySource))
            case "vehiclePowerWatts": return s.vehiclePowerWatts.map { .double($0) } ?? .null
            case "peakPowerWatts": return .double(s.peakPowerWatts)
            case "peakRegenWatts": return .double(s.peakRegenWatts)
            case "vehicleBatteryPercent": return s.vehicleBatteryPercent.map { .int($0) } ?? .null
            case "vehicleBatteryVoltage": return s.vehicleBatteryVoltage.map { .double($0) } ?? .null
            case "batterySourceKind": return .hostEnum("BatterySourceKind", batterySourceCaseName(s.batterySourceKind))
            case "batteryNominalVoltage": return s.batteryNominalVoltage.map { .int($0) } ?? .null
            case "batteryIsEstimated": return .bool(s.batteryIsEstimated)
            case "vehicleRangeKm": return s.vehicleRangeKm.map { .double($0) } ?? .null
            case "vehicleMainPowerOn": return s.vehicleMainPowerOn.map { .bool($0) } ?? .null
            case "bleConnected": return .bool(s.bleConnected)
            case "batteryLevel": return .double(s.batteryLevel)
            case "isCharging": return .bool(s.isCharging)
            case "speedHistory": return .array(FluxArrayBox(s.speedHistory.map { .double($0) }))
            case "isSimulated": return .bool(s.isSimulated)
            case "dashboardConnected": return .bool(s.dashboardConnected)
            case "maxScaleKmh": return .double(s.maxScaleKmh)
            case "leanAngleDeg": return .double(s.leanAngleDeg)
            case "maxLeftLeanDeg": return .double(s.maxLeftLeanDeg)
            case "maxRightLeanDeg": return .double(s.maxRightLeanDeg)
            case "navigation": return s.navigation.map { .hostObj(.navigationHUD($0)) } ?? .null
            case "tirePressure": return .hostObj(.tirePressure(s.tirePressure))
            case "vehicleTripDistanceKm": return s.vehicleTripDistanceKm.map { .double($0) } ?? .null
            case "vehicleRunningTimeSec": return s.vehicleRunningTimeSec.map { .double($0) } ?? .null
            case "weather": return .hostObj(.weatherReading(s.weather))
            case "nitro": return .hostObj(.nitroReading(s.nitro))
            case "vehicleGear": return .hostObj(.vehicleGear(s.vehicleGear))
            case "wallpaper": return .hostObj(.wallpaperPresentation(s.wallpaper))
            case "displayedTripDistanceKm": return .double(s.displayedTripDistanceKm)
            case "usesVehicleTripDistance": return .bool(s.usesVehicleTripDistance)
            case "displayedTripDurationSec": return .double(s.displayedTripDurationSec)
            case "usesVehicleRunningTime": return .bool(s.usesVehicleRunningTime)
            case "rideDurationLabel": return .string(s.rideDurationLabel)
            case "compassLabel": return .string(s.compassLabel)
            case "formattedDuration": return .string(s.formattedDuration)
            default: break
            }
        case .navigationHUD(let n):
            switch name {
            case "status": return .hostEnum("NavigationStatus", n.status.rawValue)
            case "travelMode": return .hostEnum("NavigationTravelMode", n.travelMode.rawValue)
            case "destinationName": return .string(n.destinationName)
            case "maneuver": return .hostEnum("NavigationManeuver", maneuverCaseName(n.maneuver))
            case "nextTurnDistanceMeters": return .double(n.nextTurnDistanceMeters)
            case "nextRoadName": return .string(n.nextRoadName)
            case "instructionText": return .string(n.instructionText)
            case "remainingDistanceMeters": return .double(n.remainingDistanceMeters)
            case "remainingDurationSeconds": return .double(n.remainingDurationSeconds)
            case "routeProgress": return .double(n.routeProgress)
            case "offRouteMeters": return .double(n.offRouteMeters)
            case "hasMapBackdrop": return .bool(n.hasMapBackdrop)
            case "mapBackdropOffsetX": return .double(n.mapBackdropOffsetX)
            case "mapBackdropOffsetY": return .double(n.mapBackdropOffsetY)
            case "mapBackdropScale": return .double(n.mapBackdropScale)
            case "mapBackdropTilePx": return .double(n.mapBackdropTilePx)
            case "mapBackdropToken": return .int(n.mapBackdropToken)
            case "mapHeadingDeg": return .double(n.mapHeadingDeg)
            case "riderHeadingDeg": return .double(n.riderHeadingDeg)
            case "isNorthUp": return .bool(n.isNorthUp)
            case "mapScaleMetersPerPx": return .double(n.mapScaleMetersPerPx)
            case "upcomingPoints": return .array(FluxArrayBox(n.upcomingPoints.map { .hostObj(.navigationMapPoint($0)) }))
            case "passedPoints": return .array(FluxArrayBox(n.passedPoints.map { .hostObj(.navigationMapPoint($0)) }))
            case "hasNextTurnPoint": return .bool(n.hasNextTurnPoint)
            case "nextTurnX": return .double(n.nextTurnX)
            case "nextTurnY": return .double(n.nextTurnY)
            case "hasDestPoint": return .bool(n.hasDestPoint)
            case "destX": return .double(n.destX)
            case "destY": return .double(n.destY)
            case "isDemoRoute": return .bool(n.isDemoRoute)
            case "simpleMode": return .bool(n.simpleMode)
            default: break
            }
        case .navigationMapPoint(let p):
            switch name {
            case "x": return .double(p.x)
            case "y": return .double(p.y)
            default: break
            }
        case .tirePressure(let tp):
            switch name {
            case "frontPressureBar": return tp.frontPressureBar.map { .double($0) } ?? .null
            case "frontTemperatureC": return tp.frontTemperatureC.map { .double($0) } ?? .null
            case "rearPressureBar": return tp.rearPressureBar.map { .double($0) } ?? .null
            case "rearTemperatureC": return tp.rearTemperatureC.map { .double($0) } ?? .null
            case "isSamplePreview": return .bool(tp.isSamplePreview)
            case "hasSamples": return .bool(tp.hasSamples)
            default: break
            }
        case .vehicleGear(let g):
            switch name {
            case "rawValue": return g.rawValue.map { .int($0) } ?? .null
            case "label": return .string(g.label)
            case "source": return .hostEnum("VehicleGearSource", gearSourceCaseName(g.source))
            case "isSamplePreview": return .bool(g.isSamplePreview)
            case "hasData": return .bool(g.hasData)
            default: break
            }
        case .nitroReading(let n):
            switch name {
            case "isEnabled": return .bool(n.isEnabled)
            case "hasTank": return .bool(n.hasTank)
            case "isOpen": return .bool(n.isOpen)
            case "isActive": return .bool(n.isActive)
            case "levelPercent": return .double(n.levelPercent)
            case "intensity": return .double(n.intensity)
            case "isFactorySource": return .bool(n.isFactorySource)
            case "colorId": return .string(n.colorId)
            case "strobeDelaySec": return .double(n.strobeDelaySec)
            default: break
            }
        case .weatherReading(let w):
            switch name {
            case "conditionText": return .string(w.conditionText)
            case "temperatureC": return w.temperatureC.map { .double($0) } ?? .null
            case "rainAlert": return .int(w.rainAlert)
            case "alertText": return .string(w.alertText)
            case "alertSinceSec": return .double(w.alertSinceSec)
            case "hasData": return .bool(w.hasData)
            default: break
            }
        case .wallpaperPresentation(let wp):
            switch name {
            case "hasWallpaper": return .bool(wp.hasWallpaper)
            case "dimStrength": return .double(wp.dimStrength)
            case "dynamicRidingVeil": return .bool(wp.dynamicRidingVeil)
            case "imageLuminance": return .double(wp.imageLuminance)
            case "revision": return .int(wp.revision)
            default: break
            }
        case .nitroOverlayFX(let fx):
            switch name {
            case "lastStamp": return .double(fx.lastStamp)
            case "dt": return .double(fx.dt)
            case "didSnap": return .bool(fx.didSnap)
            case "activeMix": return .double(fx.activeMix)
            case "strobeMix": return .double(fx.strobeMix)
            case "edgeSteadyMix": return .double(fx.edgeSteadyMix)
            case "shuttleMix": return .double(fx.shuttleMix)
            case "takeoverMix": return .double(fx.takeoverMix)
            case "entryElapsed": return .double(fx.entryElapsed)
            case "effectTime": return .double(fx.effectTime)
            case "ignitionFlash": return .double(fx.ignitionFlash)
            case "shuttlePhase": return .double(fx.shuttlePhase)
            case "strobePhase": return .double(fx.strobePhase)
            case "smoothedIntensity": return .double(fx.smoothedIntensity)
            case "wasActive": return .bool(fx.wasActive)
            case "lastThemeKey": return .string(fx.lastThemeKey)
            default: break
            }
        case .nitroColorScheme(let sc):
            switch name {
            case "isPrism": return .bool(sc.isPrism)
            case "voidR": return .double(sc.voidR)
            case "voidG": return .double(sc.voidG)
            case "voidB": return .double(sc.voidB)
            case "nebulaInner": return .hostObj(.color(sc.nebulaInner))
            case "strobeDeepDark": return .hostObj(.color(sc.strobeDeepDark))
            case "strobeDeepLight": return .hostObj(.color(sc.strobeDeepLight))
            case "strobeBloomDark": return .hostObj(.color(sc.strobeBloomDark))
            case "strobeBloomLight": return .hostObj(.color(sc.strobeBloomLight))
            case "strobeAuraDark": return .hostObj(.color(sc.strobeAuraDark))
            case "strobeAuraLight": return .hostObj(.color(sc.strobeAuraLight))
            case "strobeCoreDark": return .hostObj(.color(sc.strobeCoreDark))
            case "strobeCoreLight": return .hostObj(.color(sc.strobeCoreLight))
            case "streakDeepDark": return .hostObj(.color(sc.streakDeepDark))
            case "streakDeepLight": return .hostObj(.color(sc.streakDeepLight))
            case "streakSecDark": return .hostObj(.color(sc.streakSecDark))
            case "streakSecLight": return .hostObj(.color(sc.streakSecLight))
            case "streakPriDark": return .hostObj(.color(sc.streakPriDark))
            case "streakPriLight": return .hostObj(.color(sc.streakPriLight))
            case "streakCoreDark": return .hostObj(.color(sc.streakCoreDark))
            case "streakCoreLight": return .hostObj(.color(sc.streakCoreLight))
            case "speedGlow": return .hostObj(.color(sc.speedGlow))
            case "powerText": return .hostObj(.color(sc.powerText))
            case "powerGlow": return .hostObj(.color(sc.powerGlow))
            case "regenText": return .hostObj(.color(sc.regenText))
            case "regenGlow": return .hostObj(.color(sc.regenGlow))
            case "gaugeStartDark": return .hostObj(.color(sc.gaugeStartDark))
            case "gaugeStartLight": return .hostObj(.color(sc.gaugeStartLight))
            case "gaugeEndDark": return .hostObj(.color(sc.gaugeEndDark))
            case "gaugeEndLight": return .hostObj(.color(sc.gaugeEndLight))
            case "gaugeAccumDark": return .hostObj(.color(sc.gaugeAccumDark))
            case "gaugeAccumLight": return .hostObj(.color(sc.gaugeAccumLight))
            default: break
            }
        case .nitroEffectContext(let nc):
            switch name {
            case "screen": return .hostObj(.screenProfile(nc.screen))
            case "metrics": return .hostObj(.scaleMetrics(nc.metrics))
            case "fx": return .hostObj(.nitroOverlayFX(nc.fx))
            case "powerFX": return .hostObj(.powerFXState(nc.powerFX))
            case "reactiveFX": return .hostObj(.reactiveState(nc.reactiveFX))
            case "s": return .hostObj(.telemetry(nc.s))
            case "isLightTheme": return .bool(nc.isLightTheme)
            case "scheme": return .hostObj(.nitroColorScheme(nc.scheme))
            case "now": return .double(nc.now)
            default: break
            }
        case .path:
            break
        }
        throw FluxVMError.runtimeError(line: line, message: "宿主对象不包含属性 `.\(name)`")
    }

    public static func setHostProperty(_ obj: FluxHostObject, name: String, value: FluxValue, line: Int) throws {
        switch obj {
        case .reactiveState(let fx):
            switch name {
            // Smooth component presence channels
            case "navMix": fx.navMix = try value.asDouble(line: line); return
            case "powerMix": fx.powerMix = try value.asDouble(line: line); return
            case "bleMix": fx.bleMix = try value.asDouble(line: line); return
            case "batteryMix": fx.batteryMix = try value.asDouble(line: line); return
            case "tireMix": fx.tireMix = try value.asDouble(line: line); return
            case "gearMix": fx.gearMix = try value.asDouble(line: line); return
            case "nitroMix": fx.nitroMix = try value.asDouble(line: line); return
            // Custom wallpaper veil channels
            case "wallpaperRideMix": fx.wallpaperRideMix = try value.asDouble(line: line); return
            case "wallpaperRideTarget": fx.wallpaperRideTarget = try value.asDouble(line: line); return
            // Gear-shift animation outputs (activeGearLabel / activeGearRaw stay read-only to preserve shift detection)
            case "gearShiftDirection": fx.gearShiftDirection = try value.asInt(line: line); return
            case "gearShiftElapsedSec": fx.gearShiftElapsedSec = try value.asDouble(line: line); return
            case "gearShiftProgress": fx.gearShiftProgress = try value.asDouble(line: line); return
            case "gearShiftPulse": fx.gearShiftPulse = try value.asDouble(line: line); return
            // Normalized continuous telemetry & shuttle channels
            case "speedFrac": fx.speedFrac = try value.asDouble(line: line); return
            case "loadOutFrac": fx.loadOutFrac = try value.asDouble(line: line); return
            case "loadRegenFrac": fx.loadRegenFrac = try value.asDouble(line: line); return
            case "loadHoldFrac": fx.loadHoldFrac = try value.asDouble(line: line); return
            case "scaleKW": fx.scaleKW = try value.asDouble(line: line); return
            case "redlineGlow": fx.redlineGlow = try value.asDouble(line: line); return
            case "batFrac": fx.batFrac = try value.asDouble(line: line); return
            case "deltaSpeedFrac": fx.deltaSpeedFrac = try value.asDouble(line: line); return
            case "headingSmooth": fx.headingSmooth = try value.asDouble(line: line); return
            case "gPeak": fx.gPeak = try value.asDouble(line: line); return
            case "gPeakStamp": fx.gPeakStamp = try value.asDouble(line: line); return
            case "ambientPhase": fx.ambientPhase = try value.asDouble(line: line); return
            case "warpPhase": fx.warpPhase = try value.asDouble(line: line); return
            case "starPhase": fx.starPhase = try value.asDouble(line: line); return
            case "railPulsePhase": fx.railPulsePhase = try value.asDouble(line: line); return
            case "lastHeading": fx.lastHeading = try value.asDouble(line: line); return
            case "rollOffset": fx.rollOffset = try value.asDouble(line: line); return
            case "warpSurge": fx.warpSurge = try value.asDouble(line: line); return
            case "lastValidPowerWatts": fx.lastValidPowerWatts = try value.asDouble(line: line); return
            // Power dial & virtual-gear tachometer kinematics
            case "powerDialWattsSmooth": fx.powerDialWattsSmooth = try value.asDouble(line: line); return
            case "powerDialGSmooth": fx.powerDialGSmooth = try value.asDouble(line: line); return
            case "powerDialNeedleFrac": fx.powerDialNeedleFrac = try value.asDouble(line: line); return
            case "powerDialShiftReset": fx.powerDialShiftReset = try value.asBool(line: line); return
            case "powerDialGearHoldSec": fx.powerDialGearHoldSec = try value.asDouble(line: line); return
            case "powerDialRegenActive": fx.powerDialRegenActive = try value.asBool(line: line); return
            case "virtualPowerGear": fx.virtualPowerGear = try value.asInt(line: line); return
            // 3-tier sliding rheostat channels
            case "rheoActiveTier": fx.rheoActiveTier = try value.asInt(line: line); return
            case "rheoPeakHoldSec": fx.rheoPeakHoldSec = try value.asDouble(line: line); return
            case "rheoW1": fx.rheoW1 = try value.asDouble(line: line); return
            case "rheoW2": fx.rheoW2 = try value.asDouble(line: line); return
            case "rheoW3": fx.rheoW3 = try value.asDouble(line: line); return
            case "rheoSliderPos": fx.rheoSliderPos = try value.asDouble(line: line); return
            default: break
            }
        case .nitroOverlayFX(let fx):
            // Visual phase/mix channels for custom nitroEntry effects; activeMix/wasActive/clock stay read-only
            switch name {
            case "strobeMix": fx.strobeMix = try value.asDouble(line: line); return
            case "edgeSteadyMix": fx.edgeSteadyMix = try value.asDouble(line: line); return
            case "shuttleMix": fx.shuttleMix = try value.asDouble(line: line); return
            case "takeoverMix": fx.takeoverMix = try value.asDouble(line: line); return
            case "entryElapsed": fx.entryElapsed = try value.asDouble(line: line); return
            case "effectTime": fx.effectTime = try value.asDouble(line: line); return
            case "ignitionFlash": fx.ignitionFlash = try value.asDouble(line: line); return
            case "shuttlePhase": fx.shuttlePhase = try value.asDouble(line: line); return
            case "strobePhase": fx.strobePhase = try value.asDouble(line: line); return
            case "smoothedIntensity": fx.smoothedIntensity = try value.asDouble(line: line); return
            default: break
            }
        case .powerFXState(let p):
            // Peak/hold power channels; lastStamp/lastWatts/cached stay read-only to preserve frame cache integrity
            switch name {
            case "holdWatts": p.holdWatts = try value.asDouble(line: line); return
            case "holdStamp": p.holdStamp = try value.asDouble(line: line); return
            case "lastPeakWatts": p.lastPeakWatts = try value.asDouble(line: line); return
            case "lastPeakRegenWatts": p.lastPeakRegenWatts = try value.asDouble(line: line); return
            default: break
            }
        default:
            break
        }
        throw FluxVMError.runtimeError(line: line, message: "不支持修改宿主属性 `.\(name)`")
    }

    // MARK: - Typed Unwrappers

    private static func asCanvas(_ v: FluxValue, _ line: Int) throws -> DashCanvas {
        if case .host(let _hb) = v, case .canvas(let c) = _hb.object { return c }
        throw FluxVMError.runtimeError(line: line, message: "期望 DashCanvas 参数")
    }
    private static func asPath(_ v: FluxValue, _ line: Int) throws -> DashPath {
        if case .host(let _hb) = v, case .path(let p) = _hb.object { return p }
        throw FluxVMError.runtimeError(line: line, message: "期望 DashPath 参数")
    }
    private static func asColor(_ v: FluxValue, _ line: Int) throws -> DashColor {
        if case .host(let _hb) = v, case .color(let c) = _hb.object { return c }
        throw FluxVMError.runtimeError(line: line, message: "期望 DashColor 参数")
    }
    private static func asPoint(_ v: FluxValue, _ line: Int) throws -> DashPoint {
        if case .host(let _hb) = v, case .point(let p) = _hb.object { return p }
        throw FluxVMError.runtimeError(line: line, message: "期望 DashPoint 参数")
    }
    private static func asRect(_ v: FluxValue, _ line: Int) throws -> DashRect {
        if case .host(let _hb) = v, case .rect(let r) = _hb.object { return r }
        throw FluxVMError.runtimeError(line: line, message: "期望 DashRect 参数")
    }
    private static func asScreen(_ v: FluxValue, _ line: Int) throws -> DashScreenProfile {
        if case .host(let _hb) = v, case .screenProfile(let s) = _hb.object { return s }
        throw FluxVMError.runtimeError(line: line, message: "期望 DashScreenProfile 参数")
    }
    private static func asMetrics(_ v: FluxValue, _ line: Int) throws -> DashScaleMetrics {
        if case .host(let _hb) = v, case .scaleMetrics(let m) = _hb.object { return m }
        throw FluxVMError.runtimeError(line: line, message: "期望 DashScaleMetrics 参数")
    }
    private static func asReactiveState(_ v: FluxValue, _ line: Int) throws -> ReactiveThemeState {
        if case .host(let _hb) = v, case .reactiveState(let s) = _hb.object { return s }
        throw FluxVMError.runtimeError(line: line, message: "期望 ReactiveThemeState 参数")
    }
    private static func asPowerFX(_ v: FluxValue, _ line: Int) throws -> PowerFXState {
        if case .host(let _hb) = v, case .powerFXState(let p) = _hb.object { return p }
        throw FluxVMError.runtimeError(line: line, message: "期望 PowerFXState 参数")
    }
    private static func asPowerReading(_ v: FluxValue, _ line: Int) throws -> PowerReading {
        if case .host(let _hb) = v, case .powerReading(let r) = _hb.object { return r }
        throw FluxVMError.runtimeError(line: line, message: "期望 PowerReading 参数")
    }
    private static func asPalette(_ v: FluxValue, _ line: Int) throws -> DashThemePalette {
        if case .host(let _hb) = v, case .themePalette(let p) = _hb.object { return p }
        throw FluxVMError.runtimeError(line: line, message: "期望 DashThemePalette 参数")
    }
    private static func asThemeContext(_ v: FluxValue, _ line: Int) throws -> DashThemeContext {
        if case .host(let _hb) = v, case .themeContext(let c) = _hb.object { return c }
        throw FluxVMError.runtimeError(line: line, message: "期望 DashThemeContext 参数")
    }
    private static func asSlot(_ v: FluxValue, _ line: Int) throws -> SlotPlacement {
        if case .host(let _hb) = v, case .slotPlacement(let s) = _hb.object { return s }
        throw FluxVMError.runtimeError(line: line, message: "期望 SlotPlacement 参数")
    }
    private static func asBattery(_ v: FluxValue, _ line: Int) throws -> BatteryPresentation {
        if case .host(let _hb) = v, case .batteryPresentation(let b) = _hb.object { return b }
        throw FluxVMError.runtimeError(line: line, message: "期望 BatteryPresentation 参数")
    }
    private static func asTelemetry(_ v: FluxValue, _ line: Int) throws -> TelemetrySnapshot {
        if case .host(let _hb) = v, case .telemetry(let s) = _hb.object { return s }
        throw FluxVMError.runtimeError(line: line, message: "期望 TelemetrySnapshot 参数")
    }
    private static func asNavHUD(_ v: FluxValue, _ line: Int) throws -> NavigationHUDState {
        if case .host(let _hb) = v, case .navigationHUD(let n) = _hb.object { return n }
        throw FluxVMError.runtimeError(line: line, message: "期望 NavigationHUDState 参数")
    }
    private static func asNitroFX(_ v: FluxValue, _ line: Int) throws -> NitroOverlayFXState {
        if case .host(let _hb) = v, case .nitroOverlayFX(let fx) = _hb.object { return fx }
        throw FluxVMError.runtimeError(line: line, message: "期望 NitroOverlayFXState 参数")
    }
    private static func asNitroCtx(_ v: FluxValue, _ line: Int) throws -> NitroEffectContext {
        if case .host(let _hb) = v, case .nitroEffectContext(let c) = _hb.object { return c }
        throw FluxVMError.runtimeError(line: line, message: "期望 NitroEffectContext 参数")
    }
    private static func asDoubleArray(_ v: FluxValue, _ line: Int) throws -> [Double] {
        guard case .array(let box) = v else { throw FluxVMError.runtimeError(line: line, message: "期望 [Double] 数组") }
        return try box.elements.map { try $0.asDouble(line: line) }
    }
    private static func asColorArray(_ v: FluxValue, _ line: Int) throws -> [DashColor] {
        guard case .array(let box) = v else { throw FluxVMError.runtimeError(line: line, message: "期望 [DashColor] 数组") }
        return try box.elements.map { try asColor($0, line) }
    }

    private static func asFontWeight(_ v: FluxValue, _ line: Int) throws -> DashFontWeight {
        if case .hostEnum(_, let c) = v, let e = DashFontWeight(rawValue: c) { return e }
        throw FluxVMError.runtimeError(line: line, message: "期望 DashFontWeight 枚举")
    }
    private static func asFontDesign(_ v: FluxValue, _ line: Int) throws -> DashFontDesign {
        if case .hostEnum(_, let c) = v, let e = DashFontDesign(rawValue: c) { return e }
        throw FluxVMError.runtimeError(line: line, message: "期望 DashFontDesign 枚举")
    }
    private static func asTextAlign(_ v: FluxValue, _ line: Int) throws -> DashTextAlign {
        if case .hostEnum(_, let c) = v, let e = DashTextAlign(rawValue: c) { return e }
        throw FluxVMError.runtimeError(line: line, message: "期望 DashTextAlign 枚举")
    }
    private static func asLineCap(_ v: FluxValue, _ line: Int) throws -> DashLineCap {
        if case .hostEnum(_, let c) = v, let e = DashLineCap(rawValue: c) { return e }
        throw FluxVMError.runtimeError(line: line, message: "期望 DashLineCap 枚举")
    }
    private static func asLineJoin(_ v: FluxValue, _ line: Int) throws -> DashLineJoin {
        if case .hostEnum(_, let c) = v, let e = DashLineJoin(rawValue: c) { return e }
        throw FluxVMError.runtimeError(line: line, message: "期望 DashLineJoin 枚举")
    }
    private static func asUpperPolicy(_ v: FluxValue, _ line: Int) throws -> UpperLayoutPolicy {
        if case .hostEnum(_, let c) = v, let e = UpperLayoutPolicy(rawValue: c) { return e }
        throw FluxVMError.runtimeError(line: line, message: "期望 UpperLayoutPolicy 枚举")
    }
    private static func asNavFrameStyle(_ v: FluxValue, _ line: Int) throws -> NavFrameStyle {
        if case .hostEnum(_, let c) = v, let e = NavFrameStyle(rawValue: c) { return e }
        throw FluxVMError.runtimeError(line: line, message: "期望 NavFrameStyle 枚举")
    }
    private static func asMetricKind(_ v: FluxValue, _ line: Int) throws -> MetricKind {
        if case .hostEnum(_, let c) = v, let e = MetricKind(rawValue: c) { return e }
        throw FluxVMError.runtimeError(line: line, message: "期望 MetricKind 枚举")
    }
    private static func asManeuver(_ v: FluxValue, _ line: Int) throws -> NavigationManeuver {
        if case .hostEnum(_, let c) = v {
            switch c {
            case "straight": return .straight
            case "left": return .left
            case "right": return .right
            case "slightLeft": return .slightLeft
            case "slightRight": return .slightRight
            case "sharpLeft": return .sharpLeft
            case "sharpRight": return .sharpRight
            case "uTurn": return .uTurn
            case "roundabout": return .roundabout
            case "arrive": return .arrive
            case "unknown": return .unknown
            default: break
            }
        }
        throw FluxVMError.runtimeError(line: line, message: "期望 NavigationManeuver 枚举")
    }

    private static func telemetrySourceCaseName(_ s: TelemetrySource) -> String {
        switch s {
        case .demo: return "demo"
        case .gpsIMU: return "gpsIMU"
        case .vehicleBLE: return "vehicleBLE"
        case .externalController: return "externalController"
        }
    }
    private static func batterySourceCaseName(_ s: BatterySourceKind) -> String {
        switch s {
        case .none: return "none"
        case .demo: return "demo"
        case .vehicleBLE: return "vehicleBLE"
        case .smartBMS: return "smartBMS"
        case .xiaohaBLE: return "xiaohaBLE"
        case .voltageEstimated: return "voltageEstimated"
        }
    }
    private static func gearSourceCaseName(_ s: VehicleGearSource) -> String {
        switch s {
        case .none: return "none"
        case .ninebotBLE: return "ninebotBLE"
        case .externalController: return "externalController"
        case .demo: return "demo"
        }
    }
    private static func maneuverCaseName(_ m: NavigationManeuver) -> String {
        switch m {
        case .straight: return "straight"
        case .left: return "left"
        case .right: return "right"
        case .slightLeft: return "slightLeft"
        case .slightRight: return "slightRight"
        case .sharpLeft: return "sharpLeft"
        case .sharpRight: return "sharpRight"
        case .uTurn: return "uTurn"
        case .roundabout: return "roundabout"
        case .arrive: return "arrive"
        case .unknown: return "unknown"
        }
    }
}
