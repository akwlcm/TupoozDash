// Copyright (c) 2026 cixiangtao
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// @ninebot-theme
// id: pocketarcade
// swiftCase: pocketArcade
// kotlinCase: POCKET_ARCADE
// tier: community
// order: 1070
// name: 掌上街机
// shortTag: 口袋骑手
// subtitle: 街机时速 · 本次极速 · 24 小时时钟
// description: 橙色街机显示实时时速，底栏两侧常驻本次极速与当前时间。骑手上方显示整瓦功率或纵向 G，开启导航后骑手切换为路线并避开原车浮窗。
// author: cixiangtao
// authorUrl: https://github.com/cixiangtao
// appearance: dark
// brands: all
// screens: all
// tags: pixel
// entry: drawPocketArcadeTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: false

private let pocketPlum = rgba(69.0, 20.0, 78.0)
private let pocketRail = rgba(47.0, 13.0, 53.0)
private let pocketCream = rgba(255.0, 245.0, 196.0)
private let pocketMint = rgba(129.0, 235.0, 149.0)
private let pocketPalette = DashThemePalette(
    isDark: true, bgPrimary: pocketRail, surfaceFill: pocketPlum,
    surfaceStroke: rgba(133.0, 65.0, 137.0), trackFill: rgba(91.0, 46.0, 99.0),
    textPrimary: pocketCream, textSecondary: rgba(246.0, 219.0, 208.0), textMuted: rgba(218.0, 178.0, 209.0),
    accentPrimary: pocketMint, accentSecondary: rgba(255.0, 139.0, 81.0), accentWarn: rgba(255.0, 204.0, 86.0),
    accentDanger: rgba(255.0, 109.0, 99.0), accentRegen: pocketMint
)

