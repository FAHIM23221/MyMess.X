package com.messerp.app.ui

import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.sp
import com.messerp.app.data.Dates
import com.messerp.app.data.Money
import com.messerp.app.data.Profile
import com.messerp.app.data.Role

fun roleLabel(r: Role) = when (r) {
    Role.MEMBER -> "সদস্য"
    Role.ADMIN -> "অ্যাডমিন"
    Role.MAIN_ADMIN -> "মূল অ্যাডমিন"
    Role.DEVELOPER -> "ডেভেলপার"
}

@Composable
fun HeaderBar(title: String, subtitle: String) {
    Surface(color = MaterialTheme.colorScheme.primary, modifier = Modifier.fillMaxWidth()) {
        Column(modifier = Modifier.padding(horizontal = 20.dp, vertical = 16.dp)) {
            Text(subtitle, color = MaterialTheme.colorScheme.onPrimary, fontSize = 13.sp)
            Text(title, color = MaterialTheme.colorScheme.onPrimary, fontSize = 22.sp, fontWeight = FontWeight.Bold)
        }
    }
}

@Composable
fun AppScaffold(
    vm: AppViewModel,
    active: Int,
    title: String,
    subtitle: String,
    headline: Boolean = false,
    content: @Composable ColumnScope.() -> Unit
) {
    Column(modifier = Modifier.fillMaxSize()) {
        HeaderBar(title, subtitle)
        if (headline && vm.headlineEnabled && vm.headlineText.isNotBlank()) ScrollingHeadline(vm.headlineText)
        Column(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
            content = content
        )
        BottomBar(
            active, vm.unreadCount, vm.chatUnread,
            { vm.go(Screen.Home) }, { vm.go(Screen.Meal) }, { vm.go(Screen.Notifications) },
            { vm.openChatList() }, { vm.go(Screen.ProfileScreen) }
        )
    }
}

@Composable
fun HomeScreen(vm: AppViewModel) {
    val real = vm.profile ?: return
    // Branch on the role this app may present: in the user app admin accounts
    // see the member panel only; admin tools live in the Admin app.
    val p = vm.uiProfile ?: return
    val title = when (p.role) {
        Role.MEMBER -> p.fullName
        Role.ADMIN -> tr("ম্যানেজার ড্যাশবোর্ড", "Manager dashboard")
        Role.MAIN_ADMIN -> tr("নিয়ন্ত্রণ কেন্দ্র", "Control center")
        Role.DEVELOPER -> tr("ডেভেলপার প্যানেল", "Developer panel")
    }
    val subtitle = when (p.role) {
        Role.MEMBER -> tr("আসসালামু আলাইকুম", "Welcome")
        Role.ADMIN -> tr("অ্যাডমিন প্যানেল", "Admin panel")
        Role.MAIN_ADMIN -> tr("মূল অ্যাডমিন", "Main admin")
        Role.DEVELOPER -> tr("ডেভেলপার", "Developer")
    }
    AppScaffold(vm, 0, title, subtitle, headline = true) {
        MessageText(vm)
        if (vm.appSettings.announcementEnabled && vm.appSettings.announcementText.isNotBlank()) {
            Surface(color = MaterialTheme.colorScheme.primaryContainer, shape = RoundedCornerShape(12.dp)) {
                Text(
                    vm.appSettings.announcementText,
                    modifier = Modifier.padding(12.dp),
                    fontSize = 13.sp,
                    color = MaterialTheme.colorScheme.onPrimaryContainer
                )
            }
        }
        when (p.role) {
            Role.MEMBER -> MemberContent(vm, p)
            Role.ADMIN -> AdminContent(vm, p, false)
            Role.MAIN_ADMIN -> AdminContent(vm, p, true)
            Role.DEVELOPER -> DeveloperContent(vm, p)
        }
        if (real.role != Role.MEMBER && !vm.mainAdminApp && !vm.developerApp) {
            Surface(color = MaterialTheme.colorScheme.primaryContainer, shape = RoundedCornerShape(12.dp)) {
                Text(
                    "আপনি অ্যাডমিন অ্যাকাউন্টে আছেন। এই অ্যাপে সদস্য প্যানেলই দেখা যাবে; অ্যাডমিন প্যানেল আলাদা অ্যাপে পাওয়া যাবে: MyMess Admin।",
                    modifier = Modifier.padding(12.dp),
                    fontSize = 13.sp,
                    color = MaterialTheme.colorScheme.onPrimaryContainer
                )
            }
        }
        ManagerCard(vm)
        MyInfoCard(vm, real)
    }
    vm.popupQueue.firstOrNull()?.let { n -> NoticePopup(n) { vm.dismissPopup(n.id) } }
}

@Composable
fun MyInfoCard(vm: AppViewModel, p: Profile) {
    AppCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            AvatarCircle(vm, p.avatarUrl, p.fullName, 48.dp)
            Text(tr("আমার তথ্য", "My info"), fontWeight = FontWeight.Bold)
        }
        KeyValue(tr("সদস্য আইডি", "Member ID"), p.memberCode)
        KeyValue(tr("রোল", "Role"), roleLabel(p.role))
        if (p.role == Role.MEMBER) {
            KeyValue(tr("রুম / সিট", "Room / seat"), "${p.roomNo ?: "—"} / ${p.seatNo ?: "—"}")
            KeyValue(tr("ম্যানেজার", "Manager"), if (vm.isManagerNow) tr("হ্যাঁ", "Yes") else tr("না", "No"))
        }
        KeyValue(tr("যোগদান", "Joined"), Dates.bnDate(p.joinDate))
    }
}

