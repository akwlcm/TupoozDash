// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Live instantiated `FluxProgram` holding its pre-evaluated top-level module globals
/// (so heavy static tables like 96-pose vector curves are computed once on load, not per frame).
public final class FluxModuleInstance: @unchecked Sendable {
    public let program: FluxProgram
    public let globals: [FluxValue]
    internal let structFieldLookup: [[String: Int]]
    private let execLock = NSLock()

    internal init(program: FluxProgram, globals: [FluxValue]) {
        self.program = program
        self.globals = globals
        self.structFieldLookup = program.structs.map { st in
            var map: [String: Int] = [:]
            for (idx, name) in st.fieldNames.enumerated() {
                map[name] = idx
            }
            return map
        }
    }

    internal func withExecutionLock<T>(_ body: () throws -> T) rethrows -> T {
        execLock.lock()
        defer { execLock.unlock() }
        return try body()
    }
}

/// Thin `DashCanvas` proxy enforcing per-frame draw call limits, balanced `save()`/`restore()` depth,
/// and isolated `__hot__/<installId>/<spriteName>` sprite key scoping.
public final class ScopedHotDashCanvas: DashCanvas {
    private let base: DashCanvas
    private let installId: String
    private let maxDrawCalls: Int
    public private(set) var drawCallCount: Int = 0
    public private(set) var saveDepth: Int = 0
    public private(set) var hitDrawLimit: Bool = false

    public init(base: DashCanvas, installId: String, maxDrawCalls: Int = FluxRuntime.maxDrawCallsPerFrame) {
        self.base = base
        self.installId = installId
        self.maxDrawCalls = maxDrawCalls
    }

    public var screen: DashScreenProfile { base.screen }
    public var hasCustomWallpaper: Bool { base.hasCustomWallpaper }

    private func recordDrawCall() -> Bool {
        drawCallCount += 1
        if drawCallCount > maxDrawCalls {
            hitDrawLimit = true
            return false
        }
        return true
    }

    public func unwindRemainingSaves() {
        while saveDepth > 0 {
            base.restore()
            saveDepth -= 1
        }
    }

    public func save() {
        saveDepth += 1
        base.save()
    }

    public func restore() {
        guard saveDepth > 0 else { return }
        saveDepth -= 1
        base.restore()
    }

    public func translate(dx: Double, dy: Double) { base.translate(dx: dx, dy: dy) }
    public func scale(sx: Double, sy: Double) { base.scale(sx: sx, sy: sy) }
    public func clipRect(rect: DashRect) { base.clipRect(rect: rect) }
    public func clipPath(path: DashPath, evenOdd: Bool) { base.clipPath(path: path, evenOdd: evenOdd) }
    public func clipStrokedPath(path: DashPath, lineWidth: Double, cap: DashLineCap, join: DashLineJoin) {
        base.clipStrokedPath(path: path, lineWidth: lineWidth, cap: cap, join: join)
    }
    public func clipOutKeepouts() { base.clipOutKeepouts() }
    public func clipOutNinebotKeepouts() { base.clipOutNinebotKeepouts() }
    public func setShadow(blur: Double, color: DashColor) { base.setShadow(blur: blur, color: color) }
    public func clearShadow() { base.clearShadow() }
    public func setFontDesign(design: DashFontDesign) { base.setFontDesign(design: design) }

