using System.Threading;
using System.Windows;
using GuildBankWatch.Launcher.Core;

namespace GuildBankWatch.Launcher.App;

public partial class App : Application
{
    private const string InstanceName = "ArbiTeam.GuildBankWatch.Launcher";
    private Mutex? _single;
    private EventWaitHandle? _showSignal;

    protected override void OnStartup(StartupEventArgs e)
    {
        // One launcher at a time: a second one brings the first window to the front, then quits.
        _single = new Mutex(true, InstanceName + ".Single", out var first);
        if (!first)
        {
            try { EventWaitHandle.OpenExisting(InstanceName + ".Show").Set(); } catch (Exception) { /* the first one is closing */ }
            Shutdown();
            return;
        }
        _showSignal = new EventWaitHandle(false, EventResetMode.AutoReset, InstanceName + ".Show");
        var listener = new Thread(() =>
        {
            while (_showSignal.WaitOne())
                Dispatcher.BeginInvoke(() => (MainWindow as MainWindow)?.BringToFront());
        }) { IsBackground = true, Name = "show-signal" };
        listener.Start();

        Log.FilePath = Settings.LogFile;
        Log.Write("lanceur " + Settings.Version + " démarré");
        DispatcherUnhandledException += (_, args) =>
        {
            Log.Write("erreur non prévue : " + args.Exception);
            args.Handled = true;
        };
        base.OnStartup(e);
        new MainWindow().Show();
    }

    protected override void OnExit(ExitEventArgs e)
    {
        try { _single?.ReleaseMutex(); } catch (Exception) { /* not owned */ }
        _single?.Dispose();
        _showSignal?.Dispose();
        base.OnExit(e);
    }
}
