// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation
import XCTest
@testable import NinebotDashCore

final class GitAcceleratorTests: XCTestCase {
    func testGitRepoLocatorParsesAllPlatformsAndShorthands() throws {
        let gh = try GitRepoLocator.parse("https://github.com/alice/neon-dash.git")
        XCTAssertEqual(gh.platform, .github)
        XCTAssertEqual(gh.owner, "alice")
        XCTAssertEqual(gh.repo, "neon-dash")
        XCTAssertNil(gh.ref)
        XCTAssertEqual(gh.subpath, "")

        let ghTree = try GitRepoLocator.parse("https://github.com/alice/pack/tree/v1.2.0/themes/cyber_cat")
        XCTAssertEqual(ghTree.platform, .github)
        XCTAssertEqual(ghTree.ref, "v1.2.0")
        XCTAssertEqual(ghTree.subpath, "themes/cyber_cat")

        let ghTag = try GitRepoLocator.parse("https://github.com/alice/neon-dash/releases/tag/v2.0.0#subpath=sub/dir")
        XCTAssertEqual(ghTag.ref, "v2.0.0")
        XCTAssertEqual(ghTag.subpath, "sub/dir")

        let short = try GitRepoLocator.parse("alice/neon-dash@dev#themes/a")
        XCTAssertEqual(short.platform, .github)
        XCTAssertEqual(short.owner, "alice")
        XCTAssertEqual(short.repo, "neon-dash")
        XCTAssertEqual(short.ref, "dev")
        XCTAssertEqual(short.subpath, "themes/a")

        let gitee = try GitRepoLocator.parse("https://gitee.com/bob/dash-theme/tree/master/pkg")
        XCTAssertEqual(gitee.platform, .gitee)
        XCTAssertTrue(gitee.platform.isDomesticDirect)
        XCTAssertEqual(gitee.ref, "master")
        XCTAssertEqual(gitee.subpath, "pkg")

        let gitcode = try GitRepoLocator.parse("https://gitcode.com/carol/dash-theme")
        XCTAssertEqual(gitcode.platform, .gitcode)

        let atomgit = try GitRepoLocator.parse("https://atomgit.com/dave/dash-theme/-/tree/main/theme_a")
        XCTAssertEqual(atomgit.platform, .atomgit)
        XCTAssertEqual(atomgit.ref, "main")
        XCTAssertEqual(atomgit.subpath, "theme_a")

        let zip = try GitRepoLocator.parse("https://example.com/releases/cool.ndtheme")
        XCTAssertEqual(zip.platform, .directArchive)

        let rawGH = try GitRepoLocator.parse("https://raw.githubusercontent.com/alice/neon/main/sub/theme.json")
        XCTAssertEqual(rawGH.platform, .github)
        XCTAssertEqual(rawGH.ref, "main")
        XCTAssertEqual(rawGH.subpath, "sub")

        // Security checks: non-HTTPS non-local & path traversal rejected
        XCTAssertThrowsError(try GitRepoLocator.parse("http://github.com/alice/neon"))
        XCTAssertThrowsError(try GitRepoLocator.parse("https://github.com/alice/neon#subpath=../secret"))
    }

    func testAcceleratorFailoverRejectsHtmlHijackAndHashMismatch() async throws {
        let validJson = Data("{\"hello\":\"world\"}".utf8)
        let validSha = GitAccelerator.sha256Hex(validJson)
        let tamperedJson = Data("{\"hello\":\"tampered\"}".utf8)
        let htmlPortal = Data("<!DOCTYPE html><html><body>Captive Portal</body></html>".utf8)

        let transport: GitDataTransport = { url, _ in
            let s = url.absoluteString
            if s.contains("cdn.jsdelivr.net") {
                return (htmlPortal, 200) // HTML captive portal masquerading as 200!
            }
            if s.contains("fastly.jsdelivr.net") {
                return (tamperedJson, 200) // Tampered content failing SHA-256!
            }
            if s.contains("testingcf.jsdelivr.net") {
                return (validJson, 200) // Clean node!
            }
            return (Data(), 502)
        }

        let tracker = MirrorHealthTracker(cooldownSeconds: 600)
        let acc = GitAccelerator(healthTracker: tracker, transport: transport)
        let src = try GitRepoLocator.parse("https://github.com/alice/neon")
        let cands = acc.buildRawFileCandidates(source: src, ref: "main", filePath: "theme.json")

        let res = try await acc.fetchWithFailover(
            candidates: cands,
            expected: .json,
            expectedSha256: validSha
        )
        XCTAssertEqual(res.nodeId, "jsdelivr_cf")
        XCTAssertEqual(res.data, validJson)
        XCTAssertTrue(tracker.isInCooldown(nodeId: "jsdelivr_cdn"))
        XCTAssertTrue(tracker.isInCooldown(nodeId: "jsdelivr_fastly"))
        XCTAssertFalse(tracker.isInCooldown(nodeId: "jsdelivr_cf"))
    }

