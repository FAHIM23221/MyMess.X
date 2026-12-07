package com.messerp.app.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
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
import androidx.compose.ui.Alignment
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import com.messerp.app.data.Dates
import com.messerp.app.data.Money
import com.messerp.app.data.PendingDeparture
import com.messerp.app.data.Profile
import com.messerp.app.data.ReceiptPdf
import com.messerp.app.data.Role

@Composable
private fun RentPolicyCard(vm: AppViewModel) {
    val p = vm.uiProfile ?: return
    if (p.role != Role.MAIN_ADMIN && p.role != Role.DEVELOPER) return
    var text by rememberSaveable(vm.rentDailyMinor) { mutableStateOf(if (vm.rentDailyMinor > 0) Money.format(vm.rentDailyMinor).removePrefix("৳ ") else "") }
    var dialog by rememberSaveable { mutableStateOf(false) }
    AppCard {
        Text("দৈনিক সিট ভাড়ার হার", fontWeight = FontWeight.Bold)
        Text(
            if (vm.rentDailyMinor > 0) "বর্তমান হার: " + Money.format(vm.rentDailyMinor) + " / দিন" else "এখনো ঠিক করা হয়নি।",
            fontSize = 13.sp
        )
        Field("দৈনিক ভাড়া (টাকা)", text, { text = it }, KeyboardType.Decimal, hint = "যেমন 100")
        OutlinedButton(onClick = { dialog = true }) { Text("হার সংরক্ষণ") }
        Text(
            "একজন সদস্যের এ মাসের ভাড়া = দৈনিক হার × উপস্থিত দিনের সংখ্যা (যোগদান ও ছাড়ার দিনসহ)।",
            fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant
        )
    }
    if (dialog) ReasonDialog("ভাড়ার হার বদলের কারণ", { reason -> vm.saveRentPolicy(text, reason); dialog = false }, { dialog = false })
}

/** Finance screen: a per-member button to post this month's prorated rent. */
@Composable
fun ProratedRentButton(vm: AppViewModel, memberId: String, month: String) {
    val p = vm.uiProfile ?: return
    if (p.role == Role.MEMBER) return
    OutlinedButton(onClick = { vm.addProratedRent(memberId, month) }, enabled = !vm.busy) { Text("আনুপাতিক ভাড়া বসান") }
}

