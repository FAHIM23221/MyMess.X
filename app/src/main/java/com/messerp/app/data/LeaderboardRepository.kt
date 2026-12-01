package com.messerp.app.data

import org.json.JSONArray
import org.json.JSONObject

/** Behavior-based score (duty completion, on-time payment) only — never a money amount. */
data class LeaderRow(val id: String, val name: String, val code: String, val score: Long, val dutyPercent: Long, val paymentPercent: Long)

data class Leaderboard(val enabled: Boolean, val monthStart: String, val rows: List<LeaderRow>)

class LeaderboardRepository(private val auth: AuthRepository) {

    suspend fun get(month: String?): Leaderboard {
        val body = JSONObject().apply { if (month != null) put("p_month", month) }.toString()
        val res = SupabaseHttp.request("POST", "/rest/v1/rpc/get_leaderboard", body, auth.accessToken())
        if (res.code !in 200..299) throw AuthException("লিডারবোর্ড আনা যায়নি।")
        val o = JSONObject(res.body)
        val arr: JSONArray = o.getJSONArray("members")
        return Leaderboard(
            enabled = o.getBoolean("enabled"),
            monthStart = o.getString("month_start"),
            rows = (0 until arr.length()).map {
                val m = arr.getJSONObject(it)
                LeaderRow(m.getString("id"), m.getString("full_name"), m.getString("member_code"), m.getLong("score"), m.getLong("duty_percent"), m.getLong("payment_percent"))
            }
        )
    }
}
