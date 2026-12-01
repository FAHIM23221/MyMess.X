package com.messerp.app.data

import org.json.JSONArray
import org.json.JSONObject

data class RotationMember(val id: String, val name: String, val active: Boolean)

data class DutyAutoRotationRule(
    val dutyType: String,
    val intervalDays: Int,
    val active: Boolean,
    val startDate: String,
    val notes: String?,
    val lastGeneratedDate: String?,
    val nextDueDate: String?,
    val members: List<RotationMember>,
    val nextMemberName: String?
)

/** The server decides who is next and when; the app only configures the order and interval. */
class DutyAutoRotationRepository(private val auth: AuthRepository) {

    private suspend fun call(path: String, body: String = "{}"): HttpResult =
        SupabaseHttp.request("POST", path, body, auth.accessToken())

    private fun fail(res: HttpResult): Nothing {
        val msg = runCatching { JSONObject(res.body).optString("message") }.getOrDefault("")
        val text = when {
            msg.contains("forbidden") -> "এই কাজ শুধু মূল অ্যাডমিন করতে পারেন।"
            msg.contains("invalid_value") -> "তালিকায় একই সদস্য দুবার থাকতে পারে না, আর ব্যবধান ১ থেকে ৯০ দিনের মধ্যে হতে হবে।"
            msg.contains("invalid_date") -> "শুরুর তারিখ গতকালের আগে হতে পারে না।"
            msg.contains("not_found") -> "তালিকার কেউ সক্রিয় সদস্য নন।"
            msg.contains("reason_required") -> "কারণ লিখুন (কমপক্ষে ৩ অক্ষর)।"
            else -> "কাজটি সম্পন্ন হয়নি।"
        }
        throw AuthException(text)
    }

    suspend fun list(): List<DutyAutoRotationRule> {
        val res = call("/rest/v1/rpc/get_duty_rotations")
        if (res.code !in 200..299) fail(res)
        val arr = JSONArray(res.body)
        return (0 until arr.length()).map {
            val o = arr.getJSONObject(it)
            val marr = o.getJSONArray("members")
            DutyAutoRotationRule(
                dutyType = o.getString("duty_type"), intervalDays = o.getInt("interval_days"), active = o.getBoolean("active"),
                startDate = o.getString("start_date"), notes = o.strOrNull("notes"), lastGeneratedDate = o.strOrNull("last_generated_date"),
                nextDueDate = o.strOrNull("next_due_date"), nextMemberName = o.strOrNull("next_member_name"),
                members = (0 until marr.length()).map { i -> val m = marr.getJSONObject(i); RotationMember(m.getString("id"), m.getString("name"), m.optBoolean("active")) }
            )
        }
    }

    suspend fun set(dutyType: String, intervalDays: Int, memberIds: List<String>, startDate: String, notes: String) {
        val body = JSONObject().put("p_type", dutyType).put("p_interval_days", intervalDays)
            .put("p_member_ids", JSONArray(memberIds)).put("p_start_date", startDate).put("p_notes", notes.trim()).toString()
        val res = call("/rest/v1/rpc/set_duty_rotation", body)
        if (res.code !in 200..299) fail(res)
    }

    suspend fun pause(dutyType: String, reason: String) {
        val res = call("/rest/v1/rpc/pause_duty_rotation", JSONObject().put("p_type", dutyType).put("p_reason", reason.trim()).toString())
        if (res.code !in 200..299) fail(res)
    }
}
