package com.messerp.app.data

import java.util.Locale

/**
 * Builds spreadsheet-friendly CSV files (UTF-8 with a byte-order mark so Excel shows Bengali correctly).
 * Numbers use English digits and a dot so they can be summed; text typed by people is protected against
 * spreadsheet formula injection by a leading apostrophe.
 */
object ReportCsv {
    fun money(minor: Long): String {
        val a = kotlin.math.abs(minor)
        return String.format(Locale.US, "%s%d.%02d", if (minor < 0) "-" else "", a / 100, a % 100)
    }

    fun kg(grams: Long): String {
        val a = kotlin.math.abs(grams)
        return String.format(Locale.US, "%s%d.%03d", if (grams < 0) "-" else "", a / 1000, a % 1000)
    }

    private fun quote(v: String): String =
        if (v.any { it == ',' || it == '"' || it == '\n' || it == '\r' }) "\"" + v.replace("\"", "\"\"") + "\"" else v

    /** Text cell: neutralises values that a spreadsheet could run as a formula. */
    fun text(s: String?): String {
        var v = (s ?: "").replace("\r", " ").replace("\n", " ")
        if (v.isNotEmpty() && v[0] in "=+-@\t") v = "'" + v
        return quote(v)
    }

    private fun build(header: List<String>, rows: List<List<String>>): ByteArray {
        val sb = StringBuilder("\uFEFF")
        sb.append(header.joinToString(",") { quote(it) }).append("\r\n")
        for (r in rows) sb.append(r.joinToString(",")).append("\r\n")
        return sb.toString().toByteArray(Charsets.UTF_8)
    }

    /** Shared member contacts: rows of [member_code, member_name, contact_name, phone]. */
    fun contactsCsv(rows: List<List<String>>): ByteArray =
        build(
            listOf("সদস্য আইডি", "সদস্যের নাম", "কন্টাক্টের নাম", "ফোন নম্বর"),
            rows.map { listOf(text(it[0]), text(it[1]), text(it[2]), text(it[3])) }
        )

    private fun evLabel(ev: String) = when (ev) {
        "PAYMENT" -> "পেমেন্ট গ্রহণ"
        "PAYMENT_REVERSAL" -> "পেমেন্ট বাতিল"
        "EXPENSE" -> "খরচ"
        "EXPENSE_VOID" -> "খরচ বাতিল"
        else -> ev
    }

    private fun fineLabel(s: String) = when (s) {
        "PAID" -> "পরিশোধিত"
        "PARTIAL" -> "আংশিক"
        "VOIDED" -> "বাতিল"
        else -> "অনাদায়ী"
    }

    fun members(meals: MealSummary, mess: DuesOverview, util: DuesOverview, rice: RiceSummary): ByteArray {
        val messBy = mess.members.associateBy { it.id }
        val utilBy = util.members.associateBy { it.id }
        val riceBy = rice.members.associateBy { it.id }
        val header = listOf(
            "সদস্য কোড", "নাম", "মিল (এ মাস)", "গেস্ট মিল", "মিল খরচ (টাকা)",
            "মেস খাতার বর্তমান ব্যালেন্স (টাকা, ধনাত্মক = বাকি)", "বিদ্যুৎ ও রাঁধুনির বর্তমান ব্যালেন্স (টাকা, ধনাত্মক = বাকি)",
            "চাল প্রয়োজন (কেজি)", "চাল জমা (কেজি)", "চাল বাকি (কেজি)", "চাল বাড়তি (কেজি)"
        )
        val rows = meals.members.map { m ->
            val r = riceBy[m.id]
            listOf(
                text(m.code), text(m.name), m.meals.toString(), m.guestMeals.toString(), money(m.costMinor),
                money(messBy[m.id]?.balanceMinor ?: 0L), money(utilBy[m.id]?.balanceMinor ?: 0L),
                kg(r?.required ?: 0L), kg(r?.submitted ?: 0L), kg(r?.due ?: 0L), kg(r?.extra ?: 0L)
            )
        }
        return build(header, rows)
    }