    public func fillRect(rect: DashRect, color: DashColor) {
        guard recordDrawCall() else { return }
        base.fillRect(rect: rect, color: color)
    }
    public func fillPath(path: DashPath, color: DashColor) {
        guard recordDrawCall() else { return }
        base.fillPath(path: path, color: color)
    }
    public func strokePath(path: DashPath, color: DashColor, lineWidth: Double, cap: DashLineCap, join: DashLineJoin, dash: [Double]?) {
        guard recordDrawCall() else { return }
        base.strokePath(path: path, color: color, lineWidth: lineWidth, cap: cap, join: join, dash: dash)
    }
    public func fillCircle(cx: Double, cy: Double, radius: Double, color: DashColor) {
        guard recordDrawCall() else { return }
        base.fillCircle(cx: cx, cy: cy, radius: radius, color: color)
    }
    public func drawLine(x1: Double, y1: Double, x2: Double, y2: Double, color: DashColor, width: Double, cap: DashLineCap) {
        guard recordDrawCall() else { return }
        base.drawLine(x1: x1, y1: y1, x2: x2, y2: y2, color: color, width: width, cap: cap)
    }
    public func drawArc(cx: Double, cy: Double, radius: Double, startDeg: Double, endDeg: Double, color: DashColor, lineWidth: Double, cap: DashLineCap) {
        guard recordDrawCall() else { return }
        base.drawArc(cx: cx, cy: cy, radius: radius, startDeg: startDeg, endDeg: endDeg, color: color, lineWidth: lineWidth, cap: cap)
    }
    public func drawPill(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {
        guard recordDrawCall() else { return }
        base.drawPill(rect: rect, fill: fill, stroke: stroke, radius: radius)
    }
    public func drawSolidCard(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) {
        guard recordDrawCall() else { return }
        base.drawSolidCard(rect: rect, fill: fill, stroke: stroke, radius: radius)
    }
    public func drawGlassCard(rect: DashRect) {
        guard recordDrawCall() else { return }
        base.drawGlassCard(rect: rect)
    }
    public func fillLinearGradient(rect: DashRect, x1: Double, y1: Double, x2: Double, y2: Double, colors: [DashColor], locations: [Double]?) {
        guard recordDrawCall() else { return }
        base.fillLinearGradient(rect: rect, x1: x1, y1: y1, x2: x2, y2: y2, colors: colors, locations: locations)
    }
    public func drawRadialGlow(cx: Double, cy: Double, radius: Double, innerColor: DashColor, outerColor: DashColor) {
        guard recordDrawCall() else { return }
        base.drawRadialGlow(cx: cx, cy: cy, radius: radius, innerColor: innerColor, outerColor: outerColor)
    }
    public func drawRadialGradient(cx: Double, cy: Double, radius: Double, colors: [DashColor], locations: [Double]) {
        guard recordDrawCall() else { return }
        base.drawRadialGradient(cx: cx, cy: cy, radius: radius, colors: colors, locations: locations)
    }
    public func drawText(
        text: String, x: Double, y: Double, size: Double, weight: DashFontWeight, color: DashColor,
        align: DashTextAlign, monoDigits: Bool, glowColor: DashColor?, skew: Double, kern: Double,
        strokeColor: DashColor?, strokeWidthPercent: Double
    ) {
        guard recordDrawCall() else { return }
        base.drawText(
            text: text, x: x, y: y, size: size, weight: weight, color: color, align: align,
            monoDigits: monoDigits, glowColor: glowColor, skew: skew, kern: kern,
            strokeColor: strokeColor, strokeWidthPercent: strokeWidthPercent
        )
    }
    public func drawGradientText(
        text: String, x: Double, y: Double, size: Double, colors: [DashColor], glowColor: DashColor,
        skew: Double, align: DashTextAlign, kern: Double, horizontal: Bool
    ) {
        guard recordDrawCall() else { return }
        base.drawGradientText(
            text: text, x: x, y: y, size: size, colors: colors, glowColor: glowColor,
            skew: skew, align: align, kern: kern, horizontal: horizontal
        )
    }
    public func drawImage(
        name: String, cx: Double, cy: Double, width: Double, height: Double,
        anchorX: Double, anchorY: Double, rotationDeg: Double,
        scaleX: Double, scaleY: Double, alpha: Double, additive: Bool
    ) {
        guard recordDrawCall() else { return }
        let scopedName: String
        if name == "__nav_map_backdrop" || installId.isEmpty {
            scopedName = name
        } else {
            scopedName = "__hot__/\(installId)/\(name)"
        }
        base.drawImage(
            name: scopedName, cx: cx, cy: cy, width: width, height: height,
            anchorX: anchorX, anchorY: anchorY, rotationDeg: rotationDeg,
            scaleX: scaleX, scaleY: scaleY, alpha: alpha, additive: additive
        )
    }
    public func drawCustomWallpaper(rect: DashRect) {
        guard recordDrawCall() else { return }
        base.drawCustomWallpaper(rect: rect)
    }
}

/// Sandboxed FluxVM evaluator with instruction fuel, wall-clock deadline, recursion cap,
/// array cap, canvas save-depth unwinding, and fail-safe riding HUD rendering.
public enum FluxRuntime {
    public static let moduleInitInstructionLimit: Int = 120_000_000
    public static let moduleInitTimeoutSeconds: Double = 15.0
    public static let frameInstructionLimit: Int = 600_000
    public static let frameTimeoutSeconds: Double = 0.25
    public static let maxCallDepth: Int = 32
    public static let maxDrawCallsPerFrame: Int = 8_192
    public static let maxArrayElements: Int = 131_072

    public static func instantiate(
        program: FluxProgram,
        instructionLimit: Int = moduleInitInstructionLimit,
        timeoutSeconds: Double = moduleInitTimeoutSeconds
    ) throws -> FluxModuleInstance {
        var globals = [FluxValue](repeating: .null, count: program.globals.count)
        let lookup = program.structs.map { st -> [String: Int] in
            var m: [String: Int] = [:]
            for (i, n) in st.fieldNames.enumerated() { m[n] = i }
            return m
        }
        let vm = Evaluator(
            program: program,
            globals: globals,
            structFieldLookup: lookup,
            instructionLimit: instructionLimit,
            timeoutSeconds: timeoutSeconds,
            phase: "主题初始化"
        )
        for g in program.globals {
            if let initExpr = g.initExpr {
                let val = try vm.evalExpr(initExpr, base: 0)
                vm.globals[g.slot] = val.copyForValueSemantics()
            }
        }
        globals = vm.globals
        return FluxModuleInstance(program: program, globals: globals)
    }