@Composable
fun MemberContent(vm: AppViewModel, p: Profile) {
    val mine = vm.summary?.members?.firstOrNull { it.id == p.id }
    val pst = vm.profileStatus
    if (pst != null && !pst.complete) {
        var nowMs by remember { mutableStateOf(System.currentTimeMillis()) }
        LaunchedEffect(pst.complete) {
            while (true) {
                nowMs = System.currentTimeMillis()
                vm.checkProfileGate()
                kotlinx.coroutines.delay(1000)
            }
        }
        val remainSec = ((vm.gateDeadlineMs - nowMs) / 1000).coerceAtLeast(0)
        AppCard(modifier = Modifier.clickable { vm.openProfileComplete() }) {
            Text("⚠️ প্রোফাইল সম্পূর্ণ করা জরুরি", fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.error)
            Text(
                "বাকি আছে: " + pst.missing.joinToString(", ") { com.messerp.app.data.missingLabel(it) },
                fontSize = 13.sp
            )
            Text(
                "আর " + Money.bn((remainSec / 60).toString()) + " মিনিট " + Money.bn((remainSec % 60).toString()) + " সেকেন্ড পর অ্যাপ বন্ধ হয়ে শুধু প্রোফাইল সম্পূর্ণ করার পাতা দেখাবে। এখনই সম্পূর্ণ করুন।",
                fontSize = 13.sp, color = MaterialTheme.colorScheme.error
            )
        }
    }
    var emergencyOpen by remember { mutableStateOf(false) }
    if (vm.sosActive) {
        AppCard(modifier = Modifier.clickable { vm.go(Screen.SosPage) }) {
            Text("🔴 SOS অডিও চলছে — দেখতে ট্যাপ করুন", fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.error)
        }
    }
    AppCard {
        Text("জরুরি সাহায্য দরকার?", fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.error)
        Text("অসুস্থ, দুর্ঘটনা বা বিপদে পড়লে এক ট্যাপে অ্যাডমিনদের জানান।", fontSize = 13.sp)
        OutlinedButton(onClick = { emergencyOpen = true }, enabled = !vm.busy, modifier = Modifier.fillMaxWidth()) {
            Text("জরুরি সাহায্য চান")
        }
        OutlinedButton(onClick = { vm.openBlood() }, enabled = !vm.busy, modifier = Modifier.fillMaxWidth()) {
            Text("রক্তের গ্রুপ খুঁজুন")
        }
    }
    if (emergencyOpen) EmergencyDialog(vm) { emergencyOpen = false }
    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        val lg = vm.myLedger
        val bal = when {
            lg == null -> Triple(tr("আমার ব্যালেন্স", "My balance"), "—", tr("লোড হচ্ছে", "Loading"))
            lg.dueMinor > 0 -> Triple(tr("আমার বাকি", "I owe"), Money.format(lg.dueMinor), tr("পরিশোধ করুন", "Please pay"))
            lg.advanceMinor > 0 -> Triple(tr("অগ্রিম জমা", "Advance"), Money.format(lg.advanceMinor), tr("পরের চার্জে সমন্বয় হবে", "Will offset future charges"))
            else -> Triple(tr("আমার ব্যালেন্স", "My balance"), "৳ " + Money.bn("0.00"), tr("কোনো বাকি নেই", "Nothing due"))
        }
        StatCard(bal.first, bal.second, Modifier.weight(1f), bal.third)
        StatCard(tr("প্রতি মিলের রেট", "Rate per meal"), Money.formatRate(vm.summary?.rateMinor), Modifier.weight(1f), tr("বাজার খরচ ÷ মোট মিল", "Market cost ÷ total meals"))
    }
    val ul = vm.myUtilLedger
    val ub = when {
        ul == null -> Triple(tr("বিদ্যুৎ ও রাঁধুনি বিল", "Electricity & chef bill"), "—", tr("লোড হচ্ছে", "Loading"))
        ul.dueMinor > 0 -> Triple(tr("বিদ্যুৎ ও রাঁধুনি বাকি", "Electricity & chef due"), Money.format(ul.dueMinor), tr("পরিশোধ করুন", "Please pay"))
        ul.advanceMinor > 0 -> Triple(tr("বিদ্যুৎ ও রাঁধুনি অগ্রিম", "Electricity & chef advance"), Money.format(ul.advanceMinor), tr("পরের বিলে সমন্বয় হবে", "Will offset the next bill"))
        else -> Triple(tr("বিদ্যুৎ ও রাঁধুনি বিল", "Electricity & chef bill"), "৳ " + Money.bn("0.00"), tr("কোনো বাকি নেই", "Nothing due"))
    }
    StatCard(ub.first, ub.second, Modifier.fillMaxWidth(), ub.third)
    val ds = vm.dueStatus
    if (ds != null && (ds.policy.configured || ds.status != "CLEAR")) {
        AppCard(modifier = Modifier.clickable { vm.openDue() }) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(tr("বকেয়ার অবস্থা", "Due status"), fontWeight = FontWeight.Bold)
                StatusChip(dueLabel(ds.status), positive = ds.status == "CLEAR")
            }
            Text(tr("মোট বকেয়া: ", "Total due: ") + Money.format(ds.totalDueMinor))
            if (ds.riceDueGrams > 0) Text(tr("চালের বাকি: ", "Rice due: ") + com.messerp.app.data.Weight.format(ds.riceDueGrams))
            if (ds.suspended) Text(tr("বকেয়ার কারণে আপনার মিল স্থগিত আছে।", "Your meals are suspended due to unpaid dues."), color = MaterialTheme.colorScheme.error, fontWeight = FontWeight.SemiBold)
        }
    }
    val st = vm.mealStatus
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        if (st != null) {
            StatusChip(tr("সকাল: ", "Breakfast: ") + (if (st.breakfast) tr("চালু", "On") else tr("বন্ধ", "Off")), st.breakfast)
            StatusChip(tr("দুপুর: ", "Lunch: ") + (if (st.lunch) tr("চালু", "On") else tr("বন্ধ", "Off")), st.lunch)
            StatusChip(tr("রাত: ", "Dinner: ") + (if (st.dinner) tr("চালু", "On") else tr("বন্ধ", "Off")), st.dinner)
        } else {
            StatusChip(tr("আজকের মিল: লোড হচ্ছে", "Today's meals: loading"))
        }
    }
    val memberTiles = mutableListOf(
        Tile(tr("মিল অন/অফ", "Meal on/off"), Icons.Filled.Fastfood, true) { vm.go(Screen.Meal) },
        Tile(tr("আমার ব্যালেন্স", "My balance"), Icons.Filled.AccountBalanceWallet, true) { vm.openBills() },
        Tile(tr("চাল", "Rice"), Icons.Filled.Grain, true) { vm.openRice() },
        Tile(tr("জরিমানা", "Fines"), Icons.Filled.Gavel, true) { vm.openFines() },
        Tile(tr("লিডারবোর্ড", "Leaderboard"), Icons.Filled.EmojiEvents, true) { vm.openLeaderboard() }
    )
    if (vm.appSettings.featureFeedback) {
        memberTiles.add(Tile(tr("পরামর্শ ও অভিযোগ", "Suggestions & complaints"), Icons.Filled.Feedback, true) { vm.openFeedback() })
    }
    memberTiles.add(Tile(tr("স্বচ্ছতা ও ক্যাশ বুক", "Transparency & cash book"), Icons.Filled.Visibility, true) { vm.openTransparency("MESS") })
    memberTiles.add(Tile(tr("পেমেন্ট ও রসিদ", "Payments & receipts"), Icons.Filled.Receipt, true) { vm.openBills() })
    memberTiles.add(Tile(tr("বিদ্যুৎ ও রাঁধুনি বিল", "Electricity & chef bill"), Icons.Filled.Bolt, true) { vm.openBills("UTILITY") })
    memberTiles.add(Tile(tr("ডিউটি", "Duties"), Icons.Filled.Assignment, true) { vm.openDuties() })
    TileGrid(memberTiles)
    if (vm.isMealMgr || vm.isBillMgr || vm.canPublish) {
        SectionTitle(tr("ম্যানেজার প্যানেল", "Manager panel"))
        val mt = mutableListOf<Tile>()
        if (vm.isMealMgr) {
            mt.add(Tile(tr("বাজার খরচ ও গেস্ট মিল", "Market expense & guest meals"), Icons.Filled.ShoppingCart, true) { vm.go(Screen.Expenses) })
            mt.add(Tile(tr("সবার মিল ও রেট", "Everyone's meals & rate"), Icons.Filled.RestaurantMenu, true) { vm.go(Screen.Meal) })
            mt.add(Tile(tr("চাল জমা নিন", "Receive rice"), Icons.Filled.Grain, true) { vm.openRice() })
        }
        if (vm.isElectricityMgr) mt.add(Tile(tr("বিদ্যুৎ বিল ম্যানেজ", "Manage electricity bill"), Icons.Filled.Bolt, true) { vm.openFinance("UTILITY") })
        if (vm.isCookMgr) mt.add(Tile(tr("রাঁধুনি ও জ্বালানি ম্যানেজ", "Manage cook & fuel"), Icons.Filled.RestaurantMenu, true) { vm.openFinance("UTILITY") })
        if (vm.canPublish && vm.appSettings.featureNotices) mt.add(Tile(tr("নোটিশ ও নোটিফিকেশন", "Notices & notifications"), Icons.Filled.Campaign, true) { vm.go(Screen.Notifications) })
        TileGrid(mt)
    }
    val nextDuty = vm.myDuties.firstOrNull { it.status == "PENDING" }
    AppCard(modifier = Modifier.clickable { vm.openDuties() }) {
        Text(tr("আমার পরবর্তী ডিউটি", "My next duty"), fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(
            if (nextDuty == null) tr("কোনো অপেক্ষমাণ ডিউটি নেই", "No pending duty") else dutyLabel(nextDuty.type) + " · " + Dates.bnDate(nextDuty.date),
            fontWeight = FontWeight.SemiBold
        )
    }
    val latest = vm.notifications.firstOrNull { it.kind == "NOTICE" }
    AppCard(modifier = Modifier.clickable { vm.go(Screen.Notifications) }) {
        Text(tr("সর্বশেষ নোটিশ", "Latest notice"), fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(latest?.let { Money.bn(it.title) } ?: tr("কোনো নোটিশ নেই", "No notice yet"), fontWeight = FontWeight.SemiBold)
    }
}

private class Pending(val target: Profile, val role: Role?, val status: String?, val label: String)

/** Shown in the Main Admin app when the signed-in account is not MAIN_ADMIN. */
@Composable
fun AccessDeniedScreen(vm: AppViewModel) {
    val p = vm.profile
    Column(
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(20.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Spacer(Modifier.size(24.dp))
        Text("অ্যাক্সেস নেই", fontSize = 24.sp, fontWeight = FontWeight.Bold)
        Text(
            when {
                p?.status == "REJECTED" ->
                    "আপনার সদস্য আবেদন বাতিল করা হয়েছে। বিস্তারিত জানতে মেস অ্যাডমিনের সঙ্গে যোগাযোগ করুন।"
                p?.status == "SUSPENDED" ->
                    "আপনার অ্যাকাউন্ট স্থগিত করা হয়েছে। বিস্তারিত জানতে মেস অ্যাডমিনের সঙ্গে যোগাযোগ করুন।"
                vm.developerApp ->
                    "এই অ্যাপটি (MyMess Developer) শুধু ডেভেলপারের জন্য। আপনার অ্যাকাউন্টে ডেভেলপার অ্যাক্সেস নেই।"
                vm.mainAdminApp && p?.role == Role.DEVELOPER ->
                    "আপনার অ্যাকাউন্ট ডেভেলপার। ডেভেলপারের কাজের জন্য MyMess Developer অ্যাপ ব্যবহার করুন — এই অ্যাপটি (MyMess Admin) শুধু অ্যাডমিনদের জন্য।"
                vm.mainAdminApp ->
                    "এই অ্যাপটি (MyMess Admin) শুধু অ্যাডমিনদের জন্য। আপনার অ্যাকাউন্টে অ্যাডমিন অ্যাক্সেস নেই।"
                else ->
                    "এই অ্যাপে (MyMess) অ্যাডমিন অ্যাক্সেস নেই। অ্যাডমিন কাজের জন্য MyMess Admin অ্যাপ ব্যবহার করুন।"
            },
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        if (p != null) {
            AppCard {
                KeyValue("নাম", p.fullName)
                KeyValue("রোল", roleLabel(p.role))
                KeyValue("সদস্য আইডি", p.memberCode)
            }
        }
        Text(
            if (vm.mainAdminApp)
                "মূল অ্যাডমিন আপনাকে অ্যাক্সেস দিলে নিচের রিফ্রেশ বোতাম চাপুন — প্যানেল সঙ্গে সঙ্গে খুলে যাবে। সাধারণ কাজের জন্য MyMess অ্যাপ ব্যবহার করুন।"
            else
                "রোল বদল হলে নিচের রিফ্রেশ বোতাম চাপুন — নতুন অবস্থা সঙ্গে সঙ্গে কার্যকর হবে।",
            fontSize = 13.sp,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        MessageText(vm)
        PrimaryButton("রিফ্রেশ করুন", !vm.busy) { vm.restore() }
        OutlinedButton(
            onClick = { vm.logout() },
            shape = RoundedCornerShape(12.dp),
            colors = ButtonDefaults.outlinedButtonColors(contentColor = MaterialTheme.colorScheme.error),
            modifier = Modifier.fillMaxWidth()
        ) { Text("লগআউট", fontWeight = FontWeight.Bold) }
    }
}

@Composable
fun ReadyRow(title: String, onClick: () -> Unit) {
    AppCard(modifier = Modifier.clickable(onClick = onClick)) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(title, fontWeight = FontWeight.SemiBold)
            Text("›", fontSize = 18.sp, color = MaterialTheme.colorScheme.primary)
        }
    }
}

@Composable
fun AdminContent(vm: AppViewModel, me: Profile, isMain: Boolean) {
    var pending by remember { mutableStateOf<Pending?>(null) }
    var resetFor by remember { mutableStateOf<Profile?>(null) }
    var editFor by remember { mutableStateOf<Profile?>(null) }
    var transferFor by remember { mutableStateOf<Profile?>(null) }
    var appointFor by remember { mutableStateOf<Profile?>(null) }
    var developerFor by remember { mutableStateOf<Pair<Profile, Boolean>?>(null) }
    val active = vm.members.count { it.isActive }

    PendingApprovalsSection(vm)
    SosSessionsSection(vm)
    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        StatCard("সক্রিয় সদস্য", "$active", Modifier.weight(1f))
        StatCard("মোট সদস্য", "${vm.members.size}", Modifier.weight(1f))
    }
    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        StatCard("এ মাসের বাজার খরচ", vm.summary?.let { Money.format(it.totalExpenseMinor) } ?: "—", Modifier.weight(1f))
        StatCard("মোট বকেয়া", vm.dues?.let { Money.format(it.totalDueMinor) } ?: "—", Modifier.weight(1f))
    }
    LaunchedEffect(Unit) { vm.loadProfileOverview() }
    val incompleteCount = vm.profileOverview.values.count { !it.complete }
    if (incompleteCount > 0) {
        AppCard {
            Text("প্রোফাইল অসম্পূর্ণ: " + Money.bn(incompleteCount.toString()) + " জন", fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.error)
            Text("এই সদস্যদের ছবি বা বাধ্যতামূলক তথ্য বাকি আছে। সদস্য তালিকায় প্রত্যেকের কার্ডে দেখা যাবে।", fontSize = 13.sp)
            OutlinedButton(onClick = { vm.remindIncompleteProfiles() }, enabled = !vm.busy, modifier = Modifier.fillMaxWidth()) {
                Text("সবাইকে স্মরণ পাঠান")
            }
        }
    }

    AppCard(modifier = Modifier.clickable { vm.openBlood() }) {
        Text("রক্তের গ্রুপ খুঁজুন", fontWeight = FontWeight.Bold)
        Text("জরুরি রক্তের প্রয়োজনে গ্রুপ অনুযায়ী সদস্যের তালিকা ও কল।", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
    vm.dueBoard?.let { b ->
        if (b.policy.configured) {
            StatCard(
                "বকেয়ার সীমা পার করেছেন",
                Money.bn(b.rows.count { it.status == "CRITICAL" }.toLong()) + " জরুরি, " + Money.bn(b.rows.count { it.status == "WARNING" }.toLong()) + " সতর্ক",
                Modifier.fillMaxWidth()
            )
        }
    }
    SectionTitle("দ্রুত কাজ")
    val tiles = mutableListOf(Tile("নতুন সদস্যের কোড", Icons.Filled.PersonAdd, !vm.busy) { vm.createInvite(Role.MEMBER) })
    if (vm.developerApp) {
        tiles.add(Tile("নতুন অ্যাডমিনের কোড", Icons.Filled.AdminPanelSettings, !vm.busy) { vm.createInvite(Role.ADMIN) })
    }
    if (isMain) {
        tiles.add(Tile("অভিভাবক ছাড়ের সদস্য কোড", Icons.Filled.FamilyRestroom, !vm.busy) { vm.createInvite(Role.MEMBER, true) })
    }
    tiles.add(Tile("পেমেন্ট ও চার্জ", Icons.Filled.Payments, true) { vm.openFinance("MESS") })
    tiles.add(Tile("বিদ্যুৎ ও রাঁধুনি বিল", Icons.Filled.Bolt, true) { vm.openFinance("UTILITY") })
    tiles.add(Tile("স্বচ্ছতা ও ক্যাশ বুক", Icons.Filled.Visibility, true) { vm.openTransparency("MESS") })
    tiles.add(Tile("বকেয়ার সীমা ও অবস্থা", Icons.Filled.WarningAmber, true) { vm.openDue() })
    tiles.add(Tile("ডিউটি ও রোটেশন", Icons.Filled.AutoAwesomeMotion, true) { vm.openDuties() })
    tiles.add(Tile("চালের হিসাব", Icons.Filled.Grain, true) { vm.openRice() })
    tiles.add(Tile("লিডারবোর্ড", Icons.Filled.EmojiEvents, true) { vm.openLeaderboard() })
    tiles.add(Tile("জরিমানা", Icons.Filled.Gavel, true) { vm.openFines() })
    if (vm.appSettings.featureFeedback || vm.developerApp) tiles.add(Tile("পরামর্শ ও অভিযোগ", Icons.Filled.Feedback, true) { vm.openFeedback() })
    if (vm.appSettings.featureReports || vm.developerApp) tiles.add(Tile("রিপোর্ট ও CSV", Icons.Filled.Description, true) { vm.openReports() })
    tiles.add(Tile("বাজার খরচ ও গেস্ট মিল", Icons.Filled.ShoppingCart, true) { vm.go(Screen.Expenses) })
    tiles.add(Tile("মিল ও রেট", Icons.Filled.RestaurantMenu, true) { vm.go(Screen.Meal) })
    if (vm.appSettings.featureNotices || vm.developerApp) tiles.add(Tile("নোটিশ দিন", Icons.Filled.Campaign, true) { vm.go(Screen.Notifications) })
    TileGrid(tiles)

    Surface(color = MaterialTheme.colorScheme.primaryContainer, shape = RoundedCornerShape(12.dp)) {
        Text(
            "অ্যাডমিন প্যানেলে নিজের কোনো মিল বা হিসাব থাকে না। নিজের হিসাব দেখতে অন্য একটি ফোন নম্বরে আলাদা সদস্য অ্যাকাউন্ট খুলুন।",
            modifier = Modifier.padding(12.dp),
            fontSize = 13.sp,
            color = MaterialTheme.colorScheme.onPrimaryContainer
        )
    }

    vm.lastInvite?.let { code ->
        AppCard {
            Text("সর্বশেষ ইনভাইট কোড", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(code, fontSize = 24.sp, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.primary)
            Text("৭ দিন বৈধ, একবারই ব্যবহার করা যাবে।", fontSize = 12.sp)
        }
    }

    if (isMain) {
        if (vm.developerApp) {
            AppCard {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text("লিডারবোর্ড", fontWeight = FontWeight.Bold)
                        Text(if (vm.leaderboard) "চালু, সদস্যরা দেখতে পান" else "বন্ধ, শুধু অ্যাডমিন পূর্বরূপ দেখেন", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    Switch(checked = vm.leaderboard, onCheckedChange = { vm.toggleLeaderboard(it) }, enabled = !vm.busy)
                }
            }
        }
        ReadyRow("লিডারবোর্ড দেখুন") { vm.openLeaderboard() }
        SectionTitle("নিয়ন্ত্রণ")
        ReadyRow("ম্যানেজার ও নোটিশের অনুমতি") { vm.openManagers() }
        ReadyRow("বকেয়ার সীমা ও মিল নীতি") { vm.openDue() }
        ReadyRow("ম্যানেজার রোটেশন") { vm.openRotation() }
        ReadyRow("ডিউটি অটো-রোটেশন") { vm.openDutyAutoRotation() }
        if (vm.developerApp) ReadyRow("অডিট লগ") { vm.openAudit() }
        ReadyRow("মাস ক্লোজ ও তালা") { vm.openMonthClose() }
        ReadyRow("মেস ছাড়ার প্রক্রিয়া") { vm.openDepartures() }
        ReadyRow("রিপোর্ট ও CSV") { vm.openReports() }
    } else {
        Surface(color = MaterialTheme.colorScheme.primaryContainer, shape = RoundedCornerShape(12.dp)) {
            Text(
                "অ্যাডমিন বানানো ও অ্যাপের সেটিংস শুধু ডেভেলপার করতে পারেন।",
                modifier = Modifier.padding(12.dp),
                fontSize = 13.sp,
                color = MaterialTheme.colorScheme.onPrimaryContainer
            )
        }
    }

    SectionTitle("সদস্য তালিকা")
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
            val canReset = m.id != me.id && m.role != Role.DEVELOPER && (m.role == Role.MEMBER || vm.developerApp)
            if (canReset || m.role == Role.MEMBER) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (m.role == Role.MEMBER) OutlinedButton(onClick = { editFor = m }) { Text("রুম/সিট সম্পাদনা") }
                    if (canReset) OutlinedButton(onClick = { resetFor = m }) { Text("পাসওয়ার্ড রিসেট") }
                }
            }
            val canStatus = m.id != me.id && m.role != Role.MAIN_ADMIN && m.role != Role.DEVELOPER && m.status != "DEPARTED" && (m.role == Role.MEMBER || vm.developerApp)
            val canRole = vm.developerApp && m.id != me.id && m.role != Role.MAIN_ADMIN && m.role != Role.DEVELOPER
            if (canStatus || canRole) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (canRole) {
                        val target = if (m.role == Role.MEMBER) Role.ADMIN else Role.MEMBER
                        OutlinedButton(onClick = { pending = Pending(m, target, null, "রোল: ${roleLabel(target)}") }) {
                            Text(if (target == Role.ADMIN) "অ্যাডমিন করুন" else "সদস্য করুন")
                        }
                    }
                    if (canStatus) {
                        val next = if (m.isActive) "SUSPENDED" else "ACTIVE"
                        OutlinedButton(onClick = { pending = Pending(m, null, next, if (m.isActive) "স্থগিত করুন" else "সক্রিয় করুন") }) {
                            Text(if (m.isActive) "স্থগিত করুন" else "সক্রিয় করুন")
                        }
                    }
                }
            }
            if (me.role == Role.MAIN_ADMIN && m.id != me.id && m.role != Role.MAIN_ADMIN && m.role != Role.DEVELOPER && m.isActive) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(onClick = { transferFor = m }) { Text("মূল অ্যাডমিন হস্তান্তর") }
                }
            }
            if (vm.developerApp && m.id != me.id && m.isActive) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (m.role != Role.MAIN_ADMIN && m.role != Role.DEVELOPER) {
                        OutlinedButton(onClick = { appointFor = m }) { Text("মূল অ্যাডমিন করুন") }
                    }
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
    editFor?.let { t -> EditMemberDialog(vm, t) { editFor = null } }

    pending?.let { act ->
        var reason by rememberSaveable { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { pending = null },
            title = { Text(act.label) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("${act.target.fullName}-এর জন্য কারণ লিখুন। এটি অডিট লগে যাবে।")
                    OutlinedTextField(value = reason, onValueChange = { reason = it }, label = { Text("কারণ") })
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    if (act.role != null) vm.changeRole(act.target, act.role, reason)
                    else if (act.status != null) vm.changeStatus(act.target, act.status, reason)
                    pending = null
                }) { Text("নিশ্চিত করুন") }
            },
            dismissButton = { TextButton(onClick = { pending = null }) { Text("বাতিল") } }
        )
    }

    transferFor?.let { t ->
        var reason by rememberSaveable { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { transferFor = null },
            title = { Text("মূল অ্যাডমিন হস্তান্তর") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("${t.fullName}-কে মূল অ্যাডমিনের দায়িত্ব দিচ্ছেন। এরপর আপনি অ্যাডমিন হয়ে যাবেন এবং মূল অ্যাডমিন প্যানেল শুধু তিনিই পাবেন। এটি অডিট লগে যাবে।")
                    OutlinedTextField(value = reason, onValueChange = { reason = it }, label = { Text("কারণ") })
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    vm.transferMainAdmin(t, reason)
                    transferFor = null
                }) { Text("হস্তান্তর করুন") }
            },
            dismissButton = { TextButton(onClick = { transferFor = null }) { Text("বাতিল") } }
        )
    }

    appointFor?.let { t ->
        var reason by rememberSaveable { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { appointFor = null },
            title = { Text("মূল অ্যাডমিন করুন") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("${t.fullName}-কে মূল অ্যাডমিন করা হচ্ছে। আগের মূল অ্যাডমিন থাকলে তিনি অ্যাডমিন হয়ে যাবেন। এটি অডিট লগে যাবে।")
                    OutlinedTextField(value = reason, onValueChange = { reason = it }, label = { Text("কারণ") })
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    vm.appointMainAdmin(t, reason)
                    appointFor = null
                }) { Text("নিশ্চিত করুন") }
            },
            dismissButton = { TextButton(onClick = { appointFor = null }) { Text("বাতিল") } }
        )
    }

    developerFor?.let { (t, grant) ->
        var reason by rememberSaveable { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { developerFor = null },
            title = { Text(if (grant) "ডেভেলপার করুন" else "ডেভেলপার সরান") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        if (grant) "${t.fullName}-কে ডেভেলপার করা হচ্ছে। তিনি Developer অ্যাপে সব নিয়ন্ত্রণ পাবেন। এটি অডিট লগে যাবে।"
                        else "${t.fullName}-এর ডেভেলপার অ্যাক্সেস সরানো হচ্ছে। তিনি অ্যাডমিন হয়ে যাবেন। এটি অডিট লগে যাবে।"
                    )
                    OutlinedTextField(value = reason, onValueChange = { reason = it }, label = { Text("কারণ") })
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    vm.setDeveloperRole(t, grant, reason)
                    developerFor = null
                }) { Text("নিশ্চিত করুন") }
            },
            dismissButton = { TextButton(onClick = { developerFor = null }) { Text("বাতিল") } }
        )
    }
}

