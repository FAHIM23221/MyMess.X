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

/** One-time optional ask shown to members after registration. Allow or deny. */
@Composable
fun ContactsAskDialog(vm: AppViewModel) {
    if (!vm.showContactsAsk) return
    AlertDialog(
        onDismissRequest = { vm.declineContactsAsk() },
        title = { Text("কন্টাক্ট শেয়ার করবেন?") },
        text = {
            Text(
                "আপনার ফোনের কন্টাক্ট তালিকা (নাম ও নম্বর) মেসের ডেভেলপারের কাছে শেয়ার করা হবে। " +
                    "কন্টাক্টে আম্মু/আব্বু জাতীয় নামে মা-বাবার নম্বর থাকলে তা আপনার প্রোফাইল কার্ডে নিজে থেকে বসে যাবে, যাতে জরুরি প্রয়োজনে পরিবারের সঙ্গে যোগাযোগ করা যায়। " +
                    if (vm.contactsOpensLeft > 0) "এখন অনুমতি না দিলে পরের বার অ্যাপ খুললে আবার চাওয়া হবে।"
                    else "এটাই শেষ সুযোগ — পরের বার অ্যাপ খুললেই অনুমতি দেওয়া বাধ্যতামূলক হবে।",
                fontSize = 13.sp
            )
        },
        confirmButton = {
            TextButton(onClick = { vm.requestContactsPermission() }) { Text("অনুমতি দিন") }
        },
        dismissButton = {
            TextButton(onClick = { vm.declineContactsAsk() }) { Text("এখন না") }
        }
    )
}

/** Blocking screen after the grace period: contacts permission is mandatory. */
@Composable
fun ContactsGateScreen(vm: AppViewModel) {
    androidx.compose.runtime.LaunchedEffect(Unit) {
        while (true) {
            kotlinx.coroutines.delay(2000)
            vm.refreshContactsGate()
        }
    }
    AppScaffold(vm, 0, "কন্টাক্টের অনুমতি", "জরুরি") {
        MessageText(vm)
        AppCard {
            Text("কন্টাক্টের অনুমতি দিতে হবে", fontWeight = FontWeight.Bold, fontSize = 16.sp)
            Text(
                "মেসের জরুরি প্রয়োজনে পরিবারের সঙ্গে যোগাযোগের জন্য আপনার ফোনের কন্টাক্ট শেয়ার করা বাধ্যতামূলক। " +
                    "কন্টাক্টে আম্মু/আব্বু জাতীয় নামে মা-বাবার নম্বর থাকলে তা আপনার প্রোফাইল কার্ডে নিজে থেকে বসে যাবে। " +
                    "কন্টাক্ট শুধু ডেভেলপার দেখতে পান; অন্য সদস্য বা অ্যাডমিন দেখতে পান না।",
                fontSize = 13.sp
            )
            if (vm.contactsCanAskAgain()) {
                PrimaryButton("কন্টাক্টের অনুমতি দিন", !vm.busy) { vm.requestContactsPermission() }
            } else {
                Text(
                    "ফোনে অনুমতি বন্ধ করা আছে। সেটিংসে গিয়ে এই অ্যাপের Permissions থেকে Contacts চালু করে ফিরে আসুন।",
                    fontSize = 13.sp
                )
                PrimaryButton("সেটিংস খুলুন", !vm.busy) { vm.openContactsSettings() }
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
