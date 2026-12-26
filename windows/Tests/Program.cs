using System.Text.Json;
using Twogether.Letters;

static void Require(bool ok, string description)
{
    if (!ok) throw new Exception("Failed check " + description);
}
var file = Path.Combine(AppContext.BaseDirectory, "contract-v1.json");
var vectors = JsonDocument.Parse(File.ReadAllText(file)).RootElement;
Require(vectors.GetProperty("version").GetInt32() == 1, "version");
foreach (var item in vectors.GetProperty("cases").EnumerateArray())
{
    var day = item.GetProperty("day").Deserialize<Day>(Contract.Json)!;
    Require(day.Consistent == item.GetProperty("valid").GetBoolean(), "day consistency");
    Require(day.Unlocked == item.GetProperty("unlocked").GetBoolean(), "mutual reveal");
}
var sundayFile = Path.Combine(AppContext.BaseDirectory, "sunday-v1.json");
var sundayFixture = JsonDocument.Parse(File.ReadAllText(sundayFile)).RootElement;
var page = sundayFixture.GetProperty("page").Deserialize<SundayLetter>(Contract.Json)!.Validate("writer", "first-pair");
Require(page.Compose("Fern", "Mika") == sundayFixture.GetProperty("draft").GetString(), "weekly draft");
try { page.Validate("reader", "first-pair"); throw new Exception("other author allowed"); }
catch (ServiceException) { }
var extra = JsonDocument.Parse("""
    {"version":1,"name":"Fern","zone":"UTC","session":"omit",
     "entries":[{"day":"2026-03-07","question":"What did you see?","text":"A garden","voice":false,"theirs":"omit"}]}
    """).RootElement;
var safe = JsonSerializer.Serialize(PersonalExport.Checked(extra), Contract.Json);
Require(safe.Contains("A garden") && !safe.Contains("omit"), "unknown fields absent from exports");
var user = new Session(Guid.NewGuid().ToString(), new Actor("local"));
var identity = new Identity("local", "May", "UTC");
var pair = new Pair("new", "Noor", "UTC", DateTimeOffset.UtcNow, 1);
var open = new Snapshot(identity, pair, new Day("2026-06-01", "paper-01", "Tea?", DateTimeOffset.UtcNow,
    "open", null, null, false, false, false), null);
var draft = new Draft(open.Key!, "Mint", false);
var sample = new byte[24];
"ftypM4A "u8.CopyTo(sample.AsSpan(4));
var recording = new VoiceClip(sample, 3);
var voiceOnly = new Draft(open.Key!, "", true, recording);
var retry = JsonSerializer.Deserialize<LocalState>(
    JsonSerializer.Serialize(LocalState.Capture(user, open, null, voiceOnly), Contract.Json), Contract.Json)!;
Require(retry.Draft!.Pending && retry.Draft.Clip!.Seconds == 3 &&
        retry.Draft.Arguments()["audio"] == Convert.ToBase64String(sample), "day-bound voice retry");
Require(LocalState.Capture(user, open with { Pair = pair with { Id = "other" } }, null, voiceOnly).Draft == null,
        "other pairing cannot retain audio");
foreach (var bad in new[] { new VoiceClip(new byte[12], 1), new VoiceClip(sample, 0), new VoiceClip(sample, 46),
                           new VoiceClip(new byte[524289], 2), new VoiceClip(new byte[24], 1) })
{
    try { bad.Validate(); throw new Exception("invalid recording accepted"); }
    catch (ServiceException) { }
}
Require(LocalState.Capture(user, open, null, draft).Draft == draft, "own draft persisted");
Require(LocalState.Capture(user, open, null, draft with { Key = draft.Key with { Pair = "old" } }).Draft == null,
    "other pair draft dropped");
var unlocked = open with { Today = open.Today! with { State = "revealed", Mine = new Note("Mint", false), Theirs = new Note("Lemon", false) } };
var custom = page with { Author = user.User.Id, PairId = pair.Id };
var edit = SundayEdit.Capture(custom, "The mint has grown.");
var kept = LocalState.Capture(user, unlocked, null, draft, [edit]);
var storedEdit = JsonSerializer.Deserialize<LocalState>(JsonSerializer.Serialize(kept, Contract.Json), Contract.Json)!
    .Weekly!.Single();
Require(kept.OpenDay == null && storedEdit.Matches(custom) && storedEdit.Text == "The mint has grown.",
    "private weekly edit restores without a revealed snapshot");
Require(!storedEdit.Matches(page) && !storedEdit.Matches(custom with { Entries = [custom.Entries[0]] }),
    "weekly edit cannot cross authors or favourite sets");
