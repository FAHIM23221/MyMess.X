package com.messerp.app.data

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.MediaRecorder
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import com.messerp.app.MainActivity
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.io.File

/** Live state of the SOS recording, read by the UI. */
object SosState {
    @Volatile var active: Boolean = false
    @Volatile var sessionId: String? = null
    @Volatile var startedAtMs: Long = 0L
    @Volatile var sentChunks: Int = 0
}

/**
 * Member-initiated SOS audio. Records 20-second segments and uploads them
 * while a persistent notification and the in-app SOS screen show recording
 * is on. The member stops it anytime; it also stops itself after 10 minutes.
 */
class SosAudioService : Service() {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private var job: Job? = null
    private var recorder: MediaRecorder? = null
    private var sessionId: String = ""
    private var userId: String = ""
    @Volatile private var stopping = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> stopSos()
            ACTION_START -> {
                sessionId = intent.getStringExtra(EXTRA_SESSION) ?: ""
                userId = intent.getStringExtra(EXTRA_USER) ?: ""
                if (sessionId.isNotEmpty() && userId.isNotEmpty()) startSos()
            }
        }
        return START_NOT_STICKY
    }

    private fun startSos() {
        if (SosState.active) return
        stopping = false
        SosState.active = true
        SosState.sessionId = sessionId
        SosState.startedAtMs = System.currentTimeMillis()
        SosState.sentChunks = 0
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(NOTIF_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
        } else {
            startForeground(NOTIF_ID, notification)
        }
        job = scope.launch { recordLoop() }
    }

    private suspend fun recordLoop() {
        val repo = SosRepository(AuthRepository(SessionStore(applicationContext)))
        var seq = 1
        val deadline = System.currentTimeMillis() + MAX_MS
        while (!stopping && System.currentTimeMillis() < deadline) {
            val file = File(cacheDir, "sos-$sessionId-$seq.m4a")
            val started = System.currentTimeMillis()
            try {
                startRecorder(file)
            } catch (e: Exception) {
                break
            }
            var waited = 0L
            while (!stopping && waited < SEGMENT_MS) {
                delay(250)
                waited += 250
            }
            val duration = (System.currentTimeMillis() - started).toInt()
            stopRecorder()
            if (file.exists() && file.length() > 1024 && duration >= 1500) {
                try {
                    repo.uploadChunk(userId, sessionId, seq, file.readBytes(), duration)
                    SosState.sentChunks = seq
                } catch (e: Exception) {
                    // Segment lost; keep recording the next one.
                }
            }
            file.delete()
            seq++
        }
        try {
            repo.end(sessionId)
        } catch (e: Exception) {
            // Server expires the session after 15 minutes anyway.
        }
        SosState.active = false
        SosState.sessionId = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun startRecorder(file: File) {
        @Suppress("DEPRECATION")
        val rec = MediaRecorder()
        rec.setAudioSource(MediaRecorder.AudioSource.MIC)
        rec.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
        rec.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
        rec.setAudioEncodingBitRate(64_000)
        rec.setAudioSamplingRate(16_000)
        rec.setOutputFile(file.absolutePath)
        rec.prepare()
        rec.start()
        recorder = rec
    }

    private fun stopRecorder() {
        try {
            recorder?.stop()
        } catch (e: Exception) {
            // Too-short segment; file is discarded by the caller.
        }
        try {
            recorder?.release()
        } catch (e: Exception) {
        }
        recorder = null
    }

    private fun stopSos() {
        stopping = true
    }

    override fun onDestroy() {
        stopping = true
        stopRecorder()
        SosState.active = false
        super.onDestroy()
    }

    private fun buildNotification(): Notification {
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && nm != null) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "SOS অডিও", NotificationManager.IMPORTANCE_HIGH)
            )
        }
        val openIntent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val openPending = PendingIntent.getActivity(
            this, 1, openIntent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val stopIntent = Intent(this, SosAudioService::class.java).setAction(ACTION_STOP)
        val stopPending = PendingIntent.getService(
            this, 2, stopIntent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        return NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .setContentTitle("SOS অডিও চলছে")
            .setContentText("আপনার অডিও অ্যাডমিনদের কাছে যাচ্ছে। বন্ধ করতে এখানে চাপুন।")
            .setOngoing(true)
            .setContentIntent(openPending)
            .addAction(android.R.drawable.ic_media_pause, "বন্ধ করুন", stopPending)
            .build()
    }

    companion object {
        const val ACTION_START = "com.messerp.app.SOS_START"
        const val ACTION_STOP = "com.messerp.app.SOS_STOP"
        const val EXTRA_SESSION = "session_id"
        const val EXTRA_USER = "user_id"
        private const val CHANNEL = "sos_audio"
        private const val NOTIF_ID = 77
        private const val SEGMENT_MS = 20_000L
        private const val MAX_MS = 10 * 60 * 1000L
    }
}
