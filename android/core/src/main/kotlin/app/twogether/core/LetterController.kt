package app.twogether.core

import java.time.ZoneId
import java.time.Instant
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.jsonPrimitive

fun defaultTimeZone(): String = ZoneId.systemDefault().id.takeIf { "/" in it } ?: "UTC"

enum class Step { Welcome, Sealed, Example, Email, Code, Name, Pair, Home }
enum class Destination { Today, Memories, Us }

interface Vault {
    suspend fun read(): String?
    suspend fun write(value: String?)
}

@Serializable private data class LocalState(
    val session: Session,
    val open: Snapshot?,
    val invite: Invitation?,
    val draft: PrivateDraft?,
    val weekly: List<SundayDraft> = emptyList(),
    val reminder: ReminderTicket? = null,
)

data class LetterState(
    val starting: Boolean = true,
    val busy: Boolean = false,
    val offline: Boolean = false,
    val step: Step = Step.Welcome,
    val snapshot: Snapshot? = null,
    val invitation: Invitation? = null,
    val incomingCode: String? = null,
    val reminder: ReminderTicket? = null,
    val openToday: Boolean = false,
    val name: String = "",
    val email: String = "",
    val codeRequested: Boolean = false,
    val draft: String = "",
    val voice: VoiceDraft? = null,
    val pending: Boolean = false,
    val message: String? = null,
    val history: List<Day> = emptyList(),
    val next: String? = null,
    val loadingHistory: Boolean = false,
    val search: String = "",
    val favouritesOnly: Boolean = false,
) {
    val length: Int get() = draft.codePointCount(0, draft.length)
    override fun toString() = "LetterState(redacted)"
}

/** Calls from the lifecycle-aware owner run on the main dispatcher.
 * Never save credentials, names or drafts into Android's SavedStateHandle. */
