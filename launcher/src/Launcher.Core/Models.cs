using System.Text.Json.Serialization;

namespace GuildBankWatch.Launcher.Core;

public sealed class SignedEnvelope
{
    [JsonPropertyName("format")] public int Format { get; set; }
    [JsonPropertyName("keyId")] public string? KeyId { get; set; }
    [JsonPropertyName("payload")] public string? Payload { get; set; }
    [JsonPropertyName("signature")] public string? Signature { get; set; }
}

/// <summary>One file of the addon, at its place inside the GuildBankWatch folder.</summary>
public sealed class AddonFile
{
    [JsonPropertyName("path")] public string Path { get; set; } = "";
    [JsonPropertyName("sha256")] public string Sha256 { get; set; } = "";
    [JsonPropertyName("size")] public long Size { get; set; }
}

/// <summary>The addon online: addon/latest.json. <see cref="Serial"/> only ever grows (no rollback).</summary>
public sealed class AddonManifest
{
    [JsonPropertyName("product")] public string Product { get; set; } = "";
    [JsonPropertyName("version")] public string Version { get; set; } = "";
    [JsonPropertyName("serial")] public long Serial { get; set; }
    [JsonPropertyName("published")] public long Published { get; set; }
    [JsonPropertyName("notes")] public List<string> Notes { get; set; } = new();
    [JsonPropertyName("files")] public List<AddonFile> Files { get; set; } = new();
}

/// <summary>The launcher online: launcher/latest.json.</summary>
public sealed class LauncherManifest
{
    [JsonPropertyName("product")] public string Product { get; set; } = "";
    [JsonPropertyName("version")] public string Version { get; set; } = "";
    [JsonPropertyName("serial")] public long Serial { get; set; }
    [JsonPropertyName("published")] public long Published { get; set; }
    [JsonPropertyName("sha256")] public string Sha256 { get; set; } = "";
    [JsonPropertyName("size")] public long Size { get; set; }
}

[JsonSourceGenerationOptions(WriteIndented = false, DefaultIgnoreCondition = JsonIgnoreCondition.Never)]
[JsonSerializable(typeof(SignedEnvelope))]
[JsonSerializable(typeof(AddonManifest))]
[JsonSerializable(typeof(LauncherManifest))]
public partial class CoreJson : JsonSerializerContext
{
}
