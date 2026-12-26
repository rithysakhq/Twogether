package app.twogether.core

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import java.time.Instant

@Serializable
data class Day(
    val id: String,
    val prompt: String,
    val question: String,
    val reset: String,
    val state: Phase,
    val mine: Reply? = null,
    val theirs: Reply? = null,
    val favourite: Boolean,
    val skipRequested: Boolean,
    val partnerSkip: Boolean,
) {
    val unlocked: Boolean get() = state == Phase.Revealed && mine != null && theirs != null
    val resetTime: Instant get() = Instant.parse(reset)
}

@Serializable
enum class Phase {
    @SerialName("open") Open,
    @SerialName("waiting") Waiting,
    @SerialName("revealed") Revealed,
    @SerialName("skipped") Skipped,
}

@Serializable
data class Reply(val text: String, val voice: Boolean, val reaction: String? = null)
