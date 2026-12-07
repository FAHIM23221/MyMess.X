package com.messerp.app.ui

import android.app.DatePickerDialog
import android.app.TimePickerDialog
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.messerp.app.data.Dates
import com.messerp.app.data.Money
import com.messerp.app.data.Role

@Composable
private fun slotLabel(slot: String) = when (slot) {
    "breakfast" -> tr("সকাল", "Breakfast")
    "lunch" -> tr("দুপুর", "Lunch")
    else -> tr("রাত", "Dinner")
}

@Composable
private fun categoryLabel(c: String) = when (c) {
    "MARKET" -> tr("বাজার", "Market")
    "RICE" -> tr("চাল", "Rice")
    "GAS" -> tr("গ্যাস", "Gas")
    "ELECTRICITY" -> tr("বিদ্যুৎ", "Electricity")
    "CHEF" -> tr("রাঁধুনি", "Chef")
    "WIFI" -> tr("ওয়াই-ফাই", "Wi-Fi")
    "WATER" -> tr("পানি", "Water")
    "REPAIR" -> tr("মেরামত", "Repair")
    "CLEANING" -> tr("পরিষ্কার", "Cleaning")
    else -> tr("অন্যান্য", "Other")
}

private val CATEGORIES = listOf("MARKET", "RICE", "WIFI", "WATER", "REPAIR", "CLEANING", "OTHER")

@Composable
fun ReasonDialog(title: String, onConfirm: (String) -> Unit, onDismiss: () -> Unit) {
    var reason by rememberSaveable { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = {
            OutlinedTextField(value = reason, onValueChange = { reason = it }, label = { Text(tr("কারণ (কমপক্ষে ৩ অক্ষর)", "Reason (at least 3 characters)")) })
        },
        confirmButton = { TextButton(onClick = { onConfirm(reason) }) { Text(tr("নিশ্চিত করুন", "Confirm")) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text(tr("বাতিল", "Cancel")) } }
    )
}

@Composable
fun DateField(label: String, value: String, onPick: (String) -> Unit) {
    val context = LocalContext.current
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(label, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        OutlinedButton(
            onClick = {
                val p = if (value.isBlank()) listOf(2000, 1, 1) else value.split("-").map { it.toIntOrNull() ?: 1 }
                DatePickerDialog(context, { _, y, m, d -> onPick(Dates.format(y, m + 1, d)) }, p[0], p[1] - 1, p[2]).show()
            },
            shape = RoundedCornerShape(12.dp),
            modifier = Modifier.fillMaxWidth()
        ) { Text(if (value.isBlank()) "তারিখ বেছে নিন" else Dates.bnDate(value)) }
    }
}

@Composable
fun DateTimeField(label: String, value: String, onPick: (String) -> Unit) {
    val context = LocalContext.current
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(label, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
        OutlinedButton(
            onClick = {
                val parts = value.split(" ")
                val d = parts[0].split("-").map { it.toIntOrNull() ?: 1 }
                val t = parts.getOrElse(1) { "00:00" }.split(":").map { it.toIntOrNull() ?: 0 }
                DatePickerDialog(context, { _, y, m, day ->
                    val newDate = Dates.format(y, m + 1, day)
                    TimePickerDialog(context, { _, h, min ->
                        onPick(newDate + " " + String.format("%02d:%02d", h, min))
                    }, t[0], t[1], true).show()
                }, d[0], d[1] - 1, d[2]).show()
            },
            shape = RoundedCornerShape(12.dp),
            modifier = Modifier.fillMaxWidth()
        ) { Text(Dates.bnDate(value.split(" ")[0]) + ", " + value.split(" ").getOrElse(1) { "00:00" }) }
    }
}

@Composable
fun SlotCheck(label: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Checkbox(checked = checked, onCheckedChange = onChange)
        Text(label)
    }
}

