import Foundation
import SwiftUI
import TwogetherKit
import UserNotifications

@MainActor protocol ReminderDevice {
    func authorize() async throws -> Bool
    func schedule(_ ticket: ReminderTicket) async throws
    func cancel()
}

/// Only the operating system's opaque ticket can request navigation.
/// The store separately verifies the current authenticated snapshot.
@Observable @MainActor
final class ReminderRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderRouter()
    var pending: String?

    func install() {
        if LetterService.enabled { UNUserNotificationCenter.current().delegate = self }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                           didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let value = response.notification.request.content.userInfo["ticket"] as? String,
              UUID(uuidString: value) != nil else { return }
        await MainActor.run { self.pending = value }
    }
}

struct LocalReminderDevice: ReminderDevice {
    private let identifier = "twogether.current-question"

    func authorize() async throws -> Bool {
        guard LetterService.enabled else { return false }
        return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
    }

    func schedule(_ ticket: ReminderTicket) async throws {
        guard LetterService.enabled, let date = ticket.window.fire, date > Date() else {
            throw ServiceError("reminder_closed")
        }
        let content = UNMutableNotificationContent()
        content.title = "A little time for two"
        content.body = "Open Twogether whenever it suits you."
        content.userInfo = ["ticket": ticket.id]
        content.interruptionLevel = .passive
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        parts.timeZone = .gmt
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        guard trigger.nextTriggerDate() != nil else { throw ServiceError("reminder_closed") }
        try await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
    }

    func cancel() {
        guard LetterService.enabled else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
    }
}

struct PersonalReminder: View {
    @Bindable var store: LetterStore
    @State private var presenting = false
    @AppStorage("quietFrom") private var quietFrom = 22 * 60
    @AppStorage("quietUntil") private var quietUntil = 8 * 60
    @State private var minute = 19 * 60
    @State private var problem: String?

    private var open: Bool { store.snapshot?.today?.state == .open }

    var body: some View {
        Group {
            Button {
                problem = nil
                presenting = true
            } label: {
                Label("Personal reminder", systemImage: "bell").frame(minHeight: 44)
            }
            .buttonStyle(.borderless)
            if let fire = store.reminder?.window.fire {
                Text("Set for \(fire.formatted(date: .abbreviated, time: .shortened)) on this device.")
                    .foregroundStyle(Paper.teal)
            }
        }
        .sheet(isPresented: $presenting) {
            NavigationStack {
                PageLayout(width: 440, spacing: 16, top: 20) {
                    Text("A little time for two").font(Paper.title).accessibilityAddTraits(.isHeader)
                    Text("One quiet reminder on this device. It won’t include names, questions or replies.")
                        .foregroundStyle(Paper.muted)
                    if let fire = store.reminder?.window.fire {
                        Text("Set for \(fire.formatted(date: .abbreviated, time: .shortened)).")
                        QuietButton("Cancel reminder") {
                            store.cancelReminder()
                            presenting = false
                        }
                    } else {
                        if open { clock("Remind me at", $minute) }
                        else { Hint("You can set a reminder when a new question opens.", symbol: "envelope") }
                        Divider()
                        Text("Quiet hours").font(.headline)
                        clock("Start", $quietFrom)
                        clock("End", $quietUntil)
                        Text("Times here use \(LetterStore.localZone). The quiet hours apply to this device.")
                            .font(.subheadline).foregroundStyle(Paper.muted)
                        if quietFrom == quietUntil {
                            Text("Choose two different quiet times.").foregroundStyle(Paper.danger)
                        } else if let problem {
                            Text(problem).foregroundStyle(Paper.danger)
                        }
                        if open {
                            if let date = store.snapshot?.today?.resetTime {
                                Text("Choose a time before \(date.formatted(date: .abbreviated, time: .shortened)).")
                            }
                            Primary("Set one reminder", symbol: "bell", busy: store.busy) {
                                let choice = ReminderChoice(zone: LetterStore.localZone, minute: minute,
                                                            quietFrom: quietFrom, quietUntil: quietUntil)
                                Task {
                                    problem = await store.arrangeReminder(choice)
                                    if problem == nil { presenting = false }
                                }
                            }.disabled(store.offline || quietFrom == quietUntil)
                        }
                    }
                }
                .navigationTitle("Personal reminder").compactTitle()
                .toolbar { Button("Done") { presenting = false }.disabled(store.busy) }
            }
            .interactiveDismissDisabled(store.busy)
            .frame(minWidth: 320, idealWidth: 490, minHeight: 400, idealHeight: 640)
        }
    }

    // This binding represents wall minutes, including hours a DST day may skip.
    // The server maps the chosen minutes into the viewer's current IANA zone.
    private func clock(_ title: String, _ amount: Binding<Int>) -> some View {
        DatePicker(title, selection: Binding(
            get: { Date(timeIntervalSince1970: Double(amount.wrappedValue * 60)) },
            set: { value in
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = .gmt
                amount.wrappedValue = calendar.component(.hour, from: value) * 60
                    + calendar.component(.minute, from: value)
            }
        ), displayedComponents: .hourAndMinute)
        .environment(\.timeZone, .gmt)
        .frame(minHeight: 44)
    }
}
