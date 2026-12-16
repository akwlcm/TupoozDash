// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Lexer + Recursive-Descent / Pratt parser for the NinebotDash Swift theme language subset (`FluxSwift v1`).
public enum FluxParser {
    public static func parse(source: String) throws -> FluxModuleAST {
        let tokens = try tokenize(source)
        let p = ParserState(tokens: tokens)
        return try p.parseModule()
    }

    // MARK: - Lexer

    public static func tokenize(_ source: String) throws -> [FluxToken] {
        let chars = Array(source.unicodeScalars)
        let n = chars.count
        var i = 0
        var line = 1
        var col = 1
        var tokens: [FluxToken] = []
        tokens.reserveCapacity(max(64, n / 6))

        func advance() -> UnicodeScalar {
            let c = chars[i]
            i += 1
            if c == "\n" {
                line += 1
                col = 1
            } else {
                col += 1
            }
            return c
        }

        func peek(_ offset: Int = 0) -> UnicodeScalar? {
            let idx = i + offset
            return idx < n ? chars[idx] : nil
        }

        while i < n {
            let c = chars[i]
            let startLine = line
            let startCol = col

            // Whitespace (excluding newline)
            if c == " " || c == "\t" || c == "\r" {
                _ = advance()
                continue
            }
            if c == "\n" {
                _ = advance()
                if tokens.last?.kind != .newline {
                    tokens.append(FluxToken(kind: .newline, line: startLine, col: startCol))
                }
                continue
            }

            // Line comment `//`
            if c == "/" && peek(1) == "/" {
                while i < n && chars[i] != "\n" { _ = advance() }
                continue
            }

            // Block comment `/* ... */` (supports nesting)
            if c == "/" && peek(1) == "*" {
                _ = advance(); _ = advance()
                var depth = 1
                while i < n && depth > 0 {
                    if chars[i] == "/" && peek(1) == "*" {
                        depth += 1; _ = advance(); _ = advance()
                    } else if chars[i] == "*" && peek(1) == "/" {
                        depth -= 1; _ = advance(); _ = advance()
                    } else {
                        _ = advance()
                    }
                }
                if depth > 0 {
                    throw FluxVMError.compileError(line: startLine, message: "块注释 /* 未闭合")
                }
                continue
            }

            // String literal with optional `\(expr)` interpolation
            if c == "\"" {
                _ = advance()
                var parts: [FluxStringTemplatePart] = []
                var buf = ""
                var hasInterp = false
                var closed = false

                while i < n {
                    let ch = advance()
                    if ch == "\"" {
                        closed = true
                        break
                    }
                    if ch == "\n" {
                        throw FluxVMError.compileError(line: startLine, message: "字符串字面量未闭合")
                    }
                    if ch == "\\" {
                        guard i < n else {
                            throw FluxVMError.compileError(line: startLine, message: "字符串转义未完成")
                        }
                        let esc = advance()
                        if esc == "(" {
                            hasInterp = true
                            if !buf.isEmpty {
                                parts.append(.literal(buf))
                                buf = ""
                            }
                            let exprLine = line
                            var exprChars: [UnicodeScalar] = []
                            var pDepth = 1
                            var inSubStr = false
                            while i < n && pDepth > 0 {
                                let sc = advance()
                                if inSubStr {
                                    exprChars.append(sc)
                                    if sc == "\\" && i < n {
                                        exprChars.append(advance())
                                    } else if sc == "\"" {
                                        inSubStr = false
                                    }
                                } else {
                                    if sc == "\"" {
                                        inSubStr = true
                                        exprChars.append(sc)
                                    } else if sc == "(" {
                                        pDepth += 1
                                        exprChars.append(sc)
                                    } else if sc == ")" {
                                        pDepth -= 1
                                        if pDepth > 0 {
                                            exprChars.append(sc)
                                        }
                                    } else {
                                        exprChars.append(sc)
                                    }
                                }
                            }
                            if pDepth != 0 {
                                throw FluxVMError.compileError(line: exprLine, message: "字符串插值 \\(...) 括号未闭合")
                            }
                            let exprSrc = String(String.UnicodeScalarView(exprChars))
                            parts.append(.exprSource(exprSrc, exprLine))
                        } else {
                            switch esc {
                            case "n": buf.append("\n")
                            case "r": buf.append("\r")
                            case "t": buf.append("\t")
                            case "\"": buf.append("\"")
                            case "\\": buf.append("\\")
                            case "'": buf.append("'")
                            default: buf.unicodeScalars.append(esc)
                            }
                        }
                    } else {
                        buf.unicodeScalars.append(ch)
                    }
                }
                if !closed {
                    throw FluxVMError.compileError(line: startLine, message: "字符串字面量未闭合")
                }
                if hasInterp {
                    if !buf.isEmpty { parts.append(.literal(buf)) }
                    tokens.append(FluxToken(kind: .stringTemplate(parts), line: startLine, col: startCol))
                } else {
                    tokens.append(FluxToken(kind: .stringLit(buf), line: startLine, col: startCol))
                }
                continue
            }

            // Number literal (Int, Hex 0x..., Double with decimal or exponent)
            if isDigit(c) {
                var text = ""
                var isFloat = false
                if c == "0" && (peek(1) == "x" || peek(1) == "X") {
                    _ = advance(); _ = advance()
                    var hex = ""
                    while let p = peek(), isHexDigit(p) || p == "_" {
                        let d = advance()
                        if d != "_" { hex.unicodeScalars.append(d) }
                    }
                    guard let val = Int(hex, radix: 16) else {
                        throw FluxVMError.compileError(line: startLine, message: "无效的十六进制整数字面量：0x\(hex)")
                    }
                    tokens.append(FluxToken(kind: .intLit(val), line: startLine, col: startCol))
                    continue
                }
                while let p = peek(), isDigit(p) || p == "_" {
                    let d = advance()
                    if d != "_" { text.unicodeScalars.append(d) }
                }
                if peek() == ".", let after = peek(1), isDigit(after) {
                    isFloat = true
                    text.append(".")
                    _ = advance()
                    while let p = peek(), isDigit(p) || p == "_" {
                        let d = advance()
                        if d != "_" { text.unicodeScalars.append(d) }
                    }
                }
                if let e = peek(), e == "e" || e == "E" {
                    isFloat = true
                    text.unicodeScalars.append(advance())
                    if let sign = peek(), sign == "+" || sign == "-" {
                        text.unicodeScalars.append(advance())
                    }
                    while let p = peek(), isDigit(p) || p == "_" {
                        let d = advance()
                        if d != "_" { text.unicodeScalars.append(d) }
                    }
                }
                if isFloat {
                    guard let dv = Double(text) else {
                        throw FluxVMError.compileError(line: startLine, message: "无效的浮点数字面量：\(text)")
                    }
                    tokens.append(FluxToken(kind: .doubleLit(dv), line: startLine, col: startCol))
                } else {
                    guard let iv = Int(text) else {
                        throw FluxVMError.compileError(line: startLine, message: "无效的整数字面量：\(text)")
                    }
                    tokens.append(FluxToken(kind: .intLit(iv), line: startLine, col: startCol))
                }
                continue
            }

            // Identifier or Keyword
            if isIdentStart(c) {
                var ident = ""
                while let p = peek(), isIdentPart(p) {
                    ident.unicodeScalars.append(advance())
                }
                let kind: FluxTokenKind
                switch ident {
                case "import": kind = .kwImport
                case "public": kind = .kwPublic
                case "private": kind = .kwPrivate
                case "internal": kind = .kwInternal
                case "final": kind = .kwFinal
                case "struct": kind = .kwStruct
                case "class": kind = .kwClass
                case "enum": kind = .kwEnum
                case "case": kind = .kwCase
                case "func": kind = .kwFunc
                case "init": kind = .kwInit
                case "let": kind = .kwLet
                case "var": kind = .kwVar
                case "if": kind = .kwIf
                case "else": kind = .kwElse
                case "guard": kind = .kwGuard
                case "switch": kind = .kwSwitch
                case "default": kind = .kwDefault
                case "for": kind = .kwFor
                case "in": kind = .kwIn
                case "while": kind = .kwWhile
                case "break": kind = .kwBreak
                case "continue": kind = .kwContinue
                case "return": kind = .kwReturn
                case "true": kind = .kwTrue
                case "false": kind = .kwFalse
                case "nil": kind = .kwNil
                default: kind = .ident(ident)
                }
                tokens.append(FluxToken(kind: kind, line: startLine, col: startCol))
                continue
            }

            // Multi-char and single-char operators/punctuation
            let next1 = peek(1)
            let next2 = peek(2)
            switch c {
            case "(": _ = advance(); tokens.append(FluxToken(kind: .lParen, line: startLine, col: startCol))
            case ")": _ = advance(); tokens.append(FluxToken(kind: .rParen, line: startLine, col: startCol))
            case "{": _ = advance(); tokens.append(FluxToken(kind: .lBrace, line: startLine, col: startCol))
            case "}": _ = advance(); tokens.append(FluxToken(kind: .rBrace, line: startLine, col: startCol))
            case "[": _ = advance(); tokens.append(FluxToken(kind: .lBracket, line: startLine, col: startCol))
            case "]": _ = advance(); tokens.append(FluxToken(kind: .rBracket, line: startLine, col: startCol))
            case ",": _ = advance(); tokens.append(FluxToken(kind: .comma, line: startLine, col: startCol))
            case ":": _ = advance(); tokens.append(FluxToken(kind: .colon, line: startLine, col: startCol))
            case ";": _ = advance(); tokens.append(FluxToken(kind: .semicolon, line: startLine, col: startCol))
            case "%": _ = advance(); tokens.append(FluxToken(kind: .percent, line: startLine, col: startCol))
            case "^": _ = advance(); tokens.append(FluxToken(kind: .bitXor, line: startLine, col: startCol))
            case ".":
                if next1 == "." && next2 == "<" {
                    _ = advance(); _ = advance(); _ = advance()
                    tokens.append(FluxToken(kind: .rangeHalfOpen, line: startLine, col: startCol))
                } else if next1 == "." && next2 == "." {
                    _ = advance(); _ = advance(); _ = advance()
                    tokens.append(FluxToken(kind: .rangeClosed, line: startLine, col: startCol))
                } else {
                    _ = advance()
                    tokens.append(FluxToken(kind: .dot, line: startLine, col: startCol))
                }
            case "?":
                if next1 == "?" {
                    _ = advance(); _ = advance()
                    tokens.append(FluxToken(kind: .questionQuestion, line: startLine, col: startCol))
                } else if next1 == "." {
                    _ = advance(); _ = advance()
                    tokens.append(FluxToken(kind: .questionDot, line: startLine, col: startCol))
                } else {
                    _ = advance()
                    tokens.append(FluxToken(kind: .question, line: startLine, col: startCol))
                }
            case "-":
                if next1 == ">" {
                    _ = advance(); _ = advance()
                    tokens.append(FluxToken(kind: .arrow, line: startLine, col: startCol))
                } else if next1 == "=" {
                    _ = advance(); _ = advance()
                    tokens.append(FluxToken(kind: .minusEq, line: startLine, col: startCol))
                } else {
                    _ = advance()
                    tokens.append(FluxToken(kind: .minus, line: startLine, col: startCol))
                }
            case "+":
                if next1 == "=" {
                    _ = advance(); _ = advance()
                    tokens.append(FluxToken(kind: .plusEq, line: startLine, col: startCol))
                } else {
                    _ = advance()
                    tokens.append(FluxToken(kind: .plus, line: startLine, col: startCol))
                }
            case "*":
                if next1 == "=" {
                    _ = advance(); _ = advance()
                    tokens.append(FluxToken(kind: .starEq, line: startLine, col: startCol))
                } else {
                    _ = advance()
                    tokens.append(FluxToken(kind: .star, line: startLine, col: startCol))
                }
            case "/":
                if next1 == "=" {
                    _ = advance(); _ = advance()
                    tokens.append(FluxToken(kind: .slashEq, line: startLine, col: startCol))
                } else {
                    _ = advance()
                    tokens.append(FluxToken(kind: .slash, line: startLine, col: startCol))
                }
            case "=":
                if next1 == "=" {
                    _ = advance(); _ = advance()
                    tokens.append(FluxToken(kind: .eqEq, line: startLine, col: startCol))
                } else {
                    _ = advance()
                    tokens.append(FluxToken(kind: .eq, line: startLine, col: startCol))
                }
            case "!":
                if next1 == "=" {
                    _ = advance(); _ = advance()
                    tokens.append(FluxToken(kind: .notEq, line: startLine, col: startCol))
                } else {
                    _ = advance()
                    tokens.append(FluxToken(kind: .bang, line: startLine, col: startCol))
                }
            case "<":
                if next1 == "=" {
                    _ = advance(); _ = advance()
                    tokens.append(FluxToken(kind: .ltEq, line: startLine, col: startCol))
                } else if next1 == "<" {
                    _ = advance(); _ = advance()
                    tokens.append(FluxToken(kind: .shl, line: startLine, col: startCol))
                } else {
                    _ = advance()
                    tokens.append(FluxToken(kind: .lt, line: startLine, col: startCol))
                }
            case ">":
                if next1 == "=" {
                    _ = advance(); _ = advance()
                    tokens.append(FluxToken(kind: .gtEq, line: startLine, col: startCol))
                } else if next1 == ">" {
                    _ = advance(); _ = advance()
                    tokens.append(FluxToken(kind: .shr, line: startLine, col: startCol))
                } else {
                    _ = advance()
                    tokens.append(FluxToken(kind: .gt, line: startLine, col: startCol))
                }
            case "&":
                if next1 == "&" {
                    _ = advance(); _ = advance()
                    tokens.append(FluxToken(kind: .andAnd, line: startLine, col: startCol))
                } else if next1 == "*" || next1 == "+" || next1 == "-" {
                    // Swift wrapping operators `&*`, `&+`, `&-`
                    _ = advance()
                    let op = advance()
                    if op == "*" {
                        tokens.append(FluxToken(kind: .star, line: startLine, col: startCol))
                    } else if op == "+" {
                        tokens.append(FluxToken(kind: .plus, line: startLine, col: startCol))
                    } else {
                        tokens.append(FluxToken(kind: .minus, line: startLine, col: startCol))
                    }
                } else {
                    _ = advance()
                    tokens.append(FluxToken(kind: .bitAnd, line: startLine, col: startCol))
                }
            case "|":
                if next1 == "|" {
                    _ = advance(); _ = advance()
                    tokens.append(FluxToken(kind: .orOr, line: startLine, col: startCol))
                } else {
                    _ = advance()
                    tokens.append(FluxToken(kind: .bitOr, line: startLine, col: startCol))
                }
            default:
                throw FluxVMError.compileError(line: startLine, message: "不支持的字符：\(c)")
            }
        }

        tokens.append(FluxToken(kind: .eof, line: line, col: col))
        return tokens
    }

