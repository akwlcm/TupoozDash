// Copyright (c) 2026 cixiangtao
// SPDX-License-Identifier: GPL-3.0-only
// See NOTICE for the NinebotDash engine attribution.

import Foundation

// @ninebot-theme
// id: coinop
// swiftCase: coinOp
// kotlinCase: COIN_OP
// tier: community
// order: 1080
// name: 投币乐园
// shortTag: 紫晶游乐厅
// subtitle: 投币街机 · 像素道具 · 棋盘计分
// description: 亮紫棋盘中央的红橙街机显示时速与实时功率（仅手机测速时显示纵向 G 值），左右计分区常驻本次极速和当前时间，底部记录单程里程。导航出现时占用上方空位。
// author: cixiangtao
// authorUrl: https://github.com/cixiangtao
// appearance: dark
// brands: all
// screens: all
// tags: pixel
// entry: drawCoinOpTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: false

private let coinViolet = rgba(95.0, 49.0, 244.0)
private let coinInk = rgba(27.0, 20.0, 41.0)
private let coinWhite = rgba(255.0, 255.0, 255.0)
private let coinYellow = rgba(255.0, 232.0, 25.0)
private let coinMint = rgba(41.0, 240.0, 129.0)
private let coinSoftWhite = rgba(241.0, 233.0, 255.0)
private let coinPalette = DashThemePalette(
    isDark: true, bgPrimary: rgba(37.0, 22.0, 80.0), surfaceFill: rgba(66.0, 33.0, 151.0),
    surfaceStroke: rgba(159.0, 126.0, 255.0), trackFill: rgba(89.0, 57.0, 165.0),
    textPrimary: coinWhite, textSecondary: coinSoftWhite, textMuted: rgba(220.0, 209.0, 252.0),
    accentPrimary: coinYellow, accentSecondary: rgba(255.0, 106.0, 69.0), accentWarn: rgba(255.0, 177.0, 37.0),
    accentDanger: rgba(255.0, 91.0, 71.0), accentRegen: coinMint
)

