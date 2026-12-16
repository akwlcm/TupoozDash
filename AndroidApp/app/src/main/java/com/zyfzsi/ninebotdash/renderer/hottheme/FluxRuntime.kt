// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.renderer.hottheme

import com.zyfzsi.ninebotdash.core.telemetry.TelemetrySnapshot
import com.zyfzsi.ninebotdash.renderer.*
import com.zyfzsi.ninebotdash.renderer.generated.*

class FluxModuleInstance internal constructor(
    val program: FluxProgram,
    val globals: Array<FluxValue>,
    internal val structFieldLookup: List<Map<String, Int>>
) {
    // Reusable per-instance VM value & host-arg stacks (guarded by synchronized(instance)).
    internal var valueStack: Array<FluxValue> = Array(2048) { FluxValue.Null }
    internal var argStack: Array<FluxValue> = Array(256) { FluxValue.Null }
}

/**
 * Thin [DashCanvas] proxy enforcing per-frame draw-call caps, balanced `save()`/`restore()` depth,
 * and isolated `__hot__/<installId>/<spriteName>` sprite namespace rewriting.
 */
class ScopedHotDashCanvas(
    private val base: DashCanvas,
    private val installId: String,
    private val maxDrawCalls: Int = FluxRuntime.MAX_DRAW_CALLS_PER_FRAME
) : DashCanvas {
    var drawCallCount: Int = 0
        private set
    var saveDepth: Int = 0
        private set
    var hitDrawLimit: Boolean = false
        private set

    override val screen: DashScreenProfile
        get() = base.screen

    override val hasCustomWallpaper: Boolean
        get() = base.hasCustomWallpaper

    private fun recordDrawCall(): Boolean {
        drawCallCount++
        if (drawCallCount > maxDrawCalls) {
            hitDrawLimit = true
            return false
        }
        return true
    }

    fun unwindRemainingSaves() {
        while (saveDepth > 0) {
            base.restore()
            saveDepth--
        }
    }

    override fun save() { saveDepth++; base.save() }
    override fun restore() { if (saveDepth > 0) { saveDepth--; base.restore() } }
    override fun translate(dx: Double, dy: Double) = base.translate(dx, dy)
    override fun scale(sx: Double, sy: Double) = base.scale(sx, sy)
    override fun clipRect(rect: DashRect) = base.clipRect(rect)
    override fun clipPath(path: DashPath, evenOdd: Boolean) = base.clipPath(path, evenOdd)
    override fun clipStrokedPath(path: DashPath, lineWidth: Double, cap: DashLineCap, join: DashLineJoin) =
        base.clipStrokedPath(path, lineWidth, cap, join)
    override fun clipOutKeepouts() = base.clipOutKeepouts()
    override fun clipOutNinebotKeepouts() = base.clipOutNinebotKeepouts()
    override fun setShadow(blur: Double, color: DashColor) = base.setShadow(blur, color)
    override fun clearShadow() = base.clearShadow()
    override fun setFontDesign(design: DashFontDesign) = base.setFontDesign(design)

    override fun fillRect(rect: DashRect, color: DashColor) { if (recordDrawCall()) base.fillRect(rect, color) }
    override fun fillPath(path: DashPath, color: DashColor) { if (recordDrawCall()) base.fillPath(path, color) }
    override fun strokePath(path: DashPath, color: DashColor, lineWidth: Double, cap: DashLineCap, join: DashLineJoin, dash: List<Double>?) {
        if (recordDrawCall()) base.strokePath(path, color, lineWidth, cap, join, dash)
    }
    override fun fillCircle(cx: Double, cy: Double, radius: Double, color: DashColor) { if (recordDrawCall()) base.fillCircle(cx, cy, radius, color) }
    override fun drawLine(x1: Double, y1: Double, x2: Double, y2: Double, color: DashColor, width: Double, cap: DashLineCap) {
        if (recordDrawCall()) base.drawLine(x1, y1, x2, y2, color, width, cap)
    }
    override fun drawArc(cx: Double, cy: Double, radius: Double, startDeg: Double, endDeg: Double, color: DashColor, lineWidth: Double, cap: DashLineCap) {
        if (recordDrawCall()) base.drawArc(cx, cy, radius, startDeg, endDeg, color, lineWidth, cap)
    }
    override fun drawPill(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) { if (recordDrawCall()) base.drawPill(rect, fill, stroke, radius) }
    override fun drawSolidCard(rect: DashRect, fill: DashColor, stroke: DashColor, radius: Double) { if (recordDrawCall()) base.drawSolidCard(rect, fill, stroke, radius) }
    override fun drawGlassCard(rect: DashRect) { if (recordDrawCall()) base.drawGlassCard(rect) }
    override fun fillLinearGradient(rect: DashRect, x1: Double, y1: Double, x2: Double, y2: Double, colors: List<DashColor>, locations: List<Double>?) {
        if (recordDrawCall()) base.fillLinearGradient(rect, x1, y1, x2, y2, colors, locations)
    }
    override fun drawRadialGlow(cx: Double, cy: Double, radius: Double, innerColor: DashColor, outerColor: DashColor) {
        if (recordDrawCall()) base.drawRadialGlow(cx, cy, radius, innerColor, outerColor)
    }
    override fun drawRadialGradient(cx: Double, cy: Double, radius: Double, colors: List<DashColor>, locations: List<Double>) {
        if (recordDrawCall()) base.drawRadialGradient(cx, cy, radius, colors, locations)
    }
    override fun drawText(
        text: String, x: Double, y: Double, size: Double, weight: DashFontWeight, color: DashColor,
        align: DashTextAlign, monoDigits: Boolean, glowColor: DashColor?, skew: Double, kern: Double,
        strokeColor: DashColor?, strokeWidthPercent: Double
    ) {
        if (recordDrawCall()) base.drawText(text, x, y, size, weight, color, align, monoDigits, glowColor, skew, kern, strokeColor, strokeWidthPercent)
    }
    override fun drawGradientText(
        text: String, x: Double, y: Double, size: Double, colors: List<DashColor>, glowColor: DashColor,
        skew: Double, align: DashTextAlign, kern: Double, horizontal: Boolean
    ) {
        if (recordDrawCall()) base.drawGradientText(text, x, y, size, colors, glowColor, skew, align, kern, horizontal)
    }
    override fun drawImage(
        name: String, cx: Double, cy: Double, width: Double, height: Double,
        anchorX: Double, anchorY: Double, rotationDeg: Double, scaleX: Double, scaleY: Double, alpha: Double, additive: Boolean
    ) {
        if (!recordDrawCall()) return
        val scopedName = if (name == "__nav_map_backdrop" || installId.isEmpty()) name else "__hot__/$installId/$name"
        base.drawImage(scopedName, cx, cy, width, height, anchorX, anchorY, rotationDeg, scaleX, scaleY, alpha, additive)
    }
    override fun drawCustomWallpaper(rect: DashRect) { if (recordDrawCall()) base.drawCustomWallpaper(rect) }
}

object FluxRuntime {
    const val MODULE_INIT_INSTRUCTION_LIMIT = 120_000_000
    const val MODULE_INIT_TIMEOUT_MS = 15_000L
    const val FRAME_INSTRUCTION_LIMIT = 600_000
    const val FRAME_TIMEOUT_MS = 250L
    const val MAX_CALL_DEPTH = 32
    const val MAX_DRAW_CALLS_PER_FRAME = 8_192
    const val MAX_ARRAY_ELEMENTS = 131_072

    private const val FLOW_NONE = 0
    private const val FLOW_BREAK = 1
    private const val FLOW_CONTINUE = 2
    private const val FLOW_RETURN = 3

    fun instantiate(
        program: FluxProgram,
        instructionLimit: Int = MODULE_INIT_INSTRUCTION_LIMIT,
        timeoutMs: Long = MODULE_INIT_TIMEOUT_MS
    ): FluxModuleInstance {
        val globals = Array<FluxValue>(program.globals.size) { FluxValue.Null }
        val lookup = program.structs.map { st -> st.fieldNames.withIndex().associate { it.value to it.index } }
        val inst = FluxModuleInstance(program, globals, lookup)
        val vm = Evaluator(inst, instructionLimit, timeoutMs, "主题初始化", mutateGlobalsInPlace = true)
        for (i in 0 until program.globals.size) {
            val g = program.globals[i]
            if (g.initExpr != null) {
                globals[g.slot] = vm.evalExpr(g.initExpr, 0).copyForValueSemantics()
            }
        }
        return inst
    }

