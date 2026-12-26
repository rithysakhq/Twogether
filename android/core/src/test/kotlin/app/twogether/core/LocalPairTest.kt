package app.twogether.core

import java.io.File
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.*
import org.junit.Assume.assumeTrue
import kotlin.test.*

class LocalPairTest {
    @Test fun reverseBothRoles() = runBlocking {
        val bridge = System.getenv("TW_BRIDGE")
        assumeTrue("Requires explicit local companion test", bridge != null)
        val folder = File(requireNotNull(bridge))
        val api = LocalService(enabled = true, emulator = false)
        fun write(marker: String) { File(folder, marker).writeText("ready") }
        suspend fun waitFor(marker: String): String {
            repeat(900) {
                val value = File(folder, marker)
                if (value.exists() && value.length() > 0) return value.readText()
                delay(100)
            }
            error("The local peer did not reach the next step")
        }
        suspend fun person(name: String): Session {
            val email = name.lowercase() + "@example.test"
            api.requestCode(email)
            val mail = Wire.format.parseToJsonElement(File(folder, email).readText()).jsonObject
            val current = api.verify(email, mail.getValue("token").jsonPrimitive.content)
            api.snapshot(current, Operation.Profile, mapOf("name" to name, "zone" to "America/Los_Angeles"))
            return current
        }
        val me = person("Mika")
        val guest = person("Jo")
        var prior: String? = null
        for (turn in 1..2) {
            val invite = waitFor("invite-" + turn)
            val state = api.snapshot(me, Operation.Join, mapOf("code" to invite))
            val key = requireNotNull(state.key)
            assertNotEquals(prior, key.pair)
            prior = key.pair
            val args = key.arguments
            assertEquals("Fern", state.pair?.partner)
            assertEquals("Australia/Brisbane", state.pair?.zone)
            assertTrue(api.page(me, args).memories.isEmpty())
            assertFailsWith<ServiceFailure> { api.page(guest, args) }.also { assertEquals("pair_changed", it.code) }
            write("joined-" + turn)
            val voice = System.getenv("TW_TEST_VOICE") == "1"
            val answer = args.toMutableMap().apply {
                put("text", "The rosemary by our gate")
                if (voice) put("audio", VoiceDraft.create(File(folder, "south.m4a").readBytes(), 1).encoded)
            }
            if (turn == 1) {
                waitFor("sealed-" + turn)
                val locked = api.post(me, Operation.State)
                assertFalse(locked.toString().contains("loaf"))
                assertNull(api.snapshot(me).today?.theirs)
                assertTrue(api.page(me, args).memories.isEmpty())
                if (voice) assertFailsWith<ServiceFailure> {
                    api.post(me, Operation.Audio, args + ("speaker" to "theirs"))
                }.also { assertEquals("locked", it.code) }
                val start = System.nanoTime()
                assertTrue(api.snapshot(me, Operation.Answer, answer).today?.unlocked == true)
                println("Kotlin second send to decoded reveal (ms) " + (System.nanoTime() - start) / 1e6)
                write("replied-" + turn)
            } else {
                assertEquals(Phase.Waiting, api.snapshot(me, Operation.Answer, answer).today?.state)
                write("sealed-" + turn)
                waitFor("replied-" + turn)
            }
            assertEquals("A warm loaf on the walk home", api.page(me, args).memories.single().theirs?.text)
            if (voice) {
                val memory = api.page(me, args).memories.single()
                assertTrue(api.audio(me,key.pair,memory,false).contentEquals(File(folder, "north.m4a").readBytes()))
                assertTrue(api.audio(me,key.pair,memory,true).contentEquals(File(folder, "south.m4a").readBytes()))
                assertFailsWith<ServiceFailure> { api.audio(guest, key.pair, memory, false) }
            }
            assertEquals(1, api.snapshot(me).pair?.streak)
            if (System.getenv("TW_SIMULATOR_PAIR") == "1") {
                assertNull(state.pair?.visit)
                if (turn == 1) {
                    val update = api.snapshot(me, Operation.Visit,
                        mapOf("pair" to key.pair, "expected" to "", "visit" to key.day))
                    assertEquals(key.day, update.pair?.visit)
                }
            }
            write("checked-" + turn)
            waitFor("ended-" + turn)
            assertFailsWith<ServiceFailure> { api.page(me, args) }.also { assertEquals("pair_changed", it.code) }
            write("denied-" + turn)
        }
        api.signOut(me)
        api.signOut(guest)
    }
}
