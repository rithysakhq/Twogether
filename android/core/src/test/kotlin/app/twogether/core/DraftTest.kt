package app.twogether.core

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.*
import kotlin.test.*

class DraftTest {
    private val clip = VoiceDraft.create(ByteArray(128).also { "ftypM4A ".toByteArray().copyInto(it, 4) }, 2)

    private class Memory : Vault {
        var data: String? = null
        override suspend fun read() = data
        override suspend fun write(value: String?) { data = value }
    }

    private class TestService : Letters {
        val me = Session("opaque-fixture", Session.User("one"))
        val open = Day("2026-07-19", "paper-01", "What made you smile?", "2026-07-20T00:00:00Z",
            Phase.Open, favourite = false, skipRequested = false, partnerSkip = false)
        var snapshot = Snapshot(Identity("one", "Ash", "UTC"),
            PairInfo("two", "Rae", "2026-07-18T00:00:00Z", "UTC", 0), open)
        var offline = false
        var attempts = 0
        var lastRequest: Map<String, String>? = null
        var audio: String? = null
        var audioRequests = 0

        override suspend fun requestCode(email: String) = Unit
        override suspend fun verify(email: String, code: String) = me
        override suspend fun signOut(session: Session) = Unit
        override suspend fun post(session: Session, op: Operation, args: Map<String, String>): JsonObject {
            if (op == Operation.Answer) {
                lastRequest = args
                attempts++
            }
            if (offline) throw ServiceFailure("offline")
            when (op) {
                Operation.Audio -> {
                    audioRequests++
                    return buildJsonObject { put("audio", audio ?: throw ServiceFailure("locked")) }
                }
                Operation.Answer -> {
                    val mine = Reply(args["text"].orEmpty(), "audio" in args)
                    snapshot = snapshot.copy(today = open.copy(mine = mine, state = Phase.Waiting))
                }
                Operation.State -> Unit
                else -> throw ServiceFailure("invalid")
            }
            return Wire.format.encodeToJsonElement(snapshot).jsonObject
        }
    }

    @Test fun rotateInvitationOnAnotherDevice() = runBlocking {
        val api = TestService()
        val vault = Memory()
        val controller = LetterController(api, vault, this)
        val offer = Invitation("synthetic", "2040-01-01T00:00:00Z", "revision")
        api.snapshot = Snapshot(api.snapshot.me, invite = offer, invitationId = offer.id)
        controller.start()
        controller.verify("")
        api.snapshot = api.snapshot.copy(invite = null)
        controller.refresh()
        assertEquals(offer, controller.state.value.invitation)
        api.snapshot = api.snapshot.copy(invitationId = "replacement")
        controller.refresh()
        assertNull(controller.state.value.invitation)
        val resumed = LetterController(api, vault, this)
        resumed.start()
        assertNull(resumed.state.value.invitation)
    }

    @Test fun rejectInvalidClipsAndKeepDiagnosticTextPrivate() {
        assertFailsWith<ServiceFailure> { VoiceDraft.create(ByteArray(42), 2) }
        assertFailsWith<ServiceFailure> { VoiceDraft.create(clip.bytes(), 46) }
        assertFailsWith<ServiceFailure> { VoiceDraft.decode("!not-a-clip") }
        assertFailsWith<ServiceFailure> { VoiceDraft.create(clip.bytes().copyOf(524289), 8) }
        assertFalse(clip.toString().contains(clip.encoded))
    }

    @Test fun voiceOnlyRetrySurvivesOfflineRelaunchAndClearsOnDelivery() = runBlocking {
        val api = TestService()
        val vault = Memory()
        val controller = LetterController(api, vault, this)
        controller.start()
        controller.verify("")
        val key = requireNotNull(api.snapshot.key)
        controller.attach(key,clip)
        api.offline = true
        controller.answer()
        assertTrue(controller.state.value.pending)
        assertTrue(controller.state.value.offline)
        val retry = LetterController(api, vault, this)
        retry.start()
        assertTrue(retry.state.value.pending)
        assertEquals(clip, retry.state.value.voice)
        val original = api.lastRequest
        api.offline = false
        retry.answer()
        assertEquals(original, api.lastRequest)
        assertEquals(2, api.attempts)
        assertEquals(Phase.Waiting, retry.state.value.snapshot?.today?.state)
        assertNull(retry.state.value.voice)
        assertFalse(requireNotNull(vault.data).contains(clip.encoded))
        retry.attach(key,clip)
        assertNull(retry.state.value.voice)
        retry.signOut()
        assertNull(vault.data)
    }

    @Test fun aClipCannotFollowAnAccountIntoAnotherPairOrDay() = runBlocking {
        val api = TestService()
        val vault = Memory()
        val controller = LetterController(api, vault, this)
        controller.start()
        controller.verify("")
        val oldKey = requireNotNull(api.snapshot.key)
        controller.attach(oldKey, clip)
        controller.attach(oldKey, null)
        assertNull(controller.state.value.voice)
        controller.attach(oldKey, clip)
        api.snapshot = api.snapshot.copy(today = api.open.copy(id = "2026-07-20", prompt = "paper-02"))
        controller.refresh()
        assertNull(controller.state.value.voice)
        controller.attach(oldKey, clip)
        assertNull(controller.state.value.voice)
        controller.attach(requireNotNull(api.snapshot.key),clip)
        api.snapshot = api.snapshot.copy(pair = null, today = null)
        controller.refresh()
        assertNull(controller.state.value.voice)
        assertFalse(requireNotNull(vault.data).contains(clip.encoded))
    }

    @Test fun playbackRechecksEveryTimeAndNeverPersistsTheOtherVoice() = runBlocking {
        val api = TestService()
        val vault = Memory()
        val controller = LetterController(api, vault, this)
        controller.start()
        controller.verify("")
        assertNull(controller.listen(api.open, false))
        assertEquals(0, api.audioRequests)
        val revealed = api.open.copy(state = Phase.Revealed, mine = Reply("Tea",false), theirs = Reply("",true))
        api.audio = clip.encoded
        api.snapshot = api.snapshot.copy(today = revealed)
        controller.refresh()
        assertContentEquals(clip.bytes(),controller.listen(revealed,false))
        assertFalse(requireNotNull(vault.data).contains(clip.encoded))
        api.audio = null
        assertNull(controller.listen(revealed,false))
        assertEquals(2,api.audioRequests)
        controller.signOut()
        assertNull(controller.listen(revealed,false))
    }
}
