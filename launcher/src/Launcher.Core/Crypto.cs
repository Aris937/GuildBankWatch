using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace GuildBankWatch.Launcher.Core;

/// <summary>
/// ECDSA P-256 with SHA-256, built into Windows and .NET (no third-party library). Public keys travel as
/// the raw uncompressed point (65 bytes: 0x04, X, Y), signatures as r and s side by side (64 bytes), the
/// same forms the Cloudflare Worker reads with WebCrypto.
/// </summary>
public static class Signing
{
    public const int PublicKeySize = 65;
    public const int SignatureSize = 64;

    public static byte[] Sign(ECDsa key, byte[] message) =>
        key.SignData(message, HashAlgorithmName.SHA256, DSASignatureFormat.IeeeP1363FixedFieldConcatenation);

    public static bool Verify(byte[] publicKey, byte[] message, byte[] signature)
    {
        if (publicKey.Length != PublicKeySize || publicKey[0] != 0x04 || signature.Length != SignatureSize) return false;
        try
        {
            using var key = ECDsa.Create(new ECParameters
            {
                Curve = ECCurve.NamedCurves.nistP256,
                Q = new ECPoint { X = publicKey[1..33], Y = publicKey[33..65] },
            });
            return key.VerifyData(message, signature, HashAlgorithmName.SHA256,
                DSASignatureFormat.IeeeP1363FixedFieldConcatenation);
        }
        catch (CryptographicException)
        {
            return false;
        }
    }

    public static byte[] PublicKeyOf(ECDsa key)
    {
        var p = key.ExportParameters(false);
        var raw = new byte[PublicKeySize];
        raw[0] = 0x04;
        p.Q.X!.CopyTo(raw, 1);
        p.Q.Y!.CopyTo(raw, 33);
        return raw;
    }
}

/// <summary>
/// A signed file on the server (latest.json): the payload bytes, signed with a fixed domain prefix so a
/// signature made for an upload can never pass as a manifest.
/// </summary>
public static class Envelope
{
    public const int Format = 1;
    public const int MaxBytes = 1024 * 1024;
    private static readonly byte[] Domain = Encoding.UTF8.GetBytes("GuildBankWatch/manifest/v1\n");

    public static string KeyIdOf(byte[] publicKey) =>
        Convert.ToHexString(SHA256.HashData(publicKey), 0, 8).ToLowerInvariant();

    public static byte[] Seal(byte[] payload, ECDsa key)
    {
        var envelope = new SignedEnvelope
        {
            Format = Format,
            KeyId = KeyIdOf(Signing.PublicKeyOf(key)),
            Payload = Convert.ToBase64String(payload),
            Signature = Convert.ToBase64String(Signing.Sign(key, Concat(Domain, payload))),
        };
        return JsonSerializer.SerializeToUtf8Bytes(envelope, CoreJson.Default.SignedEnvelope);
    }

    /// <summary>The verified payload, or <see cref="ErrorKind.BadSignature"/>.</summary>
    public static byte[] Open(byte[] envelopeJson, byte[] publicKey)
    {
        if (envelopeJson.Length > MaxBytes) throw new LauncherException(ErrorKind.BadManifest, "envelope too large");
        SignedEnvelope? envelope;
        try
        {
            envelope = JsonSerializer.Deserialize(envelopeJson, CoreJson.Default.SignedEnvelope);
        }
        catch (JsonException e)
        {
            throw new LauncherException(ErrorKind.BadManifest, "envelope is not json", e);
        }
        if (envelope is null || envelope.Format != Format)
            throw new LauncherException(ErrorKind.BadManifest, "unknown envelope format");

        byte[] payload, signature;
        try
        {
            payload = Convert.FromBase64String(envelope.Payload ?? "");
            signature = Convert.FromBase64String(envelope.Signature ?? "");
        }
        catch (FormatException e)
        {
            throw new LauncherException(ErrorKind.BadSignature, "envelope encoding", e);
        }
        if (!Signing.Verify(publicKey, Concat(Domain, payload), signature))
            throw new LauncherException(ErrorKind.BadSignature, "the manifest is not signed with the publisher key");
        return payload;
    }

    public static byte[] Concat(byte[] a, byte[] b)
    {
        var result = new byte[a.Length + b.Length];
        Buffer.BlockCopy(a, 0, result, 0, a.Length);
        Buffer.BlockCopy(b, 0, result, a.Length, b.Length);
        return result;
    }
}

public static class Hashing
{
    public static string ToHex(byte[] hash) => Convert.ToHexString(hash).ToLowerInvariant();

    public static bool IsSha256Hex(string? s)
    {
        if (s is null || s.Length != 64) return false;
        foreach (var c in s)
            if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))) return false;
        return true;
    }

    public static string Sha256File(string path)
    {
        using var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 16, FileOptions.SequentialScan);
        return ToHex(SHA256.HashData(fs));
    }

    public static string Sha256(byte[] data) => ToHex(SHA256.HashData(data));
}