    private static func isDigit(_ s: UnicodeScalar) -> Bool { s.value >= 48 && s.value <= 57 }
    private static func isHexDigit(_ s: UnicodeScalar) -> Bool {
        isDigit(s) || (s.value >= 65 && s.value <= 70) || (s.value >= 97 && s.value <= 102)
    }
    private static func isIdentStart(_ s: UnicodeScalar) -> Bool {
        (s.value >= 65 && s.value <= 90) || (s.value >= 97 && s.value <= 122) || s == "_"
    }
    private static func isIdentPart(_ s: UnicodeScalar) -> Bool {
        isIdentStart(s) || isDigit(s)
    }

    // MARK: - Parser State

    private final class ParserState {
        let tokens: [FluxToken]
        var pos: Int = 0

        init(tokens: [FluxToken]) {
            self.tokens = tokens
        }

        var current: FluxToken { tokens[min(pos, tokens.count - 1)] }

        func peek(_ offset: Int = 1) -> FluxToken {
            tokens[min(pos + offset, tokens.count - 1)]
        }

        @discardableResult
        func next() -> FluxToken {
            let t = current
            if pos < tokens.count - 1 { pos += 1 }
            return t
        }

        func skipSep() {
            while current.kind == .newline || current.kind == .semicolon {
                _ = next()
            }
        }

