using System.Text;
using System.Text.RegularExpressions;

namespace GuildBankWatch.Launcher.Core;

/// <summary>
/// The theme of the addon window (/gbw): "simple", the one it always had, or "dore". The choice lives in
/// the addon's ThemeChoice.lua, read by the game when the addon loads; an update brings back the file
/// the addon ships with, so the launcher writes the choice again after each install.
/// Only the players who see the addon window (its trusted ranks, officers) get the Thème tab: the
/// addon's save on this PC tells. Since 2.4.0 the addon notes at logout whether each character sees it
/// ("viewers"); an older save gives the character's guild rank and the guild's trusted ranks.
/// </summary>
public static partial class ThemeAccess
{
    public const string FileName = "ThemeChoice.lua";
    public const string Dore = "dore";
    public const string Simple = "simple";
    private const int DefaultTrust = 2;        // the addon's trusted ranks without a setting: 0 to 2

    public static bool IsKnown(string? theme) => theme is Dore or Simple;

    /// <summary>ThemeChoice.lua as the addon ships it, with the theme given.</summary>
    public static string FileText(string theme) =>
        "-- Guild Bank Watch - Le thème de la fenêtre : \"simple\" ou \"dore\".\n"
        + "-- Le lanceur réécrit ce fichier quand on choisit un thème ; il est lu au chargement de l'addon.\n"
        + "local _, ns = ...\n"
        + "ns.ThemeChoice = \"" + theme + "\"\n";

    [GeneratedRegex("ns\\.ThemeChoice\\s*=\\s*\"(\\w+)\"")]
    private static partial Regex ChoiceLine();

    /// <summary>The theme the installed addon will use, null when it is not installed or says nothing.</summary>
    public static string? Read(string forever)
    {
        var path = Path.Combine(AddonInstaller.AddonDir(forever), FileName);
        try
        {
            if (!File.Exists(path)) return null;
            var m = ChoiceLine().Match(File.ReadAllText(path));
            return m.Success && IsKnown(m.Groups[1].Value) ? m.Groups[1].Value : null;
        }
        catch (Exception)
        {
            return null;
        }
    }

    /// <summary>Writes the choice into the installed addon; false when the addon is not installed.</summary>
    public static bool Write(string forever, string theme)
    {
        if (!IsKnown(theme)) throw new ArgumentException("unknown theme: " + theme, nameof(theme));
        var dir = AddonInstaller.AddonDir(forever);
        if (!File.Exists(Path.Combine(dir, ManifestRules.TocName))) return false;
        try
        {
            if (new DirectoryInfo(dir).Attributes.HasFlag(FileAttributes.ReparsePoint))
                throw new LauncherException(ErrorKind.NotOurFolder, "the addon folder is a link: " + dir);
            var path = SafePath.Resolve(dir, FileName);
            var temp = path + ".tmp";
            File.WriteAllText(temp, FileText(theme), new UTF8Encoding(false));
            File.Move(temp, path, overwrite: true);
            return true;
        }
        catch (Exception e)
        {
            throw ErrorMap.From(e);
        }
    }

    /// <summary>Makes the installed addon use the chosen theme (after an install); true when it wrote.</summary>
    public static bool Ensure(string forever, string? theme)
    {
        if (!IsKnown(theme) || Read(forever) == theme) return false;
        return Write(forever, theme!);
    }

    /// <summary>The addon's saves on this PC, one per game account.</summary>
    public static List<FileInfo> Saves(string forever)
    {
        var result = new List<FileInfo>();
        var accounts = Path.Combine(forever, "WTF", "Account");
        if (!Directory.Exists(accounts)) return result;
        foreach (var account in Directory.EnumerateDirectories(accounts))
        {
            var save = new FileInfo(Path.Combine(account, "SavedVariables", "GuildBankWatch.lua"));
            if (save.Exists) result.Add(save);
        }
        return result;
    }

    /// <summary>What changes when a save is written: to read them again only then.</summary>
    public static string SavesStamp(string forever) =>
        string.Join("|", Saves(forever).Select(f => f.FullName + "@" + f.LastWriteTimeUtc.Ticks + ":" + f.Length));

    /// <summary>True when a character of this PC sees the addon window. A save that cannot be read counts for nothing.</summary>
    public static bool SeesAddon(string forever)
    {
        foreach (var save in Saves(forever))
        {
            try
            {
                string text;
                using (var stream = new FileStream(save.FullName, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                using (var reader = new StreamReader(stream, Encoding.UTF8))
                    text = reader.ReadToEnd();
                if (SeesAddonIn(text)) return true;
            }
            catch (Exception e)
            {
                Log.Write("sauvegarde illisible pour l'onglet Thème : " + save.FullName + " : " + e.Message);
            }
        }
        return false;
    }

    /// <summary>The same, from the text of one save.</summary>
    public static bool SeesAddonIn(string saveText)
    {
        var files = LuaTable.ReadFile(saveText);
        if (!files.TryGetValue("GuildBankWatchDB", out var db)) return false;
        var viewers = LuaTable.Get(db, "viewers") as Dictionary<object, object?>;
        if (viewers is not null)
            foreach (var seen in viewers.Values)
                if (seen is true) return true;
        // an older save: the character's rank in its guild against the guild's trusted ranks, for each
        // character the addon has not noted yet
        if (LuaTable.Get(db, "charGuild") is not Dictionary<object, object?> chars) return false;
        var guilds = LuaTable.Get(db, "guilds");
        foreach (var (who, where) in chars)
        {
            if (viewers is not null && viewers.ContainsKey(who)) continue;
            if (where is not string guildKey) continue;
            var guild = LuaTable.Get(guilds, guildKey);
            if (LuaTable.Get(LuaTable.Get(LuaTable.Get(guild, "members"), who), "r") is not double rank) continue;
            var trust = LuaTable.Get(LuaTable.Get(guild, "trust"), "r") is double r ? r : DefaultTrust;
            if (rank <= trust) return true;
        }
        return false;
    }
}
