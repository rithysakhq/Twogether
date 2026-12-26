using System.IO;
using System.Text;
using Microsoft.Win32;
using Twogether.Letters;

namespace Twogether;

public partial class MainWindow
{
    private readonly List<SundayEdit> edits = new();
    private SundayLetter? week;
    private string letterText = "", selection = "this";
    private bool reviewing;

    private void ClearLetter()
    {
        week = null;
        letterText = "";
        selection = "this";
        reviewing = false;
    }

    private async Task OpenLetter(string choice, bool review = false)
    {
        if (session == null || state?.Pair is not { } pair) return;
        var latest = await api.Sunday(session, pair.Id, choice);
        var changed = week == null || week.PairId != latest.PairId || week.Author != latest.Author ||
                      week.Ending != latest.Ending || !week.Entries.SequenceEqual(latest.Entries);
        if (changed)
        {
            if (edits.RemoveAll(row => row.Ending == latest.Ending && !row.Matches(latest)) > 0) Persist();
            letterText = edits.FirstOrDefault(row => row.Matches(latest))?.Text
                         ?? latest.Compose(state.Me.Name, pair.Partner);
        }
        selection = choice;
        week = latest;
        reviewing = review && !changed;
        Show(Screen.Sunday);
        if (review && changed) Notice("Your favourite days changed. We’ve gathered the latest version.");
    }

    private void LetterEditor()
    {
        if (week == null || week.PairId != state?.Pair?.Id || week.Author != session?.User.Id) return;
        Eyebrow("Week ending " + week.Ending.ToString("D"));
        Label("Our Sunday Letter", 34, title: true);
        if (week.Entries.Length == 0)
        {
            Label("Which day would you keep?", 25, title: true);
            Label("Choose Favourite on a day you both answered. Its question and your words will go here.", color: "Muted");
        }
        else if (reviewing)
        {
            NoteCard("Review before sharing", letterText);
            Label("A copy will be unencrypted. Save only in a private location you trust.", 15, "Muted");
            ActionButton("Save a copy…", SaveLetter, true);
            ActionButton("Back to editing", () => OpenLetter(selection));
        }
        else
        {
            var editor = Field("A letter in your words", letterText, true);
            editor.MinHeight = 270;
            var original = week;
            Label("Edits stay protected on this PC. Changing favourite days, unpairing or signing out clears them.", 15, "Muted");
            var review = ActionButton("Review for sharing", () => OpenLetter(selection, true), true);
            void Update()
            {
                letterText = editor.Text;
                review.IsEnabled = !string.IsNullOrWhiteSpace(letterText) && letterText.EnumerateRunes().Count() <= 24000;
            }
            editor.TextChanged += (_, _) =>
            {
                if (week != original) return;
                Update();
                if (letterText.EnumerateRunes().Count() > 24000)
                {
                    Notice("Use up to 24,000 characters to save your edit.");
                    return;
                }
                edits.RemoveAll(row => row.Ending == original.Ending);
                edits.Insert(0, SundayEdit.Capture(original, letterText));
                if (edits.Count > 2) edits.RemoveRange(2, edits.Count - 2);
                save.Stop();
                save.Start();
            };
            Update();
            ActionButton("Restore original…", () =>
            {
                if (week == original && state?.Pair?.Id == original.PairId &&
                    Confirm("Replace your edits with the words from your favourite days?"))
                {
                    letterText = original.Compose(state.Me.Name, state.Pair.Partner);
                    edits.RemoveAll(row => row.Ending == original.Ending);
                    Persist();
                    Show(Screen.Sunday);
                }
                return Task.CompletedTask;
            });
        }
        ActionButton(selection == "this" ? "Last week" : "This week",
            () => OpenLetter(selection == "this" ? "previous" : "this"));
        ActionButton("Back to memories", () => History());
    }

    private async Task SaveLetter()
    {
        if (!reviewing || week == null || week.PairId != state?.Pair?.Id || week.Author != session?.User.Id) return;
        if (!Confirm("Save a separate unencrypted copy of this letter? It will remain outside Twogether.")) return;
        var picker = new SaveFileDialog { FileName = "Sunday Letter.txt", Filter = "Plain text|*.txt", OverwritePrompt = true };
        if (picker.ShowDialog(this) != true) return;
        if (File.Exists(picker.FileName)) { Notice("Choose a new filename to protect existing files."); return; }
        await using var stream = new FileStream(picker.FileName, FileMode.CreateNew, FileAccess.Write, FileShare.None);
        await using var text = new StreamWriter(stream, new UTF8Encoding(false));
        await text.WriteAsync(letterText);
        await text.FlushAsync();
        Notice("Your copy has been saved.");
    }
}
