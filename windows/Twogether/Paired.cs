using System.IO;
using System.Text;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using Microsoft.Win32;
using Twogether.Letters;

namespace Twogether;

public partial class MainWindow
{
    private void Today()
    {
        if (state?.Pair is not { } pair || state.Today is not { } day || state.Key is not { } key) return;
        Eyebrow(day.Unlocked ? "Both notes are open" : "A note for " + pair.Partner);
        Label(day.Question, 34, title: true);
        switch (day.State)
        {
            case "open":
                var field = Field("Your answer", draft?.Text ?? "", true);
                var counter = Label("", 14, "Muted");
                if (LocalEnabled) VoiceControls(key);
                var submit = ActionButton(draft?.Pending == true ? "Retry sending" : "Send my note", Submit, true);
                send = submit;
                void Count()
                {
                    var length = field.Text.EnumerateRunes().Count();
                    counter.Text = $"{(draft?.Pending == true ? "Pending" : "Private until you both answer")}     {length:N0} / 1,500";
                    submit.IsEnabled = capture == null && length <= 1500 &&
                        (field.Text.Trim().Length > 0 || draft?.Clip != null);
                }
                Count();
                field.TextChanged += (_, _) =>
                {
                    draft = new(key, field.Text, false, draft?.Clip);
                    submit.Content = "Send my note";
                    Count();
                    save.Stop();
                    save.Start();
                };
                if (day.PartnerSkip) Label("Your partner offered to take the day off.", 15, "Teal");
                if (day.SkipRequested) Label("You offered to skip. Both of you need to agree.", 15, "Muted");
                var skip = ActionButton(day.SkipRequested ? "Withdraw skip request" : day.PartnerSkip ? "Agree to skip" : "Suggest skipping today",
                    () => Change("skip", new { pair = key.Pair, day = key.Day, prompt = key.Prompt, enabled = !day.SkipRequested }));
                skip.SetBinding(VisibilityProperty, new System.Windows.Data.Binding("Visibility") { Source = submit });
                break;
            case "waiting":
                if (day.Mine != null) NoteCard("You", Body(day.Mine));
                Label("Sent and sealed", 22, "Teal");
                Label("Your notes open after " + pair.Partner + " answers. You can come back later.");
                break;
            case "skipped":
                Label("You both took today off. Tomorrow brings a new question.");
                break;
            case "revealed":
                Both(day, pair);
                break;
        }
        Label($"Next question {day.Reset.LocalDateTime:g} in your time. Midnight in {pair.Zone}.", 15, "Muted");
    }

    private static string Body(Note note) => note.Text + (note.Voice ? "\nVoice note" : "");

    private async Task Submit()
    {
        if (capture != null || draft == null || draft.Key != state?.Key || state.Today?.State != "open" ||
            (draft.Clip == null && string.IsNullOrWhiteSpace(draft.Text)) || draft.Text.EnumerateRunes().Count() > 1500) return;
        draft = draft with { Pending = true };
        Persist();
        if (send != null) send.Content = "Retry sending";
        await Change("answer", draft.Arguments());
    }

    private void Both(Day day, Pair pair)
    {
        if (!day.Unlocked || day.Mine == null || day.Theirs == null) return;
        NoteCard(pair.Partner, Body(day.Theirs), true, day.Theirs.Reaction);
        PlaybackButton(pair, day, false);
        NoteCard("You", Body(day.Mine), false, day.Mine.Reaction);
        PlaybackButton(pair, day, true);
        var history = screen == Screen.Memories;
        ActionButton(day.Favourite ? "Remove favourite" : "Favourite", async () =>
        {
            await Change("favourite", new { pair = pair.Id, day = day.Id, enabled = !day.Favourite });
            if (history) await History();
        });
        ActionButton(day.Theirs.Reaction == "heart" ? "Remove heart" : "Send a heart", async () =>
        {
            await Change("react", new { pair = pair.Id, day = day.Id, reaction = day.Theirs.Reaction == "heart" ? "" : "heart" });
            if (history) await History();
        });
    }

    private async Task History(bool earlier = false)
    {
        if (state?.Pair == null || session == null) return;
        if (capture != null) Show(Screen.Today);
        var result = await api.History(session, state.Pair.Id, query, favourites, earlier ? cursor : null);
        var offset = earlier ? Reader.VerticalOffset : 0;
        if (!earlier) memories.Clear();
        memories.AddRange(result.Memories);
        cursor = result.Next;
        Show(Screen.Memories);
        Reader.ScrollToVerticalOffset(offset);
    }

