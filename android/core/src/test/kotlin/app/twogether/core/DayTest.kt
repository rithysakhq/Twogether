package app.twogether.core

import kotlinx.serialization.json.Json
import kotlin.test.*

class DayTest {
    @Test fun oneAnswerIsNeverAReveal() {
        val day = Json.decodeFromString<Day>(
            """{"id":"2026-06-01","prompt":"paper-01","question":"What made you stop and smile?","reset":"2026-06-01T14:00:00Z","state":"waiting","mine":{"text":"The dog at the gate.","voice":false},"favourite":false,"skipRequested":false,"partnerSkip":false}"""
        )
        assertNull(day.theirs)
        assertFalse(day.unlocked)
        assertEquals("2026-06-01T14:00:00Z", day.resetTime.toString())
    }
}
