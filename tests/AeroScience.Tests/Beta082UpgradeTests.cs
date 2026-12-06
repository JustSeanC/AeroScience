using AeroScience.Engine;
using AeroScience.Missions;
using AeroScience.Shared;
using Microsoft.Data.Sqlite;
using Xunit;

namespace AeroScience.Tests;

public sealed class Beta082UpgradeTests : IDisposable
{
    private readonly string root = Path.Combine(Path.GetTempPath(), "beta082-" + Guid.NewGuid().ToString("N"));

    [Fact]
    public void TesterIdentityIsDistinctAndKeepsTheSharedDesktopMutex()
    {
        var old = new ApplicationProfile(false, Beta081: true);
        var current = new ApplicationProfile(false, Beta082: true);
        Assert.Equal("0.8.2-beta.1", current.TesterVersion);
        Assert.Equal("AeroScience.Beta.0_8_2.Session", current.SessionCookieName);
        Assert.Equal("AeroScienceBetaV082", current.ToolbarFolder);
        Assert.True(current.SupportsCustomBetaStorage);
        Assert.NotEqual(old.ConfigurationDirectory, current.ConfigurationDirectory);
        Assert.NotEqual(old.ToolbarPackage, current.ToolbarPackage);
        Assert.NotEqual(old.Port, current.Port);
        Assert.Equal(@"Local\AeroScience.Desktop", ApplicationProfile.DesktopMutex);
    }

    [Fact]
    public async Task UpdatePolicyUsesTheCurrentBetaIdentityAndDisablesAutomaticUpdates()
    {
        var profile = new ApplicationProfile(false, Beta082: true);
        var result = await new ApplicationUpdates(root, profile: profile).Check(force: true);
        Assert.Equal(profile.TesterVersion, result.CurrentVersion);
        Assert.StartsWith(profile.Name, result.Message);
        Assert.Null(result.Available);
    }

    [Fact]
    public void CopiesPopulatedCustomStoresAndPreservesSimulatorWithoutMerging()
    {
        var source = CreateSource();
        var original = source.Load();
        var target = new PreferenceStore(Path.Combine(root, "Beta082"));
        var store = new MissionStore(Path.Combine(original.MissionDirectory, "missions.db"));
        var id = store.Create("Upgrade fixture", null, DateTimeOffset.UtcNow);
        store.Finish(id, MissionStatus.Completed, DateTimeOffset.UtcNow, "Fixture");
        // Reproduce an interrupted attempt before settings were committed.
        Directory.CreateDirectory(Path.Combine(target.DirectoryPath, "Beta081Imports", "interrupted.partial"));

        Beta082Upgrade.Adopt(source, target);

        var adopted = new PreferenceStore(target.DirectoryPath).Load();
        Assert.True(adopted.Initialized && adopted.SetupCompleted);
        Assert.Equal(original.Simulator, adopted.Simulator);
        Assert.Equal(original, source.Load());
        Assert.NotEqual(original.MissionDirectory, adopted.MissionDirectory);
        Assert.NotEqual(original.ScienceLibraryDirectory, adopted.ScienceLibraryDirectory);
        Assert.Equal(store.Detail(id)!.Mission, new MissionStore(Path.Combine(adopted.MissionDirectory, "missions.db")).Detail(id)!.Mission);
        Assert.Equal(StorageManager.LibraryId(original.ScienceLibraryDirectory), StorageManager.LibraryId(adopted.ScienceLibraryDirectory));
        Assert.Throws<IOException>(() => Beta082Upgrade.Adopt(source, target));
    }

    [Fact]
    public void RefusesFutureSchemaWithoutSelectingOrCreatingAnArchive()
    {
        var source = CreateSource();
        var target = new PreferenceStore(Path.Combine(root, "Beta082"));
        var database = Path.Combine(source.Load().MissionDirectory, "missions.db");
        using (var connection = new SqliteConnection($"Data Source={database};Pooling=False"))
        {
            connection.Open();
            using var command = connection.CreateCommand();
            command.CommandText = "PRAGMA user_version=999";
            command.ExecuteNonQuery();
        }
        Assert.Throws<IOException>(() => Beta082Upgrade.Adopt(source, target));
        Assert.False(Directory.Exists(target.DirectoryPath));
    }

    private PreferenceStore CreateSource()
    {
        var source = new PreferenceStore(Path.Combine(root, "Beta081"));
        var missions = Path.Combine(root, "CustomMissions");
        var library = Path.Combine(root, "CustomLibrary");
        Directory.CreateDirectory(missions);
        Directory.CreateDirectory(library);
        source.Save(new(missions, library, SetupCompleted: true,
            Simulator: new(1, SimulatorPreferences.XPlane12, 8090)));
        var settings = new StorageManager(source).Initialize();
        using (var science = new ScienceStore(settings.ScienceLibraryDirectory)) science.Initialize();
        return source;
    }

    public void Dispose()
    {
        SqliteConnection.ClearAllPools();
        if (Directory.Exists(root)) Directory.Delete(root, recursive: true);
    }
}
