# Twogether for Windows

Use a Windows 11 desktop and the .NET 10 SDK. From the repository root, start the [development service](../backend/README.md) in one terminal and run the following in another.

```powershell
dotnet restore windows/Twogether/Twogether.csproj --locked-mode
dotnet run --project windows/Twogether/Twogether.csproj -c Debug --no-restore
```

Debug connects only to the local synthetic service. Release exposes the labelled example. Session, invitation, an unanswered question and a matching draft are protected with Windows DPAPI for the current user. Partner replies stay in memory. Exports are plaintext only after confirmation. The clipboard is used only on demand. Use Ctrl+1 through Ctrl+3 for Today, Memories and Us, Ctrl+Enter to send, Ctrl+R to refresh and Ctrl+plus or minus for size.

## Verify and package

Stop the manual development server before the disposable test. The CLI suite runs on .NET 10 on any host. Windows presentation, DPAPI, UI Automation and keyboard focus require a Windows session.

```powershell
dotnet run --project windows/Tests/Tests.csproj
node tools/check-desktop.mjs --windows
dotnet build windows/Twogether/Twogether.csproj -c Release
dotnet publish windows/Twogether/Twogether.csproj -c Debug -r win-x64 --self-contained true -o windows/dist/win-x64
```

Keep all files in the output directory together. The local test executable is Twogether.exe. For an ARM64 Windows machine, substitute win-arm64. A cross-build can verify the compiler and resources. On a Windows host, test two synthetic identities using a second local client, check Narrator and high contrast, pause and resume, then verify that signing out removes the protected local state. No store packaging, account registration or signing certificate is necessary for these checks.

## Offscreen WPF check

On Windows use a private test session with the local development dependencies installed. Run from the repository root. This opt-in test hosts the native controls offscreen and uses a temporary DPAPI directory. It fills the example and sign-in forms, joins a synthetic partner, checks draft persistence, sealing, reveal, favourites and sign-out, and renders normal, narrow, larger-text and alternate-theme captures.

```powershell
dotnet restore windows/ViewTests/ViewTests.csproj --locked-mode
dotnet build windows/ViewTests/ViewTests.csproj -c Debug --no-restore
$env:TW_WPF_EVIDENCE = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
node tools/check-desktop.mjs --wpf
```

This test still needs a Windows runtime pass. It does not operate the system microphone, clipboard, file pickers, task switcher or Narrator.

## Audio and letters

The WPF project targets Windows 10 build 19041 APIs on .NET 10 for the [Windows Runtime media player](https://learn.microsoft.com/en-us/uwp/api/windows.media.playback.mediaplayer). Use a supported Windows system with Media Foundation and AAC decoding. For each tap the app verifies a revealed day, requests the authenticated clip and passes the bytes to a [media source in memory](https://learn.microsoft.com/en-us/uwp/api/windows.media.core.mediasource.createfromstream). Deactivation, navigation, completion and Stop release the stream. In the local build, Record starts an audio-only [MediaCapture stream](https://learn.microsoft.com/en-us/uwp/api/windows.media.capture.mediacapture.startrecordtostreamasync?view=winrt-28000) using an [M4A encoding profile](https://learn.microsoft.com/en-us/uwp/api/windows.media.mediaproperties.mediaencodingprofile.createm4a?view=winrt-28000). Stop within 45 seconds, preview or discard, and send once ready. Completed clips belong to the current encrypted draft. Leaving the window cancels active recording. Text remains available if Windows denies microphone access. Check capture, cancellation, privacy settings, the encoder, playback and DPAPI in a real Windows session.

Our Sunday Letter opens from Memories. Edit the current or previous week, review the text, then explicitly save a separate plaintext copy to a new private file if desired. Windows protects up to two recent edits using current-user DPAPI. Reopening requires a fresh match on the account, relationship, week and favourite dates. Restore original discards an edit after confirmation. Signing out or leaving a pair clears these edits. JSON exports contain only account data, questions, dates, own text and voice indicators. Neither export includes recordings.

## Pair the two desktop services

With Node 24, .NET 10 and Python 3.10+ on the same host, install the development server dependencies and run from the repository root.

```sh
(cd backend && npm ci --ignore-scripts)
dotnet build windows/Tests/Tests.csproj --configuration Debug
node tools/check-desktop.mjs --exchange
```

The two clients use their own sign-in, invitation, answer and history requests. Each initiates one pairing with its own time zone and sends first once. The test checks the locked response, weekly favourites, search, denial of third-party access, and revocation after unpairing. It exchanges synthetic container bytes to check audio authorization and direction. It does not open windows, record audio, decode a clip or exercise the operating system credential stores.