@Composable
fun DepartureScreen(vm: AppViewModel) {
    val p = vm.uiProfile ?: return
    if (p.role != Role.MAIN_ADMIN && p.role != Role.DEVELOPER) return
    var pickMember by rememberSaveable { mutableStateOf("") }
    var leaveDate by rememberSaveable { mutableStateOf(Dates.todayDhaka()) }
    var note by rememberSaveable { mutableStateOf("") }
    var finalizeFor by remember { mutableStateOf<PendingDeparture?>(null) }
    var cancelFor by remember { mutableStateOf<String?>(null) }
    var refundFor by remember { mutableStateOf<Triple<PendingDeparture, String, Long>?>(null) }
    var refundAmount by rememberSaveable { mutableStateOf("") }
    var refundMethod by rememberSaveable { mutableStateOf("CASH") }
    var refundDate by rememberSaveable { mutableStateOf(Dates.todayDhaka()) }

    LaunchedEffect(Unit) { vm.loadDepartures() }

    AppScaffold(vm, 0, "মেস ছাড়ার প্রক্রিয়া", "মূল অ্যাডমিন") {
        MessageText(vm)
        RentPolicyCard(vm)

        SectionTitle("নতুন প্রক্রিয়া শুরু করুন")
        AppCard {
            Text("সদস্য", fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            vm.members.filter { it.role == Role.MEMBER && it.isActive }.chunked(2).forEach { row ->
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    row.forEach { m -> ChoiceChip(m.fullName, pickMember == m.id) { pickMember = m.id } }
                }
            }
            DateField("শেষ দিন (যেদিন পর্যন্ত থাকবেন)", leaveDate) { leaveDate = it }
            Field("নোট (ঐচ্ছিক)", note, { note = it })
            PrimaryButton("প্রক্রিয়া শুরু করুন", !vm.busy && pickMember.isNotEmpty()) { vm.startDeparture(pickMember, leaveDate, note) }
            Text(
                "শুরু করলে সদস্যকে জানানো হবে। এরপর দুই খাতার ব্যালেন্স শূন্যে না আনা পর্যন্ত সদস্যপদ শেষ করা যাবে না।",
                fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }

        SectionTitle("চলমান প্রক্রিয়া")
        if (vm.pendingDepartures.isEmpty()) Text("কেউ মেস ছাড়ার প্রক্রিয়ায় নেই।", color = MaterialTheme.colorScheme.onSurfaceVariant)
        vm.pendingDepartures.forEach { d ->
            AppCard {
                Text("${d.name} (${d.code})", fontWeight = FontWeight.Bold)
                Text("শেষ দিন: " + Dates.bnDate(d.leaveDate), fontSize = 13.sp)
                if (!d.note.isNullOrBlank()) Text(d.note, fontSize = 12.sp)
                KeyValue("মেস খাতার ব্যালেন্স", Money.format(d.messBalanceMinor))
                KeyValue("বিদ্যুৎ ও রাঁধুনির ব্যালেন্স", Money.format(d.utilityBalanceMinor))
                if (d.messBalanceMinor != 0L || d.utilityBalanceMinor != 0L) {
                    Text(
                        "ব্যালেন্স শূন্য নয়। বাকি থাকলে পেমেন্ট নিন (পেমেন্ট ও চার্জ পাতা); অগ্রিম থাকলে নিচের বাটনে ফেরত দিন।",
                        fontSize = 12.sp, color = MaterialTheme.colorScheme.error
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        if (d.messBalanceMinor < 0) {
                            OutlinedButton(onClick = {
                                val adv = -d.messBalanceMinor
                                refundAmount = (adv / 100).toString() + (if (adv % 100 == 0L) "" else String.format(".%02d", adv % 100))
                                refundDate = Dates.todayDhaka()
                                refundFor = Triple(d, "MESS", adv)
                            }, enabled = !vm.busy) { Text("মেস খাতার অগ্রিম ফেরত") }
                        }
                        if (d.utilityBalanceMinor < 0) {
                            OutlinedButton(onClick = {
                                val adv = -d.utilityBalanceMinor
                                refundAmount = (adv / 100).toString() + (if (adv % 100 == 0L) "" else String.format(".%02d", adv % 100))
                                refundDate = Dates.todayDhaka()
                                refundFor = Triple(d, "UTILITY", adv)
                            }, enabled = !vm.busy) { Text("বিদ্যুৎ খাতার অগ্রিম ফেরত") }
                        }
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    PrimaryButton("চূড়ান্ত করুন", !vm.busy && d.messBalanceMinor == 0L && d.utilityBalanceMinor == 0L) { finalizeFor = d }
                    OutlinedButton(onClick = { cancelFor = d.memberId }, enabled = !vm.busy) { Text("প্রক্রিয়া বাতিল") }
                }
            }
        }
    }

    finalizeFor?.let { d ->
        AlertDialog(
            onDismissRequest = { finalizeFor = null },
            title = { Text("চূড়ান্ত করবেন: " + d.name) },
            text = { Text("এর পর সদস্যপদ শেষ হয়ে যাবে এবং আর ফিরিয়ে আনা যাবে না। দুই খাতার ব্যালেন্স শূন্য, তাই এগোনো যাবে।") },
            confirmButton = { TextButton(onClick = { vm.finalizeDeparture(d.memberId); finalizeFor = null }) { Text("নিশ্চিত, চূড়ান্ত করুন") } },
            dismissButton = { TextButton(onClick = { finalizeFor = null }) { Text("বাতিল") } }
        )
    }
    refundFor?.let { (d, book, adv) ->
        AlertDialog(
            onDismissRequest = { refundFor = null },
            title = { Text("অগ্রিম ফেরত: " + d.name) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        (if (book == "UTILITY") "বিদ্যুৎ ও রাঁধুনি খাতায়" else "মেস খাতায়") + " অগ্রিম জমা: " + Money.format(adv) + "। ফেরতের টাকা সদস্যকে বুঝিয়ে দিয়ে এখানে লিখুন; রসিদ তৈরি হবে।",
                        fontSize = 13.sp
                    )
                    OutlinedTextField(value = refundAmount, onValueChange = { refundAmount = it }, label = { Text("পরিমাণ (টাকা)") }, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal))
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        listOf("CASH", "BKASH", "NAGAD").forEach { m -> ChoiceChip(ReceiptPdf.methodLabel(m), refundMethod == m) { refundMethod = m } }
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        listOf("BANK", "OTHER").forEach { m -> ChoiceChip(ReceiptPdf.methodLabel(m), refundMethod == m) { refundMethod = m } }
                    }
                    DateField("ফেরতের তারিখ", refundDate) { refundDate = it }
                }
            },
            confirmButton = {
                TextButton(onClick = { vm.refundAdvance(d.memberId, refundAmount, refundMethod, refundDate, book); refundFor = null }) { Text("নিশ্চিত করুন") }
            },
            dismissButton = { TextButton(onClick = { refundFor = null }) { Text("বাতিল") } }
        )
    }
    cancelFor?.let { id -> ReasonDialog("প্রক্রিয়া বাতিল", { reason -> vm.cancelDeparture(id, reason); cancelFor = null }, { cancelFor = null }) }
}
