# Twogether for Android

The Kotlin app targets API 37, supports API 28+, and uses Compose Material 3 Expressive. Use JDK 21, the checked-in Gradle wrapper and an Android SDK with platform 37. The Gradle Kotlin DSL pins Android Gradle Plugin 9.5.3, Kotlin 2.4.21, Compose BOM 2026.12.00 and Material 3 1.5.0. The wrapper checks the distribution SHA-256 in `gradle/wrapper/gradle-wrapper.properties`.

## Build and run

Use an owner-configured Android SDK and an isolated AVD named Twogether. Install SDK components and review licences yourself through Android Studio's SDK Manager if needed. Set `ANDROID_HOME` or supply an untracked `local.properties`. From `android` run

```sh
./gradlew --no-daemon :app:assembleDebug :app:testDebugUnitTest :app:lintDebug
```

Start the [disposable service](../backend/README.md) on the emulator host. Debug can reach only the standard emulator alias `10.0.2.2:47832`. Inspect `adb devices`. Use the serial of your own emulator for manual testing.

```sh
adb -s "$TW_EMULATOR" emu avd name
adb -s "$TW_EMULATOR" install -r app/build/outputs/apk/debug/app-debug.apk
adb -s "$TW_EMULATOR" shell am start -n app.twogether.android.local/app.twogether.android.MainActivity
```

Run the following on a test host with **only** the dedicated, fresh emulator connected. Connected instrumentation can select multiple devices. For tablet review repeat using a dedicated large-screen configuration.

```sh
./gradlew --no-daemon :app:connectedDebugAndroidTest
```

The local package is `app/build/outputs/apk/debug/app-debug.apk`. Release uses a separate application ID, disables the demo service and omits both network and microphone permissions. `./gradlew :app:assembleRelease` builds an unsigned package. No store configuration or signing credentials are included.

## Without an Android SDK

```sh
./gradlew --no-daemon -PdomainOnly :core:test
```

This runs the JVM business rules with the same Kotlin serialization, coroutine controller and HTTP adapter. The [paired driver](../docs/verification.md) can also run against Swift. These checks do not build an APK.

The production vault uses Android Keystore, AES-GCM and atomic writes below `noBackupFilesDir`. The Compose and file tests run the same encrypted AtomicFile implementation with a disposable JVM key in the test source set. The component test uses the loopback address of the JVM. The instrumentation test uses the real Android Keystore with a per-run alias and isolated folder, checks reopen and sign-out, then deletes only that test state. Run it on a dedicated emulator. Display preferences are the only values written to unencrypted preferences. The activity uses a secure surface. Synthetic frame captures use a test-only Activity in the JVM, without weakening the app's window flags.
