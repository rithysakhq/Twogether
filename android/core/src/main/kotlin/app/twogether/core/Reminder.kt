package app.twogether.core

import java.time.Instant
import java.util.UUID
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.decodeFromJsonElement

data class ReminderChoice(val zone: String, val minute: Int, val quietFrom: Int, val quietUntil: Int) {
    fun arguments(key: DraftKey) = key.arguments + mapOf(
        "minute" to minute.toString(), "quietFrom" to quietFrom.toString(),
        "quietUntil" to quietUntil.toString(), "zone" to zone,
    )
}

@Serializable data class ReminderWindow(
    val pairId: String, val day: String, val prompt: String, val reset: String,
    val zone: String, val fireAt: String, val validUntil: String,
) {
    val fire: Instant get() = Instant.parse(fireAt)
    val stop: Instant get() = Instant.parse(validUntil)

    fun current(state: Snapshot?, localZone: String, now: Instant): Boolean {
        val today = state?.today ?: return false
        if (today.state != Phase.Open || state.pair?.id != pairId || today.id != day ||
            today.prompt != prompt || today.reset != reset || localZone != zone) return false
        return runCatching {
            fire < stop && stop <= today.resetTime && stop <= fire.plusSeconds(3600) && now < stop
        }.getOrDefault(false)
    }
}

@Serializable data class ReminderTicket(
    val person: String, val window: ReminderWindow, val id: String = UUID.randomUUID().toString(),
) {
    fun accepts(identifier: String, state: Snapshot?, zone: String, now: Instant): Boolean =
        id == identifier && person == state?.me?.id && window.current(state, zone, now) && window.fire <= now

    override fun toString() = "ReminderTicket(redacted)"
}

interface ReminderDevice {
    fun schedule(ticket: ReminderTicket)
    fun cancel()
}

suspend fun Letters.reminder(choice: ReminderChoice, state: Snapshot, session: Session): ReminderTicket {
    val key = state.key ?: throw ServiceFailure("reminder_closed")
    if (key.person != session.user.id || state.today?.state != Phase.Open) throw ServiceFailure("reminder_closed")
    val window = Wire.format.decodeFromJsonElement<ReminderWindow>(
        post(session, Operation.Reminder, choice.arguments(key)))
    val now = Instant.now()
    if (!window.current(state, choice.zone, now) || window.fire <= now) throw ServiceFailure("reminder_closed")
    return ReminderTicket(key.person, window)
}
