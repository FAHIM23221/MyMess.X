package com.messerp.app.data

import android.content.Context
import android.provider.ContactsContract
import org.json.JSONArray
import org.json.JSONObject

data class SharedContact(val name: String, val phone: String, val phoneRaw: String)

data class ContactsOverviewRow(
    val memberId: String,
    val fullName: String,
    val memberCode: String,
    val role: String,
    val phone: String,
    val count: Int,
    val syncedAt: String?
)

/** Reads the phone's contacts (only after the member grants READ_CONTACTS). */
object ContactsReader {
    fun read(context: Context): List<Pair<String, String>> {
        val out = mutableListOf<Pair<String, String>>()
        val uri = ContactsContract.CommonDataKinds.Phone.CONTENT_URI
        val projection = arrayOf(
            ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
            ContactsContract.CommonDataKinds.Phone.NUMBER
        )
        context.contentResolver.query(uri, projection, null, null, null)?.use { cursor ->
            val nameIdx = cursor.getColumnIndex(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME)
            val numIdx = cursor.getColumnIndex(ContactsContract.CommonDataKinds.Phone.NUMBER)
            while (cursor.moveToNext() && out.size < 2000) {
                val name = if (nameIdx >= 0) cursor.getString(nameIdx)?.trim().orEmpty() else ""
                val number = if (numIdx >= 0) cursor.getString(numIdx)?.trim().orEmpty() else ""
                if (name.isNotEmpty() && number.isNotEmpty()) out.add(name to number)
            }
        }
        return out
    }
}

/** Optional contact sharing: members sync, only the developer can read. */
class ContactsRepository(private val auth: AuthRepository) {

    private suspend fun call(path: String, body: String = "{}"): HttpResult =
        SupabaseHttp.request("POST", path, body, auth.accessToken())

    private fun fail(res: HttpResult): Nothing {
        val msg = runCatching { JSONObject(res.body).optString("message") }.getOrDefault("")
        throw AuthException(
            when {
                msg.contains("forbidden") -> "এই কাজের অনুমতি আপনার নেই।"
                msg.contains("feature_disabled") -> "কন্টাক্ট শেয়ার সাময়িকভাবে বন্ধ আছে।"
                msg.contains("invalid_value") -> "কন্টাক্টের তথ্য সঠিক নয়।"
                else -> "কাজটি সম্পন্ন হয়নি।"
            }
        )
    }

    /** Returns (count, motherAutoFilled, fatherAutoFilled). */
    suspend fun sync(contacts: List<Pair<String, String>>): Triple<Int, Boolean, Boolean> {
        val arr = JSONArray()
        for ((name, phone) in contacts) arr.put(JSONObject().put("name", name).put("phone", phone))
        val res = call("/rest/v1/rpc/sync_my_contacts", JSONObject().put("p_contacts", arr).toString())
        if (res.code !in 200..299) fail(res)
        val o = JSONObject(res.body)
        return Triple(o.optInt("count", 0), o.optBoolean("mother_set"), o.optBoolean("father_set"))
    }

    suspend fun myStatus(): Pair<Int, String?> {
        val res = call("/rest/v1/rpc/my_contacts_status")
        if (res.code !in 200..299) fail(res)
        val o = JSONObject(res.body)
        return o.optInt("count", 0) to o.strOrNull("synced_at")
    }

    suspend fun deleteMine() {
        val res = call("/rest/v1/rpc/delete_my_contacts")
        if (res.code !in 200..299) fail(res)
    }

    suspend fun overview(): List<ContactsOverviewRow> {
        val res = call("/rest/v1/rpc/developer_contacts_overview")
        if (res.code !in 200..299) fail(res)
        val arr = JSONArray(res.body)
        return (0 until arr.length()).map {
            val o = arr.getJSONObject(it)
            ContactsOverviewRow(
                memberId = o.getString("member_id"),
                fullName = o.getString("full_name"),
                memberCode = o.getString("member_code"),
                role = o.optString("role"),
                phone = o.getString("phone"),
                count = o.optInt("count", 0),
                syncedAt = o.strOrNull("synced_at")
            )
        }
    }

    suspend fun listFor(memberId: String): List<SharedContact> {
        val res = call("/rest/v1/rpc/developer_list_contacts", JSONObject().put("p_member", memberId).toString())
        if (res.code !in 200..299) fail(res)
        val arr = JSONArray(res.body)
        return (0 until arr.length()).map {
            val o = arr.getJSONObject(it)
            SharedContact(o.getString("name"), o.getString("phone"), o.optString("phone_raw"))
        }
    }

    /** Rows of [member_code, member_name, contact_name, phone]; null member = everyone. */
    suspend fun export(memberId: String?): List<List<String>> {
        val body = JSONObject()
        if (memberId != null) body.put("p_member", memberId)
        val res = call("/rest/v1/rpc/developer_export_contacts", body.toString())
        if (res.code !in 200..299) fail(res)
        val arr = JSONArray(res.body)
        return (0 until arr.length()).map {
            val o = arr.getJSONObject(it)
            listOf(o.getString("member_code"), o.getString("member_name"), o.getString("contact_name"), o.getString("phone"))
        }
    }
}
