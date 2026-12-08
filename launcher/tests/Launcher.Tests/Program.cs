using System.IO.Compression;
using System.Security.Cryptography;
using System.Text;
using GuildBankWatch.Launcher.Core;

namespace GuildBankWatch.Launcher.Tests;

/// <summary>
/// The launcher's scenarios, run against a local fake server and a fake game folder in %TEMP%.
/// Nothing here reads or writes the real World of Warcraft folder.
/// </summary>
internal static class Program
{
    private static int _passed, _failed;

    private static async Task<int> Main(string[] args)
    {
        if (args.Length == 4 && args[0] == "e2e") return await EndToEnd(new Uri(args[1]), Convert.FromBase64String(args[2]), args[3]);
        var root = Path.Combine(Path.GetTempPath(), "gbw-launcher-tests-" + Guid.NewGuid().ToString("N")[..8]);
        Directory.CreateDirectory(root);
        try
        {
            using var server = new FakeServer();
            using var client = new UpdateServer(server.Base, "GuildBankWatchTests/1", allowLoopbackHttp: true);
            var forever = MakeGame(Path.Combine(root, "D"), @"Games\World of Warcraft\_forever_");
            var discarded = new List<string>();
            var installer = new AddonInstaller { Discard = p => { discarded.Add(p); Directory.Delete(p, true); } };
            var other = Path.Combine(AddonInstaller.AddOnsDir(forever), "AutreAddon");

            await Run("1. première installation", async () =>
            {
                var m = server.PublishAddon("2.2.1", 1, Addon("2.2.1", "core v1", withExtra: true));
                var got = await client.GetAddonAsync(server.PublicKey, default);
                Check(got.Version == "2.2.1" && got.Files.Count == 3, "manifeste lu");
                await installer.InstallAsync(forever, got, client, null, default);
                CheckFolderMatches(forever, m);
                Check(AddonInstaller.InstalledVersion(forever) == "2.2.1", "version lue dans le .toc");
                CheckUntouched(other);
                CheckNoLeftovers(forever);
            });

            await Run("2. mise à jour (un fichier retiré, un changé)", async () =>
            {
                var m = server.PublishAddon("2.2.2", 2, Addon("2.2.2", "core v2", withExtra: false));
                var got = await client.GetAddonAsync(server.PublicKey, default);
                await installer.InstallAsync(forever, got, client, null, default);
                CheckFolderMatches(forever, m);
                Check(!File.Exists(Path.Combine(AddonInstaller.AddonDir(forever), "Libs", "extra.lua")), "l'ancien fichier est parti");
                Check(AddonInstaller.InstalledVersion(forever) == "2.2.2", "version 2.2.2");
                Check(discarded.Count == 0, "l'ancienne version n'encombre pas la corbeille");
                CheckUntouched(other);
                CheckNoLeftovers(forever);
            });

            await Run("3. fichier abîmé sur le serveur : rien ne change", async () =>
            {
                var m = server.PublishAddon("2.2.3", 3, Addon("2.2.3", "core v3", withExtra: false));
                var core = m.Files.First(f => f.Path == "Core.lua");
                server.Put("objects/" + core.Sha256, Encoding.UTF8.GetBytes("pas le bon contenu"));
                var got = await client.GetAddonAsync(server.PublicKey, default);
                var e = await Throws(() => installer.InstallAsync(forever, got, client, null, default));
                Check(e?.Kind == ErrorKind.BadFile, "refusé comme fichier abîmé (" + e?.Kind + ")");
                Check(AddonInstaller.InstalledVersion(forever) == "2.2.2", "la 2.2.2 est restée entière");
                CheckUntouched(other);
                CheckNoLeftovers(forever);
            });

            await Run("4. liste signée par une autre clé : refusée", async () =>
            {
                using var stranger = ECDsa.Create(ECCurve.NamedCurves.nistP256);
                server.PublishAddon("9.9.9", 9, Addon("9.9.9", "pirate", withExtra: false), signer: stranger);
                var e = await Throws(() => client.GetAddonAsync(server.PublicKey, default));
                Check(e?.Kind == ErrorKind.BadSignature, "signature refusée (" + e?.Kind + ")");
            });

            await Run("5. ancienne version rejouée : refusée", () =>
            {
                var e = ThrowsSync(() => ManifestRules.RefuseRollback(2, 3));
                Check(e?.Kind == ErrorKind.Rollback, "retour en arrière refusé");
                Check(ThrowsSync(() => ManifestRules.RefuseRollback(3, 3)) is null, "même version acceptée");
                return Task.CompletedTask;
            });

            await Run("6. chemins dangereux dans la liste : refusés", async () =>
            {
                foreach (var bad in new[] { "../evil.lua", @"C:\evil.lua", "con.lua", "a/../../b.lua", "/root.lua", "x:y.lua" })
                {
                    server.PublishAddon("2.2.4", 4, Addon("2.2.4", "x", withExtra: false),
                        tamper: m => m.Files.Add(new AddonFile { Path = bad, Sha256 = m.Files[0].Sha256, Size = m.Files[0].Size }));
                    var e = await Throws(() => client.GetAddonAsync(server.PublicKey, default));
                    Check(e?.Kind == ErrorKind.UnsafePath, "refusé : " + bad + " (" + e?.Kind + ")");
                }
                Check(!File.Exists(Path.Combine(root, "D", "evil.lua")) && !File.Exists(Path.Combine(root, "evil.lua")), "aucun fichier hors du dossier");
            });

            await Run("7. liste sans GuildBankWatch.toc : refusée", async () =>
            {
                var files = Addon("2.2.5", "x", withExtra: false);
                files.Remove("GuildBankWatch.toc");
                server.PublishAddon("2.2.5", 5, files);
                var e = await Throws(() => client.GetAddonAsync(server.PublicKey, default));
                Check(e?.Kind == ErrorKind.BadManifest, "refusée (" + e?.Kind + ")");
            });

            await Run("8. désinstaller : seulement GuildBankWatch", () =>
            {
                var wtf = Path.Combine(forever, "WTF");
                var before = Snapshot(wtf);
                installer.Uninstall(forever);
                Check(!Directory.Exists(AddonInstaller.AddonDir(forever)), "dossier de l'addon parti");
                Check(discarded.Count == 1 && discarded[0].EndsWith(@"AddOns\GuildBankWatch", StringComparison.OrdinalIgnoreCase), "envoyé à la corbeille, lui seul");
                CheckUntouched(other);
                Check(Snapshot(wtf) == before, "le dossier WTF (l'historique) est intact");

                // un dossier GuildBankWatch qui ne contient pas l'addon n'est pas supprimé
                var fake = AddonInstaller.AddonDir(forever);
                Directory.CreateDirectory(fake);
                File.WriteAllText(Path.Combine(fake, "autre.txt"), "pas l'addon");
                var e = ThrowsSync(() => installer.Uninstall(forever));
                Check(e?.Kind == ErrorKind.NotOurFolder && File.Exists(Path.Combine(fake, "autre.txt")), "dossier étranger laissé en place");
                Directory.Delete(fake, true);
                return Task.CompletedTask;
            });

            await Run("9. trouver le jeu", () =>
            {
                var wow = Path.GetDirectoryName(forever)!;
                Check(GameLocator.FromPicked(wow) == forever, "depuis World of Warcraft");
                Check(GameLocator.FromPicked(forever) == forever, "depuis _forever_");
                Check(GameLocator.FromPicked(Path.Combine(forever, "Interface")) == forever, "depuis Interface");
                Check(GameLocator.FromPicked(AddonInstaller.AddOnsDir(forever)) == forever, "depuis AddOns");
                Check(GameLocator.FromPicked(Path.Combine(root, "D")) is null, "un autre dossier n'est pas le jeu");
                Check(GameLocator.FromPicked(@"Z:\n'existe\pas") is null, "un chemin absent n'est pas le jeu");

                var deep = MakeGame(Path.Combine(root, "E"), @"Perso\Jeux Blizzard\World of Warcraft\_forever_");
                Check(GameLocator.Find(new[] { Path.Combine(root, "D") }, useRegistry: false) == forever, "trouvé à un emplacement habituel");
                Check(GameLocator.Find(new[] { Path.Combine(root, "E") }, useRegistry: false) == deep, "trouvé plus profond");
                Check(GameLocator.Find(new[] { Path.Combine(root, "F") }, useRegistry: false) is null, "rien sur un disque sans le jeu");
                return Task.CompletedTask;
            });

            await Run("10. logs : le bon compte, le taint.log, un zip", () =>
            {
                var accounts = Path.Combine(forever, "WTF", "Account");
                WriteSave(accounts, "ANCIEN", "-- vieux compte", DateTime.Now.AddDays(-3));
                WriteSave(accounts, "RECENT", "-- compte joué hier", DateTime.Now.AddHours(-20));
                Directory.CreateDirectory(Path.Combine(forever, "Logs"));
                File.WriteAllText(Path.Combine(forever, "Logs", "taint.log"), "taint de test");
                var outDir = Path.Combine(root, "Bureau");
                Directory.CreateDirectory(outDir);
                var result = LogsCollector.Collect(forever, outDir, "1.0.0");
                using var zip = ZipFile.OpenRead(result.ZipPath);
                string Read(string name) => new StreamReader(zip.GetEntry(name)!.Open()).ReadToEnd();
                Check(result.HasSave && result.HasTaint, "sauvegarde et taint trouvés");
                Check(Read("GuildBankWatch.lua") == "-- compte joué hier", "le compte joué le plus récemment");
                Check(Read("taint.log") == "taint de test", "taint.log copié");
                Check(zip.GetEntry("infos.txt") is not null, "infos.txt présent");
                Check(Directory.GetFiles(outDir).Length == 1, "un seul fichier sur le bureau");
                return Task.CompletedTask;
            });

            await Run("11. le lanceur se met à jour lui-même", async () =>
            {
                var dir = Path.Combine(root, "Lanceur");
                Directory.CreateDirectory(dir);
                var exe = Path.Combine(dir, "GuildBankWatchLauncher.exe");
                File.WriteAllText(exe, "ancien lanceur");
                var m = server.PublishLauncher("1.0.1", 2, Encoding.UTF8.GetBytes("nouveau lanceur"));
                var got = await client.GetLauncherAsync(server.PublicKey, default);
                Check(ManifestRules.CompareVersions(got.Version, "1.0.0") > 0, "version plus récente vue");
                await SelfUpdate.ApplyAsync(client, got, exe, default);
                Check(File.ReadAllText(exe) == "nouveau lanceur", "nouvel exe en place");
                SelfUpdate.CleanLeftovers(exe);
                Check(Directory.GetFiles(dir).Length == 1, "rien ne traîne après le redémarrage");

                server.Put("objects/" + m.Sha256, Encoding.UTF8.GetBytes("exe trafiqué!"));
                var e = await Throws(() => SelfUpdate.ApplyAsync(client, got, exe, default));
                Check(e?.Kind == ErrorKind.BadFile && File.ReadAllText(exe) == "nouveau lanceur", "exe trafiqué refusé, l'actuel reste");
            });

            await Run("12. versions et HTTPS", () =>
            {
                Check(ManifestRules.CompareVersions("2.2.10", "2.2.9") > 0, "2.2.10 après 2.2.9");
                Check(ManifestRules.CompareVersions("2.3", "2.2.9") > 0, "2.3 après 2.2.9");
                Check(ManifestRules.CompareVersions("2.2.2", "2.2.2") == 0, "égales");
                var refused = false;
                try { using var _ = new UpdateServer(new Uri("http://exemple.com/"), "t"); }
                catch (ArgumentException) { refused = true; }
                Check(refused, "un serveur sans HTTPS est refusé");
                return Task.CompletedTask;
            });

            await Run("13. thème de la fenêtre : écrit dans l'addon, remis après une mise à jour", () =>
            {
                var game = Path.Combine(root, "T", "_forever_");
                Directory.CreateDirectory(game);
                Check(!ThemeAccess.Write(game, ThemeAccess.Dore), "sans addon installé : rien n'est écrit");
                Check(!Directory.Exists(AddonInstaller.AddonDir(game)), "aucun dossier créé");
                var dir = AddonInstaller.AddonDir(game);
                Directory.CreateDirectory(dir);
                File.WriteAllText(Path.Combine(dir, "GuildBankWatch.toc"), "## Version: 2.4.0\nThemeChoice.lua\n");
                File.WriteAllText(Path.Combine(dir, ThemeAccess.FileName), ThemeAccess.FileText(ThemeAccess.Simple));
                Check(ThemeAccess.Read(game) == ThemeAccess.Simple, "le thème livré se lit : simple");
                Check(ThemeAccess.Write(game, ThemeAccess.Dore), "Doré écrit");
                Check(ThemeAccess.Read(game) == ThemeAccess.Dore, "relu : dore");
                Check(File.ReadAllText(Path.Combine(dir, ThemeAccess.FileName)) == ThemeAccess.FileText(ThemeAccess.Dore), "le fichier exact");
                Check(Directory.GetFiles(dir).Length == 2, "aucun fichier temporaire laissé");
                Check(!ThemeAccess.Ensure(game, ThemeAccess.Dore), "déjà en place : rien n'est réécrit");
                // une mise à jour remet le fichier livré : le choix revient
                File.WriteAllText(Path.Combine(dir, ThemeAccess.FileName), ThemeAccess.FileText(ThemeAccess.Simple));
                Check(ThemeAccess.Ensure(game, ThemeAccess.Dore) && ThemeAccess.Read(game) == ThemeAccess.Dore, "remis après la mise à jour");
                Check(!ThemeAccess.Ensure(game, null) && !ThemeAccess.Ensure(game, "rouge"), "aucun choix : rien n'est écrit");
                var refused = false;
                try { ThemeAccess.Write(game, "rouge"); } catch (ArgumentException) { refused = true; }
                Check(refused, "un thème inconnu est refusé");
                File.WriteAllText(Path.Combine(dir, ThemeAccess.FileName), "ns.ThemeChoice = \"rouge\"");
                Check(ThemeAccess.Read(game) is null, "un fichier qui dit n'importe quoi ne compte pas");
                // depuis la 2.12.0, l'addon livre ce fichier sans choix (le thème se choisit aussi en jeu) :
                // il se lit comme « aucun choix », et le choix du lanceur y est remis après une mise à jour
                var shipped = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "..", "..", "..", "..", "..",
                    "addon", "GuildBankWatch", ThemeAccess.FileName));
                if (File.Exists(shipped))
                {
                    File.Copy(shipped, Path.Combine(dir, ThemeAccess.FileName), true);
                    Check(ThemeAccess.Read(game) is null, "le ThemeChoice.lua livré : sans choix");
                    Check(!ThemeAccess.Ensure(game, null) && ThemeAccess.Read(game) is null, "sans choix dans le lanceur : rien n'est écrit");
                    Check(ThemeAccess.Ensure(game, ThemeAccess.Dore) && ThemeAccess.Read(game) == ThemeAccess.Dore,
                        "le choix du lanceur remis dans le fichier livré");
                }
                else
                    Console.WriteLine("   (addon livré introuvable : " + shipped + ")");
                return Task.CompletedTask;
            });

