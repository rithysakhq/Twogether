package app.twogether.android

import android.annotation.SuppressLint
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.*
import android.os.Build
import android.os.SystemClock
import androidx.compose.runtime.*
import androidx.core.content.ContextCompat
import app.twogether.core.*
import java.io.File
import java.io.RandomAccessFile
import kotlin.math.min

/** Keep only the open file descriptor. Unlink it before recording any input
 * so cancelling or killing the process cannot leave an unencrypted recording. */
class NoteRecorder(private val context: Context) {
    private var output: RandomAccessFile? = null
    private var recorder: MediaRecorder? = null
    private var startedAt = 0L
    val elapsed get() = ((SystemClock.elapsedRealtime() - startedAt) / 1000).toInt()
        .coerceIn(0, VoiceDraft.maxSeconds)

    @SuppressLint("MissingPermission") // caller checks at the point of use
    @Suppress("DEPRECATION")
    fun begin(finished: () -> Unit, failed: () -> Unit) {
        cancel()
        try {
            val file = File.createTempFile("voice-", ".m4a", context.noBackupFilesDir)
            try {
                output = RandomAccessFile(file, "rw")
                check(file.delete())
            } finally { if (file.exists()) file.delete() }
            val audio = if (Build.VERSION.SDK_INT >= 31) MediaRecorder(context) else MediaRecorder()
            recorder = audio
            audio.apply {
                setAudioSource(MediaRecorder.AudioSource.MIC)
                setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                setAudioChannels(1)
                setAudioSamplingRate(44100)
                setAudioEncodingBitRate(64000)
                setOutputFile(requireNotNull(output).fd)
                setMaxDuration(VoiceDraft.maxSeconds * 1000 + 500)
                setMaxFileSize(VoiceDraft.maxBytes.toLong())
                setOnInfoListener { source, what, _ ->
                    if (source === recorder && (what == MediaRecorder.MEDIA_RECORDER_INFO_MAX_DURATION_REACHED ||
                                what == MediaRecorder.MEDIA_RECORDER_INFO_MAX_FILESIZE_REACHED)) finished()
                }
                setOnErrorListener { source, _, _ -> if (source === recorder) { cancel(); failed() } }
                prepare()
                start()
            }
            startedAt = SystemClock.elapsedRealtime()
        } catch (problem: Exception) {
            cancel()
            throw problem
        }
    }

    fun finish(): VoiceDraft {
        val audio = requireNotNull(recorder)
        val file = requireNotNull(output)
        val seconds = elapsed.coerceAtLeast(1)
        try {
            audio.stop()
            val length = file.length()
            require(length in 16L..VoiceDraft.maxBytes.toLong())
            file.seek(0)
            val bytes = ByteArray(length.toInt())
            file.readFully(bytes)
            return try { VoiceDraft.create(bytes, seconds) } finally { bytes.fill(0) }
        } finally { cancel() }
    }

    fun cancel() {
        val old = recorder
        recorder = null
        runCatching { old?.release() }
        runCatching { output?.close() }
        output = null
    }
}

private class InMemorySource(private val bytes: ByteArray) : MediaDataSource() {
    override fun getSize(): Long = bytes.size.toLong()
    override fun readAt(position: Long, buffer: ByteArray, offset: Int, size: Int): Int {
        if (position < 0 || position >= bytes.size) return -1
        val count = min(size, bytes.size - position.toInt())
        bytes.copyInto(buffer, offset, position.toInt(), position.toInt() + count)
        return count
    }
    override fun close() { bytes.fill(0) }
}

/** One output at a time. Invalidate outstanding network reads whenever the
 * app goes into the background, the note disappears or playback is stopped. */
class NotePlayer(private val context: Context, private val letters: LetterController) {
    private val manager get() = context.getSystemService(AudioManager::class.java)
    private val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build()
    private val focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
        .setAudioAttributes(attributes).setWillPauseWhenDucked(true)
        .setOnAudioFocusChangeListener { if (it < 0) stop() }.build()
    private val disconnect = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) { stop() }
    }
    private var source: InMemorySource? = null
    private var player: MediaPlayer? = null
    private var hasFocus = false
    private var connected = false
    private var version = 0
    var current by mutableStateOf<String?>(null)
        private set
    var preparing by mutableStateOf(false)
        private set

    suspend fun play(id: String, fetch: suspend () -> ByteArray?) {
        stop()
        val ticket = version
        current = id
        preparing = true
        try {
            val bytes = fetch()
            if (ticket != version) { bytes?.fill(0); return }
            if (bytes == null) { stop(); return }
            source = InMemorySource(bytes)
            val audio = MediaPlayer()
            player = audio
            audio.setAudioAttributes(attributes)
            audio.setDataSource(requireNotNull(source))
            audio.setOnPreparedListener {
                if (ticket != version) return@setOnPreparedListener
                try {
                    check(it.duration in 1..(VoiceDraft.maxSeconds + 1) * 1000)
                    hasFocus = manager.requestAudioFocus(focus) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
                    check(hasFocus)
                    ContextCompat.registerReceiver(context, disconnect, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY),
                        ContextCompat.RECEIVER_NOT_EXPORTED)
                    connected = true
                    it.start()
                    preparing = false
                } catch (_: Exception) { failed() }
            }
            audio.setOnCompletionListener { if (ticket == version) stop() }
            audio.setOnErrorListener { _, _, _ -> if (ticket == version) failed(); true }
            audio.prepareAsync()
        } catch (cancelled: kotlinx.coroutines.CancellationException) {
            if (ticket == version) stop()
            throw cancelled
        } catch (_: Exception) {
            if (ticket == version) failed()
        }
    }

    private fun failed() {
        stop()
        letters.notice("This voice note couldn’t play. Try again in a moment.")
    }

    fun stop() {
        version++
        current = null
        preparing = false
        if (connected) runCatching { context.unregisterReceiver(disconnect) }
        connected = false
        runCatching { player?.release() }
        player = null
        source?.close()
        source = null
        if (hasFocus) runCatching { manager.abandonAudioFocusRequest(focus) }
        hasFocus = false
    }
}
