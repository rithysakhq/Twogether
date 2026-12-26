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

For the Android UI journey, prepare the [Android development build](../android/README.md) with SDK 37. Run `node tools/check-pair.mjs --compose` to connect the Compose test to the Swift peer. The Compose test uses Robolectric and a test-only key for the same atomic encrypted file used by the app. Exercise Keystore, permission UI and the media codec separately on a dedicated emulator. The [Xcode schemes](../apple/README.md) cover the Apple clients. The cross-client simulator UI test and the Mac offscreen test are opt-in and skip without their drivers.

```sh
dotnet run --project windows/Tests/Tests.csproj
node tools/check-desktop.mjs --windows
node tools/check-desktop.mjs --linux
node tools/check-desktop.mjs --exchange
```

The exchange check pairs the C# and Python clients, swaps the sender and invitation owner after unpairing, and verifies the other client’s synthetic audio payload in each direction. It checks that neither account can recover the old day. The test bytes check transport and authorization only. No display server is needed.

See [Windows packaging](../windows/README.md) and [GTK validation](../linux/README.md) for platform details. The GTK test requires an isolated desktop or virtual machine with its own keyring.

## Reproduce the mobile journey

Use a dedicated, signed-out simulator named **Twogether**, in Shutdown state. See [the Apple setup](../apple/README.md) for creation. The driver checks the device name, ID and availability before use. Prepare the development dependencies above, Python 3.11+ and a warm Gradle cache. Assign `phone` to the new simulator's UDID. Choose a fresh evidence directory outside the checkout for each run.

```sh
checks=$(mktemp -d)
xcodebuild -project apple/Twogether.xcodeproj -scheme Twogether \
  -configuration Debug -derivedDataPath "$checks/derived" \
  -destination "platform=iOS Simulator,id=$phone" -parallel-testing-enabled NO \
  build-for-testing
products="$checks/derived/Build/Products"
python3 tools/check-mobile.py --udid "$phone" --products "$products" \
  --mode core --interruptions --output "$checks/paired"
python3 tools/check-mobile.py --udid "$phone" --products "$products" \
  --mode measure --output "$checks/timing"
```

`core` uses the Kotlin/JVM client and a third account. Use `--mode compose` with the Android SDK to exercise the Robolectric UI instead. `--interruptions` temporarily denies microphone access to the simulator development app and disconnects the private service. It resets that permission after the test. The driver relays a one-time code to XCUITest through its temporary directory, checks both sender orders with new pair IDs and closes the service and simulator. Use only synthetic content. Keep screenshots, Xcode logs and the result bundle private. If a test stops before sign-out, use a clean, dedicated simulator for the next run.

`measure` uses four signed-in process relaunches and a synthetic partner who has already answered. A disposable database advances one day per pass, starting with 120 prior mutual completions. `summary.txt` reports medians and ranges. `ready` starts at app initialization, `edit` at the first accepted text change, `feedback` at the Send action and `history` when the first page is requested. Each ends on the first display-link timestamp after SwiftUI observes the relevant state. `reveal` starts at the local service's second-answer commit acknowledgement. Simulator and host share a clock. Intervals during three upward and one downward scroll are sampled at a requested 60 Hz. Longer gaps can include host contention. These are proxies for visual response, excluding OS process launch and physical input. They cannot prove scan-out timing, animation completion or physical device smoothness. The final three counts cover state, answer and history RPCs. Debug simulator measurement records no reply text.

## Reproduce the Mac journey

Use the same development backend dependencies. This test builds the view tree in an invisible, non-key Mac window. It uses a separate login Keychain namespace, two synthetic identities and a temporary inbox restricted to these two addresses. The test fails if the window is visible or key. Run it independently of the other clients.

```sh
checks=$(mktemp -d)
xcodebuild -project apple/Twogether.xcodeproj -scheme TwogetherMac \
  -configuration Debug -derivedDataPath "$checks/derived" \
  -destination 'platform=macOS' -parallel-testing-enabled NO build-for-testing
python3 tools/check-mac.py --products "$checks/derived/Build/Products" \
  --output "$checks/offscreen"
python3 tools/check-mac.py --products "$checks/derived/Build/Products" \
  --measure --output "$checks/measure"
```

