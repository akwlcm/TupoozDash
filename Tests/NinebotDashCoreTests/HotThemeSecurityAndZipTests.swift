// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation
import XCTest
@testable import NinebotDashCore

final class HotThemeSecurityAndZipTests: XCTestCase {
    private func makeMinimalPNG(width: Int, height: Int) -> Data {
        // Minimal valid PNG signature + IHDR header (sufficient for ImageHeaderInspector)
        var d = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        d.append(contentsOf: [0x00, 0x00, 0x00, 0x0D]) // IHDR length
        d.append(contentsOf: [0x49, 0x48, 0x44, 0x52]) // IHDR
        d.append(contentsOf: [
            UInt8((width >> 24) & 0xFF), UInt8((width >> 16) & 0xFF),
            UInt8((width >> 8) & 0xFF), UInt8(width & 0xFF),
            UInt8((height >> 24) & 0xFF), UInt8((height >> 16) & 0xFF),
            UInt8((height >> 8) & 0xFF), UInt8(height & 0xFF),
            8, 6, 0, 0, 0,
        ])
        d.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // dummy crc
        return d
    }

    private func buildRawZip(entries: [(name: String, data: Data, unixMode: UInt32)]) -> Data {
        var out = Data()
        var cd = Data()
        func u16(_ d: inout Data, _ v: UInt16) {
            d.append(UInt8(v & 0xFF))
            d.append(UInt8((v >> 8) & 0xFF))
        }
        func u32(_ d: inout Data, _ v: UInt32) {
            d.append(UInt8(v & 0xFF))
            d.append(UInt8((v >> 8) & 0xFF))
            d.append(UInt8((v >> 16) & 0xFF))
            d.append(UInt8((v >> 24) & 0xFF))
        }
        for e in entries {
            let nameBytes = Data(e.name.utf8)
            let crc = SafeZipExtractor.crc32(e.data)
            let localOff = UInt32(out.count)
            u32(&out, 0x04034B50)
            u16(&out, 20); u16(&out, 0x0800); u16(&out, 0); u16(&out, 0); u16(&out, 0)
            u32(&out, crc); u32(&out, UInt32(e.data.count)); u32(&out, UInt32(e.data.count))
            u16(&out, UInt16(nameBytes.count)); u16(&out, 0)
            out.append(nameBytes); out.append(e.data)

            u32(&cd, 0x02014B50)
            u16(&cd, 0x0314); u16(&cd, 20); u16(&cd, 0x0800); u16(&cd, 0); u16(&cd, 0); u16(&cd, 0)
            u32(&cd, crc); u32(&cd, UInt32(e.data.count)); u32(&cd, UInt32(e.data.count))
            u16(&cd, UInt16(nameBytes.count)); u16(&cd, 0); u16(&cd, 0); u16(&cd, 0); u16(&cd, 0)
            u32(&cd, e.unixMode << 16); u32(&cd, localOff)
            cd.append(nameBytes)
        }
        let cdOff = UInt32(out.count)
        let cdSize = UInt32(cd.count)
        out.append(cd)
        u32(&out, 0x06054B50)
        u16(&out, 0); u16(&out, 0)
        u16(&out, UInt16(entries.count)); u16(&out, UInt16(entries.count))
        u32(&out, cdSize); u32(&out, cdOff); u16(&out, 0)
        return out
    }

    func testSafeZipStoreAndDeflateRoundTripAndRootStripping() throws {
        let longText = String(repeating: "func drawDemo(canvas: DashCanvas, snapshot: TelemetrySnapshot) {}\n", count: 40)
        let files: [String: Data] = [
            "my-theme-main/theme.json": Data("{\"schemaVersion\":1}".utf8),
            "my-theme-main/DemoTheme.swift": Data(longText.utf8),
        ]

        let deflatedZip = try SafeZipExtractor.createZipData(files: files, compress: true)
        let extractedDeflate = try SafeZipExtractor.extractFiles(from: deflatedZip)
        XCTAssertEqual(extractedDeflate["theme.json"], files["my-theme-main/theme.json"])
        XCTAssertEqual(extractedDeflate["DemoTheme.swift"], files["my-theme-main/DemoTheme.swift"])

        let storedZip = try SafeZipExtractor.createZipData(files: files, compress: false)
        let extractedStore = try SafeZipExtractor.extractFiles(from: storedZip)
        XCTAssertEqual(extractedStore["DemoTheme.swift"], files["my-theme-main/DemoTheme.swift"])
    }

    func testSafeZipBlocksZipSlipSymlinksFontsAndZipBomb() throws {
        // 1. Zip-Slip (`../`)
        let zipSlip = buildRawZip(entries: [("../evil.swift", Data("x".utf8), 0o100644)])
        XCTAssertThrowsError(try SafeZipExtractor.extractFiles(from: zipSlip)) { err in
            guard case SafeZipError.unsafePath = err else {
                return XCTFail("Expected unsafePath, got \(err)")
            }
        }

        // 2. Unix symlink entry (0120777)
        let symlinkZip = buildRawZip(entries: [("link.swift", Data("/etc/passwd".utf8), 0o120777)])
        XCTAssertThrowsError(try SafeZipExtractor.extractFiles(from: symlinkZip)) { err in
            guard case SafeZipError.symlinkRejected = err else {
                return XCTFail("Expected symlinkRejected, got \(err)")
            }
        }

        // 3. Forbidden font extension (.ttf)
        let fontZip = buildRawZip(entries: [("assets/custom.ttf", Data([0, 1, 2, 3]), 0o100644)])
        XCTAssertThrowsError(try SafeZipExtractor.extractFiles(from: fontZip)) { err in
            guard case SafeZipError.forbiddenFileType = err else {
                return XCTFail("Expected forbiddenFileType, got \(err)")
            }
        }

        // 4. Zip-Bomb (highly compressible zeros exceeding custom extracted byte cap)
        let zeros = Data(repeating: 0, count: 256 * 1024)
        let bombZip = try SafeZipExtractor.createZipData(files: ["Theme.swift": zeros], compress: true)
        XCTAssertLessThan(bombZip.count, 10_000)
        XCTAssertThrowsError(
            try SafeZipExtractor.extractFiles(from: bombZip, maxTotalExtractedBytes: 64 * 1024)
        ) { err in
            guard case SafeZipError.extractedSizeLimitExceeded = err else {
                return XCTFail("Expected extractedSizeLimitExceeded, got \(err)")
            }
        }
    }

