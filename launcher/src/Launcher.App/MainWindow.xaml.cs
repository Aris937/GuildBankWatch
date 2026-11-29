using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Threading;
using GuildBankWatch.Launcher.Core;

namespace GuildBankWatch.Launcher.App;

public partial class MainWindow : Window
{
    private enum Action { None, Install, Retry, PickFolder }
    private enum View { Searching, NotFound, Checking, Offline, Install, Update, UpToDate, Busy }

    private readonly UpdateServer _server = new(Settings.Server, "GuildBankWatchLauncher/" + Settings.Version, Settings.AllowLoopbackHttp);
    private readonly AddonInstaller _installer = new();
    private readonly Settings.Local _local = Settings.Local.Load();
    private readonly DispatcherTimer _refresh = new() { Interval = TimeSpan.FromMinutes(10) };
    private readonly DispatcherTimer _toastTimer = new() { Interval = TimeSpan.FromSeconds(10) };

    private string? _game;
    private AddonManifest? _online;
    // the Thème tab: shown to the players who see the addon window (read from the addon's save)
    private bool _officer, _themeOpen;
    private string? _savesStamp;
    private string _themePick = ThemeAccess.Dore;
    private LauncherException? _onlineError;
    private DateTime _checkedAt;
    private bool _searching, _checking, _busy, _updatingLauncher;
    private Action _action;
    private View? _shown;

    public MainWindow()
    {
        InitializeComponent();
#if TESTHOOKS
        if (CapturePath is not null)
        {
            // captures for review: off screen, never takes the focus, closes itself
            ShowActivated = false;
            ShowInTaskbar = false;
            WindowStartupLocation = WindowStartupLocation.Manual;
            Left = -20000;
            Top = 0;
        }
#endif
        VersionText.Text = "Lanceur " + Settings.Version;
        SourceInitialized += (_, _) => RoundCorners();
        Loaded += async (_, _) => await StartAsync();
        Closed += (_, _) => _server.Dispose();
        _refresh.Tick += async (_, _) => await RefreshAsync();
        _toastTimer.Tick += (_, _) => { _toastTimer.Stop(); Fade(FooterToast, 0, 400); };
        Activated += async (_, _) =>
        {
            // back to the window after a while: check again, quietly
            if (!_busy && _online is not null && DateTime.Now - _checkedAt > TimeSpan.FromMinutes(2)) await RefreshAsync();
            // the game may have written its save meanwhile (a logout, a /reload)
            else await CheckOfficerAsync();
        };
        Render();
    }

    // ------------------------------------------------------------------ start, checks

    private async Task StartAsync()
    {
        if (Environment.ProcessPath is { } exe) SelfUpdate.CleanLeftovers(exe);
        await LocateGameAsync();
        EnsureTheme();
        await CheckOfficerAsync();
        await CheckOnlineAsync(quiet: false);
        _refresh.Start();
        await CheckLauncherAsync();
#if TESTHOOKS
        if (CapturePath is { } capture) await CaptureAsync(capture);
#endif
    }

#if TESTHOOKS
    private static string? CapturePath => Environment.GetEnvironmentVariable("GBW_TEST_CAPTURE") is { Length: > 0 } v ? v : null;
    private static string? TestAction => Environment.GetEnvironmentVariable("GBW_TEST_ACTION");