@Composable
fun MealScreen(vm: AppViewModel) {
    val p = vm.uiProfile ?: return
    val isAdmin = p.role != Role.MEMBER
    val status = vm.mealStatus
    val summary = vm.summary
    val today = status?.today ?: Dates.todayDhaka()
    var from by rememberSaveable(vm.formVersion) { mutableStateOf(today) }
    var to by rememberSaveable(vm.formVersion) { mutableStateOf(today) }
    var b by rememberSaveable(vm.formVersion) { mutableStateOf(true) }
    var l by rememberSaveable(vm.formVersion) { mutableStateOf(true) }
    var d by rememberSaveable(vm.formVersion) { mutableStateOf(true) }
    var reason by rememberSaveable(vm.formVersion) { mutableStateOf("") }

    LaunchedEffect(Unit) { vm.loadMeal() }

    AppScaffold(vm, 1, tr("মিল ও রেট", "Meals & rate"), tr("এ মাসের হিসাব", "This month's figures")) {
        MessageText(vm)
        AppCard {
            Text(tr("প্রতি মিলের রেট", "Rate per meal"), fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(
                Money.formatRate(summary?.rateMinor),
                fontSize = 28.sp,
                fontWeight = FontWeight.Bold,
                color = MaterialTheme.colorScheme.primary
            )
            if (summary != null) {
                Text(
                    tr("মোট বাজার খরচ ", "Total market expense ") + Money.format(summary.totalExpenseMinor) +
                        tr(" ÷ মোট মিল ", " ÷ total meals ") + Money.bn(summary.totalMeals),
                    fontSize = 13.sp
                )
                Text(
                    tr("${Dates.bnDate(summary.monthStart)} থেকে ${Dates.bnDate(summary.through)} পর্যন্ত", "${Dates.bnDate(summary.monthStart)} to ${Dates.bnDate(summary.through)}"),
                    fontSize = 12.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
        }

        if (!isAdmin) {
            val mine = summary?.members?.firstOrNull { it.id == p.id }
            if (mine != null) {
                AppCard {
                    Text(tr("আমার হিসাব (এ মাস)", "My figures (this month)"), fontWeight = FontWeight.Bold)
                    KeyValue(tr("মোট মিল (গেস্টসহ)", "Total meals (incl. guests)"), Money.bn(mine.meals))
                    KeyValue(tr("গেস্ট মিল", "Guest meals"), Money.bn(mine.guestMeals))
                    KeyValue(tr("মিলের খরচ", "Meal cost"), Money.format(mine.costMinor))
                }
            }
        }
        if ((isAdmin || vm.isMealMgr) && summary != null) {
            SectionTitle(tr("সদস্যদের মিল ও খরচ", "Members' meals & cost"))
            summary.members.forEach { m ->
                AppCard {
                    Text("${m.name} (${m.code})", fontWeight = FontWeight.Bold)
                    KeyValue(tr("মিল (গেস্ট ${Money.bn(m.guestMeals)})", "Meals (guests ${Money.bn(m.guestMeals)})"), Money.bn(m.meals))
                    KeyValue(tr("খরচ", "Cost"), Money.format(m.costMinor))
                }
            }
        }

        if (!isAdmin) {
        SectionTitle(tr("আজকের মিল", "Today's meals"))
        if (status != null) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                StatusChip(tr("সকাল: ", "Breakfast: ") + (if (status.breakfast) tr("চালু", "On") else tr("বন্ধ", "Off")), status.breakfast)
                StatusChip(tr("দুপুর: ", "Lunch: ") + (if (status.lunch) tr("চালু", "On") else tr("বন্ধ", "Off")), status.lunch)
                StatusChip(tr("রাত: ", "Dinner: ") + (if (status.dinner) tr("চালু", "On") else tr("বন্ধ", "Off")), status.dinner)
            }
        }
        if (status != null && status.suspended) {
            Text(
                tr(
                    "বকেয়ার কারণে আপনার মিল স্থগিত আছে। বকেয়া কমলে বা অ্যাডমিন ছাড় দিলে চালু হবে।",
                    "Your meals are suspended due to unpaid dues. They'll resume once the due is cleared or an admin grants an exception."
                ),
                color = MaterialTheme.colorScheme.error,
                fontWeight = FontWeight.SemiBold
            )
        }
        Text(
            tr(
                "ডিফল্টে সব বেলা চালু থাকে। বন্ধ করলে ওই বেলা মিলের সংখ্যা থেকে বাদ যায় এবং শেষ তারিখের পর নিজে চালু হয়।",
                "By default every meal is on. Turning one off removes it from your meal count, and it switches back on by itself after the end date."
            ),
            fontSize = 12.sp,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )

        SectionTitle(tr("আমার বন্ধের তালিকা", "My off periods"))
        if (status == null || status.periods.isEmpty()) {
            Text(tr("কোনো বন্ধ নেই।", "No meals are turned off."), color = MaterialTheme.colorScheme.onSurfaceVariant)
        } else {
            status.periods.forEach { o ->
                AppCard {
                    Text(tr("${Dates.bnDate(o.from)} থেকে ${Dates.bnDate(o.to)}", "${Dates.bnDate(o.from)} to ${Dates.bnDate(o.to)}"), fontWeight = FontWeight.Bold)
                    val slots = listOfNotNull(
                        if (o.breakfast) tr("সকাল", "Breakfast") else null,
                        if (o.lunch) tr("দুপুর", "Lunch") else null,
                        if (o.dinner) tr("রাত", "Dinner") else null
                    ).joinToString(", ")
                    Text(tr("বন্ধ: ", "Off: ") + slots, fontSize = 13.sp)
                    if (!o.reason.isNullOrBlank()) Text(tr("কারণ: ", "Reason: ") + o.reason, fontSize = 12.sp)
                    OutlinedButton(onClick = { vm.cancelOff(o.id) }, enabled = !vm.busy) {
                        Text(if (o.from > today) tr("বাতিল করুন", "Cancel") else tr("আজ থেকে চালু করুন", "Turn on from today"))
                    }
                }
            }
        }

        SectionTitle(tr("মিল বন্ধ করুন", "Turn off a meal"))
        AppCard {
            DateField(tr("শুরুর তারিখ", "Start date"), from) { from = it }
            DateField(tr("শেষ তারিখ (এই দিন পর্যন্ত বন্ধ)", "End date (off through this day)"), to) { to = it }
            Row(verticalAlignment = Alignment.CenterVertically) {
                SlotCheck(tr("সকাল", "Breakfast"), b) { b = it }
                SlotCheck(tr("দুপুর", "Lunch"), l) { l = it }
                SlotCheck(tr("রাত", "Dinner"), d) { d = it }
            }
            Field(tr("কারণ (ঐচ্ছিক)", "Reason (optional)"), reason, { reason = it })
            PrimaryButton(tr("মিল বন্ধের অনুরোধ", "Request meal off"), !vm.busy) { vm.createOff(from, to, b, l, d, reason) }
        }
        }
    }
}

@Composable
fun ExpensesScreen(vm: AppViewModel) {
    val p = vm.uiProfile ?: return
    if (p.role == Role.MEMBER && !vm.isMealMgr) return
    val today = vm.mealStatus?.today ?: Dates.todayDhaka()
    var category by rememberSaveable(vm.formVersion) { mutableStateOf("MARKET") }
    var amount by rememberSaveable(vm.formVersion) { mutableStateOf("") }
    var date by rememberSaveable(vm.formVersion) { mutableStateOf(today) }
    var desc by rememberSaveable(vm.formVersion) { mutableStateOf("") }
    var guestMember by rememberSaveable(vm.formVersion) { mutableStateOf("") }
    var guestSlot by rememberSaveable(vm.formVersion) { mutableStateOf("lunch") }
    var guestCount by rememberSaveable(vm.formVersion) { mutableStateOf("1") }
    var guestDate by rememberSaveable(vm.formVersion) { mutableStateOf(today) }
    var voidExpenseId by rememberSaveable { mutableStateOf<String?>(null) }
    var voidGuestId by rememberSaveable { mutableStateOf<String?>(null) }

    LaunchedEffect(Unit) { vm.loadExpenses() }

    AppScaffold(vm, 1, tr("বাজার খরচ ও গেস্ট মিল", "Market expense & guest meals"), tr("অ্যাডমিন", "Admin")) {
        MessageText(vm)
        vm.summary?.let {
            StatCard(tr("এ মাসের বাজার খরচ (মিল রেটে ধরা)", "This month's market expense (used for the meal rate)"), Money.format(it.totalExpenseMinor), Modifier.fillMaxWidth())
        }

        SectionTitle(tr("খরচ যোগ করুন", "Add an expense"))
        AppCard {
            Text(tr("বিভাগ", "Category"), fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            CATEGORIES.chunked(3).forEach { row ->
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(vertical = 2.dp)) {
                    row.forEach { c -> ChoiceChip(categoryLabel(c), category == c) { category = c } }
                }
            }
            if (category != "MARKET") {
                Text(tr("মিল রেটে শুধু 'বাজার' বিভাগের খরচ ধরা হয়।", "Only 'Market' expenses count toward the meal rate."), fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Field(tr("পরিমাণ (টাকা)", "Amount (taka)"), amount, { amount = it }, KeyboardType.Decimal, hint = "0.00")
            DateField(tr("তারিখ", "Date"), date) { date = it }
            Field(tr("বিবরণ", "Description"), desc, { desc = it })
            PrimaryButton(tr("খরচ সংরক্ষণ", "Save expense"), !vm.busy) { vm.addExpense(date, category, amount, desc) }
            Text(
                tr(
                    "সংরক্ষণের পর সম্পাদনা নেই। ভুল হলে বাতিল করে নতুন এন্ট্রি দিন, বাতিলের কারণ রেকর্ডে থাকবে।",
                    "Once saved, an entry can't be edited. If it's wrong, void it and add a new one — the void reason stays on record."
                ),
                fontSize = 12.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }

        SectionTitle(tr("এ মাসের খরচের তালিকা", "This month's expenses"))
        if (vm.expenses.isEmpty()) Text(tr("এখনো কোনো খরচ নেই।", "No expenses yet."), color = MaterialTheme.colorScheme.onSurfaceVariant)
        vm.expenses.filter { it.category != "ELECTRICITY" && it.category != "CHEF" }.forEach { e ->
            AppCard {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    StatusChip(categoryLabel(e.category), positive = !e.voided)
                    Text(Dates.bnDate(e.date), fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Text(e.description, fontWeight = FontWeight.SemiBold)
                Text(
                    if (e.voided) tr("বাতিল: ", "Voided: ") + Money.format(e.amountMinor) else Money.format(e.amountMinor),
                    fontWeight = FontWeight.Bold,
                    color = if (e.voided) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.onSurface
                )
                if (e.voided) {
                    Text(tr("কারণ: ", "Reason: ") + (e.voidReason ?: "—"), fontSize = 12.sp)
                } else {
                    OutlinedButton(onClick = { voidExpenseId = e.id }, enabled = !vm.busy) { Text(tr("বাতিল করুন", "Void")) }
                }
            }
        }

        SectionTitle(tr("গেস্ট মিল যোগ", "Add a guest meal"))
        AppCard {
            Text(tr("কার গেস্ট", "Whose guest"), fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            (vm.summary?.members ?: emptyList()).chunked(2).forEach { row ->
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.padding(vertical = 2.dp)) {
                    row.forEach { m -> ChoiceChip(m.name, guestMember == m.id) { guestMember = m.id } }
                }
            }
            Text(tr("বেলা", "Meal"), fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                listOf("breakfast", "lunch", "dinner").forEach { s -> ChoiceChip(slotLabel(s), guestSlot == s) { guestSlot = s } }
            }
            Field(tr("গেস্ট সংখ্যা", "Guest count"), guestCount, { guestCount = it }, KeyboardType.Number)
            DateField(tr("তারিখ", "Date"), guestDate) { guestDate = it }
            PrimaryButton(tr("গেস্ট মিল সংরক্ষণ", "Save guest meal"), !vm.busy) { vm.addGuest(guestMember, guestDate, guestSlot, guestCount) }
        }

        SectionTitle(tr("এ মাসের গেস্ট মিল", "This month's guest meals"))
        if (vm.guestMeals.isEmpty()) Text(tr("এখনো কোনো গেস্ট মিল নেই।", "No guest meals yet."), color = MaterialTheme.colorScheme.onSurfaceVariant)
        vm.guestMeals.forEach { g ->
            val host = vm.summary?.members?.firstOrNull { it.id == g.memberId }?.name ?: tr("সদস্য", "Member")
            AppCard {
                Text(tr("$host: ${Money.bn(g.count.toLong())} জন, ", "$host: ${g.count} guest(s), ") + slotLabel(g.slot), fontWeight = FontWeight.SemiBold)
                Text(Dates.bnDate(g.date), fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                OutlinedButton(onClick = { voidGuestId = g.id }, enabled = !vm.busy) { Text(tr("বাতিল করুন", "Void")) }
            }
        }
    }

    voidExpenseId?.let { id ->
        ReasonDialog(tr("খরচ বাতিল", "Void expense"), { reason -> vm.voidExpense(id, reason); voidExpenseId = null }, { voidExpenseId = null })
    }
    voidGuestId?.let { id ->
        ReasonDialog(tr("গেস্ট মিল বাতিল", "Void guest meal"), { reason -> vm.voidGuest(id, reason); voidGuestId = null }, { voidGuestId = null })
    }
}
