package app.twogether.core

import java.io.File
import kotlinx.serialization.Serializable
import kotlin.test.*

class VectorTest {
    @Serializable data class Vector(val day: Day, val valid: Boolean, val unlocked: Boolean)
    @Serializable data class Vectors(val version: Int, val cases: List<Vector>)
    @Test fun sharedContract() {
        val data = File("../../shared/contract-v1.json").readText()
        val vectors = Wire.format.decodeFromString<Vectors>(data)
        assertEquals(1, vectors.version)
        assertTrue(vectors.cases.size >= 8)
        for (case in vectors.cases) {
            assertEquals(case.valid, case.day.consistent)
            assertEquals(case.unlocked, case.day.unlocked)
        }
    }
}