    private async Task CaptureAsync(string path)
    {
        switch (TestAction)
        {
            case "install": await InstallAsync(); break;
            case "uninstall-dialog": Uninstall_Click(this, new RoutedEventArgs()); break;
            case "logs":
                if (_game is not null)
                {
                    var result = await Task.Run(() => LogsCollector.Collect(_game, Settings.Desktop, Settings.Version, Settings.LogFile));
                    FooterMessage("Logs prêts sur ton bureau : " + LogsCollector.ZipName, "Ok");
                    if (!result.HasSave)
                        SetMessage("Aucune sauvegarde de l'addon trouvée : en jeu, tape /reload, puis clique à nouveau sur Logs.", "Warn");
                }
                break;
            case "busy":
                if (_online is not null) { _busy = true; ShowBusy(true, _online); SetProgress(0.64); }
                break;
            case "theme":
                Theme_Click(this, new RoutedEventArgs());
                break;
            case "theme-chosen":
                Theme_Click(this, new RoutedEventArgs());
                ApplyTheme_Click(this, new RoutedEventArgs());
                break;
        }
        await Task.Delay(900);
        UpdateLayout();
        var bitmap = new System.Windows.Media.Imaging.RenderTargetBitmap(
            (int)(Frame.ActualWidth * 2), (int)(Frame.ActualHeight * 2), 192, 192, PixelFormats.Pbgra32);
        bitmap.Render(Frame);
        var encoder = new System.Windows.Media.Imaging.PngBitmapEncoder();
        encoder.Frames.Add(System.Windows.Media.Imaging.BitmapFrame.Create(bitmap));
        using (var file = File.Create(path)) encoder.Save(file);
        Close();
    }
#endif

    private async Task RefreshAsync()
    {
        if (_busy || _searching) return;
        await CheckOfficerAsync();
        await CheckOnlineAsync(quiet: true);
        await CheckLauncherAsync();
    }

    /// <summary>Reads the addon's saves again when they changed: does a character of this PC see the addon window?</summary>
    private async Task CheckOfficerAsync()
    {
        var game = _game;
        if (game is null)
        {
            _officer = false;
            _savesStamp = null;
            Render();
            return;
        }
        string stamp;
        try { stamp = ThemeAccess.SavesStamp(game); }
        catch (Exception) { return; }
        if (stamp == _savesStamp) return;
        _savesStamp = stamp;
        var officer = await Task.Run(() => ThemeAccess.SeesAddon(game));
        if (officer != _officer) Log.Write(officer ? "onglet Thème : la sauvegarde dit officier" : "onglet Thème : caché");
        _officer = officer;
        Render();
    }

    /// <summary>The addon's ThemeChoice.lua says the theme chosen here (an install brings back the default one).</summary>
    private void EnsureTheme()
    {
        if (_game is null || !ThemeAccess.IsKnown(_local.Theme)) return;
        try
        {
            if (ThemeAccess.Ensure(_game, _local.Theme)) Log.Write("thème remis dans l'addon : " + _local.Theme);
        }
        catch (Exception e)
        {
            Log.Write("thème non écrit : " + ErrorMap.From(e).Message);
        }
    }

    private async Task LocateGameAsync()
    {
        if (GameLocator.IsForever(_local.GamePath))
        {
            _game = _local.GamePath;
            return;
        }
        _searching = true;
        Render();
        string? found = null;
        try
        {
            found = await Task.Run(() => GameLocator.Find(Settings.DriveRoots, Settings.UseRegistry));
        }
        catch (Exception e)
        {
            Log.Write("recherche du jeu : " + e.Message);
        }
        _searching = false;
        if (found is not null)
        {
            _game = found;
            _local.GamePath = found;
            _local.Save();
            Log.Write("jeu trouvé : " + found);
        }
        else
        {
            Log.Write("jeu introuvable");
        }
        Render();
    }

    private async Task CheckOnlineAsync(bool quiet)
    {
        if (!quiet)
        {
            _checking = true;
            Render();
        }
        try
        {
            var manifest = await _server.GetAddonAsync(Settings.PublicKey, CancellationToken.None);
            ManifestRules.RefuseRollback(manifest.Serial, _local.AddonSerial);
            if (manifest.Serial > _local.AddonSerial)
            {
                _local.AddonSerial = manifest.Serial;
                _local.Save();
            }
            if (_online is null || _online.Serial != manifest.Serial) Log.Write("version en ligne : " + manifest.Version);
            _online = manifest;
            _onlineError = null;
            _checkedAt = DateTime.Now;
        }
        catch (Exception e)
        {
            var error = ErrorMap.From(e);
            Log.Write("vérification en ligne : " + error.Kind + " " + error.Message);
            _onlineError = error;
            if (!quiet) _online = null;          // a quiet check keeps what was already known
        }
        _checking = false;
        Render();
    }

