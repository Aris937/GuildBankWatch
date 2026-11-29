using System.Diagnostics;
using System.Text;
using System.Text.Json;
using GuildBankWatch.Launcher.Core;

namespace GuildBankWatch.Publisher;

/// <summary>
/// The publisher's tool. Shows what will go online and sends nothing without a "o" (oui).
///   publish-addon [dossier]     the addon folder (default: Bureau\GuildBankWatch\GuildBankWatch)
///   publish-launcher [exe]      the launcher exe (default: ..\out\GuildBankWatchLauncher.exe)
///   status                      what is online
///   gc                          removes the files no published version uses
///   keygen | pubkey | backup-key FICHIER | restore-key FICHIER
/// Options: --server URL (tests), --yes (no question).
/// </summary>
internal static class Program
{
    public const string ProductionServer = "https://guildbankwatch.ariis.workers.dev/";

    private static async Task<int> Main(string[] args)
    {
        Console.OutputEncoding = Encoding.UTF8;
        var list = args.ToList();
        var yes = list.Remove("--yes");
        var server = new Uri(ProductionServer);
        var s = list.IndexOf("--server");
        if (s >= 0 && s + 1 < list.Count) { server = new Uri(list[s + 1]); list.RemoveRange(s, 2); }
        var command = list.Count > 0 ? list[0] : "help";
        var argument = list.Count > 1 ? list[1] : null;

        try
        {
            switch (command)
            {
                case "keygen":
                    using (var key = KeyStore.Create())
                        Console.WriteLine("Clé créée. Clé publique :\n" + Convert.ToBase64String(Signing.PublicKeyOf(key)));
                    return 0;
                case "pubkey":
                    using (var key = KeyStore.Load())
                        Console.WriteLine(Convert.ToBase64String(Signing.PublicKeyOf(key)));
                    return 0;
                case "backup-key":
                    KeyStore.Backup(argument ?? throw new PublishException("indique le fichier de sauvegarde"));
                    Console.WriteLine("Sauvegarde écrite : " + argument + "\nGarde-la sur une clé USB, nulle part ailleurs.");
                    return 0;
                case "restore-key":
                    KeyStore.Restore(argument ?? throw new PublishException("indique le fichier de sauvegarde"));
                    Console.WriteLine("Clé remise en place.");
                    return 0;
                case "status":
                    return await Status(server);
                case "publish-addon":
                    return await PublishAddon(server, argument ?? DefaultAddonFolder(), yes);
                case "publish-launcher":
                    return await PublishLauncher(server, argument ?? DefaultLauncherExe(), yes);
                case "gc":
                    return await CleanUp(server, yes);
                default:
                    Console.WriteLine("Commandes : publish-addon, publish-launcher, status, gc, keygen, pubkey, backup-key, restore-key");
                    return command == "help" ? 0 : 2;
            }
        }
        catch (PublishException e)
        {
            Console.WriteLine("Arrêté : " + e.Message);
            return 1;
        }
        catch (LauncherException e)
        {
            Console.WriteLine("Arrêté : " + e.Message);
            return 1;
        }
        catch (HttpRequestException e)
        {
            Console.WriteLine("Arrêté : pas de connexion au serveur (" + e.Message + ")");
            return 1;
        }
    }

    private static string Desktop => Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
    private static string DefaultAddonFolder() => Path.Combine(Desktop, "GuildBankWatch", "GuildBankWatch");
    private static string NotesFile() => Path.Combine(Desktop, "GuildBankWatch", "NOUVEAUTES.txt");

    private static string DefaultLauncherExe() =>
        Path.Combine(AppContext.BaseDirectory, "..", "launcher", "GuildBankWatchLauncher.exe");

    // ------------------------------------------------------------------ addon

