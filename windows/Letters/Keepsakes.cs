using System.Text.Json;

namespace Twogether.Letters;

public sealed record Entry(DateOnly Day, string Question, string Text, bool Voice)
{
    public override string ToString() => "Entry (private)";
}

// Explicit types keep unrecognised fields out of a document or editor.
public sealed record PersonalExport(int Version, string Name, string Zone, Entry[] Entries)
{
    public static PersonalExport Checked(JsonElement payload)
    {
        var file = payload.Deserialize<PersonalExport>(Contract.Json);
        if (file is not { Version: 1, Name: not null, Zone: not null, Entries: not null } ||
            file.Entries.Any(e => e is not { Text: not null, Question: not null }))
            throw new ServiceException("invalid");
        return file;
    }
    public override string ToString() => "Personal export (private)";
}

public sealed record SundayLetter(string Author, string PairId, DateOnly Ending, Entry[] Entries)
{
    public SundayLetter Validate(string author, string pair)
    {
        if (Author != author || PairId != pair || Ending.DayOfWeek != DayOfWeek.Sunday ||
            Entries is null || Entries.Length > 7) throw new ServiceException("invalid");
        int last = -1;
        foreach (var item in Entries)
        {
            if (item == null || item.Day.DayNumber <= last || Ending.DayNumber - item.Day.DayNumber is < 0 or > 6 ||
                string.IsNullOrEmpty(item.Question) || item.Text == null || (item.Text.Length == 0 && !item.Voice))
                throw new ServiceException("invalid");
            last = item.Day.DayNumber;
        }
        return this;
    }

    public string Compose(string me, string partner)
    {
        if (Entries.Length == 0) return "";
        var paragraphs = new List<string> { $"Dear {partner},", "Here’s what I want to remember from our week." };
        foreach (var item in Entries)
        {
            var text = item.Text.Length == 0 ? "I left this answer in a voice note." : item.Text;
            paragraphs.Add($"“{item.Question}”\n{text}");
        }
        paragraphs.Add($"Until our next hello,\n{me}");
        return string.Join("\n\n", paragraphs);
    }
    public override string ToString() => "Sunday Letter (private)";
}

// Local edits have no partner answers, generated questions or delivery consent.
// Resolve only against a fresh, validated Sunday page for this account.
public sealed record SundayEdit(string Author, string PairId, DateOnly Ending, DateOnly[] Days, string Text)
{
    public static SundayEdit Capture(SundayLetter page, string text)
    {
        page.Validate(page.Author, page.PairId);
        if (page.Entries.Length == 0 || text.EnumerateRunes().Count() > 24000)
            throw new ServiceException("invalid");
        return new(page.Author, page.PairId, page.Ending, page.Entries.Select(item => item.Day).ToArray(), text);
    }

    public bool Matches(SundayLetter page) => Author == page.Author && PairId == page.PairId &&
        Ending == page.Ending && Days is { Length: > 0 and <= 7 } &&
        Days.SequenceEqual(page.Entries.Select(item => item.Day));

    public override string ToString() => "Sunday edit (private)";
}
