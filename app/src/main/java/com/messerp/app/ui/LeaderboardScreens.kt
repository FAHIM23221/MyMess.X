package com.messerp.app.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.messerp.app.data.Dates
import com.messerp.app.data.Money
import com.messerp.app.data.Role

private fun medal(rank: Int) = when (rank) { 1 -> "🥇"; 2 -> "🥈"; 3 -> "🥉"; else -> "" }

@Composable
fun LeaderboardScreen(vm: AppViewModel) {
    val p = vm.uiProfile ?: return
    LaunchedEffect(Unit) { vm.loadLeaderboard() }
    val lb = vm.leaderboardData

    AppScaffold(vm, 0, "লিডারবোর্ড", "মাসিক পারফরম্যান্স") {
        MessageText(vm)
        if (lb == null) {
            Text("লোড হচ্ছে...")
        } else if (!lb.enabled && p.role == Role.MEMBER) {
            AppCard { Text("লিডারবোর্ড এখন বন্ধ আছে।", color = MaterialTheme.colorScheme.onSurfaceVariant) }
        } else {
            if (!lb.enabled) {
                AppCard {
                    Text("এটি শুধু আপনার (অ্যাডমিনের) জন্য পূর্বরূপ। সদস্যরা এখনো এটি দেখতে পাচ্ছেন না।", fontSize = 12.sp, color = MaterialTheme.colorScheme.error)
                }
            }
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                OutlinedButton(onClick = { vm.shiftLeaderboardMonth(-1) }, enabled = !vm.busy) { Text("‹") }
                Text(Dates.bnMonth(lb.monthStart), fontWeight = FontWeight.Bold)
                OutlinedButton(onClick = { vm.shiftLeaderboardMonth(1) }, enabled = !vm.busy) { Text("›") }
            }
            if (lb.rows.isEmpty()) Text("এ মাসে কোনো সক্রিয় সদস্য নেই।", color = MaterialTheme.colorScheme.onSurfaceVariant)
            lb.rows.forEachIndexed { idx, r ->
                val rank = idx + 1
                val mine = r.id == p.id
                AppCard {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text(medal(rank) + " " + Money.bn(rank.toString()), fontWeight = FontWeight.Bold)
                        Text(
                            r.name + (if (mine) " (আপনি)" else ""),
                            fontWeight = if (mine) FontWeight.Bold else FontWeight.SemiBold,
                            modifier = Modifier.weight(1f)
                        )
                        Text(Money.bn(r.score.toString()) + " পয়েন্ট", fontWeight = FontWeight.Bold)
                    }
                    Text(
                        "দায়িত্ব পালন " + Money.bn(r.dutyPercent.toString()) + "% · সময়মতো পরিশোধ " + Money.bn(r.paymentPercent.toString()) + "%",
                        fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }
            AppCard {
                Text("পয়েন্ট কীভাবে হিসাব হয়", fontWeight = FontWeight.Bold)
                Text(
                    "• দায়িত্ব পালন (৬০%): এ মাসে দেওয়া ডিউটি কতটা সম্পন্ন হয়েছে। বাজার ও টয়লেট পরিষ্কারের ডিউটি দ্বিগুণ গুরুত্ব পায়।\n" +
                        "• সময়মতো পরিশোধ (৪০%): এ মাসের চার্জ (ভাড়া, মিল, বিল সবকিছু) এ মাসেই কতটা পরিশোধ হয়েছে।\n" +
                        "• কোনো টাকার অঙ্ক এখানে দেখানো হয় না, শুধু শতাংশ ও পয়েন্ট।\n" +
                        "• এ মাসে কোনো ডিউটি না পেলে দায়িত্বে পূর্ণ ১০০% ধরা হয় (ন্যায্যতার জন্য)।",
                    fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        }
    }
}
