package com.messerp.app.data

import org.json.JSONArray
import org.json.JSONObject

data class MonthLock(val month: String, val closedLocal: String, val closedBy: String?, val note: String?)

/** state: CLOSED, OPEN (past month, not closed) or CURRENT. blocker explains why an open month cannot be closed yet. */
data class MonthRow(val month: String, val state: String, val blocker: String?, val closedLocal: String?, val closedBy: String?)

class MonthCloseRepository(private val auth: AuthRepository) {

    private suspend fun call(path: String, body: String = "{}"): HttpResult =
        SupabaseHttp.request("POST", path, body, auth.accessToken())

    private fun fail(res: HttpResult): Nothing {
        val msg = runCatching { JSONObject(res.body).optString("message") }.getOrDefault("")
        val text = when {
            msg.contains("forbidden") -> "এই কাজ শুধু মূল অ্যাডমিন করতে পারেন।"
            msg.contains("month_not_ended") -> "মাস এখনো শেষ হয়নি।"
            msg.contains("earlier_month_open") -> "আগের মাসগুলো আগে বন্ধ করুন (পুরোনো থেকে নতুন ক্রমে)।"
            msg.contains("meal_charges_not_posted") -> "মিল চার্জ বসানো যায়নি। মিলের হিসাব ঠিক আছে কিনা দেখে আবার চেষ্টা করুন।"
            msg.contains("already_closed") -> "এই মাস আগেই বন্ধ করা হয়েছে।"
            msg.contains("later_month_closed") -> "পরের মাস বন্ধ থাকলে এই মাস খোলা যায় না। আগে সর্বশেষ বন্ধ মাসটি খুলুন।"
            msg.contains("reason_required") -> "কারণ লিখুন (কমপক্ষে ৩ অক্ষর)।"
            msg.contains("rent_not_configured") -> "দৈনিক সিট ভাড়ার হার ঠিক করা হয়নি। মেস ছাড়ার প্রক্রিয়া পাতা থেকে হার বসান।"
            msg.contains("not_found") -> "এই মাস বন্ধ নেই।"
            else -> "কাজটি সম্পন্ন হয়নি।"
        }
        throw AuthException(text)
    }

    suspend fun locks(): List<MonthLock> {
        val res = call("/rest/v1/rpc/get_month_locks")
        if (res.code !in 200..299) fail(res)
        val arr = JSONArray(res.body)
        return (0 until arr.length()).map {
            val o = arr.getJSONObject(it)
            MonthLock(o.getString("month"), o.getString("closed_local"), o.strOrNull("closed_by"), o.strOrNull("note"))
        }
    }

    suspend fun overview(): List<MonthRow> {
        val res = call("/rest/v1/rpc/get_month_close_overview")
        if (res.code !in 200..299) fail(res)
        val arr = JSONArray(res.body)
        return (0 until arr.length()).map {
            val o = arr.getJSONObject(it)
            MonthRow(o.getString("month"), o.getString("state"), o.strOrNull("blocker"), o.strOrNull("closed_local"), o.strOrNull("closed_by"))
        }
    }

    suspend fun close(month: String, note: String) {
        val res = call("/rest/v1/rpc/close_month", JSONObject().put("p_month", month).put("p_note", note.trim()).toString())
        if (res.code !in 200..299) fail(res)
    }

    /** Posts prorated seat rent for every active member who has none yet this month. Returns how many were posted. */
    suspend fun postSeatRent(month: String): Int {
        val res = call("/rest/v1/rpc/post_seat_rent_month", JSONObject().put("p_month", month).toString())
        if (res.code !in 200..299) fail(res)
        return res.body.trim().toIntOrNull() ?: 0
    }

    suspend fun reopen(month: String, reason: String) {
        val res = call("/rest/v1/rpc/reopen_month", JSONObject().put("p_month", month).put("p_reason", reason.trim()).toString())
        if (res.code !in 200..299) fail(res)
    }
}
