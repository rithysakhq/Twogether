import SwiftUI
import TwogetherKit

struct FirstMinute: View {
    @Bindable var store: LetterStore

    var body: some View {
        PageLayout(width: 480) {
            switch store.step {
            case .welcome:
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        NotesMark(size: 50)
                        Text("Twogether").font(.system(.title2, design: .serif, weight: .bold))
                    }
                    .padding(.bottom, 16)
                    Eyebrow("1 of 3  /  A daily letter")
                    Text("A little closer, one question at a time.")
                        .font(Paper.question).fixedSize(horizontal: false, vertical: true)
                    Text("Leave a note for the person you miss. Your answers open together, whenever you’re both ready.")
                        .font(.body).lineSpacing(4).foregroundStyle(Paper.muted)
                }
                VStack(alignment: .leading, spacing: 12) {
                    Image(systemName: "quote.opening").font(.title3).foregroundStyle(Paper.berry)
                        .frame(maxWidth: .infinity).accessibilityHidden(true)
                    Text("What ordinary thing do you miss doing side by side?")
                        .font(.system(.title2, design: .serif)).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity).padding(.bottom, 8)
                    Eyebrow("Example question").frame(maxWidth: .infinity)
                }.stationery()
                Primary("Show me how", symbol: "arrow.right") { store.go(.sealed) }
                if LetterService.enabled {
                    QuietButton("I already have an account") { store.go(.email) }
                }
            case .sealed, .example:
                DemoPage(sealed: store.step == .sealed)
                if store.step == .sealed {
                    Primary("Open both notes", symbol: "envelope.open") { store.go(.example) }
                } else if LetterService.enabled {
                    Primary("Get started", symbol: "arrow.right") { store.go(.email) }
                } else {
                    Hint("This build includes the example only. No account is connected.", symbol: "info.circle")
                }
                QuietButton("Back") { store.go(store.step == .sealed ? .welcome : .sealed) }
            case .email:
                Eyebrow("Local demo")
                Text("What can we call you?").font(Paper.question)
                Text("Use the same email to return on another device. A one-time code also works for account recovery.")
                    .foregroundStyle(Paper.muted)
                TextField("First name", text: $store.name).entryField()
                    .accessibilityLabel("First name")
                TextField("Email", text: $store.email)
                    #if os(iOS)
                    .keyboardType(.emailAddress).textInputAutocapitalization(.never)
                    .textContentType(.emailAddress)
                    #endif
                    .autocorrectionDisabled().entryField().accessibilityLabel("Email")
                Hint("Choose an address like fern@example.test. Local mail stays on this computer.", symbol: "envelope")
                Primary("Send code", busy: store.busy) { Task { await store.requestCode() } }
                    .disabled(store.email.isEmpty)
                if store.hasRequestedCode {
                    QuietButton("I already have a code") { store.go(.code) }
                }
                QuietButton("Back") { store.go(.welcome) }
            case .code:
                Eyebrow("Local demo")
                Text("Check your inbox").font(Paper.question)
                Text("Enter the six digits sent to \(store.email). Your code lasts ten minutes.")
                SecureField("Email code", text: $store.otp)
                    #if os(iOS)
                    .keyboardType(.numberPad).textContentType(.oneTimeCode)
                    #endif
                    .entryField().accessibilityLabel("Email code")
                    .onSubmit { if store.otp.count == 6 { Task { await store.verify() } } }
                Hint("Find your code in the local demo inbox on the computer running the service.", symbol: "tray")
                Primary("Continue", busy: store.busy) { Task { await store.verify() } }
                    .disabled(store.otp.count != 6)
                QuietButton("Send another code") { Task { await store.requestCode() } }
                QuietButton("Change email") { store.go(.email) }
            case .profile:
                Text("A name for your notes").font(Paper.title)
                TextField("First name", text: $store.name).entryField()
                Primary("Save my name", busy: store.busy) {
                    Task { await store.perform(.profile, ["name": store.name, "zone": store.zone]) }
                }.disabled(store.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                QuietButton("Sign out") { Task { await store.signOut() } }
            case .signedIn: EmptyView()
            }
        }
    }
}

struct DemoPage: View {
    let sealed: Bool
    var body: some View {
        Eyebrow(sealed ? "2 of 3  /  Example" : "3 of 3  /  Example")
        Text("What ordinary thing do you miss doing side by side?").font(Paper.title)
        Note(author: "You", bodyText: "Picking a loaf at the bakery. You always find the one with the crispiest crust.")
        if sealed {
            VStack(alignment: .leading, spacing: 12) {
                Label("Milo’s note is sealed", systemImage: "envelope.badge.shield.half.filled")
                    .font(.headline).foregroundStyle(Paper.teal)
                Text("You each get to answer in your own words before either of you can read the other’s note.")
                    .foregroundStyle(Paper.muted)
            }.stationery()
        } else {
            Note(author: "Milo", bodyText: "The walk home with a warm loaf between us. We never make it back with both ends.", theirs: true)
            Hint("Your real notes will stay in Memories. This example won’t be saved.", symbol: "book.closed")
        }
    }
}
