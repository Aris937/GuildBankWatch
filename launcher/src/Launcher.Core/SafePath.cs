namespace GuildBankWatch.Launcher.Core;

/// <summary>
/// Every path read from a manifest goes through here: only a plain relative path of ordinary file names
/// is accepted, so nothing can be written outside the addon folder. (Adapted from another launcher by
/// the same author.)
/// </summary>
public static class SafePath
{
    public const int MaxRelativeLength = 200;
    public const int MaxSegmentLength = 100;

    private static readonly HashSet<string> ReservedNames = new(StringComparer.OrdinalIgnoreCase)
    {
        "CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$", "CLOCK$",
        "COM0", "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9",
        "LPT0", "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9",
        "COM¹", "COM²", "COM³", "LPT¹", "LPT²", "LPT³",
    };

    public static string Normalize(string? relative)
    {
        if (string.IsNullOrEmpty(relative)) throw Unsafe(relative, "empty");
        if (relative.Length > MaxRelativeLength) throw Unsafe(relative, "too long");
        var path = relative.Replace('\\', '/');
        if (path.StartsWith('/')) throw Unsafe(relative, "rooted");
        if (path.Length >= 2 && path[1] == ':') throw Unsafe(relative, "drive");
        if (Path.IsPathRooted(path)) throw Unsafe(relative, "rooted");

        var segments = path.Split('/');
        foreach (var segment in segments)
        {
            if (segment.Length == 0) throw Unsafe(relative, "empty segment");
            if (segment.Length > MaxSegmentLength) throw Unsafe(relative, "segment too long");
            if (segment == "." || segment == "..") throw Unsafe(relative, "dot segment");
            if (segment.EndsWith('.') || segment.EndsWith(' ') || segment.StartsWith(' '))
                throw Unsafe(relative, "trailing dot or space");
            foreach (var c in segment)
                if (c < 32 || c is '<' or '>' or ':' or '"' or '|' or '?' or '*' or '\u007F')
                    throw Unsafe(relative, "forbidden character");
            var stem = segment;
            var dot = stem.IndexOf('.');
            if (dot >= 0) stem = stem[..dot];
            if (ReservedNames.Contains(stem.TrimEnd())) throw Unsafe(relative, "reserved device name");
        }
        return string.Join('/', segments);
    }

    /// <summary>The full path of a manifest path under <paramref name="root"/>, proven to stay inside it.</summary>
    public static string Resolve(string root, string relative)
    {
        var normalized = Normalize(relative);
        var fullRoot = Path.GetFullPath(root);
        var rootWithSep = fullRoot.EndsWith(Path.DirectorySeparatorChar) ? fullRoot : fullRoot + Path.DirectorySeparatorChar;
        var full = Path.GetFullPath(Path.Combine(fullRoot, normalized.Replace('/', Path.DirectorySeparatorChar)));
        if (!full.StartsWith(rootWithSep, StringComparison.OrdinalIgnoreCase))
            throw Unsafe(relative, "escapes the addon folder");
        return full;
    }

    private static LauncherException Unsafe(string? path, string why) =>
        new(ErrorKind.UnsafePath, $"unsafe path '{path}': {why}");
}
