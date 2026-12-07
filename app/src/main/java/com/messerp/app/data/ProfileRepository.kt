package com.messerp.app.data

import org.json.JSONArray
import org.json.JSONObject

/** Mandatory profile completion: status, details update, admin card data. */
class ProfileRepository(private val auth: AuthRepository) {

    private suspend fun call(path: String, body: String = "{}"): HttpResult =
        SupabaseHttp.request("POST", path, body, auth.accessToken())

    private fun fail(res: HttpResult): Nothing {
        val msg = runCatching { JSONObject(res.body).optString("message") }.getOrDefault("")
        val text = when {
            msg.contains("invalid_phone") -> "সঠিক ফোন নম্বর দিন (01XXXXXXXXX)।"
            msg.contains("invalid_date") -> "জন্ম তারিখ সঠিক নয়।"
            msg.contains("invalid_value") -> "কোনো তথ্য সঠিক নয়। রক্তের গ্রুপ ও লেখার দৈর্ঘ্য দেখুন।"
            msg.contains("reason_required") -> "কারণ লিখুন (কমপক্ষে ৩ অক্ষর)।"
            msg.contains("cannot_self") -> "নিজের ছবির বিষয়ে নিজে সিদ্ধান্ত নেওয়া যায় না।"
            msg.contains("forbidden") -> "এই কাজের অনুমতি আপনার নেই।"
            msg.contains("not_found") -> "সদস্য পাওয়া যায়নি।"
            msg.contains("PGRST") || msg.contains("schema cache") -> "সার্ভারে সমস্যা হয়েছে। আবার চেষ্টা করুন।"
            else -> "কাজটি সম্পন্ন হয়নি।"
        }
        throw AuthException(text)
    }

    suspend fun myStatus(): MemberProfile {
        val res = call("/rest/v1/rpc/get_my_profile_status")
        if (res.code !in 200..299) fail(res)
        return parseMemberProfile(JSONObject(res.body))
    }

    suspend fun updateDetails(
        dateOfBirth: String?, bloodGroup: String, permanentAddress: String,
        emergencyName: String, emergencyPhone: String, emergencyRelation: String,
        occupation: String, roomNo: String, seatNo: String,
        fatherName: String, fatherPhone: String, motherName: String, motherPhone: String
    ): MemberProfile {
        val body = JSONObject()
            .put("p_blood_group", bloodGroup.trim())
            .put("p_permanent_address", permanentAddress.trim())
            .put("p_emergency_name", emergencyName.trim())
            .put("p_emergency_phone", emergencyPhone.trim())
            .put("p_emergency_relation", emergencyRelation.trim())
            .put("p_occupation", occupation.trim())
            .put("p_room_no", roomNo.trim())
            .put("p_seat_no", seatNo.trim())
            .put("p_father_name", fatherName.trim())
            .put("p_father_phone", fatherPhone.trim())
            .put("p_mother_name", motherName.trim())
            .put("p_mother_phone", motherPhone.trim())
        body.put("p_date_of_birth", if (dateOfBirth.isNullOrBlank()) JSONObject.NULL else dateOfBirth)
        val res = call("/rest/v1/rpc/update_my_profile_details", body.toString())
        if (res.code !in 200..299) fail(res)
        return parseMemberProfile(JSONObject(res.body))
    }

    suspend fun adminProfile(memberId: String): MemberProfile {
        val res = call("/rest/v1/rpc/admin_get_member_profile", JSONObject().put("p_member", memberId).toString())
        if (res.code !in 200..299) fail(res)
        return parseMemberProfile(JSONObject(res.body))
    }

    suspend fun overview(): Map<String, ProfileOverviewEntry> {
        val res = call("/rest/v1/rpc/admin_profile_overview")
        if (res.code !in 200..299) fail(res)
        val arr = JSONArray(res.body)
        val out = mutableMapOf<String, ProfileOverviewEntry>()
        for (i in 0 until arr.length()) {
            val o = arr.getJSONObject(i)
            val mArr = o.optJSONArray("missing")
            val missing = if (mArr == null) emptyList() else (0 until mArr.length()).map { mArr.optString(it) }
            out[o.getString("id")] = ProfileOverviewEntry(o.optBoolean("complete", false), missing)
        }
        return out
    }

    suspend fun setPhotoOk(memberId: String, ok: Boolean, reason: String) {
        val body = JSONObject().put("p_member", memberId).put("p_ok", ok).put("p_reason", reason.trim()).toString()
        val res = call("/rest/v1/rpc/admin_set_photo_ok", body)
        if (res.code !in 200..299) fail(res)
    }

    suspend fun remindIncomplete(): Int {
        val res = call("/rest/v1/rpc/remind_incomplete_profiles")
        if (res.code !in 200..299) fail(res)
        return res.body.trim().toIntOrNull() ?: 0
    }
}
