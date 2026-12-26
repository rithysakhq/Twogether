import AppKit
import SwiftUI
import TwogetherKit
import XCTest

/// This test needs a disposable server and its private mailbox. It mounts the
/// real SwiftUI hierarchy offscreen, without launching the user's desktop app.
@MainActor
final class DesktopJourney: XCTestCase {
    @MainActor final class Alerts: ReminderDevice {
        var grant = false
        var pending: ReminderTicket?
        var cancellations = 0
        func authorize() async throws -> Bool { grant }
        func schedule(_ ticket: ReminderTicket) async throws { pending = ticket }
        func cancel() { pending = nil; cancellations += 1 }
    }

    struct Mail: Decodable { let token: String }

    private func capture(_ name: String, store: LetterStore, into directory: URL,
                         scheme: ColorScheme = .light, large: Bool = false) async throws {
        let content = RootView(store: store, selected: .constant("Today"))
            .environment(\.scenePhase, .inactive)
            .environment(\.colorScheme, scheme)
            .environment(\.dynamicTypeSize, large ? .accessibility1 : .large)
            .frame(width: 900, height: 760)
        let view = NSHostingView(rootView: content)
        let frame = NSRect(x: 0, y: 0, width: 900, height: 760)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.contentView = view
        defer { window.contentView = nil; window.close() }
        try await Task.sleep(for: .milliseconds(180))
        XCTAssertFalse(window.isVisible)
        XCTAssertFalse(window.isKeyWindow)
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        window.effectiveAppearance.performAsCurrentDrawingAppearance {
            view.cacheDisplay(in: view.bounds, to: bitmap)
        }
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try data.write(to: directory.appending(path: name + ".png"), options: .atomic)
    }

    private func code(_ address: String) async throws -> String {
        let reader = JSONDecoder()
        let env = ProcessInfo.processInfo.environment
        let base = URL(filePath: try XCTUnwrap(env["TW_MAILBOX"]), directoryHint: .isDirectory)
        // A test host may supply an in-memory inbox when the test runner
        // cannot read the private mailbox directory.
        if let value = env["TW_TEST_INBOX_PORT"], let port = UInt16(value),
           let nonce = env["TW_TEST_INBOX_NONCE"] {
            let url = URL(string: "http://127.0.0.1:\(port)/")!
            var request = URLRequest(url: url, timeoutInterval: 4)
            request.httpMethod = "POST"
            request.setValue(nonce, forHTTPHeaderField: "X-Test-Inbox")
            request.httpBody = Data(address.utf8)
            let (data, _) = try await URLSession(configuration: .ephemeral).data(for: request)
            return try reader.decode(Mail.self, from: data).token
        }
        return try reader.decode(Mail.self, from: Data(contentsOf: base.appending(path: address))).token
    }

