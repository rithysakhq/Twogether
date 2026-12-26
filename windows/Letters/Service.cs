using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;

namespace Twogether.Letters;

public sealed class Service : IDisposable
{
    private readonly HttpClient client = new(new HttpClientHandler
    {
        AllowAutoRedirect = false, UseCookies = false, UseProxy = false,
    })
    {
        BaseAddress = new Uri("http://127.0.0.1:47832/"),
        Timeout = TimeSpan.FromSeconds(8)
    };

    private async Task<JsonElement> Post(string endpoint, object body, Session? session = null)
    {
        using var request = new HttpRequestMessage(HttpMethod.Post, endpoint)
        {
            Content = JsonContent.Create(body, options: Contract.Json)
        };
        request.Headers.CacheControl = new CacheControlHeaderValue { NoStore = true };
        if (session != null)
            request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", session.AccessToken);
        try
        {
            using var response = await client.SendAsync(request).ConfigureAwait(false);
            if (response.StatusCode == HttpStatusCode.Unauthorized) throw new ServiceException("signed_out");
            var value = await response.Content.ReadFromJsonAsync<JsonElement>().ConfigureAwait(false);
            if (value.TryGetProperty("error", out var error))
                throw new ServiceException(error.GetString() ?? "invalid");
            if (!response.IsSuccessStatusCode) throw new ServiceException("invalid");
            return value;
        }
        catch (Exception e) when (e is HttpRequestException or TaskCanceledException)
        {
            throw new ServiceException("offline");
        }
        catch (JsonException) { throw new ServiceException("invalid"); }
    }

    public async Task RequestCode(string email) => await Post("auth/v1/otp", new { email });

    public async Task<Session> Verify(string email, string token)
    {
        var value = await Post("auth/v1/verify", new { email, token, type = "email" });
        return value.Deserialize<Session>(Contract.Json) ?? throw new ServiceException("invalid");
    }

    public async Task SignOut(Session session)
    {
        try { await Post("auth/v1/logout", new { }, session); }
        catch (ServiceException) { /* Local credentials have already been removed. */ }
    }

    public Task<JsonElement> Call(Session session, string op, object? arg = null) =>
        Post("rest/v1/rpc/together_v1", new { op, arg = arg ?? new { } }, session);

    public async Task<Snapshot> State(Session session, string op = "state", object? arg = null)
    {
        var value = await Call(session, op, arg);
        var snapshot = value.Deserialize<Snapshot>(Contract.Json) ?? throw new ServiceException("invalid");
        return snapshot.Validate(session);
    }

    public async Task<Page> History(Session session, string pair, string query = "", bool favourites = false, string? before = null)
    {
        var value = await Call(session, "history", new { pair, query, favourites, before });
        var page = value.Deserialize<Page>(Contract.Json) ?? throw new ServiceException("invalid");
        if (page.PairId != pair || page.Memories.Any(d => !d.Unlocked)) throw new ServiceException("invalid");
        return page;
    }

    public async Task<byte[]> Audio(Session session, string pair, Day day, bool mine)
    {
        if (!day.Unlocked || (mine ? day.Mine : day.Theirs)?.Voice != true) throw new ServiceException("locked");
        var value = await Call(session, "audio", new { pair, day = day.Id, speaker = mine ? "mine" : "theirs" });
        if (!value.TryGetProperty("audio", out var field) || field.ValueKind != JsonValueKind.String ||
            !field.TryGetBytesFromBase64(out var bytes) || bytes.Length is < 16 or > 524288 ||
            !bytes.AsSpan(4, 4).SequenceEqual("ftyp"u8))
            throw new ServiceException("audio");
        return bytes;
    }

    public async Task<SundayLetter> Sunday(Session session, string pair, string sunday)
    {
        var value = await Call(session, "history", new { pair, sunday });
        var letter = value.Deserialize<SundayLetter>(Contract.Json) ?? throw new ServiceException("invalid");
        return letter.Validate(session.User.Id, pair);
    }

    public void Dispose() => client.Dispose();
}
