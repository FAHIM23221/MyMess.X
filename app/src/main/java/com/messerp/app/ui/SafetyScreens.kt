package com.messerp.app.ui

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.messerp.app.data.Money
import kotlinx.coroutines.delay

@Composable
fun CallButtons(phone: String) {
    val context = LocalContext.current
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        OutlinedButton(onClick = {
            context.startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:$phone")))
        }) { Text("কল করুন") }
        OutlinedButton(onClick = {
            val intl = if (phone.startsWith("01")) "880" + phone.drop(1) else phone
            context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://wa.me/$intl")))
        }) { Text("WhatsApp") }
    }
}

/** Blood group directory for emergencies. */
@Composable
fun BloodScreen(vm: AppViewModel) {
    var group by rememberSaveable { mutableStateOf("সব") }
    val groups = listOf("সব", "A+", "A-", "B+", "B-", "AB+", "AB-", "O+", "O-")
    AppScaffold(vm, 0, "রক্তের গ্রুপ", "জরুরি প্রয়োজনে") {
        MessageText(vm)
        Text(
            "জরুরি রক্ত দরকার হলে গ্রুপ বেছে সদস্যকে সরাসরি কল করুন। শুধু যারা প্রোফাইলে রক্তের গ্রুপ দিয়েছেন তারাই এখানে আছেন।",
            fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        groups.chunked(5).forEach { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                row.forEach { g -> ChoiceChip(g, group == g) { group = g } }
            }
        }
        val shown = if (group == "সব") vm.bloodDirectory else vm.bloodDirectory.filter { it.bloodGroup == group }
        if (shown.isEmpty()) {
            Text("এই গ্রুপে কেউ পাওয়া যায়নি।", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        shown.forEach { e ->
            AppCard {
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    Text(e.fullName + " (" + e.memberCode + ")", fontWeight = FontWeight.Bold)
                    StatusChip(e.bloodGroup, positive = true)
                }
                Text(
                    Money.bn(e.phone) + (e.roomNo?.let { " · রুম $it" } ?: ""),
                    fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                CallButtons(e.phone)
            }
        }
    }
}

/** Shown while a new member waits for admin approval. */
@Composable
fun PendingApprovalScreen(vm: AppViewModel) {
    LaunchedEffect(Unit) {
        while (true) {
            delay(10_000)
            vm.restore()
        }
    }
    androidx.compose.foundation.layout.Column(
        modifier = Modifier.fillMaxWidth().padding(20.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Text("অনুমোদনের অপেক্ষায়", fontSize = 22.sp, fontWeight = FontWeight.Bold)
        MessageText(vm)
        AppCard {
            Text("আপনার অ্যাকাউন্ট অনুমোদনের অপেক্ষায় আছে", fontWeight = FontWeight.Bold, fontSize = 16.sp)
            Text(
                "অ্যাডমিন অনুমোদন দিলেই অ্যাপ চালু হয়ে যাবে। এই পর্দাটি নিজে থেকে যাচাই করে — অনুমোদন পেলেই হোম পর্দায় চলে যাবেন।",
                fontSize = 13.sp
            )
            PrimaryButton("এখনই যাচাই করুন", !vm.busy) { vm.restore() }
            OutlinedButton(onClick = { vm.logout() }, enabled = !vm.busy, modifier = Modifier.fillMaxWidth()) { Text("লগআউট") }
        }
    }
}

/** Emergency help request dialog (member home). */
@Composable
fun EmergencyDialog(vm: AppViewModel, onDismiss: () -> Unit) {
    var kind by rememberSaveable { mutableStateOf("SICK") }
    var note by rememberSaveable { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("জরুরি সাহায্য") },
        text = {
            androidx.compose.foundation.layout.Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("SOS অডিও চালু করলে আপনার ফোনের অডিও অ্যাডমিনদের কাছে যাবে (পর্দায় দেখা যাবে, যেকোনো সময় বন্ধ করতে পারবেন) এবং অ্যাডমিনদের কাছে জরুরি বিজ্ঞপ্তিও যাবে। শুধু বার্তা পাঠাতে চাইলে নিচের বাটন ব্যবহার করুন।", fontSize = 13.sp)
                OutlinedButton(onClick = { vm.sendEmergency(kind, note.trim()); onDismiss() }, modifier = Modifier.fillMaxWidth()) { Text("শুধু জরুরি বার্তা পাঠান") }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    listOf("অসুস্থ" to "SICK", "দুর্ঘটনা" to "ACCIDENT", "নিরাপত্তা" to "SAFETY", "অন্যান্য" to "OTHER").forEach { (label, value) ->
                        ChoiceChip(label, kind == value) { kind = value }
                    }
                }
                Field("বিস্তারিত (ঐচ্ছিক)", note, { note = it })
            }
        },
        confirmButton = {
            TextButton(onClick = { vm.requestSos(kind, note.trim()); onDismiss() }) { Text("SOS অডিও চালু করুন") }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("বাতিল") }
        }
    )
}

/** Pending member approvals (admin + developer panels). */
@Composable
fun PendingApprovalsSection(vm: AppViewModel) {
    var rejectFor by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(Unit) { vm.loadPendingMembers() }
    if (vm.pendingMembers.isEmpty()) return
    SectionTitle("অনুমোদনের অপেক্ষায় (" + Money.bn(vm.pendingMembers.size.toString()) + ")")
    vm.pendingMembers.forEach { p ->
        AppCard {
            Text(p.fullName + " (" + p.memberCode + ")", fontWeight = FontWeight.Bold)
            Text(
                Money.bn(p.phone) + listOfNotNull(p.roomNo?.let { "রুম $it" }, p.seatNo?.let { "সিট $it" }).joinToString(" · ", prefix = if (p.roomNo != null || p.seatNo != null) " · " else ""),
                fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                PrimaryButton("অনুমোদন দিন", !vm.busy) { vm.approveMember(p.id, true, "") }
                OutlinedButton(onClick = { rejectFor = p.id }, enabled = !vm.busy) { Text("বাতিল করুন") }
            }
        }
    }
    rejectFor?.let { id ->
        ReasonDialog(
            "বাতিলের কারণ",
            { reason -> vm.approveMember(id, false, reason); rejectFor = null },
            { rejectFor = null }
        )
    }
}
