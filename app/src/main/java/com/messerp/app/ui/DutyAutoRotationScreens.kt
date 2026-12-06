package com.messerp.app.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.messerp.app.data.Dates
import com.messerp.app.data.Money
import com.messerp.app.data.Role

@Composable
fun DutyAutoRotationScreen(vm: AppViewModel) {
    val p = vm.uiProfile ?: return
    if (p.role != Role.MAIN_ADMIN && p.role != Role.DEVELOPER) return
    var type by rememberSaveable { mutableStateOf("MARKET") }
    val order = remember { mutableStateListOf<String>() }
    var interval by rememberSaveable { mutableStateOf("1") }
    var start by rememberSaveable { mutableStateOf(Dates.todayDhaka()) }
    var notes by rememberSaveable { mutableStateOf("") }
    var pauseDialog by rememberSaveable { mutableStateOf(false) }

    LaunchedEffect(Unit) {
        vm.loadDutyAutoRotations()
        vm.ensureMembersLoaded()
    }
    val rule = vm.dutyAutoRotations.firstOrNull { it.dutyType == type }

    AppScaffold(vm, 0, "ডিউটি অটো-রোটেশন", "মূল অ্যাডমিন") {
        MessageText(vm)
        Text(
            "একবার সাজিয়ে দিলে প্রতিটি ডিউটি নিজে নিজে ক্রমানুসারে বরাদ্দ হবে, আর ম্যানেজার রোটেশন থেকে আলাদা জিনিস। অ্যাপ বা ফোন বন্ধ থাকলে পরবর্তী হালনাগাদের সময় (কারও অ্যাপ খুললে) বরাদ্দ হবে, তাই কখনো কিছুটা দেরি হতে পারে।",
            fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf("MARKET", "TOILET", "KITCHEN", "OTHER").forEach { t -> ChoiceChip(dutyLabel(t), type == t) { type = t } }
        }

        if (rule != null) {
            AppCard {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    StatusChip(if (rule.active) "চালু" else "বন্ধ", positive = rule.active)
                    Text("প্রতি " + Money.bn(rule.intervalDays.toString()) + " দিনে একবার", fontSize = 13.sp)
                }
                Text("ক্রম: " + rule.members.joinToString(" → ") { it.name + (if (!it.active) " (নিষ্ক্রিয়)" else "") }, fontSize = 13.sp)
                if (rule.active) {
                    Text("পরবর্তী বরাদ্দ: " + (rule.nextDueDate?.let { Dates.bnDate(it) } ?: "—") + ", " + (rule.nextMemberName ?: "—"), fontWeight = FontWeight.Bold)
                    OutlinedButton(onClick = { pauseDialog = true }, enabled = !vm.busy) { Text("এই নিয়ম বন্ধ করুন") }
                }
                if (!rule.notes.isNullOrBlank()) Text(rule.notes, fontSize = 12.sp)
            }
        } else {
            Text("এখনো " + dutyLabel(type) + "-এর জন্য কোনো অটো-রোটেশন নিয়ম নেই।", color = MaterialTheme.colorScheme.onSurfaceVariant)
        }

        SectionTitle(if (rule != null) "নিয়ম বদলান" else "নতুন নিয়ম বানান")
        AppCard {
            Text("সদস্যদের ক্রম (যে ক্রমে চাপবেন, সে ক্রমেই ঘুরবে)", fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            vm.members.filter { it.role == Role.MEMBER && it.isActive }.chunked(2).forEach { row ->
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(vertical = 2.dp)) {
                    row.forEach { m ->
                        val idx = order.indexOf(m.id)
                        ChoiceChip(if (idx >= 0) Money.bn((idx + 1).toString()) + ". " + m.fullName else m.fullName, idx >= 0) {
                            if (idx >= 0) order.removeAt(idx) else order.add(m.id)
                        }
                    }
                }
            }
            if (order.isNotEmpty()) OutlinedButton(onClick = { order.clear() }) { Text("ক্রম মুছুন") }
            Field("কত দিন পরপর (দিন)", interval, { interval = it }, KeyboardType.Number, hint = "যেমন ১ দিন বা ৭ দিন")
            DateField("শুরুর তারিখ", start) { start = it }
            Field("নোট (ঐচ্ছিক)", notes, { notes = it })
            PrimaryButton("নিয়ম সংরক্ষণ করুন", !vm.busy && order.isNotEmpty()) {
                vm.saveDutyAutoRotation(type, interval, order.toList(), start, notes)
            }
            Text(
                "সংরক্ষণ করলে ক্রম প্রথম থেকে আবার শুরু হবে। কোনো সদস্য সাময়িক অনুপস্থিত (স্থগিত) থাকলে তাঁকে এড়িয়ে পরেরজনকে দেওয়া হবে।",
                fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }
    }

    if (pauseDialog) {
        ReasonDialog("নিয়ম বন্ধের কারণ", { reason -> vm.pauseDutyAutoRotation(type, reason); pauseDialog = false }, { pauseDialog = false })
    }
}