    func testAcceleratorPrefersDomesticGiteeMirrorAndCustomProxy() throws {
        let acc = GitAccelerator(config: GitAccelerationConfig(
            mode: .customProxy,
            customProxyURL: "https://myproxy.example.com/"
        ))
        let src = try GitRepoLocator.parse("https://github.com/alice/neon")
        let mirror = try GitRepoLocator.parse("https://gitee.com/alice/neon")
        let cands = acc.buildRawFileCandidates(source: src, ref: "main", filePath: "theme.json", mirrors: [mirror])

        XCTAssertEqual(cands[0].url.host, "gitee.com")
        XCTAssertTrue(cands[1].url.absoluteString.hasPrefix("https://myproxy.example.com/https://raw.githubusercontent.com/"))
    }

    func testRegistryClientFetchFallbackShaDownloadAndZeroConfigFlatTree() async throws {
        let swiftSrc = """
        // @ninebot-theme
        // id: pulse_wave
        // name: Pulse Wave
        // shortTag: PULSE
        // subtitle: Zero Config
        // author: Alice
        // entry: drawPulseWave
        func drawPulseWave(canvas: DashCanvas, snapshot: TelemetrySnapshot) {
            canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: canvas.width, height: canvas.height), color: rgba(0.0, 0.0, 0.0))
        }
        """
        let swiftData = Data(swiftSrc.utf8)
        let swiftSha = GitAccelerator.sha256Hex(swiftData)
        let manifestJson = """
        {
          "schemaVersion": 1,
          "id": "pulse_wave",
          "version": "1.2.0",
          "name": "Pulse Wave",
          "shortTag": "PULSE",
          "subtitle": "Registry Theme",
          "description": "Test",
          "author": "Alice",
          "entryFile": "PulseWaveTheme.swift",
          "entry": "drawPulseWave"
        }
        """
        let manifestData = Data(manifestJson.utf8)
        let manifestSha = GitAccelerator.sha256Hex(manifestData)

        let indexJson = """
        {
          "schemaVersion": 1,
          "generatedAt": "2026-04-01T00:00:00Z",
          "registryRepo": "zyfzsi/NinebotDash-Themes",
          "themes": [
            {
              "installId": "hot.alice.pulse_wave",
              "id": "pulse_wave",
              "name": "Pulse Wave",
              "shortTag": "PULSE",
              "subtitle": "Registry Theme",
              "description": "Test",
              "author": "Alice",
              "license": "GPL-3.0-only",
              "version": "1.2.0",
              "appearance": "dark",
              "brands": ["all"],
              "screens": ["all"],
              "tags": ["cyber"],
              "repo": "https://github.com/alice/pulse-wave",
              "subpath": "",
              "mirrors": [],
              "ref": "main",
              "commitSha": "0123456789abcdef0123456789abcdef01234567",
              "entryFile": "PulseWaveTheme.swift",
              "entry": "drawPulseWave",
              "packageSizeBytes": 400,
              "capabilities": {
                "reactive": true,
                "navigation": true,
                "mapBackdrop": true,
                "continuousDynamic": false,
                "fullScreenMap": false,
                "requiresNinebotBLE": false,
                "usesGear": false,
                "nitroOpaqueTakeover": false,
                "customWallpaper": false
              },
              "files": [
                {"path": "theme.json", "sha256": "\(manifestSha)", "size": \(manifestData.count)},
                {"path": "PulseWaveTheme.swift", "sha256": "\(swiftSha)", "size": \(swiftData.count)}
              ]
            }
          ]
        }
        """

        let flatTreeJson = """
        {"files":[{"name":"/README.md","size":10},{"name":"/ZeroTheme.swift","size":\(swiftData.count)}]}
        """

        let transport: GitDataTransport = { url, _ in
            let s = url.absoluteString
            // Simulate registry-dist 404 -> fallback to main!
            if s.contains("NinebotDash-Themes@registry-dist") || s.contains("NinebotDash-Themes/registry-dist") {
                return (Data(), 404)
            }
            if s.contains("NinebotDash-Themes@main/dist/index.v1.json") {
                return (Data(indexJson.utf8), 200)
            }
            if s.contains("alice/pulse-wave@0123456789abcdef0123456789abcdef01234567/theme.json") {
                return (manifestData, 200)
            }
            if s.contains("alice/pulse-wave@0123456789abcdef0123456789abcdef01234567/PulseWaveTheme.swift") {
                return (swiftData, 200)
            }
            if s.contains("data.jsdelivr.com/v1/package/gh/bob/zero-repo@main/flat") {
                return (Data(flatTreeJson.utf8), 200)
            }
            if s.contains("bob/zero-repo@main/ZeroTheme.swift") {
                return (swiftData, 200)
            }
            return (Data(), 404)
        }

        let tmpCache = FileManager.default.temporaryDirectory
            .appendingPathComponent("nd_reg_cache_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpCache) }

        let client = ThemeRegistryClient(
            accelerator: GitAccelerator(transport: transport),
            cacheDirectory: tmpCache
        )

        // 1. Fetch index (registry-dist 404 -> main succeeds)
        let fetched = try await client.fetchRegistryIndex(forceRefresh: true)
        XCTAssertFalse(fetched.fromCache)
        XCTAssertEqual(fetched.index.themes.count, 1)
        let entry = fetched.index.themes[0]

        // 2. Download verified theme files with SHA-256 check
        let downloaded = try await client.downloadTheme(from: entry)
        XCTAssertEqual(downloaded.overrideInstallId, "hot.alice.pulse_wave")
        XCTAssertEqual(downloaded.files["PulseWaveTheme.swift"], swiftData)

        // 3. Zero-config GitHub repo discovery via jsDelivr flat tree
        let gitImport = try await client.importFromURL("https://github.com/bob/zero-repo")
        guard case .package(let zeroPkg) = gitImport else {
            return XCTFail("Expected .package from zero-config repo")
        }
        XCTAssertEqual(zeroPkg.ownerSlug, "bob")
        XCTAssertEqual(zeroPkg.files["ZeroTheme.swift"], swiftData)

        // 4. Version update check
        let oldInstalled = InstalledHotTheme(
            installId: "hot.alice.pulse_wave",
            manifest: HotThemeManifest(
                id: "pulse_wave",
                version: "1.0.0",
                name: "Pulse Wave",
                shortTag: "PULSE",
                subtitle: "Old",
                description: "Old",
                author: "Alice",
                entryFile: "PulseWaveTheme.swift",
                entry: "drawPulseWave"
            ),
            sourceKind: .registry,
            sourceSha256: "old",
            installedAtEpochSec: 0,
            packageByteSize: 100
        )
        let updates = ThemeRegistryClient.availableUpdates(installed: [oldInstalled], index: fetched.index)
        XCTAssertEqual(updates["hot.alice.pulse_wave"]?.version, "1.2.0")
        XCTAssertTrue(ThemeRegistryClient.isAppVersionCompatible(minAppVersion: "1.6.0", currentAppVersion: "1.7.0"))
        XCTAssertFalse(ThemeRegistryClient.isAppVersionCompatible(minAppVersion: "2.0.0", currentAppVersion: "1.7.0"))
    }

    func testFreshBranchOrderingAndSourceShaUpdateDetection() throws {
        let accel = GitAccelerator()
        let src = try GitRepoLocator.parse("https://github.com/zyfzsi/NinebotDash-Themes")

        // Mutable branch ref with preferFreshBranchRead=true should prioritize gh-proxy / GitHub raw before jsDelivr.
        let branchCands = accel.buildRawFileCandidates(
            source: src,
            ref: "registry-dist",
            filePath: "dist/index.v1.json",
            preferFreshBranchRead: true
        )
        let firstProxyIdx = branchCands.firstIndex { $0.nodeId.hasPrefix("gh_") || $0.nodeId == "ghfast_top" }
        let firstCdnIdx = branchCands.firstIndex { $0.nodeId.hasPrefix("jsdelivr_") }
        XCTAssertNotNil(firstProxyIdx)
        XCTAssertNotNil(firstCdnIdx)
        XCTAssertLessThan(firstProxyIdx!, firstCdnIdx!)

        // Immutable 40-char commit SHA should still keep jsDelivr at the top tier even if preferFreshBranchRead=true.
        let shaCands = accel.buildRawFileCandidates(
            source: src,
            ref: "1c6141f26284dad9ce9d1ca422e52e74eb5faabe",
            filePath: "themes/misport/MiSportTheme.swift",
            preferFreshBranchRead: true
        )
        XCTAssertTrue(shaCands.first?.nodeId.hasPrefix("jsdelivr_") == true)

        // Direct-Git installed theme (nil commitSha, same version) should still detect entryFile SHA-256 change.
        let installedDirect = InstalledHotTheme(
            installId: "hot.zyfzsi.misport",
            manifest: HotThemeManifest(
                id: "misport",
                version: "1.0.0",
                name: "MiSport",
                shortTag: "MISPORT",
                subtitle: "Sub",
                description: "Desc",
                author: "@Fancy",
                entryFile: "MiSportTheme.swift",
                entry: "drawMiSportTheme"
            ),
            sourceKind: .git,
            sourceURL: "https://github.com/zyfzsi/NinebotDash-Themes",
            sourceSubpath: "themes/misport",
            sourceRef: "main",
            commitSha: nil,
            sourceSha256: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            installedAtEpochSec: 0,
            packageByteSize: 100
        )
        let remoteSameVerNewCode = ThemeRegistryEntry(
            installId: "hot.zyfzsi.misport",
            id: "misport",
            name: "MiSport",
            shortTag: "MISPORT",
            subtitle: "Sub",
            description: "Desc",
            author: "@Fancy",
            version: "1.0.0",
            repo: "https://github.com/zyfzsi/NinebotDash-Themes",
            subpath: "themes/misport",
            ref: "main",
            commitSha: "1c6141f26284dad9ce9d1ca422e52e74eb5faabe",
            entryFile: "MiSportTheme.swift",
            entry: "drawMiSportTheme",
            files: [
                ThemeRegistryFileDigest(
                    path: "MiSportTheme.swift",
                    sha256: "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
                    size: 120
                )
            ]
        )
        XCTAssertTrue(ThemeRegistryClient.isRemoteEntryNewer(remote: remoteSameVerNewCode, installed: installedDirect))

        let remoteSameCode = ThemeRegistryEntry(
            installId: "hot.zyfzsi.misport",
            id: "misport",
            name: "MiSport",
            shortTag: "MISPORT",
            subtitle: "Sub",
            description: "Desc",
            author: "@Fancy",
            version: "1.0.0",
            repo: "https://github.com/zyfzsi/NinebotDash-Themes",
            subpath: "themes/misport",
            ref: "main",
            commitSha: "1c6141f26284dad9ce9d1ca422e52e74eb5faabe",
            entryFile: "MiSportTheme.swift",
            entry: "drawMiSportTheme",
            files: [
                ThemeRegistryFileDigest(
                    path: "MiSportTheme.swift",
                    sha256: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
                    size: 120
                )
            ]
        )
        XCTAssertFalse(ThemeRegistryClient.isRemoteEntryNewer(remote: remoteSameCode, installed: installedDirect))
    }
}
