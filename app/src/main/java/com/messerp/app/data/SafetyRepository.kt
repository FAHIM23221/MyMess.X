package com.messerp.app.data

import org.json.JSONArray
import org.json.JSONObject

data class BloodEntry(
    val fullName: String,
    val memberCode: String,
    val bloodGroup: String,
    val phone: String,
    val roomNo: String?
)

data class DeviceEntry(val model: String?, val firstSeen: String?, val lastSeen: String?)

data class PendingMember(
    val id: String,
    val fullName: String,
    val memberCode: String,
    val phone: String,
    val roomNo: String?,
    val seatNo: String?,
    val createdAt: String?
)

data class HistoryEntry(
    val id: String,
    val changedAt: String?,
    val changedByName: String?,
    val snapshot: MemberProfile
)

/** Blood directory, device alerts, member approval, emergency, profile history. */
class SafetyRepository(private val auth: AuthRepository) {

    private suspend fun call(path: String, body: String = "{}"): HttpResult =
        SupabaseHttp.request("POST", path, body, auth.accessToken())

    private fun fail(res: HttpResult): Nothing {
        val msg = runCatching { JSONObject(res.body).optString("message") }.getOrDefault("")
        throw AuthException(
            when {
                msg.contains("rate_limited") -> "কিছুক্ষণ আগে জরুরি বার্তা পাঠানো হয়েছে। ১০ মিনিট পর আবার চেষ্টা করুন।"
                msg.contains("reason_required") -> "কারণ লিখতে হবে।"
                msg.contains("forbidden") -> "এই কাজের অনুমতি আপনার নেই।"
                msg.contains("not_found") -> "তথ্য পাওয়া যায়নি।"
                else -> "কাজটি সম্পন্ন হয়নি।"
            }
        )
    }

    suspend fun bloodDirectory(): List<BloodEntry> {
        val res = call("/rest/v1/rpc/get_blood_directory")
        if (res.code !in 200..299) fail(res)
        val arr = JSONArray(res.body)
        return (0 until arr.length()).map {
            val o = arr.getJSONObject(it)
            BloodEntry(o.getString("full_name"), o.getString("member_code"), o.getString("blood_group"), o.getString("phone"), o.strOrNull("room_no"))
        }
    }

    suspend fun registerDevice(deviceId: String, model: String) {
        val res = call(
            "/rest/v1/rpc/register_device",
            JSONObject().put("p_device_id", deviceId).put("p_model", model).toString()
        )
        if (res.code !in 200..299) fail(res)
    }

    suspend fun memberDevices(memberId: String): List<DeviceEntry> {
        val res = call("/rest/v1/rpc/admin_member_devices", JSONObject().put("p_member", memberId).toString())
        if (res.code !in 200..299) fail(res)
        val arr = JSONArray(res.body)
        return (0 until arr.length()).map {
            val o = arr.getJSONObject(it)
            DeviceEntry(o.strOrNull("model"), o.strOrNull("first_seen"), o.strOrNull("last_seen"))
        }
    }

    suspend fun pendingMembers(): List<PendingMember> {
        val res = call("/rest/v1/rpc/get_pending_members")
        if (res.code !in 200..299) fail(res)
        val arr = JSONArray(res.body)
        return (0 until arr.length()).map {
            val o = arr.getJSONObject(it)
            PendingMember(
                o.getString("id"), o.getString("full_name"), o.getString("member_code"),
                o.getString("phone"), o.strOrNull("room_no"), o.strOrNull("seat_no"), o.strOrNull("created_at")
            )
        }
    }

    suspend fun approveMember(memberId: String, approve: Boolean, reason: String) {
        val res = call(
            "/rest/v1/rpc/admin_approve_member",
            JSONObject().put("p_member", memberId).put("p_approve", approve).put("p_reason", reason).toString()
        )
        if (res.code !in 200..299) fail(res)
    }

    suspend fun sendEmergency(kind: String, note: String) {
        val res = call(
            "/rest/v1/rpc/send_emergency",
            JSONObject().put("p_kind", kind).put("p_note", note).toString()
        )
        if (res.code !in 200..299) fail(res)
    }

    suspend fun profileHistory(memberId: String): List<HistoryEntry> {
        val res = call("/rest/v1/rpc/admin_profile_history", JSONObject().put("p_member", memberId).toString())
        if (res.code !in 200..299) fail(res)
        val arr = JSONArray(res.body)
        return (0 until arr.length()).map {
            val o = arr.getJSONObject(it)
            HistoryEntry(
                o.getString("id"), o.strOrNull("changed_at"), o.strOrNull("changed_by_name"),
                parseMemberProfile(o.getJSONObject("snapshot"))
            )
        }
    }

    suspend fun restoreProfile(memberId: String, historyId: String) {
        val res = call(
            "/rest/v1/rpc/admin_restore_profile",
            JSONObject().put("p_member", memberId).put("p_history_id", historyId).toString()
        )
        if (res.code !in 200..299) fail(res)
    }
}
