package app.twogether.core

import java.time.Instant
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable data class Identity(val id: String, val name: String, val zone: String, val language: String = "en")
@Serializable data class PairInfo(
    val id: String, val partner: String, val since: String, val zone: String, val streak: Int, val visit: String? = null,
)
@Serializable data class Invitation(val code: String, val expires: String, val id: String? = null) {
    fun valid(now: Instant = Instant.now()) = Instant.parse(expires).isAfter(now)
}
@Serializable data class Snapshot(
    val me: Identity,
    val pair: PairInfo? = null,
    val today: Day? = null,
    val invite: Invitation? = null,
    val invitationId: String? = null,
) {
    fun validated(session: Session): Snapshot {
        if (me.id != session.user.id || (pair == null) != (today == null) || today?.consistent == false)
            throw ServiceFailure("invalid")
        if (pair?.visit != null && CivilDate.parse(pair.visit) == null) throw ServiceFailure("invalid")
        return this
    }

    val key: DraftKey? get() = if (pair == null || today == null) null
        else DraftKey(me.id, pair.id, today.id, today.prompt)
}

@Serializable data class Page(val pairId: String, val memories: List<Day>, val next: String? = null)

@Serializable data class Session(@SerialName("access_token") val accessToken: String, val user: User) {
    @Serializable data class User(val id: String)
    override fun toString() = "Session(redacted)"
}

@Serializable data class DraftKey(val person: String, val pair: String, val day: String, val prompt: String) {
    val arguments get() = mapOf("pair" to pair, "day" to day, "prompt" to prompt)
}

@Serializable data class PrivateDraft(val key: DraftKey, val text: String, val pending: Boolean, val voice: VoiceDraft? = null) {
    override fun toString() = "PrivateDraft(redacted)"
}

val Day.consistent: Boolean get() = when (state) {
    Phase.Open, Phase.Skipped -> mine == null && theirs == null && !favourite
    Phase.Waiting -> mine != null && theirs == null && !favourite
    Phase.Revealed -> unlocked
}

enum class Operation(val wire: String) {
    State("state"), Profile("profile"), Invite("invite"), CancelInvite("cancelInvite"),
    Join("join"), Answer("answer"), Skip("skip"), History("history"), React("react"),
    Favourite("favourite"), Unpair("unpair"), Delete("delete"), Export("export"), Audio("audio"),
    Language("language"), Visit("visit"), Reminder("reminder")
}

class ServiceFailure(val code: String) : Exception(code) {
    val guidance get() = when (code) {
        "signed_out" -> "Please sign in again. Your session has ended."
        "local_email" -> "Use a local address ending in @example.test."
        "invalid_code" -> "That code didn’t work. Try again or request a new one."
        "name_required" -> "Enter a first name of up to 48 characters."
        "slow_down" -> "Take a little break. Try again in 15 minutes."
        "self" -> "That’s your own code. Enter your partner’s instead."
        "invite_changed" -> "Your invitation changed on another device. Check the latest one before trying again."
        "reminder_time" -> "Choose another time before the next question and two different quiet times."
        "quiet_hours" -> "That time is inside your quiet hours. Choose a different time."
        "reminder_closed" -> "This question is no longer open for reminders."
        "reminder_denied" -> "Notifications are off. You can allow them in Settings whenever you like."
        "reminder_failed" -> "We couldn’t set a reminder on this device. Please try again."
        "expired" -> "That invitation is no longer available. Ask for a fresh code."
        "already_paired" -> "One of you is already paired. No connections were changed."
        "pair_changed" -> "Your connection changed. Refresh to see who you’re paired with."
        "day_changed" -> "A new day has started. Yesterday’s draft wasn’t sent."
        "already_sent" -> "An answer was already sent from another device."
        "skip_closed" -> "You can skip only before either of you answers."
        "skipped" -> "You both chose to skip today."
        "length" -> "Write between 1 and 1,500 characters or add a voice note."
        "visit_changed" -> "The date changed on another device. Check the new plan and try again."
        "visit_date" -> "Choose today or a future date in your shared time zone."
        "timezone" -> "Choose a time zone from the list."
        "locked" -> "This opens after both of you have answered."
        "audio_invalid" -> "That recording couldn’t be read. Try a shorter note."
        "secure_storage" -> "Private storage is unavailable. Your changes haven’t been saved."
        "offline" -> "Can’t reach the local service. Check the connection and try again."
        "preview" -> "Only the example is available in this build."
        else -> "We couldn’t complete that. Please try again."
    }
}
