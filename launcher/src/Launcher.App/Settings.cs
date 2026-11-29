using System.IO;
using System.Reflection;
using System.Text.Json;
using System.Text.Json.Serialization;
using GuildBankWatch.Launcher.Core;

namespace GuildBankWatch.Launcher.App;

/// <summary>Where the launcher talks to, which key it trusts, and the little it remembers on this PC.</summary>
internal static class Settings
{
    private const string ProductionServer = "https://guildbankwatch.ariis.workers.dev/";
    private const string PublisherKey = "BCDzzsaTrfTTofWLsMpbnCf4B9SOyfk9HAIz1f/BtlhkC5LrPmYgVHyB+7QjLzQXkgWbHEjXhpzSjZtYg6KX1oY=";

    public static Uri Server { get; private set; } = new(ProductionServer);
    public static byte[] PublicKey { get; private set; } = Convert.FromBase64String(PublisherKey);
    public static bool AllowLoopbackHttp { get; private set; }
    public static List<string>? DriveRoots { get; private set; }
    public static bool UseRegistry { get; private set; } = true;
    public static string Desktop { get; private set; } = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
    public static string DataDir { get; private set; } =
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "GuildBankWatch");

    public static string Version
    {
        get
        {
            var v = Assembly.GetExecutingAssembly().GetName().Version ?? new Version(1, 0, 0);
            return $"{v.Major}.{v.Minor}.{v.Build}";
        }
    }

    public static string LocalFile => Path.Combine(DataDir, "launcher.json");
    public static string LogFile => Path.Combine(DataDir, "launcher.log");

    static Settings()
    {
#if TESTHOOKS
        if (Env("GBW_TEST_SERVER") is { } server) { Server = new Uri(server); AllowLoopbackHttp = true; }
        if (Env("GBW_TEST_KEY") is { } key) PublicKey = Convert.FromBase64String(key);
        if (Env("GBW_TEST_ROOTS") is { } roots) { DriveRoots = roots.Split(';').ToList(); UseRegistry = false; }
        if (Env("GBW_TEST_DESKTOP") is { } desktop) Desktop = desktop;
        if (Env("GBW_TEST_DATA") is { } data) DataDir = data;
#endif
    }

#if TESTHOOKS
    private static string? Env(string name) => Environment.GetEnvironmentVariable(name) is { Length: > 0 } v ? v : null;
#endif

    /// <summary>The game folder chosen or found, the newest versions already seen (no rollback), the theme
    /// chosen for the addon window (null: never chosen, the addon's own) and whether the Thème tab was opened.</summary>
    public sealed class Local
    {
        [JsonPropertyName("gamePath")] public string? GamePath { get; set; }
        [JsonPropertyName("addonSerial")] public long AddonSerial { get; set; }
        [JsonPropertyName("launcherSerial")] public long LauncherSerial { get; set; }
        [JsonPropertyName("theme")] public string? Theme { get; set; }
        [JsonPropertyName("themeSeen")] public bool ThemeSeen { get; set; }

        public static Local Load()
        {
            try
            {
                if (File.Exists(LocalFile))
                    return JsonSerializer.Deserialize(File.ReadAllBytes(LocalFile), AppJson.Default.Local) ?? new Local();
            }
            catch (Exception e)
            {
                Log.Write("launcher.json illisible, repart à zéro : " + e.Message);
            }
            return new Local();
        }

        public void Save()
        {
            try
            {
                Directory.CreateDirectory(DataDir);
                var temp = LocalFile + ".tmp";
                File.WriteAllBytes(temp, JsonSerializer.SerializeToUtf8Bytes(this, AppJson.Default.Local));
                File.Move(temp, LocalFile, overwrite: true);
            }
            catch (Exception e)
            {
                Log.Write("launcher.json non écrit : " + e.Message);
            }
        }
    }
}

[JsonSourceGenerationOptions(WriteIndented = true)]
[JsonSerializable(typeof(Settings.Local))]
internal partial class AppJson : JsonSerializerContext
{
}