    /// Executes the theme's main entry point inside the sandbox.
    /// On runtime fault, unwinds canvas save state, renders a clean fail-safe digital speed HUD,
    /// and returns the caught `FluxVMError` (never throws/crashes the video casting thread).
    @discardableResult
    public static func renderTheme(
        instance: FluxModuleInstance,
        installId: String,
        canvas: DashCanvas,
        powerFX: PowerFXState,
        reactiveFX: ReactiveThemeState,
        snapshot: TelemetrySnapshot,
        instructionLimit: Int = frameInstructionLimit
    ) -> FluxVMError? {
        let scoped = ScopedHotDashCanvas(base: canvas, installId: installId)
        let err: FluxVMError? = instance.withExecutionLock {
            let vm = Evaluator(
                program: instance.program,
                globals: instance.globals,
                structFieldLookup: instance.structFieldLookup,
                instructionLimit: instructionLimit,
                timeoutSeconds: frameTimeoutSeconds,
                phase: "主题绘制"
            )
            do {
                _ = try vm.invokeFunction(
                    funcId: instance.program.entryFunctionId,
                    args: [
                        .hostObj(.canvas(scoped)),
                        .hostObj(.powerFXState(powerFX)),
                        .hostObj(.reactiveState(reactiveFX)),
                        .hostObj(.telemetry(snapshot))
                    ]
                )
                if scoped.hitDrawLimit {
                    throw FluxVMError.drawCallLimitExceeded(limit: maxDrawCallsPerFrame)
                }
                return nil
            } catch let vmErr as FluxVMError {
                return vmErr
            } catch {
                return FluxVMError.runtimeError(line: 0, message: error.localizedDescription)
            }
        }

        scoped.unwindRemainingSaves()
        if let err {
            drawFailSafeSpeedHUD(canvas: canvas, snapshot: snapshot, errorSummary: err.localizedDescription)
            return err
        }
        return nil
    }

    /// Executes the theme's optional custom `nitroEntry` inside the sandbox.
    @discardableResult
    public static func renderNitro(
        instance: FluxModuleInstance,
        installId: String,
        canvas: DashCanvas,
        ctx: NitroEffectContext,
        instructionLimit: Int = frameInstructionLimit
    ) -> FluxVMError? {
        guard let nitroId = instance.program.nitroFunctionId else { return nil }
        let scoped = ScopedHotDashCanvas(base: canvas, installId: installId)
        let err: FluxVMError? = instance.withExecutionLock {
            let vm = Evaluator(
                program: instance.program,
                globals: instance.globals,
                structFieldLookup: instance.structFieldLookup,
                instructionLimit: instructionLimit,
                timeoutSeconds: frameTimeoutSeconds,
                phase: "氮气特效绘制"
            )
            do {
                _ = try vm.invokeFunction(
                    funcId: nitroId,
                    args: [
                        .hostObj(.canvas(scoped)),
                        .hostObj(.nitroEffectContext(ctx))
                    ]
                )
                if scoped.hitDrawLimit {
                    throw FluxVMError.drawCallLimitExceeded(limit: maxDrawCallsPerFrame)
                }
                return nil
            } catch let vmErr as FluxVMError {
                return vmErr
            } catch {
                return FluxVMError.runtimeError(line: 0, message: error.localizedDescription)
            }
        }
        scoped.unwindRemainingSaves()
        return err
    }

    /// Minimal, high-legibility fail-safe riding HUD rendered when a third-party hot theme faults mid-frame.
    public static func drawFailSafeSpeedHUD(canvas: DashCanvas, snapshot: TelemetrySnapshot, errorSummary: String) {
        let sp = canvas.screen
        let m = computeScaleMetrics(screen: sp)
        canvas.fillRect(rect: DashRect(x: 0, y: 0, width: sp.width, height: sp.height), color: rgba(0, 0, 0))
        canvas.save()
        canvas.clipOutKeepouts()
        let speedText = dashboardSpeedText(snapshot)
        let cx = sp.width * 0.44
        let cy = sp.topInset + (sp.height - sp.topInset) * 0.48
        canvas.drawText(
            text: speedText,
            x: cx,
            y: cy - mHy(m, 14.0),
            size: mSp(m, 118.0),
            weight: .heavy,
            color: rgba(245, 248, 255),
            align: .center,
            monoDigits: true
        )
        canvas.drawText(
            text: "km/h",
            x: cx,
            y: cy + mHy(m, 48.0),
            size: mSp(m, 16.0),
            weight: .bold,
            color: rgba(56, 189, 248),
            align: .center
        )
        canvas.drawText(
            text: truncateLabel("热加载安全降级: \(errorSummary)", 34),
            x: sp.leftInset + mWx(m, 14.0),
            y: sp.height - sp.bottomInset - mHy(m, 22.0),
            size: mSp(m, 12.0),
            weight: .semibold,
            color: rgba(251, 191, 36),
            align: .left
        )
        canvas.restore()
    }

    // MARK: - Internal Evaluator

    private enum FlowControl {
        case none
        case breakLoop
        case continueLoop
        case returnValue(FluxValue)
    }

    private final class Evaluator {
        let program: FluxProgram
        var globals: [FluxValue]
        let structFieldLookup: [[String: Int]]
        let instructionLimit: Int
        let deadlineSec: Double
        let timeoutSeconds: Double
        let phase: String
        var instructions: Int = 0
        var callDepth: Int = 0
        var stack: [FluxValue] = [FluxValue](repeating: .null, count: 1024)
        var sp: Int = 0

