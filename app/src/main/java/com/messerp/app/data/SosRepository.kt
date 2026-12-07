package com.messerp.app.data

import org.json.JSONArray
import org.json.JSONObject

data class SosSession(
    val id: String,
    val memberId: String,
    val fullName: String,
    val memberCode: String,
    val phone: String,
    val roomNo: String?,
    val fatherPhone: String?,
    val motherPhone: String?,
    val kind: String,
    val note: String?,
    val startedAt: String?,
    val endedAt: String?,
    val active: Boolean,
    val chunks: Int
)

data class SosChunk(val seq: Int, val path: String, val durationMs: Int, val createdAt: String?)

/** SOS audio: member-initiated recording segments, admins listen. */
class SosRepository(private val auth: AuthRepository) {

    private suspend fun call(path: String, body: String = "{}"): HttpResult =
        SupabaseHttp.request("POST", path, body, auth.accessToken())

    private fun fail(res: HttpResult): Nothing {
        val msg = runCatching { JSONObject(res.body).optString("message") }.getOrDefault("")
        throw AuthException(
            when {
                msg.contains("forbidden") -> "এই কাজের অনুমতি আপনার নেই।"
                msg.contains("not_found") -> "SOS সেশন পাওয়া যায়নি।"
                else -> "কাজটি সম্পন্ন হয়নি।"
            }
        )
    }

    suspend fun start(kind: String, note: String): String {
        val res = call("/rest/v1/rpc/sos_start", JSONObject().put("p_kind", kind).put("p_note", note).toString())
        if (res.code !in 200..299) fail(res)
        return res.body.trim().trim('"')
    }

    suspend fun uploadChunk(userId: String, sessionId: String, seq: Int, bytes: ByteArray, durationMs: Int) {
        val path = "$userId/$sessionId/$seq.m4a"
        val token = auth.accessToken()
        val up = SupabaseHttp.requestBytes("POST", "/storage/v1/object/sos-audio/$path", bytes, "audio/mp4", token, mapOf("x-upsert" to "true"))
        if (up.code !in 200..299) throw AuthException("অডিও পাঠানো যায়নি (সার্ভার কোড ${up.code})।")
        val res = call(
            "/rest/v1/rpc/sos_add_chunk",
            JSONObject().put("p_session", sessionId).put("p_seq", seq).put("p_path", path).put("p_duration_ms", durationMs).toString()
        )
        if (res.code !in 200..299) fail(res)
    }

    suspend fun end(sessionId: String) {
        val res = call("/rest/v1/rpc/sos_end", JSONObject().put("p_session", sessionId).toString())
        if (res.code !in 200..299) fail(res)
    }

    suspend fun sessions(): List<SosSession> {
        val res = call("/rest/v1/rpc/admin_sos_sessions")
        if (res.code !in 200..299) fail(res)
        val arr = JSONArray(res.body)
        return (0 until arr.length()).map {
            val o = arr.getJSONObject(it)
            SosSession(
                id = o.getString("id"), memberId = o.getString("member_id"),
                fullName = o.getString("full_name"), memberCode = o.getString("member_code"),
                phone = o.getString("phone"), roomNo = o.strOrNull("room_no"),
                fatherPhone = o.strOrNull("father_phone"), motherPhone = o.strOrNull("mother_phone"),
                kind = o.optString("kind"), note = o.strOrNull("note"),
                startedAt = o.strOrNull("started_at"), endedAt = o.strOrNull("ended_at"),
                active = o.optBoolean("active"), chunks = o.optInt("chunks", 0)
            )
        }
    }

    suspend fun chunks(sessionId: String): List<SosChunk> {
        val res = call("/rest/v1/rpc/admin_sos_chunks", JSONObject().put("p_session", sessionId).toString())
        if (res.code !in 200..299) fail(res)
        val arr = JSONArray(res.body)
        return (0 until arr.length()).map {
            val o = arr.getJSONObject(it)
            SosChunk(o.getInt("seq"), o.getString("path"), o.optInt("duration_ms", 0), o.strOrNull("created_at"))
        }
    }

    suspend fun downloadChunk(path: String): ByteArray? {
        val token = auth.accessToken()
        return SupabaseHttp.getBytes("/storage/v1/object/authenticated/sos-audio/$path", token)
    }
}
