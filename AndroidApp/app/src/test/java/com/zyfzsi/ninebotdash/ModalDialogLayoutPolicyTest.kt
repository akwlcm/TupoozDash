// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash

import com.zyfzsi.ninebotdash.ui.ModalDialogLayoutPolicy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class ModalDialogLayoutPolicyTest {

    @Test
    fun testHonor400ProThreeButtonNavClearsBothBarsUnderAnyCenteringModel() {
        // Honor 400 Pro (1264x2736, density ~3.375 -> 374x810dp, Android 15 / MagicOS,
        // punch-hole status bar 38dp + 3-button navigation bar 48dp).
        val windowH = 810f
        val topBar = 38f
        val bottomBar = 48f
        val bounds = ModalDialogLayoutPolicy.computeBounds(
            windowWidthDp = 374f,
            windowHeightDp = windowH,
            systemBarTopDp = topBar,
            systemBarBottomDp = bottomBar,
            systemBarStartDp = 0f,
            systemBarEndDp = 0f,
            imeBottomDp = 0f
        )

        assertEquals(334f, bounds.maxWidth.value, 0.01f)
        assertEquals(20f, bounds.contentPadding.value, 0.01f)

        val cardH = bounds.maxHeight.value
        assertTrue("Card height must be positive", cardH > 500f)

        // Model A: WindowManager centers inside safe area [topBar .. windowH - bottomBar]
        val usableH = windowH - topBar - bottomBar
        assertTrue("Must leave >=16dp margin top & bottom in safe area", cardH <= usableH - 32f + 0.01f)

        // Model B: Android 15 / OEM ROM centers Dialog in full display [0 .. windowH]
        val fullCenterTop = (windowH - cardH) / 2f
        val fullCenterBottom = (windowH + cardH) / 2f
        assertTrue("Top edge ($fullCenterTop) must clear status bar ($topBar) by >=16dp", fullCenterTop >= topBar + 16f - 0.01f)
        assertTrue("Bottom edge ($fullCenterBottom) must clear 3-button nav (${windowH - bottomBar}) by >=16dp", fullCenterBottom <= windowH - bottomBar - 16f + 0.01f)
    }

    @Test
    fun testMaxDisplayZoomCompactPortraitTightensPaddingAndPreservesClearance() {
        val windowW = 320f
        val windowH = 692f
        val topBar = 42f
        val bottomBar = 54f
        val bounds = ModalDialogLayoutPolicy.computeBounds(
            windowWidthDp = windowW,
            windowHeightDp = windowH,
            systemBarTopDp = topBar,
            systemBarBottomDp = bottomBar,
            systemBarStartDp = 0f,
            systemBarEndDp = 0f,
            imeBottomDp = 0f
        )

        assertEquals(288f, bounds.maxWidth.value, 0.01f)
        assertEquals(16f, bounds.contentPadding.value, 0.01f)
        assertEquals(552f, bounds.maxHeight.value, 0.01f)
        assertTrue((windowH + bounds.maxHeight.value) / 2f <= windowH - bottomBar - 16f + 0.01f)
    }

    @Test
    fun testLandscapeWithSideCutoutAndSideNavBarStaysInsideSafeBounds() {
        val windowW = 810f
        val windowH = 374f
        val topBar = 24f
        val startCutout = 38f
        val endNavBar = 48f
        val bounds = ModalDialogLayoutPolicy.computeBounds(
            windowWidthDp = windowW,
            windowHeightDp = windowH,
            systemBarTopDp = topBar,
            systemBarBottomDp = 0f,
            systemBarStartDp = startCutout,
            systemBarEndDp = endNavBar,
            imeBottomDp = 0f
        )

        assertEquals(ModalDialogLayoutPolicy.MAX_CARD_WIDTH_DP, bounds.maxWidth.value, 0.01f)
        assertEquals(16f, bounds.contentPadding.value, 0.01f)

        val fullCenterLeft = (windowW - bounds.maxWidth.value) / 2f
        val fullCenterRight = (windowW + bounds.maxWidth.value) / 2f
        assertTrue(fullCenterLeft >= startCutout)
        assertTrue(fullCenterRight <= windowW - endNavBar)

        val fullCenterTop = (windowH - bounds.maxHeight.value) / 2f
        assertTrue(fullCenterTop >= topBar + 12f - 0.01f)
        assertTrue(bounds.maxHeight.value < windowH - topBar)
    }

    @Test
    fun testTabletAndFoldableCapDialogWidth() {
        val bounds = ModalDialogLayoutPolicy.computeBounds(
            windowWidthDp = 840f,
            windowHeightDp = 1100f,
            systemBarTopDp = 28f,
            systemBarBottomDp = 56f,
            systemBarStartDp = 0f,
            systemBarEndDp = 0f,
            imeBottomDp = 0f
        )

        assertEquals(ModalDialogLayoutPolicy.MAX_CARD_WIDTH_DP, bounds.maxWidth.value, 0.01f)
        assertEquals(20f, bounds.contentPadding.value, 0.01f)
        assertTrue(bounds.maxHeight.value <= 1100f - 56f * 2f - 32f + 0.01f)
    }

    @Test
    fun testSplitScreenAndFloatingMiniWindowStayBoundedAndUsable() {
        val smallSplit = ModalDialogLayoutPolicy.computeBounds(
            windowWidthDp = 300f,
            windowHeightDp = 320f,
            systemBarTopDp = 0f,
            systemBarBottomDp = 0f,
            systemBarStartDp = 0f,
            systemBarEndDp = 0f,
            imeBottomDp = 0f
        )
        assertEquals(276f, smallSplit.maxWidth.value, 0.01f)
        assertEquals(16f, smallSplit.contentPadding.value, 0.01f)
        assertTrue(smallSplit.maxHeight.value in 280f..296f)

        val tinySplit = ModalDialogLayoutPolicy.computeBounds(
            windowWidthDp = 220f,
            windowHeightDp = 200f,
            systemBarTopDp = 0f,
            systemBarBottomDp = 0f,
            systemBarStartDp = 0f,
            systemBarEndDp = 0f,
            imeBottomDp = 0f
        )
        assertTrue("Tiny split width must keep breathing margin", tinySplit.maxWidth.value in 190f..205f)
        assertTrue("Tiny split height must keep breathing margin", tinySplit.maxHeight.value in 160f..185f)
    }

    @Test
    fun testSoftKeyboardShrinksDialogAboveIme() {
        val bounds = ModalDialogLayoutPolicy.computeBounds(
            windowWidthDp = 374f,
            windowHeightDp = 810f,
            systemBarTopDp = 38f,
            systemBarBottomDp = 48f,
            systemBarStartDp = 0f,
            systemBarEndDp = 0f,
            imeBottomDp = 310f
        )

        assertTrue(
            "Dialog height (${bounds.maxHeight.value}) must fit above 310dp IME",
            bounds.maxHeight.value <= 810f - 38f - 310f - 32f + 0.01f
        )
        assertTrue(bounds.maxHeight.value >= 400f)
    }

    @Test
    fun testZeroInsetRomFallbackStillClearsTypicalSystemBars() {
        val windowH = 810f
        val bounds = ModalDialogLayoutPolicy.computeBounds(
            windowWidthDp = 374f,
            windowHeightDp = windowH,
            systemBarTopDp = 0f,
            systemBarBottomDp = 0f,
            systemBarStartDp = 0f,
            systemBarEndDp = 0f,
            imeBottomDp = 0f
        )

        assertEquals(windowH * 0.85f, bounds.maxHeight.value, 0.01f)
        // Centered clearance on each edge is 7.5% of 810dp = 60.75dp > typical 48dp 3-button nav bar
        val edgeClearance = (windowH - bounds.maxHeight.value) / 2f
        assertTrue("Fallback edge clearance ($edgeClearance) must exceed 48dp 3-button nav bar", edgeClearance > 55f)
    }

    @Test
    fun testMalformedOrOversizedInsetsNeverCollapseOrProduceNaN() {
        val oversized = ModalDialogLayoutPolicy.computeBounds(
            windowWidthDp = 374f,
            windowHeightDp = 810f,
            systemBarTopDp = 500f,
            systemBarBottomDp = 500f,
            systemBarStartDp = 300f,
            systemBarEndDp = 300f,
            imeBottomDp = 999f
        )
        assertTrue(oversized.maxWidth.value.isFinite() && oversized.maxWidth.value > 50f)
        assertTrue(oversized.maxHeight.value.isFinite() && oversized.maxHeight.value > 150f)

        val nanInputs = ModalDialogLayoutPolicy.computeBounds(
            windowWidthDp = Float.NaN,
            windowHeightDp = Float.POSITIVE_INFINITY,
            systemBarTopDp = -20f,
            systemBarBottomDp = Float.NaN,
            systemBarStartDp = -5f,
            systemBarEndDp = Float.NEGATIVE_INFINITY,
            imeBottomDp = Float.NaN
        )
        assertEquals(0f, nanInputs.maxWidth.value, 0.01f)
        assertEquals(0f, nanInputs.maxHeight.value, 0.01f)
    }

    @Test
    fun testWelcomeAndWhatsNewDialogsUseSharedBoundedModalCardDialog() {
        val mainScreen = resolveUiFile("MainScreen.kt").readText()
        val whatsNew = resolveUiFile("WhatsNewDialog.kt").readText()

        val welcomeStart = mainScreen.indexOf("private fun WelcomeNoticeDialog(")
        assertTrue("WelcomeNoticeDialog must exist in MainScreen.kt", welcomeStart >= 0)
        val welcomeBody = mainScreen.substring(welcomeStart)

        assertTrue("WelcomeNoticeDialog must use ModalCardDialog", welcomeBody.contains("ModalCardDialog("))
        assertTrue("WelcomeNoticeDialog must allow back press dismissal", welcomeBody.contains("dismissOnBackPress = true"))
        assertFalse("WelcomeNoticeDialog must never lock out back press", welcomeBody.contains("dismissOnBackPress = false"))
        assertFalse("WelcomeNoticeDialog must not use fixed .height(50.dp) on CTA button", welcomeBody.contains(".height(50.dp)"))

        assertTrue("WhatsNewDialog must use ModalCardDialog", whatsNew.contains("ModalCardDialog("))
        assertFalse("WhatsNewDialog must not use fixed .height(48.dp) on CTA button", whatsNew.contains(".height(48.dp)"))

        val settingsSheet = resolveUiFile("SettingsSheet.kt").readText()
        val modelPickerStart = settingsSheet.indexOf("private fun DashboardModelPickerDialog(")
        assertTrue("DashboardModelPickerDialog must exist in SettingsSheet.kt", modelPickerStart >= 0)
        val modelPickerBody = settingsSheet.substring(modelPickerStart)
        assertTrue("DashboardModelPickerDialog must use ModalCardDialog", modelPickerBody.contains("ModalCardDialog("))
        assertTrue("DashboardModelPickerDialog must allow back press dismissal", modelPickerBody.contains("dismissOnBackPress = true"))
        assertFalse("DashboardModelPickerDialog must not use fixed .height(44.dp) on CTA button", modelPickerBody.contains(".height(44.dp)"))
    }

    private fun resolveUiFile(name: String): File {
        val candidates = listOf(
            File("src/main/java/com/zyfzsi/ninebotdash/ui/$name"),
            File("app/src/main/java/com/zyfzsi/ninebotdash/ui/$name")
        )
        return candidates.firstOrNull { it.exists() }
            ?: error("Could not locate UI file $name from ${File(".").absolutePath}")
    }
}
