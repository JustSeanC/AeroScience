using AeroScience.Engine;
using AeroScience.Missions;
using AeroScience.Shared;
using Xunit;

namespace AeroScience.Tests;

public sealed class Beta081StorageTests : IDisposable
{
    private readonly string root=Path.Combine(Path.GetTempPath(),"beta081-storage-"+Guid.NewGuid().ToString("N"));
    private static ApplicationProfile Beta=>new(false,Beta081:true);
    private string Configuration=>Path.Combine(root,"settings");
    private string OtherProfile=>Path.Combine(root,"other-profile");
    private PreferenceStore Preferences=>new(Configuration,excludedDirectories:[OtherProfile]);
    private SetupCoordinator Setup(PreferenceStore preferences)=>new(preferences,new StorageManager(preferences),Path.Combine(root,"application"));

    [Fact] public void CompiledBetaAllowsExplicitCustomDataWhileItsSettingsPortAndAuthorityRemainIsolated()
    {
        var preferences=Beta.Preferences();Assert.False(preferences.IsConfined);
        Assert.Equal(Beta.ConfigurationDirectory,preferences.DirectoryPath);
        var selected=new AppPreferences(Path.Combine(root,"drive-d","missions"),Path.Combine(root,"drive-e","library"));
        preferences.ValidateDirectory(selected.MissionDirectory);preferences.ValidateDirectory(selected.ScienceLibraryDirectory);
        var enginePreferences=Beta.Preferences(defaults:selected);
        Assert.Equal(selected.MissionDirectory,enginePreferences.DefaultMissionDirectory);
        Assert.Equal(selected.ScienceLibraryDirectory,enginePreferences.DefaultLibraryDirectory);
        enginePreferences.ValidateDirectory(selected.MissionDirectory);enginePreferences.ValidateDirectory(selected.ScienceLibraryDirectory);
        var options=Beta.EngineOptions(selected);Beta.ValidateEngine(options);
        Assert.Equal(selected.MissionDirectory,options.DataDirectory);Assert.Equal(selected.ScienceLibraryDirectory,options.ScienceLibraryDirectory);
        Assert.Throws<IOException>(()=>Beta.Preferences(Configuration));
        options.ConfigurationDirectory=Configuration;Assert.Throws<IOException>(()=>Beta.ValidateEngine(options));
        options=Beta.EngineOptions(selected);options.Port=new ApplicationProfile(false).Port;
        Assert.Throws<IOException>(()=>Beta.ValidateEngine(options));
    }

    [Fact] public void FreshSetupCreatesExplicitCustomStoresAndReloadsIndependentSettings()
    {
        var preferences=Preferences;
        var saved=preferences.Load() with{EnableLan=true,LanAddress="192.168.1.20",SamplingIntervalMs=2000,Simulator=new(1,"xplane12",8086)};
        preferences.Save(saved);
        var mission=Path.Combine(root,"drive-d","missions");var library=Path.Combine(root,"drive-e","library");
        Setup(preferences).ConfigureStorage(mission,library,true);
        var reloaded=Preferences.Load();Assert.True(reloaded.Initialized);
        Assert.Equal(mission,reloaded.MissionDirectory);Assert.Equal(library,reloaded.ScienceLibraryDirectory);
        Assert.Equal(saved.Simulator,reloaded.Simulator);Assert.Equal(saved.EnableLan,reloaded.EnableLan);
        Assert.Equal(saved.SamplingIntervalMs,reloaded.SamplingIntervalMs);Assert.Equal(saved.LanAddress,reloaded.LanAddress);
        Assert.True(File.Exists(Path.Combine(mission,"missions.db")));Assert.True(File.Exists(Path.Combine(library,StorageManager.LibraryManifest)));
        Assert.Equal(Configuration,preferences.DirectoryPath);
    }

    [Fact] public void CustomStorageMigrationPreservesHistorySourceDataAndOriginalCopies()
    {
        var preferences=Preferences;var storage=new StorageManager(preferences);var original=storage.Initialize();
        var store=new MissionStore(Path.Combine(original.MissionDirectory,"missions.db"));
        var id=store.Create("Disposable prior research",null,DateTimeOffset.UtcNow,ScienceMode.Realistic);
        store.Finish(id,MissionStatus.Completed,DateTimeOffset.UtcNow,"Complete fixture");
        var source=Path.Combine(original.ScienceLibraryDirectory,"Reports","original-source.bin");File.WriteAllBytes(source,[1,7,9,4]);
        var fingerprint=StorageManager.DatabaseFingerprint(Path.Combine(original.MissionDirectory,"missions.db"));
        var libraryId=StorageManager.LibraryId(original.ScienceLibraryDirectory);
        var mission=Path.Combine(root,"new-drive","missions");var library=Path.Combine(root,"new-drive","library");
        Setup(preferences).ConfigureStorage(mission,library,true);
        Assert.Equal(fingerprint,StorageManager.DatabaseFingerprint(Path.Combine(original.MissionDirectory,"missions.db")));
        Assert.Equal(fingerprint,StorageManager.DatabaseFingerprint(Path.Combine(mission,"missions.db")));
        Assert.Equal(MissionStatus.Completed,new MissionStore(Path.Combine(mission,"missions.db")).Detail(id)!.Mission.Status);
        Assert.Equal(File.ReadAllBytes(source),File.ReadAllBytes(Path.Combine(library,"Reports","original-source.bin")));
        Assert.Equal(libraryId,StorageManager.LibraryId(library));Assert.Equal(libraryId,StorageManager.LibraryId(original.ScienceLibraryDirectory));
    }