The second command starts four fresh XCTest hosts. Each one restores a signed-in session from its own protected store, lays out Today at 680 × 780 points, edits a draft and sends the second reply. It rasterizes the reveal offscreen, loads 20 memories and scrolls the native clip view by 145 points twelve times. A local companion advances the couple's day after each pass. It starts with 120 completed days and counts only the app's state, answer and history requests. Keep the captures and numbers outside version control. The commands close the temporary service on exit.

## Check the standalone Release preview

After compiling the unsigned Release targets, inspect the built bundle and the actual merged Android manifest. Use the build system's output paths on your host. For an APK, obtain XML using `apkanalyzer manifest print app-release-unsigned.apk` and store it outside Git.

```sh
swift test -c release --package-path apple/TwogetherKit
python3 tools/check-release.py "$MAC_APP" "$IPHONE_SIM_APP" "$MERGED_ANDROID_XML"
```

The Swift test checks that account, verification and data operations fail closed. The script checks Apple bundle IDs, purpose strings and development markers. The Android check rejects the demo route, reminder receiver, network, microphone and notification permissions, backups and cleartext. These checks do not establish signing, runtime privacy, binary provenance or store eligibility.

## Manual acceptance sequence

1. Use three synthetic identities. Complete onboarding on two, quit one while waiting for a partner, then reopen. Attempt self-link, old code, duplicate join, unrelated account and replacement of a current partner. Only one join may win.
2. Write a multiline draft and relaunch. Send it from the first client. Check both responses, history, search, audio and the unrelated account before the second person responds. No route may expose the first person's content to another reader.
3. Send the second answer. Confirm both names and the same question. Change the reader's question language. The ID and replies must stay fixed. Mark a favourite and edit the Sunday Letter. Check its sharing review with no external recipient.
4. Repeat with the second client sending first. Deny microphone access. Write text, interrupt the connection, relaunch and retry. Check that only one answer was committed. Try the same retry after the shared day changes. It must not answer tomorrow's question.
5. Change the shared visit on one client. Try saving an older date from the other. Confirm before removing a date. Unpair and verify former access fails. Pair again and verify no old history, visit, draft or weekly edit appears.
6. Check an empty first day, deep pagination, one-sided skip, mutual skip, missed days, DST, a departure, an expired session and account deletion. Run only on disposable fixtures. Review keyboard avoidance, focus order, back behavior, quiet and offline states, permission denial, dark appearance and large type in portrait and landscape.

## Evidence limits for this development version

- SwiftPM tests, Xcode simulator builds and UI checks ran on iOS 27.2, with a second run on iPadOS. A Mac test rendered the native view hierarchy without activating a window. Interactive Mac menu and desktop compositor behavior need manual review.
- The cross-client exercise used iPhone or iPad with Compose in Robolectric API 37, native graphics and the real controller. The original paired UI runs used an in-memory vault. Further runs at 360 × 640 and 800 × 360 dp with the Swift companion used the real atomic encrypted file and a temporary JVM key. After departure the test reads the file again and verifies that the old relationship ID and weekly edit are absent. A separate Kotlin regression stops the caller during a vault write and checks that unpair and sign-out cleanup still finish. Both sender orders and former-partner denial ran against one disposable service. The Android SDK was unavailable on this host. APK assembly, Android lint, instrumentation, Android Keystore and actual Android recording remain unverified.
- WPF Debug and Release compiled using .NET 10 cross-targeting. The C# adapter and contract ran. WPF presentation, UI Automation, DPAPI and playback require Windows. GTK 4 ran on Linux ARM64 with Xvfb, a private session bus and a disposable keyring. A test sink decoded a synthetic AAC note to PCM.
- The local Auth and Storage fixtures are deliberately limited. The privacy suite does not establish production readiness. No real email, shared audio, hosted Storage, notifications, store entitlement or release signing was tested.

## Performance

