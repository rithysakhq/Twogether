# Twogether

One question each day. Write a note or record a short answer while your partner does the same. Open both together. Keep the moments you want to remember.

**Local development only.** Use fictional names and `example.test` addresses. No hosted account, payment, production push, app store or live data is needed. There is no production endpoint in the apps. This version is unsuitable for private conversations until the [cutover and privacy checks](docs/transition.md) pass on a separate, reviewed installation.

## Try a reveal with one app open

In a private terminal run `cd backend`, `npm ci --ignore-scripts` and `npm run demo`. This starts a disposable server and a second fictional account named Mika. Open one Debug client and request a code for `fern@example.test`. Type `mail` in the demo terminal. Enter that one-time code in the client, give yourself a first name and use Mika’s invitation. Type `today` in the terminal, then send a note in the app. You should see **Sent and sealed**. In the same terminal type `reply` followed by a fictional answer. Revisit the two notes in Memories. Sign out and type `quit` to discard the demo. No code is hardcoded and both accounts use the ordinary login and pairing routes.

## Try it with two people on one computer

Use Node 24 and a non-root terminal. On macOS the simplest combination is the native Mac app alongside an iOS simulator.

```sh
cd backend
npm ci --ignore-scripts
npm start
```

1. Launch two different Debug clients from the table below on this computer. On an Android emulator, use the standard host alias. Each client has its own local account store.
2. Choose **Show me how** to see a labelled example. Sign in using `may@example.test`. From a second terminal in `backend`, run `npm run inbox -- may@example.test`. Enter the code in the app. Repeat with `sam@example.test` in the other client.
3. Give each person a first name. Make an invitation in the first window. Enter it in the other window. Write one reply. Look at both screens before responding from the second account.
4. Open **Memories**, mark a day as a favourite and open **Our Sunday Letter**. The letter draws only on your own words from days you both answered. **Us** has a shared visit date and a personal English or Spanish question setting.
5. Sign out from both clients and stop the server with Control-C. Stopping discards the synthetic database. Keep the server running to test quit and relaunch.

| Platform | Native project | Development target |
| --- | --- | --- |
| [iPhone and iPad](apple/README.md) | SwiftUI, Swift concurrency, Swift Package Manager | iOS 18+, simulator |
| [Mac](apple/README.md#mac) | macOS SwiftUI, split view and Letters menu | macOS 15+ |
| [Android](android/README.md) | Kotlin, Jetpack Compose, Material 3 Expressive | API 28+, emulator |
| [Windows](windows/README.md) | C# and WPF | Windows 11, .NET 10 |
| [Linux](linux/README.md) | GTK 4, Python and Secret Service | Local desktop |

## Review the implementation

- [Project map, product decisions and parity](docs/architecture.md)
- [Native style guide and contrast checks](docs/design-system.md)
- [End-to-end checks, test limits and performance](docs/verification.md)
- [API, isolated PostgreSQL and upgrades](backend/README.md)
- [Data preservation, private audio and rollback](docs/transition.md)

The preceding Expo clients are preserved in Git history. The [earlier product brief](docs/history/legacy-brief.md), [earlier design](docs/history/legacy-design.md) and [implementation archive](docs/archive/implementation-plan.md) describe the earlier app. The native projects have independent build paths.