    [Fact] public void EmptyFolderFreedomDoesNotPermitImplicitMergingOrUnconfirmedSetup()
    {
        var preferences=Preferences;var mission=Path.Combine(root,"missions");var library=Path.Combine(root,"library");
        Assert.Throws<InvalidOperationException>(()=>Setup(preferences).ConfigureStorage(mission,library,false));
        Assert.False(File.Exists(preferences.SettingsPath));
        Directory.CreateDirectory(library);var original=Path.Combine(library,"existing.bin");File.WriteAllBytes(original,[9,8,7]);
        Assert.Throws<IOException>(()=>Setup(preferences).ConfigureStorage(mission,library,true));
        Assert.Equal(new byte[]{9,8,7},File.ReadAllBytes(original));Assert.False(Directory.Exists(mission));Assert.False(File.Exists(preferences.SettingsPath));
    }

    [Fact] public void OtherProfilesAndTheirConfiguredCustomDataRemainProtectedBeforeAnyStoreIsOpened()
    {
        var custom=Path.Combine(root,"old-custom-data");Directory.CreateDirectory(custom);
        var original=Path.Combine(custom,"original.bin");File.WriteAllBytes(original,[4,5,6]);
        PreferenceStore.WriteAtomic(Path.Combine(OtherProfile,"settings.json"),new AppPreferences(custom,Path.Combine(root,"old-library")));
        // Exclude only this profile's own settings and explicitly selected stores.
        PreferenceStore.WriteAtomic(Path.Combine(Configuration,"settings.json"),new AppPreferences(Path.Combine(root,"own-custom"),Path.Combine(root,"own-library")));
        var roots=NativeValidationPaths.ProtectedStorageRoots(Configuration,[Configuration,OtherProfile]);
        var preferences=new PreferenceStore(Configuration,excludedDirectories:roots);
        preferences.ValidateDirectory(Path.Combine(root,"own-custom"));preferences.ValidateDirectory(Path.Combine(root,"own-library"));
        preferences.ValidateDirectory(OtherProfile+"-separate");
        var error=Assert.Throws<IOException>(()=>preferences.ValidateDirectory(custom));
        Assert.DoesNotContain("Validation",error.Message);Assert.Contains("another AeroScience profile",error.Message);
        Assert.Throws<IOException>(()=>preferences.Save(preferences.Load() with{MissionDirectory=custom}));
        Assert.Throws<IOException>(()=>new StorageManager(preferences).UseExisting(StorageKind.Missions,custom,true,false));
        Assert.False(File.Exists(Path.Combine(custom,"engine.lock")));Assert.Equal(new byte[]{4,5,6},File.ReadAllBytes(original));
    }

    [Fact] public void PrivateAndAcceptedLegacyBetaProfilesKeepTheirOriginalConfinement()
    {
        var privateProfile=new ApplicationProfile(true);
        Assert.True(privateProfile.Preferences().IsConfined);
        Assert.Throws<IOException>(()=>privateProfile.Preferences().ValidateDirectory(Path.Combine(root,"outside")));
        var legacy=new ApplicationProfile(false,Beta080:true);Assert.True(legacy.Preferences().IsConfined);
        Assert.Throws<IOException>(()=>legacy.Preferences().ValidateDirectory(Path.Combine(root,"outside")));
    }

    [Fact] public void CustomDataStillRefusesLinksAndRelativePaths()
    {
        var preferences=Preferences;Assert.Throws<IOException>(()=>preferences.ValidateDirectory("relative-data"));
        if(!OperatingSystem.IsWindows())
        {
            var target=Path.Combine(root,"target");Directory.CreateDirectory(target);
            var link=Path.Combine(root,"link");Directory.CreateSymbolicLink(link,target);
            Assert.Throws<IOException>(()=>preferences.ValidateDirectory(link));Directory.Delete(link);
        }
    }

    public void Dispose(){if(Directory.Exists(root))Directory.Delete(root,true);}
}
