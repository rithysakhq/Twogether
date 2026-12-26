import SwiftUI
#if os(iOS)
import AVFAudio
#endif
import TwogetherKit

struct RootView: View {
    @Bindable var store: LetterStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var systemSize
    @AppStorage("comfortableReading") private var largeReading = false
    @AppStorage("appearance") private var appearance = "System"
    @Binding var selected: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            if let error = store.message {
                HStack(spacing: 12) {
                    Text(error).font(.subheadline).foregroundStyle(Paper.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button { store.message = nil } label: {
                        Image(systemName: "xmark").frame(width: 44, height: 44)
                    }.buttonStyle(.plain).accessibilityLabel("Dismiss message")
                }.padding(.horizontal, 16).background(Paper.blush)
            }
            page
        }
        .overlay {
            if phase == .background {
                ZStack { Paper.page.ignoresSafeArea(); NotesMark() }
            }
        }
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
            store.sound.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { change in
            if (change.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                store.sound.stop()
            }
        }
        #endif
        .environment(\.dynamicTypeSize, largeReading ? max(.xxLarge, systemSize) : systemSize)
        .tint(Paper.berry)
        .preferredColorScheme(appearance == "Light" ? .light : appearance == "Dark" ? .dark : nil)
        .task(id: phase) {
            guard phase == .active else {
                if phase == .background || store.sound.isRecording || store.sound.playing != nil { store.sound.stop() }
                store.saveDraft()
                return
            }
            if store.starting {
                await store.start()
                if store.snapshot?.pair != nil { store.section = .init(rawValue: selected) ?? .today }
            } else { await store.refresh() }
            await store.poll()
        }
        .task(id: store.starting ? nil : ReminderRouter.shared.pending) {
            guard !store.starting, let ticket = ReminderRouter.shared.pending else { return }
            await store.followReminder(ticket)
            if ReminderRouter.shared.pending == ticket { ReminderRouter.shared.pending = nil }
        }
        .onChange(of: store.section) { _, section in
            store.sound.stop()
            selected = section.rawValue
        }
    }

    private var page: some View {
        ZStack {
            Paper.page.ignoresSafeArea()
            if store.starting { ProgressView("Opening your notes…") }
            else if store.restoring {
                PageLayout {
                    NotesMark()
                    Text("Let’s reconnect").font(Paper.question)
                    Primary("Try again") { Task { await store.refresh() } }
                    QuietButton("Sign out") { Task { await store.signOut() } }
                }
            } else if store.step != .signedIn {
                FirstMinute(store: store)
            } else if store.snapshot?.pair == nil {
                Pairing(store: store)
            } else {
                destinations.id(store.snapshot?.pair?.id)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: store.step)
    }

    @ViewBuilder private var destinations: some View {
        #if os(macOS)
        NavigationSplitView {
            List(LetterStore.Section.allCases) { section in
                let selected = store.section == section
                Button {
                    store.section = section
                } label: {
                    Label {
                        Text(section.rawValue)
                    } icon: {
                        Image(systemName: section.icon).symbolRenderingMode(.monochrome)
                            .foregroundStyle(selected ? Paper.berry : Paper.muted)
                    }
                        .fontWeight(selected ? .semibold : .regular)
                        .foregroundStyle(selected ? Paper.berry : Paper.ink)
                        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .background(selected ? Paper.blush : .clear, in: .rect(cornerRadius: Paper.small))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            .listStyle(.sidebar)
            .navigationTitle("Twogether")
            .navigationSplitViewColumnWidth(min: 160, ideal: 190, max: 270)
        } detail: {
            pane(store.section)
                .navigationTitle(store.section.rawValue)
                .toolbar {
                    Button { Task { await store.refresh() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                }
        }
        #else
        TabView(selection: $store.section) {
            ForEach(LetterStore.Section.allCases) { section in
                Tab(section.rawValue, systemImage: section.icon, value: section) {
                    NavigationStack {
                        pane(section)
                            .navigationTitle(section == .today ? "Twogether" : section == .us ? "Us" : "")
                            .compactTitle()
                    }
                }
            }
        }.tabViewStyle(.sidebarAdaptable)
        #endif
    }

    @ViewBuilder private func pane(_ section: LetterStore.Section) -> some View {
        switch section {
        case .today: Today(store: store)
        case .memories: Memories(store: store)
        case .us: Us(store: store)
        }
    }
}

struct LetterWindow: View {
    let store: LetterStore
    @SceneStorage("currentSection") private var selected = "Today"
    var body: some View {
        RootView(store: store, selected: $selected)
            .onOpenURL { store.receiveInvitation($0) }
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                if let url = activity.webpageURL { store.receiveInvitation(url) }
            }
    }
}
