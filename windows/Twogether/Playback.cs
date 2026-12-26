using System.Security.Cryptography;
using System.Windows.Controls;
using System.Windows.Automation;
using Twogether.Letters;
using Windows.Media.Core;
using Windows.Media.Playback;
using Windows.Storage.Streams;

namespace Twogether;

public partial class MainWindow
{
    private MediaPlayer? player;
    private MediaSource? source;
    private InMemoryRandomAccessStream? media;
    private Button? playing;
    private string playbackTitle = "";
    private int playbackRevision;

    private void StopPlayback()
    {
        ++playbackRevision;
        var current = player;
        player = null;
        if (playing != null)
        {
            playing.Content = playbackTitle;
            AutomationProperties.SetName(playing, playbackTitle);
        }
        playing = null;
        playbackTitle = "";
        if (current != null)
        {
            current.Pause();
            current.Source = null;
            current.Dispose();
        }
        source?.Dispose();
        media?.Dispose();
        source = null;
        media = null;
    }

    private void Finished(MediaPlayer sender, bool failed)
    {
        _ = Dispatcher.InvokeAsync(() =>
        {
            if (!ReferenceEquals(sender, player)) return;
            StopPlayback();
            if (failed) Notice(new ServiceException("audio").Guidance);
        });
    }

    private void PlaybackButton(Pair pair, Day day, bool mine)
    {
        if (!day.Unlocked || (mine ? day.Mine : day.Theirs)?.Voice != true) return;
        string title = mine ? "Play your voice note" : $"Play {pair.Partner}’s voice note";
        Button? button = null;
        button = ActionButton(title, async () =>
        {
            bool stopping = playing == button;
            StopPlayback();
            if (stopping || session == null || button == null || pair.Id != state?.Pair?.Id) return;
            var owner = session;
            var ticket = playbackRevision;
            var bytes = await api.Audio(owner, pair.Id, day, mine);
            bool Current() => ticket == playbackRevision && owner == session && pair.Id == state?.Pair?.Id && IsActive;
            await PlayBytes(button, title, bytes, Current);
        });
    }

    private async Task PlayBytes(Button button, string title, byte[] bytes, Func<bool> Current)
    {
        try
        {
            if (!Current()) return;
            var stream = new InMemoryRandomAccessStream();
            media = stream;
            using (var writer = new DataWriter(stream))
            {
                writer.WriteBytes(bytes);
                await writer.StoreAsync();
                writer.DetachStream();
            }
            if (!Current()) { StopPlayback(); return; }
            stream.Seek(0);
            source = MediaSource.CreateFromStream(stream, "audio/mp4");
            player = new MediaPlayer();
            player.CommandManager.IsEnabled = false;
            player.MediaEnded += (sender, _) => Finished(sender, false);
            player.MediaFailed += (sender, _) => Finished(sender, true);
            player.Source = source;
            playing = button;
            playbackTitle = title;
            button.Content = "Stop playback";
            AutomationProperties.SetName(button, "Stop playback");
            player.Play();
        }
        catch (Exception)
        {
            StopPlayback();
            throw new ServiceException("audio");
        }
        finally { CryptographicOperations.ZeroMemory(bytes); }
    }
}