    private static async Task<int> PublishAddon(Uri server, string folder, bool yes)
    {
        folder = Path.GetFullPath(folder);
        var toc = Path.Combine(folder, ManifestRules.TocName);
        if (!File.Exists(toc)) throw new PublishException("pas de " + ManifestRules.TocName + " dans " + folder);
        var version = File.ReadLines(toc).Select(l => l.Trim())
            .Where(l => l.StartsWith("## Version:", StringComparison.OrdinalIgnoreCase))
            .Select(l => l["## Version:".Length..].Trim()).FirstOrDefault();
        if (!ManifestRules.IsVersion(version)) throw new PublishException("version illisible dans le .toc");

        var notes = File.Exists(NotesFile())
            ? File.ReadAllLines(NotesFile()).Select(l => l.Trim()).Where(l => l.Length > 0).ToList()
            : new List<string>();
        if (notes.Count > ManifestRules.MaxNotes) throw new PublishException($"{notes.Count} lignes de nouveautés : {ManifestRules.MaxNotes} au plus");
        if (notes.Any(n => n.Length > ManifestRules.MaxNoteLength)) throw new PublishException($"une ligne de nouveautés dépasse {ManifestRules.MaxNoteLength} caractères");

        var files = new List<(AddonFile Entry, string Full)>();
        foreach (var full in Directory.GetFiles(folder, "*", SearchOption.AllDirectories).OrderBy(f => f, StringComparer.Ordinal))
        {
            var relative = SafePath.Normalize(Path.GetRelativePath(folder, full));
            var info = new FileInfo(full);
            files.Add((new AddonFile { Path = relative, Sha256 = Hashing.Sha256File(full), Size = info.Length }, full));
        }

        using var key = KeyStore.Load();
        using var client = new WorkerClient(server, key);
        var current = await ReadOnline(client, UpdateServer.AddonLatest, key, ManifestRules.ParseAddon);

        var manifest = new AddonManifest
        {
            Product = ManifestRules.AddonProduct,
            Version = version!,
            Serial = (current?.Serial ?? 0) + 1,
            Published = DateTimeOffset.UtcNow.ToUnixTimeSeconds(),
            Notes = notes,
            Files = files.Select(f => f.Entry).ToList(),
        };
        var payload = JsonSerializer.SerializeToUtf8Bytes(manifest, CoreJson.Default.AddonManifest);
        ManifestRules.ParseAddon(payload);       // the same checks the launchers will make

        Console.WriteLine($"Serveur : {client.Base}");
        Console.WriteLine($"Addon : version {version}  (en ligne : {current?.Version ?? "rien"})");
        Console.WriteLine($"Fichiers : {files.Count}, {files.Sum(f => f.Entry.Size) / 1024.0:0.#} Ko");
        Console.WriteLine(notes.Count == 0 ? "Nouveautés : aucune (" + NotesFile() + ")" : "Nouveautés :");
        foreach (var n in notes) Console.WriteLine("   " + n);
        if (current is not null && ManifestRules.CompareVersions(version!, current.Version) <= 0)
            Console.WriteLine("Attention : cette version n'est pas plus récente que celle en ligne, les joueurs ne verront pas de mise à jour.");
        if (!Confirm(yes)) return 1;

        var ct = CancellationToken.None;
        var sent = 0;
        foreach (var (entry, full) in files)
        {
            if (await client.HasObjectAsync(entry.Sha256, ct)) continue;
            await client.PutObjectAsync(entry.Sha256, full, ct);
            sent++;
        }
        var previous = await client.TryGetAsync(UpdateServer.AddonLatest, ct);
        if (previous is not null) await client.PutMetaAsync("addon/previous.json", previous, ct);
        await client.PutMetaAsync(UpdateServer.AddonLatest, Envelope.Seal(payload, key), ct);
        Console.WriteLine($"Publié : Guild Bank Watch {version} ({sent} fichier(s) envoyé(s), les autres étaient déjà en ligne).");
        Console.WriteLine("Les lanceurs ouverts le verront dans les 10 minutes, les autres à leur ouverture.");
        return 0;
    }

    // ------------------------------------------------------------------ launcher