Run `(cd backend && npm run measure)` for a fresh comparison. The following is one local PostgreSQL 17 run on Apple silicon with 3,650 completed days, the same two users, eight warm-ups and 60 measured samples per operation. The reference is the second migration on the same database, followed by the seventh. Units are elapsed milliseconds. The test resets today's synthetic replies between iterations.

| Operation | Earlier median | Updated median | Earlier p95 | Updated p95 |
| --- | ---: | ---: | ---: | ---: |
| Streak helper | 1.345 | 0.134 | 1.576 | 0.173 |
| Today | 2.050 | 0.872 | 2.699 | 1.023 |
| Second answer | 2.140 | 0.926 | 2.862 | 1.125 |
| First 20 memories | 1.891 | 1.240 | 2.587 | 1.418 |
| Next 20 | 1.922 | 1.231 | 2.545 | 1.397 |
| Favourites | 1.907 | 1.730 | 2.670 | 1.965 |

The improvement comes from storing the consecutive run at completion and bounding the history page before expanding its cards. A state refresh takes one RPC. The second send returns the reveal in its own response. The waiting client refreshes independently. HTTP, encoding, animation, launch, polling delay and screen rendering are outside these measurements. System load and cache order can change the numbers. The earlier Expo app had a different workflow and no comparable device baseline.

### Mac offscreen timings

These medians compare four fresh Debug test processes per build, before and after reusing calendar and date parsing logic in the history cards. Both runs used the same Apple silicon Mac and test harness. Host load varied and the ranges overlap. Each pass issued one state, one answer and one history RPC. The comparison does not establish a launch-speed gain.

| Timed operation | Before (ms) | After (ms) | After range (ms) |
| --- | ---: | ---: | ---: |
| Restore a session through the first Today raster | 109.21 | 106.50 | 100.80–109.12 |
| Accept the first edit through redraw | 8.38 | 7.93 | 7.09–8.25 |
| Start submitting through the first redraw | 28.47 | 25.48 | 24.38–26.08 |
| Second commit acknowledged through reveal raster | 53.91 | 50.80 | 47.41–51.31 |
| Submit through reveal raster | 72.59 | 67.03 | 64.75–68.43 |
| Open the first history page through raster | 100.42 | 96.33 | 87.22–101.21 |
| Mean duration of one forced scroll and raster | 16.79 | 15.73 | 15.10–16.53 |

The first measurement excludes process creation, verification of the email code and display scan-out. Screen composition, actual input, user-perceived waiting partner latency and refresh rate require separate device checks. One forced scroll step took 46.95 ms in the updated build. Avoid treating the step average as a frame rate.

A repeat of the updated Mac build with variable host load measured 127.04 ms to the first Today raster (108.62–293.74), 10.64 ms for the first edit, 36.60 ms for submit feedback, 60.38 ms from the second commit to the reveal, and 108.68 ms for history. The slowest forced scroll step reached 70.40 ms. Each of the four fresh processes again made one state, one answer and one history call. The spread is greater than the difference between builds.

### iPhone simulator timings

Four Debug process relaunches on an iPhone 17 simulator running iOS 27.2 used the display-link method above. The local service had 120 prior days at the start. A development host was shared with other workloads. There is no equivalent timing for the old client.

| Interval | Median (ms) | Range (ms) |
| --- | ---: | ---: |
| App initialization to restored Today | 3242.67 | 3118.23–3462.91 |
| First accepted edit to display callback | 72.69 | 48.28–92.40 |
| Send action to first feedback | 72.15 | 69.98–82.02 |
| Second commit acknowledged to reveal | 68.90 | 63.36–72.43 |
| Request first page to history display callback | 80.06 | 78.04–103.09 |

One of the 2,237 display-link intervals measured during scrolling exceeded 25 ms. The largest per-run 95th percentile was 16.67 ms. Each test used one answer RPC, one history RPC and 3–4 state RPCs including refreshes. The timing describes the second sender. A waiting partner refreshes separately. A requested 60 Hz display link cannot prove that each frame rendered on time.