    private void Archive()
    {
        Label("Memories", 34, title: true);
        ActionButton("Our Sunday Letter", () => OpenLetter("this"));
        var input = Field("Search questions and notes", query);
        ActionButton("Search", () => { query = input.Text; return History(); }, true);
        ActionButton(favourites ? "Show all notes" : "Favourites only", () => { favourites = !favourites; return History(); });
        if (memories.Count == 0)
            Label(query == "" && !favourites
                ? "After you both answer, your first question and both notes will appear here."
                : "No matches. Try a different phrase or turn off the favourites filter.", color: "Muted");
        foreach (var day in memories)
        {
            Eyebrow(DateOnly.ParseExact(day.Id, "yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture).ToString("D"));
            Label(day.Question, 25, title: true);
            Both(day, state!.Pair!);
        }
        if (cursor != null) ActionButton("Earlier notes", () => History(true));
    }

    private void Us()
    {
        if (state == null || session == null) return;
        var pair = state.Pair;
        var me = state.Me;
        if (pair == null)
        {
            Label(me.Name, 34, title: true);
            ActionButton("Back to pairing", () => Navigate(Screen.Pair));
        }
        else
        {
            Label(me.Name + " & " + pair.Partner, 34, title: true);
            Label("Paired on " + pair.StartDay.ToString("D"));
            Label("Your shared day resets at midnight in " + pair.Zone + ".", 15, "Muted");
            if (pair.Streak > 0) Label(pair.Streak + (pair.Streak == 1 ? " day" : " days") + " of notes together.", color: "Teal");
            if (state.Today is { } today) VisitOptions(pair, today);
        }
        var first = Field("First name", me.Name);
        var zone = Field("Time zone for future invitations", me.Zone);
        ActionButton("Save profile", () => Change("profile", new { name = first.Text, zone = zone.Text }, Screen.Us));
        var spanish = me.Language == "es";
        Label("Question language", 15, "Muted");
        ActionButton(spanish ? "Read questions in English" : "Read questions in Spanish",
            () => Change("language", new { language = spanish ? "en" : "es" }, Screen.Us));
        ActionButton(dark ? "Use light appearance" : "Use dark appearance", () =>
        {
            dark = !dark;
            SetTheme(dark);
            return Navigate(Screen.Us);
        });
        ActionButton("Export my notes", async () =>
        {
            if (!Confirm("Export your own text, dates and questions to an unencrypted JSON file? Choose a new filename in a trusted folder.")) return;
            var picker = new SaveFileDialog { FileName = "Twogether.json", Filter = "JSON|*.json", OverwritePrompt = true };
            if (picker.ShowDialog(this) != true) return;
            if (File.Exists(picker.FileName)) { Notice("Choose a new filename to protect existing files."); return; }
            var result = await api.Call(session, "export", new { confirm = me.Id });
            var file = PersonalExport.Checked(result);
            await using var output = new FileStream(picker.FileName, FileMode.CreateNew, FileAccess.Write, FileShare.None);
            await JsonSerializer.SerializeAsync(output, file, Contract.Json);
            await output.FlushAsync();
            Notice("Your export has been saved.");
        });
        ActionButton("Sign out", SignOut);
        if (pair != null) ActionButton("Unpair", async () =>
        {
            if (Confirm("Both people will lose access to this history. Pairing again starts fresh. Unpair now?"))
                await Change("unpair", new { pair = pair.Id, confirm = me.Id });
        }).Foreground = Ink("Danger");
        ActionButton("Delete my account", async () =>
        {
            if (!Confirm("Permanently erase this account and shared history for both people? This cannot be undone.")) return;
            var result = await api.Call(session, "delete", new { pair = pair?.Id, confirm = me.Id });
            if (result.TryGetProperty("deleted", out var flag) && flag.ValueKind == JsonValueKind.True) Clear();
            else Notice("We could not verify deletion.");
        }).Foreground = Ink("Danger");
        Label("Use Ctrl+1, 2 or 3 to switch sections, Ctrl+Enter to send, and Ctrl+R to refresh.", 14, "Muted");
    }

    private bool Confirm(string prompt) => MessageBox.Show(this, prompt, "Twogether",
        MessageBoxButton.YesNo, MessageBoxImage.Warning, MessageBoxResult.No) == MessageBoxResult.Yes;
}
