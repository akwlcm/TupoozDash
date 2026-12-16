// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.renderer.hottheme

/**
 * Lexer + Recursive-Descent / Pratt parser for the NinebotDash Swift theme subset (`FluxSwift v1`),
 * 1:1 twin of Swift `FluxParser.swift`.
 */
object FluxParser {
    fun parse(source: String): FluxModuleAST {
        val tokens = tokenize(source)
        return ParserState(tokens).parseModule()
    }

    fun tokenize(source: String): List<FluxToken> {
        val n = source.length
        var i = 0
        var line = 1
        var col = 1
        val tokens = ArrayList<FluxToken>(maxOf(64, n / 6))

        fun advance(): Char {
            val c = source[i++]
            if (c == '\n') {
                line++
                col = 1
            } else {
                col++
            }
            return c
        }

        fun peek(offset: Int = 0): Char? {
            val idx = i + offset
            return if (idx < n) source[idx] else null
        }

        while (i < n) {
            val c = source[i]
            val startLine = line
            val startCol = col

            if (c == ' ' || c == '\t' || c == '\r') {
                advance()
                continue
            }
            if (c == '\n') {
                advance()
                if (tokens.lastOrNull()?.kind !== FluxTokenKind.Newline) {
                    tokens.add(FluxToken(FluxTokenKind.Newline, startLine, startCol))
                }
                continue
            }

            if (c == '/' && peek(1) == '/') {
                while (i < n && source[i] != '\n') advance()
                continue
            }
            if (c == '/' && peek(1) == '*') {
                advance(); advance()
                var depth = 1
                while (i < n && depth > 0) {
                    if (source[i] == '/' && peek(1) == '*') {
                        depth++; advance(); advance()
                    } else if (source[i] == '*' && peek(1) == '/') {
                        depth--; advance(); advance()
                    } else {
                        advance()
                    }
                }
                if (depth > 0) {
                    throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $startLine 行编译错误：块注释 /* 未闭合")
                }
                continue
            }

            if (c == '"') {
                advance()
                val parts = ArrayList<FluxStringTemplatePart>()
                val buf = StringBuilder()
                var hasInterp = false
                var closed = false

                while (i < n) {
                    val ch = advance()
                    if (ch == '"') {
                        closed = true
                        break
                    }
                    if (ch == '\n') {
                        throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $startLine 行编译错误：字符串字面量未闭合")
                    }
                    if (ch == '\\') {
                        if (i >= n) throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $startLine 行编译错误：字符串转义未完成")
                        val esc = advance()
                        if (esc == '(') {
                            hasInterp = true
                            if (buf.isNotEmpty()) {
                                parts.add(FluxStringTemplatePart.Literal(buf.toString()))
                                buf.setLength(0)
                            }
                            val exprLine = line
                            val exprBuf = StringBuilder()
                            var pDepth = 1
                            var inSubStr = false
                            while (i < n && pDepth > 0) {
                                val sc = advance()
                                if (inSubStr) {
                                    exprBuf.append(sc)
                                    if (sc == '\\' && i < n) {
                                        exprBuf.append(advance())
                                    } else if (sc == '"') {
                                        inSubStr = false
                                    }
                                } else {
                                    when (sc) {
                                        '"' -> { inSubStr = true; exprBuf.append(sc) }
                                        '(' -> { pDepth++; exprBuf.append(sc) }
                                        ')' -> {
                                            pDepth--
                                            if (pDepth > 0) exprBuf.append(sc)
                                        }
                                        else -> exprBuf.append(sc)
                                    }
                                }
                            }
                            if (pDepth != 0) {
                                throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $exprLine 行编译错误：字符串插值 \\(...) 括号未闭合")
                            }
                            parts.add(FluxStringTemplatePart.ExprSource(exprBuf.toString(), exprLine))
                        } else {
                            when (esc) {
                                'n' -> buf.append('\n')
                                'r' -> buf.append('\r')
                                't' -> buf.append('\t')
                                '"' -> buf.append('"')
                                '\\' -> buf.append('\\')
                                '\'' -> buf.append('\'')
                                else -> buf.append(esc)
                            }
                        }
                    } else {
                        buf.append(ch)
                    }
                }
                if (!closed) {
                    throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $startLine 行编译错误：字符串字面量未闭合")
                }
                if (hasInterp) {
                    if (buf.isNotEmpty()) parts.add(FluxStringTemplatePart.Literal(buf.toString()))
                    tokens.add(FluxToken(FluxTokenKind.StringTemplate(parts), startLine, startCol))
                } else {
                    tokens.add(FluxToken(FluxTokenKind.StringLit(buf.toString()), startLine, startCol))
                }
                continue
            }

            if (c in '0'..'9') {
                if (c == '0' && (peek(1) == 'x' || peek(1) == 'X')) {
                    advance(); advance()
                    val hex = StringBuilder()
                    while (true) {
                        val p = peek() ?: break
                        if (p in '0'..'9' || p in 'a'..'f' || p in 'A'..'F' || p == '_') {
                            val d = advance()
                            if (d != '_') hex.append(d)
                        } else break
                    }
                    val v = hex.toString().toLongOrNull(16)?.toInt()
                        ?: throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $startLine 行编译错误：无效的十六进制整数字面量 0x$hex")
                    tokens.add(FluxToken(FluxTokenKind.IntLit(v), startLine, startCol))
                    continue
                }
                val num = StringBuilder()
                var isFloat = false
                while (true) {
                    val p = peek() ?: break
                    if (p in '0'..'9' || p == '_') {
                        val d = advance()
                        if (d != '_') num.append(d)
                    } else break
                }
                if (peek() == '.' && (peek(1)?.let { it in '0'..'9' } == true)) {
                    isFloat = true
                    num.append(advance())
                    while (true) {
                        val p = peek() ?: break
                        if (p in '0'..'9' || p == '_') {
                            val d = advance()
                            if (d != '_') num.append(d)
                        } else break
                    }
                }
                if (peek() == 'e' || peek() == 'E') {
                    isFloat = true
                    num.append(advance())
                    if (peek() == '+' || peek() == '-') num.append(advance())
                    while (true) {
                        val p = peek() ?: break
                        if (p in '0'..'9' || p == '_') {
                            val d = advance()
                            if (d != '_') num.append(d)
                        } else break
                    }
                }
                val txt = num.toString()
                if (isFloat) {
                    val dv = txt.toDoubleOrNull()
                        ?: throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $startLine 行编译错误：无效浮点字面量 $txt")
                    tokens.add(FluxToken(FluxTokenKind.DoubleLit(dv), startLine, startCol))
                } else {
                    val iv = txt.toIntOrNull()
                        ?: throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $startLine 行编译错误：无效整数字面量 $txt")
                    tokens.add(FluxToken(FluxTokenKind.IntLit(iv), startLine, startCol))
                }
                continue
            }

            if (isIdentStart(c)) {
                val sb = StringBuilder()
                while (true) {
                    val p = peek() ?: break
                    if (isIdentPart(p)) sb.append(advance()) else break
                }
                val ident = sb.toString()
                val kind = when (ident) {
                    "import" -> FluxTokenKind.KwImport
                    "public" -> FluxTokenKind.KwPublic
                    "private" -> FluxTokenKind.KwPrivate
                    "internal" -> FluxTokenKind.KwInternal
                    "final" -> FluxTokenKind.KwFinal
                    "struct" -> FluxTokenKind.KwStruct
                    "class" -> FluxTokenKind.KwClass
                    "enum" -> FluxTokenKind.KwEnum
                    "case" -> FluxTokenKind.KwCase
                    "func" -> FluxTokenKind.KwFunc
                    "init" -> FluxTokenKind.KwInit
                    "let" -> FluxTokenKind.KwLet
                    "var" -> FluxTokenKind.KwVar
                    "if" -> FluxTokenKind.KwIf
                    "else" -> FluxTokenKind.KwElse
                    "guard" -> FluxTokenKind.KwGuard
                    "switch" -> FluxTokenKind.KwSwitch
                    "default" -> FluxTokenKind.KwDefault
                    "for" -> FluxTokenKind.KwFor
                    "in" -> FluxTokenKind.KwIn
                    "while" -> FluxTokenKind.KwWhile
                    "break" -> FluxTokenKind.KwBreak
                    "continue" -> FluxTokenKind.KwContinue
                    "return" -> FluxTokenKind.KwReturn
                    "true" -> FluxTokenKind.KwTrue
                    "false" -> FluxTokenKind.KwFalse
                    "nil" -> FluxTokenKind.KwNil
                    else -> FluxTokenKind.Ident(ident)
                }
                tokens.add(FluxToken(kind, startLine, startCol))
                continue
            }

            val next1 = peek(1)
            val next2 = peek(2)
            val tokKind: FluxTokenKind = when (c) {
                '(' -> { advance(); FluxTokenKind.LParen }
                ')' -> { advance(); FluxTokenKind.RParen }
                '{' -> { advance(); FluxTokenKind.LBrace }
                '}' -> { advance(); FluxTokenKind.RBrace }
                '[' -> { advance(); FluxTokenKind.LBracket }
                ']' -> { advance(); FluxTokenKind.RBracket }
                ',' -> { advance(); FluxTokenKind.Comma }
                ':' -> { advance(); FluxTokenKind.Colon }
                ';' -> { advance(); FluxTokenKind.Semicolon }
                '%' -> { advance(); FluxTokenKind.Percent }
                '^' -> { advance(); FluxTokenKind.BitXor }
                '.' -> when {
                    next1 == '.' && next2 == '<' -> { advance(); advance(); advance(); FluxTokenKind.RangeHalfOpen }
                    next1 == '.' && next2 == '.' -> { advance(); advance(); advance(); FluxTokenKind.RangeClosed }
                    else -> { advance(); FluxTokenKind.Dot }
                }
                '?' -> when (next1) {
                    '?' -> { advance(); advance(); FluxTokenKind.QuestionQuestion }
                    '.' -> { advance(); advance(); FluxTokenKind.QuestionDot }
                    else -> { advance(); FluxTokenKind.Question }
                }
                '-' -> when (next1) {
                    '>' -> { advance(); advance(); FluxTokenKind.Arrow }
                    '=' -> { advance(); advance(); FluxTokenKind.MinusEq }
                    else -> { advance(); FluxTokenKind.Minus }
                }
                '+' -> if (next1 == '=') { advance(); advance(); FluxTokenKind.PlusEq } else { advance(); FluxTokenKind.Plus }
                '*' -> if (next1 == '=') { advance(); advance(); FluxTokenKind.StarEq } else { advance(); FluxTokenKind.Star }
                '/' -> if (next1 == '=') { advance(); advance(); FluxTokenKind.SlashEq } else { advance(); FluxTokenKind.Slash }
                '=' -> if (next1 == '=') { advance(); advance(); FluxTokenKind.EqEq } else { advance(); FluxTokenKind.Eq }
                '!' -> if (next1 == '=') { advance(); advance(); FluxTokenKind.NotEq } else { advance(); FluxTokenKind.Bang }
                '<' -> when (next1) {
                    '=' -> { advance(); advance(); FluxTokenKind.LtEq }
                    '<' -> { advance(); advance(); FluxTokenKind.Shl }
                    else -> { advance(); FluxTokenKind.Lt }
                }
                '>' -> when (next1) {
                    '=' -> { advance(); advance(); FluxTokenKind.GtEq }
                    '>' -> { advance(); advance(); FluxTokenKind.Shr }
                    else -> { advance(); FluxTokenKind.Gt }
                }
                '&' -> when (next1) {
                    '&' -> { advance(); advance(); FluxTokenKind.AndAnd }
                    '*' -> { advance(); advance(); FluxTokenKind.Star }
                    '+' -> { advance(); advance(); FluxTokenKind.Plus }
                    '-' -> { advance(); advance(); FluxTokenKind.Minus }
                    else -> { advance(); FluxTokenKind.BitAnd }
                }
                '|' -> if (next1 == '|') { advance(); advance(); FluxTokenKind.OrOr } else { advance(); FluxTokenKind.BitOr }
                else -> throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $startLine 行编译错误：不支持的字符 '$c'")
            }
            tokens.add(FluxToken(tokKind, startLine, startCol))
        }

        tokens.add(FluxToken(FluxTokenKind.Eof, line, col))
        return tokens
    }

    private fun isIdentStart(c: Char): Boolean = (c in 'A'..'Z') || (c in 'a'..'z') || c == '_'
    private fun isIdentPart(c: Char): Boolean = isIdentStart(c) || (c in '0'..'9')

    private class ParserState(private val tokens: List<FluxToken>) {
        var pos = 0

        val current: FluxToken get() = tokens[minOf(pos, tokens.size - 1)]
        fun peek(offset: Int = 1): FluxToken = tokens[minOf(pos + offset, tokens.size - 1)]
        fun next(): FluxToken {
            val t = current
            if (pos < tokens.size - 1) pos++
            return t
        }

        fun skipSep() {
            while (current.kind === FluxTokenKind.Newline || current.kind === FluxTokenKind.Semicolon) next()
        }

        fun expect(expected: FluxTokenKind, desc: String): FluxToken {
            if (current.kind === expected) return next()
            throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 ${current.line} 行编译错误：期望 $desc")
        }

        fun expectIdent(desc: String): String = when (val k = current.kind) {
            is FluxTokenKind.Ident -> { next(); k.name }
            FluxTokenKind.KwDefault -> { next(); "default" }
            FluxTokenKind.KwIn -> { next(); "in" }
            else -> throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 ${current.line} 行编译错误：期望$desc")
        }

        fun parseModule(): FluxModuleAST {
            val structs = ArrayList<FluxStructDecl>()
            val enums = ArrayList<FluxEnumDecl>()
            val functions = ArrayList<FluxFuncDecl>()
            val globals = ArrayList<FluxGlobalDecl>()

            skipSep()
            while (current.kind !== FluxTokenKind.Eof) {
                val startLine = current.line
                if (current.kind === FluxTokenKind.KwImport) {
                    next()
                    val modName = expectIdent("模块名")
                    if (modName != "Foundation") {
                        throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 $startLine 行编译错误：热加载主题仅允许 import Foundation，禁止导入 $modName")
                    }
                    skipSep()
                    continue
                }
                while (current.kind === FluxTokenKind.KwPublic || current.kind === FluxTokenKind.KwPrivate ||
                    current.kind === FluxTokenKind.KwInternal || current.kind === FluxTokenKind.KwFinal
                ) {
                    next()
                }
                when (current.kind) {
                    FluxTokenKind.KwStruct -> structs.add(parseStruct(isClass = false))
                    FluxTokenKind.KwClass -> structs.add(parseStruct(isClass = true))
                    FluxTokenKind.KwEnum -> enums.add(parseEnum())
                    FluxTokenKind.KwFunc -> functions.add(parseFunc())
                    FluxTokenKind.KwLet, FluxTokenKind.KwVar -> globals.add(parseGlobal())
                    else -> throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 ${current.line} 行编译错误：不支持的顶层声明")
                }
                skipSep()
            }
            return FluxModuleAST(structs, enums, functions, globals)
        }

        private fun parseStruct(isClass: Boolean): FluxStructDecl {
            val line = next().line
            val name = expectIdent("结构体/类名")
            if (current.kind === FluxTokenKind.Colon) {
                next()
                while (current.kind !== FluxTokenKind.LBrace && current.kind !== FluxTokenKind.Eof) next()
            }
            expect(FluxTokenKind.LBrace, "'{'")
            val fields = ArrayList<FluxFieldDecl>()
            skipSep()
            while (current.kind !== FluxTokenKind.RBrace && current.kind !== FluxTokenKind.Eof) {
                while (current.kind === FluxTokenKind.KwPublic || current.kind === FluxTokenKind.KwPrivate || current.kind === FluxTokenKind.KwInternal) {
                    next()
                }
                if (current.kind === FluxTokenKind.KwInit) {
                    next()
                    expect(FluxTokenKind.LParen, "'('")
                    while (current.kind !== FluxTokenKind.RParen && current.kind !== FluxTokenKind.Eof) next()
                    expect(FluxTokenKind.RParen, "')'")
                    parseBlock()
                    skipSep()
                    continue
                }
                if (current.kind === FluxTokenKind.KwLet || current.kind === FluxTokenKind.KwVar) {
                    val isVar = next().kind === FluxTokenKind.KwVar
                    val fLine = current.line
                    val fName = expectIdent("属性名")
                    expect(FluxTokenKind.Colon, "':'")
                    val typeName = parseTypeName()
                    if (current.kind === FluxTokenKind.LBrace) {
                        next()
                        skipSep()
                        if (current.kind === FluxTokenKind.KwReturn) next()
                        val bodyExpr = parseExpr()
                        skipSep()
                        expect(FluxTokenKind.RBrace, "'}'")
                        fields.add(FluxFieldDecl(fName, isVar, typeName, null, bodyExpr, fLine))
                    } else {
                        val defExpr = if (current.kind === FluxTokenKind.Eq) {
                            next(); skipSep(); parseExpr()
                        } else null
                        fields.add(FluxFieldDecl(fName, isVar, typeName, defExpr, null, fLine))
                    }
                    skipSep()
                } else {
                    throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 ${current.line} 行编译错误：结构体 $name 内不支持的成员")
                }
            }
            expect(FluxTokenKind.RBrace, "'}'")
            return FluxStructDecl(name, isClass, fields, line)
        }

        private fun parseEnum(): FluxEnumDecl {
            val line = next().line
            val name = expectIdent("枚举名")
            if (current.kind === FluxTokenKind.Colon) {
                next()
                while (current.kind !== FluxTokenKind.LBrace && current.kind !== FluxTokenKind.Eof) next()
            }
            expect(FluxTokenKind.LBrace, "'{'")
            val cases = ArrayList<String>()
            val props = ArrayList<FluxEnumComputedProp>()
            skipSep()
            while (current.kind !== FluxTokenKind.RBrace && current.kind !== FluxTokenKind.Eof) {
                while (current.kind === FluxTokenKind.KwPublic || current.kind === FluxTokenKind.KwPrivate || current.kind === FluxTokenKind.KwInternal) {
                    next()
                }
                when (current.kind) {
                    FluxTokenKind.KwCase -> {
                        next()
                        while (true) {
                            cases.add(expectIdent("枚举项"))
                            if (current.kind === FluxTokenKind.Eq) { next(); parseExpr() }
                            if (current.kind === FluxTokenKind.Comma) next() else break
                        }
                        skipSep()
                    }
                    FluxTokenKind.KwVar -> {
                        val pLine = next().line
                        val pName = expectIdent("枚举计算属性名")
                        expect(FluxTokenKind.Colon, "':'")
                        val retType = parseTypeName()
                        val body = parseBlock()
                        props.add(FluxEnumComputedProp(pName, retType, body, pLine))
                        skipSep()
                    }
                    else -> throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 ${current.line} 行编译错误：枚举 $name 内不支持的成员")
                }
            }
            expect(FluxTokenKind.RBrace, "'}'")
            return FluxEnumDecl(name, cases, props, line)
        }

        private fun parseFunc(): FluxFuncDecl {
            val line = next().line
            val name = expectIdent("函数名")
            expect(FluxTokenKind.LParen, "'('")
            val params = ArrayList<FluxParamDecl>()
            skipSep()
            while (current.kind !== FluxTokenKind.RParen && current.kind !== FluxTokenKind.Eof) {
                val first = expectIdent("参数名")
                val label: String?
                val paramName: String
                if (current.kind === FluxTokenKind.Colon) {
                    label = if (first == "_") null else first
                    paramName = first
                } else {
                    label = if (first == "_") null else first
                    paramName = expectIdent("内部参数名")
                }
                expect(FluxTokenKind.Colon, "':'")
                val typeName = parseTypeName()
                val defExpr = if (current.kind === FluxTokenKind.Eq) {
                    next(); skipSep(); parseExpr()
                } else null
                params.add(FluxParamDecl(label, paramName, typeName, defExpr))
                skipSep()
                if (current.kind === FluxTokenKind.Comma) {
                    next(); skipSep()
                } else break
            }
            expect(FluxTokenKind.RParen, "')'")
            val retType = if (current.kind === FluxTokenKind.Arrow) {
                next(); parseTypeName()
            } else null
            val body = parseBlock()
            return FluxFuncDecl(name, params, retType, body, line)
        }

        private fun parseGlobal(): FluxGlobalDecl {
            val line = current.line
            val isVar = next().kind === FluxTokenKind.KwVar
            val name = expectIdent("全局变量名")
            val typeName = if (current.kind === FluxTokenKind.Colon) { next(); parseTypeName() } else null
            val initExpr = if (current.kind === FluxTokenKind.Eq) { next(); skipSep(); parseExpr() } else null
            return FluxGlobalDecl(name, isVar, typeName, initExpr, line)
        }

        private fun parseTypeName(): String {
            var base = if (current.kind === FluxTokenKind.LBracket) {
                next()
                val inner = parseTypeName()
                expect(FluxTokenKind.RBracket, "']'")
                "[$inner]"
            } else {
                expectIdent("类型名")
            }
            if (current.kind === FluxTokenKind.Question) {
                next()
                base += "?"
            }
            return base
        }

        private fun parseBlock(): List<FluxStmt> {
            skipSep()
            expect(FluxTokenKind.LBrace, "'{'")
            val stmts = ArrayList<FluxStmt>()
            skipSep()
            while (current.kind !== FluxTokenKind.RBrace && current.kind !== FluxTokenKind.Eof) {
                stmts.add(parseStmt())
                skipSep()
            }
            expect(FluxTokenKind.RBrace, "'}'")
            return stmts
        }

        private fun parseStmt(): FluxStmt {
            skipSep()
            val line = current.line
            return when (current.kind) {
                FluxTokenKind.KwLet, FluxTokenKind.KwVar -> {
                    val isVar = next().kind === FluxTokenKind.KwVar
                    val name = expectIdent("变量名")
                    val typeName = if (current.kind === FluxTokenKind.Colon) { next(); parseTypeName() } else null
                    val initExpr = if (current.kind === FluxTokenKind.Eq) { next(); skipSep(); parseExpr() } else null
                    FluxStmt.VarDecl(name, isVar, typeName, initExpr, line)
                }
                FluxTokenKind.KwIf -> parseIfStmt()
                FluxTokenKind.KwGuard -> {
                    next()
                    val conds = parseConditionList()
                    expect(FluxTokenKind.KwElse, "'else'")
                    FluxStmt.GuardStmt(conds, parseBlock(), line)
                }
                FluxTokenKind.KwSwitch -> parseSwitchStmt()
                FluxTokenKind.KwFor -> parseForStmt()
                FluxTokenKind.KwWhile -> {
                    next()
                    val cond = parseExpr()
                    FluxStmt.WhileStmt(cond, parseBlock(), line)
                }
                FluxTokenKind.KwBreak -> { next(); FluxStmt.BreakStmt(line) }
                FluxTokenKind.KwContinue -> { next(); FluxStmt.ContinueStmt(line) }
                FluxTokenKind.KwReturn -> {
                    next()
                    if (current.kind === FluxTokenKind.Newline || current.kind === FluxTokenKind.RBrace ||
                        current.kind === FluxTokenKind.Semicolon || current.kind === FluxTokenKind.Eof
                    ) {
                        FluxStmt.ReturnStmt(null, line)
                    } else {
                        FluxStmt.ReturnStmt(parseExpr(), line)
                    }
                }
                else -> {
                    val expr = parseExpr()
                    when (current.kind) {
                        FluxTokenKind.Eq -> { next(); skipSep(); FluxStmt.Assign(expr, FluxAssignOp.ASSIGN, parseExpr(), line) }
                        FluxTokenKind.PlusEq -> { next(); skipSep(); FluxStmt.Assign(expr, FluxAssignOp.ADD_ASSIGN, parseExpr(), line) }
                        FluxTokenKind.MinusEq -> { next(); skipSep(); FluxStmt.Assign(expr, FluxAssignOp.SUB_ASSIGN, parseExpr(), line) }
                        FluxTokenKind.StarEq -> { next(); skipSep(); FluxStmt.Assign(expr, FluxAssignOp.MUL_ASSIGN, parseExpr(), line) }
                        FluxTokenKind.SlashEq -> { next(); skipSep(); FluxStmt.Assign(expr, FluxAssignOp.DIV_ASSIGN, parseExpr(), line) }
                        else -> FluxStmt.ExprStmt(expr, line)
                    }
                }
            }
        }

        private fun parseConditionList(): List<FluxBindingCondition> {
            val conds = ArrayList<FluxBindingCondition>()
            while (true) {
                val cLine = current.line
                if (current.kind === FluxTokenKind.KwLet || current.kind === FluxTokenKind.KwVar) {
                    next()
                    val name = expectIdent("可选绑定变量名")
                    val expr = if (current.kind === FluxTokenKind.Eq) {
                        next(); skipSep(); parseExpr()
                    } else {
                        FluxExpr.Ident(name, cLine)
                    }
                    conds.add(FluxBindingCondition(name, expr, cLine))
                } else {
                    conds.add(FluxBindingCondition(null, parseExpr(), cLine))
                }
                if (current.kind === FluxTokenKind.Comma) {
                    next(); skipSep()
                } else break
            }
            return conds
        }

        private fun parseIfStmt(): FluxStmt {
            val line = next().line
            val conds = parseConditionList()
            val thenBody = parseBlock()
            var elseBody: List<FluxStmt>? = null
            val saved = pos
            skipSep()
            if (current.kind === FluxTokenKind.KwElse) {
                next()
                elseBody = if (current.kind === FluxTokenKind.KwIf) listOf(parseIfStmt()) else parseBlock()
            } else {
                pos = saved
            }
            return FluxStmt.IfStmt(conds, thenBody, elseBody, line)
        }

        private fun parseSwitchStmt(): FluxStmt {
            val line = next().line
            val subject = parseExpr()
            expect(FluxTokenKind.LBrace, "'{'")
            val cases = ArrayList<FluxSwitchCase>()
            skipSep()
            while (current.kind !== FluxTokenKind.RBrace && current.kind !== FluxTokenKind.Eof) {
                val cLine = current.line
                val patterns = ArrayList<FluxExpr>()
                when (current.kind) {
                    FluxTokenKind.KwCase -> {
                        next()
                        while (true) {
                            patterns.add(parseExpr())
                            if (current.kind === FluxTokenKind.Comma) next() else break
                        }
                        expect(FluxTokenKind.Colon, "':'")
                    }
                    FluxTokenKind.KwDefault -> {
                        next()
                        expect(FluxTokenKind.Colon, "':'")
                    }
                    else -> throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 ${current.line} 行编译错误：switch 内期望 case 或 default")
                }
                val body = ArrayList<FluxStmt>()
                skipSep()
                while (current.kind !== FluxTokenKind.KwCase && current.kind !== FluxTokenKind.KwDefault &&
                    current.kind !== FluxTokenKind.RBrace && current.kind !== FluxTokenKind.Eof
                ) {
                    body.add(parseStmt())
                    skipSep()
                }
                cases.add(FluxSwitchCase(patterns, body, cLine))
            }
            expect(FluxTokenKind.RBrace, "'}'")
            return FluxStmt.SwitchStmt(subject, cases, line)
        }

        private fun parseForStmt(): FluxStmt {
            val line = next().line
            val varName = expectIdent("循环变量名")
            expect(FluxTokenKind.KwIn, "'in'")
            val startOrIter = parseExpr()
            return when (current.kind) {
                FluxTokenKind.RangeHalfOpen -> {
                    next()
                    FluxStmt.ForRange(varName, startOrIter, parseExpr(), inclusive = false, parseBlock(), line)
                }
                FluxTokenKind.RangeClosed -> {
                    next()
                    FluxStmt.ForRange(varName, startOrIter, parseExpr(), inclusive = true, parseBlock(), line)
                }
                else -> FluxStmt.ForEach(varName, startOrIter, parseBlock(), line)
            }
        }

        fun parseExpr(): FluxExpr = parseTernary()

        private fun parseTernary(): FluxExpr {
            val cond = parseNilCoalesce()
            val saved = pos
            skipSep()
            if (current.kind === FluxTokenKind.Question) {
                val line = next().line
                skipSep()
                val thenExpr = parseExpr()
                skipSep()
                expect(FluxTokenKind.Colon, "':'")
                skipSep()
                val elseExpr = parseTernary()
                return FluxExpr.Ternary(cond, thenExpr, elseExpr, line)
            }
            pos = saved
            return cond
        }

        private fun parseNilCoalesce(): FluxExpr {
            var lhs = parseLogicalOr()
            while (true) {
                val saved = pos
                skipSep()
                if (current.kind === FluxTokenKind.QuestionQuestion) {
                    val line = next().line
                    skipSep()
                    lhs = FluxExpr.Binary(FluxBinOp.NIL_COALESCE, lhs, parseLogicalOr(), line)
                } else {
                    pos = saved
                    break
                }
            }
            return lhs
        }

        private fun parseLogicalOr(): FluxExpr {
            var lhs = parseLogicalAnd()
            while (true) {
                val saved = pos
                skipSep()
                if (current.kind === FluxTokenKind.OrOr) {
                    val line = next().line
                    skipSep()
                    lhs = FluxExpr.Binary(FluxBinOp.OR, lhs, parseLogicalAnd(), line)
                } else {
                    pos = saved
                    break
                }
            }
            return lhs
        }

        private fun parseLogicalAnd(): FluxExpr {
            var lhs = parseComparison()
            while (true) {
                val saved = pos
                skipSep()
                if (current.kind === FluxTokenKind.AndAnd) {
                    val line = next().line
                    skipSep()
                    lhs = FluxExpr.Binary(FluxBinOp.AND, lhs, parseComparison(), line)
                } else {
                    pos = saved
                    break
                }
            }
            return lhs
        }

        private fun parseComparison(): FluxExpr {
            var lhs = parseBitOr()
            while (true) {
                val op = when (current.kind) {
                    FluxTokenKind.EqEq -> FluxBinOp.EQ
                    FluxTokenKind.NotEq -> FluxBinOp.NOT_EQ
                    FluxTokenKind.Lt -> FluxBinOp.LT
                    FluxTokenKind.LtEq -> FluxBinOp.LT_EQ
                    FluxTokenKind.Gt -> FluxBinOp.GT
                    FluxTokenKind.GtEq -> FluxBinOp.GT_EQ
                    else -> null
                } ?: break
                val line = next().line
                skipSep()
                lhs = FluxExpr.Binary(op, lhs, parseBitOr(), line)
            }
            return lhs
        }

        private fun parseBitOr(): FluxExpr {
            var lhs = parseBitXor()
            while (current.kind === FluxTokenKind.BitOr) {
                val line = next().line; skipSep()
                lhs = FluxExpr.Binary(FluxBinOp.BIT_OR, lhs, parseBitXor(), line)
            }
            return lhs
        }

        private fun parseBitXor(): FluxExpr {
            var lhs = parseBitAnd()
            while (current.kind === FluxTokenKind.BitXor) {
                val line = next().line; skipSep()
                lhs = FluxExpr.Binary(FluxBinOp.BIT_XOR, lhs, parseBitAnd(), line)
            }
            return lhs
        }

        private fun parseBitAnd(): FluxExpr {
            var lhs = parseShift()
            while (current.kind === FluxTokenKind.BitAnd) {
                val line = next().line; skipSep()
                lhs = FluxExpr.Binary(FluxBinOp.BIT_AND, lhs, parseShift(), line)
            }
            return lhs
        }

        private fun parseShift(): FluxExpr {
            var lhs = parseAdditive()
            while (current.kind === FluxTokenKind.Shl || current.kind === FluxTokenKind.Shr) {
                val op = if (current.kind === FluxTokenKind.Shl) FluxBinOp.SHL else FluxBinOp.SHR
                val line = next().line; skipSep()
                lhs = FluxExpr.Binary(op, lhs, parseAdditive(), line)
            }
            return lhs
        }

        private fun parseAdditive(): FluxExpr {
            var lhs = parseMultiplicative()
            while (current.kind === FluxTokenKind.Plus || current.kind === FluxTokenKind.Minus) {
                val op = if (current.kind === FluxTokenKind.Plus) FluxBinOp.ADD else FluxBinOp.SUB
                val line = next().line; skipSep()
                lhs = FluxExpr.Binary(op, lhs, parseMultiplicative(), line)
            }
            return lhs
        }

        private fun parseMultiplicative(): FluxExpr {
            var lhs = parseUnary()
            while (current.kind === FluxTokenKind.Star || current.kind === FluxTokenKind.Slash || current.kind === FluxTokenKind.Percent) {
                val op = when (current.kind) {
                    FluxTokenKind.Star -> FluxBinOp.MUL
                    FluxTokenKind.Slash -> FluxBinOp.DIV
                    else -> FluxBinOp.MOD
                }
                val line = next().line; skipSep()
                lhs = FluxExpr.Binary(op, lhs, parseUnary(), line)
            }
            return lhs
        }

        private fun parseUnary(): FluxExpr = when (current.kind) {
            FluxTokenKind.Minus -> { val line = next().line; FluxExpr.Unary(FluxUnaryOp.NEG, parseUnary(), line) }
            FluxTokenKind.Plus -> { next(); parseUnary() }
            FluxTokenKind.Bang -> { val line = next().line; FluxExpr.Unary(FluxUnaryOp.NOT, parseUnary(), line) }
            else -> parsePostfix()
        }

        private fun parsePostfix(): FluxExpr {
            var expr = parsePrimary()
            while (true) {
                when (current.kind) {
                    FluxTokenKind.LParen -> {
                        val line = next().line
                        val args = ArrayList<FluxCallArg>()
                        skipSep()
                        while (current.kind !== FluxTokenKind.RParen && current.kind !== FluxTokenKind.Eof) {
                            var label: String? = null
                            val curKind = current.kind
                            if (curKind is FluxTokenKind.Ident && peek(1).kind === FluxTokenKind.Colon) {
                                label = curKind.name
                                next(); next(); skipSep()
                            } else if (curKind === FluxTokenKind.KwDefault && peek(1).kind === FluxTokenKind.Colon) {
                                label = "default"
                                next(); next(); skipSep()
                            }
                            args.add(FluxCallArg(label, parseExpr()))
                            skipSep()
                            if (current.kind === FluxTokenKind.Comma) { next(); skipSep() } else break
                        }
                        expect(FluxTokenKind.RParen, "')'")
                        expr = FluxExpr.Call(expr, args, line)
                    }
                    FluxTokenKind.Dot -> {
                        val line = next().line
                        expr = FluxExpr.Member(expr, expectIdent("成员名"), line)
                    }
                    FluxTokenKind.QuestionDot -> {
                        val line = next().line
                        expr = FluxExpr.OptionalMember(expr, expectIdent("可选链成员名"), line)
                    }
                    FluxTokenKind.LBracket -> {
                        val line = next().line
                        skipSep()
                        val idx = parseExpr()
                        skipSep()
                        expect(FluxTokenKind.RBracket, "']'")
                        expr = FluxExpr.Index(expr, idx, line)
                    }
                    else -> break
                }
            }
            return expr
        }

        private fun parsePrimary(): FluxExpr {
            val tok = current
            return when (val k = tok.kind) {
                FluxTokenKind.KwNil -> { next(); FluxExpr.NilLit(tok.line) }
                FluxTokenKind.KwTrue -> { next(); FluxExpr.BoolLit(true, tok.line) }
                FluxTokenKind.KwFalse -> { next(); FluxExpr.BoolLit(false, tok.line) }
                is FluxTokenKind.IntLit -> { next(); FluxExpr.IntLit(k.value, tok.line) }
                is FluxTokenKind.DoubleLit -> { next(); FluxExpr.DoubleLit(k.value, tok.line) }
                is FluxTokenKind.StringLit -> { next(); FluxExpr.StringLit(k.value, tok.line) }
                is FluxTokenKind.StringTemplate -> {
                    next()
                    val exprs = k.parts.map { part ->
                        when (part) {
                            is FluxStringTemplatePart.Literal -> FluxExpr.StringLit(part.text, tok.line)
                            is FluxStringTemplatePart.ExprSource -> {
                                val sub = ParserState(tokenize(part.source))
                                sub.skipSep()
                                sub.parseExpr()
                            }
                        }
                    }
                    FluxExpr.StringInterp(exprs, tok.line)
                }
                is FluxTokenKind.Ident -> { next(); FluxExpr.Ident(k.name, tok.line) }
                FluxTokenKind.Dot -> { next(); FluxExpr.ImplicitMember(expectIdent("枚举成员名"), tok.line) }
                FluxTokenKind.LParen -> {
                    next(); skipSep()
                    val inner = parseExpr()
                    skipSep()
                    expect(FluxTokenKind.RParen, "')'")
                    inner
                }
                FluxTokenKind.LBracket -> {
                    next(); skipSep()
                    val items = ArrayList<FluxExpr>()
                    while (current.kind !== FluxTokenKind.RBracket && current.kind !== FluxTokenKind.Eof) {
                        items.add(parseExpr())
                        skipSep()
                        if (current.kind === FluxTokenKind.Comma) { next(); skipSep() } else break
                    }
                    expect(FluxTokenKind.RBracket, "']'")
                    FluxExpr.ArrayLit(items, tok.line)
                }
                else -> throw FluxVMException(FluxVMException.Kind.COMPILE_ERROR, "第 ${tok.line} 行编译错误：无效表达式起始符")
            }
        }
    }
}
