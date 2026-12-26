package app.twogether.core

import java.io.File
import kotlinx.serialization.Serializable
import kotlin.test.*

class SundayTest {
    @Serializable data class Vector(val version: Int, val page: SundayLetter, val draft: String)

    @Test fun weeklyLetterIsOrderedAndPrivate() {
        val file = File("../../shared/sunday-v1.json")
        val vector = Wire.format.decodeFromString<Vector>(file.readText())
        assertEquals(1, vector.version)
        val page = vector.page.validated("writer", "first-pair")
        assertEquals(vector.draft, page.compose("Fern", "Mika"))
        assertEquals(listOf("2030-04-01", "2030-04-07"), page.key.days)
        assertFailsWith<ServiceFailure> { page.validated("visitor", page.pairId) }
        assertFailsWith<ServiceFailure> { page.validated(page.author, "new") }
        for (ending in listOf("2030-04-07", "2030-04-14", "not-a-day", "2030-04-08")) {
            val bad = page.copy(ending = ending,
                entries = if (ending == page.ending) page.entries.reversed() else page.entries)
            assertFailsWith<ServiceFailure> { bad.validated(page.author, page.pairId) }
        }
        assertEquals(2L, CivilDate.distance("2026-03-07", "2026-03-09"))
        assertNull(CivilDate.parse("2027-02-29"))
    }
}