Require(LocalState.Capture(user, open with { Pair = null, Today = null }, null, null, [edit])
    .Weekly!.Length == 0, "unpair drops weekly edits");
Require(LocalState.Capture(user, open with { Pair = pair with { Id = "new-pair" } }, null, null, [edit])
    .Weekly!.Length == 0, "new relationship cannot recover an edit");
var saved = LocalState.Capture(user, unlocked, null, draft);
Require(saved.OpenDay == null && saved.Draft == null, "no revealed content persisted");
Console.WriteLine("C# shared vectors and private draft checks passed.");

if (Environment.GetEnvironmentVariable("TW_BRIDGE") is not { } mailbox) return;
using var api = new Service();
async Task<Session> Register(string name)
{
    var email = name.ToLowerInvariant() + "@example.test";
    await api.RequestCode(email);
    var token = JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(mailbox, email))).RootElement.GetProperty("token").GetString()!;
    var account = await api.Verify(email, token);
    await api.State(account, "profile", new { name, zone = "UTC" });
    return account;
}

if (args.Contains("--exchange"))
{
    await DesktopExchange.Run(api, mailbox, await Register("Poppy"), await Register("Coral"));
    return;
}

var first = await Register("Willow");
var second = await Register("Ivy");
var stranger = await Register("Poplar");
var issued = await api.State(first, "invite", new { expected = "" });
var current = await api.State(first);
Require(current.Invite == null && current.InvitationId != null && current.InvitationId == issued.Invite!.Id,
    "resume only returns a non-redeemable revision");
var replacement = await api.State(first, "invite", new { expected = current.InvitationId });
Require(replacement.InvitationId != current.InvitationId, "rotated code");
var code = replacement.Invite!.Code;
var linked = await api.State(second, "join", new { code });
var key = linked.Key!;
var planned = await api.State(first, "visit", new { pair = key.Pair, visit = key.Day, expected = "" });
Require(planned.Pair!.Visit == planned.Pair.StartDay, "same shared date");
Require((await api.State(second)).Pair!.Visit == planned.Pair.Visit, "shared calendar");
var translated = await api.State(second, "language", new { language = "es" });
Require(translated.Me.Language == "es" && translated.Today!.Question.Contains("¿"), "personal question");
Require((await api.State(first)).Today!.Question == linked.Today!.Question, "partner language unchanged");
await api.State(second, "language", new { language = "en" });
var audio = recording.Bytes;
var request = new Draft(key, "The song on the bus", true, recording).Arguments();
var sealedDay = await api.State(first, "answer", request);
request.Remove("audio");
try { await api.Audio(first, key.Pair, sealedDay.Today!, true); throw new Exception("premature audio"); }
catch (ServiceException e) when (e.Code == "locked") { }
Require(sealedDay.Today!.State == "waiting", "waiting");
Require((await api.State(second)).Today!.Theirs == null, "no second-client leak");
request["text"] = "My window seat";
var result = await api.State(second, "answer", request);
Require(result.Today!.Unlocked, "mutual reveal");
Require((await api.Audio(second, key.Pair, result.Today!, false)).SequenceEqual(audio), "authenticated bytes");
async Task CheckInaccessible(Session who)
{
    try { await api.Audio(who, key.Pair, result.Today!, false); }
    catch (ServiceException e) when (e.Code == "pair_changed") { return; }
    throw new Exception("Stale playback must not succeed");
}
await CheckInaccessible(stranger);
var history = await api.History(first, key.Pair, "window");
Require(history.Memories.Single().Theirs?.Text == "My window seat", "history");
await api.State(first, "favourite", new { pair = key.Pair, day = key.Day, enabled = true });
var week = await api.Sunday(first, key.Pair, "this");
Require(week.Entries.Single().Text == "The song on the bus", "my own weekly note");
Require((await api.Sunday(second, key.Pair, "this")).Entries.Length == 0, "partner favourites stay private");
var exported = await api.Call(first, "export", new { confirm = first.User.Id });
Require(exported.GetProperty("entries")[0].GetProperty("text").GetString() == "The song on the bus", "own export");
Require(!exported.GetRawText().Contains("My window seat"), "no partner export");
async Task Denied(Session client)
{
    try { await api.History(client, key.Pair); }
    catch (ServiceException e) when (e.Code == "pair_changed") { return; }
    throw new Exception("A nonmember must not be able to browse the pair.");
}
await Denied(stranger);
await api.State(first, "unpair", new { pair = key.Pair, confirm = first.User.Id });
Require((await api.State(second)).Pair == null, "unpair");
await Denied(second);
await CheckInaccessible(second);
await api.SignOut(stranger);
await api.SignOut(first);
await api.SignOut(second);
Console.WriteLine("C# local registration, invitation, lock, reveal, search and unpair passed.");