        init(
            program: FluxProgram,
            globals: [FluxValue],
            structFieldLookup: [[String: Int]],
            instructionLimit: Int,
            timeoutSeconds: Double,
            phase: String
        ) {
            self.program = program
            self.globals = globals
            self.structFieldLookup = structFieldLookup
            self.instructionLimit = instructionLimit
            self.timeoutSeconds = timeoutSeconds
            self.deadlineSec = CFAbsoluteTimeGetCurrent() + timeoutSeconds
            self.phase = phase
        }

        @inline(__always)
        private func step() throws {
            instructions += 1
            if instructions > instructionLimit {
                throw FluxVMError.instructionLimitExceeded(limit: instructionLimit, phase: phase)
            }
            if (instructions & 0xFFFF) == 0 {
                if CFAbsoluteTimeGetCurrent() > deadlineSec {
                    throw FluxVMError.timeLimitExceeded(seconds: timeoutSeconds, phase: phase)
                }
            }
        }

        func invokeFunction(funcId: Int, args: [FluxValue]) throws -> FluxValue {
            callDepth += 1
            if callDepth > FluxRuntime.maxCallDepth {
                callDepth -= 1
                throw FluxVMError.callDepthExceeded(limit: FluxRuntime.maxCallDepth)
            }
            let fn = program.functions[funcId]
            let frameSize = max(fn.localCount, args.count)
            let base = sp
            let needed = base + frameSize
            if needed > stack.count {
                stack.append(contentsOf: repeatElement(.null, count: needed - stack.count + 256))
            }
            sp = needed
            for i in 0..<args.count {
                stack[base + i] = args[i].copyForValueSemantics()
            }
            for i in args.count..<frameSize {
                stack[base + i] = .null
            }
            defer {
                for i in base..<needed { stack[i] = .null }
                sp = base
                callDepth -= 1
            }

            let flow = try execBlock(fn.body, base: base)
            if case .returnValue(let val) = flow {
                return val
            }
            return .null
        }

        private func execBlock(_ stmts: [FluxResolvedStmt], base: Int) throws -> FlowControl {
            for stmt in stmts {
                let flow = try execStmt(stmt, base: base)
                switch flow {
                case .none: continue
                default: return flow
                }
            }
            return .none
        }

