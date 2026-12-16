// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.ui

import androidx.compose.animation.animateColorAsState
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/* -------------------------------------------------------------------------- */
/*  Shared, platform-consistent building blocks (mirrors the iOS SwiftUI kit)  */
/* -------------------------------------------------------------------------- */

object DashShapes {
    val Card = RoundedCornerShape(20.dp)
    val Inner = RoundedCornerShape(14.dp)
    val Small = RoundedCornerShape(10.dp)
    val Pill = RoundedCornerShape(percent = 50)
}

/** Generic padded card. Kept for the secondary sheets (BLE / Battery / Controller / Navigation). */
@Composable
internal fun DashCard(content: @Composable () -> Unit) {
    Surface(
        color = DashColors.CardSurface,
        shape = DashShapes.Card,
        border = BorderStroke(1.dp, DashColors.CardBorder)
    ) {
        Column(modifier = Modifier.fillMaxWidth().padding(16.dp)) {
            content()
        }
    }
}

/** Unpadded card that hosts a vertical list of [ListRow]s separated by [RowDivider]. */
@Composable
internal fun GroupCard(
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit
) {
    Surface(
        modifier = modifier.fillMaxWidth(),
        color = DashColors.CardSurface,
        shape = DashShapes.Card,
        border = BorderStroke(1.dp, DashColors.CardBorder)
    ) {
        Column(modifier = Modifier.fillMaxWidth(), content = content)
    }
}

/** Small uppercase-style caption shown above a card group, like iOS grouped lists. */
@Composable
internal fun SectionHeader(
    title: String,
    modifier: Modifier = Modifier,
    trailing: (@Composable RowScope.() -> Unit)? = null
) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .padding(start = 4.dp, end = 4.dp, top = 10.dp, bottom = 2.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            title,
            color = DashColors.TextSecondary,
            fontSize = 13.sp,
            fontWeight = FontWeight.SemiBold,
            letterSpacing = 0.5.sp,
            modifier = Modifier.weight(1f)
        )
        trailing?.invoke(this)
    }
}

/** Hairline divider inset to align with row titles (after the icon tile). */
@Composable
internal fun RowDivider(startInset: Dp = 64.dp) {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(start = startInset)
            .height(1.dp)
            .background(DashColors.Separator)
    )
}

/** Rounded colored square holding a glyph, as used by system settings apps. */
@Composable
internal fun IconTile(icon: ImageVector, tint: Color, size: Dp = 34.dp) {
    Box(
        modifier = Modifier
            .size(size)
            .clip(RoundedCornerShape(size * 0.3f))
            .background(tint.copy(alpha = 0.16f)),
        contentAlignment = Alignment.Center
    ) {
        Icon(icon, contentDescription = null, tint = tint, modifier = Modifier.size(size * 0.56f))
    }
}

@Composable
internal fun StatusDot(color: Color, size: Dp = 8.dp) {
    val animated by animateColorAsState(color, label = "statusDot")
    Box(
        modifier = Modifier
            .size(size + 6.dp)
            .clip(CircleShape)
            .background(animated.copy(alpha = 0.18f)),
        contentAlignment = Alignment.Center
    ) {
        Box(Modifier.size(size).clip(CircleShape).background(animated))
    }
}

/** Compact capsule label for states / metadata. */
@Composable
internal fun Pill(
    text: String,
    color: Color,
    modifier: Modifier = Modifier,
    filled: Boolean = false,
    monospace: Boolean = false
) {
    Surface(
        modifier = modifier,
        color = if (filled) color else color.copy(alpha = 0.16f),
        shape = DashShapes.Pill
    ) {
        Text(
            text,
            color = if (filled) DashColors.OnCyan else color,
            fontSize = 11.sp,
            fontWeight = FontWeight.SemiBold,
            fontFamily = if (monospace) FontFamily.Monospace else null,
            maxLines = 1,
            modifier = Modifier.padding(horizontal = 8.dp, vertical = 3.dp)
        )
    }
}