    /// <summary>A newer launcher online: replace this exe and restart, between two actions only.</summary>
    private async Task CheckLauncherAsync()
    {
        var exe = Environment.ProcessPath;
        if (_busy || _updatingLauncher || exe is null
            || !string.Equals(Path.GetFileNameWithoutExtension(exe), "GuildBankWatchLauncher", StringComparison.OrdinalIgnoreCase))
            return;
        try
        {
            var manifest = await _server.GetLauncherAsync(Settings.PublicKey, CancellationToken.None);
            ManifestRules.RefuseRollback(manifest.Serial, _local.LauncherSerial);
            if (manifest.Serial > _local.LauncherSerial)
            {
                _local.LauncherSerial = manifest.Serial;
                _local.Save();
            }
            if (ManifestRules.CompareVersions(manifest.Version, Settings.Version) <= 0 || _busy) return;

            _updatingLauncher = true;
            VersionText.Text = "Mise à jour du lanceur";
            SetActionsEnabled(false);
            await SelfUpdate.ApplyAsync(_server, manifest, exe, CancellationToken.None);
            Log.Write("lanceur mis à jour vers " + manifest.Version + ", redémarrage");
            Process.Start(new ProcessStartInfo(exe) { UseShellExecute = false });
            Application.Current.Shutdown();
        }
        catch (Exception e)
        {
            var error = ErrorMap.From(e);
            if (error.Kind != ErrorKind.NoRelease && error.Kind != ErrorKind.Offline)
                Log.Write("mise à jour du lanceur : " + error.Kind + " " + error.Message);
            _updatingLauncher = false;
            VersionText.Text = "Lanceur " + Settings.Version;
            SetActionsEnabled(true);
        }
    }

    // ------------------------------------------------------------------ what the window shows