    fun cashBook(cb: CashBook, bookLabel: String): ByteArray {
        val header = listOf("খাতা", "তারিখ ও সময়", "ধরন", "বিবরণ", "রসিদ", "আয় (টাকা)", "ব্যয় (টাকা)", "চলমান ব্যালেন্স (টাকা)", "রেকর্ডকারী", "সদস্য")
        val rows = mutableListOf<List<String>>()
        rows.add(listOf(text(bookLabel), cb.monthStart, "আগের জের", "", "", "", "", money(cb.openingMinor), "", ""))
        for (e in cb.entries) {
            rows.add(
                listOf(
                    text(bookLabel), e.atLocal, evLabel(e.ev), text(e.descr), text(e.ref),
                    if (e.incomeMinor > 0) money(e.incomeMinor) else "", if (e.expenseMinor > 0) money(e.expenseMinor) else "",
                    money(e.balanceMinor), text(e.byName), text(e.memberName)
                )
            )
        }
        rows.add(listOf(text(bookLabel), cb.monthStart, "মাস শেষের ব্যালেন্স", "", "", "", "", money(cb.closingMinor), "", ""))
        return build(header, rows)
    }

    private fun dutyTypeLabel(t: String) = when (t) {
        "MARKET" -> "বাজার"
        "TOILET" -> "টয়লেট পরিষ্কার"
        "KITCHEN" -> "রান্নাঘর"
        else -> "অন্যান্য"
    }

    private fun dutyStatusLabel(s: String) = when (s) {
        "COMPLETED" -> "সম্পন্ন"
        "CANNOT_COMPLETE" -> "পারবেন না"
        "REASSIGNED" -> "অন্যজনকে দেওয়া হয়েছে"
        "CANCELLED" -> "বাতিল"
        else -> "অপেক্ষমাণ"
    }

    fun duty(list: List<Duty>): ByteArray {
        val header = listOf("তারিখ", "সদস্য", "ডিউটির ধরন", "অবস্থা", "নোট", "পারবেন না — কারণ", "সম্পন্নের নোট", "পুনঃবরাদ্দ")
        val rows = list.map { d ->
            listOf(
                d.date, text(d.memberName), dutyTypeLabel(d.type), dutyStatusLabel(d.status),
                text(d.notes), text(d.cannotReason), text(d.completionNote), if (d.reassigned) "হ্যাঁ" else "না"
            )
        }
        return build(header, rows)
    }

    fun mealOffs(list: List<AdminOff>): ByteArray {
        val header = listOf("সদস্য কোড", "সদস্য", "শুরু", "শেষ", "সকাল বন্ধ", "দুপুর বন্ধ", "রাত বন্ধ", "কারণ", "অবস্থা")
        val rows = list.map { o ->
            listOf(
                text(o.memberCode), text(o.memberName), o.from, o.to,
                if (o.breakfast) "হ্যাঁ" else "না", if (o.lunch) "হ্যাঁ" else "না", if (o.dinner) "হ্যাঁ" else "না",
                text(o.reason), if (o.status == "CANCELLED") "বাতিল" else "চালু"
            )
        }
        return build(header, rows)
    }

    private fun riceKindLabel(k: String) = when (k) {
        "SUBMITTED" -> "জমা"
        "ADJUSTMENT" -> "সংশোধন"
        "REVERSAL" -> "বাতিল এন্ট্রি"
        else -> k
    }

    fun riceDetail(rows: List<Pair<RiceMember, RiceEntry>>): ByteArray {
        val header = listOf("সদস্য কোড", "সদস্য", "তারিখ", "ধরন", "পরিমাণ (কেজি)", "নোট", "রেকর্ডকারী", "বাতিল হয়েছে")
        val out = rows.map { (m, e) ->
            listOf(
                text(m.code), text(m.name), e.date, riceKindLabel(e.kind), kg(e.grams),
                text(e.note), text(e.byName), if (e.reversed) "হ্যাঁ" else "না"
            )
        }
        return build(header, out)
    }

    fun audit(rows: List<AuditRow>): ByteArray {
        val header = listOf("সময়", "কার্যকর্তা", "কাজ", "বিষয়", "কারণ", "আগের মান", "নতুন মান")
        val out = rows.map { r ->
            listOf(r.atLocal, text(r.actor), text(r.action), text(r.targetName ?: r.targetType), text(r.reason), text(r.oldValue), text(r.newValue))
        }
        return build(header, out)
    }

    fun fines(list: List<Fine>): ByteArray {
        val header = listOf("তারিখ", "সদস্য", "কারণ", "মোট (টাকা)", "পরিশোধ (টাকা)", "বাকি (টাকা)", "অবস্থা", "দিয়েছেন")
        val rows = list.map { f ->
            listOf(f.date, text(f.memberName), text(f.reason), money(f.amountMinor), money(f.paidMinor), money(f.remainingMinor), fineLabel(f.status), text(f.recordedBy))
        }
        return build(header, rows)
    }
}