        func expect(_ expected: FluxTokenKind, _ desc: String) throws -> FluxToken {
            if current.kind == expected {
                return next()
            }
            throw FluxVMError.compileError(line: current.line, message: "期望 \(desc)，实际遇到 \(current.kind)")
        }

        func expectIdent(_ desc: String) throws -> String {
            switch current.kind {
            case .ident(let s):
                _ = next()
                return s
            case .kwDefault:
                _ = next(); return "default"
            case .kwIn:
                _ = next(); return "in"
            default:
                throw FluxVMError.compileError(line: current.line, message: "期望\(desc)")
            }
        }

        func parseModule() throws -> FluxModuleAST {
            var structs: [FluxStructDecl] = []
            var enums: [FluxEnumDecl] = []
            var functions: [FluxFuncDecl] = []
            var globals: [FluxGlobalDecl] = []

            skipSep()
            while current.kind != .eof {
                let startLine = current.line

                if current.kind == .kwImport {
                    _ = next()
                    let modName = try expectIdent("模块名")
                    if modName != "Foundation" {
                        throw FluxVMError.compileError(
                            line: startLine,
                            message: "热加载主题仅允许 `import Foundation`，禁止导入 `\(modName)`"
                        )
                    }
                    skipSep()
                    continue
                }

                // Consume optional access modifiers
                while current.kind == .kwPublic || current.kind == .kwPrivate || current.kind == .kwInternal || current.kind == .kwFinal {
                    _ = next()
                }

                switch current.kind {
                case .kwStruct:
                    structs.append(try parseStruct(isClass: false))
                case .kwClass:
                    structs.append(try parseStruct(isClass: true))
                case .kwEnum:
                    enums.append(try parseEnum())
                case .kwFunc:
                    functions.append(try parseFunc())
                case .kwLet, .kwVar:
                    globals.append(try parseGlobal())
                default:
                    throw FluxVMError.compileError(line: current.line, message: "不支持的顶层声明：\(current.kind)")
                }
                skipSep()
            }
            return FluxModuleAST(structs: structs, enums: enums, functions: functions, globals: globals)
        }

