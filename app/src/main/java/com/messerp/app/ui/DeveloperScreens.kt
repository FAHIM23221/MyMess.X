package com.messerp.app.ui

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.messerp.app.data.Money
import com.messerp.app.data.Profile
import com.messerp.app.data.Role
import org.json.JSONObject

/** Developer panel home: stats, maintenance, feature toggles, support, force update, then the full admin panel. */
@Composable
fun DeveloperContent(vm: AppViewModel, me: Profile) {
    LaunchedEffect(Unit) { vm.loadDeveloperStats() }
    val s = vm.appSettings
    val st = vm.developerStats

    SectionTitle("মেসের অবস্থা")
    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        StatCard("সক্রিয় সদস্য", st?.let { Money.bn(it.optInt("members_active").toLong()) } ?: "—", Modifier.weight(1f))
        StatCard("মোট সদস্য", st?.let { Money.bn(it.optInt("members_total").toLong()) } ?: "—", Modifier.weight(1f))
    }
    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        StatCard("অ্যাডমিন", st?.let { Money.bn(it.optInt("admins").toLong()) } ?: "—", Modifier.weight(1f))
        StatCard("মূল অ্যাডমিন", st?.let { Money.bn(it.optInt("main_admins").toLong()) } ?: "—", Modifier.weight(1f))
    }
    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        StatCard("এ মাসের হিসাব", st?.let { Money.format(it.optLong("month_ledger_minor")) } ?: "—", Modifier.weight(1f))
        StatCard("এ মাসের জরিমানা", st?.let { Money.format(it.optLong("fines_month_minor")) } ?: "—", Modifier.weight(1f))
    }
    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        StatCard("মোট বার্তা", st?.let { Money.bn(it.optInt("messages_total").toLong()) } ?: "—", Modifier.weight(1f))
        StatCard("অডিট রেকর্ড", st?.let { Money.bn(it.optInt("audit_total").toLong()) } ?: "—", Modifier.weight(1f))
    }
    OutlinedButton(onClick = { vm.loadDeveloperStats() }, enabled = !vm.busy, modifier = Modifier.fillMaxWidth()) {
        Text("পরিসংখ্যান রিফ্রেশ করুন")
    }

    SectionTitle("অ্যাপ সেটিংস")
    var messName by rememberSaveable(s.messName) { mutableStateOf(s.messName) }
    var maxMembers by rememberSaveable(s.maxMembers) { mutableStateOf(if (s.maxMembers > 0) s.maxMembers.toString() else "") }
    var maxAdmins by rememberSaveable(s.maxAdmins) { mutableStateOf(if (s.maxAdmins > 0) s.maxAdmins.toString() else "") }
    AppCard {
        Field("মেসের নাম", messName, { messName = it })
        Field("সর্বোচ্চ সদস্য", maxMembers, { maxMembers = it.filter { c -> c.isDigit() } }, KeyboardType.Number)
        Field("সর্বোচ্চ অ্যাডমিন", maxAdmins, { maxAdmins = it.filter { c -> c.isDigit() } }, KeyboardType.Number)
        PrimaryButton("অ্যাপ সেটিংস সংরক্ষণ", !vm.busy) {
            vm.saveAppSettings(messName, maxMembers, maxAdmins)
        }
        Text("এই সেটিংস শুধু ডেভেলপার বদলাতে পারেন।", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }

    SectionTitle("Maintenance mode")
    var maintMsg by rememberSaveable(s.maintenanceMessage) { mutableStateOf(s.maintenanceMessage) }
    AppCard {
        ToggleRow("Maintenance চালু", "চালু থাকলে ইউজার ও Admin অ্যাপে রক্ষণাবেক্ষণের পর্দা দেখাবে", s.maintenance, !vm.busy) { on ->
            vm.updateDeveloperSettings(JSONObject().put("maintenance_enabled", on))
        }
        Field("বার্তা", maintMsg, { maintMsg = it })
        PrimaryButton("বার্তা সংরক্ষণ", !vm.busy) {
            vm.updateDeveloperSettings(JSONObject().put("maintenance_message", maintMsg.trim()))
        }
    }

    SectionTitle("Feature toggles")
    AppCard {
        ToggleRow("চ্যাট", "বন্ধ থাকলে কেউ বার্তা পাঠাতে পারবেন না", s.featureChat, !vm.busy) { on ->
            vm.updateDeveloperSettings(JSONObject().put("feature_chat", on))
        }
        ToggleRow("পরামর্শ ও অভিযোগ", "বন্ধ থাকলে নামহীন ফিডব্যাক পাঠানো যাবে না", s.featureFeedback, !vm.busy) { on ->
            vm.updateDeveloperSettings(JSONObject().put("feature_feedback", on))
        }
        ToggleRow("রিপোর্ট ও CSV", "বন্ধ থাকলে রিপোর্ট ডাউনলোড করা যাবে না", s.featureReports, !vm.busy) { on ->
            vm.updateDeveloperSettings(JSONObject().put("feature_reports", on))
        }
        ToggleRow("নোটিশ পাঠানো", "বন্ধ থাকলে নতুন নোটিশ দেওয়া যাবে না", s.featureNotices, !vm.busy) { on ->
            vm.updateDeveloperSettings(JSONObject().put("feature_notices", on))
        }
        ToggleRow("লিডারবোর্ড", "বন্ধ থাকলে শুধু অ্যাডমিন পূর্বরূপ দেখেন", vm.leaderboard, !vm.busy) { on ->
            vm.toggleLeaderboard(on)
        }
        ToggleRow("কন্টাক্ট শেয়ার", "বন্ধ থাকলে ইউজার ও Admin অ্যাপে কন্টাক্ট শেয়ারের অনুরোধ আসবে না; আগের শেয়ার করা কন্টাক্ট দেখা যাবে", s.featureContacts, !vm.busy) { on ->
            vm.updateDeveloperSettings(JSONObject().put("feature_contacts", on))
        }
        ToggleRow("সদস্য অনুমোদন", "চালু থাকলে নতুন সদস্যকে অ্যাডমিনের অনুমোদন নিতে হবে; বন্ধ থাকলে রেজিস্ট্রেশনেই অ্যাকাউন্ট চালু হবে", s.featureMemberApproval, !vm.busy) { on ->
            vm.updateDeveloperSettings(JSONObject().put("feature_member_approval", on))
        }
    }

    SectionTitle("ঘোষণা")
    var annText by rememberSaveable(s.announcementText) { mutableStateOf(s.announcementText) }
    AppCard {
        ToggleRow("ঘোষণা দেখান", "সবার হোম পর্দায় উপরে দেখাবে", s.announcementEnabled, !vm.busy) { on ->
            vm.updateDeveloperSettings(JSONObject().put("announcement_enabled", on))
        }
        Field("ঘোষণার লেখা", annText, { annText = it })
        PrimaryButton("ঘোষণা সংরক্ষণ", !vm.busy) {
            vm.updateDeveloperSettings(JSONObject().put("announcement_text", annText.trim()))
        }
    }

    SectionTitle("সাপোর্ট তথ্য")
    var whatsapp by rememberSaveable(s.supportWhatsapp) { mutableStateOf(s.supportWhatsapp) }
    var email by rememberSaveable(s.supportEmail) { mutableStateOf(s.supportEmail) }
    AppCard {
        Field("WhatsApp নম্বর", whatsapp, { whatsapp = it }, KeyboardType.Phone, hint = "01XXXXXXXXX")
        Field("সাপোর্ট ইমেইল", email, { email = it }, KeyboardType.Email)
        PrimaryButton("সাপোর্ট তথ্য সংরক্ষণ", !vm.busy) {
            vm.updateDeveloperSettings(
                JSONObject().put("support_whatsapp", whatsapp.trim()).put("support_email", email.trim())
            )
        }
    }

    SectionTitle("Force update")
    var minUser by rememberSaveable(s.minVersionUser) { mutableStateOf(if (s.minVersionUser == 0) "" else s.minVersionUser.toString()) }
    var minAdmin by rememberSaveable(s.minVersionAdmin) { mutableStateOf(if (s.minVersionAdmin == 0) "" else s.minVersionAdmin.toString()) }
    var updateUrl by rememberSaveable(s.updateUrl) { mutableStateOf(s.updateUrl) }
    AppCard {
        Text(
            "সর্বনিম্ন সংস্করণের চেয়ে পুরোনো অ্যাপে আপডেটের পর্দা দেখাবে। ০ রাখলে বন্ধ থাকবে। বর্তমান সংস্করণ কোড: " + Money.bn(com.messerp.app.BuildConfig.VERSION_CODE.toLong()),
            fontSize = 12.sp,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        Field("ইউজার অ্যাপের সর্বনিম্ন সংস্করণ কোড", minUser, { minUser = it.filter { c -> c.isDigit() } }, KeyboardType.Number)
        Field("Admin অ্যাপের সর্বনিম্ন সংস্করণ কোড", minAdmin, { minAdmin = it.filter { c -> c.isDigit() } }, KeyboardType.Number)
        Field("আপডেটের লিংক", updateUrl, { updateUrl = it }, KeyboardType.Uri)
        PrimaryButton("Force update সংরক্ষণ", !vm.busy) {
            vm.updateDeveloperSettings(
                JSONObject()
                    .put("min_version_user", minUser.toIntOrNull() ?: 0)
                    .put("min_version_admin", minAdmin.toIntOrNull() ?: 0)
                    .put("update_url", updateUrl.trim())
            )
        }
    }

    SectionTitle("তথ্য দেখুন")
    ReadyRow("স্বচ্ছতা ও ক্যাশ বুক") { vm.openTransparency("MESS") }
    ReadyRow("রিপোর্ট ও CSV") { vm.openReports() }
    ReadyRow("বকেয়ার অবস্থা") { vm.openDue() }
    ReadyRow("লিডারবোর্ড") { vm.openLeaderboard() }
    ReadyRow("পরামর্শ ও অভিযোগ") { vm.openFeedback() }
    ReadyRow("অডিট লগ") { vm.openAudit() }
    ReadyRow("রক্তের গ্রুপ") { vm.openBlood() }

    PendingApprovalsSection(vm)
    SosSessionsSection(vm)

    SectionTitle("সদস্য ও অ্যাকাউন্ট")
    DeveloperMembers(vm, me)

    SectionTitle("সদস্যদের কন্টাক্ট")
    DeveloperContacts(vm)
}

/** Shared member contacts: developer-only. Members share optionally from the user app. */
@Composable
private fun DeveloperContacts(vm: AppViewModel) {
    LaunchedEffect(Unit) { vm.loadContactsOverview() }
    AppCard {
        Text("সদস্যরা অনুমতি দিলে তাদের ফোনের কন্টাক্ট এখানে আসে। শুধু ডেভেলপার দেখতে ও ডাউনলোড করতে পারেন; অ্যাডমিন বা অন্য সদস্য দেখতে পান না।", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        PrimaryButton("সব সদস্যের কন্টাক্ট CSV ডাউনলোড", !vm.busy) { vm.downloadContactsCsv(null) }
        OutlinedButton(onClick = { vm.shareContactsCsv(null) }, enabled = !vm.busy, modifier = Modifier.fillMaxWidth()) { Text("CSV শেয়ার করুন") }
        vm.contactsDownloadInfo?.let { Text(it, fontSize = 12.sp, color = MaterialTheme.colorScheme.primary) }
    }
    if (vm.contactsOverview.isEmpty()) {
        Text("লোড হচ্ছে...", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
    vm.contactsOverview.forEach { row ->
        AppCard {
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(row.fullName + " (" + row.memberCode + ")", fontWeight = FontWeight.Bold)
                    Text(
                        when (row.role) { "MAIN_ADMIN" -> "মূল অ্যাডমিন"; "ADMIN" -> "অ্যাডমিন"; else -> "সদস্য" },
                        fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                    Text(
                        if (row.count == 0) "কন্টাক্ট শেয়ার করেননি" else Money.bn(row.count.toString()) + "টি কন্টাক্ট শেয়ার করেছেন",
                        fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                if (row.count > 0) {
                    OutlinedButton(onClick = { vm.openMemberContacts(row.memberId, row.fullName + " (" + row.memberCode + ")") }) { Text("দেখুন") }
                }
            }
        }
    }
}

/** Member information and account-level controls for the developer (mess work stays in the Admin app). */
@Composable
private fun DeveloperMembers(vm: AppViewModel, me: Profile) {
    var resetFor by remember { mutableStateOf<Profile?>(null) }
    var roleFor by remember { mutableStateOf<Pair<Profile, Role>?>(null) }
    var statusFor by remember { mutableStateOf<Pair<Profile, String>?>(null) }
    var appointFor by remember { mutableStateOf<Profile?>(null) }
    var developerFor by remember { mutableStateOf<Pair<Profile, Boolean>?>(null) }

    var newName by rememberSaveable { mutableStateOf("") }
    var newPhone by rememberSaveable { mutableStateOf("") }
    var newPassword by rememberSaveable { mutableStateOf("") }
    var newIsMain by rememberSaveable { mutableStateOf(true) }
    var newReason by rememberSaveable { mutableStateOf("") }
    LaunchedEffect(Unit) { vm.loadProfileOverview() }
    AppCard {
        Text("নতুন অ্যাডমিন অ্যাকাউন্ট", fontWeight = FontWeight.Bold)
        Text(
            "ফোন নম্বর ও অস্থায়ী পাসওয়ার্ড দিয়ে অ্যাকাউন্ট তৈরি করে দিন। প্রথম লগইনে তিনি নিজের পাসওয়ার্ড বসিয়ে নেবেন। মূল অ্যাডমিন বানালে আগের মূল অ্যাডমিন থাকলে তিনি অ্যাডমিন হয়ে যাবেন।",
            fontSize = 12.sp,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        Field("নাম", newName, { newName = it })
        Field("ফোন নম্বর", newPhone, { newPhone = it.filter { c -> c.isDigit() } }, KeyboardType.Phone, hint = "01XXXXXXXXX")
        Field("অস্থায়ী পাসওয়ার্ড", newPassword, { newPassword = it }, password = true, hint = "কমপক্ষে ৮ অক্ষর")
        ToggleRow("মূল অ্যাডমিন", "বন্ধ থাকলে সাধারণ অ্যাডমিন অ্যাকাউন্ট হবে", newIsMain, !vm.busy) { newIsMain = it }
        Field("কারণ", newReason, { newReason = it })
        PrimaryButton("অ্যাকাউন্ট তৈরি করুন", !vm.busy) {
            vm.createDeveloperAccount(newName, newPhone, newPassword, if (newIsMain) Role.MAIN_ADMIN else Role.ADMIN, newReason)
        }
        vm.createdAccount?.let { acc ->
            Text(
                "তৈরি হয়েছে: ${acc.optString("member_code")} — ফোন ${acc.optString("phone")}, রোল ${if (acc.optString("role") == "MAIN_ADMIN") "মূল অ্যাডমিন" else "অ্যাডমিন"}। ফোন নম্বর ও অস্থায়ী পাসওয়ার্ডটি তাঁকে জানিয়ে দিন।",
                fontSize = 13.sp,
                color = MaterialTheme.colorScheme.primary
            )
        }
    }

    OutlinedButton(onClick = { vm.createInvite(Role.ADMIN) }, enabled = !vm.busy, modifier = Modifier.fillMaxWidth()) {
        Text("নতুন অ্যাডমিনের কোড")
    }
    vm.lastInvite?.let { code ->
        AppCard {
            Text("সর্বশেষ ইনভাইট কোড", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(code, fontSize = 24.sp, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.primary)
            Text("৭ দিন বৈধ, একবারই ব্যবহার করা যাবে।", fontSize = 12.sp)
        }
    }

    vm.members.forEach { m ->
        AppCard {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                AvatarCircle(vm, m.avatarUrl, m.fullName, 44.dp)
                Column {
                    Text("${m.fullName} (${m.memberCode})", fontWeight = FontWeight.Bold)
                    Text(m.phone, fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            if (m.role == Role.MEMBER) Text("রুম ${m.roomNo ?: "—"}, সিট ${m.seatNo ?: "—"}", fontSize = 12.sp)
            if (m.fatherName != null) Text("বাবা: ${m.fatherName} (${m.fatherPhone})", fontSize = 12.sp)
            if (m.motherName != null) Text("মা: ${m.motherName} (${m.motherPhone})", fontSize = 12.sp)
            if (m.guardianWaived) Text("অভিভাবকের তথ্য ছাড়ের আওতায়", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(vertical = 4.dp)) {
                StatusChip(roleLabel(m.role), positive = m.role != Role.MEMBER)
                StatusChip(
                    when (m.status) { "ACTIVE" -> "সক্রিয়"; "DEPARTED" -> "মেস ছেড়েছেন"; else -> "স্থগিত" },
                    positive = m.isActive
                )
                if (m.role == Role.MEMBER) {
                    val ov = vm.profileOverview[m.id]
                    if (ov != null) StatusChip(if (ov.complete) "প্রোফাইল সম্পূর্ণ" else "প্রোফাইল অসম্পূর্ণ", positive = ov.complete)
                }
            }
            if (m.role == Role.MEMBER) {
                OutlinedButton(onClick = { vm.openProfileCard(m.id) }) { Text("প্রোফাইল কার্ড দেখুন") }
            }
            if (m.id != me.id && m.status != "DEPARTED") {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (m.role == Role.MEMBER) OutlinedButton(onClick = { roleFor = m to Role.ADMIN }) { Text("অ্যাডমিন করুন") }
                    if (m.role == Role.ADMIN) OutlinedButton(onClick = { roleFor = m to Role.MEMBER }) { Text("সদস্য করুন") }
                    if (m.role != Role.DEVELOPER) OutlinedButton(onClick = { resetFor = m }) { Text("পাসওয়ার্ড রিসেট") }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (m.role != Role.MAIN_ADMIN && m.role != Role.DEVELOPER) {
                        OutlinedButton(onClick = { statusFor = m to if (m.isActive) "SUSPENDED" else "ACTIVE" }) {
                            Text(if (m.isActive) "স্থগিত করুন" else "সক্রিয় করুন")
                        }
                    }
                    if (m.isActive && m.role != Role.MAIN_ADMIN && m.role != Role.DEVELOPER) {
                        OutlinedButton(onClick = { appointFor = m }) { Text("মূল অ্যাডমিন করুন") }
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (m.role != Role.DEVELOPER) {
                        OutlinedButton(onClick = { developerFor = m to true }) { Text("ডেভেলপার করুন") }
                    } else {
                        OutlinedButton(onClick = { developerFor = m to false }) { Text("ডেভেলপার সরান") }
                    }
                }
            }
        }
    }

    resetFor?.let { t -> ResetPasswordDialog(vm, t) { resetFor = null } }
    roleFor?.let { (t, r) ->
        ReasonDialog("রোল: ${roleLabel(r)}", { reason -> vm.changeRole(t, r, reason); roleFor = null }, { roleFor = null })
    }
    statusFor?.let { (t, st) ->
        ReasonDialog(if (st == "SUSPENDED") "স্থগিত করুন" else "সক্রিয় করুন", { reason -> vm.changeStatus(t, st, reason); statusFor = null }, { statusFor = null })
    }
    appointFor?.let { t ->
        ReasonDialog("মূল অ্যাডমিন করুন", { reason -> vm.appointMainAdmin(t, reason); appointFor = null }, { appointFor = null })
    }
    developerFor?.let { (t, grant) ->
        ReasonDialog(if (grant) "ডেভেলপার করুন" else "ডেভেলপার সরান", { reason -> vm.setDeveloperRole(t, grant, reason); developerFor = null }, { developerFor = null })
    }
}

@Composable
private fun ToggleRow(title: String, detail: String, checked: Boolean, enabled: Boolean, onChange: (Boolean) -> Unit) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(title, fontWeight = FontWeight.Bold)
            Text(detail, fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Switch(checked = checked, onCheckedChange = onChange, enabled = enabled)
    }
}

@Composable
fun MaintenanceScreen(vm: AppViewModel) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(20.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Spacer(Modifier.size(24.dp))
        Text("রক্ষণাবেক্ষণ চলছে", fontSize = 24.sp, fontWeight = FontWeight.Bold)
        Text(
            vm.appSettings.maintenanceMessage.ifBlank { "কিছুক্ষণ পরে আবার চেষ্টা করুন।" },
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        MessageText(vm)
        PrimaryButton("আবার চেষ্টা করুন", !vm.busy) { vm.restore() }
        OutlinedButton(
            onClick = { vm.logout() },
            shape = RoundedCornerShape(12.dp),
            colors = ButtonDefaults.outlinedButtonColors(contentColor = MaterialTheme.colorScheme.error),
            modifier = Modifier.fillMaxWidth()
        ) { Text("লগআউট", fontWeight = FontWeight.Bold) }
    }
}

@Composable
fun UpdateRequiredScreen(vm: AppViewModel) {
    val context = LocalContext.current
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(20.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Spacer(Modifier.size(24.dp))
        Text("আপডেট দরকার", fontSize = 24.sp, fontWeight = FontWeight.Bold)
        Text(
            "অ্যাপের নতুন সংস্করণ এসেছে। চালিয়ে যেতে অনুগ্রহ করে আপডেট করুন।",
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        MessageText(vm)
        if (vm.appSettings.updateUrl.isNotBlank()) {
            PrimaryButton("আপডেট করুন", !vm.busy) {
                runCatching {
                    context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(vm.appSettings.updateUrl)))
                }
            }
        }
        OutlinedButton(onClick = { vm.restore() }, enabled = !vm.busy, modifier = Modifier.fillMaxWidth()) {
            Text("আবার যাচাই করুন")
        }
        OutlinedButton(
            onClick = { vm.logout() },
            shape = RoundedCornerShape(12.dp),
            colors = ButtonDefaults.outlinedButtonColors(contentColor = MaterialTheme.colorScheme.error),
            modifier = Modifier.fillMaxWidth()
        ) { Text("লগআউট", fontWeight = FontWeight.Bold) }
    }
}
