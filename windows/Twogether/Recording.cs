using System.Diagnostics;
using System.Security.Cryptography;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Threading;
using Twogether.Letters;
using Windows.Media.Capture;
using Windows.Media.MediaProperties;
using Windows.Storage.Streams;

namespace Twogether;

public partial class MainWindow
{
    // The local composer uses an audio-only WinRT stream. There is no file
    // picker, microphone open on launch, or temporary plaintext recording.
    private MediaCapture? capture;
    private InMemoryRandomAccessStream? recording;
    private DispatcherTimer? progress;
    private readonly Stopwatch elapsed = new();

    private void CancelRecording()
    {
        progress?.Stop();
        progress = null;
        elapsed.Reset();
        var previous = capture;
        capture = null;
        previous?.Dispose();
        recording?.Dispose();
        recording = null;
    }

    private bool CurrentDraft(DraftKey key) =>
        screen == Screen.Today && key == state?.Key && state.Today?.State == "open" && IsActive;

    private void VoiceControls(DraftKey key)
    {
        var actions = new WrapPanel();
        var controls = new WrapPanel { Visibility = Visibility.Collapsed };
        var status = Label("", 16, "Teal");
        status.Visibility = Visibility.Collapsed;
        AutomationProperties.SetLiveSetting(status, System.Windows.Automation.AutomationLiveSetting.Polite);
        Page.Children.Add(actions);
        Page.Children.Add(controls);

        if (draft?.Clip is { } clip)
        {
            var label = $"Preview recording · 0:{clip.Seconds:00}";
            Button? preview = null;
            preview = ActionButton(label, async () =>
            {
                var stopping = playing == preview;
                StopPlayback();
                if (stopping || preview == null || !CurrentDraft(key)) return;
                clip.Validate();
                var ticket = playbackRevision;
                await PlayBytes(preview, label, clip.Bytes.ToArray(),
                    () => CurrentDraft(key) && ticket == playbackRevision && draft?.Clip == clip);
            }, host: actions);
            ActionButton("Discard recording", () =>
            {
                if (draft?.Key == key)
                {
                    draft = draft with { Pending = false, Clip = null };
                    Persist();
                }
                return Navigate(Screen.Today);
            }, host: actions);
        }

        var stop = ActionButton("Stop recording", () => FinishRecording(key), host: controls);
        stop.IsEnabled = false;
        ActionButton("Cancel recording", () => Navigate(Screen.Today), host: controls);
        ActionButton(draft?.Clip == null ? "Record a voice note · 45 sec" : "Record again", async () =>
        {
            if (!LocalEnabled || !CurrentDraft(key) || capture != null) return;
            StopPlayback();
            try
            {
                var input = new MediaCapture();
                capture = input;
                input.Failed += (sender, failure) =>
                {
                    _ = Dispatcher.InvokeAsync(() =>
                    {
                        if (capture != sender) return;
                        Show(Screen.Today);
                        Notice(new ServiceException("microphone").Guidance);
                    });
                };
                await input.InitializeAsync(new MediaCaptureInitializationSettings
                {
                    StreamingCaptureMode = StreamingCaptureMode.Audio,
                    MediaCategory = MediaCategory.Speech
                });
                if (capture != input || !CurrentDraft(key)) { CancelRecording(); return; }
                var stream = new InMemoryRandomAccessStream();
                recording = stream;
                var profile = MediaEncodingProfile.CreateM4a(AudioEncodingQuality.Low);
                profile.Audio.ChannelCount = 1;
                profile.Audio.Bitrate = 64000;
                await input.StartRecordToStreamAsync(profile, stream);
                if (capture != input || !CurrentDraft(key)) { CancelRecording(); return; }
                elapsed.Restart();
                actions.Visibility = Visibility.Collapsed;
                status.Text = "Recording 0:00 of 0:45";
                status.Visibility = controls.Visibility = Visibility.Visible;
                if (send != null) send.Visibility = Visibility.Collapsed;
                progress = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(125) };
                progress.Tick += async (_, _) =>
                {
                    if (capture != input) return;
                    int seconds = Math.Min(45, (int)elapsed.Elapsed.TotalSeconds);
                    stop.IsEnabled = seconds >= 1;
                    status.Text = $"Recording 0:{seconds:00} of 0:45";
                    if (seconds >= 45)
                    {
                        if (!busy) await Run(() => FinishRecording(key));
                        else
                        {
                            Show(Screen.Today);
                            Notice("Recording stopped. Your text has been kept.");
                        }
                    }
                };
                progress.Start();
            }
            catch
            {
                CancelRecording();
                if (IsLoaded && screen == Screen.Today) Show(Screen.Today);
                throw new ServiceException("microphone");
            }
        }, host: actions);
    }

    private async Task FinishRecording(DraftKey key)
    {
        if (capture is not { } input || recording is not { } stream) return;
        progress?.Stop();
        int seconds = Math.Min(45, (int)elapsed.Elapsed.TotalSeconds);
        byte[]? bytes = null;
        try
        {
            await input.StopRecordAsync();
            if (capture != input || !CurrentDraft(key)) return;
            if (stream.Size is < 16 or > 524288) throw new ServiceException("microphone");
            stream.Seek(0);
            using var reader = new DataReader(stream.GetInputStreamAt(0));
            uint count = (uint)stream.Size;
            if (await reader.LoadAsync(count) != count) throw new ServiceException("microphone");
            if (capture != input || !CurrentDraft(key)) return;
            bytes = new byte[count];
            reader.ReadBytes(bytes);
            var clip = new VoiceClip(bytes, seconds);
            clip.Validate();
            draft = new(key, draft?.Text ?? "", false, clip);
            bytes = null;
            Persist();
        }
        catch
        {
            throw new ServiceException("microphone");
        }
        finally
        {
            if (bytes != null) CryptographicOperations.ZeroMemory(bytes);
            CancelRecording();
            if (IsLoaded && screen == Screen.Today) Show(Screen.Today);
        }
    }
}
