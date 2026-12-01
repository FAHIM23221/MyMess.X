package com.messerp.app.data

import org.json.JSONObject

data class SeatRentPolicy(val dailyMinor: Long)

data class DepartureQuote(
    val messBalanceMinor: Long,
    val utilityBalanceMinor: Long,
    val rentDaysThisMonth: Int,
    val rentPostedThisMonth: Boolean,
    val dailyRentMinor: Long
)

data class PendingDeparture(
    val id: String,
    val memberId: String,
    val name: String,
    val code: String,
    val leaveDate: String,
    val note: String?,
    val messBalanceMinor: Long,
    val utilityBalanceMinor: Long
)

/** Seat rent is charged per day present; a departing member's final ledger must net to zero before the account closes. */
class DepartureRepository(private val auth: AuthRepository) {

    private suspend fun call(path: String, body: String = "{}"): HttpResult =
        SupabaseHttp.request("POST", path, body, auth.accessToken())

    private fun fail(res: HttpResult): Nothing {
        val msg = runCatching { JSONObject(res.body).optString("message") }.getOrDefault("")
        val text = when {
            msg.contains("forbidden") -> "এই কাজ শুধু মূল অ্যাডমিন করতে পারেন।"
            msg.contains("reason_required") -> "কারণ লিখুন (কমপক্ষে ৩ অক্ষর)।"
            msg.contains("invalid_value") -> "মান সঠিক নয়।"
            msg.contains("cannot_self") -> "নিজের নামে এই কাজ করা যায় না।"
            msg.contains("rent_not_configured") -> "দৈনিক ভাড়ার হার এখনো ঠিক করা হয়নি।"
            msg.contains("invalid_date") -> "তারিখ সঠিক নয় (যোগদানের পরে ও আজ থেকে ৩০ দিনের মধ্যে)।"
            msg.contains("month_closed") -> "এই মাসের হিসাব বন্ধ। মূল অ্যাডমিন আগে মাস খুলুন।"
            msg.contains("already_in_progress") -> "এই সদস্যের জন্য ছাড়ার প্রক্রিয়া আগে থেকেই চলছে।"
            msg.contains("not_settled") -> "দুই খাতার ব্যালেন্স শূন্য না হওয়া পর্যন্ত চূড়ান্ত করা যায় না।"
            msg.contains("not_found") -> "রেকর্ড পাওয়া যায়নি।"
            else -> "কাজটি সম্পন্ন হয়নি।"
        }
        throw AuthException(text)
    }

    suspend fun policy(): SeatRentPolicy {
        val res = call("/rest/v1/rpc/get_seat_rent_policy")
        if (res.code !in 200..299) fail(res)
        return SeatRentPolicy(JSONObject(res.body).getLong("daily_minor"))
    }

    suspend fun setPolicy(dailyMinor: Long, reason: String) {
        val res = call("/rest/v1/rpc/set_seat_rent_policy", JSONObject().put("p_daily_minor", dailyMinor).put("p_reason", reason.trim()).toString())
        if (res.code !in 200..299) fail(res)
    }

    suspend fun addProratedRent(member: String, month: String, requestId: String) {
        val body = JSONObject().put("p_member", member).put("p_month", month).put("p_request_id", requestId).toString()
        val res = call("/rest/v1/rpc/add_prorated_rent", body)
        if (res.code !in 200..299) fail(res)
    }

    suspend fun quote(member: String, leaveDate: String): DepartureQuote {
        val body = JSONObject().put("p_member", member).put("p_leave_date", leaveDate).toString()
        val res = call("/rest/v1/rpc/get_departure_quote", body)
        if (res.code !in 200..299) fail(res)
        val o = JSONObject(res.body)
        return DepartureQuote(
            o.getLong("mess_balance_minor"), o.getLong("utility_balance_minor"),
            o.getInt("rent_days_this_month"), o.optBoolean("rent_posted_this_month"), o.getLong("daily_rent_minor")
        )
    }

    suspend fun start(member: String, leaveDate: String, note: String) {
        val body = JSONObject().put("p_member", member).put("p_leave_date", leaveDate).put("p_note", note.trim()).toString()
        val res = call("/rest/v1/rpc/start_departure", body)
        if (res.code !in 200..299) fail(res)
    }

    suspend fun cancel(member: String, reason: String) {
        val res = call("/rest/v1/rpc/cancel_departure", JSONObject().put("p_member", member).put("p_reason", reason.trim()).toString())
        if (res.code !in 200..299) fail(res)
    }

    suspend fun finalize(member: String, note: String) {
        val res = call("/rest/v1/rpc/finalize_departure", JSONObject().put("p_member", member).put("p_note", note.trim()).toString())
        if (res.code !in 200..299) fail(res)
    }

    suspend fun pending(): List<PendingDeparture> {
        val res = call("/rest/v1/rpc/get_departures")
        if (res.code !in 200..299) fail(res)
        val arr = org.json.JSONArray(res.body)
        return (0 until arr.length()).map {
            val o = arr.getJSONObject(it)
            PendingDeparture(
                o.getString("id"), o.getString("member_id"), o.getString("full_name"), o.getString("member_code"),
                o.getString("leave_date"), o.strOrNull("note"), o.getLong("mess_balance_minor"), o.getLong("utility_balance_minor")
            )
        }
    }
}