    private static async Task<int> PublishLauncher(Uri server, string exe, bool yes)
    {
        exe = Path.GetFullPath(exe);
        if (!File.Exists(exe)) throw new PublishException("exe introuvable : " + exe);
        var version = (FileVersionInfo.GetVersionInfo(exe).ProductVersion ?? "").Split('+')[0];
        if (!ManifestRules.IsVersion(version)) throw new PublishException("version illisible dans l'exe");
        var sha = Hashing.Sha256File(exe);
        var size = new FileInfo(exe).Length;

        using var key = KeyStore.Load();
        using var client = new WorkerClient(server, key);
        var current = await ReadOnline(client, UpdateServer.LauncherLatest, key, ManifestRules.ParseLauncher);
        var manifest = new LauncherManifest
        {
            Product = ManifestRules.LauncherProduct,
            Version = version,
            Serial = (current?.Serial ?? 0) + 1,
            Published = DateTimeOffset.UtcNow.ToUnixTimeSeconds(),
            Sha256 = sha,
            Size = size,
        };
        var payload = JsonSerializer.SerializeToUtf8Bytes(manifest, CoreJson.Default.LauncherManifest);
        ManifestRules.ParseLauncher(payload);

        Console.WriteLine($"Serveur : {client.Base}");
        Console.WriteLine($"Lanceur : version {version}  (en ligne : {current?.Version ?? "rien"}), {size / 1048576.0:0.0} Mo");
        if (current is not null && ManifestRules.CompareVersions(version, current.Version) <= 0)
            Console.WriteLine("Attention : pas plus récent que celui en ligne, les lanceurs ne se mettront pas à jour.");
        if (!Confirm(yes)) return 1;

        var ct = CancellationToken.None;
        if (!await client.HasObjectAsync(sha, ct)) await client.PutObjectAsync(sha, exe, ct);
        var previous = await client.TryGetAsync(UpdateServer.LauncherLatest, ct);
        if (previous is not null) await client.PutMetaAsync("launcher/previous.json", previous, ct);
        await client.PutMetaAsync(UpdateServer.LauncherLatest, Envelope.Seal(payload, key), ct);
        Console.WriteLine($"Publié : lanceur {version}. Lien pour un nouveau joueur : {client.Base}download");
        return 0;
    }

    // ------------------------------------------------------------------ status and clean-up

    private static async Task<int> Status(Uri server)
    {
        using var key = KeyStore.Load();
        using var client = new WorkerClient(server, key);
        var addon = await ReadOnline(client, UpdateServer.AddonLatest, key, ManifestRules.ParseAddon);
        var launcher = await ReadOnline(client, UpdateServer.LauncherLatest, key, ManifestRules.ParseLauncher);
        Console.WriteLine("Serveur : " + client.Base);
        Console.WriteLine(addon is null ? "Addon : rien en ligne" : $"Addon : {addon.Version} ({addon.Files.Count} fichiers, publié le {When(addon.Published)})");
        Console.WriteLine(launcher is null ? "Lanceur : rien en ligne" : $"Lanceur : {launcher.Version} (publié le {When(launcher.Published)})");
        return 0;
    }

    private static async Task<int> CleanUp(Uri server, bool yes)
    {
        using var key = KeyStore.Load();
        using var client = new WorkerClient(server, key);
        var keep = new HashSet<string>();
        foreach (var name in new[] { UpdateServer.AddonLatest, "addon/previous.json" })
        {
            var m = await ReadOnline(client, name, key, ManifestRules.ParseAddon);
            if (m is not null) foreach (var f in m.Files) keep.Add(f.Sha256);
        }
        foreach (var name in new[] { UpdateServer.LauncherLatest, "launcher/previous.json" })
        {
            var m = await ReadOnline(client, name, key, ManifestRules.ParseLauncher);
            if (m is not null) keep.Add(m.Sha256);
        }
        var stale = (await client.ListObjectsAsync(CancellationToken.None))
            .Select(k => k["objects/".Length..]).Where(sha => Hashing.IsSha256Hex(sha) && !keep.Contains(sha)).ToList();
        Console.WriteLine($"{stale.Count} fichier(s) qu'aucune version publiée n'utilise.");
        if (stale.Count == 0 || !Confirm(yes)) return 0;
        foreach (var sha in stale) await client.DeleteObjectAsync(sha, CancellationToken.None);
        Console.WriteLine("Ménage fait.");
        return 0;
    }

    private static async Task<T?> ReadOnline<T>(WorkerClient client, string name, System.Security.Cryptography.ECDsa key,
        Func<byte[], T> parse) where T : class
    {
        var envelope = await client.TryGetAsync(name, CancellationToken.None);
        if (envelope is null) return null;
        return parse(Envelope.Open(envelope, Signing.PublicKeyOf(key)));
    }

    private static string When(long unix) => DateTimeOffset.FromUnixTimeSeconds(unix).LocalDateTime.ToString("dd/MM/yyyy HH:mm");

    private static bool Confirm(bool yes)
    {
        if (yes) return true;
        Console.Write("Envoyer ? (o/n) ");
        var answer = Console.ReadLine()?.Trim().ToLowerInvariant();
        if (answer is "o" or "oui" or "y" or "yes") return true;
        Console.WriteLine("Rien n'a été envoyé.");
        return false;
    }
}
