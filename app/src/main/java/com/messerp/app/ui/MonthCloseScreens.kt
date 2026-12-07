package com.messerp.app.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.messerp.app.data.Dates
import com.messerp.app.data.MonthRow
import com.messerp.app.data.ReceiptPdf
import com.messerp.app.data.Role

@Composable
fun ClosedBanner(vm: AppViewModel, month: String) {
    if (month.isNotEmpty() && vm.isMonthClosed(month)) {
        AppCard {
            Text("🔒 এই মাসের হিসাব বন্ধ (তালাবদ্ধ)", fontWeight = FontWeight.Bold)
            Text("এই মাসে আর কোনো চার্জ, পেমেন্ট, খরচ বা চালের এন্ট্রি যোগ বা বাতিল করা যায় না। হিসাব এখন পাকা।", fontSize = 12.sp)
        }
    }
}

private fun blockerText(b: String?) = when (b) {
    "earlier_month_open" -> "আগের মাস আগে বন্ধ করুন"
    "meal_charges_not_posted" -> "মিল চার্জ এখনো বসানো হয়নি — বন্ধ করলেই নিজে বসে যাবে।"
    "month_not_ended" -> "মাস শেষ হয়নি"
    else -> ""
}

@Composable
fun MonthCloseScreen(vm: AppViewModel) {
    val p = vm.uiProfile ?: return
    if (p.role != Role.MAIN_ADMIN && p.role != Role.DEVELOPER) return
    var closeFor by remember { mutableStateOf<MonthRow?>(null) }
    var closeNote by rememberSaveable { mutableStateOf("") }
    var reopenFor by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(Unit) { vm.loadMonthClose() }
    val latestClosed = vm.monthRows.firstOrNull { it.state == "CLOSED" }?.month

    AppScaffold(vm, 0, "মাস ক্লোজ", "মূল অ্যাডমিন") {
        MessageText(vm)
        AppCard {
            Text("মাস বন্ধ করলে কী হয়", fontWeight = FontWeight.Bold)
            Text(
                "• ওই মাসে কেউ (অ্যাডমিনও) কোনো চার্জ, পেমেন্ট, খরচ, গেস্ট মিল বা চালের এন্ট্রি যোগ বা বাতিল করতে পারেন না।\n" +
                    "• মাস শেষ হলে আর আগের সব মাস বন্ধ থাকলে বন্ধ করা যায়; মিল চার্জ বসানো না থাকলে বন্ধের সময় নিজে বসে যায়।\n" +
                    "• সিট ভাড়া বসাতে হলে বন্ধের আগে 'সবার সিট ভাড়া বসান' চাপুন — উপস্থিত দিন অনুযায়ী সবার ভাড়া একবারে বসবে।\n" +
                    "• ভুল ধরা পড়লে শুধু আপনি কারণ দিয়ে সর্বশেষ বন্ধ মাসটি আবার খুলতে পারেন। কারণ ও সময় অডিট লগে থাকে।\n" +
                    "• বন্ধের মুহূর্তের মোট হিসাব ও প্রতি সদস্যের ব্যালেন্স আলাদা করে সংরক্ষিত হয়।",
                fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
        if (vm.monthRows.isEmpty()) Text("লোড হচ্ছে...")
        vm.monthRows.forEach { r ->
            AppCard {
                Text(Dates.bnMonth(r.month), fontWeight = FontWeight.Bold)
                when (r.state) {
                    "CLOSED" -> {
                        StatusChip("🔒 বন্ধ", positive = true)
                        Text(
                            "বন্ধ করেছেন " + (r.closedBy ?: "—") + ", " + (r.closedLocal?.let { ReceiptPdf.formatLocal(it) } ?: ""),
                            fontSize = 12.sp
                        )
                        if (r.month == latestClosed) {
                            OutlinedButton(onClick = { reopenFor = r.month }, enabled = !vm.busy) { Text("আবার খুলুন (কারণসহ)") }
                        }
                    }
                    "CURRENT" -> {
                        StatusChip("চলমান মাস")
                        Text("মাস শেষ হলে বন্ধ করা যাবে।", fontSize = 12.sp)
                        OutlinedButton(onClick = { vm.postSeatRentMonth(r.month) }, enabled = !vm.busy) { Text("সবার সিট ভাড়া বসান") }
                    }
                    else -> {
                        StatusChip("খোলা")
                        OutlinedButton(onClick = { vm.postSeatRentMonth(r.month) }, enabled = !vm.busy) { Text("সবার সিট ভাড়া বসান") }
                        if (r.blocker == null || r.blocker == "meal_charges_not_posted") {
                            if (r.blocker != null) Text(blockerText(r.blocker), fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            PrimaryButton("এই মাস বন্ধ করুন", !vm.busy) { closeNote = ""; closeFor = r }
                        } else {
                            Text(blockerText(r.blocker), fontSize = 12.sp, color = MaterialTheme.colorScheme.error)
                        }
                    }
                }
            }
        }
    }

    closeFor?.let { r ->
        AlertDialog(
            onDismissRequest = { closeFor = null },
            title = { Text(Dates.bnMonth(r.month) + " বন্ধ করবেন?") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("বন্ধের পর এই মাসের কোনো এন্ট্রি বদলানো যাবে না। শুধু আপনি কারণ দিয়ে খুলতে পারবেন।", fontSize = 13.sp)
                    OutlinedTextField(value = closeNote, onValueChange = { closeNote = it }, label = { Text("নোট (ঐচ্ছিক)") })
                }
            },
            confirmButton = { TextButton(onClick = { vm.closeMonth(r.month, closeNote); closeFor = null }) { Text("বন্ধ করুন") } },
            dismissButton = { TextButton(onClick = { closeFor = null }) { Text("বাতিল") } }
        )
    }
    reopenFor?.let { m ->
        ReasonDialog("মাস আবার খুলুন: " + Dates.bnMonth(m), { reason -> vm.reopenMonth(m, reason); reopenFor = null }, { reopenFor = null })
    }
}