        private func parseStruct(isClass: Bool) throws -> FluxStructDecl {
            let line = next().line
            let name = try expectIdent("结构体/类名")
            // Skip optional protocol conformances `: Equatable, Sendable`
            if current.kind == .colon {
                _ = next()
                while current.kind != .lBrace && current.kind != .eof {
                    _ = next()
                }
            }
            _ = try expect(.lBrace, "'{'")
            var fields: [FluxFieldDecl] = []
            skipSep()
            while current.kind != .rBrace && current.kind != .eof {
                while current.kind == .kwPublic || current.kind == .kwPrivate || current.kind == .kwInternal {
                    _ = next()
                }
                if current.kind == .kwInit {
                    // Allow empty `init() {}`
                    _ = next()
                    _ = try expect(.lParen, "'('")
                    while current.kind != .rParen && current.kind != .eof { _ = next() }
                    _ = try expect(.rParen, "')'")
                    _ = try parseBlock()
                    skipSep()
                    continue
                }
                if current.kind == .kwLet || current.kind == .kwVar {
                    let isVar = (next().kind == .kwVar)
                    let fLine = current.line
                    let fName = try expectIdent("属性名")
                    _ = try expect(.colon, "':'")
                    let typeName = try parseTypeName()
                    if current.kind == .lBrace {
                        // Computed read-only property `var foo: Double { expr }`
                        _ = next()
                        skipSep()
                        if current.kind == .kwReturn { _ = next() }
                        let bodyExpr = try parseExpr()
                        skipSep()
                        _ = try expect(.rBrace, "'}'")
                        fields.append(FluxFieldDecl(
                            name: fName, isVar: isVar, typeName: typeName,
                            defaultExpr: nil, computedBody: bodyExpr, line: fLine
                        ))
                    } else {
                        var defExpr: FluxExpr? = nil
                        if current.kind == .eq {
                            _ = next()
                            skipSep()
                            defExpr = try parseExpr()
                        }
                        fields.append(FluxFieldDecl(
                            name: fName, isVar: isVar, typeName: typeName,
                            defaultExpr: defExpr, computedBody: nil, line: fLine
                        ))
                    }
                    skipSep()
                } else {
                    throw FluxVMError.compileError(line: current.line, message: "结构体 \(name) 内不支持的成员语法")
                }
            }
            _ = try expect(.rBrace, "'}'")
            return FluxStructDecl(name: name, isClass: isClass, fields: fields, line: line)
        }

