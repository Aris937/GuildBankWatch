using Microsoft.Win32;

namespace GuildBankWatch.Launcher.Core;

/// <summary>
/// Finds the "_forever_" folder of World of Warcraft. Reads (never writes) Blizzard's registry entries,
/// then looks at the usual places of every fixed drive, then a shallow walk of each drive.
/// </summary>
public static class GameLocator
{
    public const string ForeverName = "_forever_";
    public const string GameFolderName = "World of Warcraft";

    private static readonly string[] CommonParents =
    {
        "", "Program Files (x86)", "Program Files", "Games", "Jeux", "Battle.net", "Blizzard",
        "Blizzard Games", "Program Files (x86)\\Battle.net", "Program Files\\Battle.net",
    };

    private static readonly HashSet<string> SkipInWalk = new(StringComparer.OrdinalIgnoreCase)
    {
        "Windows", "$Recycle.Bin", "System Volume Information", "Recovery", "ProgramData", "PerfLogs",
        "$WinREAgent", "Config.Msi", "MSOCache", "node_modules", ".git",
    };

    /// <summary>True for a "_forever_" folder that holds the game (Interface, WTF or the game exe).</summary>
    public static bool IsForever(string? path)
    {
        if (string.IsNullOrWhiteSpace(path)) return false;
        try
        {
            var dir = new DirectoryInfo(path.TrimEnd('\\', '/'));
            if (!dir.Exists || !dir.Name.Equals(ForeverName, StringComparison.OrdinalIgnoreCase)) return false;
            if (Directory.Exists(Path.Combine(dir.FullName, "Interface"))) return true;
            if (Directory.Exists(Path.Combine(dir.FullName, "WTF"))) return true;
            return dir.EnumerateFiles("*.exe", SearchOption.TopDirectoryOnly).Any();
        }
        catch (Exception)
        {
            return false;
        }
    }

    /// <summary>
    /// The "_forever_" folder from what the player picked: World of Warcraft, _forever_, Interface or AddOns.
    /// Null when none of them leads to the game.
    /// </summary>
    public static string? FromPicked(string? picked)
    {
        if (string.IsNullOrWhiteSpace(picked)) return null;
        try
        {
            var dir = new DirectoryInfo(Path.GetFullPath(picked.Trim().TrimEnd('\\', '/') + "\\"));
            for (var up = 0; up < 3 && dir is not null; up++)
            {
                if (IsForever(dir.FullName)) return dir.FullName.TrimEnd('\\');
                var child = Path.Combine(dir.FullName, ForeverName);
                if (IsForever(child)) return child;
                dir = dir.Parent;
            }
        }
        catch (Exception)
        {
            // an unreadable or malformed path is simply not the game
        }
        return null;
    }

    /// <summary>
    /// Every "_forever_" folder found (registry first, then usual places, then a shallow walk when nothing
    /// was found), the most recently played first. <paramref name="roots"/> replaces the drives (tests).
    /// </summary>
    public static List<string> FindAll(IEnumerable<string>? roots = null, bool useRegistry = true, CancellationToken ct = default)
    {
        var found = new List<string>();
        void Add(string? candidate)
        {
            var forever = FromPicked(candidate);
            if (forever is not null && !found.Contains(forever, StringComparer.OrdinalIgnoreCase)) found.Add(forever);
        }

        if (useRegistry)
            foreach (var path in RegistryCandidates()) Add(path);

        var drives = (roots ?? FixedDrives()).ToList();
        foreach (var root in drives)
        {
            ct.ThrowIfCancellationRequested();
            foreach (var parent in CommonParents)
                Add(Path.Combine(root, parent, GameFolderName));
        }

        if (found.Count == 0)
            foreach (var root in drives)
            {
                ct.ThrowIfCancellationRequested();
                foreach (var game in Walk(root, 3, ct)) Add(game);
            }

        return found.OrderByDescending(LastPlayed).ToList();
    }

    public static string? Find(IEnumerable<string>? roots = null, bool useRegistry = true, CancellationToken ct = default) =>
        FindAll(roots, useRegistry, ct).FirstOrDefault();

    private static DateTime LastPlayed(string forever)
    {
        try
        {
            var wtf = new DirectoryInfo(Path.Combine(forever, "WTF"));
            return wtf.Exists ? wtf.LastWriteTimeUtc : DateTime.MinValue;
        }
        catch (Exception)
        {
            return DateTime.MinValue;
        }
    }

    private static IEnumerable<string> FixedDrives()
    {
        foreach (var drive in DriveInfo.GetDrives())
        {
            bool ok;
            try { ok = drive.DriveType == DriveType.Fixed && drive.IsReady; }
            catch (Exception) { ok = false; }
            if (ok) yield return drive.RootDirectory.FullName;
        }
    }

    private static IEnumerable<string> RegistryCandidates()
    {
        var keys = new[]
        {
            (RegistryHive.LocalMachine, @"SOFTWARE\WOW6432Node\Blizzard Entertainment\World of Warcraft", "InstallPath"),
            (RegistryHive.LocalMachine, @"SOFTWARE\Blizzard Entertainment\World of Warcraft", "InstallPath"),
            (RegistryHive.LocalMachine, @"SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\World of Warcraft", "InstallLocation"),
            (RegistryHive.LocalMachine, @"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\World of Warcraft", "InstallLocation"),
            (RegistryHive.CurrentUser, @"SOFTWARE\Blizzard Entertainment\World of Warcraft", "InstallPath"),
        };
        foreach (var (hive, path, name) in keys)
        {
            string? value = null;
            try
            {
                using var root = RegistryKey.OpenBaseKey(hive, RegistryView.Default);
                using var key = root.OpenSubKey(path, writable: false);
                value = key?.GetValue(name) as string;
            }
            catch (Exception)
            {
                // no access or no key: nothing to read here
            }
            if (!string.IsNullOrWhiteSpace(value)) yield return value;
        }
    }

    /// <summary>"World of Warcraft" folders at most <paramref name="depth"/> levels under a drive.</summary>
    private static IEnumerable<string> Walk(string root, int depth, CancellationToken ct)
    {
        var options = new EnumerationOptions
        {
            IgnoreInaccessible = true,
            RecurseSubdirectories = false,
            AttributesToSkip = FileAttributes.Hidden | FileAttributes.System | FileAttributes.ReparsePoint,
        };
        var level = new List<string> { root };
        var visited = 0;
        for (var d = 0; d < depth && level.Count > 0; d++)
        {
            var next = new List<string>();
            foreach (var dir in level)
            {
                ct.ThrowIfCancellationRequested();
                IEnumerable<string> children;
                try { children = Directory.EnumerateDirectories(dir, "*", options).ToList(); }
                catch (Exception) { continue; }
                foreach (var child in children)
                {
                    if (++visited > 20000) yield break;
                    var name = Path.GetFileName(child);
                    if (SkipInWalk.Contains(name)) continue;
                    if (name.Equals(GameFolderName, StringComparison.OrdinalIgnoreCase)) yield return child;
                    else next.Add(child);
                }
            }
            level = next;
        }
    }
}
