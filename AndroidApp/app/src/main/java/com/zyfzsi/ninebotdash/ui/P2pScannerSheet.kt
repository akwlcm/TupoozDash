// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

package com.zyfzsi.ninebotdash.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.zyfzsi.ninebotdash.stream.P2pPeerItem
import com.zyfzsi.ninebotdash.stream.P2pState

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun P2pScannerSheet(
    p2pState: P2pState,
    onDismiss: () -> Unit,
    onStartScan: () -> Unit,
    onToggleShowAll: (Boolean) -> Unit,
    onSelectPeer: (P2pPeerItem) -> Unit,
    title: String = "扫描附近九号仪表",
    hint: String = "请在九号仪表上打开投屏等待界面，然后点选下方扫描到的仪表进行直连。",
    matchedLabel: String = "九号",
    emptyHint: String = "正在搜索附近九号仪表…"
) {
    LaunchedEffect(Unit) { onStartScan() }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        containerColor = DashColors.CardSurface
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                Text(title, color = Color.White, fontWeight = FontWeight.Bold, fontSize = 16.sp, modifier = Modifier.weight(1f))
                Button(
                    onClick = onStartScan,
                    colors = ButtonDefaults.buttonColors(containerColor = DashColors.Cyan, contentColor = Color.Black)
                ) {
                    Text("重新扫描", fontWeight = FontWeight.Bold, fontSize = 12.sp)
                }
            }

            Text(
                hint,
                color = DashColors.TextSecondary,
                fontSize = 12.sp
            )

            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
                Text("显示全部附近直连设备（含未识别名称）", color = Color.White, fontSize = 13.sp, modifier = Modifier.weight(1f))
                Switch(checked = p2pState.showAllDevices, onCheckedChange = onToggleShowAll)
            }

            val peers = p2pState.visiblePeers
            if (peers.isEmpty()) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(vertical = 24.dp),
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    if (p2pState.isDiscovering) {
                        CircularProgressIndicator(color = DashColors.Cyan, modifier = Modifier.size(20.dp), strokeWidth = 2.dp)
                        Spacer(Modifier.size(10.dp))
                    }
                    Text(
                        if (p2pState.allPeers.isNotEmpty() && !p2pState.showAllDevices) {
                            "发现 ${p2pState.allPeers.size} 个设备但名称未识别，可打开上方开关查看全部"
                        } else {
                            emptyHint
                        },
                        color = DashColors.TextSecondary,
                        fontSize = 12.5.sp
                    )
                }
            } else {
                LazyColumn(
                    modifier = Modifier.fillMaxWidth().height(260.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    items(peers, key = { it.deviceAddress }) { peer ->
                        Surface(
                            modifier = Modifier.fillMaxWidth().clickable { onSelectPeer(peer) },
                            color = Color(0x0DFFFFFF),
                            border = BorderStroke(1.dp, if (peer.looksLikeNinebot) DashColors.Cyan.copy(alpha = 0.5f) else DashColors.CardBorder),
                            shape = RoundedCornerShape(12.dp)
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth().padding(12.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Column(modifier = Modifier.weight(1f)) {
                                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                                        Text(peer.deviceName, color = Color.White, fontWeight = FontWeight.Bold, fontSize = 14.sp)
                                        if (peer.matchedVehicleBleMac) {
                                            Surface(color = DashColors.Green.copy(alpha = 0.22f), shape = RoundedCornerShape(99.dp)) {
                                                Text("本车", color = DashColors.Green, fontSize = 10.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(horizontal = 6.dp, vertical = 1.dp))
                                            }
                                        } else if (peer.looksLikeNinebot) {
                                            Surface(color = DashColors.CyanMuted, shape = RoundedCornerShape(99.dp)) {
                                                Text(matchedLabel, color = DashColors.Cyan, fontSize = 10.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(horizontal = 6.dp, vertical = 1.dp))
                                            }
                                        }
                                    }
                                }
                                Text(peer.statusLabel, color = DashColors.Cyan, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                            }
                        }
                    }
                }
            }
            Spacer(Modifier.height(16.dp))
        }
    }
}
