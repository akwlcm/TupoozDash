// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.core.stream

import kotlin.math.min

/** Transport and codec mode used by each supported TFT dashboard hardware family. */
enum class NinebotTransportCodec {
    /** 5-inch TFT: Annex-B H.264 Baseline over RTP/UDP 5012 (1380B payload) + 20B RTCP APP heartbeat on 5013. */
    H264_UDP,
    /** 4.3-inch TFT: Frame-by-frame JPEG q80 over RTP/UDP 5012 (1400B payload, SSRC) + 16B "mpv" heartbeat on 5013. */
    JPEG_UDP,
    /** 7-inch TFT: Annex-B H.264 Baseline 3.1 RTP packets wrapped in KCP over UDP 5012 + 24B conv heartbeat on 5013. */
    H264_KCP,
    /** ZEEHO 6.2-inch TFT: Annex-B H.264 Baseline over PXC/MotoPlay reverse TCP (10930 announce -> 10922/10921/10920 pull). */
    H264_ZEEHO_TCP,
    /** 突破者 M12 Pro 1024×512: Annex-B H.264 over a custom framed TCP protocol on 192.168.10.1:4334. */
    H264_TUPOOZ_TCP
}

/**
 * Supported dashboard screen profiles (aligned 1:1 with iOS `NinebotDashboardModel.swift` and `xmz28/CarWithin`).
 * Defaults to [FIVE_INCH] (`848x480`) to keep zero overhead and full backward compatibility.
 */