    private void Render()
    {
        if (_busy) return;
        var installed = _game is null ? null : AddonInstaller.InstalledVersion(_game);
        string title, subA = "", subB = "";
        View view;
        _action = Action.None;

        if (_searching)
        {
            view = View.Searching;
            title = "Recherche du jeu";
            subA = "Le lanceur cherche World of Warcraft sur ce PC.";
        }
        else if (_game is null)
        {
            view = View.NotFound;
            title = "Jeu introuvable";
            subA = "Le lanceur a cherché sur tous tes disques.";
            _action = Action.PickFolder;
        }
        else if (_online is null && _checking)
        {
            view = View.Checking;
            title = "Vérification en ligne";
            subA = installed is null ? "" : "Installée : " + installed;
        }
        else if (_online is null)
        {
            view = View.Offline;
            title = installed is null ? "Serveur injoignable" : "Addon installé";
            subA = installed is null ? "" : "Version " + installed;
            _action = Action.Retry;
        }
        else if (installed is null)
        {
            view = View.Install;
            title = "Prêt à installer";
            subA = "Version " + _online.Version;
            _action = Action.Install;
        }
        else if (installed == "?" || ManifestRules.CompareVersions(installed, _online.Version) < 0)
        {
            view = View.Update;
            title = "Mise à jour disponible";
            subA = "Installée : " + installed;
            subB = "En ligne : " + _online.Version;
            _action = Action.Install;
        }
        else
        {
            view = View.UpToDate;
            title = "Addon à jour";
            subA = "Version " + installed;
            subB = "Vérifié à " + _checkedAt.ToString("HH:mm");
        }

        TitleText.Text = title;
        SubA.Text = subA;
        SubB.Text = subB;
        SubB.Visibility = subB.Length > 0 ? Visibility.Visible : Visibility.Collapsed;

        Primary.Visibility = _action != Action.None ? Visibility.Visible : Visibility.Collapsed;
        Primary.Content = _action switch
        {
            Action.Install => view == View.Update ? "Mettre à jour" : "Installer",
            Action.Retry => "Réessayer",
            Action.PickFolder => "Choisir le dossier",
            _ => "",
        };
        DonePill.Visibility = view == View.UpToDate ? Visibility.Visible : Visibility.Collapsed;
        var waiting = view is View.Searching or View.Checking;
        ProgressPanel.Visibility = waiting ? Visibility.Visible : Visibility.Collapsed;
        if (waiting)
        {
            ProgressLabel.Text = view == View.Searching ? "Recherche" : "Vérification";
            ProgressPercent.Text = "";
            SetIndeterminate(true);
        }
        else
        {
            SetIndeterminate(false);
        }

        // the game folder
        if (_game is not null)
        {
            PathLabel.Text = "Jeu trouvé";
            PathLabel.Foreground = (Brush)FindResource("Muted");
            PathText.Text = _game;
            PathText.ToolTip = _game;
            ChangeButton.Visibility = Visibility.Visible;
        }
        else
        {
            PathLabel.Text = _searching ? "Recherche en cours" : "Aucun dossier World of Warcraft trouvé sur ce PC.";
            PathLabel.Foreground = (Brush)FindResource(_searching ? "Muted" : "Warn");
            PathText.Text = "";
            PathText.ToolTip = null;
            ChangeButton.Visibility = Visibility.Collapsed;      // the big button already picks the folder
        }

        // notes of the version online, or the help to find the folder
        if (view == View.NotFound)
        {
            NotesTitle.Text = "Le bon dossier";
            NotesList.ItemsSource = new[]
            {
                "Choisis le dossier _forever_ de World of Warcraft : celui qui contient le dossier Interface.",
                @"Par exemple : C:\Program Files (x86)\World of Warcraft\_forever_",
            };
            NotesPanel.Visibility = Visibility.Visible;
        }
        else if (_online is not null && _online.Notes.Count > 0 && view is not (View.Searching or View.Checking))
        {
            NotesTitle.Text = "Nouveautés de la " + _online.Version;
            NotesList.ItemsSource = _online.Notes;
            NotesPanel.Visibility = Visibility.Visible;
        }
        else
        {
            NotesPanel.Visibility = Visibility.Collapsed;
        }

        if (view == View.Offline && _onlineError is not null) SetMessage(_onlineError.ForPlayer(), "Warn");
        else if (_shown == View.Offline && view != View.Offline) ClearMessage();

        NotesLine.Visibility = NotesPanel.Visibility;
        LogsButton.Visibility = _game is not null ? Visibility.Visible : Visibility.Collapsed;
        UninstallButton.Visibility = installed is not null ? Visibility.Visible : Visibility.Collapsed;
        // the Thème tab, for the players who see the addon window; its red dot until it is opened once
        ThemeSlot.Visibility = _officer ? Visibility.Visible : Visibility.Collapsed;
        ThemeDot.Visibility = _local.ThemeSeen ? Visibility.Collapsed : Visibility.Visible;
        if (!_officer && _themeOpen) ShowTheme(false);
        SetActionsEnabled(!_updatingLauncher);

        if (_shown != view) Fade(Body, 1, 180, from: 0.35);
        _shown = view;
    }

    private void ShowBusy(bool updating, AddonManifest manifest)
    {
        TitleText.Text = updating ? "Mise à jour en cours" : "Installation en cours";
        SubA.Text = "Version " + manifest.Version;
        SubB.Text = manifest.Files.Count + " fichiers";
        SubB.Visibility = Visibility.Visible;
        Primary.Visibility = Visibility.Collapsed;
        DonePill.Visibility = Visibility.Collapsed;
        ProgressPanel.Visibility = Visibility.Visible;
        ProgressLabel.Text = "Téléchargement";
        SetIndeterminate(false);
        SetProgress(0);
        SetActionsEnabled(false);
        if (_shown != View.Busy) Fade(Body, 1, 180, from: 0.35);
        _shown = View.Busy;
    }

    private void SetProgress(double p)
    {
        p = Math.Clamp(p, 0, 1);
        ProgressPercent.Text = (int)Math.Round(p * 100) + " %";
        var width = Math.Max(0, Track.ActualWidth - 2) * p;
        Fill.BeginAnimation(WidthProperty, new DoubleAnimation(width, TimeSpan.FromMilliseconds(160)) { EasingFunction = new QuadraticEase() });
    }

