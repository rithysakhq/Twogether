package app.twogether.core

import java.io.File
import kotlinx.serialization.Serializable
import kotlin.test.*

class InviteTest {
    @Serializable data class Vector(val url: String, val code: String?)
    @Serializable data class Vectors(val version: Int, val cases: List<Vector>)

    @Test fun externalInvitesHaveOneExactShape() {
        val vectors = Wire.format.decodeFromString<Vectors>(File("../../shared/invites-v1.json").readText())
        assertEquals(1, vectors.version)
        for (case in vectors.cases) assertEquals(case.code, InviteInput.link(case.url))
        assertEquals("A10FC39BB2", InviteInput.manual(" a10fc-39bb2 "))
        assertNull(InviteInput.manual("a10fc39bb2?"))
        assertNull(InviteInput.manual("１２３４５６７８９０"))
    }
}
