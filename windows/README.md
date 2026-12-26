# Twogether for Windows

Use a Windows 11 desktop and the .NET 10 SDK. From the repository root, start the [development service](../backend/README.md) in one terminal and run the following in another.

```powershell
dotnet restore windows/Twogether/Twogether.csproj --locked-mode
dotnet run --project windows/Twogether/Twogether.csproj -c Debug --no-restore
```

Debug connects only to the local synthetic service. Release exposes the labelled example. Session, invitation, an unanswered question and a matching draft are protected with Windows DPAPI for the current user. Revealed answers stay in memory. Exports are plaintext only after confirmation. The clipboard is used only on demand. Use Ctrl+1 through Ctrl+3 for Today, Memories and Us, Ctrl+Enter to send, Ctrl+R to refresh and Ctrl+plus or minus for size.

## Verify and package

Stop the manual development server before the disposable test. The CLI suite runs on .NET 10 on any host. Windows presentation, DPAPI, UI Automation and keyboard focus require a Windows session.

```powershell
dotnet run --project windows/Tests/Tests.csproj
node tools/check-desktop.mjs --windows
dotnet build windows/Twogether/Twogether.csproj -c Release
dotnet publish windows/Twogether/Twogether.csproj -c Debug -r win-x64 --self-contained true -o windows/dist/win-x64
```

Keep all files in the output directory together. The local test executable is Twogether.exe. For an ARM64 Windows machine, substitute win-arm64. A cross-build can verify the compiler and resources. On a Windows host, test two synthetic identities using a second local client, check Narrator and high contrast, pause and resume, then verify that signing out removes the protected local state. No store packaging, account registration or signing certificate is necessary for these checks.

## Audio and letters

The WPF project targets Windows 10 build 19041 APIs on .NET 10 for the [Windows Runtime media player](https://learn.microsoft.com/en-us/uwp/api/windows.media.playback.mediaplayer). Use a supported Windows system with Media Foundation and AAC decoding. For each tap the app verifies a revealed day, requests the authenticated clip and passes the bytes to a [media source in memory](https://learn.microsoft.com/en-us/uwp/api/windows.media.core.mediasource.createfromstream). Deactivation, navigation, completion and Stop release the stream. A Windows session is needed to verify playback and private data protection. No microphone is used on this target.

Our Sunday Letter opens from Memories. Edit the current or previous week, review the text, then explicitly save a separate plaintext copy to a new private file if desired. The working edit is memory-only and resets when you switch weeks or leave the session. JSON exports contain only account data, questions, dates, own text and voice indicators. Neither export includes recordings.