    private void SetIndeterminate(bool on)
    {
        if (on)
        {
            Fill.BeginAnimation(WidthProperty, null);
            Fill.Width = 0;
            if (Runner.Visibility == Visibility.Visible) return;
            Runner.Visibility = Visibility.Visible;
            var run = new DoubleAnimation(-64, 220, TimeSpan.FromSeconds(1.3))
            {
                RepeatBehavior = RepeatBehavior.Forever,
                EasingFunction = new SineEase { EasingMode = EasingMode.EaseInOut },
            };
            RunnerMove.BeginAnimation(TranslateTransform.XProperty, run);
        }
        else if (Runner.Visibility == Visibility.Visible)
        {
            RunnerMove.BeginAnimation(TranslateTransform.XProperty, null);
            Runner.Visibility = Visibility.Collapsed;
        }
    }

    private void SetActionsEnabled(bool on)
    {
        Primary.IsEnabled = on;
        ChangeButton.IsEnabled = on && !_busy;
        LogsButton.IsEnabled = on && !_busy;
        UninstallButton.IsEnabled = on && !_busy;
        ThemeButton.IsEnabled = on && !_busy;
        ApplyTheme.IsEnabled = on && !_busy;
    }

    private void SetMessage(string text, string brush)
    {
        MessageText.Text = text;
        MessageText.Foreground = (Brush)FindResource(brush);
        if (MessageText.Visibility != Visibility.Visible)
        {
            MessageText.Visibility = Visibility.Visible;
            Fade(MessageText, 1, 220, from: 0);
        }
    }

    private void ClearMessage() => MessageText.Visibility = Visibility.Collapsed;

    private void FooterMessage(string text, string brush)
    {
        var b = (Brush)FindResource(brush);
        FooterToastText.Text = text;
        FooterToastText.Foreground = b;
        FooterToastIcon.Stroke = b;
        FooterToastIcon.Visibility = brush == "Ok" ? Visibility.Visible : Visibility.Collapsed;
        Fade(FooterToast, 1, 220, from: 0);
        _toastTimer.Stop();
        _toastTimer.Start();
    }

    private static void Fade(UIElement element, double to, int ms, double? from = null)
    {
        var animation = new DoubleAnimation(to, TimeSpan.FromMilliseconds(ms)) { EasingFunction = new QuadraticEase() };
        if (from is { } f) animation.From = f;
        element.BeginAnimation(OpacityProperty, animation);
    }

    // ------------------------------------------------------------------ buttons

    private async void Primary_Click(object sender, RoutedEventArgs e)
    {
        switch (_action)
        {
            case Action.Install: await InstallAsync(); break;
            case Action.Retry: ClearMessage(); await CheckOnlineAsync(quiet: false); break;
            case Action.PickFolder: await PickFolderAsync(); break;
        }
    }

    private async Task InstallAsync()
    {
        if (_game is null || _online is null || _busy) return;
        var game = _game;
        var manifest = _online;
        var installed = AddonInstaller.InstalledVersion(game);
        var updating = installed is not null;
        var before = AddonInstaller.InstalledFiles(game);
        ClearMessage();
        _busy = true;
        ShowBusy(updating, manifest);
        try
        {
            var progress = new Progress<double>(SetProgress);
            await _installer.InstallAsync(game, manifest, _server, progress, CancellationToken.None);
            EnsureTheme();
            var after = new HashSet<string>(manifest.Files.Select(f => f.Path), StringComparer.OrdinalIgnoreCase);
            var sameFiles = before.SetEquals(after);
            Log.Write((updating ? "mis à jour de " + installed + " vers " : "installé ") + manifest.Version);
            SetMessage(!updating
                ? "Installé. Si le jeu est ouvert, relance-le pour charger l'addon."
                : sameFiles
                    ? "Mis à jour. Si le jeu est ouvert, tape /reload."
                    : "Mis à jour. Si le jeu est ouvert, relance-le pour charger la nouvelle version.", "Ok");
        }
        catch (Exception ex)
        {
            var error = ErrorMap.From(ex);
            Log.Write("installation : " + error.Kind + " " + error.Message);
            SetMessage(error.ForPlayer(), "Bad");
        }
        finally
        {
            _busy = false;
            Render();
        }
    }

