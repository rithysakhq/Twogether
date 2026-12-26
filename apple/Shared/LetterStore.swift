import Foundation
import Observation
import TwogetherKit

@Observable @MainActor
final class LetterStore {
    enum Step { case welcome, sealed, example, email, code, profile, signedIn }
    enum Section: String, CaseIterable, Identifiable {
        case today = "Today", memories = "Memories", us = "Us"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .today: "envelope"
            case .memories: "book.closed"
            case .us: "person.2"
            }
        }
    }

    private let api: any Letters
    private let vault: PrivateVault
    private let device: any ReminderDevice
    private(set) var reminder: ReminderTicket?
    static var localZone: String {
        let name = TimeZone.autoupdatingCurrent.identifier
        return name.contains("/") ? name : "UTC"
    }
    private(set) var session: Session?
    private(set) var snapshot: Snapshot?
    private(set) var invitation: Invitation?
    private(set) var memories: [Day] = []
    private(set) var next: String?
    private(set) var loadingPage = false
    private(set) var busy = false
    private(set) var starting = true
    private(set) var offline = false
    private(set) var pending = false
    private(set) var hasRequestedCode = false
    private var booted = false
    private var polling = false
    private var revision = 0
    private var searchID = 0
    private var saving: Task<Void, Never>?

    private var weekly: [SundayDraft] = []
    private var savingWeekly: Task<Void, Never>?
    var step: Step = .welcome
    var section: Section = .today
    var message: String?
    var name = ""
    var email = ""
    var otp = ""
    var zone = TimeZone.current.identifier.contains("/") ? TimeZone.current.identifier : "UTC"
    var code = ""
    var incomingCode: String?
    var search = ""
    var favouritesOnly = false
    var draft = ""
    private(set) var recording: VoiceDraft?
    let sound = NoteSound()
    var readyToSend: Bool { validLength && (hasText || recording != nil) && !sound.isRecording && !busy }
    var draftKey: DraftKey? { DraftKey(snapshot) }
    var restoring: Bool { session != nil && snapshot == nil }
    var hasText: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var validLength: Bool { draft.unicodeScalars.count <= 1500 }

    init(api: any Letters = LetterService(), vault: PrivateVault = PrivateVault(),
         device: any ReminderDevice = LocalReminderDevice()) {
        self.device = device
        self.api = api
        self.vault = vault
    }

    func start() async {
        guard !booted else { return }
        booted = true
        defer { starting = false }
        guard LetterService.enabled else { return }
        do {
            guard let saved = try vault.read(Session.self, "session") else { return }
            session = saved
            reminder = try vault.read(ReminderTicket.self, key("reminder"))
            weekly = try vault.unseal([SundayDraft].self, for: key("week")) ?? []
            if let cached = try vault.read(Snapshot.self, key("day")), cached.me.id == saved.user.id,
               cached.today?.state == .open {
                snapshot = cached
                name = cached.me.name
                zone = cached.me.zone
                step = .signedIn
                try restoreDraft()
            }
            invitation = try vault.read(Invitation.self, key("invite"))
            await refresh()
        } catch { report(error) }
    }

    private func key(_ item: String) -> String { (session?.user.id ?? "") + "." + item }

    func go(_ next: Step) {
        if !busy { message = nil; step = next }
    }

    func receiveInvitation(_ url: URL) {
        guard LetterService.enabled, let value = InviteInput.link(url.absoluteString) else { return }
        guard snapshot?.pair == nil else {
            message = ServiceError("already_paired").localizedDescription
            return
        }
        incomingCode = value
        if session == nil { message = "Sign in to review the invitation." }
    }

    func requestCode() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            email = email.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            try await api.requestCode(email)
            hasRequestedCode = true
            otp = ""
            step = .code
            message = nil
            offline = false
        } catch { report(error) }
    }

    func verify() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let current = try await api.verify(email, code: otp)
            try vault.save(current, "session")
            session = current
            email = ""
            otp = ""
            hasRequestedCode = false
            let initial = try await api.snapshot(Envelope(.state), as: current)
            try apply(initial)
            if initial.me.name.isEmpty && !name.isEmpty {
                try apply(try await api.snapshot(Envelope(.profile, ["name": name, "zone": zone]), as: current))
            }
        } catch { report(error) }
    }

    func refresh() async {
        guard !busy, !polling, let session else { return }
        polling = true
        defer { polling = false }
        let stamp = revision
        do {
            let value = try await api.snapshot(Envelope(.state), as: session)
            guard revision == stamp, session == self.session else { return }
            if offline { message = nil }
            try apply(value)
        } catch {
            if revision == stamp && !Task.isCancelled { report(error) }
        }
    }

    func poll() async {
        await start()
        var ticks = 0
        while !Task.isCancelled {
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            guard session != nil else { continue }
            ticks += 1
            let waiting = snapshot?.pair == nil || snapshot?.today?.state == .waiting
            let interval = offline ? 7 : waiting ? 1 : 12
            if ticks >= interval {
                ticks = 0
                await refresh()
            }
        }
    }

    private func apply(_ value: Snapshot) throws {
        guard value.me.id == session?.user.id else { throw ServiceError.invalid }
        let was = draftKey
        let changedPair = snapshot?.pair?.id != value.pair?.id
        let changed = value != snapshot
        if value.me.language != snapshot?.me.language { resetHistory() }
        if changedPair {
            section = .today
            resetHistory()
            code = ""
        }
        if snapshot?.me != value.me && !value.me.name.isEmpty {
            name = value.me.name
            zone = value.me.zone
        }
        offline = false
        snapshot = value
        if let reminder, reminder.person != value.me.id ||
            !reminder.window.current(for: value, in: Self.localZone, now: Date()) { cancelReminder() }
        let retained = weekly.filter { $0.key.author == value.me.id && $0.key.pairId == value.pair?.id }
        if retained.count != weekly.count {
            weekly = retained
            flushLetters()
        }
        step = value.me.name.isEmpty ? .profile : .signedIn
        if value.pair != nil {
            incomingCode = nil
            if invitation != nil { try vault.remove(key("invite")) }
            invitation = nil
        } else if let invite = value.invite {
            try vault.save(invite, key("invite"))
            invitation = invite
        } else if let prior = invitation, !prior.valid || prior.id == nil || prior.id != value.invitationId {
            invitation = nil
            try vault.remove(key("invite"))
        }
        if was != draftKey || (changed && value.today?.state != .open) {
            sound.stop()
            saving?.cancel()
            if pending && was != draftKey && was != nil {
                message = ServiceError("day_changed").localizedDescription
            }
            try restoreDraft()
        }
        if changed {
            if value.today?.state == .open {
                try vault.save(value, key("day"))
            } else { try vault.remove(key("day")) }
        }
    }

    private func restoreDraft() throws {
        guard snapshot?.today?.state == .open, let draftKey,
              let local = try vault.readDraft(for: key("draft")), local.key == draftKey else {
            draft = ""
            recording = nil
            pending = false
            try vault.removeDraft(for: key("draft"))
            return
        }
        draft = local.text
        recording = local.voice
        pending = local.pending
    }

    func edit(_ text: String) {
        #if os(iOS) && DEBUG && targetEnvironment(simulator)
        if draft.isEmpty && !text.isEmpty { FrameGauge.shared.begin(.edit) }
        #endif
        draft = text
        pending = false
        saving?.cancel()
        saving = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(220)) } catch { return }
            self?.saveDraft()
        }
    }

    func saveDraft() {
        saving?.cancel()
        saving = nil
        guard let draftKey, snapshot?.today?.state == .open else { return }
        do {
            if draft.isEmpty && recording == nil { try vault.removeDraft(for: key("draft")) }
            else {
                let local = PrivateDraft(key: draftKey, text: draft, pending: pending, voice: recording)
                try vault.saveDraft(local, for: key("draft"))
            }
        } catch { report(error) }
    }

    func attach(_ voice: VoiceDraft?, for key: DraftKey) {
        guard !busy, key == draftKey, snapshot?.today?.state == .open else { return }
        sound.stop()
        recording = voice
        pending = false
        saveDraft()
    }

    func listen(_ day: Day, mine: Bool) async -> Data? {
        guard let session, let pair = snapshot?.pair?.id,
              snapshot?.today?.id == day.id || memories.contains(where: { $0.id == day.id }) else { return nil }
        do {
            let data = try await api.audio(pair: pair, day: day, mine: mine, as: session)
            guard session == self.session, snapshot?.pair?.id == pair else { return nil }
            return data
        } catch {
            if session == self.session && pair == snapshot?.pair?.id && !Task.isCancelled {
                report(error)
                if (error as? ServiceError)?.code == "pair_changed" { await refresh() }
            }
            return nil
        }
    }

    func submit() async {
        guard readyToSend, let draftKey, snapshot?.today?.state == .open else { return }
        sound.stop()
        var args = draftKey.arguments
        args["text"] = draft
        if let recording { args["audio"] = recording.bytes.base64EncodedString() }
        pending = true
        saveDraft()
        await perform(.answer, args)
    }

    @discardableResult
    func perform(_ op: TwogetherKit.Operation, _ arguments: [String: String] = [:]) async -> Bool {
        guard !busy, let session else { return false }
        if let requested = arguments["pair"], requested != snapshot?.pair?.id {
            report(ServiceError("pair_changed"))
            return false
        }
        revision += 1
        busy = true
        defer { busy = false }
        var args = arguments
        if op == .invite || op == .cancelInvite { args["expected"] = snapshot?.invitationId ?? "" }
        if let pair = snapshot?.pair { args["pair"] = pair.id }
        message = nil
        do {
            let state = try await api.snapshot(Envelope(op, args), as: session)
            if op == .cancelInvite {
                invitation = nil
                try vault.remove(key("invite"))
            }
            try apply(state)
            if op == .favourite || op == .react { await loadHistory() }
            return true
        } catch {
            report(error)
            if let code = (error as? ServiceError)?.code,
               ["day_changed","pair_changed","already_sent","skipped","already_paired","visit_changed","invite_changed"].contains(code) {
                do { try apply(try await api.snapshot(Envelope(.state), as: session)) }
                catch { report(error) }
            }
            return false
        }
    }

    private func resetHistory() {
        searchID += 1
        search = ""
        favouritesOnly = false
        loadingPage = false
        memories = []
        next = nil
    }

    func loadHistory(more: Bool = false) async {
        guard let session, let pair = snapshot?.pair else { return }
        #if os(iOS) && DEBUG && targetEnvironment(simulator)
        FrameGauge.shared.begin(.history)
        #endif
        searchID += 1
        let stamp = searchID
        loadingPage = true
        defer { if searchID == stamp { loadingPage = false } }
        do {
            var args = ["pair": pair.id, "query": search, "favourites": String(favouritesOnly)]
            if more { args["before"] = next }
            let page = try await api.page(args, as: session)
            guard searchID == stamp, snapshot?.pair?.id == page.pairId else { return }
            memories = (more ? memories : []) + page.memories
            next = page.next
        } catch { if searchID == stamp && !Task.isCancelled { report(error) } }
    }

    func sunday(_ week: String) async -> SundayLetter? {
        guard let session, let pair = snapshot?.pair?.id else { return nil }
        do {
            let page = try await api.sunday(pair: pair, week: week, as: session)
            guard session == self.session, pair == snapshot?.pair?.id, !Task.isCancelled else { return nil }
            if weekly.contains(where: { $0.key.ending == page.ending && $0.key != page.key }) {
                weekly.removeAll { $0.key.ending == page.ending }
                flushLetters()
            }
            return page
        } catch {
            if session == self.session && !Task.isCancelled {
                report(error)
                if (error as? ServiceError)?.code == "pair_changed" { await refresh() }
            }
            return nil
        }
    }

    func savedLetter(_ page: SundayLetter) -> String? {
        guard page.author == session?.user.id, page.pairId == snapshot?.pair?.id else { return nil }
        return weekly.first { $0.key == page.key }?.text
    }

    func editLetter(_ page: SundayLetter, text: String?) {
        guard page.author == session?.user.id, page.pairId == snapshot?.pair?.id,
              !page.entries.isEmpty else { return }
        weekly.removeAll { $0.key.ending == page.ending }
        if let text { weekly.insert(SundayDraft(page, text: text), at: 0) }
        weekly = Array(weekly.prefix(12))
        savingWeekly?.cancel()
        savingWeekly = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(240)) } catch { return }
            self?.flushLetters()
        }
    }

    func flushLetters() {
        savingWeekly?.cancel()
        savingWeekly = nil
        guard session != nil else { return }
        do {
            if weekly.isEmpty { try vault.removeDraft(for: key("week")) }
            else { try vault.seal(weekly, for: key("week")) }
        } catch { report(error) }
    }

    func personalExport() async -> Data? {
        guard !busy, let session, session.user.id == snapshot?.me.id else { return nil }
        let pair = snapshot?.pair?.id
        busy = true
        defer { busy = false }
        do {
            let bytes = try await api.personalExport(as: session)
            guard session == self.session, pair == snapshot?.pair?.id else { return nil }
            return bytes
        } catch {
            if session == self.session { report(error) }
            return nil
        }
    }

    func deleteAccount() async {
        guard !busy, let session else { return }
        busy = true
        revision += 1
        defer { busy = false }
        var args = ["confirm": session.user.id]
        args["pair"] = snapshot?.pair?.id
        do {
            let data = try await api.post(Envelope(.delete, args), as: session)
            struct Receipt: Decodable { let deleted: Bool }
            guard try JSONDecoder().decode(Receipt.self, from: data).deleted else { throw ServiceError.invalid }
            clear()
        } catch { report(error) }
    }

    func arrangeReminder(_ choice: ReminderChoice) async -> String? {
        guard !busy, !offline, let session, let state = snapshot, reminder == nil else {
            return ServiceError("reminder_closed").localizedDescription
        }
        busy = true
        revision += 1
        defer { busy = false }
        do {
            let ticket = try await api.reminder(choice, for: state, as: session)
            guard try await device.authorize() else { throw ServiceError("reminder_denied") }
            // Permission may have taken long enough to cross midnight or for
            // another device to answer. Recheck before submitting anything.
            let current = try await api.snapshot(Envelope(.state), as: session)
            try apply(current)
            guard self.session == session, ticket.window.current(for: current, in: Self.localZone, now: Date()),
                  let fire = ticket.window.fire, Date() < fire else {
                throw ServiceError("reminder_closed")
            }
            try vault.save(ticket, key("reminder"))
            reminder = ticket
            do { try await device.schedule(ticket) }
            catch { cancelReminder(); throw error }
            return nil
        } catch {
            let failure = error as? ServiceError ?? ServiceError("reminder_failed")
            if failure == .offline || failure.code == "signed_out" { report(failure) }
            return failure.code == "day_changed" ? ServiceError("reminder_closed").localizedDescription
                                                : failure.localizedDescription
        }
    }

    func cancelReminder() {
        guard reminder != nil else { return }
        device.cancel()
        reminder = nil
        do { try vault.remove(key("reminder")) }
        catch { message = ServiceError("secure_storage").localizedDescription }
    }

    func followReminder(_ id: String) async {
        guard !busy, let session, let ticket = reminder, id == ticket.id else { return }
        let stamp = revision
        do {
            let current = try await api.snapshot(Envelope(.state), as: session)
            guard stamp == revision, session == self.session, reminder?.id == id else { return }
            try apply(current)
            if ticket.accepts(id, state: current, zone: Self.localZone, now: Date()) {
                section = .today
                cancelReminder()
            }
        } catch {
            if stamp == revision && !Task.isCancelled { report(error) }
        }
    }

    func signOut() async {
        guard let session, !busy else { return }
        clear()
        await api.signOut(session)
    }

    private func clear() {
        revision += 1
        saving?.cancel()
        message = nil
        sound.stop()
        cancelReminder()
        recording = nil
        savingWeekly?.cancel()
        weekly = []
        do { try vault.removeDraft(for: key("week")) }
        catch { message = ServiceError("secure_storage").localizedDescription }
        do { try vault.removeDraft(for: key("draft")) }
        catch { message = ServiceError("secure_storage").localizedDescription }
        for item in ["session", key("day"), key("invite")] {
            do { try vault.remove(item) } catch { message = ServiceError("secure_storage").localizedDescription }
        }
        session = nil
        snapshot = nil
        invitation = nil
        step = .welcome
        email = ""
        otp = ""
        name = ""
        code = ""
        incomingCode = nil
        draft = ""
        pending = false
        offline = false
        section = .today
        hasRequestedCode = false
        resetHistory()
    }

    func report(_ error: Error) {
        let failure = error as? ServiceError ?? .invalid
        if failure.code == "signed_out" { clear() }
        if failure == .offline { offline = true }
        message = failure.localizedDescription
    }
}