        private func parseEnum() throws -> FluxEnumDecl {
            let line = next().line
            let name = try expectIdent("枚举名")
            if current.kind == .colon {
                _ = next()
                while current.kind != .lBrace && current.kind != .eof { _ = next() }
            }
            _ = try expect(.lBrace, "'{'")
            var cases: [String] = []
            var computedProps: [FluxEnumComputedProp] = []
            skipSep()
            while current.kind != .rBrace && current.kind != .eof {
                while current.kind == .kwPublic || current.kind == .kwPrivate || current.kind == .kwInternal {
                    _ = next()
                }
                if current.kind == .kwCase {
                    _ = next()
                    repeat {
                        let cName = try expectIdent("枚举项名")
                        cases.append(cName)
                        if current.kind == .eq {
                            _ = next()
                            _ = try parseExpr() // Ignore raw value literal
                        }
                        if current.kind == .comma { _ = next() } else { break }
                    } while true
                    skipSep()
                } else if current.kind == .kwVar {
                    let pLine = next().line
                    let pName = try expectIdent("枚举计算属性名")
                    _ = try expect(.colon, "':'")
                    let retType = try parseTypeName()
                    let body = try parseBlock()
                    computedProps.append(FluxEnumComputedProp(name: pName, returnType: retType, body: body, line: pLine))
                    skipSep()
                } else {
                    throw FluxVMError.compileError(line: current.line, message: "枚举 \(name) 内不支持的成员语法")
                }
            }
            _ = try expect(.rBrace, "'}'")
            return FluxEnumDecl(name: name, cases: cases, computedProps: computedProps, line: line)
        }

        private func parseFunc() throws -> FluxFuncDecl {
            let line = next().line
            let name = try expectIdent("函数名")
            _ = try expect(.lParen, "'('")
            var params: [FluxParamDecl] = []
            skipSep()
            while current.kind != .rParen && current.kind != .eof {
                let first = try expectIdent("参数名")
                let label: String?
                let paramName: String
                if current.kind == .colon {
                    label = first == "_" ? nil : first
                    paramName = first
                } else {
                    label = first == "_" ? nil : first
                    paramName = try expectIdent("内部参数名")
                }
                _ = try expect(.colon, "':'")
                let typeName = try parseTypeName()
                var defExpr: FluxExpr? = nil
                if current.kind == .eq {
                    _ = next()
                    defExpr = try parseExpr()
                }
                params.append(FluxParamDecl(label: label, name: paramName, typeName: typeName, defaultExpr: defExpr))
                skipSep()
                if current.kind == .comma {
                    _ = next()
                    skipSep()
                } else {
                    break
                }
            }
            _ = try expect(.rParen, "')'")
            var retType: String? = nil
            if current.kind == .arrow {
                _ = next()
                retType = try parseTypeName()
            }
            let body = try parseBlock()
            return FluxFuncDecl(name: name, params: params, returnType: retType, body: body, line: line)
        }

        private func parseGlobal() throws -> FluxGlobalDecl {
            let line = current.line
            let isVar = (next().kind == .kwVar)
            let name = try expectIdent("全局变量名")
            var typeName: String? = nil
            if current.kind == .colon {
                _ = next()
                typeName = try parseTypeName()
            }
            var initExpr: FluxExpr? = nil
            if current.kind == .eq {
                _ = next()
                skipSep()
                initExpr = try parseExpr()
            }
            return FluxGlobalDecl(name: name, isVar: isVar, typeName: typeName, initExpr: initExpr, line: line)
        }

        private func parseTypeName() throws -> String {
            var base: String
            if current.kind == .lBracket {
                _ = next()
                let inner = try parseTypeName()
                _ = try expect(.rBracket, "']'")
                base = "[\(inner)]"
            } else {
                base = try expectIdent("类型名")
            }
            if current.kind == .question {
                _ = next()
                base += "?"
            }
            return base
        }

