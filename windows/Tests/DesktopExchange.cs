using Twogether.Letters;

// Only synthetic invitations and synchronization markers cross the bridge.
// Each client reads all relationship state from its own authenticated service.
internal static class DesktopExchange
{
    static void Check(bool condition, string step)
    {
        if (!condition) throw new Exception("Desktop exchange failed at " + step);
    }

    static async Task Denied(Func<Task> request, string code)
    {
        try { await request(); }
        catch (ServiceException error) when (error.Code == code) { return; }
        throw new Exception("Expected an access denial.");
    }

    internal static async Task Run(Service api, string bridge, Session me, Session guest)
    {
        string? previous = null;
        for (var turn = 1; turn <= 2; turn++)
        {
            string PathFor(string label) => Path.Combine(bridge, $"{turn}-{label}");
            async Task Signal(string name, string body = "ok")
            {
                var target = PathFor(name);
                await File.WriteAllTextAsync(target + ".new", body);
                File.Move(target + ".new", target);
            }
            async Task<string> Wait(string name)
            {
                using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(15));
                while (!File.Exists(PathFor(name))) await Task.Delay(30, timeout.Token);
                return await File.ReadAllTextAsync(PathFor(name), timeout.Token);
            }

            var first = turn == 1;
            Snapshot state;
            if (first)
            {
                var issued = await api.State(me, "invite", new { expected = "" });
                await Signal("offer", issued.Invite!.Code);
                await Wait("linked");
                state = await api.State(me);
            }
            else
            {
                var code = await Wait("offer");
                state = await api.State(me, "join", new { code });
                await Signal("linked");
                await Wait("locked");
            }

            var key = state.Key!;
            Check(key.Pair != previous && state.Pair!.Zone == (first ? "UTC" : "Australia/Brisbane"), "new calendar");
            previous = key.Pair;
            Check((await api.History(me, key.Pair)).Memories.Length == 0, "clean relationship");
            await Denied(() => api.History(guest, key.Pair), "pair_changed");
            var audioRequest = new { pair = key.Pair, day = key.Day, speaker = "theirs" };
            if (!first)
            {
                var locked = (await api.State(me)).Today!;
                Check(locked.State == "open" && locked.Theirs == null, "blind note");
                await Denied(() => api.Call(me, "audio", audioRequest), "locked");
            }

            // A transport fixture with a container header, not a playable recording.
            var bytes = new byte[24];
            "ftypM4A "u8.CopyTo(bytes.AsSpan(4));
            bytes[22] = 1;
            bytes[23] = (byte)turn;
            var own = $"A blue postcard {turn}";
            var other = $"A yellow canoe {turn}";
            var payload = new Draft(key, own, true, new VoiceClip(bytes, 1)).Arguments();
            var sent = await api.State(me, "answer", payload);
            if (first)
            {
                Check(sent.Today!.State == "waiting" && sent.Today.Theirs == null, "first submission");
                await Signal("locked");
                await Wait("revealed");
            }
            else
            {
                Check(sent.Today!.Unlocked, "second submission");
                await Signal("revealed");
            }

            var day = (await api.State(me)).Today!;
            Check(day.Unlocked && day.Mine?.Text == own && day.Theirs?.Text == other, "both replies");
            var partnerBytes = bytes.ToArray();
            partnerBytes[22] = 2;
            Check((await api.Audio(me, key.Pair, day, false)).SequenceEqual(partnerBytes), "partner audio");
            await Denied(() => api.Call(guest, "audio", audioRequest), "pair_changed");
            Check((await api.History(me, key.Pair, "canoe")).Memories.Single().Id == key.Day, "search");
            await api.State(me, "favourite", new { pair = key.Pair, day = key.Day, enabled = true });
            Check((await api.Sunday(me, key.Pair, "this")).Entries.Single().Text == own, "private weekly note");
            await Wait("checked");
            await api.State(me, "unpair", new { pair = key.Pair, confirm = me.User.Id });
            await Denied(() => api.History(me, key.Pair), "pair_changed");
            await Signal("ended");
            await Wait("revoked");
            Console.WriteLine($"Desktop exchange {turn} passed. First sender: {(first ? "C#" : "Python")}");
        }
        await api.SignOut(guest);
        await api.SignOut(me);
    }
}
