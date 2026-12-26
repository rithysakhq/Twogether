# Verification

Use a fresh checkout on a development machine with Node 24. Keep port 47832 free for one driver at a time. Each driver creates its own disposable accounts, OTP mailbox and database, then shuts down. It will not reuse an existing service. Run the following from the repository root.

```sh
(cd backend && npm ci --ignore-scripts && npm test)
node tools/check-palette.mjs
swift test --package-path apple/TwogetherKit
(cd android && ./gradlew --no-daemon -PdomainOnly :core:test)
node tools/check-pair.mjs
node tools/check-pair.mjs --voice
```

For the paired Swift / Kotlin checks use macOS, Xcode, SwiftPM, JDK 21 and a warmed Gradle wrapper. The voice run uses generated tones, no microphone. Check for two successful client suites and the final confirmation of both sender orders. A standalone test with no companion is expected to skip its integration case.

For the Android UI journey, prepare the [Android development build](../android/README.md) with SDK 37. Run `node tools/check-pair.mjs --compose` to connect the Compose test to the Swift peer. The Compose test uses an in-memory vault and Robolectric. Exercise Keystore, permission UI and the media codec separately on a dedicated emulator. The [Xcode schemes](../apple/README.md) cover the Apple clients. The cross-client simulator UI test and the Mac offscreen test are opt-in and skip without their drivers.

```sh
dotnet run --project windows/Tests/Tests.csproj
node tools/check-desktop.mjs --windows
node tools/check-desktop.mjs --linux
```

See [Windows packaging](../windows/README.md) and [GTK validation](../linux/README.md) for platform details. The GTK test requires an isolated desktop or virtual machine with its own keyring.

## Manual acceptance sequence

1. Use three synthetic identities. Complete onboarding on two, quit one while waiting for a partner, then reopen. Attempt self-link, old code, duplicate join, unrelated account and replacement of a current partner. Only one join may win.
2. Write a multiline draft and relaunch. Send it from the first client. Check both responses, history, search, audio and the unrelated account before the second person responds. No route may expose the first person's content to another reader.
3. Send the second answer. Confirm both names and the same question. Change the reader's question language. The ID and replies must stay fixed. Mark a favourite and edit the Sunday Letter. Check its sharing review with no external recipient.
4. Repeat with the second client sending first. Deny microphone access. Write text, interrupt the connection, relaunch and retry. Check that only one answer was committed. Try the same retry after the shared day changes. It must not answer tomorrow's question.
5. Change the shared visit on one client. Try saving an older date from the other. Confirm before removing a date. Unpair and verify former access fails. Pair again and verify no old history, visit, draft or weekly edit appears.
6. Check an empty first day, deep pagination, one-sided skip, mutual skip, missed days, DST, a departure, an expired session and account deletion. Run only on disposable fixtures. Review keyboard avoidance, focus order, back behavior, quiet and offline states, permission denial, dark appearance and large type in portrait and landscape.

## Evidence limits for this development version

- SwiftPM tests, Xcode simulator builds and UI checks ran on iOS 27.2, with a second run on iPadOS. A Mac test rendered the native view hierarchy without activating a window. Interactive Mac menu and desktop compositor behavior need manual review.
- The cross-client exercise used iPhone or iPad with Compose in Robolectric API 37, native graphics, the real controller and a test vault. Both sender orders and former-partner denial ran against one disposable service. The Android SDK was unavailable on this host. APK assembly, Android lint, instrumentation, Android Keystore and actual Android recording remain unverified.
- WPF Debug and Release compiled using .NET 10 cross-targeting. The C# adapter and contract ran. WPF presentation, UI Automation, DPAPI and playback require Windows. GTK 4 ran on Linux ARM64 with Xvfb, a private session bus and a disposable keyring. A test sink decoded a synthetic AAC note to PCM.
- The local Auth and Storage fixtures are deliberately limited. The privacy suite does not establish production readiness. No real email, shared audio, hosted Storage, notifications, store entitlement or release signing was tested.

## Performance

Run `(cd backend && npm run measure)` for a fresh comparison. The following is one local PostgreSQL 17 run on Apple silicon with 3,650 completed days, the same two users, eight warm-ups and 60 measured samples per operation. The reference is the second migration on the same database, followed by the fifth. Units are elapsed milliseconds. The test resets today's synthetic replies between iterations.

| Operation | Earlier median | Updated median | Earlier p95 | Updated p95 |
| --- | ---: | ---: | ---: | ---: |
| Streak helper | 1.453 | 0.160 | 1.552 | 0.214 |
| Today | 2.400 | 0.972 | 2.589 | 1.146 |
| Second answer | 2.426 | 1.068 | 2.661 | 1.324 |
| First 20 memories | 2.157 | 1.428 | 2.374 | 1.625 |
| Next 20 | 2.128 | 1.443 | 2.357 | 1.666 |
| Favourites | 2.200 | 2.003 | 2.472 | 2.219 |

The improvement comes from storing the consecutive run at completion and bounding the history page before expanding its cards. A state refresh takes one RPC. The second send returns the reveal in its own response. The waiting client refreshes independently. HTTP, encoding, animation, launch, polling delay and screen rendering are outside these measurements. System load and cache order can change the numbers. The earlier Expo app had a different workflow and no comparable device baseline.
