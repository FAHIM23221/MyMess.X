package com.messerp.app.ui

import android.media.MediaPlayer
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.messerp.app.data.Dates
import com.messerp.app.data.Money
import com.messerp.app.data.SosState
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

fun sosKindLabel(kind: String): String = when (kind) {
    "SICK" -> "অসুস্থ"
    "ACCIDENT" -> "দুর্ঘটনা"
    "SAFETY" -> "নিরাপত্তা সমস্যা"
    else -> "জরুরি সাহায্য"
}

/** Live SOS screen: recording is visible, member can stop anytime. */
@Composable
fun SosScreen(vm: AppViewModel) {
    var nowMs by remember { mutableStateOf(System.currentTimeMillis()) }
    LaunchedEffect(Unit) {
        while (true) {
            nowMs = System.currentTimeMillis()
            if (!SosState.active) break
            delay(1000)
        }
    }
    val elapsedSec = if (SosState.startedAtMs > 0) ((nowMs - SosState.startedAtMs) / 1000).coerceAtLeast(0) else 0
    AppScaffold(vm, 0, "SOS অডিও", "জরুরি") {
        MessageText(vm)
        AppCard {
            Text("🔴 SOS অডিও চলছে", fontWeight = FontWeight.Bold, fontSize = 18.sp, color = MaterialTheme.colorScheme.error)
            Text(
                "আপনার ফোনের অডিও অ্যাডমিনদের কাছে যাচ্ছে। সময়: " +
                    Money.bn((elapsedSec / 60).toString()) + " মিনিট " + Money.bn((elapsedSec % 60).toString()) + " সেকেন্ড" +
                    " · পাঠানো অংশ: " + Money.bn(SosState.sentChunks.toString()) + "টি",
                fontSize = 13.sp
            )
            Text(
                "এই পর্দা থেকে বের হলেও অডিও চলতে থাকবে (নোটিফিকেশন দেখা যাবে)। ১০ মিনিট পর নিজে বন্ধ হয়ে যাবে।",
                fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            PrimaryButton("SOS অডিও বন্ধ করুন", true) { vm.stopSos() }
        }
    }
}

/** SOS sessions list (admin + developer). */
@Composable
fun SosSessionsSection(vm: AppViewModel) {
    LaunchedEffect(Unit) { vm.loadSosSessions() }
    SectionTitle("SOS অডিও")
    if (vm.sosSessions.isEmpty()) {
        Text("কোনো SOS রেকর্ডিং নেই।", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
    vm.sosSessions.forEach { s ->
        AppCard {
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Text(s.fullName + " (" + s.memberCode + ")", fontWeight = FontWeight.Bold)
                StatusChip(if (s.active) "চলছে" else "শেষ", positive = s.active)
            }
            Text(
                sosKindLabel(s.kind) + " · " + (s.startedAt?.let { Dates.bnDateTime(it) } ?: "") +
                    " · " + Money.bn(s.chunks.toString()) + "টি অংশ",
                fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            OutlinedButton(onClick = { vm.openSosListen(s) }, modifier = Modifier.fillMaxWidth()) { Text("শুনুন") }
        }
    }
}

/** Listen to one SOS session, near-live while it is active. */
@Composable
fun SosListenScreen(vm: AppViewModel) {
    val session = vm.sosListenSession
    var playingSeq by remember { mutableStateOf<Int?>(null) }
    var autoPlay by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val player = remember { MediaPlayer() }

    DisposableEffect(Unit) {
        onDispose {
            try { player.stop() } catch (e: Exception) { }
            player.release()
        }
    }
    LaunchedEffect(session?.id) {
        while (true) {
            delay(10_000)
            vm.refreshSosChunks()
        }
    }

    fun playSeq(seq: Int) {
        val chunk = vm.sosChunks.firstOrNull { it.seq == seq } ?: return
        scope.launch {
            val file = vm.downloadSosChunk(chunk.path) ?: return@launch
            try {
                player.reset()
                player.setDataSource(file.absolutePath)
                player.setOnCompletionListener {
                    playingSeq = null
                    if (autoPlay) playSeq(seq + 1)
                }
                player.prepare()
                player.start()
                playingSeq = seq
            } catch (e: Exception) {
                playingSeq = null
            }
        }
    }

    AppScaffold(vm, 0, "SOS শুনুন", "অ্যাডমিন") {
        MessageText(vm)
        if (session == null) {
            Text("লোড হচ্ছে...")
            return@AppScaffold
        }
        AppCard {
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Text(session.fullName + " (" + session.memberCode + ")", fontWeight = FontWeight.Bold, fontSize = 16.sp)
                StatusChip(if (session.active) "চলছে" else "শেষ", positive = session.active)
            }
            Text(
                sosKindLabel(session.kind) + " · " + (session.startedAt?.let { Dates.bnDateTime(it) } ?: "") +
                    (session.roomNo?.let { " · রুম $it" } ?: ""),
                fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            session.note?.let { Text(it, fontSize = 13.sp) }
            Text("সদস্যের ফোন: " + Money.bn(session.phone), fontSize = 13.sp)
            CallButtons(session.phone)
            session.fatherPhone?.let {
                Text("বাবা: " + Money.bn(it), fontSize = 13.sp)
                CallButtons(it)
            }
            session.motherPhone?.let {
                Text("মা: " + Money.bn(it), fontSize = 13.sp)
                CallButtons(it)
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            PrimaryButton(if (autoPlay) "একটানা শোনা বন্ধ করুন" else "সব একটানা শুনুন", vm.sosChunks.isNotEmpty()) {
                autoPlay = !autoPlay
                if (autoPlay) playSeq(vm.sosChunks.first().seq)
                else {
                    try { player.stop() } catch (e: Exception) { }
                    playingSeq = null
                }
            }
            OutlinedButton(onClick = { vm.refreshSosChunks() }) { Text("নতুন অংশ দেখুন") }
        }
        if (vm.sosChunks.isEmpty()) {
            Text("এখনো কোনো অডিও অংশ আসেনি।", fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        vm.sosChunks.forEach { c ->
            AppCard {
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    Text("অংশ " + Money.bn(c.seq.toString()), fontWeight = FontWeight.SemiBold)
                    Text(
                        Money.bn((c.durationMs / 1000).toString()) + " সেকেন্ড · " + (c.createdAt?.let { Dates.bnDateTime(it) } ?: ""),
                        fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant
                    )
                }
                OutlinedButton(
                    onClick = {
                        if (playingSeq == c.seq) {
                            try { player.stop() } catch (e: Exception) { }
                            playingSeq = null
                            autoPlay = false
                        } else {
                            autoPlay = false
                            playSeq(c.seq)
                        }
                    },
                    modifier = Modifier.fillMaxWidth()
                ) { Text(if (playingSeq == c.seq) "বন্ধ করুন" else "শুনুন") }
            }
        }
    }
}