        private func execStmt(_ stmt: FluxResolvedStmt, base: Int) throws -> FlowControl {
            try step()
            switch stmt {
            case .initLocal(let slot, let expr):
                let v = try evalExpr(expr, base: base)
                stack[base + slot] = v.copyForValueSemantics()
                return .none

            case .assignLocal(let slot, let op, let expr, let line):
                let rhs = try evalExpr(expr, base: base)
                if op == .assign {
                    stack[base + slot] = rhs.copyForValueSemantics()
                } else {
                    stack[base + slot] = try applyAssignOp(op, cur: stack[base + slot], rhs: rhs, line: line)
                }
                return .none

            case .assignGlobal(let slot, let op, let expr, let line):
                let rhs = try evalExpr(expr, base: base)
                if op == .assign {
                    globals[slot] = rhs.copyForValueSemantics()
                } else {
                    globals[slot] = try applyAssignOp(op, cur: globals[slot], rhs: rhs, line: line)
                }
                return .none

            case .assignField(let recvExpr, let name, let fieldIndex, let op, let expr, let line):
                let recv = try evalExpr(recvExpr, base: base)
                let rhs = try evalExpr(expr, base: base)
                switch recv {
                case .instance(let box):
                    let idx: Int
                    if let f = fieldIndex {
                        idx = f
                    } else if let found = structFieldLookup[box.typeId][name] {
                        idx = found
                    } else {
                        throw FluxVMError.runtimeError(line: line, message: "结构体不包含属性 `.\(name)`")
                    }
                    if op == .assign {
                        box.fields[idx] = rhs.copyForValueSemantics()
                    } else {
                        box.fields[idx] = try applyAssignOp(op, cur: box.fields[idx], rhs: rhs, line: line)
                    }
                case .host(let _hb):
                    let h = _hb.object
                    let newVal: FluxValue
                    if op == .assign {
                        newVal = rhs
                    } else {
                        let cur = try FluxHostBindings.getHostProperty(h, name: name, line: line)
                        newVal = try applyAssignOp(op, cur: cur, rhs: rhs, line: line)
                    }
                    try FluxHostBindings.setHostProperty(h, name: name, value: newVal, line: line)
                default:
                    throw FluxVMError.runtimeError(line: line, message: "无法给非对象成员 `.\(name)` 赋值")
                }
                return .none

            case .assignIndex(let recvExpr, let idxExpr, let op, let expr, let line):
                let recv = try evalExpr(recvExpr, base: base)
                let idx = try evalExpr(idxExpr, base: base).asInt(line: line)
                let rhs = try evalExpr(expr, base: base)
                guard case .array(let box) = recv else {
                    throw FluxVMError.runtimeError(line: line, message: "下标赋值目标不是数组")
                }
                guard idx >= 0 && idx < box.elements.count else {
                    throw FluxVMError.runtimeError(line: line, message: "数组下标越界：\(idx)（长度 \(box.elements.count)）")
                }
                if op == .assign {
                    box.elements[idx] = rhs.copyForValueSemantics()
                } else {
                    box.elements[idx] = try applyAssignOp(op, cur: box.elements[idx], rhs: rhs, line: line)
                }
                return .none

            case .exprStmt(let expr):
                _ = try evalExpr(expr, base: base)
                return .none

            case .ifStmt(let conds, let thenBody, let elseBody):
                var matched = true
                for c in conds {
                    let v = try evalExpr(c.expr, base: base)
                    if let slot = c.localSlot {
                        if v.isNull {
                            matched = false
                            break
                        }
                        stack[base + slot] = v.copyForValueSemantics()
                    } else {
                        if case .bool(let b) = v {
                            if !b { matched = false; break }
                        } else {
                            matched = false; break
                        }
                    }
                }
                if matched {
                    return try execBlock(thenBody, base: base)
                } else if let elseBody {
                    return try execBlock(elseBody, base: base)
                }
                return .none

            case .guardStmt(let conds, let elseBody):
                for c in conds {
                    let v = try evalExpr(c.expr, base: base)
                    if let slot = c.localSlot {
                        if v.isNull {
                            return try execBlock(elseBody, base: base)
                        }
                        stack[base + slot] = v.copyForValueSemantics()
                    } else {
                        guard case .bool(true) = v else {
                            return try execBlock(elseBody, base: base)
                        }
                    }
                }
                return .none

            case .switchStmt(let subjectExpr, let cases):
                let subject = try evalExpr(subjectExpr, base: base)
                for c in cases {
                    if c.patterns.isEmpty {
                        return try execBlock(c.body, base: base)
                    }
                    var hit = false
                    for p in c.patterns {
                        let pv = try evalExpr(p, base: base)
                        if FluxValue.isEqual(subject, pv) {
                            hit = true
                            break
                        }
                    }
                    if hit {
                        let flow = try execBlock(c.body, base: base)
                        if case .breakLoop = flow { return .none }
                        return flow
                    }
                }
                return .none

            case .forRange(let varSlot, let startExpr, let endExpr, let inclusive, let body, let line):
                let sVal = try evalExpr(startExpr, base: base).asInt(line: line)
                let eVal = try evalExpr(endExpr, base: base).asInt(line: line)
                let upper = inclusive ? eVal : (eVal - 1)
                if sVal <= upper {
                    var i = sVal
                    while i <= upper {
                        try step()
                        stack[base + varSlot] = .int(i)
                        let flow = try execBlock(body, base: base)
                        switch flow {
                        case .none, .continueLoop: break
                        case .breakLoop: return .none
                        case .returnValue: return flow
                        }
                        if i == Int.max { break }
                        i += 1
                    }
                }
                return .none

            case .forEach(let varSlot, let iterExpr, let body, let line):
                let iterVal = try evalExpr(iterExpr, base: base)
                switch iterVal {
                case .array(let box):
                    let snapshot = box.elements
                    for elem in snapshot {
                        try step()
                        stack[base + varSlot] = elem.copyForValueSemantics()
                        let flow = try execBlock(body, base: base)
                        switch flow {
                        case .none, .continueLoop: break
                        case .breakLoop: return .none
                        case .returnValue: return flow
                        }
                    }
                case .string(let str):
                    for ch in str {
                        try step()
                        stack[base + varSlot] = .string(String(ch))
                        let flow = try execBlock(body, base: base)
                        switch flow {
                        case .none, .continueLoop: break
                        case .breakLoop: return .none
                        case .returnValue: return flow
                        }
                    }
                default:
                    throw FluxVMError.runtimeError(line: line, message: "for-in 仅支持遍历数组或字符串")
                }
                return .none

            case .whileStmt(let condExpr, let body):
                while true {
                    try step()
                    let cv = try evalExpr(condExpr, base: base)
                    guard case .bool(true) = cv else { break }
                    let flow = try execBlock(body, base: base)
                    switch flow {
                    case .none, .continueLoop: break
                    case .breakLoop: return .none
                    case .returnValue: return flow
                    }
                }
                return .none

            case .breakStmt: return .breakLoop
            case .continueStmt: return .continueLoop
            case .returnStmt(let expr):
                if let expr {
                    return .returnValue(try evalExpr(expr, base: base))
                }
                return .returnValue(.null)
            }
        }

