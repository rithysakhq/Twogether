package app.twogether.core

import java.util.Base64
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.jsonPrimitive

/** Only short AAC in an MPEG-4 container. The decoder still verifies playback.
 * No files, URLs or bytes from other people are retained in local state. */
@Serializable
data class VoiceDraft(val encoded: String, val seconds: Int) {
    fun bytes(): ByteArray = decode(encoded)
    override fun toString() = "VoiceDraft(redacted)"

    companion object {
        const val maxSeconds = 45
        const val maxBytes = 524288

        fun create(data: ByteArray, seconds: Int): VoiceDraft {
            validate(data)
            if (seconds !in 1..maxSeconds) throw ServiceFailure("audio_invalid")
            return VoiceDraft(Base64.getEncoder().encodeToString(data), seconds)
        }

        fun decode(value: String): ByteArray {
            if (value.length > 699052) throw ServiceFailure("audio_invalid")
            val bytes = try { Base64.getDecoder().decode(value) }
                catch (_: IllegalArgumentException) { throw ServiceFailure("audio_invalid") }
            validate(bytes)
            return bytes
        }

        private fun validate(value: ByteArray) {
            if (value.size !in 16..maxBytes || String(value, 4, 4, Charsets.US_ASCII) != "ftyp")
                throw ServiceFailure("audio_invalid")
        }
    }
}

suspend fun Letters.audio(session: Session, pair: String, day: Day, mine: Boolean): ByteArray {
    if (!day.unlocked || (if (mine) day.mine else day.theirs)?.voice != true) throw ServiceFailure("locked")
    val args = mapOf("pair" to pair, "day" to day.id, "speaker" to if (mine) "mine" else "theirs")
    val clip = post(session, Operation.Audio, args)["audio"]?.jsonPrimitive?.content ?: throw ServiceFailure("locked")
    return VoiceDraft.decode(clip)
}