/** Small capsule action used at the trailing edge of a list row. */
@Composable
internal fun PillButton(
    text: String,
    onClick: () -> Unit,
    color: Color = DashColors.Cyan,
    filled: Boolean = true,
    enabled: Boolean = true
) {
    if (filled) {
        Button(
            onClick = onClick,
            enabled = enabled,
            shape = DashShapes.Pill,
            contentPadding = PaddingValues(horizontal = 14.dp, vertical = 0.dp),
            modifier = Modifier.height(32.dp).defaultMinSize(minWidth = 64.dp),
            colors = ButtonDefaults.buttonColors(
                containerColor = color,
                contentColor = if (color == DashColors.Red) Color.White else DashColors.OnCyan
            )
        ) {
            Text(text, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
        }
    } else {
        OutlinedButton(
            onClick = onClick,
            enabled = enabled,
            shape = DashShapes.Pill,
            contentPadding = PaddingValues(horizontal = 14.dp, vertical = 0.dp),
            modifier = Modifier.height(32.dp).defaultMinSize(minWidth = 64.dp),
            border = BorderStroke(1.dp, color.copy(alpha = 0.55f))
        ) {
            Text(text, color = color, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
        }
    }
}

/**
 * Standard list row: icon tile, title, optional status subtitle, trailing slot.
 * Whole row is tappable when [onClick] is set; a chevron is shown if no trailing content.
 */
@Composable
internal fun ListRow(
    title: String,
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
    iconTint: Color = DashColors.Cyan,
    subtitle: String? = null,
    subtitleColor: Color = DashColors.TextSecondary,
    subtitleMaxLines: Int = 2,
    titleBadge: (@Composable () -> Unit)? = null,
    onClick: (() -> Unit)? = null,
    showChevron: Boolean = onClick != null,
    trailing: (@Composable RowScope.() -> Unit)? = null
) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
            .heightIn(min = 60.dp)
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        if (icon != null) IconTile(icon = icon, tint = iconTint)
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(
                    title,
                    color = DashColors.TextPrimary,
                    fontSize = 15.sp,
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false)
                )
                titleBadge?.invoke()
            }
            if (!subtitle.isNullOrBlank()) {
                Text(
                    subtitle,
                    color = subtitleColor,
                    fontSize = 12.5.sp,
                    lineHeight = 17.sp,
                    maxLines = subtitleMaxLines,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
        if (trailing != null) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                content = trailing
            )
        }
        if (showChevron && trailing == null) {
            Icon(
                Icons.AutoMirrored.Filled.KeyboardArrowRight,
                contentDescription = null,
                tint = DashColors.TextTertiary,
                modifier = Modifier.size(22.dp)
            )
        }
    }
}

/** List row with a trailing switch; the whole row toggles. */
@Composable
internal fun SwitchRow(
    title: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    icon: ImageVector? = null,
    iconTint: Color = DashColors.Cyan,
    subtitle: String? = null,
    accent: Color = DashColors.Cyan,
    enabled: Boolean = true
) {
    ListRow(
        title = title,
        icon = icon,
        iconTint = iconTint,
        subtitle = subtitle,
        subtitleMaxLines = 3,
        onClick = if (enabled) ({ onCheckedChange(!checked) }) else null,
        showChevron = false
    ) {
        Switch(
            checked = checked,
            onCheckedChange = onCheckedChange,
            enabled = enabled,
            colors = SwitchDefaults.colors(
                checkedThumbColor = Color.White,
                checkedTrackColor = accent,
                checkedBorderColor = accent,
                uncheckedThumbColor = DashColors.TextSecondary,
                uncheckedTrackColor = DashColors.CardSurfaceHigh,
                uncheckedBorderColor = Color(0x33FFFFFF)
            )
        )
    }
}

