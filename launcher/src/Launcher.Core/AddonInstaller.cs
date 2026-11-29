using Microsoft.VisualBasic.FileIO;

namespace GuildBankWatch.Launcher.Core;

/// <summary>
/// Installs, updates and removes the addon folder "Interface\AddOns\GuildBankWatch", and nothing else.
/// The new version is downloaded and checked in a side folder, then swapped in by two renames, so the
/// addon is never left half written; another addon, the WTF folder and the history are never touched.
/// </summary>
public sealed class AddonInstaller
{
    public const string FolderName = "GuildBankWatch";
    public const string StagingName = "GuildBankWatch.__new";
    public const string OldName = "GuildBankWatch.__old";

    /// <summary>How a removed addon folder is thrown away: the Recycle Bin (tests replace it).</summary>
    public Action<string> Discard { get; init; } = path =>
        FileSystem.DeleteDirectory(path, UIOption.OnlyErrorDialogs, RecycleOption.SendToRecycleBin);

    public static string AddOnsDir(string forever) => Path.Combine(forever, "Interface", "AddOns");
    public static string AddonDir(string forever) => Path.Combine(AddOnsDir(forever), FolderName);
    public static string TocPath(string forever) => Path.Combine(AddonDir(forever), ManifestRules.TocName);

    public static bool IsInstalled(string forever) => File.Exists(TocPath(forever));

    /// <summary>The version written in GuildBankWatch.toc, "?" when unreadable, null when not installed.</summary>
    public static string? InstalledVersion(string forever)
    {
        var toc = TocPath(forever);
        if (!File.Exists(toc)) return null;
        try
        {
            foreach (var line in File.ReadLines(toc))
            {
                var text = line.Trim();
                if (!text.StartsWith("## Version:", StringComparison.OrdinalIgnoreCase)) continue;
                var version = text["## Version:".Length..].Trim();
                return ManifestRules.IsVersion(version) ? version : "?";
            }
        }
        catch (Exception)
        {
            // fall through: installed, version unknown
        }
        return "?";
    }

    /// <summary>The relative paths of the installed files (to tell a /reload from a game restart).</summary>
    public static HashSet<string> InstalledFiles(string forever)
    {
        var result = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var dir = AddonDir(forever);
        if (!Directory.Exists(dir)) return result;
        foreach (var file in Directory.EnumerateFiles(dir, "*", System.IO.SearchOption.AllDirectories))
            result.Add(Path.GetRelativePath(dir, file).Replace('\\', '/'));
        return result;
    }

    public async Task InstallAsync(string forever, AddonManifest manifest, UpdateServer server,
        IProgress<double>? progress, CancellationToken ct)
    {
        if (!GameLocator.IsForever(forever))
            throw new LauncherException(ErrorKind.GameNotFound, "not the game folder: " + forever);
        var addOns = AddOnsDir(forever);
        var staging = Path.Combine(addOns, StagingName);
        var old = Path.Combine(addOns, OldName);
        var live = AddonDir(forever);
        try
        {
            Directory.CreateDirectory(addOns);
            RemoveOwned(addOns, staging);
            Directory.CreateDirectory(staging);

            long total = Math.Max(1, manifest.Files.Sum(f => f.Size)), done = 0;
            foreach (var file in manifest.Files)
            {
                ct.ThrowIfCancellationRequested();
                var target = SafePath.Resolve(staging, file.Path);
                await server.DownloadAsync(file.Sha256, file.Size, target, n =>
                {
                    done += n;
                    progress?.Report(Math.Min(1.0, (double)done / total));
                }, ct).ConfigureAwait(false);
            }
            // every file checked again on disk, just before the swap
            foreach (var file in manifest.Files)
                if (Hashing.Sha256File(SafePath.Resolve(staging, file.Path)) != file.Sha256)
                    throw new LauncherException(ErrorKind.BadFile, "file changed on disk: " + file.Path);

            ct.ThrowIfCancellationRequested();
            RemoveOwned(addOns, old);
            var previousWasOurs = false;
            if (Directory.Exists(live))
            {
                RefuseLink(live);
                previousWasOurs = File.Exists(Path.Combine(live, ManifestRules.TocName));
                Directory.Move(live, old);
            }
            try
            {
                Directory.Move(staging, live);
            }
            catch
            {
                if (Directory.Exists(old) && !Directory.Exists(live)) Directory.Move(old, live);
                throw;
            }
            if (Directory.Exists(old))
            {
                // the replaced version of our own addon is deleted; anything else goes to the Recycle Bin
                if (previousWasOurs) RemoveOwned(addOns, old);
                else Discard(old);
            }
            progress?.Report(1.0);
        }
        catch (Exception e)
        {
            TryRemoveOwned(addOns, staging);
            if (e is OperationCanceledException) throw;
            throw ErrorMap.From(e);
        }
    }

    /// <summary>Sends "Interface\AddOns\GuildBankWatch" to the Recycle Bin, if it really holds the addon.</summary>
    public void Uninstall(string forever)
    {
        var addOns = AddOnsDir(forever);
        var live = AddonDir(forever);
        TryRemoveOwned(addOns, Path.Combine(addOns, StagingName));
        TryRemoveOwned(addOns, Path.Combine(addOns, OldName));
        if (!Directory.Exists(live)) return;
        try
        {
            RefuseLink(live);
            if (!File.Exists(Path.Combine(live, ManifestRules.TocName)))
                throw new LauncherException(ErrorKind.NotOurFolder, "no toc in " + live);
            Discard(live);
        }
        catch (Exception e)
        {
            throw ErrorMap.From(e);
        }
    }

    private static void RefuseLink(string dir)
    {
        if (new DirectoryInfo(dir).Attributes.HasFlag(FileAttributes.ReparsePoint))
            throw new LauncherException(ErrorKind.NotOurFolder, "the addon folder is a link: " + dir);
    }

    /// <summary>Deletes one of our two side folders, and only them, never following a link.</summary>
    private static void RemoveOwned(string addOns, string dir)
    {
        var name = Path.GetFileName(dir);
        if (!string.Equals(Path.GetDirectoryName(dir), addOns, StringComparison.OrdinalIgnoreCase)
            || !(name.Equals(StagingName, StringComparison.Ordinal) || name.Equals(OldName, StringComparison.Ordinal)))
            throw new InvalidOperationException("refusing to delete " + dir);
        if (!Directory.Exists(dir)) return;
        if (new DirectoryInfo(dir).Attributes.HasFlag(FileAttributes.ReparsePoint)) Directory.Delete(dir);
        else Directory.Delete(dir, recursive: true);
    }

    private static void TryRemoveOwned(string addOns, string dir)
    {
        try { RemoveOwned(addOns, dir); } catch (Exception) { /* removed next time */ }
    }
}
