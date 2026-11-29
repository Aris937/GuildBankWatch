using System.IO.Compression;
using System.Text;

namespace GuildBankWatch.Launcher.Core;

/// <summary>
/// Gathers what is needed to fix a bug into one zip: the addon's save of the most recently played
/// account (WTF\Account\&lt;account&gt;\SavedVariables\GuildBankWatch.lua and its .bak), the game's
/// taint.log, and a short info file. Nothing is changed in the game folder.
/// </summary>
public static class LogsCollector
{
    public const string ZipName = "GuildBankWatch-logs.zip";
    private const long MaxTaintBytes = 20L << 20;

    public sealed record Result(string ZipPath, bool HasSave, bool HasTaint);

    /// <summary>The newest GuildBankWatch.lua among the accounts, or null.</summary>
    public static FileInfo? FindSave(string forever)
    {
        var accounts = Path.Combine(forever, "WTF", "Account");
        if (!Directory.Exists(accounts)) return null;
        FileInfo? best = null;
        foreach (var account in Directory.EnumerateDirectories(accounts))
        {
            var save = new FileInfo(Path.Combine(account, "SavedVariables", "GuildBankWatch.lua"));
            if (save.Exists && (best is null || save.LastWriteTimeUtc > best.LastWriteTimeUtc)) best = save;
        }
        return best;
    }

    public static Result Collect(string forever, string outDir, string launcherVersion, string? launcherLog = null)
    {
        var save = FindSave(forever);
        var taint = new FileInfo(Path.Combine(forever, "Logs", "taint.log"));
        var zipPath = Path.Combine(outDir, ZipName);
        var temp = zipPath + ".tmp";
        try
        {
            if (File.Exists(temp)) File.Delete(temp);
            using (var zip = ZipFile.Open(temp, ZipArchiveMode.Create))
            {
                if (save is not null)
                {
                    AddFile(zip, save.FullName, "GuildBankWatch.lua", long.MaxValue);
                    var bak = save.FullName + ".bak";
                    if (File.Exists(bak)) AddFile(zip, bak, "GuildBankWatch.lua.bak", long.MaxValue);
                }
                if (taint.Exists) AddFile(zip, taint.FullName, "taint.log", MaxTaintBytes);
                if (launcherLog is not null && File.Exists(launcherLog)) AddFile(zip, launcherLog, "lanceur.log", 1L << 20);

                var info = new StringBuilder();
                info.AppendLine("Guild Bank Watch, logs");
                info.AppendLine("Date : " + DateTime.Now.ToString("yyyy-MM-dd HH:mm"));
                info.AppendLine("Lanceur : " + launcherVersion);
                info.AppendLine("Addon installé : " + (AddonInstaller.InstalledVersion(forever) ?? "non"));
                info.AppendLine("Dossier du jeu : " + forever);
                info.AppendLine("Sauvegarde de l'addon : " + (save is null ? "aucune" : "du " + save.LastWriteTime.ToString("yyyy-MM-dd HH:mm")));
                info.AppendLine("taint.log : " + (taint.Exists ? "du " + taint.LastWriteTime.ToString("yyyy-MM-dd HH:mm") : "aucun"));
                var entry = zip.CreateEntry("infos.txt", CompressionLevel.Optimal);
                using var writer = new StreamWriter(entry.Open(), new UTF8Encoding(true));
                writer.Write(info.ToString());
            }
            File.Move(temp, zipPath, overwrite: true);
            return new Result(zipPath, save is not null, taint.Exists);
        }
        catch (Exception e)
        {
            try { if (File.Exists(temp)) File.Delete(temp); } catch (Exception) { /* nothing more to do */ }
            throw ErrorMap.From(e);
        }
    }

    /// <summary>Copies a file the game may hold open; a file over <paramref name="maxBytes"/> keeps its end.</summary>
    private static void AddFile(ZipArchive zip, string path, string name, long maxBytes)
    {
        using var input = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
        if (input.Length > maxBytes) input.Seek(-maxBytes, SeekOrigin.End);
        var entry = zip.CreateEntry(name, CompressionLevel.Optimal);
        entry.LastWriteTime = File.GetLastWriteTime(path);
        using var output = entry.Open();
        input.CopyTo(output);
    }
}
