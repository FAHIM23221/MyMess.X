package com.messerp.app.data

import org.json.JSONArray
import org.json.JSONObject

/** Every call is re-checked by the server (Row Level Security and role checks). The UI is not a security boundary. */
class AdminRepository(private val auth: AuthRepository) {

    private suspend fun call(method: String, path: String, body: String? = null): HttpResult =
        SupabaseHttp.request(method, path, body, auth.accessToken())

    private fun fail(res: HttpResult): Nothing {
        val msg = runCatching { JSONObject(res.body).optString("message") }.getOrDefault("")
        val text = when {
            msg.contains("forbidden") -> "এই কাজের অনুমতি আপনার নেই।"
            msg.contains("cannot_change_self") -> "নিজের রোল বা অবস্থা বদলানো যাবে না।"
            msg.contains("admin_limit") -> "অ্যাডমিনের সর্বোচ্চ সীমা পূর্ণ।"
            msg.contains("reason_required") -> "কারণ লিখুন (কমপক্ষে ৩ অক্ষর)।"
            msg.contains("not_found") -> "সদস্য পাওয়া যায়নি।"
            msg.contains("clear_balance_first") -> "আগে সদস্যের বাকি বা অগ্রিম শূন্য করুন, তারপর অ্যাডমিন করুন।"
            msg.contains("target_not_active") -> "যাকে দায়িত্ব দেবেন তিনি সক্রিয় সদস্য নন।"
            msg.contains("main_admin_protected") -> "মূল অ্যাডমিনকে বদলানো যায় না।"
            msg.contains("developer_protected") -> "ডেভেলপার অ্যাকাউন্ট বদলানো যায় না।"
            msg.contains("already_main_admin") -> "তিনি ইতিমধ্যে মূল অ্যাডমিন।"
            msg.contains("already_developer") -> "তিনি ইতিমধ্যে ডেভেলপার।"
            msg.contains("not_developer") -> "তিনি ডেভেলপার নন।"
            msg.contains("last_developer") -> "শেষ ডেভেলপারকে সরানো যাবে না।"
            msg.contains("feature_disabled") -> "এই ফিচারটি এখন বন্ধ আছে।"
            msg.contains("phone_taken") -> "এই ফোন নম্বরে ইতিমধ্যে অ্যাকাউন্ট আছে।"
            msg.contains("invalid_phone") -> "সঠিক ফোন নম্বর দিন (01 দিয়ে শুরু, ১১ অঙ্ক)।"
            msg.contains("invalid_name") -> "নাম ঠিকমতো দিন (কমপক্ষে ২ অক্ষর)।"
            msg.contains("invalid_password") -> "পাসওয়ার্ড কমপক্ষে ৮ অক্ষরের হতে হবে।"
            else -> "কাজটি সম্পন্ন হয়নি।"
        }
        throw AuthException(text)
    }

    suspend fun listMembers(): List<Profile> {
        val res = call("GET", "/rest/v1/profiles?select=*&order=created_at.asc")
        if (res.code !in 200..299) fail(res)
        val arr = JSONArray(res.body)
        return (0 until arr.length()).map { parseProfile(arr.getJSONObject(it)) }
    }

    suspend fun createInvite(role: Role, waiveGuardian: Boolean): String {
        val body = JSONObject().put("p_role", role.name).put("p_waive_guardian", waiveGuardian).toString()
        val res = call("POST", "/rest/v1/rpc/create_invite_code", body)
        if (res.code !in 200..299) fail(res)
        return res.body.trim().trim('"')
    }

    suspend fun setRole(target: String, role: Role, reason: String) {
        val body = JSONObject().put("p_target", target).put("p_role", role.name).put("p_reason", reason).toString()
        val res = call("POST", "/rest/v1/rpc/set_member_role", body)
        if (res.code !in 200..299) fail(res)
    }

    /** Hands the MAIN_ADMIN role to another active member; the caller becomes ADMIN. */
    suspend fun transferMainAdmin(target: String, reason: String) {
        val body = JSONObject().put("p_target", target).put("p_reason", reason).toString()
        val res = call("POST", "/rest/v1/rpc/transfer_main_admin", body)
        if (res.code !in 200..299) fail(res)
    }

    suspend fun setStatus(target: String, status: String, reason: String) {
        val body = JSONObject().put("p_target", target).put("p_status", status).put("p_reason", reason).toString()
        val res = call("POST", "/rest/v1/rpc/set_member_status", body)
        if (res.code !in 200..299) fail(res)
    }

    suspend fun leaderboardEnabled(): Boolean {
        val res = call("GET", "/rest/v1/app_settings?key=eq.leaderboard_enabled&select=value")
        if (res.code !in 200..299) fail(res)
        val arr = JSONArray(res.body)
        return arr.length() > 0 && arr.getJSONObject(0).optBoolean("value", false)
    }

    suspend fun setLeaderboard(enabled: Boolean) {
        val body = JSONObject().put("p_key", "leaderboard_enabled").put("p_value", enabled).toString()
        val res = call("POST", "/rest/v1/rpc/set_app_setting", body)
        if (res.code !in 200..299) fail(res)
    }

    /** Developer-only app settings: mess_name, max_members, max_admins. */
    suspend fun setAppSetting(key: String, value: Any) {
        val body = JSONObject().put("p_key", key).put("p_value", value).toString()
        val res = call("POST", "/rest/v1/rpc/set_app_setting", body)
        if (res.code !in 200..299) fail(res)
    }

    /** All app settings as one JSON object (developer-controlled keys included). */
    suspend fun appSettingsRaw(): JSONObject {
        val res = call("GET", "/rest/v1/app_settings?select=key,value")
        if (res.code !in 200..299) fail(res)
        val arr = JSONArray(res.body)
        val out = JSONObject()
        for (i in 0 until arr.length()) {
            val o = arr.getJSONObject(i)
            out.put(o.getString("key"), o.opt("value"))
        }
        return out
    }

    suspend fun updateDeveloperSettings(settings: JSONObject) {
        val body = JSONObject().put("p_settings", settings).toString()
        val res = call("POST", "/rest/v1/rpc/developer_update_settings", body)
        if (res.code !in 200..299) fail(res)
    }

    suspend fun developerStats(): JSONObject {
        val res = call("POST", "/rest/v1/rpc/developer_stats", "{}")
        if (res.code !in 200..299) fail(res)
        return JSONObject(res.body)
    }

    /** Developer appoints/replaces the main admin; the previous one becomes ADMIN. */
    /** Developer creates a ready ADMIN / MAIN_ADMIN account (forced password change on first login). */
    suspend fun createDeveloperAccount(name: String, phone: String, password: String, role: Role, reason: String): JSONObject {
        val body = JSONObject()
            .put("p_full_name", name)
            .put("p_phone", phone)
            .put("p_password", password)
            .put("p_role", role.name)
            .put("p_reason", reason)
            .toString()
        val res = call("POST", "/rest/v1/rpc/developer_create_account", body)
        if (res.code !in 200..299) fail(res)
        return JSONObject(res.body)
    }

    suspend fun appointMainAdmin(target: String, reason: String) {
        val body = JSONObject().put("p_target", target).put("p_reason", reason).toString()
        val res = call("POST", "/rest/v1/rpc/developer_set_main_admin", body)
        if (res.code !in 200..299) fail(res)
    }

    suspend fun setDeveloper(target: String, grant: Boolean, reason: String) {
        val body = JSONObject().put("p_target", target).put("p_grant", grant).put("p_reason", reason).toString()
        val res = call("POST", "/rest/v1/rpc/developer_set_developer", body)
        if (res.code !in 200..299) fail(res)
    }
}
