using System.Text.Json;
using System.Text.RegularExpressions;

namespace GuildBankWatch.Launcher.Core;

/// <summary>What a manifest must look like before anything is downloaded.</summary>
public static partial class ManifestRules
{
    public const string AddonProduct = "GuildBankWatch";
    public const string LauncherProduct = "GuildBankWatchLauncher";
    public const string TocName = "GuildBankWatch.toc";
    public const int MaxFiles = 200;
    public const long MaxFileSize = 20L << 20;
    public const long MaxLauncherSize = 300L << 20;
    public const int MaxNotes = 10;
    public const int MaxNoteLength = 200;

    [GeneratedRegex(@"^[0-9]{1,4}(\.[0-9]{1,4}){0,3}$")]
    private static partial Regex VersionPattern();

    public static bool IsVersion(string? v) => v is not null && VersionPattern().IsMatch(v);

    /// <summary>Compares "2.2.10" and "2.2.9" as numbers, part by part.</summary>
    public static int CompareVersions(string a, string b)
    {
        var x = a.Split('.');
        var y = b.Split('.');
        for (var i = 0; i < Math.Max(x.Length, y.Length); i++)
        {
            var p = i < x.Length && int.TryParse(x[i], out var px) ? px : 0;
            var q = i < y.Length && int.TryParse(y[i], out var qy) ? qy : 0;
            if (p != q) return p.CompareTo(q);
        }
        return 0;
    }

    public static AddonManifest ParseAddon(byte[] payload)
    {
        AddonManifest? m;
        try
        {
            m = JsonSerializer.Deserialize(payload, CoreJson.Default.AddonManifest);
        }
        catch (JsonException e)
        {
            throw new LauncherException(ErrorKind.BadManifest, "addon manifest is not json", e);
        }
        if (m is null || m.Product != AddonProduct) throw Bad("not the Guild Bank Watch manifest");
        if (!IsVersion(m.Version)) throw Bad("bad version");
        if (m.Serial <= 0) throw Bad("bad serial");
        if (m.Files.Count == 0 || m.Files.Count > MaxFiles) throw Bad("bad file count");
        if (m.Notes.Count > MaxNotes || m.Notes.Any(n => n is null || n.Length > MaxNoteLength)) throw Bad("bad notes");

        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var f in m.Files)
        {
            f.Path = SafePath.Normalize(f.Path);
            if (!seen.Add(f.Path)) throw Bad("duplicate path " + f.Path);
            if (!Hashing.IsSha256Hex(f.Sha256)) throw Bad("bad hash for " + f.Path);
            if (f.Size < 0 || f.Size > MaxFileSize) throw Bad("bad size for " + f.Path);
        }
        if (!seen.Contains(TocName)) throw Bad("the manifest has no " + TocName);
        return m;
    }

    public static LauncherManifest ParseLauncher(byte[] payload)
    {
        LauncherManifest? m;
        try
        {
            m = JsonSerializer.Deserialize(payload, CoreJson.Default.LauncherManifest);
        }
        catch (JsonException e)
        {
            throw new LauncherException(ErrorKind.BadManifest, "launcher manifest is not json", e);
        }
        if (m is null || m.Product != LauncherProduct) throw Bad("not the launcher manifest");
        if (!IsVersion(m.Version)) throw Bad("bad launcher version");
        if (m.Serial <= 0) throw Bad("bad launcher serial");
        if (!Hashing.IsSha256Hex(m.Sha256)) throw Bad("bad launcher hash");
        if (m.Size <= 0 || m.Size > MaxLauncherSize) throw Bad("bad launcher size");
        return m;
    }

    /// <summary>A manifest older than one already seen on this PC is refused (an old version replayed).</summary>
    public static void RefuseRollback(long serial, long lastSeen)
    {
        if (serial < lastSeen)
            throw new LauncherException(ErrorKind.Rollback, $"serial {serial} is older than {lastSeen}");
    }

    private static LauncherException Bad(string why) => new(ErrorKind.BadManifest, why);
}