/** Big-number tile for live telemetry. */
@Composable
internal fun MetricTile(
    label: String,
    value: String,
    modifier: Modifier = Modifier,
    unit: String? = null,
    accent: Color = DashColors.TextPrimary
) {
    Surface(
        modifier = modifier,
        color = DashColors.CardSurface,
        shape = DashShapes.Inner,
        border = BorderStroke(1.dp, DashColors.CardBorder)
    ) {
        Column(
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
            verticalArrangement = Arrangement.spacedBy(2.dp)
        ) {
            Text(label, color = DashColors.TextSecondary, fontSize = 11.5.sp, maxLines = 1)
            Row(verticalAlignment = Alignment.Bottom) {
                Text(
                    value,
                    color = accent,
                    fontSize = 20.sp,
                    fontWeight = FontWeight.Bold,
                    maxLines = 1,
                    overflow = TextOverflow.Clip
                )
                if (!unit.isNullOrBlank()) {
                    Spacer(Modifier.width(3.dp))
                    Text(
                        unit,
                        color = DashColors.TextSecondary,
                        fontSize = 11.sp,
                        maxLines = 1,
                        modifier = Modifier.padding(bottom = 3.dp)
                    )
                }
            }
        }
    }
}

/** Inline alert with an optional full-width action. */
@Composable
internal fun AlertCard(
    icon: ImageVector,
    color: Color,
    title: String,
    message: String,
    actionLabel: String? = null,
    actionIcon: ImageVector? = null,
    onAction: (() -> Unit)? = null,
    actionContentColor: Color = Color.Black
) {
    Surface(
        color = color.copy(alpha = 0.12f),
        shape = DashShapes.Card,
        border = BorderStroke(1.dp, color.copy(alpha = 0.40f))
    ) {
        Column(
            modifier = Modifier.fillMaxWidth().padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.Top) {
                Icon(icon, null, tint = color, modifier = Modifier.size(20.dp).padding(top = 1.dp))
                Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Text(title, color = color, fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                    Text(message, color = DashColors.TextPrimary.copy(alpha = 0.86f), fontSize = 12.5.sp, lineHeight = 18.sp)
                }
            }
            if (actionLabel != null && onAction != null) {
                Button(
                    onClick = onAction,
                    modifier = Modifier.fillMaxWidth().height(42.dp),
                    shape = DashShapes.Small,
                    colors = ButtonDefaults.buttonColors(containerColor = color, contentColor = actionContentColor)
                ) {
                    if (actionIcon != null) {
                        Icon(actionIcon, null, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(6.dp))
                    }
                    Text(actionLabel, fontWeight = FontWeight.SemiBold, fontSize = 14.sp)
                }
            }
        }
    }
}

/**
 * iOS-style segmented control. Used for small enumerations (size, FPS, scale…).
 */
@Composable
internal fun <T> ChipRow(
    options: List<Pair<T, String>>,
    selected: T,
    onSelect: (T) -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(DashShapes.Small)
            .background(DashColors.BgObsidian)
            .border(1.dp, DashColors.CardBorder, DashShapes.Small)
            .padding(3.dp),
        horizontalArrangement = Arrangement.spacedBy(3.dp)
    ) {
        options.forEach { (value, label) ->
            val isSel = value == selected
            val bg by animateColorAsState(if (isSel) DashColors.CardSurfaceHigh else Color.Transparent, label = "seg")
            Box(
                modifier = Modifier
                    .weight(1f)
                    .clip(RoundedCornerShape(8.dp))
                    .background(bg)
                    .then(
                        if (isSel) Modifier.border(1.dp, DashColors.Cyan.copy(alpha = 0.45f), RoundedCornerShape(8.dp))
                        else Modifier
                    )
                    .clickable { onSelect(value) }
                    .padding(vertical = 8.dp, horizontal = 4.dp),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    label,
                    color = if (isSel) DashColors.Cyan else DashColors.TextSecondary,
                    fontWeight = if (isSel) FontWeight.SemiBold else FontWeight.Medium,
                    fontSize = 12.5.sp,
                    maxLines = 1
                )
            }
        }
    }
}
