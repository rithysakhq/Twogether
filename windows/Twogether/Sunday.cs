using System.IO;
using System.Text;
using Microsoft.Win32;
using Twogether.Letters;

namespace Twogether;

public partial class MainWindow
{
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
        if (changed) letterText = latest.Compose(state.Me.Name, pair.Partner);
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
            Label("Only your words and shared questions are included. Edits last until you change weeks or leave this session.", 15, "Muted");
            var review = ActionButton("Review for sharing", () => OpenLetter(selection, true), true);
            void Update()
            {
                letterText = editor.Text;
                review.IsEnabled = !string.IsNullOrWhiteSpace(letterText) && letterText.EnumerateRunes().Count() <= 24000;
            }
            editor.TextChanged += (_, _) => Update();
            Update();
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
