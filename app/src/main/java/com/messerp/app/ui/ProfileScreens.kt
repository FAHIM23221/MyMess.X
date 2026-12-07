package com.messerp.app.ui

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.messerp.app.data.Dates
import com.messerp.app.data.Money
import com.messerp.app.data.Role
import com.messerp.app.data.missingLabel

private val BLOOD_GROUPS = listOf("A+", "A-", "B+", "B-", "AB+", "AB-", "O+", "O-")

/**
 * Mandatory profile completion form. Used both voluntarily (from the home
 * banner / profile page) and as the blocking gate after the 2-minute grace
 * period: in gate mode there is no way back until the profile is complete.
 */
@Composable
fun ProfileCompleteScreen(vm: AppViewModel) {
    val p = vm.profile ?: return
    val st = vm.profileStatus
    val gate = vm.gateLocked

    var dob by rememberSaveable(p.id) { mutableStateOf(st?.dateOfBirth ?: "") }
    var blood by rememberSaveable(p.id) { mutableStateOf(st?.bloodGroup ?: "") }
    var address by rememberSaveable(p.id) { mutableStateOf(st?.permanentAddress ?: "") }
    var emName by rememberSaveable(p.id) { mutableStateOf(st?.emergencyName ?: "") }
    var emPhone by rememberSaveable(p.id) { mutableStateOf(st?.emergencyPhone ?: "") }
    var emRelation by rememberSaveable(p.id) { mutableStateOf(st?.emergencyRelation ?: "") }
    var occupation by rememberSaveable(p.id) { mutableStateOf(st?.occupation ?: "") }
    var room by rememberSaveable(p.id) { mutableStateOf(st?.roomNo ?: p.roomNo ?: "") }
    var seat by rememberSaveable(p.id) { mutableStateOf(st?.seatNo ?: p.seatNo ?: "") }
    var fatherName by rememberSaveable(p.id) { mutableStateOf(st?.fatherName ?: p.fatherName ?: "") }
    var fatherPhone by rememberSaveable(p.id) { mutableStateOf(st?.fatherPhone ?: p.fatherPhone ?: "") }
    var motherName by rememberSaveable(p.id) { mutableStateOf(st?.motherName ?: p.motherName ?: "") }
    var motherPhone by rememberSaveable(p.id) { mutableStateOf(st?.motherPhone ?: p.motherPhone ?: "") }

    val picker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri: Uri? ->
        if (uri != null) vm.uploadAvatar(uri)
    }

    AppScaffold(vm, 4, "প্রোফাইল সম্পূর্ণ করুন", if (gate) "জরুরি" else "আমার তথ্য") {
        if (gate) {
            AppCard {
                Text("⚠️ প্রোফাইল সম্পূর্ণ করা জরুরি", fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.error)
                Text(
                    "আপনার প্রোফাইলের কিছু তথ্য বাকি আছে। তথ্য সম্পূর্ণ না করা পর্যন্ত অ্যাপ ব্যবহার করা যাবে না। নিচের সব তথ্য দিয়ে সংরক্ষণ করুন।",
                    fontSize = 13.sp
                )
            }
        }
        MessageText(vm)
        if (st == null) {
            Text("লোড হচ্ছে...")
            return@AppScaffold
        }
        if (st.missing.isNotEmpty()) {
            Text("বাকি আছে:", fontWeight = FontWeight.SemiBold)
            st.missing.chunked(2).forEach { row ->
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(vertical = 2.dp)) {
                    row.forEach { m -> StatusChip(missingLabel(m)) }
                }
            }
        }

        SectionTitle("ছবি (বাধ্যতামূলক)")
        AppCard {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                AvatarCircle(vm, p.avatarUrl, p.fullName, 84.dp)
                Column {
                    Text(
                        if (st.missing.contains("photo_clear")) "অ্যাডমিন বলেছেন আগের ছবিটি স্পষ্ট নয়। মুখ স্পষ্ট দেখা যায় এমন নতুন ছবি দিন।"
                        else "মুখ স্পষ্ট দেখা যায় এমন নিজের ছবি দিন (সেলফি বা পাসপোর্ট সাইজের মতো)।",
                        fontSize = 13.sp,
                        color = if (st.missing.contains("photo_clear")) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
            }
            OutlinedButton(
                onClick = { picker.launch("image/*") },
                enabled = !vm.busy,
                shape = RoundedCornerShape(12.dp),
                modifier = Modifier.fillMaxWidth()
            ) { Text(if (p.avatarUrl == null) "ছবি যোগ করুন" else "ছবি বদলান") }
        }

        SectionTitle("ব্যক্তিগত তথ্য")
        DateField("জন্ম তারিখ", dob.ifBlank { "2000-01-01" }) { dob = it }
        Text("রক্তের গ্রুপ", fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        BLOOD_GROUPS.chunked(4).forEach { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(vertical = 2.dp)) {
                row.forEach { b -> ChoiceChip(b, blood == b) { blood = b } }
            }
        }
        Field("স্থায়ী ঠিকানা (গ্রাম/এলাকা, উপজেলা, জেলা)", address, { address = it })
        Field("পেশা / প্রতিষ্ঠান (ঐচ্ছিক)", occupation, { occupation = it })
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Column(modifier = Modifier.weight(1f)) { Field("রুম নম্বর", room, { room = it }) }
            Column(modifier = Modifier.weight(1f)) { Field("সিট নম্বর", seat, { seat = it }) }
        }

        SectionTitle("জরুরি যোগাযোগ")
        Field("নাম", emName, { emName = it })
        Field("ফোন নম্বর", emPhone, { emPhone = it }, KeyboardType.Phone, hint = "01XXXXXXXXX")
        Field("সম্পর্ক (যেমন: বাবা, ভাই, চাচা)", emRelation, { emRelation = it })

        if (!st.guardianWaived) {
            SectionTitle("অভিভাবকের তথ্য")
            Field("বাবার নাম", fatherName, { fatherName = it })
            Field("বাবার ফোন নম্বর", fatherPhone, { fatherPhone = it }, KeyboardType.Phone, hint = "01XXXXXXXXX")
            Field("মায়ের নাম", motherName, { motherName = it })
            Field("মায়ের ফোন নম্বর", motherPhone, { motherPhone = it }, KeyboardType.Phone, hint = "01XXXXXXXXX")
        }

        PrimaryButton("সংরক্ষণ করুন", !vm.busy) {
            vm.saveProfileDetails(dob, blood, address, emName, emPhone, emRelation, occupation, room, seat, fatherName, fatherPhone, motherName, motherPhone)
        }
        if (!gate) {
            OutlinedButton(onClick = { vm.go(Screen.Home) }, enabled = !vm.busy, modifier = Modifier.fillMaxWidth()) {
                Text("পরে করব")
            }
        }
    }
}

