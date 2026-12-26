package app.twogether.core

import java.io.File
import java.time.Instant
import kotlinx.serialization.Serializable
import kotlin.test.*

class ReminderTest {
    @Serializable data class Case(val now: String, val valid: Boolean)
    @Serializable data class Input(
        val version: Int, val state: Snapshot, val window: ReminderWindow, val cases: List<Case>,
    )

    @Test fun personalReminderStaysInsideItsWindow() {
        val input = Wire.format.decodeFromString<Input>(File("../../shared/reminder-v1.json").readText())
        assertEquals(1, input.version)
        val ticket = ReminderTicket(input.state.me.id, input.window)
        val zone = input.window.zone
        for (case in input.cases) {
            val now = Instant.parse(case.now)
            assertEquals(case.valid, ticket.accepts(ticket.id, input.state, zone, now))
            assertFalse(ticket.accepts("old", input.state, zone, now))
            assertFalse(ticket.accepts(ticket.id, null, zone, now))
            assertFalse(ticket.accepts(ticket.id, input.state, "UTC", now))
            assertFalse(ticket.copy(person = "other").accepts(ticket.id, input.state, zone, now))
            val answered = input.state.copy(today = input.state.today?.copy(state = Phase.Waiting))
            assertFalse(ticket.accepts(ticket.id, answered, zone, now))
            val pairedAgain = input.state.copy(pair = input.state.pair?.copy(id = "new"))
            assertFalse(ticket.accepts(ticket.id, pairedAgain, zone, now))
        }
    }
}
