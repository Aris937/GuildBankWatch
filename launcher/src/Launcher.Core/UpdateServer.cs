using System.Net;
using System.Net.Http.Headers;
using System.Security.Cryptography;

namespace GuildBankWatch.Launcher.Core;

/// <summary>
/// Read-only client for the update server. HTTPS only, no redirects followed; plain HTTP to this PC
/// (127.0.0.1) is allowed for the tests only.
/// </summary>
public sealed class UpdateServer : IDisposable
{
    public const string AddonLatest = "addon/latest.json";
    public const string LauncherLatest = "launcher/latest.json";

    private readonly HttpClient _http;
    public Uri Base { get; }

    public UpdateServer(Uri baseUri, string userAgent, bool allowLoopbackHttp = false)
    {
        var loopbackHttp = baseUri.Scheme == Uri.UriSchemeHttp && baseUri.IsLoopback;
        if (baseUri.Scheme != Uri.UriSchemeHttps && !(allowLoopbackHttp && loopbackHttp))
            throw new ArgumentException("the update server must use HTTPS", nameof(baseUri));
        Base = baseUri.AbsoluteUri.EndsWith('/') ? baseUri : new Uri(baseUri.AbsoluteUri + "/");
        _http = new HttpClient(new SocketsHttpHandler
        {
            AllowAutoRedirect = false,
            AutomaticDecompression = DecompressionMethods.None,
            ConnectTimeout = TimeSpan.FromSeconds(15),
            PooledConnectionIdleTimeout = TimeSpan.FromSeconds(60),
        }, disposeHandler: true)
        {
            Timeout = Timeout.InfiniteTimeSpan,
        };
        _http.DefaultRequestHeaders.UserAgent.ParseAdd(userAgent);
    }

    public async Task<AddonManifest> GetAddonAsync(byte[] publicKey, CancellationToken ct)
    {
        var payload = Envelope.Open(await GetSmallAsync(AddonLatest, ct).ConfigureAwait(false), publicKey);
        return ManifestRules.ParseAddon(payload);
    }

    public async Task<LauncherManifest> GetLauncherAsync(byte[] publicKey, CancellationToken ct)
    {
        var payload = Envelope.Open(await GetSmallAsync(LauncherLatest, ct).ConfigureAwait(false), publicKey);
        return ManifestRules.ParseLauncher(payload);
    }

    /// <summary>
    /// Downloads objects/&lt;sha&gt; into <paramref name="target"/> and proves its size and SHA-256.
    /// A file that does not match is deleted and <see cref="ErrorKind.BadFile"/> is thrown.
    /// </summary>
    public async Task DownloadAsync(string sha256, long size, string target, Action<long>? onBytes, CancellationToken ct)
    {
        try
        {
            using var request = new HttpRequestMessage(HttpMethod.Get, new Uri(Base, "objects/" + sha256));
            using var response = await _http.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, ct).ConfigureAwait(false);
            if (response.StatusCode == HttpStatusCode.NotFound)
                throw new LauncherException(ErrorKind.BadFile, "object missing " + sha256);
            if (!response.IsSuccessStatusCode)
                throw new LauncherException(ErrorKind.ServerDown, "object HTTP " + (int)response.StatusCode);

            Directory.CreateDirectory(Path.GetDirectoryName(target)!);
            using var hash = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
            long total = 0;
            await using (var input = await response.Content.ReadAsStreamAsync(ct).ConfigureAwait(false))
            await using (var output = new FileStream(target, FileMode.Create, FileAccess.Write, FileShare.None, 1 << 16, FileOptions.Asynchronous))
            {
                var buffer = new byte[1 << 16];
                int read;
                while ((read = await input.ReadAsync(buffer, ct).ConfigureAwait(false)) > 0)
                {
                    total += read;
                    if (total > size) break;
                    hash.AppendData(buffer, 0, read);
                    await output.WriteAsync(buffer.AsMemory(0, read), ct).ConfigureAwait(false);
                    onBytes?.Invoke(read);
                }
            }
            if (total != size || Hashing.ToHex(hash.GetHashAndReset()) != sha256)
            {
                TryDelete(target);
                throw new LauncherException(ErrorKind.BadFile, "downloaded file does not match " + sha256);
            }
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            TryDelete(target);
            throw;
        }
        catch (LauncherException)
        {
            TryDelete(target);
            throw;
        }
        catch (Exception e)
        {
            TryDelete(target);
            throw ErrorMap.From(e);
        }
    }

    private async Task<byte[]> GetSmallAsync(string relative, CancellationToken ct)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(ct);
        timeout.CancelAfter(TimeSpan.FromSeconds(20));
        try
        {
            using var request = new HttpRequestMessage(HttpMethod.Get, new Uri(Base, relative));
            request.Headers.CacheControl = new CacheControlHeaderValue { NoCache = true };
            using var response = await _http.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, timeout.Token).ConfigureAwait(false);
            if (response.StatusCode == HttpStatusCode.NotFound)
                throw new LauncherException(ErrorKind.NoRelease, relative + " not found");
            if (!response.IsSuccessStatusCode)
                throw new LauncherException(ErrorKind.ServerDown, relative + ": HTTP " + (int)response.StatusCode);
            if (response.Content.Headers.ContentLength > Envelope.MaxBytes)
                throw new LauncherException(ErrorKind.BadManifest, "manifest too large");

            await using var stream = await response.Content.ReadAsStreamAsync(timeout.Token).ConfigureAwait(false);
            using var buffer = new MemoryStream();
            var chunk = new byte[16 * 1024];
            int read;
            while ((read = await stream.ReadAsync(chunk, timeout.Token).ConfigureAwait(false)) > 0)
            {
                buffer.Write(chunk, 0, read);
                if (buffer.Length > Envelope.MaxBytes) throw new LauncherException(ErrorKind.BadManifest, "manifest too large");
            }
            return buffer.ToArray();
        }
        catch (OperationCanceledException e) when (!ct.IsCancellationRequested)
        {
            throw new LauncherException(ErrorKind.Offline, "the server did not answer in time", e);
        }
        catch (HttpRequestException e)
        {
            throw new LauncherException(ErrorKind.Offline, e.Message, e);
        }
    }

    private static void TryDelete(string path)
    {
        try { File.Delete(path); } catch { /* the folder is cleaned on the next attempt */ }
    }

    public void Dispose() => _http.Dispose();
}