            await Run("14. onglet Thème : seulement pour qui voit l'addon (sauvegardes 2.3 et 2.4)", () =>
            {
                var game = Path.Combine(root, "S", "_forever_");
                var accounts = Path.Combine(game, "WTF", "Account");
                Directory.CreateDirectory(accounts);
                Check(!ThemeAccess.SeesAddon(game), "aucune sauvegarde : pas d'onglet");
                const string head = "\nGuildBankWatchDB = {\n[\"settings\"] = {\n[\"sync\"] = true,\n[\"period\"] = \"30\",\n},\n";
                string Old(string who, int rank, string? trust) => head
                    + "[\"charGuild\"] = {\n[\"" + who + "\"] = \"Maguilde - Realm\",\n},\n"
                    + "[\"guilds\"] = {\n[\"Maguilde - Realm\"] = {\n[\"packed\"] = {\n\"1762600000;3;Kaz;118;20;1;Potion \\\"x\\\";;0;2;;;0\", -- [1]\n\"1762600010;4;Eluna;;500000;;;;0;2;;;0\", -- [2]\n},\n"
                    + "[\"members\"] = {\n[\"" + who + "\"] = {\n[\"c\"] = \"PALADIN\",\n[\"r\"] = " + rank + ",\n[\"rn\"] = \"Rang\",\n},\n[\"Autre-Realm\"] = {\n[\"r\"] = 0,\n},\n},\n"
                    + (trust is null ? "" : "[\"trust\"] = {\n[\"r\"] = " + trust + ",\n[\"t\"] = 1762600000,\n[\"by\"] = \"Gm-Realm\",\n},\n")
                    + "[\"bankGold\"] = {\n[\"v\"] = -1.5e+20,\n[\"t\"] = inf,\n},\n},\n},\n}\n";
                bool Sees(string text) { WriteSave(accounts, "COMPTE", text, DateTime.Now); return ThemeAccess.SeesAddon(game); }
                Check(Sees(Old("Aldric-Realm", 2, null)), "2.3, rang 2 sans réglage (0 à 2) : officier");
                Check(!Sees(Old("Membre-Realm", 4, null)), "2.3, rang 4 sans réglage : membre");
                Check(Sees(Old("Membre-Realm", 4, "4")), "2.3, rang 4 quand la guilde met 0 à 4 en confiance : voit l'addon");
                Check(!Sees(Old("Aldric-Realm", 2, "1")), "2.3, rang 2 quand la guilde ne garde que 0 et 1 : membre");
                var noted = Old("Aldric-Realm", 2, null).TrimEnd('\n', '}') + "[\"viewers\"] = {\n[\"Aldric-Realm\"] = false,\n},\n}\n";
                Check(!Sees(noted), "2.4, noté « ne voit pas » : la note l'emporte sur le rang");
                Check(Sees(noted.Replace("= false", "= true")), "la même sauvegarde notée « voit l'addon » : officier (elle se lit bien)");
                Check(Sees(head + "[\"viewers\"] = {\n[\"Brenna-Realm\"] = true,\n},\n}\n"), "2.4, noté « voit l'addon » : officier");
                Check(!Sees("GuildBankWatchDB = { [\"guilds\"] = { -- coupé"), "un fichier abîmé ne compte pas (sans planter)");
                Check(!Sees("-- sauvegarde"), "un fichier sans table ne compte pas");
                WriteSave(accounts, "COMPTE2", head + "[\"viewers\"] = {\n[\"Brenna-Realm\"] = true,\n},\n}\n", DateTime.Now.AddDays(-30));
                Check(ThemeAccess.SeesAddon(game), "deux comptes, l'officier sur l'ancien : vu");
                var before = ThemeAccess.SavesStamp(game);
                WriteSave(accounts, "COMPTE", "-- autre", DateTime.Now.AddMinutes(1));
                Check(ThemeAccess.SavesStamp(game) != before, "une sauvegarde réécrite se voit");
                // une grosse sauvegarde : 100 000 lignes d'historique
                var big = new StringBuilder(head + "[\"charGuild\"] = {\n[\"Aldric-Realm\"] = \"Maguilde - Realm\",\n},\n[\"guilds\"] = {\n[\"Maguilde - Realm\"] = {\n[\"packed\"] = {\n");
                for (var i = 0; i < 100000; i++) big.Append("\"176260").Append(i).Append(";3;Membre").Append(i % 977).Append(";2589;20;2;Étoffe de lin;;0;2;;;0\", -- [").Append(i + 1).Append("]\n");
                big.Append("},\n[\"members\"] = {\n[\"Aldric-Realm\"] = {\n[\"r\"] = 1,\n},\n},\n},\n},\n}\n");
                var watch = System.Diagnostics.Stopwatch.StartNew();
                Check(ThemeAccess.SeesAddonIn(big.ToString()), $"grosse sauvegarde ({big.Length / 1048576.0:0.0} Mo) lue : officier");
                Check(watch.ElapsedMilliseconds < 3000, $"lue en {watch.ElapsedMilliseconds} ms");
                return Task.CompletedTask;
            });
        }
        finally
        {
            try { Directory.Delete(root, true); } catch (Exception) { /* temp folder */ }
        }

        Console.WriteLine();
        Console.WriteLine(_failed == 0 ? $"TOUS LES TESTS PASSENT ({_passed} vérifications)" : $"ÉCHECS : {_failed} (réussies : {_passed})");
        return _failed == 0 ? 0 : 1;
    }

    /// <summary>
    /// Against a real Worker (run locally with wrangler dev): reads what was published, installs it in a
    /// fake game folder, and compares every file with the addon folder that was published.
    /// </summary>
    private static async Task<int> EndToEnd(Uri server, byte[] publicKey, string publishedFolder)
    {
        var root = Path.Combine(Path.GetTempPath(), "gbw-launcher-e2e-" + Guid.NewGuid().ToString("N")[..8]);
        try
        {
            var forever = MakeGame(Path.Combine(root, "D"), @"World of Warcraft\_forever_");
            using var client = new UpdateServer(server, "GuildBankWatchTests/1", allowLoopbackHttp: true);
            await Run("de bout en bout : le Worker, la signature, l'installation", async () =>
            {
                var m = await client.GetAddonAsync(publicKey, default);
                Check(true, $"version {m.Version} lue et signature vérifiée ({m.Files.Count} fichiers)");
                await new AddonInstaller().InstallAsync(forever, m, client, null, default);
                var installed = AddonInstaller.AddonDir(forever);
                foreach (var source in Directory.GetFiles(publishedFolder, "*", SearchOption.AllDirectories))
                {
                    var relative = Path.GetRelativePath(publishedFolder, source);
                    var copy = Path.Combine(installed, relative);
                    Check(File.Exists(copy) && Hashing.Sha256File(copy) == Hashing.Sha256File(source), "identique : " + relative);
                }
                Check(AddonInstaller.InstalledVersion(forever) == m.Version, "version installée " + m.Version);
                CheckUntouched(Path.Combine(AddonInstaller.AddOnsDir(forever), "AutreAddon"));
                CheckNoLeftovers(forever);

                using var stranger = ECDsa.Create(ECCurve.NamedCurves.nistP256);
                var e = await Throws(() => client.GetAddonAsync(Signing.PublicKeyOf(stranger), default));
                Check(e?.Kind == ErrorKind.BadSignature, "avec une autre clé : refusé");
            });
        }
        finally
        {
            try { Directory.Delete(root, true); } catch (Exception) { /* temp folder */ }
        }
        Console.WriteLine(_failed == 0 ? $"TOUS LES TESTS PASSENT ({_passed} vérifications)" : $"ÉCHECS : {_failed}");
        return _failed == 0 ? 0 : 1;
    }

    // ------------------------------------------------------------------ helpers

    private static Dictionary<string, byte[]> Addon(string version, string core, bool withExtra)
    {
        var files = new Dictionary<string, byte[]>
        {
            ["GuildBankWatch.toc"] = Encoding.UTF8.GetBytes($"## Interface: 16001\n## Title: Guild Bank Watch\n## Version: {version}\nCore.lua\n"),
            ["Core.lua"] = Encoding.UTF8.GetBytes("-- " + core),
        };
        if (withExtra) files["Libs/extra.lua"] = Encoding.UTF8.GetBytes("-- extra");
        return files;
    }

    private static string MakeGame(string drive, string relative)
    {
        var forever = Path.Combine(drive, relative);
        Directory.CreateDirectory(Path.Combine(forever, "Interface", "AddOns", "AutreAddon"));
        File.WriteAllText(Path.Combine(forever, "Interface", "AddOns", "AutreAddon", "AutreAddon.toc"), "## Title: Autre");
        Directory.CreateDirectory(Path.Combine(forever, "WTF", "Account", "COMPTE", "SavedVariables"));
        File.WriteAllText(Path.Combine(forever, "WTF", "Account", "COMPTE", "SavedVariables", "AutreAddon.lua"), "x = 1");
        File.WriteAllText(Path.Combine(forever, "Wow.exe"), "faux jeu");
        return forever;
    }

    private static void WriteSave(string accounts, string account, string content, DateTime when)
    {
        var dir = Path.Combine(accounts, account, "SavedVariables");
        Directory.CreateDirectory(dir);
        var file = Path.Combine(dir, "GuildBankWatch.lua");
        File.WriteAllText(file, content);
        File.SetLastWriteTime(file, when);
    }

    private static void CheckFolderMatches(string forever, AddonManifest m)
    {
        var dir = AddonInstaller.AddonDir(forever);
        var onDisk = Directory.GetFiles(dir, "*", SearchOption.AllDirectories);
        Check(onDisk.Length == m.Files.Count, $"{m.Files.Count} fichiers sur le disque ({onDisk.Length})");
        foreach (var f in m.Files)
            Check(Hashing.Sha256File(SafePath.Resolve(dir, f.Path)) == f.Sha256, "fichier exact : " + f.Path);
    }

    private static void CheckUntouched(string otherAddon) =>
        Check(File.ReadAllText(Path.Combine(otherAddon, "AutreAddon.toc")) == "## Title: Autre", "l'autre addon n'est pas touché");

    private static void CheckNoLeftovers(string forever)
    {
        var addOns = AddonInstaller.AddOnsDir(forever);
        Check(!Directory.Exists(Path.Combine(addOns, AddonInstaller.StagingName)) && !Directory.Exists(Path.Combine(addOns, AddonInstaller.OldName)),
            "aucun dossier temporaire laissé");
    }

    private static string Snapshot(string dir) => string.Join("|",
        Directory.GetFiles(dir, "*", SearchOption.AllDirectories).OrderBy(x => x)
            .Select(f => f + ":" + Hashing.Sha256File(f)));

    private static async Task Run(string name, Func<Task> body)
    {
        Console.WriteLine(name);
        try { await body(); }
        catch (Exception e)
        {
            _failed++;
            Console.WriteLine("   ÉCHEC exception : " + e.GetType().Name + " " + e.Message);
        }
    }

    private static void Check(bool ok, string what)
    {
        if (ok) _passed++;
        else _failed++;
        Console.WriteLine((ok ? "   ok    " : "   ÉCHEC ") + what);
    }

    private static async Task<LauncherException?> Throws(Func<Task> body)
    {
        try { await body(); return null; }
        catch (LauncherException e) { return e; }
    }

    private static LauncherException? ThrowsSync(Action body)
    {
        try { body(); return null; }
        catch (LauncherException e) { return e; }
    }
}
