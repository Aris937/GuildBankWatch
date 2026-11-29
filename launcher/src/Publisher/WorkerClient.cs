using System.Net;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text;
using GuildBankWatch.Launcher.Core;

namespace GuildBankWatch.Publisher;

/// <summary>
/// Talks to the update Worker. Reads are public; every write is signed with the publishing key, covers
/// the method, path, time and the SHA-256 of the body, and expires after 5 minutes.
/// </summary>
internal sealed class WorkerClient : IDisposable
{
    private const string UnsignedPayload = "UNSIGNED-PAYLOAD";
    private static readonly byte[] UploadDomain = Encoding.UTF8.GetBytes("GuildBankWatch/upload/v1\n");

    private readonly HttpClient _http;
    private readonly ECDsa? _key;
    public Uri Base { get; }

    public WorkerClient(Uri server, ECDsa? key)
    {
        var loopbackHttp = server.Scheme == Uri.UriSchemeHttp && server.IsLoopback;
        if (server.Scheme != Uri.UriSchemeHttps && !loopbackHttp) throw new PublishException("le serveur doit être en HTTPS");
        Base = server.AbsoluteUri.EndsWith('/') ? server : new Uri(server.AbsoluteUri + "/");
        _key = key;
        _http = new HttpClient(new SocketsHttpHandler { AllowAutoRedirect = false, ConnectTimeout = TimeSpan.FromSeconds(20) })
        {
            Timeout = TimeSpan.FromMinutes(15),
        };
        _http.DefaultRequestHeaders.UserAgent.ParseAdd("GuildBankWatchPublisher/1.0");
    }

    public async Task<byte[]?> TryGetAsync(string relative, CancellationToken ct)
    {
        using var request = new HttpRequestMessage(HttpMethod.Get, new Uri(Base, relative));
        request.Headers.CacheControl = new CacheControlHeaderValue { NoCache = true };
        using var response = await _http.SendAsync(request, ct);
        if (response.StatusCode == HttpStatusCode.NotFound) return null;
        await EnsureOk(response, relative);
        return await response.Content.ReadAsByteArrayAsync(ct);
    }

    public async Task<bool> HasObjectAsync(string sha, CancellationToken ct)
    {
        using var request = new HttpRequestMessage(HttpMethod.Head, new Uri(Base, "objects/" + sha));
        using var response = await _http.SendAsync(request, ct);
        if (response.StatusCode == HttpStatusCode.NotFound) return false;
        await EnsureOk(response, "HEAD objects/" + sha[..12]);
        return true;
    }

    public async Task PutObjectAsync(string sha, string file, CancellationToken ct)
    {
        await using var stream = File.OpenRead(file);
        using var request = Signed(HttpMethod.Put, "objects/" + sha, null, sha);
        request.Content = new StreamContent(stream);
        request.Content.Headers.ContentType = new MediaTypeHeaderValue("application/octet-stream");
        request.Content.Headers.ContentLength = stream.Length;
        using var response = await _http.SendAsync(request, ct);
        await EnsureOk(response, "objects/" + sha[..12]);
    }

    public async Task PutMetaAsync(string key, byte[] body, CancellationToken ct)
    {
        using var request = Signed(HttpMethod.Put, "meta/" + key, body, Hashing.Sha256(body));
        request.Content = new ByteArrayContent(body);
        request.Content.Headers.ContentType = new MediaTypeHeaderValue("application/json");
        using var response = await _http.SendAsync(request, ct);
        await EnsureOk(response, "meta/" + key);
    }

    public async Task DeleteObjectAsync(string sha, CancellationToken ct)
    {
        using var request = Signed(HttpMethod.Delete, "objects/" + sha, null, UnsignedPayload);
        using var response = await _http.SendAsync(request, ct);
        await EnsureOk(response, "DELETE objects/" + sha[..12]);
    }

    /// <summary>Every object key stored on the server (for the clean-up).</summary>
    public async Task<List<string>> ListObjectsAsync(CancellationToken ct)
    {
        var keys = new List<string>();
        string? cursor = null;
        do
        {
            var query = "?prefix=objects/" + (cursor is null ? "" : "&cursor=" + Uri.EscapeDataString(cursor));
            using var request = Signed(HttpMethod.Get, "admin/list", null, UnsignedPayload, query);
            using var response = await _http.SendAsync(request, ct);
            await EnsureOk(response, "admin/list");
            using var doc = System.Text.Json.JsonDocument.Parse(await response.Content.ReadAsStringAsync(ct));
            foreach (var o in doc.RootElement.GetProperty("objects").EnumerateArray())
                keys.Add(o.GetProperty("key").GetString()!);
            var c = doc.RootElement.GetProperty("cursor");
            cursor = c.ValueKind == System.Text.Json.JsonValueKind.String ? c.GetString() : null;
        } while (cursor is not null);
        return keys;
    }

    private HttpRequestMessage Signed(HttpMethod method, string relative, byte[]? body, string bodyHash, string query = "")
    {
        if (_key is null) throw new PublishException("clé de publication absente");
        var uri = new Uri(Base, relative + query);
        var timestamp = DateTimeOffset.UtcNow.ToUnixTimeSeconds().ToString();
        var message = $"{method.Method}\n{uri.AbsolutePath}\n{uri.Query}\n{timestamp}\n{bodyHash}";
        var signature = Signing.Sign(_key, Envelope.Concat(UploadDomain, Encoding.UTF8.GetBytes(message)));
        var request = new HttpRequestMessage(method, uri);
        request.Headers.Add("x-gbw-timestamp", timestamp);
        request.Headers.Add("x-gbw-body", bodyHash);
        request.Headers.Add("x-gbw-signature", Convert.ToBase64String(signature));
        return request;
    }

    private static async Task EnsureOk(HttpResponseMessage response, string what)
    {
        if (response.IsSuccessStatusCode) return;
        var text = "";
        try { text = await response.Content.ReadAsStringAsync(); } catch (Exception) { /* no body */ }
        if (text.Length > 200) text = text[..200];
        throw new PublishException($"{what} : HTTP {(int)response.StatusCode} {text}".Trim());
    }

    public void Dispose() => _http.Dispose();
}