        private func parseBlock() throws -> [FluxStmt] {
            skipSep()
            _ = try expect(.lBrace, "'{'")
            var stmts: [FluxStmt] = []
            skipSep()
            while current.kind != .rBrace && current.kind != .eof {
                stmts.append(try parseStmt())
                skipSep()
            }
            _ = try expect(.rBrace, "'}'")
            return stmts
        }

        private func parseStmt() throws -> FluxStmt {
            skipSep()
            let line = current.line
            switch current.kind {
            case .kwLet, .kwVar:
                let isVar = (next().kind == .kwVar)
                let name = try expectIdent("变量名")
                var typeName: String? = nil
                if current.kind == .colon {
                    _ = next()
                    typeName = try parseTypeName()
                }
                var initExpr: FluxExpr? = nil
                if current.kind == .eq {
                    _ = next()
                    skipSep()
                    initExpr = try parseExpr()
                }
                return .varDecl(name: name, isVar: isVar, typeName: typeName, initExpr: initExpr, line: line)

            case .kwIf:
                return try parseIfStmt()

            case .kwGuard:
                _ = next()
                let conditions = try parseConditionList()
                _ = try expect(.kwElse, "'else'")
                let elseBody = try parseBlock()
                return .guardStmt(conditions: conditions, elseBody: elseBody, line: line)

            case .kwSwitch:
                return try parseSwitchStmt()

            case .kwFor:
                return try parseForStmt()

            case .kwWhile:
                _ = next()
                let cond = try parseExpr()
                let body = try parseBlock()
                return .whileStmt(cond: cond, body: body, line: line)

            case .kwBreak:
                _ = next()
                return .breakStmt(line)

            case .kwContinue:
                _ = next()
                return .continueStmt(line)

            case .kwReturn:
                _ = next()
                if current.kind == .newline || current.kind == .rBrace || current.kind == .semicolon || current.kind == .eof {
                    return .returnStmt(nil, line)
                }
                let val = try parseExpr()
                return .returnStmt(val, line)

            default:
                let expr = try parseExpr()
                switch current.kind {
                case .eq:
                    _ = next(); skipSep()
                    return .assign(target: expr, op: .assign, value: try parseExpr(), line: line)
                case .plusEq:
                    _ = next(); skipSep()
                    return .assign(target: expr, op: .addAssign, value: try parseExpr(), line: line)
                case .minusEq:
                    _ = next(); skipSep()
                    return .assign(target: expr, op: .subAssign, value: try parseExpr(), line: line)
                case .starEq:
                    _ = next(); skipSep()
                    return .assign(target: expr, op: .mulAssign, value: try parseExpr(), line: line)
                case .slashEq:
                    _ = next(); skipSep()
                    return .assign(target: expr, op: .divAssign, value: try parseExpr(), line: line)
                default:
                    return .exprStmt(expr, line)
                }
            }
        }

        private func parseConditionList() throws -> [FluxBindingCondition] {
            var conds: [FluxBindingCondition] = []
            repeat {
                let cLine = current.line
                if current.kind == .kwLet || current.kind == .kwVar {
                    _ = next()
                    let name = try expectIdent("可选绑定变量名")
                    let expr: FluxExpr
                    if current.kind == .eq {
                        _ = next()
                        expr = try parseExpr()
                    } else {
                        // Swift shorthand `if let foo { ... }`
                        expr = .ident(name, cLine)
                    }
                    conds.append(FluxBindingCondition(name: name, expr: expr, line: cLine))
                } else {
                    let expr = try parseExpr()
                    conds.append(FluxBindingCondition(name: nil, expr: expr, line: cLine))
                }
                if current.kind == .comma {
                    _ = next()
                    skipSep()
                } else {
                    break
                }
            } while true
            return conds
        }

        private func parseIfStmt() throws -> FluxStmt {
            let line = next().line
            let conditions = try parseConditionList()
            let thenBody = try parseBlock()
            var elseBody: [FluxStmt]? = nil
            // Peek past newlines for `else` if immediately following on same or next line
            let savedPos = pos
            skipSep()
            if current.kind == .kwElse {
                _ = next()
                if current.kind == .kwIf {
                    elseBody = [try parseIfStmt()]
                } else {
                    elseBody = try parseBlock()
                }
            } else {
                pos = savedPos
            }
            return .ifStmt(conditions: conditions, thenBody: thenBody, elseBody: elseBody, line: line)
        }

