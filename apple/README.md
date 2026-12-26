# Twogether for Apple platforms

Open `Twogether.xcodeproj`, choose **Twogether** for an iPhone or iPad simulator, or **TwogetherMac** for a Mac. Run the [local service](../backend/README.md) on the same Mac for the signed-in experience. Use Debug and synthetic notes only. The shared schemes and SwiftPM resolution are checked in. The targets require iOS/iPadOS 18 or macOS 15, Swift 6.2+ and a current SDK with the iOS and macOS 26 glass APIs. Xcode 27.3 is the reference toolchain. No signing team is set.

Only Debug simulator and Mac builds compile the development transport. Release builds omit the microphone purpose string and the Mac sandbox grants for audio input, selected files and outgoing connections. Physical-device and Release builds keep the self-contained example. Identifiers are provisional. No physical-device installation or account enrolment is needed.

## iPhone and iPad

From the repository root, choose a **dedicated** simulator. Check the runtime first. The example creation command uses an iPhone 17 and the iOS 27.2 runtime. Substitute installed identifiers from the lists, including an iPad for adaptive navigation.

```sh
xcodebuild -list -project apple/Twogether.xcodeproj
xcrun simctl list runtimes
xcrun simctl list devicetypes
phone=$(xcrun simctl create Twogether com.apple.CoreSimulator.SimDeviceType.iPhone-17 com.apple.CoreSimulator.SimRuntime.iOS-27-2)
data=$(mktemp -d)
xcodebuild -project apple/Twogether.xcodeproj -scheme Twogether \
  -derivedDataPath "$data/phone" -destination "platform=iOS Simulator,id=$phone" \
  -parallel-testing-enabled NO build test
xcrun simctl bootstatus "$phone" -b
xcrun simctl install "$phone" "$data/phone/Build/Products/Debug-iphonesimulator/Twogether.app"
xcrun simctl launch "$phone" app.twogether.letters.local
```

The simulation uses only the selected device. For manual interaction, select that device in Simulator. After use, sign out, then run `xcrun simctl shutdown "$phone"`. To move the development build to another compatible simulator, archive the app bundle with `ditto -c -k --keepParent "$data/phone/Build/Products/Debug-iphonesimulator/Twogether.app" "$data/Twogether-Simulator.zip"`. A simulator bundle is incompatible with a phone.

## Mac

```sh
data=$(mktemp -d)
xcodebuild -project apple/Twogether.xcodeproj -scheme TwogetherMac \
  -derivedDataPath "$data/mac" -destination 'platform=macOS' \
  -parallel-testing-enabled NO build test
app="$data/mac/Build/Products/Debug/TwogetherMac.app"
ditto -c -k --keepParent "$app" "$data/Twogether-Mac.zip"
open "$app"
```

In **Letters** use Command-1 through Command-3 for Today, Memories and Us, Command-R to refresh and Command-Return to send. The sandboxed Debug app uses an ad hoc signature and a dedicated local login Keychain namespace. Debug packaging is for local testing on a compatible Mac. Distribution would require an owner-selected team, signing, an entitlement review, notarization and an independently validated service.

## Code and tests

`TwogetherKit` holds the validated domain models, local Supabase Swift PostgREST adapter, date arithmetic, voice envelope, export and Sunday Letter rules. `Shared` contains SwiftUI, the observable store, Keychain-backed draft protection and AVFoundation. The platform entry points are separate. `swift test --package-path apple/TwogetherKit` runs standalone checks. [Paired tests](../docs/verification.md) use disposable accounts and their own service. Tests that need a second client explicitly skip when their driver is absent.

Edit `project.yml` for target changes. After adding files to app or Xcode test targets, run `(cd apple && xcodegen generate)` with XcodeGen 2.49.1. Building the checked-in project needs no generator.
