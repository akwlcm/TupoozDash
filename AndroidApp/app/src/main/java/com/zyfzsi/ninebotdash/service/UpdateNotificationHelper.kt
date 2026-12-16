// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.service

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import com.zyfzsi.ninebotdash.core.update.AppReleaseInfo
import com.zyfzsi.ninebotdash.core.update.AppUpdateChecker

/**
 * Posts a lightweight, clickable system notification when a newer GitHub release is detected.
 * Tapping opens the pinned GitHub Releases page directly in the system browser (no auto-download).
 */
object UpdateNotificationHelper {
    private const val CHANNEL_ID = "ninebotdash_updates"
    private const val NOTIFICATION_ID = 5014

    @Volatile
    private var lastNotifiedTag: String? = null

    fun showUpdateNotification(
        context: Context,
        currentVersion: String,
        release: AppReleaseInfo,
        force: Boolean = false
    ): Boolean {
        synchronized(this) {
            if (!force && lastNotifiedTag == release.tagName) {
                return false
            }
            lastNotifiedTag = release.tagName
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) {
                return false
            }
        }

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return false
        ensureChannel(nm)

        val safeUrl = AppUpdateChecker.sanitizedReleaseUrl(release.releaseUrl)
        val openIntent = Intent(Intent.ACTION_VIEW, Uri.parse(safeUrl)).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        val openPending = PendingIntent.getActivity(
            context,
            NOTIFICATION_ID,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val shortText = "当前 v$currentVersion，点击前往 GitHub 页面下载更新（不自动下载）"
        val expandedText = "当前版本 v$currentVersion，GitHub 已发布 ${release.tagName}。点击前往 GitHub Releases 页面手动下载安装包。"

        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle("发现新版本 NinebotDash ${release.tagName}")
            .setContentText(shortText)
            .setStyle(NotificationCompat.BigTextStyle().bigText(expandedText))
            .setAutoCancel(true)
            .setOnlyAlertOnce(!force)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setContentIntent(openPending)
            .build()

        return runCatching {
            nm.notify(NOTIFICATION_ID, notification)
            true
        }.getOrDefault(false)
    }

    private fun ensureChannel(nm: NotificationManager) {
        if (nm.getNotificationChannel(CHANNEL_ID) == null) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "版本更新提醒",
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "检测到 NinebotDash 发布新版本时提醒前往 GitHub 下载页面"
            }
            nm.createNotificationChannel(channel)
        }
    }
}
