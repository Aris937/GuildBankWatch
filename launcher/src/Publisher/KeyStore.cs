using System.Security.Cryptography;
using System.Text;

namespace GuildBankWatch.Publisher;

/// <summary>
/// The private signing key lives only in the publisher's Windows profile, encrypted by Windows (DPAPI)
/// for the current user: copied to another account or PC, the file is useless. (Same idea as in another
/// launcher by the same author, with an ECDSA P-256 key.)
/// </summary>
internal static class KeyStore
{
    private static readonly byte[] Entropy = Encoding.UTF8.GetBytes("GuildBankWatch.PublishKey.v1");

    public static string Home => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".guildbankwatch");
    public static string KeyPath => Path.Combine(Home, "publish_key.dpapi");

    public static bool Exists => File.Exists(KeyPath);

    public static ECDsa Create()
    {
        if (Exists) throw new PublishException("une clé existe déjà : " + KeyPath);
        Directory.CreateDirectory(Home);
        var key = ECDsa.Create(ECCurve.NamedCurves.nistP256);
        Save(key.ExportECPrivateKey());
        return key;
    }

    public static ECDsa Load()
    {
        if (!Exists) throw new PublishException("pas de clé de publication : lance d'abord « GuildBankWatchPublisher keygen »");
        var raw = ProtectedData.Unprotect(File.ReadAllBytes(KeyPath), Entropy, DataProtectionScope.CurrentUser);
        try
        {
            var key = ECDsa.Create();
            key.ImportECPrivateKey(raw, out _);
            return key;
        }
        finally
        {
            CryptographicOperations.ZeroMemory(raw);
        }
    }

    /// <summary>A plain copy for a USB key: the only way to keep publishing after reinstalling Windows.</summary>
    public static void Backup(string file)
    {
        using var key = Load();
        var raw = key.ExportECPrivateKey();
        try
        {
            File.WriteAllText(file, "GuildBankWatch publish key v1\n" + Convert.ToBase64String(raw) + "\n");
        }
        finally
        {
            CryptographicOperations.ZeroMemory(raw);
        }
    }

    public static void Restore(string file)
    {
        if (Exists) throw new PublishException("une clé existe déjà : " + KeyPath);
        var lines = File.ReadAllLines(file);
        if (lines.Length < 2 || lines[0].Trim() != "GuildBankWatch publish key v1")
            throw new PublishException("ce fichier n'est pas une sauvegarde de clé");
        var raw = Convert.FromBase64String(lines[1].Trim());
        try
        {
            using var key = ECDsa.Create();
            key.ImportECPrivateKey(raw, out _);
            Directory.CreateDirectory(Home);
            Save(raw);
        }
        finally
        {
            CryptographicOperations.ZeroMemory(raw);
        }
    }

    private static void Save(byte[] raw)
    {
        var sealedKey = ProtectedData.Protect(raw, Entropy, DataProtectionScope.CurrentUser);
        CryptographicOperations.ZeroMemory(raw);
        var temp = KeyPath + ".tmp";
        File.WriteAllBytes(temp, sealedKey);
        File.Move(temp, KeyPath, overwrite: false);
    }
}

internal sealed class PublishException : Exception
{
    public PublishException(string message) : base(message) { }
}