    private async Task PickFolderAsync()
    {
        var dialog = new Microsoft.Win32.OpenFolderDialog
        {
            Title = "Choisis le dossier _forever_ de World of Warcraft",
            Multiselect = false,
        };
        if (_game is not null) dialog.InitialDirectory = _game;
        if (dialog.ShowDialog(this) != true) return;
        var forever = GameLocator.FromPicked(dialog.FolderName);
        if (forever is null)
        {
            SetMessage(new LauncherException(ErrorKind.GameNotFound, "").ForPlayer(), "Bad");
            return;
        }
        ClearMessage();
        _game = forever;
        _local.GamePath = forever;
        _local.Save();
        Log.Write("dossier du jeu choisi : " + forever);
        if (_online is null) await CheckOnlineAsync(quiet: false);
        else Render();
    }

    private async void Change_Click(object sender, RoutedEventArgs e) => await PickFolderAsync();

    private async void Logs_Click(object sender, RoutedEventArgs e)
    {
        if (_game is null) return;
        var game = _game;
        LogsButton.IsEnabled = false;
        try
        {
            var result = await Task.Run(() => LogsCollector.Collect(game, Settings.Desktop, Settings.Version, Settings.LogFile));
            Log.Write("logs préparés : " + result.ZipPath);
            FooterMessage("Logs prêts sur ton bureau : " + LogsCollector.ZipName, "Ok");
            if (!result.HasSave)
                SetMessage("Aucune sauvegarde de l'addon trouvée : en jeu, tape /reload, puis clique à nouveau sur Logs.", "Warn");
            Process.Start(new ProcessStartInfo("explorer.exe", "/select,\"" + result.ZipPath + "\"") { UseShellExecute = true });
        }
        catch (Exception ex)
        {
            var error = ErrorMap.From(ex);
            Log.Write("logs : " + error.Kind + " " + error.Message);
            FooterMessage("Les logs n'ont pas pu être préparés.", "Bad");
        }
        finally
        {
            LogsButton.IsEnabled = !_busy;
        }
    }

    private void Uninstall_Click(object sender, RoutedEventArgs e)
    {
        Overlay.Visibility = Visibility.Visible;
        Fade(Overlay, 1, 160, from: 0);
    }

    private void CancelUninstall_Click(object sender, RoutedEventArgs e) => Overlay.Visibility = Visibility.Collapsed;

    private void ConfirmUninstall_Click(object sender, RoutedEventArgs e)
    {
        Overlay.Visibility = Visibility.Collapsed;
        if (_game is null) return;
        try
        {
            _installer.Uninstall(_game);
            Log.Write("addon désinstallé (corbeille)");
            SetMessage("Addon désinstallé : son dossier est dans la corbeille. Ton historique est gardé.", "Ok");
        }
        catch (Exception ex)
        {
            var error = ErrorMap.From(ex);
            Log.Write("désinstallation : " + error.Kind + " " + error.Message);
            SetMessage(error.ForPlayer(), "Bad");
        }
        Render();
    }

    // ------------------------------------------------------------------ the Thème page

    private void Theme_Click(object sender, RoutedEventArgs e)
    {
        if (_themeOpen) { ShowTheme(false); return; }
        if (!_local.ThemeSeen)
        {
            _local.ThemeSeen = true;
            _local.Save();
        }
        _themePick = ThemeAccess.Dore;
        RenderTheme();
        ShowTheme(true);
    }

    private void ThemeBack_Click(object sender, RoutedEventArgs e) => ShowTheme(false);

    private void CardDore_Click(object sender, RoutedEventArgs e) { _themePick = ThemeAccess.Dore; RenderTheme(); }

    private void CardSimple_Click(object sender, RoutedEventArgs e) { _themePick = ThemeAccess.Simple; RenderTheme(); }

    /// <summary>The theme in use: the one chosen here, else the one the installed addon says.</summary>
    private string ThemeInUseNow() =>
        ThemeAccess.IsKnown(_local.Theme) ? _local.Theme! : (_game is null ? null : ThemeAccess.Read(_game)) ?? ThemeAccess.Simple;

    private static string ThemeName(string theme) => theme == ThemeAccess.Dore ? "Doré" : "Simple";