    /// Time app work plus offscreen rasterization, excluding login, OS startup
    /// and display refresh. Each pass has a fresh process and Keychain scope.
    func testMeasuredDesktop() async throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["TW_MAC_MEASURE"] == "1", "Requires the synthetic history fixture")
        _ = NSApplication.shared.setActivationPolicy(.prohibited)
        let output = URL(filePath: try XCTUnwrap(env["TW_EVIDENCE"]), directoryHint: .isDirectory)
        let protected = output.appending(path: "vault-" + UUID().uuidString, directoryHint: .isDirectory)
        let vault = PrivateVault(namespace: ".desktop-test." + UUID().uuidString, draftDirectory: protected)
        let api = LetterService()
        let address = "rory@example.test"
        try await api.requestCode(address)
        let user = try await api.verify(address, code: try await code(address))
        defer {
            try? vault.removeDraft(for: user.user.id + ".draft")
            for item in ["day", "draft", "invite", "reminder"] { try? vault.remove(user.user.id + "." + item) }
            try? vault.remove("session")
            try? FileManager.default.removeItem(at: protected)
        }
        try vault.save(user, "session")
        var results: [String: Double] = [:]
        func elapsed(_ start: CFTimeInterval) -> Double { (CACurrentMediaTime() - start) * 1000 }
        func raster(_ target: NSView) throws -> NSBitmapImageRep {
            target.layoutSubtreeIfNeeded()
            let image = try XCTUnwrap(target.bitmapImageRepForCachingDisplay(in: target.bounds))
            target.cacheDisplay(in: target.bounds, to: image)
            return image
        }
        func keep(_ image: NSBitmapImageRep, _ name: String) throws {
            let bytes = try XCTUnwrap(image.representation(using: .png, properties: [:]))
            try bytes.write(to: output.appending(path: name + ".png"), options: .atomic)
        }
        let start = CACurrentMediaTime()
        let store = LetterStore(api: api, vault: vault, device: Alerts())
        await store.start()
        XCTAssertEqual(store.snapshot?.today?.state, .open)
        XCTAssertNil(store.snapshot?.today?.theirs)
        let size = NSSize(width: 680, height: 780)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        let today = NSHostingView(rootView: Today(store: store)
            .environment(\.scenePhase, .inactive).transaction { $0.disablesAnimations = true }
            .frame(width: size.width, height: size.height))
        window.contentView = today
        _ = try raster(today)
        results["readyMs"] = elapsed(start)
        let edit = CACurrentMediaTime()
        store.edit("The morning ferry")
        _ = try raster(today)
        results["editMs"] = elapsed(edit)
        XCTAssertTrue(store.readyToSend)
        let send = CACurrentMediaTime()
        let posting = Task { await store.submit() }
        while !store.pending && store.snapshot?.today?.state == .open && elapsed(send) < 4_000 {
            await Task.yield()
        }
        _ = try raster(today)
        results["feedbackMs"] = elapsed(send)
        await posting.value
        XCTAssertTrue(store.snapshot?.today?.unlocked == true)
        XCTAssertEqual(store.snapshot?.today?.theirs?.text, "I kept the last postcard")
        let reveal = try raster(today)
        results["revealEpoch"] = Date().timeIntervalSince1970 * 1000
        results["sendMs"] = elapsed(send)
        try keep(reveal, "reveal")
        let loading = CACurrentMediaTime()
        store.section = .memories
        let list = NSHostingView(rootView: Memories(store: store)
            .environment(\.scenePhase, .inactive).frame(width: size.width, height: size.height))
        window.contentView = list
        while store.memories.isEmpty && elapsed(loading) < 5_000 {
            try await Task.sleep(for: .milliseconds(2))
        }
        XCTAssertEqual(store.memories.count, 20)
        XCTAssertNotNil(store.next)
        let first = try raster(list)
        results["historyMs"] = elapsed(loading)
        try keep(first, "page")
        func findScroll(_ view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            for child in view.subviews {
                if let scroll = findScroll(child) { return scroll }
            }
            return nil
        }
        let scroll = try XCTUnwrap(findScroll(list))
        let clip = scroll.contentView
        var steps: [Double] = []
        for step in 1...12 {
            let before = CACurrentMediaTime()
            clip.scroll(to: NSPoint(x: 0, y: CGFloat(step * 145)))
            scroll.reflectScrolledClipView(clip)
            await Task.yield()
            let image = try raster(list)
            steps.append(elapsed(before))
            if step == 12 { try keep(image, "scrolled") }
        }
        XCTAssertGreaterThan(clip.bounds.origin.y, 1000)
        results["scrollStepMs"] = steps.reduce(0, +) / Double(steps.count)
        results["slowestStepMs"] = steps.max()
        XCTAssertFalse(window.isVisible)
        XCTAssertFalse(window.isKeyWindow)
        await store.signOut()
        try JSONEncoder().encode(results).write(to: output.appending(path: "window.json"), options: .atomic)
    }

    func testDesktopLetters() async throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["TW_MAC_JOURNEY"] == "1", "Requires a disposable development service")
        let shots = URL(filePath: try XCTUnwrap(env["TW_EVIDENCE"]), directoryHint: .isDirectory)
        _ = NSApplication.shared.setActivationPolicy(.prohibited)
        let protected = shots.appending(path: "vault-" + UUID().uuidString, directoryHint: .isDirectory)
        let vault = PrivateVault(namespace: ".desktop-test." + UUID().uuidString, draftDirectory: protected)
        defer { try? FileManager.default.removeItem(at: protected) }
        let service = LetterService()
        let alerts = Alerts()
        let desktop = LetterStore(api: service, vault: vault, device: alerts)
        defer {
            if let id = desktop.session?.user.id {
                try? vault.removeDraft(for: id + ".draft")
                try? vault.removeDraft(for: id + ".week")
                for item in ["day", "draft", "invite", "reminder"] { try? vault.remove(id + "." + item) }
            }
            try? vault.remove("session")
        }
        await desktop.start()
        try await capture("welcome", store: desktop, into: shots)
        desktop.name = "Rory"
        desktop.zone = "Australia/Brisbane"
        desktop.email = "rory@example.test"
        await desktop.requestCode()
        desktop.otp = try await code(desktop.email)
        await desktop.verify()
        let user = try XCTUnwrap(desktop.session)
        XCTAssertTrue(try vault.read(Session.self, "session") == user)
        try await capture("pair", store: desktop, into: shots)
        let issued = await desktop.perform(.invite)
        XCTAssertTrue(issued)
        let original = try XCTUnwrap(desktop.invitation)
        await desktop.refresh()
        XCTAssertEqual(desktop.invitation?.id, original.id)
        let changed = try await service.snapshot(Envelope(.invite), as: user)
        await desktop.refresh()
        XCTAssertNil(desktop.invitation)
        XCTAssertEqual(desktop.snapshot?.invitationId, changed.invite?.id)
        XCTAssertNil(try vault.read(Invitation.self, user.user.id + ".invite"))
        try await capture("replaced", store: desktop, into: shots)
        let revokedOffer = await desktop.perform(.cancelInvite)
        XCTAssertTrue(revokedOffer)
        XCTAssertNil(desktop.snapshot?.invitationId)
        let address = "blair@example.test"
        try await service.requestCode(address)
        let token = try await code(address)
        let peer = try await service.verify(address, code: token)
        _ = try await service.snapshot(Envelope(.profile, ["name": "Blair", "zone": "Europe/London"]), as: peer)
        let invited = try await service.snapshot(Envelope(.invite), as: peer)
        let invite = try XCTUnwrap(invited.invite)
        let link = try XCTUnwrap(URL(string: InviteInput.prefix + invite.code))
        desktop.receiveInvitation(link)
        XCTAssertTrue(desktop.incomingCode == invite.code)
        XCTAssertNil(desktop.snapshot?.pair)
        let joined = await desktop.perform(.join, ["code": invite.code])
        XCTAssertNil(desktop.incomingCode)
        desktop.receiveInvitation(link)
        XCTAssertNil(desktop.incomingCode)
        desktop.message = nil
        XCTAssertTrue(joined)
        var clock = Calendar(identifier: .gregorian)
        clock.timeZone = try XCTUnwrap(TimeZone(identifier: LetterStore.localZone))
        let future = Date().addingTimeInterval(180)
        let minute = clock.component(.hour, from: future) * 60 + clock.component(.minute, from: future)
        let choice = ReminderChoice(zone: LetterStore.localZone, minute: minute,
                                    quietFrom: (minute + 100) % 1440, quietUntil: (minute + 300) % 1440)
        let canSet = (desktop.snapshot?.today?.resetTime ?? .distantPast) > future
        if canSet {
            let denied = await desktop.arrangeReminder(choice)
            XCTAssertEqual(denied, ServiceError("reminder_denied").localizedDescription)
            XCTAssertNil(alerts.pending)
            alerts.grant = true
            let scheduled = await desktop.arrangeReminder(choice)
            XCTAssertNil(scheduled)
            XCTAssertNotNil(alerts.pending)
            XCTAssertEqual(alerts.pending, desktop.reminder)
            desktop.section = .us
            await desktop.followReminder("stale")
            XCTAssertEqual(desktop.section, .us)
            desktop.section = .today
        }
        XCTAssertEqual(desktop.snapshot?.pair?.zone, "Europe/London")
        let key = try XCTUnwrap(desktop.draftKey)
        try await capture("today-light", store: desktop, into: shots)
        let changedLanguage = await desktop.perform(.language, ["language": "es"])
        XCTAssertTrue(changedLanguage)
        XCTAssertTrue(desktop.snapshot?.today?.question.contains("¿") == true)
        XCTAssertEqual(desktop.draftKey, key)
        let english = try await service.snapshot(Envelope(.state), as: peer)
        XCTAssertFalse(english.today?.question.contains("¿") == true)
        try await capture("today-spanish", store: desktop, into: shots)
        await desktop.perform(.language, ["language": "en"])
        try await capture("today-dark", store: desktop, into: shots, scheme: .dark)
        try await capture("today-large", store: desktop, into: shots, large: true)
        await desktop.sound.begin(store: desktop, key: key, permission: { false })
        XCTAssertTrue(desktop.message?.contains("Microphone access is off") == true)
        XCTAssertFalse(desktop.sound.isRecording)
        try await capture("mic-denied", store: desktop, into: shots)
        desktop.message = nil
        let tone = try SyntheticTone.encode(in: shots, frequency: 420)
        let clip = try VoiceDraft(bytes: tone, seconds: 1)
        desktop.attach(clip, for: key)
        try await capture("preview", store: desktop, into: shots)
        desktop.attach(nil, for: key)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: protected.path).isEmpty)
        desktop.attach(clip, for: key)
        desktop.edit("An extra hour over tea")
        desktop.saveDraft()
        let files = try FileManager.default.contentsOfDirectory(at: protected, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 1)
        let encrypted = try Data(contentsOf: XCTUnwrap(files.first))
        XCTAssertNil(encrypted.range(of: Data(desktop.draft.utf8)))
        XCTAssertNil(encrypted.range(of: tone.prefix(20)))
        XCTAssertNil(encrypted.range(of: Data(tone.base64EncodedString().prefix(48).utf8)))
        let resumed = LetterStore(api: service, vault: vault, device: alerts)
        await resumed.start()
        XCTAssertTrue(resumed.draft == desktop.draft)
        XCTAssertTrue(resumed.recording == clip)
        if canSet { XCTAssertNotNil(resumed.reminder) }
        await resumed.submit()
        if canSet {
            XCTAssertNil(resumed.reminder)
            XCTAssertNil(alerts.pending)
            XCTAssertEqual(alerts.cancellations, 1)
            XCTAssertNil(try vault.read(ReminderTicket.self, user.user.id + ".reminder"))
        }
        XCTAssertEqual(resumed.snapshot?.today?.state, .waiting)
        XCTAssertNil(try vault.readDraft(for: user.user.id + ".draft"))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: protected.path).isEmpty)
        XCTAssertNil(resumed.recording)
        let locked = try await service.post(Envelope(.state), as: peer)
        XCTAssertFalse(String(decoding: locked, as: UTF8.self).contains("hour over tea"))
        try await capture("sealed", store: resumed, into: shots)
        var args = key.arguments
        args["text"] = "Saving the window seat"
        _ = try await service.snapshot(Envelope(.answer, args), as: peer)
        await resumed.refresh()
        XCTAssertTrue(resumed.snapshot?.today?.unlocked == true)
        let revealed = try XCTUnwrap(resumed.snapshot?.today)
        let fetched = await resumed.listen(revealed, mine: true)
        XCTAssertTrue(fetched == tone)
        try SyntheticTone.verify(XCTUnwrap(fetched), in: shots)
        try await capture("reveal-light", store: resumed, into: shots)
        try await capture("reveal-large", store: resumed, into: shots, large: true)
        try await capture("reveal-dark", store: resumed, into: shots, scheme: .dark)
        let starred = await resumed.perform(.favourite, ["day": key.day, "enabled": "true"])
        XCTAssertTrue(starred)
        resumed.section = .memories
        await resumed.loadHistory()
        XCTAssertEqual(resumed.memories.count, 1)
        XCTAssertEqual(resumed.memories.first?.favourite, true)
        try await capture("memories", store: resumed, into: shots)
        let value = await resumed.sunday("this")
        let week = try XCTUnwrap(value)
        XCTAssertEqual(week.entries.count, 1)
        let letter = week.compose(from: "Rory", to: "Blair")
        XCTAssertTrue(letter.contains("An extra hour over tea"))
        XCTAssertFalse(letter.contains("window seat"))
        resumed.editLetter(week, text: letter + " Next stop, a long walk.")
        resumed.flushLetters()
        let recovered = LetterStore(api: service, vault: vault)
        await recovered.start()
        XCTAssertEqual(recovered.savedLetter(week), letter + " Next stop, a long walk.")
        let stored = try FileManager.default.contentsOfDirectory(at: protected, includingPropertiesForKeys: nil)
        XCTAssertEqual(stored.count, 1)
        let ciphertext = try Data(contentsOf: XCTUnwrap(stored.first))
        XCTAssertNil(ciphertext.range(of: Data("Next stop".utf8)))
        let export = await resumed.personalExport()
        let exported = try JSONDecoder().decode(PersonalExport.self, from: XCTUnwrap(export))
        XCTAssertEqual(exported.entries.count, 1)
        XCTAssertTrue(exported.entries.first?.text == "An extra hour over tea")
        XCTAssertTrue(exported.entries.first?.voice == true)
        XCTAssertNil(export?.range(of: Data("window seat".utf8)))
        XCTAssertNil(export?.range(of: Data(user.accessToken.utf8)))
        resumed.section = .us
        try await capture("us", store: resumed, into: shots)
        let tomorrow = CivilDate.string(try XCTUnwrap(CivilDate.parse(key.day)).addingTimeInterval(86_400))
        let planned = await resumed.perform(.visit, ["pair": key.pair, "expected": "", "visit": tomorrow])
        XCTAssertTrue(planned)
        let other = try await service.snapshot(Envelope(.state), as: peer)
        XCTAssertEqual(other.pair?.visit, tomorrow)
        XCTAssertEqual(CivilDate.distance(from: key.day, to: tomorrow), 1)
        try await capture("visit", store: resumed, into: shots)
        let separated = await resumed.perform(.unpair, ["confirm": user.user.id])
        XCTAssertTrue(separated)
        XCTAssertNil(resumed.snapshot?.pair)
        XCTAssertTrue(resumed.memories.isEmpty)
        XCTAssertNil(resumed.savedLetter(week))
        XCTAssertNil(try vault.unseal([SundayDraft].self, for: user.user.id + ".week"))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: protected.path).isEmpty)
        let stale = await resumed.perform(.visit, ["pair": key.pair, "visit": tomorrow, "expected": ""])
        XCTAssertFalse(stale)
        let unpairedFile = await resumed.personalExport()
        let empty = try JSONDecoder().decode(PersonalExport.self, from: XCTUnwrap(unpairedFile))
        XCTAssertTrue(empty.entries.isEmpty)
        let revoked = await resumed.listen(revealed, mine: true)
        XCTAssertNil(revoked)
        await resumed.signOut()
        XCTAssertNil(try vault.read(Session.self, "session"))
        await service.signOut(peer)
    }
}
