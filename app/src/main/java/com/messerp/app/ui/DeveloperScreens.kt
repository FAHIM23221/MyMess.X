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

    SectionTitle("অ্যাডমিন প্যানেল")
    AdminContent(vm, me, true)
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
