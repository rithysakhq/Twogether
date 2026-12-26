using System.Text.Json;
using System.Text.Json.Serialization;

namespace Twogether.Letters;

public sealed record Actor(string Id);
public sealed record Session([property: JsonPropertyName("access_token")] string AccessToken, Actor User)
{
    public override string ToString() => "Session (private)";
}

public sealed record Identity(string Id, string Name, string Zone, string Language = "en");
public sealed record Pair(string Id, string Partner, string Zone, DateTimeOffset Since, int Streak, DateOnly? Visit = null)
{
    [JsonIgnore] public DateOnly StartDay =>
        DateOnly.FromDateTime(TimeZoneInfo.ConvertTime(Since, TimeZoneInfo.FindSystemTimeZoneById(Zone)).DateTime);
}
public sealed record Invitation(string Code, DateTimeOffset Expires, string? Id = null)
{
    [JsonIgnore] public bool Valid => Expires > DateTimeOffset.UtcNow;
    public override string ToString() => "Invitation (private)";
}

public sealed record Note(string Text, bool Voice, string? Reaction = null)
{
    public override string ToString() => "Note (private)";
}

public sealed record Day(string Id, string Prompt, string Question, DateTimeOffset Reset, string State,
    Note? Mine, Note? Theirs, bool Favourite, bool SkipRequested, bool PartnerSkip)
{
    [JsonIgnore] public bool Unlocked => State == "revealed" && Mine is not null && Theirs is not null;
    [JsonIgnore] public bool Consistent => State switch
    {
        "open" or "skipped" => Mine is null && Theirs is null && !Favourite,
        "waiting" => Mine is not null && Theirs is null && !Favourite,
        "revealed" => Unlocked,
        _ => false
    };
}

public sealed record Snapshot(Identity Me, Pair? Pair, Day? Today, Invitation? Invite, string? InvitationId = null)
{
    public Snapshot Validate(Session session)
    {
        if (Me.Id != session.User.Id || (Pair is null) != (Today is null) || Today?.Consistent == false)
            throw new ServiceException("invalid");
        return this;
    }

    [JsonIgnore] public DraftKey? Key => Pair is null || Today is null ? null :
        new DraftKey(Me.Id, Pair.Id, Today.Id, Today.Prompt);
}
public sealed record Page(string PairId, Day[] Memories, string? Next);
public sealed record DraftKey(string Person, string Pair, string Day, string Prompt)
{
    public Dictionary<string, string> Arguments() => new()
    {
        ["pair"] = Pair, ["day"] = Day, ["prompt"] = Prompt
    };
}
public sealed record VoiceClip(byte[] Bytes, int Seconds)
{
    public void Validate()
    {
        if (Bytes is not { Length: >= 16 and <= 524288 } || Seconds is < 1 or > 45 ||
                !Bytes.AsSpan(4, 4).SequenceEqual("ftyp"u8))
            throw new ServiceException("audio");
    }
    public override string ToString() => "Recording (private)";
}

public sealed record Draft(DraftKey Key, string Text, bool Pending, VoiceClip? Clip = null)
{
    public Dictionary<string, string> Arguments()
    {
        var fields = Key.Arguments();
        fields["text"] = Text;
        if (Clip is not null)
        {
            Clip.Validate();
            fields["audio"] = Convert.ToBase64String(Clip.Bytes);
        }
        return fields;
    }

    public override string ToString() => "Draft (private)";
}
public sealed record LocalState(Session Session, Snapshot? OpenDay, Invitation? Invite, Draft? Draft,
                                SundayEdit[]? Weekly = null)
{
    public static LocalState Capture(Session session, Snapshot? snapshot, Invitation? invite, Draft? draft,
                                     IEnumerable<SundayEdit>? weekly = null)
    {
        var open = snapshot?.Today?.State == "open" && snapshot.Me.Id == session.User.Id
            ? snapshot.Validate(session) : null;
        return new(session, open, snapshot?.Pair is null ? invite : null,
            open?.Key is not null && draft?.Key == open.Key ? draft : null,
            weekly?.Where(edit => edit.Author == session.User.Id && (snapshot == null ||
                (snapshot.Me.Id == session.User.Id && snapshot.Pair?.Id == edit.PairId)))
                .DistinctBy(edit => edit.Ending).Take(2).ToArray());
    }
    public override string ToString() => "Local state (private)";
}

public static class Contract
{
    public static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web)
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull
    };
    public static string TimeZoneName()
    {
        var zone = TimeZoneInfo.Local.Id;
        return zone.Contains('/') ? zone :
            TimeZoneInfo.TryConvertWindowsIdToIanaId(zone, out var result) ? result : "UTC";
    }
}

public sealed class ServiceException(string code) : Exception("Twogether could not complete the request.")
{
    public string Code { get; } = code;
    public string Guidance => Code switch
    {
        "offline" => "Can’t reach the local service. Check the connection and try again.",
        "signed_out" => "Please sign in again. Your session has ended.",
        "invalid_code" => "That code didn’t work. Try again or request a new one.",
        "local_email" => "Use an address ending in @example.test.",
        "name_required" => "Enter a first name of up to 48 characters.",
        "invite_changed" => "Your invitation changed on another device. Check the latest one before trying again.",
        "expired" => "That invitation has expired or been used. Ask for a new one.",
        "self" => "That’s your own code. Enter your partner’s instead.",
        "already_paired" => "One of you is already paired. No connections were changed.",
        "slow_down" => "Wait 15 minutes before trying again.",
        "day_changed" => "A new day has started. Yesterday’s draft wasn’t sent.",
        "pair_changed" => "Your connection changed. Refresh before trying again.",
        "visit_changed" => "The date changed on another device. Check the current plan and try again.",
        "visit_date" => "Choose today or a future date in your shared calendar.",
        "length" => "Please write between 1 and 1,500 characters.",
        "already_sent" => "An answer was already sent from another device.",
        "skip_closed" => "You can skip only before either of you answers.",
        "secure_storage" => "Private storage is unavailable. Check this computer’s account settings.",
        "microphone" => "Couldn’t record a note. Check microphone privacy settings and Windows media components, or type instead.",
        "audio" => "Couldn’t play that recording. Check your sound output and Windows media components.",
        "locked" => "Both notes must be open first.",
        _ => "We couldn’t do that. Please try again."
    };
}
