using System.Net;
using System.Security.Cryptography;
using System.Text.Json;
using GuildBankWatch.Launcher.Core;

namespace GuildBankWatch.Launcher.Tests;

/// <summary>A local stand-in for the Cloudflare Worker: serves files from memory on 127.0.0.1.</summary>
internal sealed class FakeServer : IDisposable
{
    private readonly HttpListener _listener = new();
    private readonly Dictionary<string, byte[]> _files = new();
    public Uri Base { get; }
    public ECDsa Key { get; } = ECDsa.Create(ECCurve.NamedCurves.nistP256);
    public byte[] PublicKey => Signing.PublicKeyOf(Key);
    public int Requests;

    public FakeServer()
    {
        var port = FreePort();
        Base = new Uri($"http://127.0.0.1:{port}/");
        _listener.Prefixes.Add(Base.AbsoluteUri);
        _listener.Start();
        _ = Task.Run(Loop);
    }

    public void Put(string path, byte[] body)
    {
        lock (_files) _files[path] = body;
    }

    public void Remove(string path)
    {
        lock (_files) _files.Remove(path);
    }

    /// <summary>Publishes an addon version made of the given files and returns its manifest.</summary>
    public AddonManifest PublishAddon(string version, long serial, Dictionary<string, byte[]> files, ECDsa? signer = null,
        Action<AddonManifest>? tamper = null)
    {
        var manifest = new AddonManifest
        {
            Product = ManifestRules.AddonProduct,
            Version = version,
            Serial = serial,
            Published = DateTimeOffset.UtcNow.ToUnixTimeSeconds(),
            Notes = new List<string> { "Note de la version " + version },
        };
        foreach (var (path, body) in files)
        {
            var sha = Hashing.Sha256(body);
            Put("objects/" + sha, body);
            manifest.Files.Add(new AddonFile { Path = path, Sha256 = sha, Size = body.Length });
        }
        tamper?.Invoke(manifest);
        var payload = JsonSerializer.SerializeToUtf8Bytes(manifest, CoreJson.Default.AddonManifest);
        Put(UpdateServer.AddonLatest, Envelope.Seal(payload, signer ?? Key));
        return manifest;
    }

    public LauncherManifest PublishLauncher(string version, long serial, byte[] exe)
    {
        var sha = Hashing.Sha256(exe);
        Put("objects/" + sha, exe);
        var manifest = new LauncherManifest
        {
            Product = ManifestRules.LauncherProduct,
            Version = version,
            Serial = serial,
            Published = DateTimeOffset.UtcNow.ToUnixTimeSeconds(),
            Sha256 = sha,
            Size = exe.Length,
        };
        var payload = JsonSerializer.SerializeToUtf8Bytes(manifest, CoreJson.Default.LauncherManifest);
        Put(UpdateServer.LauncherLatest, Envelope.Seal(payload, Key));
        return manifest;
    }

    private async Task Loop()
    {
        while (_listener.IsListening)
        {
            HttpListenerContext context;
            try { context = await _listener.GetContextAsync(); }
            catch (Exception) { return; }
            Interlocked.Increment(ref Requests);
            var path = context.Request.Url!.AbsolutePath.TrimStart('/');
            byte[]? body;
            lock (_files) _files.TryGetValue(path, out body);
            try
            {
                if (body is null)
                {
                    context.Response.StatusCode = 404;
                }
                else
                {
                    context.Response.StatusCode = 200;
                    context.Response.ContentLength64 = body.Length;
                    await context.Response.OutputStream.WriteAsync(body);
                }
                context.Response.Close();
            }
            catch (Exception)
            {
                // the client went away
            }
        }
    }

    private static int FreePort()
    {
        var l = new System.Net.Sockets.TcpListener(IPAddress.Loopback, 0);
        l.Start();
        var port = ((IPEndPoint)l.LocalEndpoint).Port;
        l.Stop();
        return port;
    }

    public void Dispose()
    {
        _listener.Stop();
        _listener.Close();
        Key.Dispose();
    }
}
