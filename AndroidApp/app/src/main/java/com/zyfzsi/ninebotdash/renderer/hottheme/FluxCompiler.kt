// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.renderer.hottheme

import java.security.MessageDigest

/**
 * 2-pass compiler from `FluxSwift v1` source into slot-indexed [FluxProgram],
 * 1:1 twin of Swift `FluxCompiler.swift`.
 */
object FluxCompiler {
    fun sha256Hex(text: String): String = sha256Hex(text.toByteArray(Charsets.UTF_8))

    fun sha256Hex(data: ByteArray): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(data)
        val sb = StringBuilder(digest.size * 2)
        for (b in digest) sb.append(String.format("%02x", b.toInt() and 0xFF))
        return sb.toString()
    }

    fun compile(
        source: String,
        entryName: String,
        nitroEntryName: String? = null
    ): FluxProgram {
        val ast = FluxParser.parse(source)
        return ModuleBinder(ast, sha256Hex(source)).compile(entryName, nitroEntryName)
    }

    private class Scope(val parent: Scope? = null) {
        val vars = HashMap<String, Int>()
        fun lookup(name: String): Int? = vars[name] ?: parent?.lookup(name)
    }

    private class FuncScopeBuilder {
        var nextSlot = 0
        var current = Scope()
        fun pushScope() { current = Scope(current) }
        fun popScope() { current.parent?.let { current = it } }
        fun declare(name: String): Int {
            val slot = nextSlot++
            current.vars[name] = slot
            return slot
        }
        fun lookup(name: String): Int? = current.lookup(name)
    }

    private data class StructInfo(
        val id: Int,
        val decl: FluxStructDecl,
        val storedFields: List<FluxFieldDecl>,
        val fieldIndex: Map<String, Int>
    )

    private data class EnumInfo(
        val id: Int,
        val decl: FluxEnumDecl,
        val caseIndex: Map<String, Int>
    )

    private class ModuleBinder(
        private val ast: FluxModuleAST,
        private val sourceSha256: String
    ) {
        private val structMap = LinkedHashMap<String, StructInfo>()
        private val enumMap = LinkedHashMap<String, EnumInfo>()
        private val funcMap = LinkedHashMap<String, Pair<Int, FluxFuncDecl>>()
        private val globalMap = LinkedHashMap<String, Int>()

        private val compiledStructs = ArrayList<FluxCompiledStruct>()
        private val compiledEnums = ArrayList<FluxCompiledEnum>()
        private val compiledFuncs = ArrayList<FluxCompiledFunc>()
        private val compiledGlobals = ArrayList<FluxCompiledGlobal>()

        fun compile(entryName: String, nitroEntryName: String?): FluxProgram {
            for ((idx, s) in ast.structs.withIndex()) {
                if (structMap.containsKey(s.name)) {
                    throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 ${s.line} 行编译错误：重复定义的结构体/类 ${s.name}")
                }
                val stored = s.fields.filter { it.computedBody == null }
                val fIdx = stored.withIndex().associate { it.value.name to it.index }
                structMap[s.name] = StructInfo(idx, s, stored, fIdx)
            }
            for ((idx, e) in ast.enums.withIndex()) {
                if (enumMap.containsKey(e.name)) {
                    throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 ${e.line} 行编译错误：重复定义的枚举 ${e.name}")
                }
                val cIdx = e.cases.withIndex().associate { it.value to it.index }
                enumMap[e.name] = EnumInfo(idx, e, cIdx)
            }
            for ((idx, g) in ast.globals.withIndex()) {
                if (globalMap.containsKey(g.name)) {
                    throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 ${g.line} 行编译错误：重复定义的顶层变量 ${g.name}")
                }
                globalMap[g.name] = idx
            }
            for ((idx, f) in ast.functions.withIndex()) {
                if (funcMap.containsKey(f.name)) {
                    throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 ${f.line} 行编译错误：重复定义的函数 ${f.name}")
                }
                funcMap[f.name] = idx to f
            }

            val entryInfo = funcMap[entryName]
                ?: throw FluxVMException(FluxVMException.Kind.MISSING_ENTRY, "主题源码中未找到声明的入口函数：$entryName")
            if (entryInfo.second.params.size != 4) {
                throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 ${entryInfo.second.line} 行编译错误：入口函数 $entryName 必须接受 4 个参数")
            }

            val nitroId: Int? = if (!nitroEntryName.isNullOrBlank()) {
                val trimmed = nitroEntryName.trim()
                val nInfo = funcMap[trimmed]
                    ?: throw FluxVMException(FluxVMException.Kind.MISSING_ENTRY, "主题源码中未找到声明的氮气入口函数：$trimmed")
                if (nInfo.second.params.size != 2) {
                    throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 ${nInfo.second.line} 行编译错误：氮气入口函数 $trimmed 必须接受 2 个参数")
                }
                nInfo.first
            } else null

            for (f in ast.functions) {
                compiledFuncs.add(compileFunction(f))
            }

            for (s in ast.structs) {
                val info = structMap[s.name]!!
                val defs = info.storedFields.map { field ->
                    field.defaultExpr?.let { resolveExpr(it, null, enumTypeFor(field.typeName)) }
                }
                val compFuncs = LinkedHashMap<String, Int>()
                for (field in s.fields) {
                    if (field.computedBody != null) {
                        val fnId = compiledFuncs.size
                        compiledFuncs.add(compileStructComputedProp(s.name, info.storedFields, field))
                        compFuncs[field.name] = fnId
                    }
                }
                compiledStructs.add(
                    FluxCompiledStruct(
                        name = s.name,
                        isClass = s.isClass,
                        hasMutableFields = info.storedFields.any { it.isVar },
                        fieldNames = info.storedFields.map { it.name },
                        defaultExprs = defs,
                        computedPropFuncs = compFuncs
                    )
                )
            }

            for (e in ast.enums) {
                val compFuncs = LinkedHashMap<String, Int>()
                for (prop in e.computedProps) {
                    val fnId = compiledFuncs.size
                    compiledFuncs.add(compileEnumComputedProp(e.name, prop))
                    compFuncs[prop.name] = fnId
                }
                compiledEnums.add(FluxCompiledEnum(e.name, e.cases, compFuncs))
            }

            for ((idx, g) in ast.globals.withIndex()) {
                val init = g.initExpr?.let { resolveExpr(it, null, g.typeName?.let { tn -> enumTypeFor(tn) }) }
                compiledGlobals.add(FluxCompiledGlobal(g.name, idx, init))
            }

            return FluxProgram(
                engineVersion = FluxProgram.ENGINE_VERSION,
                sourceSha256 = sourceSha256,
                structs = compiledStructs,
                enums = compiledEnums,
                globals = compiledGlobals,
                functions = compiledFuncs,
                entryFunctionId = entryInfo.first,
                nitroFunctionId = nitroId
            )
        }

        private fun compileFunction(decl: FluxFuncDecl): FluxCompiledFunc {
            val builder = FuncScopeBuilder()
            for (p in decl.params) builder.declare(p.name)
            val body = resolveBlock(decl.body, builder, null)
            return FluxCompiledFunc(decl.name, decl.params.size, builder.nextSlot, body)
        }

        private fun compileStructComputedProp(structName: String, stored: List<FluxFieldDecl>, field: FluxFieldDecl): FluxCompiledFunc {
            val builder = FuncScopeBuilder()
            val selfSlot = builder.declare("self")
            val fieldMap = stored.withIndex().associate { it.value.name to it.index }
            val expr = resolveExpr(field.computedBody!!, builder, enumTypeFor(field.typeName), selfSlot to fieldMap)
            return FluxCompiledFunc("$structName.${field.name}", 1, builder.nextSlot, listOf(FluxResolvedStmt.ReturnStmt(expr)))
        }

        private fun compileEnumComputedProp(enumName: String, prop: FluxEnumComputedProp): FluxCompiledFunc {
            val builder = FuncScopeBuilder()
            builder.declare("self")
            val body = resolveBlock(prop.body, builder, enumName)
            return FluxCompiledFunc("$enumName.${prop.name}", 1, builder.nextSlot, body)
        }

        private fun enumTypeFor(rawType: String): String? {
            val clean = rawType.replace("?", "").trim()
            return if (FluxHostSchema.hostEnumCases.containsKey(clean) || enumMap.containsKey(clean)) clean else null
        }

        private fun resolveBlock(stmts: List<FluxStmt>, scope: FuncScopeBuilder, inSwitchEnumType: String?): List<FluxResolvedStmt> =
            stmts.map { resolveStmt(it, scope, inSwitchEnumType) }

        private fun resolveStmt(stmt: FluxStmt, scope: FuncScopeBuilder, inSwitchEnumType: String?): FluxResolvedStmt = when (stmt) {
            is FluxStmt.VarDecl -> {
                val resolved = stmt.initExpr?.let { resolveExpr(it, scope, stmt.typeName?.let { tn -> enumTypeFor(tn) }) }
                    ?: FluxResolvedExpr.NilLit
                if (stmt.name == "_") {
                    FluxResolvedStmt.ExprStmt(resolved)
                } else {
                    FluxResolvedStmt.InitLocal(scope.declare(stmt.name), resolved)
                }
            }
            is FluxStmt.Assign -> {
                val rVal = resolveExpr(stmt.value, scope, null)
                when (val t = stmt.target) {
                    is FluxExpr.Ident -> {
                        val slot = scope.lookup(t.name)
                        if (slot != null) FluxResolvedStmt.AssignLocal(slot, stmt.op, rVal, stmt.line)
                        else {
                            val gSlot = globalMap[t.name]
                                ?: throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 ${stmt.line} 行编译错误：未定义的赋值变量 ${t.name}")
                            FluxResolvedStmt.AssignGlobal(gSlot, stmt.op, rVal, stmt.line)
                        }
                    }
                    is FluxExpr.Member -> FluxResolvedStmt.AssignField(resolveExpr(t.receiver, scope, null), t.member, null, stmt.op, rVal, stmt.line)
                    is FluxExpr.Index -> FluxResolvedStmt.AssignIndex(resolveExpr(t.receiver, scope, null), resolveExpr(t.index, scope, null), stmt.op, rVal, stmt.line)
                    else -> throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 ${stmt.line} 行编译错误：无效赋值目标")
                }
            }
            is FluxStmt.ExprStmt -> FluxResolvedStmt.ExprStmt(resolveExpr(stmt.expr, scope, null))
            is FluxStmt.IfStmt -> {
                scope.pushScope()
                val rConds = stmt.conditions.map { c ->
                    val rExpr = resolveExpr(c.expr, scope, null)
                    val slot = c.name?.let { scope.declare(it) }
                    FluxResolvedBinding(slot, rExpr)
                }
                val rThen = resolveBlock(stmt.thenBody, scope, inSwitchEnumType)
                scope.popScope()
                val rElse = stmt.elseBody?.let {
                    scope.pushScope()
                    val b = resolveBlock(it, scope, inSwitchEnumType)
                    scope.popScope()
                    b
                }
                FluxResolvedStmt.IfStmt(rConds, rThen, rElse)
            }
            is FluxStmt.GuardStmt -> {
                val pending = stmt.conditions.map { c -> c.name to resolveExpr(c.expr, scope, null) }
                scope.pushScope()
                val rElse = resolveBlock(stmt.elseBody, scope, inSwitchEnumType)
                scope.popScope()
                val rConds = pending.map { (name, rExpr) ->
                    FluxResolvedBinding(name?.let { scope.declare(it) }, rExpr)
                }
                FluxResolvedStmt.GuardStmt(rConds, rElse)
            }
            is FluxStmt.SwitchStmt -> {
                val rSubj = resolveExpr(stmt.subject, scope, null)
                val rCases = stmt.cases.map { c ->
                    val rPats = c.patterns.map { resolveExpr(it, scope, inSwitchEnumType) }
                    scope.pushScope()
                    val rBody = resolveBlock(c.body, scope, inSwitchEnumType)
                    scope.popScope()
                    FluxResolvedSwitchCase(rPats, rBody)
                }
                FluxResolvedStmt.SwitchStmt(rSubj, rCases)
            }
            is FluxStmt.ForRange -> {
                val rStart = resolveExpr(stmt.start, scope, null)
                val rEnd = resolveExpr(stmt.end, scope, null)
                scope.pushScope()
                val slot = scope.declare(stmt.varName)
                val rBody = resolveBlock(stmt.body, scope, inSwitchEnumType)
                scope.popScope()
                FluxResolvedStmt.ForRange(slot, rStart, rEnd, stmt.inclusive, rBody, stmt.line)
            }
            is FluxStmt.ForEach -> {
                val rIter = resolveExpr(stmt.iterable, scope, null)
                scope.pushScope()
                val slot = scope.declare(stmt.varName)
                val rBody = resolveBlock(stmt.body, scope, inSwitchEnumType)
                scope.popScope()
                FluxResolvedStmt.ForEach(slot, rIter, rBody, stmt.line)
            }
            is FluxStmt.WhileStmt -> {
                val rCond = resolveExpr(stmt.cond, scope, null)
                scope.pushScope()
                val rBody = resolveBlock(stmt.body, scope, inSwitchEnumType)
                scope.popScope()
                FluxResolvedStmt.WhileStmt(rCond, rBody)
            }
            is FluxStmt.BreakStmt -> FluxResolvedStmt.BreakStmt
            is FluxStmt.ContinueStmt -> FluxResolvedStmt.ContinueStmt
            is FluxStmt.ReturnStmt -> FluxResolvedStmt.ReturnStmt(stmt.expr?.let { resolveExpr(it, scope, null) })
        }

        private fun resolveExpr(
            expr: FluxExpr,
            scope: FuncScopeBuilder?,
            expectedEnumType: String?,
            implicitSelfFields: Pair<Int, Map<String, Int>>? = null
        ): FluxResolvedExpr = when (expr) {
            is FluxExpr.NilLit -> FluxResolvedExpr.NilLit
            is FluxExpr.BoolLit -> FluxResolvedExpr.BoolLit(expr.value)
            is FluxExpr.IntLit -> FluxResolvedExpr.IntLit(expr.value)
            is FluxExpr.DoubleLit -> FluxResolvedExpr.DoubleLit(expr.value)
            is FluxExpr.StringLit -> FluxResolvedExpr.StringLit(expr.value)
            is FluxExpr.StringInterp -> FluxResolvedExpr.StringInterp(expr.parts.map { resolveExpr(it, scope, null, implicitSelfFields) })
            is FluxExpr.ArrayLit -> FluxResolvedExpr.ArrayLit(expr.items.map { resolveExpr(it, scope, null, implicitSelfFields) })
            is FluxExpr.Ident -> {
                val localSlot = scope?.lookup(expr.name)
                if (localSlot != null) {
                    FluxResolvedExpr.LoadLocal(localSlot)
                } else if (implicitSelfFields != null && implicitSelfFields.second.containsKey(expr.name)) {
                    FluxResolvedExpr.GetField(
                        FluxResolvedExpr.LoadLocal(implicitSelfFields.first),
                        expr.name,
                        implicitSelfFields.second[expr.name],
                        optional = false,
                        line = expr.line
                    )
                } else {
                    val gSlot = globalMap[expr.name]
                    if (gSlot != null) {
                        FluxResolvedExpr.LoadGlobal(gSlot)
                    } else {
                        val hc = FluxHostSchema.hostConstants[expr.name]
                            ?: throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 ${expr.line} 行编译错误：未定义的标识符 ${expr.name}")
                        FluxResolvedExpr.HostConst(hc)
                    }
                }
            }
            is FluxExpr.ImplicitMember -> {
                if (expectedEnumType != null) {
                    if (FluxHostSchema.hostEnumCases[expectedEnumType]?.contains(expr.member) == true) {
                        FluxResolvedExpr.HostEnum(expectedEnumType, expr.member)
                    } else {
                        val uEnum = enumMap[expectedEnumType]
                        val cIdx = uEnum?.caseIndex?.get(expr.member)
                        if (uEnum != null && cIdx != null) {
                            FluxResolvedExpr.UserEnum(uEnum.id, cIdx)
                        } else {
                            throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 ${expr.line} 行编译错误：无法解析简写枚举 .${expr.member}")
                        }
                    }
                } else {
                    val matches = FluxHostSchema.hostEnumCases.entries.filter { expr.member in it.value }.map { it.key }
                    if (matches.size == 1) FluxResolvedExpr.HostEnum(matches[0], expr.member)
                    else throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 ${expr.line} 行编译错误：无法推导简写枚举成员 .${expr.member}")
                }
            }
            is FluxExpr.Unary -> FluxResolvedExpr.Unary(expr.op, resolveExpr(expr.inner, scope, null, implicitSelfFields), expr.line)
            is FluxExpr.Binary -> {
                val rLhs = resolveExpr(expr.lhs, scope, null, implicitSelfFields)
                val inferredEnum = if ((expr.op == FluxBinOp.EQ || expr.op == FluxBinOp.NOT_EQ) && rLhs is FluxResolvedExpr.HostEnum) rLhs.typeName else null
                val rRhs = resolveExpr(expr.rhs, scope, inferredEnum, implicitSelfFields)
                FluxResolvedExpr.Binary(expr.op, rLhs, rRhs, expr.line)
            }
            is FluxExpr.Ternary -> FluxResolvedExpr.Ternary(
                resolveExpr(expr.cond, scope, null, implicitSelfFields),
                resolveExpr(expr.thenExpr, scope, expectedEnumType, implicitSelfFields),
                resolveExpr(expr.elseExpr, scope, expectedEnumType, implicitSelfFields)
            )
            is FluxExpr.Member -> {
                val r = expr.receiver
                if (r is FluxExpr.Ident) {
                    val hostCases = FluxHostSchema.hostEnumCases[r.name]
                    if (hostCases != null) {
                        if (expr.member !in hostCases) {
                            throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 ${expr.line} 行编译错误：枚举 ${r.name} 不包含 .${expr.member}")
                        }
                        FluxResolvedExpr.HostEnum(r.name, expr.member)
                    } else {
                        val uEnum = enumMap[r.name]
                        if (uEnum != null) {
                            val cIdx = uEnum.caseIndex[expr.member]
                                ?: throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 ${expr.line} 行编译错误：枚举 ${r.name} 不包含 .${expr.member}")
                            FluxResolvedExpr.UserEnum(uEnum.id, cIdx)
                        } else {
                            FluxResolvedExpr.GetField(resolveExpr(expr.receiver, scope, null, implicitSelfFields), expr.member, null, optional = false, line = expr.line)
                        }
                    }
                } else {
                    FluxResolvedExpr.GetField(resolveExpr(expr.receiver, scope, null, implicitSelfFields), expr.member, null, optional = false, line = expr.line)
                }
            }
            is FluxExpr.OptionalMember -> FluxResolvedExpr.GetField(
                resolveExpr(expr.receiver, scope, null, implicitSelfFields),
                expr.member,
                null,
                optional = true,
                line = expr.line
            )
            is FluxExpr.Index -> FluxResolvedExpr.GetIndex(
                resolveExpr(expr.receiver, scope, null, implicitSelfFields),
                resolveExpr(expr.index, scope, null, implicitSelfFields),
                expr.line
            )
            is FluxExpr.Call -> resolveCall(expr.callee, expr.args, expr.line, scope, implicitSelfFields)
        }

        private fun resolveCall(
            callee: FluxExpr,
            args: List<FluxCallArg>,
            line: Int,
            scope: FuncScopeBuilder?,
            implicitSelfFields: Pair<Int, Map<String, Int>>?
        ): FluxResolvedExpr {
            if (callee is FluxExpr.Ident) {
                val uFunc = funcMap[callee.name]
                if (uFunc != null) {
                    val mapped = bindUserFuncArgs(uFunc.second.params, args, callee.name, line, scope, implicitSelfFields)
                    return FluxResolvedExpr.CallUserFunc(uFunc.first, mapped, line)
                }
                val uStruct = structMap[callee.name]
                if (uStruct != null) {
                    val mapped = bindStructInitArgs(callee.name, uStruct.storedFields, args, line, scope, implicitSelfFields)
                    return FluxResolvedExpr.ConstructStruct(uStruct.id, mapped, line)
                }
                val hostPair = FluxHostSchema.hostFunctions[callee.name]
                if (hostPair != null) {
                    val mapped = bindHostArgs(hostPair.second, args, callee.name, line, scope, implicitSelfFields)
                    return FluxResolvedExpr.CallHostFunc(hostPair.first, mapped, line)
                }
                throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $line 行编译错误：未定义的函数或类型 ${callee.name}")
            }

            if (callee is FluxExpr.Member) {
                val recv = callee.receiver
                val method = callee.member
                if (recv is FluxExpr.Ident && recv.name == "TelemetrySnapshot" && method == "formatPower") {
                    val specs = listOf(FluxHostParamSpec(null), FluxHostParamSpec("compact", FluxResolvedExpr.BoolLit(false)))
                    val mapped = bindHostArgs(specs, args, "TelemetrySnapshot.formatPower", line, scope, implicitSelfFields)
                    return FluxResolvedExpr.CallHostFunc(FluxHostFunc.TELEMETRY_FORMAT_POWER, mapped, line)
                }
                if (method == "append" && args.size == 1) {
                    val rVal = resolveExpr(args[0].expr, scope, null, implicitSelfFields)
                    if (recv is FluxExpr.Ident) {
                        val slot = scope?.lookup(recv.name)
                        if (slot != null) return FluxResolvedExpr.CallArrayAppend(slot, isGlobal = false, rVal, line)
                        val gSlot = globalMap[recv.name]
                        if (gSlot != null) return FluxResolvedExpr.CallArrayAppend(gSlot, isGlobal = true, rVal, line)
                    }
                    return FluxResolvedExpr.CallArrayAppendExpr(resolveExpr(recv, scope, null, implicitSelfFields), rVal, line)
                }
                if (method == "contains" && args.size == 1) {
                    val rRecv = resolveExpr(recv, scope, null, implicitSelfFields)
                    val rVal = resolveExpr(args[0].expr, scope, null, implicitSelfFields)
                    return FluxResolvedExpr.CallContains(rRecv, rVal, line)
                }
                if (method == "insetBy") {
                    val rRecv = resolveExpr(recv, scope, null, implicitSelfFields)
                    val mapped = bindHostArgs(listOf(FluxHostParamSpec("dx"), FluxHostParamSpec("dy")), args, "DashRect.insetBy", line, scope, implicitSelfFields)
                    return FluxResolvedExpr.CallRectInsetBy(rRecv, mapped[0], mapped[1], line)
                }
                FluxHostSchema.canvasMethods[method]?.let { (cm, specs) ->
                    val rRecv = resolveExpr(recv, scope, null, implicitSelfFields)
                    val mapped = bindHostArgs(specs, args, "DashCanvas.$method", line, scope, implicitSelfFields)
                    return FluxResolvedExpr.CallCanvasMethod(rRecv, cm, mapped, line)
                }
                FluxHostSchema.pathMethods[method]?.let { (pm, specs) ->
                    val rRecv = resolveExpr(recv, scope, null, implicitSelfFields)
                    val mapped = bindHostArgs(specs, args, "DashPath.$method", line, scope, implicitSelfFields)
                    return FluxResolvedExpr.CallPathMethod(rRecv, pm, mapped, line)
                }
                throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $line 行编译错误：不支持的方法调用 .$method(...)")
            }
            throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $line 行编译错误：不支持动态闭包调用")
        }

        private fun bindHostArgs(
            specs: List<FluxHostParamSpec>,
            args: List<FluxCallArg>,
            callName: String,
            line: Int,
            scope: FuncScopeBuilder?,
            implicitSelfFields: Pair<Int, Map<String, Int>>?
        ): List<FluxResolvedExpr> {
            val slots = arrayOfNulls<FluxResolvedExpr>(specs.size)
            var nextPos = 0
            for (arg in args) {
                if (arg.label != null) {
                    val idx = specs.indexOfFirst { it.label == arg.label }
                    if (idx < 0) throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $line 行编译错误：$callName 未知参数标签 ${arg.label}:")
                    slots[idx] = resolveExpr(arg.expr, scope, specs[idx].expectedEnumType, implicitSelfFields)
                    nextPos = maxOf(nextPos, idx + 1)
                } else {
                    while (nextPos < specs.size && slots[nextPos] != null) nextPos++
                    if (nextPos >= specs.size) throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $line 行编译错误：$callName 参数数量过多")
                    slots[nextPos] = resolveExpr(arg.expr, scope, specs[nextPos].expectedEnumType, implicitSelfFields)
                    nextPos++
                }
            }
            return List(specs.size) { i ->
                slots[i] ?: specs[i].defaultExpr
                    ?: throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $line 行编译错误：$callName 缺少必填参数 ${specs[i].label ?: "#$i"}")
            }
        }

        private fun bindUserFuncArgs(
            params: List<FluxParamDecl>,
            args: List<FluxCallArg>,
            callName: String,
            line: Int,
            scope: FuncScopeBuilder?,
            implicitSelfFields: Pair<Int, Map<String, Int>>?
        ): List<FluxResolvedExpr> {
            val slots = arrayOfNulls<FluxResolvedExpr>(params.size)
            var nextPos = 0
            for (arg in args) {
                if (arg.label != null) {
                    val idx = params.indexOfFirst { it.label == arg.label || it.name == arg.label }
                    if (idx < 0) throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $line 行编译错误：$callName 未知参数标签 ${arg.label}:")
                    slots[idx] = resolveExpr(arg.expr, scope, enumTypeFor(params[idx].typeName), implicitSelfFields)
                    nextPos = maxOf(nextPos, idx + 1)
                } else {
                    while (nextPos < params.size && slots[nextPos] != null) nextPos++
                    if (nextPos >= params.size) throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $line 行编译错误：$callName 参数数量过多")
                    slots[nextPos] = resolveExpr(arg.expr, scope, enumTypeFor(params[nextPos].typeName), implicitSelfFields)
                    nextPos++
                }
            }
            return List(params.size) { i ->
                slots[i] ?: params[i].defaultExpr?.let { resolveExpr(it, null, enumTypeFor(params[i].typeName)) }
                    ?: throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $line 行编译错误：$callName 缺少必填参数 ${params[i].name}")
            }
        }

        private fun bindStructInitArgs(
            structName: String,
            fields: List<FluxFieldDecl>,
            args: List<FluxCallArg>,
            line: Int,
            scope: FuncScopeBuilder?,
            implicitSelfFields: Pair<Int, Map<String, Int>>?
        ): List<FluxResolvedExpr> {
            val slots = arrayOfNulls<FluxResolvedExpr>(fields.size)
            var nextPos = 0
            for (arg in args) {
                if (arg.label != null) {
                    val idx = fields.indexOfFirst { it.name == arg.label }
                    if (idx < 0) throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $line 行编译错误：构造 $structName 未知字段 ${arg.label}:")
                    slots[idx] = resolveExpr(arg.expr, scope, enumTypeFor(fields[idx].typeName), implicitSelfFields)
                    nextPos = maxOf(nextPos, idx + 1)
                } else {
                    while (nextPos < fields.size && slots[nextPos] != null) nextPos++
                    if (nextPos >= fields.size) throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $line 行编译错误：构造 $structName 参数数量过多")
                    slots[nextPos] = resolveExpr(arg.expr, scope, enumTypeFor(fields[nextPos].typeName), implicitSelfFields)
                    nextPos++
                }
            }
            return List(fields.size) { i ->
                slots[i] ?: fields[i].defaultExpr?.let { resolveExpr(it, null, enumTypeFor(fields[i].typeName)) }
                    ?: throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $line 行编译错误：构造 $structName 缺少必填字段 ${fields[i].name}")
            }
        }
    }
}