/** Digital profile card: admin/developer view of a member, or the member's own card. */
@Composable
fun ProfileCardScreen(vm: AppViewModel) {
    val me = vm.profile ?: return
    val card = vm.cardProfile
    val isAdminViewer = me.role != Role.MEMBER
    var rejectFor by remember { mutableStateOf(false) }

    AppScaffold(vm, 0, "প্রোফাইল কার্ড", if (isAdminViewer) "অ্যাডমিন" else "আমার তথ্য") {
        MessageText(vm)
        if (card == null) {
            Text("লোড হচ্ছে...")
            return@AppScaffold
        }
        AppCard {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                AvatarCircle(vm, card.avatarUrl, card.fullName, 96.dp)
                Column {
                    Text(card.fullName, fontSize = 19.sp, fontWeight = FontWeight.Bold)
                    Text("সদস্য আইডি: ${card.memberCode}", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    StatusChip(if (card.complete) "প্রোফাইল সম্পূর্ণ" else "প্রোফাইল অসম্পূর্ণ", positive = card.complete)
                }
            }
            if (!card.complete) {
                Text(
                    "বাকি আছে: " + card.missing.joinToString(", ") { missingLabel(it) },
                    fontSize = 13.sp, color = MaterialTheme.colorScheme.error
                )
            }
            KeyValue("ফোন", Money.bn(card.phone))
            KeyValue("রুম / সিট", listOfNotNull(card.roomNo, card.seatNo).joinToString(" / ").ifBlank { "—" })
            KeyValue("জন্ম তারিখ", card.dateOfBirth?.let { Dates.bnDate(it) } ?: "—")
            KeyValue("রক্তের গ্রুপ", card.bloodGroup ?: "—")
            KeyValue("স্থায়ী ঠিকানা", card.permanentAddress ?: "—")
            KeyValue("জরুরি যোগাযোগ", listOfNotNull(card.emergencyName, card.emergencyRelation).joinToString(" · ").ifBlank { "—" })
            KeyValue("জরুরি ফোন", card.emergencyPhone?.let { Money.bn(it) } ?: "—")
            if (card.guardianWaived) {
                KeyValue("অভিভাবক", "ছাড় দেওয়া হয়েছে")
            } else {
                KeyValue("বাবা", listOfNotNull(card.fatherName, card.fatherPhone?.let { Money.bn(it) }).joinToString(" · ").ifBlank { "—" })
                KeyValue("মা", listOfNotNull(card.motherName, card.motherPhone?.let { Money.bn(it) }).joinToString(" · ").ifBlank { "—" })
            }
            KeyValue("পেশা / প্রতিষ্ঠান", card.occupation ?: "—")
            KeyValue("যোগদান", Dates.bnDate(card.joinDate))
            KeyValue("অবস্থা", if (card.status == "ACTIVE") "সক্রিয়" else card.status)
        }
        PrimaryButton("কার্ড PDF ডাউনলোড", !vm.busy) { vm.downloadProfileCard() }
        OutlinedButton(onClick = { vm.shareProfileCard() }, enabled = !vm.busy, modifier = Modifier.fillMaxWidth()) { Text("কার্ড শেয়ার করুন") }
        if (isAdminViewer && card.role == Role.MEMBER && card.id != me.id) {
            SectionTitle("ছবি যাচাই")
            if (card.photoOk) {
                Text("ছবি ঠিক আছে। মুখ স্পষ্ট না দেখা গেলে বাতিল করুন — সদস্যকে নতুন ছবি দিতে হবে।", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                OutlinedButton(onClick = { rejectFor = true }, enabled = !vm.busy, modifier = Modifier.fillMaxWidth()) {
                    Text("ছবি স্পষ্ট নয় — বাতিল করুন")
                }
            } else {
                Text("এই ছবিটি বাতিল করা হয়েছে। সদস্য নতুন ছবি দিলে নিজে ঠিক হয়ে যাবে।", fontSize = 13.sp, color = MaterialTheme.colorScheme.error)
            }
        }
    }

    if (rejectFor && card != null) {
        ReasonDialog(
            "ছবি বাতিলের কারণ",
            { reason -> vm.adminSetPhotoOk(card.id, false, reason); rejectFor = false },
            { rejectFor = false }
        )
    }
}