        func evalExpr(_ expr: FluxResolvedExpr, base: Int) throws -> FluxValue {
            try step()
            switch expr {
            case .nilLit: return .null
            case .boolLit(let b): return .bool(b)
            case .intLit(let i): return .int(i)
            case .doubleLit(let d): return .double(d)
            case .stringLit(let s): return .string(s)
            case .hostEnum(let t, let c): return .hostEnum(t, c)
            case .userEnum(let tid, let c): return .userEnum(tid, c)
            case .hostConst(let hc): return FluxHostBindings.evalConstant(hc)
            case .loadLocal(let slot): return stack[base + slot]
            case .loadGlobal(let slot): return globals[slot]

            case .stringInterp(let parts):
                var out = ""
                for p in parts {
                    out += try evalExpr(p, base: base).stringify()
                }
                return .string(out)

            case .arrayLit(let items):
                if items.count > FluxRuntime.maxArrayElements {
                    throw FluxVMError.arraySizeLimitExceeded(limit: FluxRuntime.maxArrayElements)
                }
                var arr: [FluxValue] = []
                arr.reserveCapacity(items.count)
                for item in items {
                    arr.append(try evalExpr(item, base: base).copyForValueSemantics())
                }
                return .array(FluxArrayBox(arr))

            case .unary(let op, let inner, let line):
                let v = try evalExpr(inner, base: base)
                switch op {
                case .neg:
                    switch v {
                    case .int(let i): return .int(-i)
                    case .double(let d): return .double(-d)
                    default: throw FluxVMError.runtimeError(line: line, message: "一元负号仅支持数值")
                    }
                case .not:
                    return .bool(!(try v.asBool(line: line)))
                }

            case .binary(let op, let lhsExpr, let rhsExpr, let line):
                switch op {
                case .and:
                    let l = try evalExpr(lhsExpr, base: base).asBool(line: line)
                    if !l { return .bool(false) }
                    return .bool(try evalExpr(rhsExpr, base: base).asBool(line: line))
                case .or:
                    let l = try evalExpr(lhsExpr, base: base).asBool(line: line)
                    if l { return .bool(true) }
                    return .bool(try evalExpr(rhsExpr, base: base).asBool(line: line))
                case .nilCoalesce:
                    let l = try evalExpr(lhsExpr, base: base)
                    return l.isNull ? try evalExpr(rhsExpr, base: base) : l
                default:
                    let l = try evalExpr(lhsExpr, base: base)
                    let r = try evalExpr(rhsExpr, base: base)
                    return try evalBinary(op, l, r, line: line)
                }

            case .ternary(let cond, let t, let f):
                let c = try evalExpr(cond, base: base)
                if case .bool(true) = c {
                    return try evalExpr(t, base: base)
                }
                return try evalExpr(f, base: base)

            case .callUserFunc(let funcId, let argExprs, _):
                callDepth += 1
                if callDepth > FluxRuntime.maxCallDepth {
                    callDepth -= 1
                    throw FluxVMError.callDepthExceeded(limit: FluxRuntime.maxCallDepth)
                }
                let fn = program.functions[funcId]
                let frameSize = max(fn.localCount, argExprs.count)
                let nextBase = sp
                let needed = nextBase + frameSize
                if needed > stack.count {
                    stack.append(contentsOf: repeatElement(.null, count: needed - stack.count + 256))
                }
                sp = needed
                defer {
                    for i in nextBase..<needed { stack[i] = .null }
                    sp = nextBase
                    callDepth -= 1
                }
                for i in 0..<argExprs.count {
                    stack[nextBase + i] = try evalExpr(argExprs[i], base: base).copyForValueSemantics()
                }
                for i in argExprs.count..<frameSize {
                    stack[nextBase + i] = .null
                }
                let flow = try execBlock(fn.body, base: nextBase)
                if case .returnValue(let val) = flow { return val }
                return .null

            case .constructStruct(let structTypeId, let fieldExprs, _):
                let meta = program.structs[structTypeId]
                var fields: [FluxValue] = []
                fields.reserveCapacity(fieldExprs.count)
                for f in fieldExprs {
                    fields.append(try evalExpr(f, base: base).copyForValueSemantics())
                }
                return .instance(FluxInstanceBox(typeId: structTypeId, isClass: meta.isClass, fields: fields))

            case .callHostFunc(let hostFn, let argExprs, let line):
                var args: [FluxValue] = []
                args.reserveCapacity(argExprs.count)
                for a in argExprs {
                    args.append(try evalExpr(a, base: base))
                }
                return try FluxHostBindings.evalHostFunc(hostFn, args: args, line: line)

            case .callCanvasMethod(let recvExpr, let method, let argExprs, let line):
                let recv = try evalExpr(recvExpr, base: base)
                guard case .host(let _hb) = recv, case .canvas(let canvas) = _hb.object else {
                    throw FluxVMError.runtimeError(line: line, message: "期望 DashCanvas 接收者")
                }
                var args: [FluxValue] = []
                args.reserveCapacity(argExprs.count)
                for a in argExprs {
                    args.append(try evalExpr(a, base: base))
                }
                return try FluxHostBindings.evalCanvasMethod(canvas: canvas, method: method, args: args, line: line)

            case .callPathMethod(let recvExpr, let method, let argExprs, let line):
                let recv = try evalExpr(recvExpr, base: base)
                guard case .host(let _hb) = recv, case .path(let path) = _hb.object else {
                    throw FluxVMError.runtimeError(line: line, message: "期望 DashPath 接收者")
                }
                var args: [FluxValue] = []
                args.reserveCapacity(argExprs.count)
                for a in argExprs {
                    args.append(try evalExpr(a, base: base))
                }
                return try FluxHostBindings.evalPathMethod(path: path, method: method, args: args, line: line)

            case .callRectInsetBy(let recvExpr, let dxExpr, let dyExpr, let line):
                let recv = try evalExpr(recvExpr, base: base)
                guard case .host(let _hb) = recv, case .rect(let r) = _hb.object else {
                    throw FluxVMError.runtimeError(line: line, message: "insetBy 仅支持 DashRect")
                }
                let dx = try evalExpr(dxExpr, base: base).asDouble(line: line)
                let dy = try evalExpr(dyExpr, base: base).asDouble(line: line)
                return .hostObj(.rect(r.insetBy(dx: dx, dy: dy)))

            case .callArrayAppend(let slot, let isGlobal, let valExpr, let line):
                let target = isGlobal ? globals[slot] : stack[base + slot]
                guard case .array(let box) = target else {
                    throw FluxVMError.runtimeError(line: line, message: "append 仅支持数组变量")
                }
                if box.elements.count >= FluxRuntime.maxArrayElements {
                    throw FluxVMError.arraySizeLimitExceeded(limit: FluxRuntime.maxArrayElements)
                }
                let v = try evalExpr(valExpr, base: base).copyForValueSemantics()
                box.elements.append(v)
                return .null

            case .callArrayAppendExpr(let recvExpr, let valExpr, let line):
                let target = try evalExpr(recvExpr, base: base)
                guard case .array(let box) = target else {
                    throw FluxVMError.runtimeError(line: line, message: "append 仅支持数组")
                }
                if box.elements.count >= FluxRuntime.maxArrayElements {
                    throw FluxVMError.arraySizeLimitExceeded(limit: FluxRuntime.maxArrayElements)
                }
                let v = try evalExpr(valExpr, base: base).copyForValueSemantics()
                box.elements.append(v)
                return .null

            case .callContains(let recvExpr, let valExpr, let line):
                let recv = try evalExpr(recvExpr, base: base)
                let needle = try evalExpr(valExpr, base: base)
                switch recv {
                case .string(let s):
                    return .bool(s.contains(try needle.asString(line: line)))
                case .array(let box):
                    return .bool(box.elements.contains(where: { FluxValue.isEqual($0, needle) }))
                default:
                    throw FluxVMError.runtimeError(line: line, message: "contains 仅支持字符串或数组")
                }

            case .getField(let recvExpr, let name, let fieldIndex, let optional, let line):
                let recv = try evalExpr(recvExpr, base: base)
                if recv.isNull {
                    if optional { return .null }
                    throw FluxVMError.runtimeError(line: line, message: "尝试在 nil 上读取属性 `.\(name)`")
                }
                switch recv {
                case .array(let box):
                    if name == "count" { return .int(box.elements.count) }
                    if name == "isEmpty" { return .bool(box.elements.isEmpty) }
                    throw FluxVMError.runtimeError(line: line, message: "数组不支持属性 `.\(name)`")
                case .string(let s):
                    if name == "count" { return .int(s.count) }
                    if name == "isEmpty" { return .bool(s.isEmpty) }
                    throw FluxVMError.runtimeError(line: line, message: "字符串不支持属性 `.\(name)`")
                case .instance(let box):
                    if let fIdx = fieldIndex {
                        return box.fields[fIdx]
                    }
                    if let found = structFieldLookup[box.typeId][name] {
                        return box.fields[found]
                    }
                    if let compFn = program.structs[box.typeId].computedPropFuncs[name] {
                        return try invokeFunction(funcId: compFn, args: [recv])
                    }
                    throw FluxVMError.runtimeError(line: line, message: "结构体不包含属性 `.\(name)`")
                case .userEnum(let enumId, _):
                    if let compFn = program.enums[enumId].computedPropFuncs[name] {
                        return try invokeFunction(funcId: compFn, args: [recv])
                    }
                    throw FluxVMError.runtimeError(line: line, message: "枚举不包含属性 `.\(name)`")
                case .host(let _hb):
                    let h = _hb.object
                    return try FluxHostBindings.getHostProperty(h, name: name, line: line)
                default:
                    throw FluxVMError.runtimeError(line: line, message: "不支持在该值上访问属性 `.\(name)`")
                }

            case .getIndex(let recvExpr, let idxExpr, let line):
                let recv = try evalExpr(recvExpr, base: base)
                let idx = try evalExpr(idxExpr, base: base).asInt(line: line)
                guard case .array(let box) = recv else {
                    throw FluxVMError.runtimeError(line: line, message: "下标读取仅支持数组")
                }
                guard idx >= 0 && idx < box.elements.count else {
                    throw FluxVMError.runtimeError(line: line, message: "数组下标越界：\(idx)（长度 \(box.elements.count)）")
                }
                return box.elements[idx]
            }
        }