    fun renderTheme(
        instance: FluxModuleInstance,
        installId: String,
        canvas: DashCanvas,
        powerFX: PowerFXState,
        reactiveFX: ReactiveThemeState,
        snapshot: TelemetrySnapshot,
        instructionLimit: Int = FRAME_INSTRUCTION_LIMIT
    ): FluxVMException? {
        val scoped = ScopedHotDashCanvas(canvas, installId)
        val err: FluxVMException? = synchronized(instance) {
            val vm = Evaluator(instance, instructionLimit, FRAME_TIMEOUT_MS, "主题绘制")
            try {
                vm.invokeEntry4(
                    instance.program.entryFunctionId,
                    FluxValue.HostVal(scoped),
                    FluxValue.HostVal(powerFX),
                    FluxValue.HostVal(reactiveFX),
                    FluxValue.HostVal(snapshot)
                )
                if (scoped.hitDrawLimit) {
                    throw FluxVMException(FluxVMException.Kind.DRAW_CALL_LIMIT, "单帧画布绘制调用次数超出上限（$MAX_DRAW_CALLS_PER_FRAME 次）")
                }
                null
            } catch (e: FluxVMException) {
                e
            } catch (t: Throwable) {
                FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, t.message ?: t.javaClass.simpleName)
            }
        }
        scoped.unwindRemainingSaves()
        if (err != null) {
            drawFailSafeSpeedHUD(canvas, snapshot, err.message)
            return err
        }
        return null
    }

    fun renderNitro(
        instance: FluxModuleInstance,
        installId: String,
        canvas: DashCanvas,
        ctx: NitroEffectContext,
        instructionLimit: Int = FRAME_INSTRUCTION_LIMIT
    ): FluxVMException? {
        val nitroId = instance.program.nitroFunctionId ?: return null
        val scoped = ScopedHotDashCanvas(canvas, installId)
        val err: FluxVMException? = synchronized(instance) {
            val vm = Evaluator(instance, instructionLimit, FRAME_TIMEOUT_MS, "氮气特效绘制")
            try {
                vm.invokeEntry2(nitroId, FluxValue.HostVal(scoped), FluxValue.HostVal(ctx))
                if (scoped.hitDrawLimit) {
                    throw FluxVMException(FluxVMException.Kind.DRAW_CALL_LIMIT, "单帧画布绘制调用次数超出上限（$MAX_DRAW_CALLS_PER_FRAME 次）")
                }
                null
            } catch (e: FluxVMException) {
                e
            } catch (t: Throwable) {
                FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, t.message ?: t.javaClass.simpleName)
            }
        }
        scoped.unwindRemainingSaves()
        return err
    }

    fun drawFailSafeSpeedHUD(canvas: DashCanvas, snapshot: TelemetrySnapshot, errorSummary: String) {
        val sp = canvas.screen
        val m = computeScaleMetrics(sp)
        canvas.fillRect(DashRect(0.0, 0.0, sp.width, sp.height), rgba(0.0, 0.0, 0.0))
        canvas.save()
        canvas.clipOutKeepouts()
        val speedText = dashboardSpeedText(snapshot)
        val cx = sp.width * 0.44
        val cy = sp.topInset + (sp.height - sp.topInset) * 0.48
        canvas.drawText(
            text = speedText, x = cx, y = cy - mHy(m, 14.0), size = mSp(m, 118.0),
            weight = DashFontWeight.HEAVY, color = rgba(245.0, 248.0, 255.0), align = DashTextAlign.CENTER, monoDigits = true
        )
        canvas.drawText(
            text = "km/h", x = cx, y = cy + mHy(m, 48.0), size = mSp(m, 16.0),
            weight = DashFontWeight.BOLD, color = rgba(56.0, 189.0, 248.0), align = DashTextAlign.CENTER
        )
        canvas.drawText(
            text = truncateLabel("热加载安全降级: $errorSummary", 34),
            x = sp.leftInset + mWx(m, 14.0), y = sp.height - sp.bottomInset - mHy(m, 22.0),
            size = mSp(m, 12.0), weight = DashFontWeight.SEMIBOLD, color = rgba(251.0, 191.0, 36.0), align = DashTextAlign.LEFT
        )
        canvas.restore()
    }

    private class Evaluator(
        private val instance: FluxModuleInstance,
        private val instructionLimit: Int,
        private val timeoutMs: Long,
        private val phase: String,
        mutateGlobalsInPlace: Boolean = false
    ) {
        private val program: FluxProgram = instance.program
        private var globals: Array<FluxValue> = instance.globals
        private var globalsOwned: Boolean = mutateGlobalsInPlace
        private val structFieldLookup: List<Map<String, Int>> = instance.structFieldLookup
        private val funcs: List<FluxCompiledFunc> = program.functions
        private val structs: List<FluxCompiledStruct> = program.structs
        private val enums: List<FluxCompiledEnum> = program.enums
        private var stack: Array<FluxValue> = instance.valueStack
        private var argStack: Array<FluxValue> = instance.argStack
        private var sp: Int = 0
        private var argSp: Int = 0
        private val deadlineNs = System.nanoTime() + timeoutMs * 1_000_000L
        private var instructions = 0
        private var callDepth = 0
        private var returnValue: FluxValue = FluxValue.Null

        private fun ensureStack(needed: Int) {
            if (needed <= stack.size) return
            var newSize = stack.size * 2
            while (newSize < needed) newSize *= 2
            val grown = Array<FluxValue>(newSize) { idx -> if (idx < stack.size) stack[idx] else FluxValue.Null }
            stack = grown
            instance.valueStack = grown
        }

        private fun ensureArgStack(needed: Int) {
            if (needed <= argStack.size) return
            var newSize = argStack.size * 2
            while (newSize < needed) newSize *= 2
            val grown = Array<FluxValue>(newSize) { idx -> if (idx < argStack.size) argStack[idx] else FluxValue.Null }
            argStack = grown
            instance.argStack = grown
        }

        private fun step() {
            instructions++
            if (instructions > instructionLimit) {
                throw FluxVMException(FluxVMException.Kind.INSTRUCTION_LIMIT, "${phase}指令数超出安全配额上限（$instructionLimit），疑似死循环已拦截")
            }
            if ((instructions and 0xFFFF) == 0 && System.nanoTime() > deadlineNs) {
                throw FluxVMException(FluxVMException.Kind.TIME_LIMIT, "${phase}耗时超出安全配额（${timeoutMs}ms），已安全中止")
            }
        }

        fun invokeEntry4(funcId: Int, a0: FluxValue, a1: FluxValue, a2: FluxValue, a3: FluxValue): FluxValue {
            val fn = funcs[funcId]
            val frameSize = maxOf(fn.localCount, 4)
            val base = sp
            ensureStack(base + frameSize)
            sp = base + frameSize
            stack[base] = a0
            stack[base + 1] = a1
            stack[base + 2] = a2
            stack[base + 3] = a3
            for (i in 4 until frameSize) stack[base + i] = FluxValue.Null
            return runFrame(fn, base, frameSize, base)
        }

        fun invokeEntry2(funcId: Int, a0: FluxValue, a1: FluxValue): FluxValue {
            val fn = funcs[funcId]
            val frameSize = maxOf(fn.localCount, 2)
            val base = sp
            ensureStack(base + frameSize)
            sp = base + frameSize
            stack[base] = a0
            stack[base + 1] = a1
            for (i in 2 until frameSize) stack[base + i] = FluxValue.Null
            return runFrame(fn, base, frameSize, base)
        }

        private fun invokeSingleArg(funcId: Int, arg0: FluxValue): FluxValue {
            val fn = funcs[funcId]
            val frameSize = maxOf(fn.localCount, 1)
            val base = sp
            ensureStack(base + frameSize)
            sp = base + frameSize
            stack[base] = arg0.copyForValueSemantics()
            for (i in 1 until frameSize) stack[base + i] = FluxValue.Null
            return runFrame(fn, base, frameSize, base)
        }

        private fun invokeUserCall(expr: FluxResolvedExpr.CallUserFunc, callerBase: Int): FluxValue {
            val fn = funcs[expr.funcId]
            val args = expr.args
            val argc = args.size
            val frameSize = maxOf(fn.localCount, argc)
            val savedSp = sp
            val calleeBase = savedSp
            ensureStack(calleeBase + frameSize)
            sp = calleeBase + frameSize
            try {
                for (i in 0 until argc) {
                    stack[calleeBase + i] = evalExpr(args[i], callerBase).copyForValueSemantics()
                }
                for (i in argc until frameSize) {
                    stack[calleeBase + i] = FluxValue.Null
                }
            } catch (t: Throwable) {
                for (i in calleeBase until calleeBase + frameSize) stack[i] = FluxValue.Null
                sp = savedSp
                throw t
            }
            return runFrame(fn, calleeBase, frameSize, savedSp)
        }

        private fun runFrame(fn: FluxCompiledFunc, base: Int, frameSize: Int, savedSp: Int): FluxValue {
            callDepth++
            if (callDepth > MAX_CALL_DEPTH) {
                callDepth--
                for (i in base until base + frameSize) stack[i] = FluxValue.Null
                sp = savedSp
                throw FluxVMException(FluxVMException.Kind.CALL_DEPTH, "函数递归调用深度超出上限（$MAX_CALL_DEPTH 层）")
            }
            try {
                val flow = execBlock(fn.body, base)
                val res = if (flow == FLOW_RETURN) returnValue else FluxValue.Null
                returnValue = FluxValue.Null
                return res
            } finally {
                callDepth--
                for (i in base until base + frameSize) stack[i] = FluxValue.Null
                sp = savedSp
            }
        }

        private fun execBlock(stmts: List<FluxResolvedStmt>, base: Int): Int {
            val n = stmts.size
            for (i in 0 until n) {
                val flow = execStmt(stmts[i], base)
                if (flow != FLOW_NONE) return flow
            }
            return FLOW_NONE
        }

        private fun execStmt(stmt: FluxResolvedStmt, base: Int): Int {
            step()
            when (stmt) {
                is FluxResolvedStmt.InitLocal -> {
                    stack[base + stmt.slot] = evalExpr(stmt.expr, base).copyForValueSemantics()
                }
                is FluxResolvedStmt.AssignLocal -> {
                    val idx = base + stmt.slot
                    if (stmt.op == FluxAssignOp.ASSIGN) {
                        stack[idx] = evalExpr(stmt.expr, base).copyForValueSemantics()
                    } else {
                        val cur = stack[idx]
                        if (cur is FluxValue.DoubleVal) {
                            val r = evalDouble(stmt.expr, base, stmt.line)
                            stack[idx] = when (stmt.op) {
                                FluxAssignOp.ADD_ASSIGN -> FluxValue.doubleOf(cur.v + r)
                                FluxAssignOp.SUB_ASSIGN -> FluxValue.doubleOf(cur.v - r)
                                FluxAssignOp.MUL_ASSIGN -> FluxValue.doubleOf(cur.v * r)
                                FluxAssignOp.DIV_ASSIGN -> FluxValue.doubleOf(if (r == 0.0) 0.0 else cur.v / r)
                                FluxAssignOp.ASSIGN -> cur
                            }
                        } else {
                            val rhs = evalExpr(stmt.expr, base)
                            stack[idx] = applyAssignOp(stmt.op, cur, rhs, stmt.line)
                        }
                    }
                }
                is FluxResolvedStmt.AssignGlobal -> {
                    val rhs = evalExpr(stmt.expr, base)
                    if (!globalsOwned) {
                        globals = instance.globals.copyOf()
                        globalsOwned = true
                    }
                    globals[stmt.slot] = if (stmt.op == FluxAssignOp.ASSIGN) rhs.copyForValueSemantics()
                    else applyAssignOp(stmt.op, globals[stmt.slot], rhs, stmt.line)
                }
                is FluxResolvedStmt.AssignField -> {
                    val recv = evalExpr(stmt.receiver, base)
                    val rhs = evalExpr(stmt.expr, base)
                    when (recv) {
                        is FluxValue.InstanceVal -> {
                            val idx = stmt.fieldIndex ?: structFieldLookup[recv.box.typeId][stmt.name]
                                ?: throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 ${stmt.line} 行运行错误：结构体不包含属性 .${stmt.name}")
                            recv.box.fields[idx] = if (stmt.op == FluxAssignOp.ASSIGN) rhs.copyForValueSemantics()
                            else applyAssignOp(stmt.op, recv.box.fields[idx], rhs, stmt.line)
                        }
                        is FluxValue.HostVal -> {
                            val newVal = if (stmt.op == FluxAssignOp.ASSIGN) rhs
                            else applyAssignOp(stmt.op, FluxHostBindings.getHostProperty(recv.obj, stmt.name, stmt.line), rhs, stmt.line)
                            FluxHostBindings.setHostProperty(recv.obj, stmt.name, newVal, stmt.line)
                        }
                        else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 ${stmt.line} 行运行错误：无法给非对象属性 .${stmt.name} 赋值")
                    }
                }
                is FluxResolvedStmt.AssignIndex -> {
                    val recv = evalExpr(stmt.receiver, base)
                    val idx = evalInt(stmt.index, base, stmt.line)
                    val rhs = evalExpr(stmt.expr, base)
                    val box = (recv as? FluxValue.ArrayVal)?.box
                        ?: throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 ${stmt.line} 行运行错误：下标赋值目标不是数组")
                    if (idx !in 0 until box.elements.size) {
                        throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 ${stmt.line} 行运行错误：数组下标越界 $idx")
                    }
                    box.elements[idx] = if (stmt.op == FluxAssignOp.ASSIGN) rhs.copyForValueSemantics()
                    else applyAssignOp(stmt.op, box.elements[idx], rhs, stmt.line)
                }
                is FluxResolvedStmt.ExprStmt -> evalExpr(stmt.expr, base)
                is FluxResolvedStmt.IfStmt -> {
                    var matched = true
                    val conds = stmt.conditions
                    val cn = conds.size
                    for (i in 0 until cn) {
                        val c = conds[i]
                        if (c.localSlot != null) {
                            val v = evalExpr(c.expr, base)
                            if (v.isNull) { matched = false; break }
                            stack[base + c.localSlot] = v.copyForValueSemantics()
                        } else if (!evalBool(c.expr, base)) {
                            matched = false; break
                        }
                    }
                    if (matched) return execBlock(stmt.thenBody, base)
                    if (stmt.elseBody != null) return execBlock(stmt.elseBody, base)
                }
                is FluxResolvedStmt.GuardStmt -> {
                    val conds = stmt.conditions
                    val cn = conds.size
                    for (i in 0 until cn) {
                        val c = conds[i]
                        if (c.localSlot != null) {
                            val v = evalExpr(c.expr, base)
                            if (v.isNull) return execBlock(stmt.elseBody, base)
                            stack[base + c.localSlot] = v.copyForValueSemantics()
                        } else if (!evalBool(c.expr, base)) {
                            return execBlock(stmt.elseBody, base)
                        }
                    }
                }
                is FluxResolvedStmt.SwitchStmt -> {
                    val subject = evalExpr(stmt.subject, base)
                    val cases = stmt.cases
                    val cn = cases.size
                    for (ci in 0 until cn) {
                        val c = cases[ci]
                        val pats = c.patterns
                        val pn = pats.size
                        if (pn == 0) return execBlock(c.body, base)
                        var hit = false
                        for (pi in 0 until pn) {
                            if (FluxValue.isEqual(subject, evalExpr(pats[pi], base))) {
                                hit = true
                                break
                            }
                        }
                        if (hit) {
                            val flow = execBlock(c.body, base)
                            return if (flow == FLOW_BREAK) FLOW_NONE else flow
                        }
                    }
                }
                is FluxResolvedStmt.ForRange -> {
                    val sVal = evalInt(stmt.start, base, stmt.line)
                    val eVal = evalInt(stmt.end, base, stmt.line)
                    val upper = if (stmt.inclusive) eVal else (eVal - 1)
                    val slotIdx = base + stmt.varSlot
                    val body = stmt.body
                    var i = sVal
                    while (i <= upper) {
                        step()
                        stack[slotIdx] = FluxValue.intOf(i)
                        val flow = execBlock(body, base)
                        if (flow == FLOW_BREAK) break
                        if (flow == FLOW_RETURN) return FLOW_RETURN
                        if (i == Int.MAX_VALUE) break
                        i++
                    }
                }
                is FluxResolvedStmt.ForEach -> {
                    val slotIdx = base + stmt.varSlot
                    val body = stmt.body
                    when (val iter = evalExpr(stmt.iterable, base)) {
                        is FluxValue.ArrayVal -> {
                            val elems = iter.box.elements
                            val n = elems.size
                            for (idx in 0 until n) {
                                step()
                                stack[slotIdx] = elems[idx].copyForValueSemantics()
                                val flow = execBlock(body, base)
                                if (flow == FLOW_BREAK) break
                                if (flow == FLOW_RETURN) return FLOW_RETURN
                            }
                        }
                        is FluxValue.StringVal -> {
                            val str = iter.v
                            val n = str.length
                            for (idx in 0 until n) {
                                step()
                                stack[slotIdx] = FluxValue.StringVal(str[idx].toString())
                                val flow = execBlock(body, base)
                                if (flow == FLOW_BREAK) break
                                if (flow == FLOW_RETURN) return FLOW_RETURN
                            }
                        }
                        else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 ${stmt.line} 行运行错误：for-in 仅支持遍历数组或字符串")
                    }
                }
                is FluxResolvedStmt.WhileStmt -> {
                    val cond = stmt.cond
                    val body = stmt.body
                    while (true) {
                        step()
                        if (!evalBool(cond, base)) break
                        val flow = execBlock(body, base)
                        if (flow == FLOW_BREAK) break
                        if (flow == FLOW_RETURN) return FLOW_RETURN
                    }
                }
                FluxResolvedStmt.BreakStmt -> return FLOW_BREAK
                FluxResolvedStmt.ContinueStmt -> return FLOW_CONTINUE
                is FluxResolvedStmt.ReturnStmt -> {
                    returnValue = if (stmt.expr != null) evalExpr(stmt.expr, base) else FluxValue.Null
                    return FLOW_RETURN
                }
            }
            return FLOW_NONE
        }

        // MARK: - Unboxed Primitive Evaluators (zero FluxValue heap allocation on hot paths)

        private fun isDoubleTypedExpr(e: FluxResolvedExpr, base: Int): Boolean = when (e) {
            is FluxResolvedExpr.DoubleLit -> true
            is FluxResolvedExpr.LoadLocal -> stack[base + e.slot] is FluxValue.DoubleVal
            is FluxResolvedExpr.LoadGlobal -> globals[e.slot] is FluxValue.DoubleVal
            is FluxResolvedExpr.HostConst -> e.constant == FluxHostConstant.DASH_WIDTH ||
                e.constant == FluxHostConstant.DASH_HEIGHT || e.constant == FluxHostConstant.DASH_PI
            is FluxResolvedExpr.CallHostFunc -> when (e.funcId) {
                FluxHostFunc.D_MIN, FluxHostFunc.D_MAX, FluxHostFunc.D_CLAMP, FluxHostFunc.D_LERP,
                FluxHostFunc.SMOOTHSTEP, FluxHostFunc.D_ABS, FluxHostFunc.D_SIN, FluxHostFunc.D_COS,
                FluxHostFunc.D_EXP, FluxHostFunc.D_REM, FluxHostFunc.CEIL_DOUBLE, FluxHostFunc.TO_DOUBLE,
                FluxHostFunc.HASH_UNIT, FluxHostFunc.M_PX, FluxHostFunc.M_WX, FluxHostFunc.M_HY,
                FluxHostFunc.M_SP, FluxHostFunc.M_LINE, FluxHostFunc.SLOT_X, FluxHostFunc.SLOT_Y,
                FluxHostFunc.REACTIVE_EXP_EASE, FluxHostFunc.SNAPSHOT_CLOCK_SEC -> true
                else -> false
            }
            is FluxResolvedExpr.Unary -> e.op == FluxUnaryOp.NEG && isDoubleTypedExpr(e.inner, base)
            is FluxResolvedExpr.Binary -> when (e.op) {
                FluxBinOp.ADD, FluxBinOp.SUB, FluxBinOp.MUL, FluxBinOp.DIV ->
                    isDoubleTypedExpr(e.lhs, base) || isDoubleTypedExpr(e.rhs, base)
                else -> false
            }
            else -> false
        }

        private fun evalDouble(expr: FluxResolvedExpr, base: Int, line: Int): Double {
            return when (expr) {
                is FluxResolvedExpr.DoubleLit -> { step(); expr.value }
                is FluxResolvedExpr.IntLit -> { step(); expr.value.toDouble() }
                is FluxResolvedExpr.LoadLocal -> { step(); stack[base + expr.slot].asDouble(line) }
                is FluxResolvedExpr.LoadGlobal -> { step(); globals[expr.slot].asDouble(line) }
                is FluxResolvedExpr.HostConst -> when (expr.constant) {
                    FluxHostConstant.DASH_WIDTH -> { step(); DASH_WIDTH }
                    FluxHostConstant.DASH_HEIGHT -> { step(); DASH_HEIGHT }
                    FluxHostConstant.DASH_PI -> { step(); DASH_PI }
                    else -> evalExpr(expr, base).asDouble(line)
                }
                is FluxResolvedExpr.Unary -> {
                    if (expr.op == FluxUnaryOp.NEG) {
                        step()
                        -evalDouble(expr.inner, base, expr.line)
                    } else {
                        evalExpr(expr, base).asDouble(line)
                    }
                }
                is FluxResolvedExpr.Binary -> when (expr.op) {
                    FluxBinOp.ADD -> { step(); evalDouble(expr.lhs, base, expr.line) + evalDouble(expr.rhs, base, expr.line) }
                    FluxBinOp.SUB -> { step(); evalDouble(expr.lhs, base, expr.line) - evalDouble(expr.rhs, base, expr.line) }
                    FluxBinOp.MUL -> { step(); evalDouble(expr.lhs, base, expr.line) * evalDouble(expr.rhs, base, expr.line) }
                    FluxBinOp.DIV -> {
                        if (isDoubleTypedExpr(expr.lhs, base) || isDoubleTypedExpr(expr.rhs, base)) {
                            step()
                            val a = evalDouble(expr.lhs, base, expr.line)
                            val b = evalDouble(expr.rhs, base, expr.line)
                            if (b == 0.0) 0.0 else a / b
                        } else {
                            evalExpr(expr, base).asDouble(line)
                        }
                    }
                    else -> evalExpr(expr, base).asDouble(line)
                }
                is FluxResolvedExpr.Ternary -> {
                    step()
                    if (evalBool(expr.cond, base)) evalDouble(expr.thenExpr, base, line)
                    else evalDouble(expr.elseExpr, base, line)
                }
                is FluxResolvedExpr.GetField -> {
                    if (expr.optional) {
                        evalExpr(expr, base).asDouble(line)
                    } else {
                        step()
                        val recv = evalExpr(expr.receiver, base)
                        when (recv) {
                            is FluxValue.HostVal -> FluxHostBindings.getHostDouble(recv.obj, expr.name, expr.line)
                            is FluxValue.InstanceVal -> {
                                val idx = expr.fieldIndex ?: structFieldLookup[recv.box.typeId][expr.name]
                                if (idx != null) recv.box.fields[idx].asDouble(line)
                                else {
                                    val compFn = structs[recv.box.typeId].computedPropFuncs[expr.name]
                                        ?: throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 ${expr.line} 行运行错误：结构体不包含属性 .${expr.name}")
                                    invokeSingleArg(compFn, recv).asDouble(line)
                                }
                            }
                            else -> evalGetFieldFallback(recv, expr).asDouble(line)
                        }
                    }
                }
                is FluxResolvedExpr.CallHostFunc -> evalHostFuncDouble(expr, base, line)
                else -> evalExpr(expr, base).asDouble(line)
            }
        }

        private fun evalHostFuncDouble(expr: FluxResolvedExpr.CallHostFunc, base: Int, line: Int): Double {
            val args = expr.args
            val ln = expr.line
            return when (expr.funcId) {
                FluxHostFunc.D_MIN -> { step(); dMin(evalDouble(args[0], base, ln), evalDouble(args[1], base, ln)) }
                FluxHostFunc.D_MAX -> { step(); dMax(evalDouble(args[0], base, ln), evalDouble(args[1], base, ln)) }
                FluxHostFunc.D_CLAMP -> { step(); dClamp(evalDouble(args[0], base, ln), evalDouble(args[1], base, ln), evalDouble(args[2], base, ln)) }
                FluxHostFunc.D_LERP -> { step(); dLerp(evalDouble(args[0], base, ln), evalDouble(args[1], base, ln), evalDouble(args[2], base, ln)) }
                FluxHostFunc.SMOOTHSTEP -> { step(); smoothstep(evalDouble(args[0], base, ln)) }
                FluxHostFunc.D_ABS -> { step(); dAbs(evalDouble(args[0], base, ln)) }
                FluxHostFunc.D_SIN -> { step(); dSin(evalDouble(args[0], base, ln)) }
                FluxHostFunc.D_COS -> { step(); dCos(evalDouble(args[0], base, ln)) }
                FluxHostFunc.D_EXP -> { step(); dExp(evalDouble(args[0], base, ln)) }
                FluxHostFunc.D_REM -> {
                    step()
                    val a = evalDouble(args[0], base, ln)
                    val b = evalDouble(args[1], base, ln)
                    if (b == 0.0) 0.0 else dRem(a, b)
                }
                FluxHostFunc.CEIL_DOUBLE -> { step(); ceilDouble(evalDouble(args[0], base, ln)) }
                FluxHostFunc.TO_DOUBLE -> { step(); evalDouble(args[0], base, ln) }
                FluxHostFunc.HASH_UNIT -> { step(); hashUnit(evalInt(args[0], base, ln), evalInt(args[1], base, ln)) }
                FluxHostFunc.M_PX -> { step(); mPx(FluxHostBindings.asMetrics(evalExpr(args[0], base), ln), evalDouble(args[1], base, ln)) }
                FluxHostFunc.M_WX -> { step(); mWx(FluxHostBindings.asMetrics(evalExpr(args[0], base), ln), evalDouble(args[1], base, ln)) }
                FluxHostFunc.M_HY -> { step(); mHy(FluxHostBindings.asMetrics(evalExpr(args[0], base), ln), evalDouble(args[1], base, ln)) }
                FluxHostFunc.M_SP -> { step(); mSp(FluxHostBindings.asMetrics(evalExpr(args[0], base), ln), evalDouble(args[1], base, ln)) }
                FluxHostFunc.M_LINE -> { step(); mLine(FluxHostBindings.asMetrics(evalExpr(args[0], base), ln), evalDouble(args[1], base, ln)) }
                FluxHostFunc.SLOT_X -> { step(); slotX(FluxHostBindings.asSlot(evalExpr(args[0], base), ln), evalDouble(args[1], base, ln)) }
                FluxHostFunc.SLOT_Y -> { step(); slotY(FluxHostBindings.asSlot(evalExpr(args[0], base), ln), evalDouble(args[1], base, ln)) }
                FluxHostFunc.REACTIVE_EXP_EASE -> {
                    step()
                    reactiveExpEase(evalDouble(args[0], base, ln), evalDouble(args[1], base, ln), evalDouble(args[2], base, ln), evalDouble(args[3], base, ln))
                }
                FluxHostFunc.ADAPTIVE_POWER_OUTPUT_SCALE -> { step(); adaptivePowerOutputScale(evalDouble(args[0], base, ln)) }
                FluxHostFunc.ADAPTIVE_POWER_REGEN_SCALE -> { step(); adaptivePowerRegenScale(evalDouble(args[0], base, ln)) }
                else -> evalExpr(expr, base).asDouble(line)
            }
        }

        private fun evalInt(expr: FluxResolvedExpr, base: Int, line: Int): Int {
            return when (expr) {
                is FluxResolvedExpr.IntLit -> { step(); expr.value }
                is FluxResolvedExpr.LoadLocal -> { step(); stack[base + expr.slot].asInt(line) }
                is FluxResolvedExpr.LoadGlobal -> { step(); globals[expr.slot].asInt(line) }
                is FluxResolvedExpr.CallHostFunc -> {
                    val args = expr.args
                    val ln = expr.line
                    when (expr.funcId) {
                        FluxHostFunc.I_MIN -> { step(); iMin(evalInt(args[0], base, ln), evalInt(args[1], base, ln)) }
                        FluxHostFunc.I_MAX -> { step(); iMax(evalInt(args[0], base, ln), evalInt(args[1], base, ln)) }
                        FluxHostFunc.I_CLAMP -> { step(); iClamp(evalInt(args[0], base, ln), evalInt(args[1], base, ln), evalInt(args[2], base, ln)) }
                        FluxHostFunc.ROUND_INT -> { step(); roundInt(evalDouble(args[0], base, ln)) }
                        FluxHostFunc.CEIL_INT -> { step(); ceilInt(evalDouble(args[0], base, ln)) }
                        FluxHostFunc.FLOOR_INT -> { step(); floorInt(evalDouble(args[0], base, ln)) }
                        FluxHostFunc.TO_INT -> { step(); evalInt(args[0], base, ln) }
                        FluxHostFunc.STR_LEN -> { step(); strLen(evalExpr(args[0], base).asString(ln)) }
                        else -> evalExpr(expr, base).asInt(line)
                    }
                }
                else -> evalExpr(expr, base).asInt(line)
            }
        }

        private fun evalBool(expr: FluxResolvedExpr, base: Int): Boolean {
            return when (expr) {
                is FluxResolvedExpr.BoolLit -> { step(); expr.value }
                is FluxResolvedExpr.LoadLocal -> {
                    step()
                    val v = stack[base + expr.slot]
                    v is FluxValue.BoolVal && v.v
                }
                is FluxResolvedExpr.Unary -> {
                    if (expr.op == FluxUnaryOp.NOT) {
                        step()
                        !evalExpr(expr.inner, base).asBool(expr.line)
                    } else {
                        val v = evalExpr(expr, base)
                        v is FluxValue.BoolVal && v.v
                    }
                }
                is FluxResolvedExpr.Binary -> when (expr.op) {
                    FluxBinOp.AND -> {
                        step()
                        evalBoolStrict(expr.lhs, base, expr.line) && evalBoolStrict(expr.rhs, base, expr.line)
                    }
                    FluxBinOp.OR -> {
                        step()
                        evalBoolStrict(expr.lhs, base, expr.line) || evalBoolStrict(expr.rhs, base, expr.line)
                    }
                    FluxBinOp.LT -> { step(); evalDouble(expr.lhs, base, expr.line) < evalDouble(expr.rhs, base, expr.line) }
                    FluxBinOp.LT_EQ -> { step(); evalDouble(expr.lhs, base, expr.line) <= evalDouble(expr.rhs, base, expr.line) }
                    FluxBinOp.GT -> { step(); evalDouble(expr.lhs, base, expr.line) > evalDouble(expr.rhs, base, expr.line) }
                    FluxBinOp.GT_EQ -> { step(); evalDouble(expr.lhs, base, expr.line) >= evalDouble(expr.rhs, base, expr.line) }
                    FluxBinOp.EQ -> { step(); FluxValue.isEqual(evalExpr(expr.lhs, base), evalExpr(expr.rhs, base)) }
                    FluxBinOp.NOT_EQ -> { step(); !FluxValue.isEqual(evalExpr(expr.lhs, base), evalExpr(expr.rhs, base)) }
                    else -> {
                        val v = evalExpr(expr, base)
                        v is FluxValue.BoolVal && v.v
                    }
                }
                is FluxResolvedExpr.Ternary -> {
                    step()
                    if (evalBool(expr.cond, base)) evalBool(expr.thenExpr, base) else evalBool(expr.elseExpr, base)
                }
                else -> {
                    val v = evalExpr(expr, base)
                    v is FluxValue.BoolVal && v.v
                }
            }
        }

        private fun evalBoolStrict(expr: FluxResolvedExpr, base: Int, line: Int): Boolean {
            return when (expr) {
                is FluxResolvedExpr.BoolLit -> { step(); expr.value }
                is FluxResolvedExpr.LoadLocal -> { step(); stack[base + expr.slot].asBool(line) }
                is FluxResolvedExpr.Unary -> {
                    if (expr.op == FluxUnaryOp.NOT) {
                        step()
                        !evalBoolStrict(expr.inner, base, expr.line)
                    } else {
                        evalExpr(expr, base).asBool(line)
                    }
                }
                is FluxResolvedExpr.Binary -> when (expr.op) {
                    FluxBinOp.AND -> { step(); evalBoolStrict(expr.lhs, base, expr.line) && evalBoolStrict(expr.rhs, base, expr.line) }
                    FluxBinOp.OR -> { step(); evalBoolStrict(expr.lhs, base, expr.line) || evalBoolStrict(expr.rhs, base, expr.line) }
                    FluxBinOp.LT -> { step(); evalDouble(expr.lhs, base, expr.line) < evalDouble(expr.rhs, base, expr.line) }
                    FluxBinOp.LT_EQ -> { step(); evalDouble(expr.lhs, base, expr.line) <= evalDouble(expr.rhs, base, expr.line) }
                    FluxBinOp.GT -> { step(); evalDouble(expr.lhs, base, expr.line) > evalDouble(expr.rhs, base, expr.line) }
                    FluxBinOp.GT_EQ -> { step(); evalDouble(expr.lhs, base, expr.line) >= evalDouble(expr.rhs, base, expr.line) }
                    FluxBinOp.EQ -> { step(); FluxValue.isEqual(evalExpr(expr.lhs, base), evalExpr(expr.rhs, base)) }
                    FluxBinOp.NOT_EQ -> { step(); !FluxValue.isEqual(evalExpr(expr.lhs, base), evalExpr(expr.rhs, base)) }
                    else -> evalExpr(expr, base).asBool(line)
                }
                else -> evalExpr(expr, base).asBool(line)
            }
        }

        // MARK: - General Expression Evaluator

        fun evalExpr(expr: FluxResolvedExpr, base: Int): FluxValue {
            step()
            return when (expr) {
                FluxResolvedExpr.NilLit -> FluxValue.Null
                is FluxResolvedExpr.BoolLit -> expr.boxed
                is FluxResolvedExpr.IntLit -> expr.boxed
                is FluxResolvedExpr.DoubleLit -> expr.boxed
                is FluxResolvedExpr.StringLit -> expr.boxed
                is FluxResolvedExpr.HostEnum -> expr.boxed
                is FluxResolvedExpr.UserEnum -> expr.boxed
                is FluxResolvedExpr.HostConst -> expr.boxed
                is FluxResolvedExpr.LoadLocal -> stack[base + expr.slot]
                is FluxResolvedExpr.LoadGlobal -> globals[expr.slot]
                is FluxResolvedExpr.StringInterp -> {
                    val sb = StringBuilder()
                    val parts = expr.parts
                    val n = parts.size
                    for (i in 0 until n) sb.append(evalExpr(parts[i], base).stringify())
                    FluxValue.StringVal(sb.toString())
                }
                is FluxResolvedExpr.ArrayLit -> {
                    val items = expr.items
                    val n = items.size
                    if (n > MAX_ARRAY_ELEMENTS) {
                        throw FluxVMException(FluxVMException.Kind.ARRAY_SIZE_LIMIT, "数组元素数量超出沙箱内存上限（$MAX_ARRAY_ELEMENTS）")
                    }
                    val list = ArrayList<FluxValue>(n)
                    for (i in 0 until n) list.add(evalExpr(items[i], base).copyForValueSemantics())
                    FluxValue.ArrayVal(FluxArrayBox(list))
                }
                is FluxResolvedExpr.Unary -> when (expr.op) {
                    FluxUnaryOp.NEG -> when (val v = evalExpr(expr.inner, base)) {
                        is FluxValue.IntVal -> FluxValue.intOf(-v.v)
                        is FluxValue.DoubleVal -> FluxValue.doubleOf(-v.v)
                        else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 ${expr.line} 行运行错误：一元负号仅支持数值")
                    }
                    FluxUnaryOp.NOT -> FluxValue.boolOf(!evalBoolStrict(expr.inner, base, expr.line))
                }
                is FluxResolvedExpr.Binary -> when (expr.op) {
                    FluxBinOp.AND -> FluxValue.boolOf(evalBoolStrict(expr.lhs, base, expr.line) && evalBoolStrict(expr.rhs, base, expr.line))
                    FluxBinOp.OR -> FluxValue.boolOf(evalBoolStrict(expr.lhs, base, expr.line) || evalBoolStrict(expr.rhs, base, expr.line))
                    FluxBinOp.NIL_COALESCE -> {
                        val l = evalExpr(expr.lhs, base)
                        if (l.isNull) evalExpr(expr.rhs, base) else l
                    }
                    FluxBinOp.LT -> FluxValue.boolOf(evalDouble(expr.lhs, base, expr.line) < evalDouble(expr.rhs, base, expr.line))
                    FluxBinOp.LT_EQ -> FluxValue.boolOf(evalDouble(expr.lhs, base, expr.line) <= evalDouble(expr.rhs, base, expr.line))
                    FluxBinOp.GT -> FluxValue.boolOf(evalDouble(expr.lhs, base, expr.line) > evalDouble(expr.rhs, base, expr.line))
                    FluxBinOp.GT_EQ -> FluxValue.boolOf(evalDouble(expr.lhs, base, expr.line) >= evalDouble(expr.rhs, base, expr.line))
                    FluxBinOp.EQ -> FluxValue.boolOf(FluxValue.isEqual(evalExpr(expr.lhs, base), evalExpr(expr.rhs, base)))
                    FluxBinOp.NOT_EQ -> FluxValue.boolOf(!FluxValue.isEqual(evalExpr(expr.lhs, base), evalExpr(expr.rhs, base)))
                    FluxBinOp.ADD -> {
                        if (isDoubleTypedExpr(expr.lhs, base) || isDoubleTypedExpr(expr.rhs, base)) {
                            FluxValue.doubleOf(evalDouble(expr.lhs, base, expr.line) + evalDouble(expr.rhs, base, expr.line))
                        } else {
                            evalBinary(expr.op, evalExpr(expr.lhs, base), evalExpr(expr.rhs, base), expr.line)
                        }
                    }
                    FluxBinOp.SUB -> {
                        if (isDoubleTypedExpr(expr.lhs, base) || isDoubleTypedExpr(expr.rhs, base)) {
                            FluxValue.doubleOf(evalDouble(expr.lhs, base, expr.line) - evalDouble(expr.rhs, base, expr.line))
                        } else {
                            evalBinary(expr.op, evalExpr(expr.lhs, base), evalExpr(expr.rhs, base), expr.line)
                        }
                    }
                    FluxBinOp.MUL -> {
                        if (isDoubleTypedExpr(expr.lhs, base) || isDoubleTypedExpr(expr.rhs, base)) {
                            FluxValue.doubleOf(evalDouble(expr.lhs, base, expr.line) * evalDouble(expr.rhs, base, expr.line))
                        } else {
                            evalBinary(expr.op, evalExpr(expr.lhs, base), evalExpr(expr.rhs, base), expr.line)
                        }
                    }
                    FluxBinOp.DIV -> {
                        if (isDoubleTypedExpr(expr.lhs, base) || isDoubleTypedExpr(expr.rhs, base)) {
                            val a = evalDouble(expr.lhs, base, expr.line)
                            val b = evalDouble(expr.rhs, base, expr.line)
                            FluxValue.doubleOf(if (b == 0.0) 0.0 else a / b)
                        } else {
                            evalBinary(expr.op, evalExpr(expr.lhs, base), evalExpr(expr.rhs, base), expr.line)
                        }
                    }
                    else -> evalBinary(expr.op, evalExpr(expr.lhs, base), evalExpr(expr.rhs, base), expr.line)
                }
                is FluxResolvedExpr.Ternary -> {
                    if (evalBool(expr.cond, base)) evalExpr(expr.thenExpr, base) else evalExpr(expr.elseExpr, base)
                }
                is FluxResolvedExpr.CallUserFunc -> invokeUserCall(expr, base)
                is FluxResolvedExpr.ConstructStruct -> {
                    val meta = structs[expr.structTypeId]
                    val fieldArgs = expr.fieldArgs
                    val n = fieldArgs.size
                    val fields = Array<FluxValue>(n) { i -> evalExpr(fieldArgs[i], base).copyForValueSemantics() }
                    FluxValue.InstanceVal(FluxInstanceBox(expr.structTypeId, meta.isClass, !meta.isClass && meta.hasMutableFields, fields))
                }
                is FluxResolvedExpr.CallHostFunc -> evalCallHostFunc(expr, base)
                is FluxResolvedExpr.CallCanvasMethod -> evalCallCanvasMethod(expr, base)
                is FluxResolvedExpr.CallPathMethod -> evalCallPathMethod(expr, base)
                is FluxResolvedExpr.CallRectInsetBy -> {
                    val recv = evalExpr(expr.receiver, base)
                    val rect = ((recv as? FluxValue.HostVal)?.obj as? DashRect)
                        ?: throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 ${expr.line} 行运行错误：insetBy 仅支持 DashRect")
                    FluxValue.HostVal(rect.insetBy(evalDouble(expr.dx, base, expr.line), evalDouble(expr.dy, base, expr.line)))
                }
                is FluxResolvedExpr.CallArrayAppend -> {
                    val target = if (expr.isGlobal) globals[expr.targetSlot] else stack[base + expr.targetSlot]
                    val box = (target as? FluxValue.ArrayVal)?.box
                        ?: throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 ${expr.line} 行运行错误：append 仅支持数组")
                    if (box.elements.size >= MAX_ARRAY_ELEMENTS) {
                        throw FluxVMException(FluxVMException.Kind.ARRAY_SIZE_LIMIT, "数组元素数量超出上限（$MAX_ARRAY_ELEMENTS）")
                    }
                    box.elements.add(evalExpr(expr.value, base).copyForValueSemantics())
                    FluxValue.Null
                }
                is FluxResolvedExpr.CallArrayAppendExpr -> {
                    val target = evalExpr(expr.receiver, base)
                    val box = (target as? FluxValue.ArrayVal)?.box
                        ?: throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 ${expr.line} 行运行错误：append 仅支持数组")
                    if (box.elements.size >= MAX_ARRAY_ELEMENTS) {
                        throw FluxVMException(FluxVMException.Kind.ARRAY_SIZE_LIMIT, "数组元素数量超出上限（$MAX_ARRAY_ELEMENTS）")
                    }
                    box.elements.add(evalExpr(expr.value, base).copyForValueSemantics())
                    FluxValue.Null
                }
                is FluxResolvedExpr.CallContains -> {
                    val recv = evalExpr(expr.receiver, base)
                    val needle = evalExpr(expr.value, base)
                    when (recv) {
                        is FluxValue.StringVal -> FluxValue.boolOf(recv.v.contains(needle.asString(expr.line)))
                        is FluxValue.ArrayVal -> {
                            val elems = recv.box.elements
                            var found = false
                            for (i in 0 until elems.size) {
                                if (FluxValue.isEqual(elems[i], needle)) { found = true; break }
                            }
                            FluxValue.boolOf(found)
                        }
                        else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 ${expr.line} 行运行错误：contains 仅支持字符串或数组")
                    }
                }
                is FluxResolvedExpr.GetField -> {
                    val recv = evalExpr(expr.receiver, base)
                    if (recv.isNull) {
                        if (expr.optional) return FluxValue.Null
                        throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 ${expr.line} 行运行错误：尝试在 nil 上读取属性 .${expr.name}")
                    }
                    when (recv) {
                        is FluxValue.InstanceVal -> {
                            val idx = expr.fieldIndex ?: structFieldLookup[recv.box.typeId][expr.name]
                            if (idx != null) recv.box.fields[idx]
                            else {
                                val compFn = structs[recv.box.typeId].computedPropFuncs[expr.name]
                                    ?: throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 ${expr.line} 行运行错误：结构体不包含属性 .${expr.name}")
                                invokeSingleArg(compFn, recv)
                            }
                        }
                        is FluxValue.HostVal -> FluxHostBindings.getHostProperty(recv.obj, expr.name, expr.line)
                        else -> evalGetFieldFallback(recv, expr)
                    }
                }
                is FluxResolvedExpr.GetIndex -> {
                    val recv = evalExpr(expr.receiver, base)
                    val idx = evalInt(expr.index, base, expr.line)
                    val box = (recv as? FluxValue.ArrayVal)?.box
                        ?: throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 ${expr.line} 行运行错误：下标读取仅支持数组")
                    if (idx !in 0 until box.elements.size) {
                        throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 ${expr.line} 行运行错误：数组下标越界 $idx")
                    }
                    box.elements[idx]
                }
            }
        }

        private fun evalGetFieldFallback(recv: FluxValue, expr: FluxResolvedExpr.GetField): FluxValue = when (recv) {
            is FluxValue.ArrayVal -> when (expr.name) {
                "count" -> FluxValue.intOf(recv.box.elements.size)
                "isEmpty" -> FluxValue.boolOf(recv.box.elements.isEmpty())
                else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 ${expr.line} 行运行错误：数组不支持属性 .${expr.name}")
            }
            is FluxValue.StringVal -> when (expr.name) {
                "count" -> FluxValue.intOf(recv.v.length)
                "isEmpty" -> FluxValue.boolOf(recv.v.isEmpty())
                else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 ${expr.line} 行运行错误：字符串不支持属性 .${expr.name}")
            }
            is FluxValue.UserEnumVal -> {
                val compFn = enums[recv.enumTypeId].computedPropFuncs[expr.name]
                    ?: throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 ${expr.line} 行运行错误：枚举不包含属性 .${expr.name}")
                invokeSingleArg(compFn, recv)
            }
            else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 ${expr.line} 行运行错误：不支持访问属性 .${expr.name}")
        }

        private fun evalCallPathMethod(expr: FluxResolvedExpr.CallPathMethod, base: Int): FluxValue {
            val recv = evalExpr(expr.receiver, base)
            val path = ((recv as? FluxValue.HostVal)?.obj as? DashPath)
                ?: throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 ${expr.line} 行运行错误：期望 DashPath 接收者")
            val args = expr.args
            val ln = expr.line
            when (expr.method) {
                FluxPathMethod.MOVE_TO -> path.moveTo(evalDouble(args[0], base, ln), evalDouble(args[1], base, ln))
                FluxPathMethod.LINE_TO -> path.lineTo(evalDouble(args[0], base, ln), evalDouble(args[1], base, ln))
                FluxPathMethod.QUAD_TO -> path.quadTo(
                    evalDouble(args[0], base, ln), evalDouble(args[1], base, ln),
                    evalDouble(args[2], base, ln), evalDouble(args[3], base, ln)
                )
                FluxPathMethod.ADD_RECT -> path.addRect(FluxHostBindings.asRect(evalExpr(args[0], base), ln))
                FluxPathMethod.ADD_ROUNDED_RECT -> path.addRoundedRect(FluxHostBindings.asRect(evalExpr(args[0], base), ln), evalDouble(args[1], base, ln))
                FluxPathMethod.ADD_PATH -> path.addPath(FluxHostBindings.asPath(evalExpr(args[0], base), ln))
                FluxPathMethod.CLOSE -> path.close()
            }
            return FluxValue.Null
        }

        private fun evalCallHostFunc(expr: FluxResolvedExpr.CallHostFunc, base: Int): FluxValue {
            val args = expr.args
            val ln = expr.line
            return when (expr.funcId) {
                // Zero-arg-list, unboxed hot math / color / geometry / metric functions
                FluxHostFunc.RGBA -> FluxValue.HostVal(rgba(evalDouble(args[0], base, ln), evalDouble(args[1], base, ln), evalDouble(args[2], base, ln), evalDouble(args[3], base, ln)))
                FluxHostFunc.WITH_ALPHA -> FluxValue.HostVal(withAlpha(FluxHostBindings.asColor(evalExpr(args[0], base), ln), evalDouble(args[1], base, ln)))
                FluxHostFunc.MIX_COLOR -> FluxValue.HostVal(mixColor(FluxHostBindings.asColor(evalExpr(args[0], base), ln), FluxHostBindings.asColor(evalExpr(args[1], base), ln), evalDouble(args[2], base, ln)))
                FluxHostFunc.LIGHTEN_COLOR -> FluxValue.HostVal(lightenColor(FluxHostBindings.asColor(evalExpr(args[0], base), ln), evalDouble(args[1], base, ln)))
                FluxHostFunc.D_MIN -> FluxValue.doubleOf(dMin(evalDouble(args[0], base, ln), evalDouble(args[1], base, ln)))
                FluxHostFunc.D_MAX -> FluxValue.doubleOf(dMax(evalDouble(args[0], base, ln), evalDouble(args[1], base, ln)))
                FluxHostFunc.D_CLAMP -> FluxValue.doubleOf(dClamp(evalDouble(args[0], base, ln), evalDouble(args[1], base, ln), evalDouble(args[2], base, ln)))
                FluxHostFunc.D_LERP -> FluxValue.doubleOf(dLerp(evalDouble(args[0], base, ln), evalDouble(args[1], base, ln), evalDouble(args[2], base, ln)))
                FluxHostFunc.SMOOTHSTEP -> FluxValue.doubleOf(smoothstep(evalDouble(args[0], base, ln)))
                FluxHostFunc.LERP_POINT -> FluxValue.HostVal(lerpPoint(FluxHostBindings.asPoint(evalExpr(args[0], base), ln), FluxHostBindings.asPoint(evalExpr(args[1], base), ln), evalDouble(args[2], base, ln)))
                FluxHostFunc.LERP_RECT -> FluxValue.HostVal(lerpRect(FluxHostBindings.asRect(evalExpr(args[0], base), ln), FluxHostBindings.asRect(evalExpr(args[1], base), ln), evalDouble(args[2], base, ln)))
                FluxHostFunc.D_ABS -> FluxValue.doubleOf(dAbs(evalDouble(args[0], base, ln)))
                FluxHostFunc.D_SIN -> FluxValue.doubleOf(dSin(evalDouble(args[0], base, ln)))
                FluxHostFunc.D_COS -> FluxValue.doubleOf(dCos(evalDouble(args[0], base, ln)))
                FluxHostFunc.D_EXP -> FluxValue.doubleOf(dExp(evalDouble(args[0], base, ln)))
                FluxHostFunc.D_REM -> {
                    val a = evalDouble(args[0], base, ln)
                    val b = evalDouble(args[1], base, ln)
                    FluxValue.doubleOf(if (b == 0.0) 0.0 else dRem(a, b))
                }
                FluxHostFunc.ROUND_INT -> FluxValue.intOf(roundInt(evalDouble(args[0], base, ln)))
                FluxHostFunc.CEIL_INT -> FluxValue.intOf(ceilInt(evalDouble(args[0], base, ln)))
                FluxHostFunc.CEIL_DOUBLE -> FluxValue.doubleOf(ceilDouble(evalDouble(args[0], base, ln)))
                FluxHostFunc.FLOOR_INT -> FluxValue.intOf(floorInt(evalDouble(args[0], base, ln)))
                FluxHostFunc.TO_DOUBLE -> FluxValue.doubleOf(evalDouble(args[0], base, ln))
                FluxHostFunc.TO_INT -> FluxValue.intOf(evalInt(args[0], base, ln))
                FluxHostFunc.I_MIN -> FluxValue.intOf(iMin(evalInt(args[0], base, ln), evalInt(args[1], base, ln)))
                FluxHostFunc.I_MAX -> FluxValue.intOf(iMax(evalInt(args[0], base, ln), evalInt(args[1], base, ln)))
                FluxHostFunc.I_CLAMP -> FluxValue.intOf(iClamp(evalInt(args[0], base, ln), evalInt(args[1], base, ln), evalInt(args[2], base, ln)))
                FluxHostFunc.HASH_UNIT -> FluxValue.doubleOf(hashUnit(evalInt(args[0], base, ln), evalInt(args[1], base, ln)))
                FluxHostFunc.M_PX -> FluxValue.doubleOf(mPx(FluxHostBindings.asMetrics(evalExpr(args[0], base), ln), evalDouble(args[1], base, ln)))
                FluxHostFunc.M_WX -> FluxValue.doubleOf(mWx(FluxHostBindings.asMetrics(evalExpr(args[0], base), ln), evalDouble(args[1], base, ln)))
                FluxHostFunc.M_HY -> FluxValue.doubleOf(mHy(FluxHostBindings.asMetrics(evalExpr(args[0], base), ln), evalDouble(args[1], base, ln)))
                FluxHostFunc.M_SP -> FluxValue.doubleOf(mSp(FluxHostBindings.asMetrics(evalExpr(args[0], base), ln), evalDouble(args[1], base, ln)))
                FluxHostFunc.M_LINE -> FluxValue.doubleOf(mLine(FluxHostBindings.asMetrics(evalExpr(args[0], base), ln), evalDouble(args[1], base, ln)))
                FluxHostFunc.MAKE_DASH_POINT -> FluxValue.HostVal(DashPoint(evalDouble(args[0], base, ln), evalDouble(args[1], base, ln)))
                FluxHostFunc.MAKE_DASH_RECT -> FluxValue.HostVal(DashRect(evalDouble(args[0], base, ln), evalDouble(args[1], base, ln), evalDouble(args[2], base, ln), evalDouble(args[3], base, ln)))
                FluxHostFunc.MAKE_DASH_COLOR -> FluxValue.HostVal(DashColor(evalDouble(args[0], base, ln), evalDouble(args[1], base, ln), evalDouble(args[2], base, ln), evalDouble(args[3], base, ln)))
                FluxHostFunc.MAKE_DASH_PATH -> FluxValue.HostVal(DashPath())
                FluxHostFunc.REACTIVE_EXP_EASE -> FluxValue.doubleOf(reactiveExpEase(evalDouble(args[0], base, ln), evalDouble(args[1], base, ln), evalDouble(args[2], base, ln), evalDouble(args[3], base, ln)))
                FluxHostFunc.SLOT_X -> FluxValue.doubleOf(slotX(FluxHostBindings.asSlot(evalExpr(args[0], base), ln), evalDouble(args[1], base, ln)))
                FluxHostFunc.SLOT_Y -> FluxValue.doubleOf(slotY(FluxHostBindings.asSlot(evalExpr(args[0], base), ln), evalDouble(args[1], base, ln)))
                else -> {
                    val argc = args.size
                    val off = argSp
                    ensureArgStack(off + argc)
                    argSp = off + argc
                    try {
                        for (i in 0 until argc) argStack[off + i] = evalExpr(args[i], base)
                        FluxHostBindings.evalHostFunc(expr.funcId, argStack, off, ln)
                    } finally {
                        for (i in off until off + argc) argStack[i] = FluxValue.Null
                        argSp = off
                    }
                }
            }
        }

        private fun evalCallCanvasMethod(expr: FluxResolvedExpr.CallCanvasMethod, base: Int): FluxValue {
            val recv = evalExpr(expr.receiver, base)
            val canvas = ((recv as? FluxValue.HostVal)?.obj as? DashCanvas)
                ?: throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 ${expr.line} 行运行错误：期望 DashCanvas 接收者")
            val args = expr.args
            val ln = expr.line
            when (expr.method) {
                FluxCanvasMethod.SAVE -> canvas.save()
                FluxCanvasMethod.RESTORE -> canvas.restore()
                FluxCanvasMethod.TRANSLATE -> canvas.translate(evalDouble(args[0], base, ln), evalDouble(args[1], base, ln))
                FluxCanvasMethod.SCALE -> canvas.scale(evalDouble(args[0], base, ln), evalDouble(args[1], base, ln))
                FluxCanvasMethod.CLIP_RECT -> canvas.clipRect(FluxHostBindings.asRect(evalExpr(args[0], base), ln))
                FluxCanvasMethod.CLIP_PATH -> canvas.clipPath(FluxHostBindings.asPath(evalExpr(args[0], base), ln), evalBoolStrict(args[1], base, ln))
                FluxCanvasMethod.CLIP_OUT_KEEPOUTS -> canvas.clipOutKeepouts()
                FluxCanvasMethod.CLIP_OUT_NINEBOT_KEEPOUTS -> canvas.clipOutNinebotKeepouts()
                FluxCanvasMethod.CLEAR_SHADOW -> canvas.clearShadow()
                FluxCanvasMethod.FILL_RECT -> canvas.fillRect(FluxHostBindings.asRect(evalExpr(args[0], base), ln), FluxHostBindings.asColor(evalExpr(args[1], base), ln))
                FluxCanvasMethod.FILL_PATH -> canvas.fillPath(FluxHostBindings.asPath(evalExpr(args[0], base), ln), FluxHostBindings.asColor(evalExpr(args[1], base), ln))
                FluxCanvasMethod.STROKE_PATH -> {
                    val path = FluxHostBindings.asPath(evalExpr(args[0], base), ln)
                    val color = FluxHostBindings.asColor(evalExpr(args[1], base), ln)
                    val lw = evalDouble(args[2], base, ln)
                    val cap = FluxHostBindings.asLineCap(evalExpr(args[3], base), ln)
                    val join = FluxHostBindings.asLineJoin(evalExpr(args[4], base), ln)
                    val dashV = evalExpr(args[5], base)
                    canvas.strokePath(path, color, lw, cap, join, if (dashV.isNull) null else FluxHostBindings.asDoubleList(dashV, ln))
                }
                FluxCanvasMethod.FILL_CIRCLE -> canvas.fillCircle(
                    evalDouble(args[0], base, ln), evalDouble(args[1], base, ln),
                    evalDouble(args[2], base, ln), FluxHostBindings.asColor(evalExpr(args[3], base), ln)
                )
                FluxCanvasMethod.DRAW_LINE -> canvas.drawLine(
                    evalDouble(args[0], base, ln), evalDouble(args[1], base, ln),
                    evalDouble(args[2], base, ln), evalDouble(args[3], base, ln),
                    FluxHostBindings.asColor(evalExpr(args[4], base), ln),
                    evalDouble(args[5], base, ln), FluxHostBindings.asLineCap(evalExpr(args[6], base), ln)
                )
                FluxCanvasMethod.DRAW_ARC -> canvas.drawArc(
                    evalDouble(args[0], base, ln), evalDouble(args[1], base, ln),
                    evalDouble(args[2], base, ln), evalDouble(args[3], base, ln),
                    evalDouble(args[4], base, ln), FluxHostBindings.asColor(evalExpr(args[5], base), ln),
                    evalDouble(args[6], base, ln), FluxHostBindings.asLineCap(evalExpr(args[7], base), ln)
                )
                FluxCanvasMethod.DRAW_PILL -> canvas.drawPill(
                    FluxHostBindings.asRect(evalExpr(args[0], base), ln),
                    FluxHostBindings.asColor(evalExpr(args[1], base), ln),
                    FluxHostBindings.asColor(evalExpr(args[2], base), ln),
                    evalDouble(args[3], base, ln)
                )
                FluxCanvasMethod.DRAW_SOLID_CARD -> canvas.drawSolidCard(
                    FluxHostBindings.asRect(evalExpr(args[0], base), ln),
                    FluxHostBindings.asColor(evalExpr(args[1], base), ln),
                    FluxHostBindings.asColor(evalExpr(args[2], base), ln),
                    evalDouble(args[3], base, ln)
                )
                FluxCanvasMethod.DRAW_RADIAL_GLOW -> canvas.drawRadialGlow(
                    evalDouble(args[0], base, ln), evalDouble(args[1], base, ln),
                    evalDouble(args[2], base, ln),
                    FluxHostBindings.asColor(evalExpr(args[3], base), ln),
                    FluxHostBindings.asColor(evalExpr(args[4], base), ln)
                )
                FluxCanvasMethod.DRAW_IMAGE -> canvas.drawImage(
                    name = evalExpr(args[0], base).asString(ln),
                    cx = evalDouble(args[1], base, ln), cy = evalDouble(args[2], base, ln),
                    width = evalDouble(args[3], base, ln), height = evalDouble(args[4], base, ln),
                    anchorX = evalDouble(args[5], base, ln), anchorY = evalDouble(args[6], base, ln),
                    rotationDeg = evalDouble(args[7], base, ln), scaleX = evalDouble(args[8], base, ln),
                    scaleY = evalDouble(args[9], base, ln), alpha = evalDouble(args[10], base, ln),
                    additive = evalBoolStrict(args[11], base, ln)
                )
                else -> {
                    val argc = args.size
                    val off = argSp
                    ensureArgStack(off + argc)
                    argSp = off + argc
                    try {
                        for (i in 0 until argc) argStack[off + i] = evalExpr(args[i], base)
                        FluxHostBindings.evalCanvasMethod(canvas, expr.method, argStack, off, ln)
                    } finally {
                        for (i in off until off + argc) argStack[i] = FluxValue.Null
                        argSp = off
                    }
                }
            }
            return FluxValue.Null
        }

        private fun applyAssignOp(op: FluxAssignOp, cur: FluxValue, rhs: FluxValue, line: Int): FluxValue = when (op) {
            FluxAssignOp.ASSIGN -> rhs.copyForValueSemantics()
            FluxAssignOp.ADD_ASSIGN -> evalBinary(FluxBinOp.ADD, cur, rhs, line)
            FluxAssignOp.SUB_ASSIGN -> evalBinary(FluxBinOp.SUB, cur, rhs, line)
            FluxAssignOp.MUL_ASSIGN -> evalBinary(FluxBinOp.MUL, cur, rhs, line)
            FluxAssignOp.DIV_ASSIGN -> evalBinary(FluxBinOp.DIV, cur, rhs, line)
        }

        private fun evalBinary(op: FluxBinOp, l: FluxValue, r: FluxValue, line: Int): FluxValue = when (op) {
            FluxBinOp.EQ -> FluxValue.boolOf(FluxValue.isEqual(l, r))
            FluxBinOp.NOT_EQ -> FluxValue.boolOf(!FluxValue.isEqual(l, r))
            FluxBinOp.ADD -> when {
                l is FluxValue.IntVal && r is FluxValue.IntVal -> FluxValue.intOf(l.v + r.v)
                l is FluxValue.DoubleVal && r is FluxValue.DoubleVal -> FluxValue.doubleOf(l.v + r.v)
                l is FluxValue.IntVal && r is FluxValue.DoubleVal -> FluxValue.doubleOf(l.v.toDouble() + r.v)
                l is FluxValue.DoubleVal && r is FluxValue.IntVal -> FluxValue.doubleOf(l.v + r.v.toDouble())
                l is FluxValue.StringVal && r is FluxValue.StringVal -> FluxValue.StringVal(l.v + r.v)
                else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：+ 运算类型不匹配")
            }
            FluxBinOp.SUB -> when {
                l is FluxValue.IntVal && r is FluxValue.IntVal -> FluxValue.intOf(l.v - r.v)
                l is FluxValue.DoubleVal && r is FluxValue.DoubleVal -> FluxValue.doubleOf(l.v - r.v)
                l is FluxValue.IntVal && r is FluxValue.DoubleVal -> FluxValue.doubleOf(l.v.toDouble() - r.v)
                l is FluxValue.DoubleVal && r is FluxValue.IntVal -> FluxValue.doubleOf(l.v - r.v.toDouble())
                else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：- 运算类型不匹配")
            }
            FluxBinOp.MUL -> when {
                l is FluxValue.IntVal && r is FluxValue.IntVal -> FluxValue.intOf(l.v * r.v)
                l is FluxValue.DoubleVal && r is FluxValue.DoubleVal -> FluxValue.doubleOf(l.v * r.v)
                l is FluxValue.IntVal && r is FluxValue.DoubleVal -> FluxValue.doubleOf(l.v.toDouble() * r.v)
                l is FluxValue.DoubleVal && r is FluxValue.IntVal -> FluxValue.doubleOf(l.v * r.v.toDouble())
                else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：* 运算类型不匹配")
            }
            FluxBinOp.DIV -> when {
                l is FluxValue.IntVal && r is FluxValue.IntVal -> {
                    if (r.v == 0) throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：整数除零错误")
                    FluxValue.intOf(l.v / r.v)
                }
                l is FluxValue.DoubleVal && r is FluxValue.DoubleVal -> FluxValue.doubleOf(if (r.v == 0.0) 0.0 else l.v / r.v)
                l is FluxValue.IntVal && r is FluxValue.DoubleVal -> FluxValue.doubleOf(if (r.v == 0.0) 0.0 else l.v.toDouble() / r.v)
                l is FluxValue.DoubleVal && r is FluxValue.IntVal -> FluxValue.doubleOf(if (r.v == 0) 0.0 else l.v / r.v.toDouble())
                else -> throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：/ 运算类型不匹配")
            }
            FluxBinOp.MOD -> {
                val a = l.asInt(line); val b = r.asInt(line)
                if (b == 0) throw FluxVMException(FluxVMException.Kind.RUNTIME_ERROR, "第 $line 行运行错误：取模除零错误")
                FluxValue.intOf(a % b)
            }
            FluxBinOp.LT -> FluxValue.boolOf(l.asDouble(line) < r.asDouble(line))
            FluxBinOp.LT_EQ -> FluxValue.boolOf(l.asDouble(line) <= r.asDouble(line))
            FluxBinOp.GT -> FluxValue.boolOf(l.asDouble(line) > r.asDouble(line))
            FluxBinOp.GT_EQ -> FluxValue.boolOf(l.asDouble(line) >= r.asDouble(line))
            FluxBinOp.BIT_AND -> FluxValue.intOf(l.asInt(line) and r.asInt(line))
            FluxBinOp.BIT_OR -> FluxValue.intOf(l.asInt(line) or r.asInt(line))
            FluxBinOp.BIT_XOR -> FluxValue.intOf(l.asInt(line) xor r.asInt(line))
            FluxBinOp.SHL -> FluxValue.intOf(l.asInt(line) shl r.asInt(line))
            FluxBinOp.SHR -> FluxValue.intOf(l.asInt(line) shr r.asInt(line))
            FluxBinOp.AND, FluxBinOp.OR, FluxBinOp.NIL_COALESCE -> FluxValue.Null
        }
    }
}