class LetterController(
    private val api: Letters,
    private val vault: Vault,
    private val scope: CoroutineScope,
    private val device: ReminderDevice? = null,
) {
    private val mutable = MutableStateFlow(LetterState())
    val state = mutable.asStateFlow()
    private val view get() = mutable.value
    private var session: Session? = null
    private var revision = 0L
    private var searchVersion = 0L
    private var draftJob: Job? = null
    private val vaultLock = Mutex()
    private var weekly = emptyList<SundayDraft>()
    private var savingWeekly: Job? = null
    private var refreshing = false
    private var started = false

    private inline fun set(transform: (LetterState) -> LetterState) { mutable.update(transform) }

    private fun currentStorage(): String? {
        val current = session ?: return null
        val open = view.snapshot?.takeIf { it.today?.state == Phase.Open && it.me.id == current.user.id }
        val draft = open?.key?.let { PrivateDraft(it, view.draft, view.pending, view.voice) }
        return Wire.format.encodeToString(LocalState(current, open, view.invitation, draft, weekly, view.reminder))
    }

    suspend fun persist() {
        try { vaultLock.withLock { vault.write(currentStorage()) } }
        catch (error: CancellationException) { throw error }
        catch (_: Exception) { set { it.copy(message = ServiceFailure("secure_storage").guidance) } }
    }

    // Complete a confirmed state transition even when the foreground lifecycle
    // stops during the vault write. Keep network calls and edit delays cancellable.
    private suspend fun commitStorage() = withContext(NonCancellable) { persist() }

    suspend fun start() {
        if (started) return
        started = true
        try {
            val local = vault.read()?.let { Wire.format.decodeFromString<LocalState>(it) }
            if (local != null) {
                session = local.session
                weekly = local.weekly.filter { it.key.author == local.session.user.id }
                val open = local.open?.validated(local.session)?.takeIf { it.today?.state == Phase.Open }
                val draft = local.draft?.takeIf { it.key == open?.key }
                set { it.copy(step = if (open == null) Step.Email else Step.Home,
                    snapshot = open, reminder = local.reminder, name = open?.me?.name.orEmpty(), invitation = local.invite?.takeIf { i -> i.valid() },
                    draft = draft?.text.orEmpty(), pending = draft?.pending ?: false, voice = draft?.voice) }
                refresh()
            }
        } catch (error: CancellationException) { throw error }
        catch (_: Exception) { fail(ServiceFailure("secure_storage")) }
        finally { set { it.copy(starting = false) } }
    }

    fun move(step: Step) {
        if (!view.busy) set { it.copy(step = step, message = null) }
    }

    fun receiveInvitation(url: String) {
        val offered = InviteInput.link(url) ?: return
        if (view.snapshot?.pair != null) {
            notice(ServiceFailure("already_paired").guidance)
            return
        }
        set { it.copy(incomingCode = offered,
            message = if (session == null) "Sign in to review the invitation." else null) }
    }

    fun consumeInvitation() = set { it.copy(incomingCode = null) }

    fun dismiss() = set { it.copy(message = null) }

    fun notice(message: String) = set { it.copy(message = message) }

    fun edit(text: String) {
        if (view.busy || view.snapshot?.today?.state != Phase.Open) return
        set { it.copy(draft = text, pending = false) }
        draftJob?.cancel()
        draftJob = scope.launch { delay(200); persist() }
    }

    private suspend fun fail(error: Throwable) {
        val failure = error as? ServiceFailure ?: ServiceFailure("invalid")
        if (failure.code == "signed_out") clear()
        set { it.copy(offline = it.offline || failure.code == "offline", message = failure.guidance) }
    }

    private suspend fun action(block: suspend () -> Unit) {
        if (view.busy) return
        revision++
        set { it.copy(busy = true, message = null) }
        try { block() }
        catch (error: CancellationException) { throw error }
        catch (error: Exception) {
            fail(error)
            if (error is ServiceFailure && error.code in setOf(
                    "day_changed", "pair_changed", "already_sent", "already_paired", "skipped", "visit_changed", "invite_changed")) {
                try { session?.let { apply(api.snapshot(it)) } }
                catch (cancel: CancellationException) { throw cancel }
                catch (retry: Exception) { fail(retry) }
            }
        } finally { set { it.copy(busy = false) } }
    }

    private suspend fun apply(value: Snapshot) {
        if (value.me.id != session?.user?.id) throw ServiceFailure("signed_out")
        val pairChanged = value.pair?.id != view.snapshot?.pair?.id
        val resetPages = pairChanged || value.me.language != view.snapshot?.me?.language
        val keep = value.today?.state == Phase.Open && value.key == view.snapshot?.key
        val offer = if (value.pair != null) null else value.invite ?: view.invitation?.takeIf {
            it.valid() && it.id != null && it.id == value.invitationId
        }
        val reminder = view.reminder?.takeIf {
            it.person == value.me.id && it.window.current(value, defaultTimeZone(), Instant.now())
        }
        if (reminder == null && view.reminder != null) device?.cancel()
        val changed = value != view.snapshot || offer != view.invitation || reminder != view.reminder
        if (!keep) draftJob?.cancel()
        if (resetPages) searchVersion++
        val retained = weekly.filter { it.key.author == value.me.id && it.key.pairId == value.pair?.id }
        val purged = retained.size != weekly.size
        if (purged) {
            savingWeekly?.cancel()
            weekly = retained
        }
        val step = when {
            value.me.name.isEmpty() -> Step.Name
            value.pair == null -> Step.Pair
            else -> Step.Home
        }
        set {
            it.copy(step = step, snapshot = value, invitation = offer, name = value.me.name,
                reminder = reminder, openToday = !pairChanged && it.openToday,
                incomingCode = if (value.pair == null) it.incomingCode else null,
                email = "", codeRequested = false, offline = false,
                draft = if (keep) it.draft else "", pending = keep && it.pending,
                voice = if (keep) it.voice else null,
                history = if (resetPages) emptyList() else it.history,
                next = if (resetPages) null else it.next,
                search = if (pairChanged) "" else it.search, favouritesOnly = !pairChanged && it.favouritesOnly,
                loadingHistory = !resetPages && it.loadingHistory,
                message = if (it.offline) null else it.message)
        }
        if (changed || purged) commitStorage()
    }

    suspend fun requestCode(name: String, email: String) = action {
        val address = email.trim().lowercase()
        api.requestCode(address)
        set { it.copy(step = Step.Code, name = name.trim(), email = address, codeRequested = true, offline = false) }
    }

    suspend fun verify(code: String) = action {
        val firstName = view.name
        val current = api.verify(view.email, code.trim())
        session = current
        persist()
        val initial = api.snapshot(current)
        apply(initial)
        if (initial.me.name.isEmpty() && firstName.isNotEmpty()) {
            apply(api.snapshot(current, Operation.Profile,
                mapOf("name" to firstName, "zone" to defaultTimeZone())))
        }
    }

    suspend fun refresh() {
        val current = session ?: return
        if (view.busy || refreshing) return
        refreshing = true
        val ticket = revision
        try {
            val snapshot = api.snapshot(current)
            if (ticket == revision && current == session) apply(snapshot)
        } catch (error: CancellationException) { throw error }
        catch (error: Exception) { if (ticket == revision) fail(error) }
        finally { refreshing = false }
    }

    suspend fun poll() {
        refresh()
        var ticks = 0
        while (currentCoroutineContext().isActive) {
            delay(1000L)
            if (session == null) continue
            val interval = when {
                view.offline -> 7
                view.step == Step.Pair || view.snapshot?.today?.state == Phase.Waiting -> 1
                else -> 12
            }
            if (++ticks >= interval) {
                ticks = 0
                refresh()
            }
        }
    }

    suspend fun perform(op: Operation, arguments: Map<String, String> = emptyMap()) = action {
        val current = session ?: return@action
        if (arguments.containsKey("pair") && arguments["pair"] != view.snapshot?.pair?.id)
            throw ServiceFailure("pair_changed")
        val args = arguments.toMutableMap()
        if (op == Operation.Invite || op == Operation.CancelInvite)
            args["expected"] = view.snapshot?.invitationId.orEmpty()
        view.snapshot?.pair?.let { args["pair"] = it.id }
        if (op == Operation.CancelInvite) {
            val result = api.snapshot(current, op, args)
            set { it.copy(invitation = null) }
            apply(result)
            persist()
        } else if (op == Operation.Delete) {
            if (api.post(current, op, args)["deleted"]?.jsonPrimitive?.booleanOrNull != true)
                throw ServiceFailure("invalid")
            clear()
        } else {
            apply(api.snapshot(current, op, args))
            if (op == Operation.Favourite || op == Operation.React) loadHistory()
        }
    }

    suspend fun attach(key: DraftKey, clip: VoiceDraft?) {
        if (view.busy || view.snapshot?.key != key || view.snapshot?.today?.state != Phase.Open) return
        if (clip != null && (clip.seconds !in 1..VoiceDraft.maxSeconds || runCatching { clip.bytes() }.isFailure)) {
            notice(ServiceFailure("audio_invalid").guidance)
            return
        }
        draftJob?.cancel()
        set { it.copy(voice = clip, pending = false) }
        persist()
    }

    suspend fun listen(day: Day, mine: Boolean): ByteArray? {
        val current = session ?: return null
        val pair = view.snapshot?.pair?.id ?: return null
        if (view.snapshot?.today?.id != day.id && view.history.none { it.id == day.id }) return null
        return try {
            val bytes = api.audio(current, pair, day, mine)
            if (session == current && view.snapshot?.pair?.id == pair) bytes else {
                bytes.fill(0)
                null
            }
        } catch (error: CancellationException) { throw error }
        catch (error: Exception) {
            if (current == session && view.snapshot?.pair?.id == pair) {
                fail(error)
                if ((error as? ServiceFailure)?.code == "pair_changed") refresh()
            }
            null
        }
    }

    suspend fun answer() {
        val key = view.snapshot?.key ?: return
        if (view.snapshot?.today?.state != Phase.Open) return
        val audio = view.voice?.encoded
        if (view.busy || view.length > 1500 || (view.draft.isBlank() && audio == null)) return
        val args = key.arguments.toMutableMap().apply {
            put("text", view.draft)
            if (audio != null) put("audio", audio)
        }
        set { it.copy(pending = true) }
        draftJob?.cancel()
        // Persist the exact payload before starting I/O so an interrupted POST
        // can be retried without moving an answer to another day.
        val ticket = revision
        persist()
        if (ticket == revision && view.snapshot?.key == key && view.pending)
            perform(Operation.Answer, args)
        persist()
    }

    suspend fun skip() {
        val snapshot = view.snapshot ?: return
        val key = snapshot.key ?: return
        perform(Operation.Skip, key.arguments + ("enabled" to (snapshot.today?.skipRequested != true).toString()))
    }

    suspend fun loadHistory(query: String = view.search, favourites: Boolean = view.favouritesOnly, more: Boolean = false) {
        val current = session ?: return
        val pair = view.snapshot?.pair ?: return
        val ticket = ++searchVersion
        set { it.copy(search = query, favouritesOnly = favourites, loadingHistory = true) }
        try {
            val args = mutableMapOf("pair" to pair.id, "query" to query, "favourites" to favourites.toString())
            if (more) view.next?.let { args["before"] = it }
            val page = api.page(current, args)
            if (ticket == searchVersion && page.pairId == view.snapshot?.pair?.id)
                set { it.copy(history = (if (more) it.history else emptyList()) + page.memories, next = page.next) }
        } catch (error: CancellationException) { throw error }
        catch (error: Exception) { if (ticket == searchVersion) fail(error) }
        finally { if (ticket == searchVersion) set { it.copy(loadingHistory = false) } }
    }

    suspend fun arrangeReminder(choice: ReminderChoice, permission: suspend () -> Boolean) = action {
        val current = session ?: return@action
        val state = view.snapshot ?: return@action
        if (view.reminder != null || device == null || view.offline) throw ServiceFailure("reminder_closed")
        val ticket = api.reminder(choice, state, current)
        if (!permission()) throw ServiceFailure("reminder_denied")
        val latest = api.snapshot(current)
        apply(latest)
        val now = Instant.now()
        if (current != session || !ticket.window.current(latest, defaultTimeZone(), now) || ticket.window.fire <= now)
            throw ServiceFailure("reminder_closed")
        set { it.copy(reminder = ticket) }
        try {
            vaultLock.withLock { vault.write(currentStorage()) }
            device.schedule(ticket)
        } catch (error: Exception) {
            device.cancel()
            set { it.copy(reminder = null) }
            withContext(NonCancellable) { persist() }
            if (error is CancellationException || error is ServiceFailure) throw error
            throw ServiceFailure("reminder_failed")
        }
    }

    suspend fun cancelReminder() {
        if (view.reminder == null) return
        device?.cancel()
        set { it.copy(reminder = null) }
        persist()
    }

    suspend fun followReminder(id: String) = action {
        val current = session ?: return@action
        val ticket = view.reminder?.takeIf { it.id == id } ?: return@action
        val latest = api.snapshot(current)
        apply(latest)
        if (ticket.accepts(id, latest, defaultTimeZone(), Instant.now())) {
            cancelReminder()
            set { it.copy(openToday = true) }
        }
    }

    fun handledReminder() = set { it.copy(openToday = false) }

    private suspend fun clear() {
        if (view.reminder != null) device?.cancel()
        revision++
        searchVersion++
        draftJob?.cancel()
        savingWeekly?.cancel()
        weekly = emptyList()
        session = null
        set { LetterState(starting = false) }
        commitStorage()
    }

    suspend fun sunday(week: String): SundayLetter? {
        val current = session ?: return null
        val pair = view.snapshot?.pair?.id ?: return null
        return try {
            val page = api.sunday(current, pair, week)
            if (current != session || pair != view.snapshot?.pair?.id) return null
            val retained = weekly.filter { it.key.ending != page.ending || it.key == page.key }
            if (retained.size != weekly.size) {
                weekly = retained
                commitStorage()
            }
            page.takeIf { current == session && pair == view.snapshot?.pair?.id }
        } catch (error: CancellationException) { throw error }
        catch (error: Exception) {
            if (current == session) {
                fail(error)
                if ((error as? ServiceFailure)?.code == "pair_changed") refresh()
            }
            null
        }
    }

    fun savedLetter(page: SundayLetter): String? {
        if (session?.user?.id != page.author || view.snapshot?.pair?.id != page.pairId) return null
        return weekly.firstOrNull { it.key == page.key }?.text
    }

    fun editLetter(page: SundayLetter, text: String?) {
        if (session?.user?.id != page.author || view.snapshot?.pair?.id != page.pairId ||
            page.entries.isEmpty()) return
        val saved = text?.let { listOf(SundayDraft(page.key, it)) }.orEmpty()
        weekly = (saved + weekly.filter { it.key.ending != page.ending }).take(12)
        savingWeekly?.cancel()
        savingWeekly = scope.launch { delay(240); persist() }
    }

    suspend fun personalExport(owner: String, pair: String?): ByteArray? {
        val current = session ?: return null
        if (current.user.id != owner || view.snapshot?.pair?.id != pair || view.busy) return null
        return try {
            val response = api.post(current, Operation.Export, mapOf("confirm" to current.user.id))
            if (current != session || view.snapshot?.pair?.id != pair) null
            else PersonalExport.checked(response)
        } catch (error: CancellationException) { throw error }
        catch (error: Exception) {
            if (current == session) fail(error)
            null
        }
    }

    suspend fun signOut() {
        if (view.busy) return
        val current = session
        clear()
        if (current != null) api.signOut(current)
    }
}

/** Background delivery checks the encrypted binding and a fresh authenticated
 * projection. No local session, reachable service or current question means silence. */
suspend fun reminderForDelivery(vault: Vault, api: Letters, identifier: String): ReminderWindow? {
    suspend fun read() = vault.read()?.let { Wire.format.decodeFromString<LocalState>(it) }
    val local = read() ?: return null
    val ticket = local.reminder ?: return null
    if (!ticket.accepts(identifier, local.open, defaultTimeZone(), Instant.now())) return null
    val snapshot = api.snapshot(local.session)
    return if (read()?.reminder == ticket && ticket.accepts(identifier, snapshot, defaultTimeZone(), Instant.now()))
        ticket.window else null
}
