namespace GuildBankWatch.Launcher.Core;

/// <summary>
/// The launcher replaces its own exe: the new one is downloaded next to it and checked, the running one
/// is renamed (Windows allows renaming a running exe), the new one takes its name, then the caller starts
/// it. The ".old" file is deleted at the next start.
/// </summary>
public static class SelfUpdate
{
    public static string NewPath(string exe) => exe + ".new";
    public static string OldPath(string exe) => exe + ".old";

    public static void CleanLeftovers(string exe)
    {
        foreach (var path in new[] { OldPath(exe), NewPath(exe) })
        {
            try { if (File.Exists(path)) File.Delete(path); }
            catch (Exception) { /* still in use: removed at a later start */ }
        }
    }

    public static async Task ApplyAsync(UpdateServer server, LauncherManifest manifest, string exe, CancellationToken ct)
    {
        var next = NewPath(exe);
        var old = OldPath(exe);
        await server.DownloadAsync(manifest.Sha256, manifest.Size, next, null, ct).ConfigureAwait(false);
        if (Hashing.Sha256File(next) != manifest.Sha256)
            throw new LauncherException(ErrorKind.BadFile, "new launcher changed on disk");
        if (File.Exists(old)) File.Delete(old);
        File.Move(exe, old);
        try
        {
            File.Move(next, exe);
        }
        catch
        {
            File.Move(old, exe);
            throw;
        }
    }
}
