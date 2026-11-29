namespace GuildBankWatch.Launcher.Core;

public enum ErrorKind
{
    Offline,
    ServerDown,
    NoRelease,
    BadManifest,
    BadSignature,
    Rollback,
    BadFile,
    UnsafePath,
    GameNotFound,
    AccessDenied,
    DiskFull,
    NotOurFolder,
    Unknown,
}

public sealed class LauncherException : Exception
{
    public ErrorKind Kind { get; }

    public LauncherException(ErrorKind kind, string message, Exception? inner = null) : base(message, inner)
    {
        Kind = kind;
    }

    /// <summary>What the player reads: short, in French, and says what to do.</summary>
    public string ForPlayer() => Kind switch
    {
        ErrorKind.Offline => "Pas de connexion au serveur. Vérifie ta connexion internet, puis réessaie.",
        ErrorKind.ServerDown => "Le serveur ne répond pas pour l'instant. Réessaie dans quelques minutes.",
        ErrorKind.NoRelease => "Aucune version n'est encore en ligne.",
        ErrorKind.BadManifest or ErrorKind.BadSignature or ErrorKind.Rollback or ErrorKind.UnsafePath =>
            "La version en ligne n'a pas passé les vérifications de sécurité. Rien n'a été installé.",
        ErrorKind.BadFile => "Un fichier téléchargé était abîmé. Rien n'a été changé, réessaie.",
        ErrorKind.GameNotFound => "Ce dossier n'est pas celui de World of Warcraft (_forever_).",
        ErrorKind.AccessDenied => "Windows refuse d'écrire dans le dossier du jeu. Ferme le jeu, puis réessaie.",
        ErrorKind.DiskFull => "Plus assez de place sur le disque du jeu.",
        ErrorKind.NotOurFolder => "Le dossier GuildBankWatch ne contient pas l'addon : rien n'a été supprimé.",
        _ => "Un problème est survenu. Réessaie, et envoie les logs si ça continue.",
    };
}

public static class ErrorMap
{
    public static LauncherException From(Exception e) => e switch
    {
        LauncherException le => le,
        HttpRequestException => new LauncherException(ErrorKind.Offline, e.Message, e),
        UnauthorizedAccessException => new LauncherException(ErrorKind.AccessDenied, e.Message, e),
        IOException io when (io.HResult & 0xFFFF) is 0x70 or 0x27 => new LauncherException(ErrorKind.DiskFull, e.Message, e),
        IOException io when (io.HResult & 0xFFFF) is 0x20 or 0x21 => new LauncherException(ErrorKind.AccessDenied, e.Message, e),
        _ => new LauncherException(ErrorKind.Unknown, e.Message, e),
    };
}