        private func parseSwitchStmt() throws -> FluxStmt {
            let line = next().line
            let subject = try parseExpr()
            _ = try expect(.lBrace, "'{'")
            var cases: [FluxSwitchCase] = []
            skipSep()
            while current.kind != .rBrace && current.kind != .eof {
                let cLine = current.line
                var patterns: [FluxExpr] = []
                if current.kind == .kwCase {
                    _ = next()
                    repeat {
                        patterns.append(try parseExpr())
                        if current.kind == .comma { _ = next() } else { break }
                    } while true
                    _ = try expect(.colon, "':'")
                } else if current.kind == .kwDefault {
                    _ = next()
                    _ = try expect(.colon, "':'")
                } else {
                    throw FluxVMError.compileError(line: current.line, message: "switch 内期望 case 或 default")
                }
                var body: [FluxStmt] = []
                skipSep()
                while current.kind != .kwCase && current.kind != .kwDefault && current.kind != .rBrace && current.kind != .eof {
                    body.append(try parseStmt())
                    skipSep()
                }
                cases.append(FluxSwitchCase(patterns: patterns, body: body, line: cLine))
            }
            _ = try expect(.rBrace, "'}'")
            return .switchStmt(subject: subject, cases: cases, line: line)
        }

        private func parseForStmt() throws -> FluxStmt {
            let line = next().line
            let varName = try expectIdent("循环变量名")
            _ = try expect(.kwIn, "'in'")
            let startOrIter = try parseExpr()
            if current.kind == .rangeHalfOpen {
                _ = next()
                let end = try parseExpr()
                let body = try parseBlock()
                return .forRange(varName: varName, start: startOrIter, end: end, inclusive: false, body: body, line: line)
            } else if current.kind == .rangeClosed {
                _ = next()
                let end = try parseExpr()
                let body = try parseBlock()
                return .forRange(varName: varName, start: startOrIter, end: end, inclusive: true, body: body, line: line)
            } else {
                let body = try parseBlock()
                return .forEach(varName: varName, iterable: startOrIter, body: body, line: line)
            }
        }

        // MARK: - Expressions (Pratt Precedence Climbing)

        func parseExpr() throws -> FluxExpr {
            try parseTernary()
        }

        private func parseTernary() throws -> FluxExpr {
            let cond = try parseNilCoalesce()
            let saved = pos
            skipSep()
            if current.kind == .question {
                let line = next().line
                skipSep()
                let thenExpr = try parseExpr()
                skipSep()
                _ = try expect(.colon, "':'")
                skipSep()
                let elseExpr = try parseTernary()
                return .ternary(cond, thenExpr, elseExpr, line)
            }
            pos = saved
            return cond
        }

        private func parseNilCoalesce() throws -> FluxExpr {
            var lhs = try parseLogicalOr()
            while true {
                let saved = pos
                skipSep()
                if current.kind == .questionQuestion {
                    let line = next().line
                    skipSep()
                    let rhs = try parseLogicalOr()
                    lhs = .binary(.nilCoalesce, lhs, rhs, line)
                } else {
                    pos = saved
                    break
                }
            }
            return lhs
        }

        private func parseLogicalOr() throws -> FluxExpr {
            var lhs = try parseLogicalAnd()
            while true {
                let saved = pos
                skipSep()
                if current.kind == .orOr {
                    let line = next().line
                    skipSep()
                    let rhs = try parseLogicalAnd()
                    lhs = .binary(.or, lhs, rhs, line)
                } else {
                    pos = saved
                    break
                }
            }
            return lhs
        }

        private func parseLogicalAnd() throws -> FluxExpr {
            var lhs = try parseComparison()
            while true {
                let saved = pos
                skipSep()
                if current.kind == .andAnd {
                    let line = next().line
                    skipSep()
                    let rhs = try parseComparison()
                    lhs = .binary(.and, lhs, rhs, line)
                } else {
                    pos = saved
                    break
                }
            }
            return lhs
        }

        private func parseComparison() throws -> FluxExpr {
            var lhs = try parseBitOr()
            while true {
                let op: FluxBinOp?
                switch current.kind {
                case .eqEq: op = .eq
                case .notEq: op = .notEq
                case .lt: op = .lt
                case .ltEq: op = .ltEq
                case .gt: op = .gt
                case .gtEq: op = .gtEq
                default: op = nil
                }
                guard let binOp = op else { break }
                let line = next().line
                skipSep()
                let rhs = try parseBitOr()
                lhs = .binary(binOp, lhs, rhs, line)
            }
            return lhs
        }

        private func parseBitOr() throws -> FluxExpr {
            var lhs = try parseBitXor()
            while current.kind == .bitOr {
                let line = next().line
                skipSep()
                lhs = .binary(.bitOr, lhs, try parseBitXor(), line)
            }
            return lhs
        }

        private func parseBitXor() throws -> FluxExpr {
            var lhs = try parseBitAnd()
            while current.kind == .bitXor {
                let line = next().line
                skipSep()
                lhs = .binary(.bitXor, lhs, try parseBitAnd(), line)
            }
            return lhs
        }

        private func parseBitAnd() throws -> FluxExpr {
            var lhs = try parseShift()
            while current.kind == .bitAnd {
                let line = next().line
                skipSep()
                lhs = .binary(.bitAnd, lhs, try parseShift(), line)
            }
            return lhs
        }

        private func parseShift() throws -> FluxExpr {
            var lhs = try parseAdditive()
            while current.kind == .shl || current.kind == .shr {
                let op: FluxBinOp = (current.kind == .shl) ? .shl : .shr
                let line = next().line
                skipSep()
                lhs = .binary(op, lhs, try parseAdditive(), line)
            }
            return lhs
        }