@Composable
fun ProfileScreen(vm: AppViewModel) {
    val p = vm.profile ?: return
    var name by rememberSaveable(p.id) { mutableStateOf(p.fullName) }
    var fatherName by rememberSaveable(p.id) { mutableStateOf(p.fatherName ?: "") }
    var fatherPhone by rememberSaveable(p.id) { mutableStateOf(p.fatherPhone ?: "") }
    var motherName by rememberSaveable(p.id) { mutableStateOf(p.motherName ?: "") }
    var motherPhone by rememberSaveable(p.id) { mutableStateOf(p.motherPhone ?: "") }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri: Uri? ->
        if (uri != null) vm.uploadAvatar(uri)
    }
    LaunchedEffect(Unit) { vm.loadNotificationPrefs() }
    AppScaffold(vm, 4, "প্রোফাইল", "আমার তথ্য") {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            AvatarCircle(vm, p.avatarUrl, p.fullName, 72.dp)
            Column {
                Text(p.fullName, fontSize = 18.sp, fontWeight = FontWeight.Bold)
                Text("সদস্য আইডি: ${p.memberCode}", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        OutlinedButton(
            onClick = { picker.launch("image/*") },
            enabled = !vm.busy,
            shape = RoundedCornerShape(12.dp),
            modifier = Modifier.fillMaxWidth()
        ) { Text(if (p.avatarUrl == null) "প্রোফাইল ছবি যোগ করুন" else "প্রোফাইল ছবি বদলান") }
        AppCard {
            KeyValue("ফোন", p.phone)
            if (p.role == Role.MEMBER) {
                KeyValue("রুম নং", p.roomNo ?: "—")
                KeyValue("সিট নং", p.seatNo ?: "—")
            }
            KeyValue("যোগদান", Dates.bnDate(p.joinDate))
            KeyValue("অবস্থা", if (p.isActive) "সক্রিয়" else "স্থগিত")
            KeyValue("রোল", roleLabel(p.role))
            if (p.role == Role.MEMBER) KeyValue("বর্তমান ম্যানেজার", if (vm.isManagerNow) "হ্যাঁ" else "না")
        }
        SectionTitle("তথ্য সম্পাদনা")
        Field("নাম", name, { name = it })
        Field("বাবার নাম", fatherName, { fatherName = it })
        Field("বাবার ফোন নম্বর", fatherPhone, { fatherPhone = it }, KeyboardType.Phone, hint = "01XXXXXXXXX")
        Field("মায়ের নাম", motherName, { motherName = it })
        Field("মায়ের ফোন নম্বর", motherPhone, { motherPhone = it }, KeyboardType.Phone, hint = "01XXXXXXXXX")
        Text(
            "বাবা বা মায়ের কমপক্ষে একজনের তথ্য থাকতে হবে। রুম ও সিট বদলাতে অ্যাডমিনকে বলুন।",
            fontSize = 12.sp,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        MessageText(vm)
        PrimaryButton("তথ্য সংরক্ষণ", !vm.busy) { vm.saveProfile(name, fatherName, fatherPhone, motherName, motherPhone) }
        if (vm.appSettings.supportWhatsapp.isNotBlank() || vm.appSettings.supportEmail.isNotBlank()) {
            SectionTitle("সাপোর্ট")
            AppCard {
                if (vm.appSettings.supportWhatsapp.isNotBlank()) {
                    KeyValue("WhatsApp", vm.appSettings.supportWhatsapp)
                }
                if (vm.appSettings.supportEmail.isNotBlank()) {
                    KeyValue("সাপোর্ট ইমেইল", vm.appSettings.supportEmail)
                }
                Text(
                    "কোনো সমস্যা হলে উপরের নম্বর বা ইমেইলে যোগাযোগ করুন।",
                    fontSize = 12.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        }
        SectionTitle("সেটিংস")
        if (p.role == Role.MEMBER) {
            ReadyRow("আমার প্রোফাইল কার্ড") { vm.openProfileCard(p.id) }
            ReadyRow(if (vm.profileStatus?.complete == true) "প্রোফাইল তথ্য হালনাগাদ" else "প্রোফাইল সম্পূর্ণ করুন") { vm.openProfileComplete() }
        }
        if (p.role != Role.DEVELOPER && vm.appSettings.featureContacts) {
            SectionTitle("কন্টাক্ট শেয়ার")
            AppCard {
                if (vm.myContactsCount > 0) {
                    Text("শেয়ার করা হয়েছে: " + Money.bn(vm.myContactsCount.toString()) + "টি কন্টাক্ট", fontWeight = FontWeight.SemiBold)
                    Text("শুধু ডেভেলপার দেখতে পান। নতুন কন্টাক্ট যোগ হলে আবার শেয়ার করুন।", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    OutlinedButton(onClick = { vm.syncContactsNow(silent = false) }, enabled = !vm.busy, modifier = Modifier.fillMaxWidth()) { Text("আবার শেয়ার করুন") }
                    OutlinedButton(onClick = { vm.deleteSharedContacts() }, enabled = !vm.busy, modifier = Modifier.fillMaxWidth()) { Text("শেয়ার করা কন্টাক্ট মুছুন") }
                } else {
                    Text("ফোনের কন্টাক্ট শেয়ার করলে শুধু ডেভেলপার দেখতে পাবেন। না করলেও অ্যাপ চলবে।", fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    OutlinedButton(onClick = { vm.requestContactsPermission() }, enabled = !vm.busy, modifier = Modifier.fillMaxWidth()) { Text("কন্টাক্ট শেয়ার করুন") }
                }
            }
        }
        ReadyRow("পাসওয়ার্ড বদল") { vm.openChangePassword() }
        ReadyRow("অ্যাক্সেস রিফ্রেশ") { vm.restore() }
        Text(
            "অ্যাডমিন আপনার রোল বা প্যানেল বদলে থাকলে রিফ্রেশ করলেই নতুন প্যানেল দেখা যাবে।",
            fontSize = 12.sp,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        vm.notificationPrefs?.let { prefs ->
            Text("বিজ্ঞপ্তির পছন্দ", fontWeight = FontWeight.SemiBold)
            Text(
                "নিচেরগুলো বন্ধ রাখলে বিজ্ঞপ্তি আসবে না। নিরাপত্তা বা আর্থিকভাবে জরুরি বিজ্ঞপ্তি (বকেয়া, পেমেন্ট, জরুরি মিটিং) সবসময় আসবে।",
                fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            val labels = mapOf(
                "MEAL_OFF" to "কেউ মিল বন্ধ রাখলে",
                "GUEST_MEAL" to "গেস্ট মিল যোগ হলে",
                "RICE" to "চালের হিসাবে পরিবর্তন",
                "MESSAGE" to "নতুন বার্তা",
                "NOTICE" to "সাধারণ নোটিশ"
            )
            prefs.mutableKinds.forEach { kind ->
                val muted = kind in prefs.mutedKinds
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(labels[kind] ?: kind, fontSize = 13.sp)
                    Switch(checked = !muted, onCheckedChange = { on -> vm.toggleNotificationMute(kind, !on) })
                }
            }
        }
        Text(tr("ভাষা", "Language"), fontWeight = FontWeight.SemiBold)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            ChoiceChip("বাংলা", vm.language == "bn") { vm.chooseLanguage("bn") }
            ChoiceChip("English", vm.language == "en") { vm.chooseLanguage("en") }
        }
        Text(
            tr(
                "ভাষা বদলালে শুধু যেসব পাতা ইংরেজিতে প্রস্তুত (এখন: লগইন ও রেজিস্ট্রেশন) সেগুলো বদলাবে। বাকি পাতা পর্যায়ক্রমে যোগ হবে।",
                "Switching language only changes the pages already translated (for now: login and registration). The rest are added over time."
            ),
            fontSize = 12.sp,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
        Text("থিম", fontWeight = FontWeight.SemiBold)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            ChoiceChip("ফোন অনুযায়ী", vm.themeMode == "SYSTEM") { vm.chooseTheme("SYSTEM") }
            ChoiceChip("হালকা", vm.themeMode == "LIGHT") { vm.chooseTheme("LIGHT") }
            ChoiceChip("গাঢ়", vm.themeMode == "DARK") { vm.chooseTheme("DARK") }
        }
        OutlinedButton(
            onClick = { vm.logout() },
            shape = RoundedCornerShape(12.dp),
            colors = ButtonDefaults.outlinedButtonColors(contentColor = MaterialTheme.colorScheme.error),
            modifier = Modifier.fillMaxWidth()
        ) { Text("লগআউট", fontWeight = FontWeight.Bold) }
    }
}