    func testPackageParserBlocksReservedIdsAndOversizedSprites() throws {
        let validSwift = """
        // @ninebot-theme
        // id: cyber
        // name: Hijack
        // shortTag: HIJ
        // subtitle: bad
        // author: Eve
        // entry: drawHijackTheme
        func drawHijackTheme(canvas: DashCanvas, snapshot: TelemetrySnapshot) {
            canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: canvas.width, height: canvas.height), color: rgba(0.0, 0.0, 0.0))
        }
        """
        XCTAssertThrowsError(
            try HotThemePackageParser.parse(files: ["HijackTheme.swift": Data(validSwift.utf8)])
        ) { err in
            guard case HotThemePackageError.reservedThemeId = err else {
                return XCTFail("Expected reservedThemeId, got \(err)")
            }
        }

        // Reserved legacy alias `bmw` must also be rejected
        let bmwSwift = validSwift.replacingOccurrences(of: "id: cyber", with: "id: bmw")
        XCTAssertThrowsError(
            try HotThemePackageParser.parse(files: ["BmwTheme.swift": Data(bmwSwift.utf8)])
        ) { err in
            guard case HotThemePackageError.reservedThemeId = err else {
                return XCTFail("Expected reservedThemeId for bmw, got \(err)")
            }
        }

        // Built-in ID cannot be shadowed in ThemeSelection.fromSaved
        let sel = ThemeSelection.fromSaved("cyber", isInstalledHotTheme: { _ in true })
        XCTAssertEqual(sel, .builtin(.cyberSport))
        let bmwSel = ThemeSelection.fromSaved("bmw", isInstalledHotTheme: { _ in true })
        XCTAssertEqual(bmwSel, .builtin(.motoSport))

        // Oversized PNG dimension (> 2048px) must be rejected without full bitmap decode
        let hugePNG = makeMinimalPNG(width: 4096, height: 1024)
        let okSwift = validSwift.replacingOccurrences(of: "id: cyber", with: "id: neon_spark")
        XCTAssertThrowsError(
            try HotThemePackageParser.parse(files: [
                "SparkTheme.swift": Data(okSwift.utf8),
                "assets/bg.png": hugePNG,
            ])
        ) { err in
            guard case HotThemePackageError.invalidImageAsset = err else {
                return XCTFail("Expected invalidImageAsset, got \(err)")
            }
        }
    }

    func testHotThemeStoreEndToEndInstallRenderAndUninstall() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("nd_hot_store_test_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = HotThemeStore(baseDirectory: tmpDir)
        let swiftSrc = """
        // @ninebot-theme
        // id: neon_test
        // name: Neon Test
        // shortTag: NEON
        // subtitle: Unit Test
        // author: Tester
        // entry: drawNeonTestTheme
        func drawNeonTestTheme(
            canvas: DashCanvas,
            powerFX: PowerFXState,
            reactiveFX: ReactiveThemeState,
            snapshot: TelemetrySnapshot
        ) {
            canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: canvas.screen.width, height: canvas.screen.height), color: rgba(12.0, 24.0, 48.0))
            canvas.drawText(text: fmt0(snapshot.speedKmh), x: 100.0, y: 120.0, size: 48.0, weight: .bold, color: rgba(0.0, 232.0, 255.0), align: .center)
        }
        """
        let zip = try SafeZipExtractor.createZipData(files: [
            "neon-repo-main/NeonTestTheme.swift": Data(swiftSrc.utf8),
            "neon-repo-main/assets/badge.png": makeMinimalPNG(width: 64, height: 64),
        ])

        let installed = try store.installFromZipData(zip, ownerSlug: "alice")
        XCTAssertEqual(installed.installId, "hot.alice.neon_test")
        XCTAssertTrue(store.isInstalled("hot.alice.neon_test"))
        XCTAssertNotNil(store.resolveAssetURL(scopedKey: "__hot__/hot.alice.neon_test/badge"))

        // Render via DashboardRenderer using ThemeSelection.hot
        let renderer = DashboardRenderer(hotThemeStore: store)
        let buffer = renderer.renderPixelBuffer(
            snapshot: TelemetrySnapshot(speedKmh: 52.0, vehiclePowerWatts: 900.0, vehicleBatteryPercent: 78, bleConnected: true),
            selection: .hot(installed.installId),
            screenProfile: .fiveInch
        )
        XCTAssertNotNil(buffer)
        XCTAssertNil(store.lastRuntimeError(for: installed.installId))

        // Reload store from disk to verify persistence & .fluxbc cache
        let reloaded = HotThemeStore(baseDirectory: tmpDir)
        XCTAssertTrue(reloaded.isInstalled("hot.alice.neon_test"))
        XCTAssertNotNil(reloaded.executable(for: "hot.alice.neon_test"))

        reloaded.uninstall(installId: installed.installId)
        XCTAssertFalse(reloaded.isInstalled("hot.alice.neon_test"))
    }
}