private func coinBox(_ r: DashRect, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> DashRect {
    return DashRect(x: r.x + r.width * x, y: r.y + r.height * y, width: r.width * w, height: r.height * h)
}

// The marquee and scoreboards share the same seven-scanline lettering. Each bit
// represents one CRT cell. Narrow punctuation keeps time and decimal speeds optically balanced.
private struct CoinLetter {
    let marks: String
    let width: Int
    let rows: [Int]
}
private let coinSpace = CoinLetter(marks: " ", width: 2, rows: [0, 0, 0, 0, 0, 0, 0])
private let coinLetters = [
    CoinLetter(marks: "0", width: 5, rows: [14, 27, 27, 27, 27, 27, 14]),
    CoinLetter(marks: "1", width: 5, rows: [6, 14, 6, 6, 6, 6, 15]),
    CoinLetter(marks: "2", width: 5, rows: [14, 27, 3, 7, 14, 24, 31]),
    CoinLetter(marks: "3", width: 5, rows: [30, 3, 3, 14, 3, 3, 30]),
    CoinLetter(marks: "4", width: 5, rows: [6, 14, 22, 22, 31, 6, 6]),
    CoinLetter(marks: "5", width: 5, rows: [31, 24, 24, 30, 3, 3, 30]),
    CoinLetter(marks: "6", width: 5, rows: [14, 24, 24, 30, 27, 27, 14]),
    CoinLetter(marks: "7", width: 5, rows: [31, 3, 6, 6, 12, 12, 12]),
    CoinLetter(marks: "8", width: 5, rows: [14, 27, 27, 14, 27, 27, 14]),
    CoinLetter(marks: "9", width: 5, rows: [14, 27, 27, 15, 3, 3, 14]),
    CoinLetter(marks: ".", width: 1, rows: [0, 0, 0, 0, 0, 0, 1]),
    CoinLetter(marks: ":", width: 1, rows: [0, 1, 1, 0, 1, 1, 0]),
    CoinLetter(marks: "-", width: 4, rows: [0, 0, 0, 15, 0, 0, 0]),
    CoinLetter(marks: "/", width: 5, rows: [1, 1, 2, 4, 8, 16, 16]),
    CoinLetter(marks: "F", width: 5, rows: [31, 24, 24, 30, 24, 24, 24]),
    CoinLetter(marks: "U", width: 5, rows: [27, 27, 27, 27, 27, 27, 14]),
    CoinLetter(marks: "P", width: 5, rows: [30, 27, 27, 30, 24, 24, 24]),
    CoinLetter(marks: "k", width: 4, rows: [8, 8, 9, 10, 12, 10, 9]),
    CoinLetter(marks: "m", width: 5, rows: [0, 0, 26, 21, 21, 17, 17]),
    CoinLetter(marks: "h", width: 4, rows: [8, 8, 14, 9, 9, 9, 9])
]
private let coinBits = [16, 8, 4, 2, 1]

private func coinLetter(_ mark: String) -> CoinLetter {
    for letter in coinLetters {
        if letter.marks == mark {
            return letter
        }
    }
    return coinSpace
}

private func coinPixelText(_ c: DashCanvas, _ text: String, _ bounds: DashRect, _ color: DashColor) {
    var columns = -1
    for ch in text {
        columns += coinLetter("\(ch)").width + 1
    }
    guard columns > 0 && bounds.width > 0.0 && bounds.height > 0.0 else { return }
    let p = dMin(bounds.width / toDouble(columns), bounds.height / 7.0)
    let top = bounds.midY - 3.5 * p
    var x = bounds.midX - toDouble(columns) * p * 0.5
    let path = DashPath()
    for ch in text {
        let glyph = coinLetter("\(ch)")
        for row in 0..<7 {
            let y = toDouble(roundInt(top + toDouble(row) * p))
            let nextY = toDouble(roundInt(top + toDouble(row + 1) * p))
            var col = 0
            while col < glyph.width {
                let start = col
                while col < glyph.width && (glyph.rows[row] / coinBits[5 - glyph.width + col]) % 2 == 1 {
                    col += 1
                }
                if col > start {
                    let left = toDouble(roundInt(x + toDouble(start) * p))
                    let right = toDouble(roundInt(x + toDouble(col) * p))
                    path.addRect(DashRect(x: left, y: y, width: right - left, height: nextY - y))
                } else {
                    col += 1
                }
            }
        }
        x += toDouble(glyph.width + 1) * p
    }
    c.fillPath(path: path, color: color)
}

// The native 84 × 90 art grid includes the overhanging decals and both white marquees.
private struct CoinArtDecal {
    let x: Int
    let y: Int
    let rows: [String]
}

private struct CoinArtLayer {
    let color: DashColor
    let path: DashPath
}

// Shaded pixel sprites, placed in cabinet-local coordinates. Dots are transparent.
private let coinArtDecals = [
    // Joystick ball
    CoinArtDecal(x: 17, y: 61, rows: [
        "...KKKKK...",
        "..KrrrrrK..",
        ".KrrWWrrrK.",
        ".KrWWrrrrK.",
        ".KrrrrrrrK.",
        ".KrrrrrccK.",
        "..KrrrccK..",
        "...KcccK...",
        "....KKK...."
    ]),
    // Strawberry
    CoinArtDecal(x: 68, y: 10, rows: [
        ".......KK.......",
        "......KMMK......",
        "....KKKmMKK.....",
        "...KMMMmMMMMK...",
        "..KKmmMmKKKKK...",
        ".KrrKKmMKKrrrK..",
        "KrrrrrKKrrrrrrK.",
        "KrWrrrrrrrOrrrK.",
        "KrWrrrrrrrrrrrrK",
        "KrrrrrrOrrrrrrrK",
        ".KrrOrrrrrrrrrcK",
        ".KrrrrrrrrrrccK.",
        "..KrrrrrrrrrccK.",
        "..KrrrrOrrrccK..",
        "...KrrrrrrrccK..",
        "....KrrrrcccK...",
        ".....KcccccK....",
        "......KKKKK....."
    ]),
    // Arcade token with a four-point star stamped into its face.
    CoinArtDecal(x: 2, y: 20, rows: [
        ".....KKKK.....",
        "...KKYYYYKK...",
        "..KYWyyyyYzK..",
        ".KYWyyyyyyYzK.",
        ".KYyyyyWyyyYK.",
        "KYyyyyyWyyyyYK",
        "KYyyyyWWWyyyYK",
        "KYyyWWWWWWWyYK",
        "KYyyyyWWWyyyYK",
        "KYyyyyyWyyyyYK",
        ".KYyyyyWyyyYK.",
        ".KzYyyyyyyYzK.",
        "..KzYYYYYYzK..",
        "...KKzzzzKK...",
        ".....KKKK....."
    ]),
    // Smiling speech bubble
    CoinArtDecal(x: 0, y: 42, rows: [
        ".........K........",
        "........KWK.......",
        ".......KWWK.......",
        "...KKKKWWWWKKK....",
        "..KWWWWWWWWWWWK...",
        ".KWWWWKKKKKWWWWK..",
        ".KWWWKyyyyyKWWWK..",
        "KWWWKyyKyyKyKWWWK.",
        "KWWWKyyyyyyyKWWWK.",
        "KWWWKyKyyyKyKWWWK.",
        "KWWWKyyKKKyyKWWWK.",
        ".KWWWKyyyyyKWWWK..",
        ".KWWWWKKKKKWWWWK..",
        "..KwwWWWWWWWWwK...",
        "...KKKKKKKKKKK...."
    ]),
    // Heart speech bubble
    CoinArtDecal(x: 70, y: 34, rows: [
        "...KKKKKKKK...",
        "..KWWWWWWWWK..",
        ".KWWWWWWWWWWK.",
        "KWWrrrWWrrrWWK",
        "KWrWWrrrrrrrWK",
        "KWrrrrrrrrrrWK",
        "KWWrrrrrrrrWWK",
        ".KWWrrrrrrWWK.",
        "..KWWrrrrWWK..",
        "...KWWrrWWK...",
        "....KWWWWK....",
        ".....KWWK.....",
        ".....KWK......",
        ".....KK......."
    ]),
    // Stamped coin
    CoinArtDecal(x: 70, y: 56, rows: [
        "....KKKKK....",
        "...KYYYYYKK..",
        "..KYWWyyyyzK.",
        ".KYWYzzzzYyzK",
        ".KYWzyyyyzyzK",
        "KYyzzyYYYYzyK",
        "KYyzyyyzzYzyK",
        "KYyzyyzYzYzyK",
        "KYyzyyyYzYzyK",
        "KYyzyyyYzYzyK",
        "KYyzyyzzzYzyK",
        ".KyyzyyyyzyzK",
        ".KyyYzzzzYyzK",
        "..KzYYYYyyzK.",
        "...KzzzzzzK..",
        "....KKKKKK..."
    ])
]

// Collect each ink into one path on first use; no sprite parsing occurs in a render frame.
private func coinArtLayer(_ mark: String, _ color: DashColor) -> CoinArtLayer {
    let path = DashPath()
    for decal in coinArtDecals {
        for y in 0..<decal.rows.count {
            var x = 0
            var run = 0
            for symbol in decal.rows[y] {
                if "\(symbol)" == mark {
                    run += 1
                } else if run > 0 {
                    path.addRect(DashRect(x: toDouble(decal.x + x - run), y: toDouble(decal.y + y),
                                          width: toDouble(run), height: 1.0))
                    run = 0
                }
                x += 1
            }
            if run > 0 {
                path.addRect(DashRect(x: toDouble(decal.x + x - run), y: toDouble(decal.y + y),
                                      width: toDouble(run), height: 1.0))
            }
        }
    }
    return CoinArtLayer(color: color, path: path)
}

private let coinArtK = rgba(16.0, 11.0, 21.0)
private let coinArtIvory = rgba(255.0, 253.0, 245.0)
private let coinArtChrome = rgba(233.0, 230.0, 237.0)
private let coinArtOrange = rgba(244.0, 90.0, 50.0)
private let coinArtShade = rgba(191.0, 62.0, 40.0)
private let coinArtVermilion = rgba(233.0, 58.0, 34.0)
private let coinArtGold = rgba(255.0, 220.0, 34.0)
private let coinArtCherry = rgba(255.0, 48.0, 59.0)

private let coinArtLayers = [
    coinArtLayer("K", coinArtK), coinArtLayer("W", coinArtIvory), coinArtLayer("w", coinArtChrome),
    coinArtLayer("r", coinArtCherry), coinArtLayer("c", coinArtVermilion),
    coinArtLayer("O", rgba(255.0, 139.0, 119.0)), coinArtLayer("M", rgba(62.0, 231.0, 121.0)),
    coinArtLayer("m", rgba(20.0, 147.0, 89.0)), coinArtLayer("y", coinArtGold),
    coinArtLayer("Y", rgba(255.0, 194.0, 59.0)), coinArtLayer("z", rgba(188.0, 130.0, 35.0))
]

private func coinArtBox(_ c: DashCanvas, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ ink: DashColor) {
    c.fillRect(rect: DashRect(x: x, y: y, width: w, height: h), color: ink)
}

private func coinArtStep(_ c: DashCanvas, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ cut: Double, _ ink: DashColor) {
    coinArtBox(c, x + cut, y, w - 2.0 * cut, h, ink)
    coinArtBox(c, x, y + cut, w, h - 2.0 * cut, ink)
}

private func coinArtButton(_ c: DashCanvas, _ x: Double, _ ink: DashColor) {
    coinArtBox(c, x, 76.0, 10.0, 3.0, coinArtK)
    coinArtBox(c, x + 1.0, 74.0, 8.0, 4.0, coinArtK)
    coinArtBox(c, x + 2.0, 74.0, 6.0, 3.0, ink)
    coinArtBox(c, x + 2.0, 75.0, 2.0, 1.0, coinArtIvory)
    coinArtBox(c, x + 2.0, 77.0, 6.0, 1.0, coinArtChrome)
}

private func coinArtGridPath() -> DashPath {
    let p = DashPath()
    for i in 0..<14 {
        p.addRect(DashRect(x: 17.0 + toDouble(i) * 4.0, y: 20.0, width: 0.35, height: 48.0))
    }
    for i in 0..<12 {
        p.addRect(DashRect(x: 15.0, y: 22.0 + toDouble(i) * 4.0, width: 56.0, height: 0.35))
    }
    return p
}
private let coinArtGrid = coinArtGridPath()

private func coinCabinet(_ c: DashCanvas, _ bounds: DashRect) -> DashRect {
    let s = dMin(bounds.width / 84.0, bounds.height / 90.0)
    let x = toDouble(roundInt(bounds.midX - 42.0 * s))
    let y = toDouble(roundInt(bounds.midY - 45.0 * s))
    c.save()
    c.translate(dx: x, dy: y)
    c.scale(sx: s, sy: s)

    // Square orange bezel, black stepped inner rim and a fine dark CRT grid.
    coinArtBox(c, 8.0, 12.0, 70.0, 64.0, coinArtK)
    coinArtBox(c, 9.0, 13.0, 68.0, 61.0, coinArtOrange)
    coinArtBox(c, 9.0, 13.0, 68.0, 1.0, rgba(255.0, 157.0, 104.0))
    coinArtBox(c, 76.0, 14.0, 1.0, 60.0, coinArtShade)
    coinArtBox(c, 10.0, 73.0, 66.0, 1.0, coinArtShade)
    coinArtStep(c, 13.0, 17.0, 60.0, 54.0, 2.0, coinArtK)
    coinArtStep(c, 14.0, 19.0, 58.0, 50.0, 1.0, rgba(24.0, 23.0, 27.0))
    c.fillPath(path: coinArtGrid, color: rgba(41.0, 38.0, 43.0))

    // White roof with a narrow red underlip, two reflected streaks and the F tile.
    coinArtBox(c, 6.0, 0.0, 74.0, 7.0, coinArtK)
    coinArtBox(c, 7.0, 1.0, 72.0, 4.0, coinArtIvory)
    coinArtBox(c, 8.0, 5.0, 70.0, 1.0, coinArtChrome)
    coinArtBox(c, 7.0, 7.0, 72.0, 2.0, coinArtK)
    coinArtBox(c, 9.0, 9.0, 68.0, 3.0, coinArtK)
    coinArtBox(c, 10.0, 8.0, 66.0, 3.0, coinArtShade)
    coinArtBox(c, 10.0, 8.0, 66.0, 2.0, coinArtOrange)
    coinArtBox(c, 11.0, 8.0, 12.0, 1.0, coinArtIvory)
    coinArtBox(c, 67.0, 8.0, 6.0, 1.0, coinArtIvory)
    coinArtStep(c, 34.0, 3.0, 18.0, 18.0, 2.0, coinArtK)
    coinArtStep(c, 35.0, 4.0, 16.0, 16.0, 1.0, coinArtShade)
    coinArtStep(c, 36.0, 5.0, 14.0, 14.0, 1.0, coinArtVermilion)
    coinArtBox(c, 37.0, 4.0, 12.0, 1.0, rgba(255.0, 157.0, 104.0))
    for i in 0..<2 {
        coinArtBox(c, 37.0 + 11.0 * toDouble(i), 6.0, 1.0, 1.0, coinArtK)
        coinArtBox(c, 37.0 + 11.0 * toDouble(i), 17.0, 1.0, 1.0, coinArtK)
    }

    // The control rail and slim chrome joystick sit ahead of the CRT.
    coinArtStep(c, 7.0, 75.0, 72.0, 6.0, 1.0, coinArtK)
    coinArtBox(c, 9.0, 76.0, 68.0, 4.0, coinArtOrange)
    coinArtBox(c, 11.0, 78.0, 9.0, 1.0, coinArtIvory)
    coinArtBox(c, 69.0, 78.0, 4.0, 1.0, coinArtIvory)
    coinArtStep(c, 5.0, 80.0, 76.0, 10.0, 2.0, coinArtK)
    coinArtBox(c, 5.0, 84.0, 76.0, 6.0, coinArtK)
    coinArtStep(c, 6.0, 81.0, 74.0, 8.0, 1.0, coinArtChrome)
    coinArtBox(c, 7.0, 82.0, 72.0, 6.0, coinArtIvory)
    let purple = rgba(132.0, 56.0, 239.0)
    coinArtBox(c, 12.0, 84.0, 14.0, 1.0, purple)
    coinArtBox(c, 60.0, 84.0, 14.0, 1.0, purple)
    coinArtBox(c, 17.0, 77.0, 11.0, 2.0, coinArtK)
    coinArtBox(c, 20.0, 68.0, 5.0, 10.0, coinArtK)
    coinArtBox(c, 21.0, 69.0, 3.0, 7.0, coinArtChrome)
    coinArtBox(c, 21.0, 69.0, 1.0, 7.0, coinArtIvory)
    coinArtBox(c, 19.0, 77.0, 7.0, 1.0, coinArtIvory)
    coinArtButton(c, 43.0, coinArtCherry)
    coinArtButton(c, 56.0, coinArtGold)
    for layer in coinArtLayers {
        c.fillPath(path: layer.path, color: layer.color)
    }
    c.restore()

    coinPixelText(c, "F", DashRect(x: x + 39.0 * s, y: y + 7.0 * s, width: 8.0 * s, height: 10.0 * s), coinArtIvory)
    coinPixelText(c, "1UP", DashRect(x: x + 33.0 * s, y: y + 82.0 * s, width: 20.0 * s, height: 6.0 * s), coinArtK)
    return DashRect(x: x + 18.0 * s, y: y + 22.0 * s, width: 50.0 * s, height: 40.0 * s)
}

private let coinArtFleetColors = [
    coinArtCherry, rgba(255.0, 157.0, 25.0), coinArtGold,
    rgba(25.0, 222.0, 117.0), rgba(77.0, 177.0, 242.0)
]

private func coinFleet(_ c: DashCanvas, _ bounds: DashRect) {
    let scale = dMin(bounds.width / 63.0, bounds.height / 11.0)
    c.save()
    c.translate(dx: toDouble(roundInt(bounds.midX - 31.5 * scale)),
                dy: toDouble(roundInt(bounds.midY - 5.5 * scale)))
    c.scale(sx: scale, sy: scale)
    for i in 0..<5 {
        let x = toDouble(i) * 13.0
        coinArtBox(c, x, 0.0, 11.0, 11.0, coinArtK)
        coinArtBox(c, x + 1.0, 1.0, 9.0, 9.0, coinArtFleetColors[i])
        for eye in 0..<2 {
            let ex = x + 2.0 + toDouble(eye) * 4.0
            coinArtBox(c, ex, 2.0, 3.0, 3.0, coinArtIvory)
            coinArtBox(c, ex + 1.0, 3.0, 1.0, 2.0, coinArtK)
        }
    }
    c.restore()
}

private func coinBackdrop(_ c: DashCanvas, _ w: DashRect, _ footer: DashRect, _ cell: Double) {
    c.fillRect(rect: w, color: coinViolet)
    // A woven two-tone border breaks into scattered oversized pixels near the open field.
    let checks = DashPath()
    let flecks = DashPath()
    let columns = floorInt(w.width / cell)
    for row in 0..<6 {
        for col in 0..<columns {
            let x = w.x + toDouble(col) * cell
            let y = toDouble(row) * cell
            if (row + col) % 2 == 0 {
                if row < 3 || (row + col * 3) % 7 < 2 {
                    checks.addRect(DashRect(x: x, y: w.y + y, width: cell, height: cell))
                }
                if row < 2 || (row + col * 5) % 9 < 2 {
                    checks.addRect(DashRect(x: x, y: footer.y - y - cell, width: cell, height: cell))
                }
            }
            if row < 3 && (col * 13 + row * 5) % 17 == 0 {
                flecks.addRect(DashRect(x: x, y: w.y + (toDouble(8 + 4 * row) + toDouble(col % 4)) * cell,
                                        width: cell * 0.55, height: cell * 0.55))
            }
        }
    }
    c.fillPath(path: checks, color: rgba(121.0, 78.0, 249.0))
    c.fillPath(path: flecks, color: rgba(112.0, 69.0, 247.0))
    c.fillRect(rect: footer, color: rgba(86.0, 42.0, 226.0))
}

private func coinChecker(_ c: DashCanvas, _ wing: DashRect, _ centerY: Double) {
    let p = dMax(1.0, toDouble(roundInt(dMin(wing.width / 36.0, wing.height * 0.045))))
    let pairs = iMax(1, floorInt(wing.width * 0.79 / (2.0 * p)))
    let x = toDouble(roundInt(wing.midX - toDouble(pairs) * p))
    let y = toDouble(roundInt(centerY - p))
    let light = DashPath()
    let shadow = DashPath()
    for i in 0..<pairs {
        let dx = x + toDouble(i) * 2.0 * p
        light.addRect(DashRect(x: dx, y: y, width: p, height: p))
        light.addRect(DashRect(x: dx + p, y: y + p, width: p, height: p))
        shadow.addRect(DashRect(x: dx, y: y + p, width: p, height: p))
        shadow.addRect(DashRect(x: dx + p, y: y + 2.0 * p, width: p, height: p))
    }
    c.fillPath(path: shadow, color: coinInk)
    c.fillPath(path: light, color: coinYellow)
}

private func coinBrackets(_ c: DashCanvas, _ box: DashRect) {
    let p = dMax(1.0, toDouble(roundInt(box.height / 14.0)))
    let pieces = DashPath()
    for side in 0..<2 {
        let sign = side == 0 ? 1.0 : -1.0
        let x = side == 0 ? box.minX : box.maxX - p
        pieces.addRect(DashRect(x: x, y: box.y + 2.0 * p, width: p, height: box.height - 4.0 * p))
        for i in 0..<2 {
            let step = toDouble(i + 1) * p
            pieces.addRect(DashRect(x: x + sign * step, y: box.y + p - toDouble(i) * p, width: p, height: p))
            pieces.addRect(DashRect(x: x + sign * step, y: box.maxY - 2.0 * p + toDouble(i) * p, width: p, height: p))
        }
    }
    c.fillPath(path: pieces, color: coinYellow)
}

// Both wings normally clear the bottom of the navigation slot, including during a fade.
// A native lower-corner window raises the wing on that side into the free space above it.
private func coinWing(_ ctx: DashThemeContext, _ stage: ResponsiveStage, _ footer: DashRect, _ left: Bool) -> DashRect {
    let w = stage.workRect
    let x = left ? w.x + w.width * 0.017 : w.x + w.width * 0.707
    let width = w.width * 0.276
    let top = stage.navSlot.rect.maxY
    let height = footer.y - top - mHy(ctx.metrics, 3.0)
    var y = top
    if let card = ctx.screen.floatingKeepout {
        if ctx.screen.floatingAnchor == KeepoutAnchor.bottomLeft || ctx.screen.floatingAnchor == KeepoutAnchor.bottomRight {
            if x < card.maxX && x + width > card.minX {
                y = dMin(y, card.minY - height - mHy(ctx.metrics, 4.0))
            }
        }
    }
    return DashRect(x: x, y: y, width: width, height: height)
}

// The CRT's bottom row shares one signed meter between vehicle power and phone G.
// Its left edge clears the joystick, including on the narrowest cabinet.
private func coinLoad(_ c: DashCanvas, _ face: DashRect, _ ctx: DashThemeContext) {
    let r = coinBox(face, 0.20, 0.98, 0.79, 0.15)
    let tick = r.width * 0.037
    let off = rgba(62.0, 55.0, 70.0)
    for i in 0..<4 {
        let offset = toDouble(i) * tick * 1.3
        let threshold = toDouble(i) * 0.25 + 0.01
        let left = ctx.fx.loadRegenFrac > threshold ? coinMint : off
        let right = ctx.fx.loadOutFrac > threshold ? coinYellow : off
        c.fillRect(rect: DashRect(x: r.minX + 3.9 * tick - offset, y: r.midY - tick, width: tick, height: 2.0 * tick), color: left)
        c.fillRect(rect: DashRect(x: r.maxX - 4.9 * tick + offset, y: r.midY - tick, width: tick, height: 2.0 * tick), color: right)
    }
    let powerMix = ctx.fx.powerMix
    if powerMix > 0.02 {
        let watts = ctx.s.vehiclePowerWatts ?? ctx.fx.lastValidPowerWatts
        c.drawText(text: "\(roundInt(watts)) W", x: r.midX, y: r.midY, size: r.height * 0.94,
                   weight: DashFontWeight.bold, color: withAlpha(coinWhite, powerMix), align: DashTextAlign.center, monoDigits: true)
    }
    if powerMix < 0.98 {
        let g = ctx.s.longitudinalG
        let value = dAbs(g) < 0.03 ? "0.00" : fmtSigned2(g)
        c.drawText(text: "\(value) G", x: r.midX, y: r.midY, size: r.height * 0.94,
                   weight: DashFontWeight.bold, color: withAlpha(coinWhite, 1.0 - powerMix), align: DashTextAlign.center, monoDigits: true)
    }
}

private func coinScores(_ c: DashCanvas, _ left: DashRect, _ right: DashRect, _ ctx: DashThemeContext, _ peak: String) {
    coinChecker(c, left, left.y + left.height * 0.19)
    coinChecker(c, left, left.y + left.height * 0.88)
    let titleSize = dMin(mSp(ctx.metrics, 20.0), left.height * 0.143)
    c.drawText(text: "极速 km/h", x: left.midX, y: left.y + left.height * 0.40, size: titleSize,
               weight: DashFontWeight.bold, color: coinWhite, align: DashTextAlign.center)
    coinPixelText(c, peak, coinBox(left, 0.05, 0.50, 0.90, 0.31), coinWhite)

    let toys = coinBox(right, 0.08, 0.025, 0.84, 0.22)
    if hasPriorityTirePressure(ctx) {
        drawTirePressureWidget(canvas: c, rect: coinBox(right, 0.015, 0.01, 0.97, 0.25),
                               ctx: ctx, pal: coinPalette, showFrame: false)
    } else {
        coinFleet(c, toys)
    }
    c.drawText(text: "当前时间", x: right.midX, y: right.y + right.height * 0.40, size: titleSize,
               weight: DashFontWeight.bold, color: coinWhite, align: DashTextAlign.center)
    coinBrackets(c, coinBox(right, 0.03, 0.48, 0.94, 0.42))
    coinPixelText(c, snapshotClockText(ctx.s), coinBox(right, 0.11, 0.50, 0.78, 0.31), coinWhite)
}

private func coinBattery(_ c: DashCanvas, _ box: DashRect, _ ctx: DashThemeContext) {
    let volts = ctx.battery.voltageText
    let center = box.x + box.width * 0.65
    if let pct = ctx.battery.percent {
        let p = dMin(box.height / 17.5, box.width / 43.0)
        let body = DashRect(x: box.minX + box.width * 0.045, y: box.midY - 3.0 * p, width: 15.0 * p, height: 6.0 * p)
        c.fillRect(rect: body, color: coinInk)
        c.fillRect(rect: DashRect(x: body.maxX, y: body.y + p, width: p, height: 4.0 * p), color: coinInk)
        c.fillRect(rect: body.insetBy(dx: p, dy: p), color: coinWhite)
        c.fillRect(rect: body.insetBy(dx: 1.5 * p, dy: 1.5 * p), color: coinInk)
        let color = pct <= 15 ? coinPalette.accentDanger : coinMint
        for i in 0..<6 {
            if pct * 6 > i * 100 {
                c.fillRect(rect: DashRect(x: body.x + (1.9 + toDouble(i) * 1.95) * p, y: body.y + 1.75 * p,
                                          width: 1.5 * p, height: 2.5 * p), color: color)
            }
        }
        let y = volts == nil ? box.midY : box.y + box.height * 0.35
        c.drawText(text: ctx.battery.percentText, x: center, y: y, size: dMin(box.height * 0.42, box.width * 0.19),
                   weight: DashFontWeight.bold, color: coinSoftWhite, align: DashTextAlign.center, monoDigits: true)
    }
    if let label = volts {
        let x = ctx.battery.percent == nil ? box.midX : center
        let y = ctx.battery.percent == nil ? box.midY : box.y + box.height * 0.74
        c.drawText(text: label, x: x, y: y, size: dMin(mSp(ctx.metrics, 16.0), box.height * 0.25),
                   weight: DashFontWeight.semibold, color: coinSoftWhite, align: DashTextAlign.center, monoDigits: true)
    }
}

public func drawCoinOpTheme(canvas: DashCanvas, powerFX: PowerFXState, reactiveFX: ReactiveThemeState, s: TelemetrySnapshot) {
    let ctx = beginReactiveThemeFrame(themeKey: "coinop", canvas: canvas, state: reactiveFX, powerFX: powerFX, s: s)
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)
    let work = stage.workRect
    let footer = coinBox(work, 0.0, 0.86, 1.0, 0.14)
    canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: ctx.screen.width, height: ctx.screen.height), color: rgba(0.0, 0.0, 0.0))
    canvas.save()
    canvas.clipOutKeepouts()
    coinBackdrop(canvas, work, footer, dMax(3.0, toDouble(roundInt(mPx(ctx.metrics, 6.0)))))
    let face = coinCabinet(canvas, coinBox(work, 0.286, 0.012, 0.428, 0.827))
    let validSpeed = s.isSimulated || s.telemetrySource == TelemetrySource.demo || (s.telemetrySource == TelemetrySource.gpsIMU ? s.hasGPSFix : s.bleConnected)
    let hasSpeed = validSpeed && s.speedKmh >= 0.0
    let speed = hasSpeed ? fmt0(s.speedKmh) : "--"
    coinPixelText(canvas, speed, coinBox(face, 0.045, 0.07, 0.91, 0.66), coinWhite)
    coinPixelText(canvas, "km/h", coinBox(face, 0.20, 0.79, 0.60, 0.17), coinWhite)
    coinLoad(canvas, face, ctx)

    let peak = hasSpeed ? dMax(s.maxSpeedKmh, s.speedKmh) : s.maxSpeedKmh
    let peakText = peak > 0.0 || (hasSpeed && peak == 0.0) ? fmt1(peak) : "--"
    let left = coinWing(ctx, stage, footer, true)
    let right = coinWing(ctx, stage, footer, false)
    coinScores(canvas, left, right, ctx, peakText)

    let safe = DashRect(x: stage.lowerLeftSlot.rect.minX, y: footer.y, width: stage.lowerRightSlot.rect.maxX - stage.lowerLeftSlot.rect.minX, height: footer.height)
    coinBattery(canvas, coinBox(safe, 0.0, 0.03, 0.267, 0.94), ctx)
    let distance = "单程  \(fmt1(s.displayedTripDistanceKm)) km"
    let tripSize = dMin(mSp(ctx.metrics, 34.0), safe.width * 0.55 / toDouble(strLen(distance)))
    canvas.drawText(text: distance, x: safe.midX, y: safe.midY, size: tripSize,
                    weight: DashFontWeight.bold, color: coinWhite, align: DashTextAlign.center, monoDigits: true)
    let range = s.vehicleRangeKm ?? -1.0
    if range >= 0.0 && range < 6553.5 {
        canvas.drawText(text: "续航  \(fmt0(range)) km", x: safe.maxX - safe.width * 0.005, y: safe.midY, size: dMin(mSp(ctx.metrics, 23.0), safe.width * 0.036),
                        weight: DashFontWeight.semibold, color: coinSoftWhite, align: DashTextAlign.right, monoDigits: true)
    }

    // A lower native window on the navigation side raises the score. Keep the
    // standard dock and animation, shortening the map to the free height above it.
    let dock = stage.navSlot
    let navWing = stage.navDockedLeft ? left : right
    let navRect = DashRect(x: dock.rect.x, y: dock.rect.y, width: dock.rect.width,
                           height: dMax(0.0, dMin(dock.rect.height, navWing.y - dock.rect.y)))
    let nav = SlotPlacement(rect: navRect, alpha: dock.alpha, scale: dock.scale)
    drawNavViewportWidget(canvas: canvas, slot: nav, slideOffsetX: stage.navSlideOffsetX, ctx: ctx,
                          pal: coinPalette, frameStyle: NavFrameStyle.seamlessVignette)
    canvas.restore()
}
