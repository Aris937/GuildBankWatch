using System.Text;

namespace GuildBankWatch.Launcher.Core;

/// <summary>A small text log of what the launcher did (kept under 256 KB), joined to the logs zip.</summary>
public static class Log
{
    private const long MaxBytes = 256 * 1024;
    private static readonly object Gate = new();
    public static string? FilePath { get; set; }

    public static void Write(string message)
    {
        var path = FilePath;
        if (path is null) return;
        lock (Gate)
        {
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(path)!);
                var info = new FileInfo(path);
                if (info.Exists && info.Length > MaxBytes)
                {
                    var old = path + ".1";
                    File.Move(path, old, overwrite: true);
                }
                File.AppendAllText(path, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss ") + message + Environment.NewLine, Encoding.UTF8);
            }
            catch (Exception)
            {
                // a log that cannot be written must never stop the launcher
            }
        }
    }
}
