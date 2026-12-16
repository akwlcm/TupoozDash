// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.BatteryChargingFull
import androidx.compose.material.icons.filled.Bluetooth
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.Build
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Cloud
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Navigation
import androidx.compose.material.icons.filled.Palette
import androidx.compose.material.icons.filled.WbSunny
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.zyfzsi.ninebotdash.core.telemetry.DashboardTheme
import com.zyfzsi.ninebotdash.core.whatsnew.WhatsNewAuthorWork
import com.zyfzsi.ninebotdash.core.whatsnew.WhatsNewFeatureIcon
import com.zyfzsi.ninebotdash.core.whatsnew.WhatsNewRelease
import com.zyfzsi.ninebotdash.core.whatsnew.WhatsNewWorkItem

@Composable
internal fun WhatsNewDialog(
    release: WhatsNewRelease,
    selectedTheme: DashboardTheme,
    onSelectTheme: (DashboardTheme) -> Unit,
    onOpenUrl: (String) -> Unit,
    onDismiss: () -> Unit
) {
    ModalCardDialog(
        onDismissRequest = onDismiss,
        dismissOnBackPress = true,
        dismissOnClickOutside = true,
        footer = {
            Button(
                onClick = onDismiss,
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 48.dp),
                shape = RoundedCornerShape(14.dp),
                contentPadding = PaddingValues(horizontal = 16.dp, vertical = 12.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = DashColors.Cyan,
                    contentColor = DashColors.OnCyan
                )
            ) {
                Text(
                    "我知道了",
                    fontWeight = FontWeight.Bold,
                    fontSize = 15.sp,
                    textAlign = TextAlign.Center
                )
            }
        }
    ) {
        WhatsNewHeader(release = release, onDismiss = onDismiss)

        if (release.authorWorks.isNotEmpty()) {
            WhatsNewCommunityThanksCard(
                authorWorks = release.authorWorks,
                selectedTheme = selectedTheme,
                onSelectTheme = onSelectTheme,
                onOpenUrl = onOpenUrl
            )
        }

        if (release.features.isNotEmpty()) {
            WhatsNewFeaturesSection(release = release)
        }

        WhatsNewBugfixStrip(summary = release.bugfixSummary)
    }
}

@Composable
private fun WhatsNewHeader(
    release: WhatsNewRelease,
    onDismiss: () -> Unit
) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.Top,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        IconTile(Icons.Default.AutoAwesome, DashColors.Cyan, size = 40.dp)

        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Text(
                    text = release.title,
                    color = DashColors.TextPrimary,
                    fontWeight = FontWeight.Bold,
                    fontSize = 17.5.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false)
                )
                Surface(
                    color = DashColors.CyanMuted,
                    shape = DashShapes.Pill
                ) {
                    Text(
                        text = release.versionBadge,
                        color = DashColors.Cyan,
                        fontWeight = FontWeight.Bold,
                        fontSize = 11.5.sp,
                        maxLines = 1,
                        softWrap = false,
                        modifier = Modifier.padding(horizontal = 8.dp, vertical = 2.5.dp)
                    )
                }
            }
            Text(
                text = release.subtitle,
                color = DashColors.TextSecondary,
                fontSize = 12.5.sp,
                lineHeight = 17.sp
            )
        }

        Box(
            modifier = Modifier
                .size(32.dp)
                .clip(CircleShape)
                .background(DashColors.CardSurfaceHigh)
                .clickable(role = Role.Button, onClick = onDismiss),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                imageVector = Icons.Default.Close,
                contentDescription = "关闭",
                tint = DashColors.TextSecondary,
                modifier = Modifier.size(16.dp)
            )
        }
    }
}

