# How a day moves through Twogether

## The daily exchange

Both people sign in with a one-time email code. A new account supplies a first name. An existing account can sign in again without a password. The demo accepts only synthetic mail and expires sessions after 24 hours. The opening example has no service or database state.

One person creates a 24-hour invitation. The database stores a digest. Joining locks the two accounts in a stable order and creates one relationship key with exactly two members. An account can belong to one active pair. Each change of relationship creates a new key, including a reunion of the same people. A missing partner returns the person to pairing.

The inviter's IANA zone defines the shared day. UTC is the safe default. Each screen uses the server day and reset instant. The local clock may format that instant, but cannot select a prompt. The schedule advances through 72 stable questions in calendar order with an offset for the couple. English and Spanish share IDs. Only question text is translated.

| Event | Result |
| --- | --- |
| First person sends | The server commits once. The other account has an open question. Neither client receives the other's words or audio. |
| Both send | The second commit completes the day under a lock. The same projection supplies reveal, history and reactions. |
| Both vote to skip before an answer | The day closes quietly. A single vote can be withdrawn. An answer cancels the pending vote. |
| Request is retried | The current pair, date and question must match. An identical send is safe to repeat. Different content cannot overwrite a sent note. |
| A new day starts | Unanswered notes stay private. The streak counts consecutive mutual days, with today still available until the next reset. |
| A pair ends | Old history, favourites, recordings and visits immediately fail active membership checks. Neither person inherits the old key in a later pairing. |

The service is the privacy boundary. A first response, an unrelated account or a former partner cannot fetch a sealed note through search, history, the weekly letter or the audio operation. Sensitive rows never go through a realtime subscription. Active clients refresh periodically and at resume. Apple and Android normally refresh once per second while waiting, every 12 seconds while settled, and every seven seconds offline. Background sessions do not need a stream of relationship content.

## Components

- **Database** — [ordered migrations](../backend/supabase/migrations) create private relations, a public invoker RPC and a restricted private dispatcher. Use [the contract](../backend/README.md) and run the upgrade tests after each change. [Generated types](../backend/database.types.ts) cover the public RPC and server-only rows. No client depends on a database connection.
- **Development gateway** — [service.mjs](../backend/local/service.mjs) supplies a loopback substitute for the Auth and PostgREST perimeter. The session determines the transaction-local subject. No client selects its own user ID. Real Auth, hosted Storage, retention and account-erasure workers remain separate release checks.
- **Apple** — [TwogetherKit](../apple/TwogetherKit) defines the domain and an actor-based transport using Supabase Swift PostgREST. The observable [LetterStore](../apple/Shared/LetterStore.swift) drives SwiftUI. Scene restoration stores the section. Secrets use Keychain. Large drafts use authenticated encryption with a separate Keychain key.
- **Android** — [core](../android/core) provides the typed Kotlin adapter, JSON validation and coroutine controller. The [Activity and ViewModel](../android/app/src/main/kotlin/app/twogether/android/MainActivity.kt) collect state with the lifecycle. The vault uses a Keystore key and an atomic file excluded from backup.
- **Windows** — [Letters](../windows/Letters) holds the C# contract. [WPF](../windows/Twogether) owns presentation, navigation and DPAPI storage for the signed-in Windows user.
- **Linux** — [letters.py](../linux/letters.py) validates projections. [GTK](../linux/twogether.py) renders the UI on the main loop, dispatches I/O separately and requires Secret Service for protected persistence.
- **Test data** — [versioned synthetic vectors](../shared) exercise the same states across independently written clients. No shared rendering runtime is involved.

## Product parity in the development builds

| Journey | iPhone / iPad | Android | Mac | Windows | Linux |
| --- | --- | --- | --- | --- | --- |
| Example, email code and pairing | SwiftUI | Compose | SwiftUI | WPF | GTK |
| Today, drafts, mutual skip and reveal | Yes | Yes | Yes | Yes | Yes |
| History, search, favourites, reactions | Yes | Yes | Yes | Yes | Yes |
| English / Spanish questions, visit date | Yes | Yes | Yes | Yes | Yes |
| Weekly private keepsake | Protected edit | Protected edit | Protected edit | Protected edit | Protected edit |
| Explicitly share a reviewed copy | Share sheet | Sharesheet | Share sheet | Save a file | Save a file |
| Short voice answer | AVFoundation | MediaRecorder | AVFoundation | WinRT | GStreamer |
| Authenticated replay | AVFoundation | MediaPlayer | AVFoundation | WinRT | GStreamer |
| One-time personal reminder | Local notification | Inexact alarm | Local notification | — | — |
| Profile, appearance, local export, unpair, sign out, deletion | Yes | Yes | Yes | Yes | Yes |

Windows and Linux retain up to two recent Sunday edits in the desktop account’s protected store. Reopening an edit requires a new authorised response for the same author, relationship, Sunday and ordered set of favourite dates. No share approval or partner reply is stored with an edit. Changes to favourites invalidate the saved text on the next check. Signing out or discovering a different relationship clears these edits.

This table describes implemented paths. [Runtime evidence and checks](verification.md) have a narrower scope. Interface copy is English. Export includes the owner's current notes and voice indicators. A copy explicitly exported or shared is outside Twogether's protections. No subscription, production push or public web endpoint is enabled. The private service enforces access on the server. It does not provide end-to-end encryption.

See [device integrations](device-integration.md) for the invitation review flow and the domain verification checklist.

## Historical decisions

The earlier package entered Expo Router. Its tab screens used simulated pairing and a response model different from the richer screens in the alternate application entry point. This branch keeps the useful behaviors in one contract. None of the old login shortcuts, alternate routers, public recording links or subscription placeholders are launch paths. Preserve the older commits when reviewing the [data transition](transition.md).
