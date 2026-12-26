import SwiftUI
import TwogetherKit

struct VisitPanel: View {
    @Bindable var store: LetterStore
    let state: Snapshot
    let pair: Pair
    @State private var planning = false
    @State private var removing = false
    @State private var expected = ""
    @State private var date = Date()

    private var today: Date? { state.today.flatMap { CivilDate.parse($0.id) } }
    private var count: Int? {
        guard let day = state.today?.id, let visit = pair.visit else { return nil }
        return CivilDate.distance(from: day, to: visit)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Our next visit", systemImage: "calendar.badge.clock").font(.headline).foregroundStyle(Paper.teal)
            if let visit = pair.visit, let count {
                Text(count < 0 ? "That date has passed" : count == 0 ? "Today" :
                        count == 1 ? "One more sleep" : "\(count) days to go")
                    .font(Paper.title).accessibilityAddTraits(.isHeader)
                Text(CivilDate.display(visit)).foregroundStyle(Paper.muted)
            }
            Button(pair.visit == nil ? "Plan a visit" : "Change date") {
                guard let today else { return }
                expected = pair.visit ?? ""
                date = max(CivilDate.parse(expected) ?? today, today)
                planning = true
            }
            .buttonStyle(.borderless).frame(minHeight: 44)
            .disabled(today == nil || store.busy || store.offline)
            if pair.visit != nil {
                Button("Remove date", role: .destructive) {
                    expected = pair.visit ?? ""
                    removing = true
                }
                .buttonStyle(.borderless).frame(minHeight: 44)
                .disabled(store.busy || store.offline)
                .confirmationDialog("Remove this date for both of you?", isPresented: $removing, titleVisibility: .visible) {
                    Button("Remove for both", role: .destructive) { save("") }
                }
            }
        }
        .stationery()
        .sheet(isPresented: $planning) {
            NavigationStack {
                if let today {
                    PageLayout(width: 440, spacing: 16, top: 12) {
                        Text("Both of you will see this date. Count days together in \(pair.zone).")
                            .foregroundStyle(Paper.muted)
                        DatePicker("Visit date", selection: $date, in: today..., displayedComponents: .date)
                            .environment(\.timeZone, .gmt)
                            #if os(iOS)
                            .datePickerStyle(.graphical)
                            #endif
                        Primary("Save for both") {
                            planning = false
                            save(CivilDate.string(date))
                        }.disabled(store.busy || store.offline)
                    }
                    .navigationTitle("Our next visit").compactTitle()
                    .toolbar { Button("Cancel") { planning = false } }
                }
            }.frame(minWidth: 300, idealWidth: 470, minHeight: 290, idealHeight: 550)
        }
    }

    private func save(_ newDay: String) {
        let args = ["pair": pair.id, "visit": newDay, "expected": expected]
        Task { await store.perform(.visit, args) }
    }
}
