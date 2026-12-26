package app.twogether.android

import android.Manifest
import android.content.pm.PackageManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import app.twogether.core.*
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private val LocalNotePlayer = staticCompositionLocalOf<NotePlayer> { error("Missing audio session") }

@Composable
private fun OnLeave(cancel: () -> Unit) {
    val current by rememberUpdatedState(cancel)
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    DisposableEffect(lifecycle) {
        val observer = LifecycleEventObserver { _, event -> if (event == Lifecycle.Event.ON_STOP) current() }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer); current() }
    }
}

@Composable
fun WithNotePlayer(model: LetterViewModel, content: @Composable () -> Unit) {
    val context = LocalContext.current.applicationContext
    val player = remember(model) { NotePlayer(context, model.letters) }
    OnLeave { player.stop() }
    CompositionLocalProvider(LocalNotePlayer provides player, content = content)
}

@Composable
private fun Playback(id: String, label: String, fetch: suspend () -> ByteArray?) {
    val player = LocalNotePlayer.current
    val active = player.current == id
    val coroutine = rememberCoroutineScope()
    DisposableEffect(id, player) {
        onDispose { if (player.current == id) player.stop() }
    }
    TextButton(
        onClick = {
            if (active) player.stop()
            else coroutine.launch { player.play(id, fetch) }
        },
        modifier = Modifier.heightIn(min = 48.dp)
    ) {
        Text(when { active && player.preparing -> "Cancel loading"; active -> "Stop playback"; else -> label })
    }
}

@Composable
fun ReplyNote(model: LetterViewModel, day: Day, author: String, reply: Reply, mine: Boolean) {
    Note(author, reply.text, !mine, reply.reaction) {
        if (Demo.enabled && reply.voice && day.unlocked) {
            Playback(day.id + mine, if (mine) "Play your voice note" else "Play " + author + "’s voice note") {
                model.letters.listen(day, mine)
            }
        }
    }
}

@Composable
fun VoiceControls(model: LetterViewModel, state: LetterState, recording: Boolean, setRecording: (Boolean) -> Unit) {
    val key = state.snapshot?.key ?: return
    val context = LocalContext.current
    val microphone = remember(key) { NoteRecorder(context.applicationContext) }
    val player = LocalNotePlayer.current
    val focus = LocalFocusManager.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    var seconds by remember(key) { mutableIntStateOf(0) }
    fun cancel() {
        microphone.cancel()
        setRecording(false)
        seconds = 0
    }
    fun unavailable() {
        cancel()
        model.letters.notice("Couldn’t save this recording. You can try again or write instead.")
    }
    fun finish() {
        try {
            val clip = microphone.finish()
            setRecording(false)
            model.run { attach(key, clip) }
        } catch (_: Exception) { unavailable() }
    }
    fun start() {
        if (!lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED) ||
            model.letters.state.value.snapshot?.key != key || model.letters.state.value.busy) return
        focus.clearFocus()
        player.stop()
        try {
            microphone.begin(::finish, ::unavailable)
            seconds = 0
            setRecording(true)
        } catch (_: Exception) { unavailable() }
    }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) start()
        else model.letters.notice("Microphone access is off. You can still write a note or enable access in Settings.")
    }
    OnLeave { cancel() }
    LaunchedEffect(recording) {
        while (recording) {
            delay(200)
            seconds = microphone.elapsed
            if (seconds >= VoiceDraft.maxSeconds) { finish(); break }
        }
    }
    val draft = state.voice
    if (recording) {
        Text("Recording · " + seconds + " of 45 seconds", style = MaterialTheme.typography.titleMedium)
        LinearProgressIndicator(progress = { seconds / 45f }, modifier = Modifier.fillMaxWidth())
        Row(horizontalArrangement = Arrangement.spacedBy(Spacing.gap)) {
            FilledTonalButton(onClick = ::finish, enabled = seconds > 0) { Text("Stop") }
            TextButton(onClick = ::cancel) { Text("Cancel") }
        }
    } else if (draft != null) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(Spacing.micro)) {
            Playback("preview", "Preview · " + draft.seconds + " sec") { draft.bytes() }
            TextButton(enabled = !state.busy, onClick = {
                player.stop()
                model.run { attach(key, null) }
            }) { Text("Discard recording") }
        }
        Detail("Only you can hear this preview. Discard it to record again.")
    } else {
        TextButton(enabled = !state.busy, onClick = {
            if (ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED)
                start()
            else permission.launch(Manifest.permission.RECORD_AUDIO)
        }, modifier = Modifier.heightIn(min = 48.dp)) { Text("Record a voice note · 45 sec") }
    }
}
