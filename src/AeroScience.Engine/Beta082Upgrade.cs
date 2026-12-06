using AeroScience.Missions;
using Microsoft.Data.Sqlite;

namespace AeroScience.Engine;

public static class Beta082Upgrade
{
    // Invocation requires the normal desktop mutex. Source and destination are
    // fixed by their installed profiles, including the source's chosen stores.
    public static void Adopt(ApplicationProfile target)
    {
        if (!target.Beta082) throw new InvalidOperationException("Upgrade requires the v0.8.2 tester profile.");
        Adopt(new ApplicationProfile(false, Beta081: true).Preferences(), target.Preferences());
    }

    internal static void Adopt(PreferenceStore source, PreferenceStore target)
    {
        target.ValidateDirectory(target.DirectoryPath);
        if (File.Exists(target.SettingsPath) || File.Exists(target.JournalPath) ||
            (Directory.Exists(target.DirectoryPath) && Directory.EnumerateFileSystemEntries(target.DirectoryPath)
                .Any(path => Path.GetFileName(path) != "Beta081Imports")))
            throw new IOException("The v0.8.2 profile must be fresh. Existing research will not be merged.");
        if (!File.Exists(source.SettingsPath) || File.Exists(source.JournalPath))
            throw new IOException("The v0.8.1 profile is missing or has an interrupted storage operation. Open v0.8.1 to recover it first.");
        var original = source.Load();
        if (!original.Initialized || !original.SetupCompleted)
            throw new IOException("The v0.8.1 profile has no completed storage setup.");
        var simulator = SimulatorPreferences.Effective(original.Simulator);
        StorageManager.RequireMissionDatabase(original.MissionDirectory);
        _ = StorageManager.LibraryId(original.ScienceLibraryDirectory);
        foreach (var folder in new[] { original.MissionDirectory, original.ScienceLibraryDirectory })
        {
            var path = Path.Combine(folder, "engine.lock");
            if (File.Exists(path) && (File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0)
                throw new IOException("A source archive has a linked lease file. Inspect its storage before copying.");
        }
        using var missionLease = StorageManager.Acquire(original.MissionDirectory);
        using var libraryLease = StorageManager.Acquire(original.ScienceLibraryDirectory);
        RequireSchema(Path.Combine(original.MissionDirectory, "missions.db"), MissionStore.CurrentSchemaVersion);
        RequireSchema(Path.Combine(original.ScienceLibraryDirectory, ScienceStore.RelativeDatabasePath), ScienceStore.CurrentSchemaVersion);
        var confined = new PreferenceStore(target.DirectoryPath, target.DirectoryPath);
        var directory = Path.Combine(target.DirectoryPath, "Beta081Imports", Guid.NewGuid().ToString("N"));
        var copy = ValidationArchiveCopy.Create(confined, original.MissionDirectory, original.ScienceLibraryDirectory, directory);
        new MissionStore(Path.Combine(copy.MissionDirectory, "missions.db")).Initialize();
        using (var library = new ScienceStore(copy.ScienceLibraryDirectory)) library.Initialize();
        // Publish settings last. An interrupted attempt retains its own copy and
        // can be retried with a different destination, without merging.
        target.Save(copy with
        {
            SetupCompleted = true, Simulator = simulator, Presentation = original.Presentation,
            SamplingIntervalMs = original.SamplingIntervalMs
        });
    }

    private static void RequireSchema(string database, int current)
    {
        if (!File.Exists(database) || (File.GetAttributes(database) & FileAttributes.ReparsePoint) != 0)
            throw new IOException("The source database is unavailable or linked. Reconnect the original storage first.");
        using var connection = new SqliteConnection(new SqliteConnectionStringBuilder
        {
            DataSource = database, Mode = SqliteOpenMode.ReadOnly, Pooling = false
        }.ToString());
        connection.Open();
        using var command = connection.CreateCommand();
        command.CommandText = "PRAGMA user_version";
        var schema = Convert.ToInt32(command.ExecuteScalar());
        if (schema is < 1 || schema > current) throw new IOException("Unsupported source database schema. Preserve the original archive.");
    }
}