    private void RenderTheme()
    {
        var used = ThemeInUseNow();
        var gold = (Brush)FindResource("Gold");
        var plain = new SolidColorBrush(Color.FromRgb(0xF4, 0xF1, 0xE8));
        CardDore.Tag = _themePick == ThemeAccess.Dore ? "on" : null;
        CardSimple.Tag = _themePick == ThemeAccess.Simple ? "on" : null;
        DoreName.Foreground = _themePick == ThemeAccess.Dore ? gold : plain;
        SimpleName.Foreground = _themePick == ThemeAccess.Simple ? gold : plain;
        UsedDore.Visibility = used == ThemeAccess.Dore ? Visibility.Visible : Visibility.Collapsed;
        UsedSimple.Visibility = used == ThemeAccess.Simple ? Visibility.Visible : Visibility.Collapsed;
        var already = _themePick == used;
        ApplyTheme.Content = "Utiliser " + ThemeName(_themePick);
        ApplyTheme.Visibility = already ? Visibility.Collapsed : Visibility.Visible;
        ThemeInUse.Visibility = already ? Visibility.Visible : Visibility.Collapsed;
    }

    private void ShowTheme(bool on)
    {
        _themeOpen = on;
        ThemePage.Visibility = on ? Visibility.Visible : Visibility.Collapsed;
        Body.Visibility = on ? Visibility.Collapsed : Visibility.Visible;
        ThemeButton.Tag = on ? "on" : null;
        ThemeDot.Visibility = _local.ThemeSeen ? Visibility.Collapsed : Visibility.Visible;
        if (on)
        {
            ThemeNote.Visibility = Visibility.Collapsed;
            Fade(ThemePage, 1, 180, from: 0.35);
        }
        else
        {
            Fade(Body, 1, 180, from: 0.35);
        }
    }

    private void ApplyTheme_Click(object sender, RoutedEventArgs e)
    {
        var theme = _themePick;
        bool written;
        try
        {
            written = _game is not null && ThemeAccess.Write(_game, theme);
        }
        catch (Exception ex)
        {
            var error = ErrorMap.From(ex);
            Log.Write("thème : " + error.Kind + " " + error.Message);
            ShowTheme(false);
            SetMessage(error.ForPlayer(), "Bad");
            return;
        }
        _local.Theme = theme;
        _local.Save();
        Log.Write("thème choisi : " + theme + (written ? "" : " (écrit à l'installation de l'addon)"));
        ShowTheme(false);
        ThemeNoteText.Text = written
            ? "Thème " + ThemeName(theme) + " choisi. En jeu, tape /reload pour le voir."
            : "Thème " + ThemeName(theme) + " choisi : il sera en place à l'installation de l'addon.";
        ThemeNote.Visibility = Visibility.Visible;
        Fade(ThemeNote, 1, 220, from: 0);
    }

    private void Minimize_Click(object sender, RoutedEventArgs e) => WindowState = WindowState.Minimized;

    private void Close_Click(object sender, RoutedEventArgs e) => Close();

    protected override void OnKeyDown(System.Windows.Input.KeyEventArgs e)
    {
        if (e.Key == System.Windows.Input.Key.Escape && Overlay.Visibility == Visibility.Visible)
        {
            Overlay.Visibility = Visibility.Collapsed;
            e.Handled = true;
        }
        else if (e.Key == System.Windows.Input.Key.Escape && _themeOpen)
        {
            ShowTheme(false);
            e.Handled = true;
        }
        base.OnKeyDown(e);
    }

    public void BringToFront()
    {
        if (WindowState == WindowState.Minimized) WindowState = WindowState.Normal;
        Activate();
        Topmost = true;
        Topmost = false;
        Focus();
    }

    // ------------------------------------------------------------------ Windows 11 rounded corners

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int size);

    private void RoundCorners()
    {
        if (Environment.OSVersion.Version.Build < 22000) return;
        try
        {
            var preference = 2;          // DWMWCP_ROUND
            DwmSetWindowAttribute(new WindowInteropHelper(this).Handle, 33, ref preference, sizeof(int));
            Frame.CornerRadius = new CornerRadius(8);
        }
        catch (Exception)
        {
            // square corners on an older Windows
        }
    }
}
