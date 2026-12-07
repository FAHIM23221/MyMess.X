package com.messerp.app.data

import org.json.JSONObject

/** Full member profile as returned by get_my_profile_status / admin_get_member_profile. */
data class MemberProfile(
    val id: String,
    val fullName: String,
    val memberCode: String,
    val phone: String,
    val role: Role,
    val status: String,
    val roomNo: String?,
    val seatNo: String?,
    val joinDate: String,
    val avatarUrl: String?,
    val photoOk: Boolean,
    val fatherName: String?,
    val fatherPhone: String?,
    val motherName: String?,
    val motherPhone: String?,
    val guardianWaived: Boolean,
    val dateOfBirth: String?,
    val bloodGroup: String?,
    val permanentAddress: String?,
    val emergencyName: String?,
    val emergencyPhone: String?,
    val emergencyRelation: String?,
    val occupation: String?,
    val profileCompletedAt: String?,
    val complete: Boolean,
    val missing: List<String>
)

data class ProfileOverviewEntry(val complete: Boolean, val missing: List<String>)

fun missingLabel(code: String): String = when (code) {
    "photo" -> "স্পষ্ট ছবি"
    "photo_clear" -> "ছবি স্পষ্ট নয় — নতুন ছবি দিন"
    "room" -> "রুম নম্বর"
    "seat" -> "সিট নম্বর"
    "guardian" -> "অভিভাবকের তথ্য"
    "date_of_birth" -> "জন্ম তারিখ"
    "blood_group" -> "রক্তের গ্রুপ"
    "permanent_address" -> "স্থায়ী ঠিকানা"
    "emergency_contact" -> "জরুরি যোগাযোগ"
    else -> code
}

fun parseMemberProfile(o: JSONObject): MemberProfile {
    val missingArr = o.optJSONArray("missing")
    val missing = if (missingArr == null) emptyList()
    else (0 until missingArr.length()).map { missingArr.optString(it) }
    return MemberProfile(
        id = o.getString("id"),
        fullName = o.getString("full_name"),
        memberCode = o.getString("member_code"),
        phone = o.getString("phone"),
        role = runCatching { Role.valueOf(o.getString("role")) }.getOrDefault(Role.MEMBER),
        status = o.getString("status"),
        roomNo = o.strOrNull("room_no"),
        seatNo = o.strOrNull("seat_no"),
        joinDate = o.getString("join_date"),
        avatarUrl = o.strOrNull("avatar_url"),
        photoOk = o.optBoolean("photo_ok", true),
        fatherName = o.strOrNull("father_name"),
        fatherPhone = o.strOrNull("father_phone"),
        motherName = o.strOrNull("mother_name"),
        motherPhone = o.strOrNull("mother_phone"),
        guardianWaived = o.optBoolean("guardian_waived", false),
        dateOfBirth = o.strOrNull("date_of_birth"),
        bloodGroup = o.strOrNull("blood_group"),
        permanentAddress = o.strOrNull("permanent_address"),
        emergencyName = o.strOrNull("emergency_name"),
        emergencyPhone = o.strOrNull("emergency_phone"),
        emergencyRelation = o.strOrNull("emergency_relation"),
        occupation = o.strOrNull("occupation"),
        profileCompletedAt = o.strOrNull("profile_completed_at"),
        complete = o.optBoolean("complete", false),
        missing = missing
    )
}
