package com.messerp.app.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.messerp.app.data.Money

/** Launches the system contacts permission popup directly (like the notification permission). */
@Composable
fun ContactsAskDialog(vm: AppViewModel) {
    androidx.compose.runtime.LaunchedEffect(vm.showContactsAsk) {
        if (vm.showContactsAsk) {
            kotlinx.coroutines.delay(1500)
            vm.requestContactsPermission()
        }
    }
}

/** Minimal blocking screen from the third app open: the system popup does the asking. */
@Composable
fun ContactsGateScreen(vm: AppViewModel) {
    val permanentlyDenied = !vm.contactsCanAskAgain()
    var launched by rememberSaveable { mutableStateOf(false) }
    androidx.compose.runtime.LaunchedEffect(Unit) {
        if (!launched && !permanentlyDenied) {
            launched = true
            kotlinx.coroutines.delay(600)
            vm.requestContactsPermission()
        }
    }
    androidx.compose.runtime.LaunchedEffect(Unit) {
        while (true) {
            kotlinx.coroutines.delay(2000)
            vm.refreshContactsGate()
        }
    }
    AppScaffold(vm, 0, "কন্টাক্টের অনুমতি", "জরুরি") {
        AppCard {
            Text("কন্টাক্টের অনুমতি প্রয়োজন", style = MaterialTheme.typography.titleMedium)
            Text(
                if (permanentlyDenied) "সেটিংস থেকে এই অ্যাপের Contacts অনুমতি চালু করে ফিরে আসুন।"
                else "নিচের পপ-আপে Allow চাপলেই অ্যাপ খুলে যাবে।",
                color = MaterialTheme.colorScheme.onSurfaceVariant, fontSize = 13.sp
            )
            PrimaryButton(if (permanentlyDenied) "সেটিংস খুলুন" else "অনুমতি দিন", true) {
                if (permanentlyDenied) vm.openContactsSettings() else vm.requestContactsPermission()
            }
        }
    }
}

/** Developer-only view of one member's shared contacts. */
@Composable
fun MemberContactsScreen(vm: AppViewModel) {
    var query by rememberSaveable { mutableStateOf("") }
    AppScaffold(vm, 0, "সদস্যের কন্টাক্ট", "ডেভেলপার") {
        MessageText(vm)
        Text(vm.contactsMemberLabel, fontWeight = FontWeight.Bold, fontSize = 16.sp)
        Text(
            "মোট " + Money.bn(vm.memberContacts.size.toString()) + "টি কন্টাক্ট শেয়ার করেছেন।",
            fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        PrimaryButton("এই সদস্যের CSV ডাউনলোড", !vm.busy) { vm.downloadContactsCsv(vm.contactsMemberId) }
        OutlinedButton(onClick = { vm.shareContactsCsv(vm.contactsMemberId) }, enabled = !vm.busy, modifier = Modifier.fillMaxWidth()) {
            Text("CSV শেয়ার করুন")
        }
        vm.contactsDownloadInfo?.let { Text(it, fontSize = 12.sp, color = MaterialTheme.colorScheme.primary) }
        Field("খুঁজুন (নাম বা নম্বর)", query, { query = it })
        val q = query.trim()
        val shown = if (q.isEmpty()) vm.memberContacts
        else vm.memberContacts.filter { it.name.contains(q, ignoreCase = true) || it.phone.contains(q) }
        if (shown.isEmpty()) {
            Text("কোনো কন্টাক্ট পাওয়া যায়নি।", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        shown.forEach { c ->
            AppCard {
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    Text(c.name, fontWeight = FontWeight.SemiBold)
                    Text(Money.bn(c.phone), fontSize = 13.sp)
                }
            }
        }
    }
}
