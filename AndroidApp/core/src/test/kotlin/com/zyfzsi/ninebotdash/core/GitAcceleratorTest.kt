// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core

import com.zyfzsi.ninebotdash.core.hottheme.GitAccelerationConfig
import com.zyfzsi.ninebotdash.core.hottheme.GitAccelerationMode
import com.zyfzsi.ninebotdash.core.hottheme.GitAccelerator
import com.zyfzsi.ninebotdash.core.hottheme.GitExpectedPayload
import com.zyfzsi.ninebotdash.core.hottheme.GitHostPlatform
import com.zyfzsi.ninebotdash.core.hottheme.GitHttpTransport
import com.zyfzsi.ninebotdash.core.hottheme.GitImportResult
import com.zyfzsi.ninebotdash.core.hottheme.GitRepoLocator
import com.zyfzsi.ninebotdash.core.hottheme.GitRepoLocatorException
import com.zyfzsi.ninebotdash.core.hottheme.HotThemeCapabilityFlags
import com.zyfzsi.ninebotdash.core.hottheme.HotThemeManifest
import com.zyfzsi.ninebotdash.core.hottheme.HotThemeSourceKind
import com.zyfzsi.ninebotdash.core.hottheme.InstalledHotTheme
import com.zyfzsi.ninebotdash.core.hottheme.MirrorHealthTracker
import com.zyfzsi.ninebotdash.core.hottheme.ThemeRegistryClient
import com.zyfzsi.ninebotdash.core.hottheme.ThemeRegistryEntry
import com.zyfzsi.ninebotdash.core.hottheme.ThemeRegistryFileDigest
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class GitAcceleratorTest {
    @Test
    fun locatorParsesAllPlatformsAndRejectsUnsafeUrls() {
        val gh = GitRepoLocator.parse("https://github.com/alice/neon.git")
        assertEquals(GitHostPlatform.GITHUB, gh.platform)
        assertEquals("alice", gh.owner)
        assertEquals("neon", gh.repo)

        val ghTree = GitRepoLocator.parse("https://github.com/alice/pack/tree/v1.0/themes/cyber")
        assertEquals("v1.0", ghTree.ref)
        assertEquals("themes/cyber", ghTree.subpath)

        val gitee = GitRepoLocator.parse("https://gitee.com/bob/dash/tree/master/pkg")
        assertEquals(GitHostPlatform.GITEE, gitee.platform)
        assertTrue(gitee.platform.isDomesticDirect)
        assertEquals("pkg", gitee.subpath)

        val gitcode = GitRepoLocator.parse("https://gitcode.com/carol/dash")
        assertEquals(GitHostPlatform.GITCODE, gitcode.platform)

        val atomgit = GitRepoLocator.parse("https://atomgit.com/dave/dash/-/tree/main/a")
        assertEquals(GitHostPlatform.ATOMGIT, atomgit.platform)
        assertEquals("a", atomgit.subpath)

        val zip = GitRepoLocator.parse("https://example.com/a/b.ndtheme")
        assertEquals(GitHostPlatform.DIRECT_ARCHIVE, zip.platform)

        assertThrows(GitRepoLocatorException::class.java) {
            GitRepoLocator.parse("http://github.com/alice/neon")
        }
        assertThrows(GitRepoLocatorException::class.java) {
            GitRepoLocator.parse("https://github.com/alice/neon#subpath=../evil")
        }
    }

    @Test
    fun failoverSkipsHtmlPortalAndShaMismatch() {
        val valid = "{\"ok\":true}".toByteArray()
        val sha = GitAccelerator.sha256Hex(valid)
        val tampered = "{\"ok\":false}".toByteArray()
        val html = "<!DOCTYPE html><html><body>portal</body></html>".toByteArray()

        val transport = GitHttpTransport { url, _, _ ->
            when {
                url.contains("cdn.jsdelivr.net") -> 200 to html
                url.contains("fastly.jsdelivr.net") -> 200 to tampered
                url.contains("testingcf.jsdelivr.net") -> 200 to valid
                else -> 502 to ByteArray(0)
            }
        }
        val tracker = MirrorHealthTracker(cooldownSeconds = 600.0)
        val acc = GitAccelerator(healthTracker = tracker, transport = transport)
        val src = GitRepoLocator.parse("https://github.com/alice/neon")
        val cands = acc.buildRawFileCandidates(src, "main", "theme.json")

        val res = acc.fetchWithFailover(cands, GitExpectedPayload.JSON, expectedSha256 = sha)
        assertEquals("jsdelivr_cf", res.nodeId)
        assertArrayEquals(valid, res.data)
        assertTrue(tracker.isInCooldown("jsdelivr_cdn"))
        assertTrue(tracker.isInCooldown("jsdelivr_fastly"))
        assertFalse(tracker.isInCooldown("jsdelivr_cf"))
    }

    @Test
    fun prioritizesDomesticMirrorAndCustomProxy() {
        val acc = GitAccelerator(
            GitAccelerationConfig(
                mode = GitAccelerationMode.CUSTOM_PROXY,
                customProxyUrl = "https://proxy.example.com/"
            )
        )
        val src = GitRepoLocator.parse("https://github.com/alice/neon")
        val mirror = GitRepoLocator.parse("https://gitee.com/alice/neon")
        val cands = acc.buildRawFileCandidates(src, "main", "theme.json", listOf(mirror))
        assertTrue(cands[0].url.startsWith("https://gitee.com/"))
        assertTrue(cands[1].url.startsWith("https://proxy.example.com/https://raw.githubusercontent.com/"))
    }

    @Test
    fun registryFallbackVerifiedDownloadAndFlatTreeImport() {
        val swiftSrc = """
            // @ninebot-theme
            // id: pulse_wave
            // name: Pulse Wave
            // shortTag: PULSE
            // subtitle: Test
            // author: Alice
            // entry: drawPulse
            func drawPulse(canvas: DashCanvas, snapshot: TelemetrySnapshot) {}
        """.trimIndent().toByteArray()
        val swiftSha = GitAccelerator.sha256Hex(swiftSrc)
        val manifest = """
            {"schemaVersion":1,"id":"pulse_wave","version":"1.2.0","name":"Pulse Wave","shortTag":"PULSE","subtitle":"Reg","description":"Desc","author":"Alice","entryFile":"PulseTheme.swift","entry":"drawPulse"}
        """.trimIndent().toByteArray()
        val manifestSha = GitAccelerator.sha256Hex(manifest)

        val indexJson = """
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
                  "subtitle": "Reg",
                  "description": "Desc",
                  "author": "Alice",
                  "license": "GPL-3.0-only",
                  "version": "1.2.0",
                  "appearance": "dark",
                  "brands": ["all"],
                  "screens": ["all"],
                  "tags": ["cyber"],
                  "repo": "https://github.com/alice/pulse",
                  "subpath": "",
                  "mirrors": [],
                  "ref": "main",
                  "commitSha": "0123456789abcdef0123456789abcdef01234567",
                  "entryFile": "PulseTheme.swift",
                  "entry": "drawPulse",
                  "packageSizeBytes": 300,
                  "capabilities": {},
                  "files": [
                    {"path":"theme.json","sha256":"$manifestSha","size":${manifest.size}},
                    {"path":"PulseTheme.swift","sha256":"$swiftSha","size":${swiftSrc.size}}
                  ]
                }
              ]
            }
        """.trimIndent().toByteArray()

        val flatTree = """{"files":[{"name":"/README.md","size":12},{"name":"/ZeroTheme.swift","size":${swiftSrc.size}}]}""".toByteArray()

        val transport = GitHttpTransport { url, _, _ ->
            when {
                url.contains("NinebotDash-Themes@registry-dist") || url.contains("NinebotDash-Themes/registry-dist") -> 404 to ByteArray(0)
                url.contains("NinebotDash-Themes@main/dist/index.v1.json") -> 200 to indexJson
                url.contains("alice/pulse@0123456789abcdef0123456789abcdef01234567/theme.json") -> 200 to manifest
                url.contains("alice/pulse@0123456789abcdef0123456789abcdef01234567/PulseTheme.swift") -> 200 to swiftSrc
                url.contains("data.jsdelivr.com/v1/package/gh/bob/zero@main/flat") -> 200 to flatTree
                url.contains("bob/zero@main/ZeroTheme.swift") -> 200 to swiftSrc
                else -> 404 to ByteArray(0)
            }
        }

        val client = ThemeRegistryClient(GitAccelerator(transport = transport))
        val res = client.fetchRegistryIndex(forceRefresh = true)
        assertFalse(res.fromCache)
        assertEquals(1, res.index.themes.size)

        val dl = client.downloadTheme(res.index.themes[0])
        assertEquals("hot.alice.pulse_wave", dl.overrideInstallId)
        assertArrayEquals(swiftSrc, dl.files["PulseTheme.swift"])

        val imported = client.importFromUrl("https://github.com/bob/zero")
        assertTrue(imported is GitImportResult.Package)
        assertArrayEquals(swiftSrc, (imported as GitImportResult.Package).downloaded.files["ZeroTheme.swift"])

        val old = InstalledHotTheme(
            installId = "hot.alice.pulse_wave",
            manifest = HotThemeManifest(
                id = "pulse_wave", version = "1.0.0", name = "Pulse", shortTag = "PULSE",
                subtitle = "Old", description = "Old", author = "Alice",
                entryFile = "PulseTheme.swift", entry = "drawPulse"
            ),
            sourceKind = HotThemeSourceKind.REGISTRY,
            sourceSha256 = "old",
            installedAtEpochSec = 0.0,
            packageByteSize = 10
        )
        val updates = ThemeRegistryClient.availableUpdates(listOf(old), res.index)
        assertEquals("1.2.0", updates["hot.alice.pulse_wave"]?.version)
        assertTrue(ThemeRegistryClient.isAppVersionCompatible("1.6.0", "1.7.0"))
        assertFalse(ThemeRegistryClient.isAppVersionCompatible("2.0.0", "1.7.0"))
    }

    @Test
    fun freshBranchOrderingAndSourceShaUpdateDetection() {
        val accel = GitAccelerator()
        val src = GitRepoLocator.parse("https://github.com/zyfzsi/NinebotDash-Themes")

        val branchCands = accel.buildRawFileCandidates(
            source = src,
            ref = "registry-dist",
            filePath = "dist/index.v1.json",
            preferFreshBranchRead = true
        )
        val firstProxyIdx = branchCands.indexOfFirst { it.nodeId.startsWith("gh_") || it.nodeId == "ghfast_top" }
        val firstCdnIdx = branchCands.indexOfFirst { it.nodeId.startsWith("jsdelivr_") }
        assertTrue(firstProxyIdx >= 0 && firstCdnIdx >= 0 && firstProxyIdx < firstCdnIdx)

        val shaCands = accel.buildRawFileCandidates(
            source = src,
            ref = "1c6141f26284dad9ce9d1ca422e52e74eb5faabe",
            filePath = "themes/misport/MiSportTheme.swift",
            preferFreshBranchRead = true
        )
        assertTrue(shaCands.first().nodeId.startsWith("jsdelivr_"))

        val installedDirect = InstalledHotTheme(
            installId = "hot.zyfzsi.misport",
            manifest = HotThemeManifest(
                id = "misport", version = "1.0.0", name = "MiSport", shortTag = "MISPORT",
                subtitle = "Sub", description = "Desc", author = "@Fancy",
                entryFile = "MiSportTheme.swift", entry = "drawMiSportTheme"
            ),
            sourceKind = HotThemeSourceKind.GIT,
            sourceUrl = "https://github.com/zyfzsi/NinebotDash-Themes",
            sourceSubpath = "themes/misport",
            sourceRef = "main",
            commitSha = null,
            sourceSha256 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            installedAtEpochSec = 0.0,
            packageByteSize = 100
        )
        val remoteChanged = ThemeRegistryEntry(
            installId = "hot.zyfzsi.misport", id = "misport", name = "MiSport", shortTag = "MISPORT",
            subtitle = "Sub", description = "Desc", author = "@Fancy", authorUrl = null,
            license = "GPL-3.0-only", version = "1.0.0", minAppVersion = null, appearance = "dark",
            brands = listOf("all"), screens = listOf("all"), tags = emptyList(),
            repo = "https://github.com/zyfzsi/NinebotDash-Themes", subpath = "themes/misport",
            mirrors = emptyList(), ref = "main", commitSha = "1c6141f26284dad9ce9d1ca422e52e74eb5faabe",
            entryFile = "MiSportTheme.swift", entry = "drawMiSportTheme", nitroEntry = null,
            previewPath = null, packageSizeBytes = 120, capabilities = HotThemeCapabilityFlags(),
            files = listOf(ThemeRegistryFileDigest("MiSportTheme.swift", "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", 120))
        )
        assertTrue(ThemeRegistryClient.isRemoteEntryNewer(remoteChanged, installedDirect))

        val remoteSame = remoteChanged.copy(
            files = listOf(ThemeRegistryFileDigest("MiSportTheme.swift", "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", 120))
        )
        assertFalse(ThemeRegistryClient.isRemoteEntryNewer(remoteSame, installedDirect))
    }
}