@Composable
private fun WhatsNewCommunityThanksCard(
    authorWorks: List<WhatsNewAuthorWork>,
    selectedTheme: DashboardTheme,
    onSelectTheme: (DashboardTheme) -> Unit,
    onOpenUrl: (String) -> Unit
) {
    Surface(
        color = DashColors.Purple.copy(alpha = 0.10f),
        shape = DashShapes.Inner,
        border = BorderStroke(1.dp, DashColors.Purple.copy(alpha = 0.34f))
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Icon(
                    imageVector = Icons.Default.Favorite,
                    contentDescription = null,
                    tint = DashColors.Purple,
                    modifier = Modifier.size(15.dp)
                )
                Text(
                    text = "特别感谢 · 社区作者",
                    color = DashColors.Purple,
                    fontWeight = FontWeight.Bold,
                    fontSize = 13.5.sp
                )
            }

            authorWorks.forEach { item ->
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Text(
                            text = item.author,
                            color = DashColors.TextPrimary,
                            fontWeight = FontWeight.Bold,
                            fontSize = 14.5.sp,
                            modifier = Modifier.weight(1f, fill = false)
                        )
                        val safeUrl = item.sanitizedAuthorUrl
                        if (safeUrl != null) {
                            Surface(
                                color = DashColors.Purple.copy(alpha = 0.16f),
                                shape = DashShapes.Pill,
                                modifier = Modifier
                                    .clip(DashShapes.Pill)
                                    .clickable { onOpenUrl(safeUrl) }
                            ) {
                                Row(
                                    modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(3.dp)
                                ) {
                                    Text(
                                        text = "GitHub",
                                        color = DashColors.Purple,
                                        fontWeight = FontWeight.SemiBold,
                                        fontSize = 11.sp,
                                        maxLines = 1,
                                        softWrap = false
                                    )
                                    Icon(
                                        imageVector = Icons.AutoMirrored.Filled.OpenInNew,
                                        contentDescription = null,
                                        tint = DashColors.Purple,
                                        modifier = Modifier.size(11.dp)
                                    )
                                }
                            }
                        }
                    }

                    Text(
                        text = item.thanks,
                        color = DashColors.TextPrimary.copy(alpha = 0.92f),
                        fontSize = 13.sp,
                        lineHeight = 19.sp
                    )

                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        item.works.forEach { work ->
                            WhatsNewWorkRow(
                                work = work,
                                selectedTheme = selectedTheme,
                                onSelectTheme = onSelectTheme
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun WhatsNewWorkRow(
    work: WhatsNewWorkItem,
    selectedTheme: DashboardTheme,
    onSelectTheme: (DashboardTheme) -> Unit
) {
    val haptic = LocalHapticFeedback.current
    val linkedTheme = work.theme

    Surface(
        color = DashColors.CardSurface,
        shape = DashShapes.Small,
        border = BorderStroke(1.dp, DashColors.CardBorder)
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 11.dp, vertical = 9.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Box(
                modifier = Modifier
                    .size(6.dp)
                    .clip(CircleShape)
                    .background(DashColors.Purple)
            )
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                Text(
                    text = work.title,
                    color = DashColors.TextPrimary,
                    fontWeight = FontWeight.SemiBold,
                    fontSize = 14.sp
                )
                Text(
                    text = work.summary,
                    color = DashColors.TextSecondary,
                    fontSize = 12.sp,
                    lineHeight = 16.5.sp
                )
            }
            if (linkedTheme != null) {
                if (linkedTheme == selectedTheme) {
                    Surface(
                        color = DashColors.Green.copy(alpha = 0.16f),
                        shape = DashShapes.Pill
                    ) {
                        Text(
                            text = "使用中",
                            color = DashColors.Green,
                            fontWeight = FontWeight.SemiBold,
                            fontSize = 11.5.sp,
                            maxLines = 1,
                            softWrap = false,
                            modifier = Modifier.padding(horizontal = 9.dp, vertical = 4.dp)
                        )
                    }
                } else {
                    Surface(
                        color = DashColors.CyanMuted,
                        shape = DashShapes.Pill,
                        modifier = Modifier
                            .clip(DashShapes.Pill)
                            .clickable {
                                haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                onSelectTheme(linkedTheme)
                            }
                    ) {
                        Text(
                            text = "用这套",
                            color = DashColors.Cyan,
                            fontWeight = FontWeight.SemiBold,
                            fontSize = 12.sp,
                            maxLines = 1,
                            softWrap = false,
                            modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp)
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun WhatsNewFeaturesSection(release: WhatsNewRelease) {
    Column(verticalArrangement = Arrangement.spacedBy(11.dp)) {
        Text(
            text = "新功能",
            color = DashColors.TextPrimary,
            fontWeight = FontWeight.SemiBold,
            fontSize = 14.sp
        )

        Column(verticalArrangement = Arrangement.spacedBy(11.dp)) {
            release.features.forEach { feature ->
                val (icon, tint) = featureIconStyle(feature.icon)
                Row(
                    horizontalArrangement = Arrangement.spacedBy(11.dp),
                    verticalAlignment = Alignment.Top
                ) {
                    IconTile(icon = icon, tint = tint, size = 30.dp)
                    Column(
                        modifier = Modifier.weight(1f),
                        verticalArrangement = Arrangement.spacedBy(2.dp)
                    ) {
                        Text(
                            text = feature.title,
                            color = DashColors.TextPrimary,
                            fontWeight = FontWeight.SemiBold,
                            fontSize = 14.sp
                        )
                        Text(
                            text = feature.summary,
                            color = DashColors.TextSecondary,
                            fontSize = 12.5.sp,
                            lineHeight = 17.5.sp
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun WhatsNewBugfixStrip(summary: String) {
    Surface(
        color = DashColors.CardSurfaceHigh,
        shape = DashShapes.Small
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Icon(
                imageVector = Icons.Default.Build,
                contentDescription = null,
                tint = DashColors.TextTertiary,
                modifier = Modifier.size(14.dp)
            )
            Text(
                text = summary,
                color = DashColors.TextSecondary,
                fontSize = 12.5.sp,
                lineHeight = 17.sp
            )
        }
    }
}

private fun featureIconStyle(icon: WhatsNewFeatureIcon): Pair<ImageVector, Color> = when (icon) {
    WhatsNewFeatureIcon.BOLT -> Icons.Default.Bolt to DashColors.Purple
    WhatsNewFeatureIcon.PALETTE -> Icons.Default.Palette to DashColors.Cyan
    WhatsNewFeatureIcon.BATTERY -> Icons.Default.BatteryChargingFull to DashColors.Green
    WhatsNewFeatureIcon.SUN -> Icons.Default.WbSunny to DashColors.Amber
    WhatsNewFeatureIcon.NAVIGATION -> Icons.Default.Navigation to DashColors.Blue
    WhatsNewFeatureIcon.BLUETOOTH -> Icons.Default.Bluetooth to DashColors.Blue
    WhatsNewFeatureIcon.CLOUD -> Icons.Default.Cloud to DashColors.Cyan
    WhatsNewFeatureIcon.SPARKLES -> Icons.Default.AutoAwesome to DashColors.Purple
}