private func pocketBox(_ r: DashRect, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> DashRect {
    return DashRect(x: r.x + x * r.width, y: r.y + y * r.height, width: w * r.width, height: h * r.height)
}

// Seven scanlines per glyph. Punctuation has its own advance, so timestamps and
// fractional kilometers remain legible on the small TFT without widening the dots.
private struct PocketGlyph {
    let symbol: String
    let width: Int
    let rows: [Int]
}

private let pocketBlank = PocketGlyph(symbol: " ", width: 2, rows: [0, 0, 0, 0, 0, 0, 0])
private let pocketGlyphs = [
    PocketGlyph(symbol: "0", width: 5, rows: [14, 27, 27, 27, 27, 27, 14]),
    PocketGlyph(symbol: "1", width: 5, rows: [6, 14, 6, 6, 6, 6, 15]),
    PocketGlyph(symbol: "2", width: 5, rows: [14, 27, 3, 6, 12, 24, 31]),
    PocketGlyph(symbol: "3", width: 5, rows: [30, 3, 3, 14, 3, 3, 30]),
    PocketGlyph(symbol: "4", width: 5, rows: [6, 14, 22, 22, 31, 6, 6]),
    PocketGlyph(symbol: "5", width: 5, rows: [31, 24, 24, 30, 3, 3, 30]),
    PocketGlyph(symbol: "6", width: 5, rows: [14, 24, 24, 30, 27, 27, 14]),
    PocketGlyph(symbol: "7", width: 5, rows: [31, 3, 6, 6, 12, 12, 12]),
    PocketGlyph(symbol: "8", width: 5, rows: [14, 27, 27, 14, 27, 27, 14]),
    PocketGlyph(symbol: "9", width: 5, rows: [14, 27, 27, 15, 3, 3, 14]),
    PocketGlyph(symbol: "-", width: 4, rows: [0, 0, 0, 15, 0, 0, 0]),
    PocketGlyph(symbol: ".", width: 1, rows: [0, 0, 0, 0, 0, 0, 1]),
    PocketGlyph(symbol: ":", width: 1, rows: [0, 1, 1, 0, 1, 1, 0]),
    PocketGlyph(symbol: "/", width: 5, rows: [1, 1, 2, 4, 8, 16, 16]),
    PocketGlyph(symbol: "%", width: 5, rows: [25, 26, 2, 4, 8, 11, 19]),
    PocketGlyph(symbol: "~", width: 5, rows: [0, 0, 0, 9, 22, 0, 0]),
    PocketGlyph(symbol: "A", width: 5, rows: [14, 17, 17, 31, 17, 17, 17]),
    PocketGlyph(symbol: "C", width: 5, rows: [14, 17, 16, 16, 16, 17, 14]),
    PocketGlyph(symbol: "D", width: 5, rows: [30, 17, 17, 17, 17, 17, 30]),
    PocketGlyph(symbol: "E", width: 5, rows: [31, 16, 16, 30, 16, 16, 31]),
    PocketGlyph(symbol: "G", width: 5, rows: [14, 17, 16, 23, 17, 17, 14]),
    PocketGlyph(symbol: "H", width: 5, rows: [17, 17, 17, 31, 17, 17, 17]),
    PocketGlyph(symbol: "I", width: 3, rows: [7, 2, 2, 2, 2, 2, 7]),
    PocketGlyph(symbol: "K", width: 5, rows: [17, 18, 20, 24, 20, 18, 17]),
    PocketGlyph(symbol: "M", width: 5, rows: [17, 27, 21, 21, 17, 17, 17]),
    PocketGlyph(symbol: "N", width: 5, rows: [17, 25, 25, 21, 19, 19, 17]),
    PocketGlyph(symbol: "R", width: 5, rows: [30, 17, 17, 30, 20, 18, 17]),
    PocketGlyph(symbol: "T", width: 5, rows: [31, 4, 4, 4, 4, 4, 4])
]
private let pocketBitWeights = [16, 8, 4, 2, 1]

private func pocketGlyph(_ symbol: String) -> PocketGlyph {
    for glyph in pocketGlyphs {
        if glyph.symbol == symbol {
            return glyph
        }
    }
    return pocketBlank
}

private func pocketLabel(_ canvas: DashCanvas, _ text: String, _ bounds: DashRect, _ color: DashColor) {
    var columns = -1
    for ch in text {
        columns += pocketGlyph("\(ch)").width + 1
    }
    guard columns > 0 else { return }
    let pixel = dMin(bounds.width / toDouble(columns), bounds.height / 7.0)
    let top = bounds.midY - 3.5 * pixel
    var x = bounds.midX - toDouble(columns) * pixel * 0.5
    let path = DashPath()
    for ch in text {
        let glyph = pocketGlyph("\(ch)")
        for row in 0..<7 {
            let y = toDouble(roundInt(top + toDouble(row) * pixel))
            let yEnd = toDouble(roundInt(top + toDouble(row + 1) * pixel))
            var col = 0
            while col < glyph.width {
                let start = col
                while col < glyph.width && (glyph.rows[row] / pocketBitWeights[5 - glyph.width + col]) % 2 == 1 {
                    col += 1
                }
                if col > start {
                    let left = toDouble(roundInt(x + toDouble(start) * pixel))
                    let right = toDouble(roundInt(x + toDouble(col) * pixel))
                    path.addRect(DashRect(x: left, y: y, width: right - left, height: yEnd - y))
                } else {
                    col += 1
                }
            }
        }
        x += toDouble(glyph.width + 1) * pixel
    }
    canvas.fillPath(path: path, color: color)
}

// The cabinet art is laid out on a 64 × 74 pixel grid, including its feet.
// The outer CRT is static. The inset returned by the cabinet keeps live digits
// and units clear of the screen glints and the ball-top joystick.
private let pocketArtInk = rgba(24.0, 16.0, 32.0)
private let pocketArtCream = rgba(255.0, 241.0, 198.0)
private let pocketArtCoral = rgba(249.0, 110.0, 64.0)
private let pocketArtLight = rgba(255.0, 162.0, 100.0)
private let pocketArtRed = rgba(211.0, 68.0, 61.0)
private let pocketArtMint = rgba(144.0, 240.0, 178.0)
private let pocketArtJade = rgba(77.0, 173.0, 140.0)

private func pocketArtBox(_ canvas: DashCanvas, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ color: DashColor) {
    canvas.fillRect(rect: DashRect(x: x, y: y, width: w, height: h), color: color)
}

// A square panel with one stair step cut from each corner.
private func pocketArtPanel(_ canvas: DashCanvas, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ cut: Double, _ color: DashColor) {
    let p = DashPath()
    p.moveTo(x + cut, y)
    p.lineTo(x + w - cut, y)
    p.lineTo(x + w - cut, y + cut)
    p.lineTo(x + w, y + cut)
    p.lineTo(x + w, y + h - cut)
    p.lineTo(x + w - cut, y + h - cut)
    p.lineTo(x + w - cut, y + h)
    p.lineTo(x + cut, y + h)
    p.lineTo(x + cut, y + h - cut)
    p.lineTo(x, y + h - cut)
    p.lineTo(x, y + cut)
    p.lineTo(x + cut, y + cut)
    p.close()
    canvas.fillPath(path: p, color: color)
}

private func pocketArtFrame(_ bounds: DashRect, _ w: Double, _ h: Double) -> DashRect {
    let scale = dMin(bounds.width / w, bounds.height / h)
    return DashRect(x: toDouble(roundInt(bounds.midX - w * scale * 0.5)),
                    y: toDouble(roundInt(bounds.midY - h * scale * 0.5)),
                    width: w * scale, height: h * scale)
}

private func pocketArtButton(_ canvas: DashCanvas, _ x: Double, _ light: DashColor, _ shade: DashColor) {
    pocketArtPanel(canvas, x, 59.0, 10.0, 6.0, 1.0, pocketArtInk)
    pocketArtPanel(canvas, x + 1.0, 59.0, 8.0, 4.0, 1.0, shade)
    pocketArtBox(canvas, x + 2.0, 59.0, 6.0, 2.0, light)
    pocketArtBox(canvas, x + 2.0, 60.0, 2.0, 1.0, pocketArtCream)
}

private func pocketArcadeCabinet(_ canvas: DashCanvas, _ bounds: DashRect) -> DashRect {
    let art = pocketArtFrame(bounds, 64.0, 74.0)
    let scale = art.width / 64.0
    canvas.save()
    canvas.translate(dx: art.x, dy: art.y)
    canvas.scale(sx: scale, sy: scale)

    // Broad-shouldered housing, steel feet and the two stepped side rails.
    pocketArtPanel(canvas, 7.0, 69.0, 9.0, 5.0, 1.0, pocketArtInk)
    pocketArtPanel(canvas, 48.0, 69.0, 9.0, 5.0, 1.0, pocketArtInk)
    let foot = rgba(107.0, 56.0, 86.0)
    pocketArtBox(canvas, 9.0, 72.0, 5.0, 1.0, foot)
    pocketArtBox(canvas, 50.0, 72.0, 5.0, 1.0, foot)
    pocketArtBox(canvas, 5.0, 14.0, 54.0, 45.0, pocketArtInk)
    pocketArtBox(canvas, 4.0, 28.0, 56.0, 31.0, pocketArtInk)
    pocketArtBox(canvas, 3.0, 42.0, 58.0, 18.0, pocketArtInk)
    pocketArtBox(canvas, 2.0, 53.0, 60.0, 8.0, pocketArtInk)
    pocketArtBox(canvas, 6.0, 16.0, 52.0, 44.0, pocketArtCoral)
    pocketArtBox(canvas, 5.0, 29.0, 54.0, 31.0, pocketArtCoral)
    pocketArtBox(canvas, 4.0, 43.0, 56.0, 17.0, pocketArtCoral)
    pocketArtBox(canvas, 3.0, 54.0, 58.0, 6.0, pocketArtCoral)
    pocketArtPanel(canvas, 6.0, 18.0, 52.0, 40.0, 2.0, pocketArtRed)
    pocketArtPanel(canvas, 7.0, 20.0, 50.0, 36.0, 2.0, pocketArtInk)
    pocketArtPanel(canvas, 8.0, 21.0, 48.0, 34.0, 2.0, rgba(16.0, 18.0, 39.0))
    pocketArtBox(canvas, 9.0, 24.0, 1.0, 3.0, pocketArtJade)
    pocketArtBox(canvas, 10.0, 23.0, 2.0, 2.0, pocketArtMint)
    pocketArtBox(canvas, 12.0, 22.0, 3.0, 1.0, pocketArtMint)
    pocketArtBox(canvas, 51.0, 53.0, 2.0, 1.0, pocketArtJade)
    pocketArtBox(canvas, 53.0, 52.0, 1.0, 1.0, pocketArtMint)
    pocketArtBox(canvas, 54.0, 50.0, 1.0, 2.0, pocketArtMint)

    // The backlit marquee with screws and a second highlight on its upper lip.
    pocketArtPanel(canvas, 3.0, 0.0, 58.0, 18.0, 3.0, pocketArtInk)
    pocketArtPanel(canvas, 4.0, 1.0, 56.0, 16.0, 2.0, pocketArtCoral)
    pocketArtBox(canvas, 7.0, 1.0, 50.0, 1.0, pocketArtLight)
    pocketArtBox(canvas, 7.0, 16.0, 50.0, 1.0, pocketArtRed)
    pocketArtPanel(canvas, 7.0, 3.0, 50.0, 12.0, 1.0, pocketArtInk)
    pocketArtPanel(canvas, 8.0, 4.0, 48.0, 10.0, 1.0, pocketArtCream)
    pocketArtBox(canvas, 9.0, 8.0, 1.0, 1.0, pocketArtRed)
    pocketArtBox(canvas, 54.0, 8.0, 1.0, 1.0, pocketArtRed)
    pocketLabel(canvas, "ARCADE", DashRect(x: 11.0, y: 5.0, width: 42.0, height: 8.0), pocketArtInk)

    // Cantilevered control deck, its bevel and the row of three speaker slots.
    pocketArtPanel(canvas, 0.0, 57.0, 64.0, 15.0, 3.0, pocketArtInk)
    pocketArtPanel(canvas, 1.0, 58.0, 62.0, 13.0, 2.0, pocketArtRed)
    pocketArtPanel(canvas, 1.0, 58.0, 62.0, 8.0, 2.0, pocketArtCoral)
    pocketArtBox(canvas, 4.0, 58.0, 56.0, 1.0, pocketArtLight)
    pocketArtBox(canvas, 3.0, 65.0, 58.0, 1.0, pocketArtLight)
    pocketArtBox(canvas, 4.0, 66.0, 56.0, 1.0, rgba(135.0, 54.0, 58.0))
    for i in 0..<3 {
        pocketArtBox(canvas, 29.0 + toDouble(i) * 3.0, 68.0, 1.0, 2.0, pocketArtInk)
    }
    pocketArtPanel(canvas, 12.0, 61.0, 10.0, 4.0, 1.0, pocketArtInk)
    pocketArtBox(canvas, 15.0, 56.0, 4.0, 7.0, pocketArtInk)
    pocketArtBox(canvas, 16.0, 57.0, 1.0, 5.0, pocketArtCream)
    pocketArtBox(canvas, 14.0, 62.0, 6.0, 1.0, rgba(132.0, 122.0, 142.0))
    pocketArtPanel(canvas, 12.0, 51.0, 10.0, 9.0, 2.0, pocketArtInk)
    pocketArtPanel(canvas, 13.0, 52.0, 8.0, 7.0, 1.0, rgba(216.0, 48.0, 62.0))
    pocketArtPanel(canvas, 13.0, 52.0, 7.0, 5.0, 1.0, rgba(255.0, 76.0, 62.0))
    pocketArtBox(canvas, 15.0, 53.0, 2.0, 1.0, pocketArtLight)
    pocketArtButton(canvas, 32.0, rgba(255.0, 216.0, 76.0), rgba(235.0, 151.0, 54.0))
    pocketArtButton(canvas, 44.0, pocketArtMint, pocketArtJade)
    canvas.restore()

    return DashRect(x: art.x + 10.0 * scale, y: art.y + 23.0 * scale,
                    width: 44.0 * scale, height: 28.0 * scale)
}

private let pocketRiderRows = [
    ".................KKKKKKK",
    "...............KKcccccccKK",
    "..............KcccccccccccK",
    ".............KcccccciicccccK",
    "............KccccciiiiicccccK",
    "............KcccciiKKKKKKKKKK",
    "............KccciKtttttttKKK",
    "............KccciKtttKtttK",
    "............KccciKtttKttttK",
    "............KccMiKKtttttttK",
    ".............KcMiKKtSSSttK",
    "..............KMiKKtsttKK",
    "...............KKKKKsstK",
    "...........KKK.KmMMKKKK",
    ".........KKmmMKMMcMMKKK",
    "........KmmmMMKSOOOOoKKK",
    ".......KcccmmKSOOaooOoKKKK.KKK",
    "......KcccKKKSOOOOOOOoooccKkmmK",
    ".......KKK.KSOOOOOSsscccccKKKmMK",
    "...........KsSSOOSSsKKKcccK.KmMK",
    "...........KKKKKKKKKKK.KKK...KmMK",
    "............KGKKKKKKsaK......KmMK",
    ".............KKGGssKaaK......KmMK",
    "...cccc.......KKGGsKaaK......KmMK",
    "ccccc...........KGsKaGK.....KKmMK",
    "................KGGKsKKK....KMKK",
    "................KGBBKBccK...KMMmK",
    "...mm.....KKKKK.KBcccKKKKK.KKMmmK",
    ".mm......KMMMMMK.KKKKKKKK.KmmmMmK",
    "........KmmcccmmKKKKKKKKKKmmmmMcK",
    ".......KmmmKKKmmmcccccccccmmmKKmKK",
    "........KKKcsKKMMMMMMMMMMMMKKKsKsK",
    ".........KsssK.KKKKKKKKKKKK..KsssK",
    "..........KKK.................KKK",
]

private struct PocketSpriteLayer {
    let path: DashPath
    let color: DashColor
}

// Compile the sprite once. The dashboard issues one fill per ink on subsequent frames.
private func pocketRiderLayer(_ marks: String, _ color: DashColor) -> PocketSpriteLayer {
    let path = DashPath()
    for y in 0..<pocketRiderRows.count {
        var run = 0
        var x = 0
        for mark in pocketRiderRows[y] {
            if marks.contains("\(mark)") {
                run += 1
            } else if run > 0 {
                path.addRect(DashRect(x: toDouble(x - run), y: toDouble(y), width: toDouble(run), height: 1.0))
                run = 0
            }
            x += 1
        }
        if run > 0 {
            path.addRect(DashRect(x: toDouble(x - run), y: toDouble(y), width: toDouble(run), height: 1.0))
        }
    }
    return PocketSpriteLayer(path: path, color: color)
}

private let pocketRiderLayers = [
    pocketRiderLayer("Kk", pocketArtInk),
    pocketRiderLayer("s", rgba(72.0, 69.0, 93.0)),
    pocketRiderLayer("GB", rgba(44.0, 45.0, 69.0)),
    pocketRiderLayer("a", rgba(128.0, 92.0, 101.0)),
    pocketRiderLayer("i", rgba(138.0, 186.0, 155.0)),
    pocketRiderLayer("m", pocketArtJade),
    pocketRiderLayer("M", pocketArtMint),
    pocketRiderLayer("c", pocketArtCream),
    pocketRiderLayer("t", rgba(249.0, 179.0, 117.0)),
    pocketRiderLayer("S", rgba(201.0, 103.0, 70.0)),
    pocketRiderLayer("O", rgba(250.0, 150.0, 61.0)),
    pocketRiderLayer("o", rgba(255.0, 196.0, 104.0))
]

private func pocketArcadeRider(_ canvas: DashCanvas, _ bounds: DashRect) {
    let art = pocketArtFrame(bounds, 34.0, 34.0)
    let scale = art.width / 34.0
    canvas.save()
    canvas.translate(dx: art.x, dy: art.y)
    canvas.scale(sx: scale, sy: scale)
    for layer in pocketRiderLayers {
        canvas.fillPath(path: layer.path, color: layer.color)
    }
    canvas.restore()
}

private let pocketFlagFold = [1, 0, 1, 3, 2]

private func pocketArcadeFlag(_ canvas: DashCanvas, _ bounds: DashRect) {
    let art = pocketArtFrame(bounds, 28.0, 25.0)
    let scale = art.width / 28.0
    canvas.save()
    canvas.translate(dx: art.x, dy: art.y)
    canvas.scale(sx: scale, sy: scale)
    // Five columns of cloth follow the same wave along both hems.
    for col in 0..<5 {
        let x = 7.0 + toDouble(col) * 4.0
        let y = 1.0 + toDouble(pocketFlagFold[col])
        pocketArtBox(canvas, x - 1.0, y - 1.0, 6.0, 14.0, pocketArtInk)
    }
    for col in 0..<5 {
        let x = 7.0 + toDouble(col) * 4.0
        let y = 1.0 + toDouble(pocketFlagFold[col])
        for row in 0..<3 {
            if (row + col) % 2 == 0 {
                let cloth = col == 3 ? rgba(210.0, 198.0, 191.0) : pocketArtCream
                pocketArtBox(canvas, x, y + toDouble(row) * 4.0, 4.0, 4.0, cloth)
            }
        }
    }
    // The mint flagstaff leans forward by one pixel at each step.
    for i in 0..<5 {
        pocketArtBox(canvas, 5.0 - toDouble(i), toDouble(i) * 4.0, 4.0, 9.0, pocketArtInk)
    }
    for i in 0..<5 {
        let x = 6.0 - toDouble(i)
        let y = toDouble(i) * 4.0 + 1.0
        pocketArtBox(canvas, x, y, 2.0, 4.0, pocketArtMint)
        pocketArtBox(canvas, x + 1.0, y, 1.0, 4.0, pocketArtJade)
    }
    pocketArtBox(canvas, 2.0, 21.0, 2.0, 3.0, pocketArtJade)
    canvas.restore()
}

private func pocketBackdrop(_ canvas: DashCanvas, _ work: DashRect, _ footer: DashRect, _ cell: Double) {
    canvas.fillRect(rect: work, color: pocketPlum)
    // Two short fields of dither leave the center quiet and the stream inexpensive to encode.
    let checks = DashPath()
    let columns = floorInt(work.width / cell)
    for row in 0..<8 {
        let y = row < 5 ? work.y + toDouble(row) * cell : footer.y - toDouble(8 - row) * cell
        for col in 0..<columns {
            if (row + col) % 2 == 0 {
                checks.addRect(DashRect(x: work.x + cell * toDouble(col), y: y, width: cell, height: cell))
            }
        }
    }
    canvas.fillPath(path: checks, color: rgba(76.0, 26.0, 85.0))
    canvas.fillRect(rect: footer, color: pocketRail)
    let stitch = DashPath()
    let dot = dMax(1.0, toDouble(roundInt(cell * 0.42)))
    for i in 0..<floorInt(footer.width / (2.0 * dot)) {
        let x = footer.x + toDouble(i) * 2.0 * dot
        stitch.addRect(DashRect(x: x, y: footer.y, width: dot, height: dot))
        stitch.addRect(DashRect(x: x + dot, y: footer.y + dot, width: dot, height: dot))
    }
    canvas.fillPath(path: stitch, color: rgba(131.0, 59.0, 137.0))
}

private func pocketSideSlot(_ work: DashRect, _ footer: DashRect, _ screen: DashScreenProfile, _ left: Bool) -> DashRect {
    let start = left ? 0.0 : 2.0 / 3.0
    let column = pocketBox(work, start, 0.0, 1.0 / 3.0, 1.0)
    var top = work.y + work.height * 0.42
    var bottom = footer.y
    if let card = screen.floatingKeepout {
        if card.maxX > column.minX && card.minX < column.maxX {
            if screen.floatingAnchor == KeepoutAnchor.topLeft || screen.floatingAnchor == KeepoutAnchor.topRight {
                top = dMax(top, card.maxY)
            } else {
                bottom = dMin(bottom, card.minY)
            }
        }
    }
    return DashRect(x: column.x, y: top, width: column.width, height: dMax(0.0, bottom - top))
}

private func pocketLoadReadout(_ canvas: DashCanvas, _ bounds: DashRect, _ ctx: DashThemeContext) {
    drawSharedLoadReadoutWidget(canvas: canvas, slot: SlotPlacement(rect: bounds, alpha: 1.0, scale: 0.75),
                                ctx: ctx, pal: pocketPalette, skew: 0.0, showSubtitle: false)
    // Both data sources share a zero point: drive / acceleration right, regen / braking left.
    let bar = pocketBox(bounds, 0.18, 0.86, 0.64, 0.07)
    let pitch = bar.width / 16.0
    let drive = ctx.fx.loadOutFrac
    let regen = ctx.fx.loadRegenFrac
    for i in 0..<8 {
        let threshold = (toDouble(i) + 0.5) / 8.0
        let outColor = drive >= regen && drive >= threshold ? pocketPalette.accentSecondary : pocketPalette.trackFill
        let regenColor = regen > drive && regen >= threshold ? pocketPalette.accentRegen : pocketPalette.trackFill
        let offset = (toDouble(i) + 0.5) * pitch
        canvas.fillRect(rect: DashRect(x: bar.midX + offset - pitch * 0.35, y: bar.y, width: pitch * 0.7, height: bar.height), color: outColor)
        canvas.fillRect(rect: DashRect(x: bar.midX - offset - pitch * 0.35, y: bar.y, width: pitch * 0.7, height: bar.height), color: regenColor)
    }
    let tick = dMax(1.0, pitch * 0.15)
    canvas.fillRect(rect: DashRect(x: bar.midX - tick * 0.5, y: bar.y - tick, width: tick, height: bar.height + 2.0 * tick), color: pocketCream)
}

private func pocketFooterReading(_ canvas: DashCanvas, _ box: DashRect, _ title: String, _ value: String) {
    canvas.drawText(text: title, x: box.midX, y: box.y + box.height * 0.21, size: box.height * 0.20,
                    weight: DashFontWeight.bold, color: pocketPalette.textSecondary, align: DashTextAlign.center)
    pocketLabel(canvas, value, pocketBox(box, 0.035, 0.39, 0.93, 0.51), pocketCream)
}

private func pocketVehicleReadings(_ canvas: DashCanvas, _ bounds: DashRect, _ ctx: DashThemeContext) {
    // Keep the secondary rows together on wide panels and inside the shorter safe footer.
    let width = dMin(bounds.width, bounds.height * 2.45)
    let box = DashRect(x: bounds.midX - width * 0.5, y: bounds.y, width: width, height: bounds.height)
    let cell = dMin(box.width / 36.0, box.height / 27.0)
    let body = DashRect(x: box.x + box.width * 0.08, y: box.y + box.height * 0.36 - 3.0 * cell, width: 12.0 * cell, height: 6.0 * cell)
    let muted = pocketPalette.textMuted
    let voltage = ctx.battery.voltageText
    if let pct = ctx.battery.percent {
        canvas.fillRect(rect: body, color: muted)
        canvas.fillRect(rect: DashRect(x: body.maxX, y: body.y + 2.0 * cell, width: cell, height: 2.0 * cell), color: muted)
        canvas.fillRect(rect: body.insetBy(dx: cell, dy: cell), color: pocketRail)
        let color = pct <= 15 ? pocketPalette.accentDanger : pocketMint
        for i in 0..<4 {
            if pct > i * 25 {
                canvas.fillRect(rect: DashRect(x: body.x + (1.5 + 2.5 * toDouble(i)) * cell, y: body.y + cell * 1.5,
                                               width: cell * 1.75, height: cell * 3.0), color: color)
            }
        }
        let percentBox = voltage == nil ? pocketBox(box, 0.35, 0.25, 0.60, 0.22) : pocketBox(box, 0.31, 0.25, 0.34, 0.22)
        pocketLabel(canvas, ctx.battery.percentText, percentBox, muted)
    }
    if let volts = voltage {
        let x = ctx.battery.percent == nil ? box.midX : box.x + box.width * 0.83
        canvas.drawText(text: volts, x: x, y: box.y + box.height * 0.36,
                        size: dMin(box.height * 0.17, box.width * 0.10), weight: DashFontWeight.semibold,
                        color: muted, align: DashTextAlign.center, monoDigits: true)
    }
    let range = ctx.s.vehicleRangeKm ?? -1.0
    if range >= 0.0 && range < 6553.5 {
        canvas.drawText(text: "续航", x: body.midX, y: box.y + box.height * 0.74, size: box.height * 0.18,
                        weight: DashFontWeight.semibold, color: muted, align: DashTextAlign.center)
        pocketLabel(canvas, "\(fmt0(range)) KM", pocketBox(box, 0.34, 0.63, 0.62, 0.22), muted)
    }
}

public func drawPocketArcadeTheme(canvas: DashCanvas, powerFX: PowerFXState, reactiveFX: ReactiveThemeState, s: TelemetrySnapshot) {
    let ctx = beginReactiveThemeFrame(themeKey: "pocketarcade", canvas: canvas, state: reactiveFX, powerFX: powerFX, s: s)
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)
    let work = stage.workRect
    let footer = pocketBox(work, 0.0, 0.824, 1.0, 0.176)
    let rider = pocketSideSlot(work, footer, ctx.screen, stage.navDockedLeft)
    let readings = pocketSideSlot(work, footer, ctx.screen, !stage.navDockedLeft)
    canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: ctx.screen.width, height: ctx.screen.height), color: rgba(0.0, 0.0, 0.0))
    canvas.save()
    canvas.clipOutKeepouts()
    pocketBackdrop(canvas, work, footer, dMax(3.0, toDouble(roundInt(mPx(ctx.metrics, 7.0)))))

    let screen = pocketArcadeCabinet(canvas, pocketBox(work, 1.0 / 3.0, 0.014, 1.0 / 3.0, 0.798))
    let speedAvailable = s.isSimulated || s.telemetrySource == TelemetrySource.demo || (s.telemetrySource == TelemetrySource.gpsIMU ? s.hasGPSFix : s.bleConnected)
    let hasSpeed = speedAvailable && s.speedKmh >= 0.0
    let speed = hasSpeed ? fmt0(s.speedKmh) : "--"
    pocketLabel(canvas, speed, pocketBox(screen, 0.04, 0.04, 0.92, 0.66), pocketCream)
    pocketLabel(canvas, "KM/H", pocketBox(screen, 0.20, 0.79, 0.60, 0.17), pocketCream)

    // Use the open space above the rider for the motor / phone load reading.
    // The layout solver mirrors this complete column around a top-left native window.
    let load = DashRect(x: rider.x, y: work.y + work.height * 0.10, width: rider.width, height: work.height * 0.21)
    pocketLoadReadout(canvas, load, ctx)
    if ctx.fx.navMix < 0.5 {
        pocketArcadeRider(canvas, pocketBox(rider, 0.10, 0.08, 0.79, 0.83))
    }
    let nav = SlotPlacement(rect: pocketBox(rider, 0.035, 0.025, 0.93, 0.95), alpha: ctx.fx.navMix, scale: 1.0)
    drawNavViewportWidget(canvas: canvas, slot: nav, slideOffsetX: 0.0, ctx: ctx, pal: pocketPalette, frameStyle: NavFrameStyle.seamlessVignette)
    // A lower native window can leave a wide, shallow strip above it. Use that
    // strip horizontally so the trip digits retain their height.
    let shallow = readings.height < work.height * 0.18
    let badge = shallow ? pocketBox(readings, 0.04, 0.10, 0.42, 0.80) : pocketBox(readings, 0.06, 0.03, 0.88, 0.43)
    let trip = shallow ? pocketBox(readings, 0.49, 0.50, 0.47, 0.43) : pocketBox(readings, 0.09, 0.66, 0.82, 0.25)
    if hasPriorityTirePressure(ctx) {
        drawTirePressureWidget(canvas: canvas, rect: badge, ctx: ctx, pal: pocketPalette, showFrame: false)
    } else {
        pocketArcadeFlag(canvas, badge)
    }
    let tripTitleY = shallow ? readings.y + readings.height * 0.24 : readings.y + readings.height * 0.55
    canvas.drawText(text: "单程里程", x: trip.midX, y: tripTitleY, size: dMin(mSp(ctx.metrics, 16.0), readings.height * 0.18),
                    weight: DashFontWeight.semibold, color: pocketPalette.textSecondary, align: DashTextAlign.center)
    let tripHeight = dMin(trip.height, footer.height * 0.34)
    let tripDigits = DashRect(x: trip.x, y: trip.midY - tripHeight * 0.5, width: trip.width, height: tripHeight)
    pocketLabel(canvas, "\(fmt1(s.displayedTripDistanceKm)) KM", tripDigits, pocketCream)

    // The footer paint is edge-to-edge; its text follows the solver's usable width on
    // panels whose native floating window is docked in a lower corner.
    let safe = DashRect(x: stage.lowerLeftSlot.rect.minX, y: footer.y, width: stage.lowerRightSlot.rect.maxX - stage.lowerLeftSlot.rect.minX, height: footer.height)
    // Keep the trip peak when the current speed source temporarily drops out.
    let peak = hasSpeed ? dMax(s.maxSpeedKmh, s.speedKmh) : s.maxSpeedKmh
    let peakText = peak > 0.0 || (hasSpeed && peak == 0.0) ? fmt1(peak) : "--"
    pocketFooterReading(canvas, pocketBox(safe, 0.0, 0.0, 0.32, 1.0), "极速 · km/h", peakText)
    pocketVehicleReadings(canvas, pocketBox(safe, 0.33, 0.0, 0.34, 1.0), ctx)
    pocketFooterReading(canvas, pocketBox(safe, 0.68, 0.0, 0.32, 1.0), "当前时间", snapshotClockText(s))
    canvas.restore()
}