enum class NinebotDashboardModel(
    val rawValue: String,
    val displayName: String,
    val shortBadge: String,
    val shortActionTitle: String,
    val width: Int,
    val height: Int,
    val codec: NinebotTransportCodec,
    val defaultIp: String,
    val maxFps: Int,
    val recommendedFps: Int,
    val specSummary: String
) {
    FIVE_INCH(
        rawValue = "5inch",
        displayName = "九号 5 寸",
        shortBadge = "5 寸",
        shortActionTitle = "九号 5 寸仪表",
        width = 848,
        height = 480,
        codec = NinebotTransportCodec.H264_UDP,
        defaultIp = "192.168.1.1",
        maxFps = 30,
        recommendedFps = 15,
        specSummary = "主力推荐 · 原生清晰度（默认）"
    ),
    FOUR_THREE_INCH(
        rawValue = "4.3inch",
        displayName = "九号 4.3 寸（实验）",
        shortBadge = "4.3 寸",
        shortActionTitle = "九号 4.3 寸仪表",
        width = 480,
        height = 272,
        codec = NinebotTransportCodec.JPEG_UDP,
        defaultIp = "192.168.169.1",
        maxFps = 10,
        recommendedFps = 10,
        specSummary = "实验支持 · 自适应缩放显示"
    ),
    SEVEN_INCH(
        rawValue = "7inch",
        displayName = "九号 7 寸（实验）",
        shortBadge = "7 寸",
        shortActionTitle = "九号 7 寸仪表",
        width = 1024,
        height = 600,
        codec = NinebotTransportCodec.H264_KCP,
        defaultIp = "192.168.1.1",
        maxFps = 25,
        recommendedFps = 20,
        specSummary = "实验支持 · 大屏自适应缩放显示"
    ),
    ZEEHO_SIX_TWO_INCH(
        rawValue = "zeeho6.2inch",
        displayName = "极核 6.2 寸（实验）",
        shortBadge = "极核 6.2\"",
        shortActionTitle = "极核 6.2 寸仪表",
        width = 1024,
        height = 480,
        codec = NinebotTransportCodec.H264_ZEEHO_TCP,
        defaultIp = "192.168.0.1",
        maxFps = 60,
        recommendedFps = 25,
        specSummary = "实验测试 · 极核 6.2 寸 (1024×480) · PXC/TCP 直连，支持 60 FPS"
    ),
    /**
     * 极核 AE3 5 寸：仪表上报 1600×770，PXC/TCP 反向直连（兼容 10921/10920 与 10711/10710 回连）。
     * 原生按 1600×770 渲染并编码输出，不做 6.2 寸的 48px 顶部裁切。
     */
    ZEEHO_AE3_FIVE_INCH(
        rawValue = "zeehoae3",
        displayName = "极核 AE3 5 寸（实验）",
        shortBadge = "极核 AE3",
        shortActionTitle = "极核 AE3 5 寸仪表",
        width = 1600,
        height = 770,
        codec = NinebotTransportCodec.H264_ZEEHO_TCP,
        defaultIp = "192.168.49.1",
        maxFps = 60,
        recommendedFps = 30,
        specSummary = "实验测试 · 极核 AE3 5 寸 (1600×770) · PXC/TCP 原生渲染，支持 60 FPS"
    ),
    /**
     * 突破者 M12 Pro 1024×512：突破者 App WiFi 投屏私有协议（TCP 192.168.10.1:4334）。
     * 连接车机热点（如 CARLINK-xxxxxx）后直接向车机推送 H.264。
     */
    TUPOOZ_M12_PRO(
        rawValue = "tupoozm12pro",
        displayName = "突破者 M12 Pro（实验）",
        shortBadge = "突破者 M12 Pro",
        shortActionTitle = "突破者 M12 Pro 车机",
        width = 1024,
        height = 512,
        codec = NinebotTransportCodec.H264_TUPOOZ_TCP,
        defaultIp = "192.168.10.1",
        maxFps = 30,
        recommendedFps = 20,
        specSummary = "实验支持 · 突破者 M12 Pro (1024×512) · TCP 4334 直连"
    );

    val brand: com.zyfzsi.ninebotdash.core.telemetry.DashboardBrand
        get() = when (this) {
            ZEEHO_SIX_TWO_INCH, ZEEHO_AE3_FIVE_INCH -> com.zyfzsi.ninebotdash.core.telemetry.DashboardBrand.ZEEHO
            TUPOOZ_M12_PRO -> com.zyfzsi.ninebotdash.core.telemetry.DashboardBrand.TUPOOZ
            FIVE_INCH, FOUR_THREE_INCH, SEVEN_INCH -> com.zyfzsi.ninebotdash.core.telemetry.DashboardBrand.NINEBOT
        }

    /**
     * Whether this dashboard hardware supports the whitelisted BLE `0x23:0x06 idx=0xF7` (`setDashNaviTheme`)
     * native projection overlay font color switch (verified on Ninebot 4.3-inch, 5-inch, and 7-inch TFT dashboards).
     */
    val supportsTFTNaviTheme: Boolean
        get() = when (this) {
            FOUR_THREE_INCH, FIVE_INCH, SEVEN_INCH -> true
            ZEEHO_SIX_TWO_INCH, ZEEHO_AE3_FIVE_INCH -> false
            TUPOOZ_M12_PRO -> false
        }

    val screenSize: com.zyfzsi.ninebotdash.core.telemetry.DashboardScreenSize
        get() = when (this) {
            FIVE_INCH -> com.zyfzsi.ninebotdash.core.telemetry.DashboardScreenSize.FIVE_INCH
            FOUR_THREE_INCH -> com.zyfzsi.ninebotdash.core.telemetry.DashboardScreenSize.FOUR_THREE_INCH
            SEVEN_INCH -> com.zyfzsi.ninebotdash.core.telemetry.DashboardScreenSize.SEVEN_INCH
            ZEEHO_SIX_TWO_INCH, ZEEHO_AE3_FIVE_INCH -> com.zyfzsi.ninebotdash.core.telemetry.DashboardScreenSize.SIX_TWO_INCH
            TUPOOZ_M12_PRO -> com.zyfzsi.ninebotdash.core.telemetry.DashboardScreenSize.SEVEN_INCH
        }

    /** Selectable FPS options exposed in Settings UI. ZEEHO models add 60 FPS on top of the standard 12-30 choices. */
    val availableFpsOptions: List<Int>
        get() = when (this) {
            ZEEHO_SIX_TWO_INCH, ZEEHO_AE3_FIVE_INCH -> listOf(12, 15, 20, 25, 30, 60)
            TUPOOZ_M12_PRO -> listOf(15, 20, 25, 30)
            FIVE_INCH, FOUR_THREE_INCH, SEVEN_INCH -> listOf(12, 15, 20, 25, 30)
        }

    /** Clean brand + size label without experimental suffixes, used in compact Settings rows and grouped pickers. */
    val compactTitle: String
        get() = when (this) {
            FIVE_INCH -> "九号 5 寸"
            FOUR_THREE_INCH -> "九号 4.3 寸"
            SEVEN_INCH -> "九号 7 寸"
            ZEEHO_SIX_TWO_INCH -> "极核 6.2 寸"
            ZEEHO_AE3_FIVE_INCH -> "极核 AE3 5 寸"
            TUPOOZ_M12_PRO -> "突破者 M12 Pro"
        }

    /** Canonical `W×H` pixel resolution label (e.g. `848×480`, `1600×770`). */
    val resolutionText: String
        get() = "${width}×${height}"

    /** Concise, scannable `<resolution> · <trait>` subtitle shown in Settings rows and grouped model pickers. */
    val pickerSubtitle: String
        get() = when (this) {
            FIVE_INCH -> "$resolutionText · 主力推荐（默认）"
            FOUR_THREE_INCH -> "$resolutionText · 紧凑小屏（实验）"
            SEVEN_INCH -> "$resolutionText · 宽幅大屏（实验）"
            ZEEHO_SIX_TWO_INCH -> "$resolutionText · 支持 60 FPS（实验）"
            ZEEHO_AE3_FIVE_INCH -> "$resolutionText · 原生高清 60 FPS（实验）"
            TUPOOZ_M12_PRO -> "$resolutionText · 突破者 WiFi 投屏（实验）"
        }

    fun recommendedBitrate(fps: Int): Int = when (this) {
        FIVE_INCH -> when {
            fps <= 13 -> 750_000
            fps <= 17 -> 900_000
            fps <= 22 -> 1_100_000
            fps <= 27 -> 1_300_000
            else -> 1_450_000
        }
        FOUR_THREE_INCH -> 0
        SEVEN_INCH -> when {
            fps <= 15 -> 1_350_000
            fps <= 20 -> 1_700_000
            else -> 2_100_000
        }
        ZEEHO_SIX_TWO_INCH, ZEEHO_AE3_FIVE_INCH -> when {
            fps <= 13 -> 1_500_000
            fps <= 17 -> 1_800_000
            fps <= 22 -> 2_200_000
            fps <= 27 -> 2_500_000
            fps <= 35 -> 3_000_000
            else -> 6_000_000
        }
        TUPOOZ_M12_PRO -> when {
            fps <= 16 -> 900_000
            fps <= 20 -> 1_200_000
            fps <= 25 -> 1_600_000
            else -> 2_000_000
        }
    }

    data class FitRect(val x: Float, val y: Float, val width: Float, val height: Float)

    /** Brand-grouped model list in canonical [com.zyfzsi.ninebotdash.core.telemetry.DashboardBrand] order. */
    data class BrandModelGroup(
        val brand: com.zyfzsi.ninebotdash.core.telemetry.DashboardBrand,
        val models: List<NinebotDashboardModel>
    )

    companion object {
        val groupedByBrand: List<BrandModelGroup>
            get() = com.zyfzsi.ninebotdash.core.telemetry.DashboardBrand.entries.mapNotNull { brand ->
                val models = entries.filter { it.brand == brand }
                if (models.isEmpty()) null else BrandModelGroup(brand, models)
            }

        fun fromRaw(raw: String?): NinebotDashboardModel =
            entries.firstOrNull { it.rawValue.equals(raw, ignoreCase = true) } ?: FIVE_INCH

        fun isKnownDefaultIp(ip: String): Boolean {
            val trimmed = ip.trim()
            return trimmed.isEmpty() || trimmed == "192.168.49.1" || entries.any { it.defaultIp == trimmed }
        }

        fun aspectFitRect(
            sourceWidth: Int,
            sourceHeight: Int,
            targetWidth: Int,
            targetHeight: Int
        ): FitRect {
            if (sourceWidth <= 0 || sourceHeight <= 0 || targetWidth <= 0 || targetHeight <= 0) {
                return FitRect(0f, 0f, targetWidth.coerceAtLeast(0).toFloat(), targetHeight.coerceAtLeast(0).toFloat())
            }
            val sw = sourceWidth.toFloat()
            val sh = sourceHeight.toFloat()
            val tw = targetWidth.toFloat()
            val th = targetHeight.toFloat()
            val scale = min(tw / sw, th / sh)
            val dw = sw * scale
            val dh = sh * scale
            return FitRect((tw - dw) * 0.5f, (th - dh) * 0.5f, dw, dh)
        }
    }
}