        private func applyAssignOp(_ op: FluxAssignOp, cur: FluxValue, rhs: FluxValue, line: Int) throws -> FluxValue {
            switch op {
            case .assign: return rhs.copyForValueSemantics()
            case .addAssign: return try evalBinary(.add, cur, rhs, line: line)
            case .subAssign: return try evalBinary(.sub, cur, rhs, line: line)
            case .mulAssign: return try evalBinary(.mul, cur, rhs, line: line)
            case .divAssign: return try evalBinary(.div, cur, rhs, line: line)
            }
        }

        private func evalBinary(_ op: FluxBinOp, _ l: FluxValue, _ r: FluxValue, line: Int) throws -> FluxValue {
            switch op {
            case .eq: return .bool(FluxValue.isEqual(l, r))
            case .notEq: return .bool(!FluxValue.isEqual(l, r))
            case .add:
                switch (l, r) {
                case (.int(let a), .int(let b)): return .int(a &+ b)
                case (.double(let a), .double(let b)): return .double(a + b)
                case (.int(let a), .double(let b)): return .double(Double(a) + b)
                case (.double(let a), .int(let b)): return .double(a + Double(b))
                case (.string(let a), .string(let b)): return .string(a + b)
                default: throw FluxVMError.runtimeError(line: line, message: "`+` 运算类型不匹配")
                }
            case .sub:
                switch (l, r) {
                case (.int(let a), .int(let b)): return .int(a &- b)
                case (.double(let a), .double(let b)): return .double(a - b)
                case (.int(let a), .double(let b)): return .double(Double(a) - b)
                case (.double(let a), .int(let b)): return .double(a - Double(b))
                default: throw FluxVMError.runtimeError(line: line, message: "`-` 运算类型不匹配")
                }
            case .mul:
                switch (l, r) {
                case (.int(let a), .int(let b)): return .int(a &* b)
                case (.double(let a), .double(let b)): return .double(a * b)
                case (.int(let a), .double(let b)): return .double(Double(a) * b)
                case (.double(let a), .int(let b)): return .double(a * Double(b))
                default: throw FluxVMError.runtimeError(line: line, message: "`*` 运算类型不匹配")
                }
            case .div:
                switch (l, r) {
                case (.int(let a), .int(let b)):
                    guard b != 0 else { throw FluxVMError.runtimeError(line: line, message: "整数除零错误") }
                    return .int(a / b)
                case (.double(let a), .double(let b)):
                    return .double(b == 0.0 ? 0.0 : (a / b))
                case (.int(let a), .double(let b)):
                    return .double(b == 0.0 ? 0.0 : (Double(a) / b))
                case (.double(let a), .int(let b)):
                    return .double(b == 0 ? 0.0 : (a / Double(b)))
                default: throw FluxVMError.runtimeError(line: line, message: "`/` 运算类型不匹配")
                }
            case .mod:
                let a = try l.asInt(line: line)
                let b = try r.asInt(line: line)
                guard b != 0 else { throw FluxVMError.runtimeError(line: line, message: "取模除零错误") }
                return .int(a % b)
            case .lt:
                switch (l, r) {
                case (.int(let a), .int(let b)): return .bool(a < b)
                case (.double(let a), .double(let b)): return .bool(a < b)
                case (.int(let a), .double(let b)): return .bool(Double(a) < b)
                case (.double(let a), .int(let b)): return .bool(a < Double(b))
                default: throw FluxVMError.runtimeError(line: line, message: "`<` 比较类型不匹配")
                }
            case .ltEq:
                switch (l, r) {
                case (.int(let a), .int(let b)): return .bool(a <= b)
                case (.double(let a), .double(let b)): return .bool(a <= b)
                case (.int(let a), .double(let b)): return .bool(Double(a) <= b)
                case (.double(let a), .int(let b)): return .bool(a <= Double(b))
                default: throw FluxVMError.runtimeError(line: line, message: "`<=` 比较类型不匹配")
                }
            case .gt:
                switch (l, r) {
                case (.int(let a), .int(let b)): return .bool(a > b)
                case (.double(let a), .double(let b)): return .bool(a > b)
                case (.int(let a), .double(let b)): return .bool(Double(a) > b)
                case (.double(let a), .int(let b)): return .bool(a > Double(b))
                default: throw FluxVMError.runtimeError(line: line, message: "`>` 比较类型不匹配")
                }
            case .gtEq:
                switch (l, r) {
                case (.int(let a), .int(let b)): return .bool(a >= b)
                case (.double(let a), .double(let b)): return .bool(a >= b)
                case (.int(let a), .double(let b)): return .bool(Double(a) >= b)
                case (.double(let a), .int(let b)): return .bool(a >= Double(b))
                default: throw FluxVMError.runtimeError(line: line, message: "`>=` 比较类型不匹配")
                }
            case .bitAnd:
                return .int((try l.asInt(line: line)) & (try r.asInt(line: line)))
            case .bitOr:
                return .int((try l.asInt(line: line)) | (try r.asInt(line: line)))
            case .bitXor:
                return .int((try l.asInt(line: line)) ^ (try r.asInt(line: line)))
            case .shl:
                return .int((try l.asInt(line: line)) << (try r.asInt(line: line)))
            case .shr:
                return .int((try l.asInt(line: line)) >> (try r.asInt(line: line)))
            case .and, .or, .nilCoalesce:
                return .null
            }
        }
    }
}
