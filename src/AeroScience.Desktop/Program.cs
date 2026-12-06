using AeroScience.Engine;
using AeroScience.Missions;

namespace AeroScience.Desktop;

internal static class Program
{
    [STAThread]
    private static int Main(string[] args)
    {
        if (ScientificHdfWorker.IsCommand(args)) return ScientificHdfWorker.Run();
        ApplicationConfiguration.Initialize();
        var profile = ApplicationProfile.Current;
        try { WindowsPresentation.SetLocale(profile.Preferences().Presentation().Locale); }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException or System.Text.Json.JsonException or InvalidOperationException) { WindowsPresentation.SetLocale("en-US"); }
        var directory = profile.ConfigurationDirectory;
        using var instance = new Mutex(true, ApplicationProfile.DesktopMutex, out var created);
        if (!created) { MessageBox.Show(WindowsPresentation.Text("windows.program.aeroscienceIsAlreadyRunningCloseItBeforeInstallationOr"), "AeroScience"); return 1; }
        if (args is ["--adopt-beta081"] && profile.Beta082)
        {
            try { Beta082Upgrade.Adopt(profile); }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException or InvalidOperationException
                or System.Text.Json.JsonException or Microsoft.Data.Sqlite.SqliteException)
            {
                MessageBox.Show(error.Message, profile.Name, MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
        }
        if (args.Contains("--uninstall-toolbar"))
        {
            try
            {
                var path = profile.Preferences().Load().CommunityDirectory;
                if (path is not null && Directory.Exists(Path.Combine(path, profile.ToolbarPackage))
                    && MessageBox.Show(WindowsPresentation.Text("windows.program.removeTheAeroscienceMsfsToolbarTooOnlyAeroscienceWill", new Dictionary<string, object> { ["value1"] = Convert.ToString((path), System.Globalization.CultureInfo.InvariantCulture) ?? "" }), WindowsPresentation.Text("windows.program.uninstallAeroscience"), MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) == DialogResult.Yes)
                {
                    while (ToolbarInstaller.SimulatorRunning())
                        if (MessageBox.Show(WindowsPresentation.Text("windows.program.closeMsfsBeforeRemovingTheAeroscienceToolbarThenChoose"), WindowsPresentation.Text("windows.program.closeMsfs"), MessageBoxButtons.RetryCancel, MessageBoxIcon.Information) != DialogResult.Retry) return 0;
                    ToolbarInstaller.Remove(path, true);
                }
                return 0;
            }
            catch (Exception error) { MessageBox.Show(WindowsPresentation.Text("windows.program.toolbarRemovalDidNotCompleteExistingFilesWerePreserved", new Dictionary<string, object> { ["value1"] = Convert.ToString((error.Message), System.Globalization.CultureInfo.InvariantCulture) ?? "" }), WindowsPresentation.Text("windows.program.aeroscienceUninstall")); return 1; }
        }
        try { _ = profile.Preferences().Simulator(); }
        catch(Exception error) when(error is InvalidOperationException or System.Text.Json.JsonException or IOException or UnauthorizedAccessException)
        {
            MessageBox.Show(WindowsPresentation.Text("simulator.invalidSaved")+Environment.NewLine+Path.Combine(directory,"settings.json"),
                ApplicationProfile.Current.Name,MessageBoxButtons.OK,MessageBoxIcon.Error);
            return 1;
        }
        using var form = new MainForm(directory, args.Contains("--setup"));
        if (!ApplicationProfile.LocalDevelopment)
        {
            Application.Run(form);
            return 0;
        }
        using var closeSignal = new EventWaitHandle(false, EventResetMode.AutoReset,
            @"Local\AeroScience.Development.Close." + profile.Instance);
        RegisteredWaitHandle? closeWait = null;
        form.Shown += (_, _) =>
        {
            closeWait = ThreadPool.RegisterWaitForSingleObject(closeSignal, (_, _) =>
            {
                if (form.IsDisposed || !form.IsHandleCreated) return;
                try { form.BeginInvoke(form.Close); }
                catch (InvalidOperationException) { /* The form closed while the request was in flight. */ }
            }, null, Timeout.Infinite, executeOnlyOnce: false);
        };
        try { Application.Run(form); }
        finally { closeWait?.Unregister(null); }
        return 0;
    }
}