        private func parseAdditive() throws -> FluxExpr {
            var lhs = try parseMultiplicative()
            while true {
                if current.kind == .plus || current.kind == .minus {
                    let op: FluxBinOp = (current.kind == .plus) ? .add : .sub
                    let line = next().line
                    skipSep()
                    lhs = .binary(op, lhs, try parseMultiplicative(), line)
                } else {
                    break
                }
            }
            return lhs
        }

        private func parseMultiplicative() throws -> FluxExpr {
            var lhs = try parseUnary()
            while current.kind == .star || current.kind == .slash || current.kind == .percent {
                let op: FluxBinOp
                switch current.kind {
                case .star: op = .mul
                case .slash: op = .div
                default: op = .mod
                }
                let line = next().line
                skipSep()
                lhs = .binary(op, lhs, try parseUnary(), line)
            }
            return lhs
        }

        private func parseUnary() throws -> FluxExpr {
            if current.kind == .minus {
                let line = next().line
                return .unary(.neg, try parseUnary(), line)
            }
            if current.kind == .plus {
                _ = next()
                return try parseUnary()
            }
            if current.kind == .bang {
                let line = next().line
                return .unary(.not, try parseUnary(), line)
            }
            return try parsePostfix()
        }

        private func parsePostfix() throws -> FluxExpr {
            var expr = try parsePrimary()
            while true {
                if current.kind == .lParen {
                    let line = next().line
                    var args: [FluxCallArg] = []
                    skipSep()
                    while current.kind != .rParen && current.kind != .eof {
                        var label: String? = nil
                        if case .ident(let maybeLabel) = current.kind, peek(1).kind == .colon {
                            label = maybeLabel
                            _ = next()
                            _ = next()
                            skipSep()
                        } else if current.kind == .kwDefault, peek(1).kind == .colon {
                            label = "default"
                            _ = next()
                            _ = next()
                            skipSep()
                        }
                        let val = try parseExpr()
                        args.append(FluxCallArg(label: label, expr: val))
                        skipSep()
                        if current.kind == .comma {
                            _ = next()
                            skipSep()
                        } else {
                            break
                        }
                    }
                    _ = try expect(.rParen, "')'")
                    expr = .call(expr, args, line)
                } else if current.kind == .dot {
                    let line = next().line
                    let member = try expectIdent("成员名")
                    expr = .member(expr, member, line)
                } else if current.kind == .questionDot {
                    let line = next().line
                    let member = try expectIdent("可选链成员名")
                    expr = .optionalMember(expr, member, line)
                } else if current.kind == .lBracket {
                    let line = next().line
                    skipSep()
                    let idx = try parseExpr()
                    skipSep()
                    _ = try expect(.rBracket, "']'")
                    expr = .index(expr, idx, line)
                } else {
                    break
                }
            }
            return expr
        }

        private func parsePrimary() throws -> FluxExpr {
            let tok = current
            switch tok.kind {
            case .kwNil:
                _ = next(); return .nilLit(tok.line)
            case .kwTrue:
                _ = next(); return .boolLit(true, tok.line)
            case .kwFalse:
                _ = next(); return .boolLit(false, tok.line)
            case .intLit(let v):
                _ = next(); return .intLit(v, tok.line)
            case .doubleLit(let v):
                _ = next(); return .doubleLit(v, tok.line)
            case .stringLit(let s):
                _ = next(); return .stringLit(s, tok.line)
            case .stringTemplate(let parts):
                _ = next()
                var exprs: [FluxExpr] = []
                for p in parts {
                    switch p {
                    case .literal(let s):
                        exprs.append(.stringLit(s, tok.line))
                    case .exprSource(let src, let ln):
                        let subTokens = try FluxParser.tokenize(src)
                        let subParser = ParserState(tokens: subTokens)
                        subParser.skipSep()
                        let parsed = try subParser.parseExpr()
                        exprs.append(parsed)
                        _ = ln
                    }
                }
                return .stringInterp(exprs, tok.line)
            case .ident(let name):
                _ = next(); return .ident(name, tok.line)
            case .dot:
                _ = next()
                let member = try expectIdent("枚举成员名")
                return .implicitMember(member, tok.line)
            case .lParen:
                _ = next()
                skipSep()
                let inner = try parseExpr()
                skipSep()
                _ = try expect(.rParen, "')'")
                return inner
            case .lBracket:
                _ = next()
                var items: [FluxExpr] = []
                skipSep()
                while current.kind != .rBracket && current.kind != .eof {
                    items.append(try parseExpr())
                    skipSep()
                    if current.kind == .comma {
                        _ = next()
                        skipSep()
                    } else {
                        break
                    }
                }
                _ = try expect(.rBracket, "']'")
                return .arrayLit(items, tok.line)
            default:
                throw FluxVMError.compileError(line: tok.line, message: "无效表达式起始符：\(tok.kind)")
            }
        }
    }
}
