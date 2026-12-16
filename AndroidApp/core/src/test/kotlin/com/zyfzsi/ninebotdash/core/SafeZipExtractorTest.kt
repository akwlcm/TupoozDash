// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core

import com.zyfzsi.ninebotdash.core.hottheme.HotThemePackageException
import com.zyfzsi.ninebotdash.core.hottheme.HotThemePackageParser
import com.zyfzsi.ninebotdash.core.hottheme.SafeZipException
import com.zyfzsi.ninebotdash.core.hottheme.SafeZipExtractor
import com.zyfzsi.ninebotdash.core.hottheme.ThemeSelection
import com.zyfzsi.ninebotdash.core.telemetry.DashboardTheme
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.util.zip.CRC32

class SafeZipExtractorTest {
    private fun makeMinimalPng(width: Int, height: Int): ByteArray {
        val out = ByteArrayOutputStream()
        out.write(byteArrayOf(0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A))
        out.write(byteArrayOf(0x00, 0x00, 0x00, 0x0D))
        out.write(byteArrayOf(0x49, 0x48, 0x44, 0x52))
        out.write(byteArrayOf(
            ((width ushr 24) and 0xFF).toByte(),
            ((width ushr 16) and 0xFF).toByte(),
            ((width ushr 8) and 0xFF).toByte(),
            (width and 0xFF).toByte(),
            ((height ushr 24) and 0xFF).toByte(),
            ((height ushr 16) and 0xFF).toByte(),
            ((height ushr 8) and 0xFF).toByte(),
            (height and 0xFF).toByte(),
            8, 6, 0, 0, 0
        ))
        out.write(byteArrayOf(0, 0, 0, 0))
        return out.toByteArray()
    }

    private fun buildRawZip(entries: List<Triple<String, ByteArray, Int>>): ByteArray {
        val out = ByteArrayOutputStream()
        val cd = ByteArrayOutputStream()
        fun u16(s: ByteArrayOutputStream, v: Int) {
            s.write(v and 0xFF); s.write((v ushr 8) and 0xFF)
        }
        fun u32(s: ByteArrayOutputStream, v: Long) {
            s.write((v and 0xFF).toInt())
            s.write(((v ushr 8) and 0xFF).toInt())
            s.write(((v ushr 16) and 0xFF).toInt())
            s.write(((v ushr 24) and 0xFF).toInt())
        }
        for ((name, data, unixMode) in entries) {
            val nameBytes = name.toByteArray(Charsets.UTF_8)
            val crc = CRC32().apply { update(data) }.value
            val localOff = out.size().toLong()
            u32(out, 0x04034B50L)
            u16(out, 20); u16(out, 0x0800); u16(out, 0); u16(out, 0); u16(out, 0)
            u32(out, crc); u32(out, data.size.toLong()); u32(out, data.size.toLong())
            u16(out, nameBytes.size); u16(out, 0)
            out.write(nameBytes); out.write(data)

            u32(cd, 0x02014B50L)
            u16(cd, 0x0314); u16(cd, 20); u16(cd, 0x0800); u16(cd, 0); u16(cd, 0); u16(cd, 0)
            u32(cd, crc); u32(cd, data.size.toLong()); u32(cd, data.size.toLong())
            u16(cd, nameBytes.size); u16(cd, 0); u16(cd, 0); u16(cd, 0); u16(cd, 0)
            u32(cd, unixMode.toLong() shl 16); u32(cd, localOff)
            cd.write(nameBytes)
        }
        val cdOff = out.size().toLong()
        val cdBytes = cd.toByteArray()
        out.write(cdBytes)
        u32(out, 0x06054B50L)
        u16(out, 0); u16(out, 0); u16(out, entries.size); u16(out, entries.size)
        u32(out, cdBytes.size.toLong()); u32(out, cdOff); u16(out, 0)
        return out.toByteArray()
    }

    @Test
    fun roundTripStripsSingleRootFolder() {
        val swift = "func drawDemo(canvas: DashCanvas, snapshot: TelemetrySnapshot) {}\n".repeat(30)
        val zip = SafeZipExtractor.createZipData(mapOf(
            "repo-main/theme.json" to "{\"schemaVersion\":1}".toByteArray(),
            "repo-main/DemoTheme.swift" to swift.toByteArray()
        ))
        val extracted = SafeZipExtractor.extractFiles(zip)
        assertArrayEquals("{\"schemaVersion\":1}".toByteArray(), extracted["theme.json"])
        assertArrayEquals(swift.toByteArray(), extracted["DemoTheme.swift"])
    }

    @Test
    fun blocksZipSlipSymlinksFontsAndZipBomb() {
        val zipSlip = buildRawZip(listOf(Triple("../evil.swift", "x".toByteArray(), 0x81A4)))
        assertThrows(SafeZipException::class.java) { SafeZipExtractor.extractFiles(zipSlip) }

        val symlink = buildRawZip(listOf(Triple("link.swift", "/etc/passwd".toByteArray(), 0xA1FF)))
        assertThrows(SafeZipException::class.java) { SafeZipExtractor.extractFiles(symlink) }

        val fontZip = buildRawZip(listOf(Triple("assets/bad.ttf", byteArrayOf(1, 2, 3), 0x81A4)))
        assertThrows(SafeZipException::class.java) { SafeZipExtractor.extractFiles(fontZip) }

        val zeros = ByteArray(256 * 1024)
        val bombZip = SafeZipExtractor.createZipData(mapOf("Theme.swift" to zeros))
        assertThrows(SafeZipException::class.java) {
            SafeZipExtractor.extractFiles(bombZip, maxTotalExtractedBytes = 64 * 1024)
        }
    }

    @Test
    fun blocksReservedBuiltinIdsAndOversizedPngs() {
        val hijack = """
            // @ninebot-theme
            // id: cyber
            // name: Hijack
            // shortTag: HIJ
            // subtitle: bad
            // author: Eve
            // entry: drawHijack
            func drawHijack(canvas: DashCanvas, snapshot: TelemetrySnapshot) {}
        """.trimIndent()
        val e1 = assertThrows(HotThemePackageException::class.java) {
            HotThemePackageParser.parse(mapOf("HijackTheme.swift" to hijack.toByteArray()))
        }
        org.junit.Assert.assertTrue(e1.message.orEmpty().contains("保留"))

        val bmw = hijack.replace("id: cyber", "id: bmw")
        val e2 = assertThrows(HotThemePackageException::class.java) {
            HotThemePackageParser.parse(mapOf("BmwTheme.swift" to bmw.toByteArray()))
        }
        org.junit.Assert.assertTrue(e2.message.orEmpty().contains("保留"))

        assertEquals(
            ThemeSelection.Builtin(DashboardTheme.CYBER_SPORT),
            ThemeSelection.fromSaved("cyber") { true }
        )
        assertEquals(
            ThemeSelection.Builtin(DashboardTheme.MOTO_SPORT),
            ThemeSelection.fromSaved("bmw") { true }
        )

        val valid = hijack.replace("id: cyber", "id: spark_ui")
        val e3 = assertThrows(HotThemePackageException::class.java) {
            HotThemePackageParser.parse(mapOf(
                "SparkTheme.swift" to valid.toByteArray(),
                "assets/huge.png" to makeMinimalPng(4096, 512)
            ))
        }
        org.junit.Assert.assertTrue(e3.message.orEmpty().contains("尺寸"))
    }
}
