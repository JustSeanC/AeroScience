using System.IO.Compression;
using System.Net;
using System.Text.Json;
using AeroScience.Engine;
using AeroScience.Missions;
using Xunit;

namespace AeroScience.Tests;

public sealed class Beta081ProfileTests
{
    private static ApplicationProfile Beta=>new(false,Beta081:true);
    [Fact] public void DedicatedBetaIdentitySeparatesAllDataSettingsPortsCookiesAndToolbarAuthorities()
    {
        var beta=Beta;Assert.True(beta.Isolated);Assert.True(beta.TesterBeta);Assert.False(beta.Validation);
        Assert.Equal("beta",beta.Channel);Assert.Equal("0.8.1-beta.1",beta.TesterVersion);Assert.Equal("AeroScience v0.8.1 Beta 1",beta.Name);
        Assert.Equal("AeroScience-Beta-v0.8.1",beta.Folder);Assert.Equal(5092,beta.Port);
        Assert.Equal(@"Software\AeroScience\Beta\v0.8.1",beta.RegistryKey);
        Assert.Equal("aeroscience-beta-v0-8-1-toolbar",beta.ToolbarPackage);
        foreach(var old in new[]{new ApplicationProfile(false),new(true),new(true,"0.8.0",new string('a',32)),new(false,Beta080:true),new(true,"0.8.1",new string('a',32),Candidate081:true)})
        {
            Assert.NotEqual(old.ConfigurationDirectory,beta.ConfigurationDirectory);Assert.NotEqual(old.RegistryKey,beta.RegistryKey);
            Assert.NotEqual(old.Port,beta.Port);Assert.NotEqual(old.SessionCookieName,beta.SessionCookieName);
            Assert.NotEqual(old.ToolbarPackage,beta.ToolbarPackage);Assert.NotEqual(old.CommandEvent,beta.CommandEvent);Assert.NotEqual(old.ReplyEvent,beta.ReplyEvent);
            Assert.ThrowsAny<IOException>(()=>beta.Preferences().ValidateDirectory(old.ConfigurationDirectory));
        }
        Assert.Equal(@"Local\AeroScience.Desktop",ApplicationProfile.DesktopMutex);
    }
    [Theory][InlineData("msfs2024","SimConnect",true)][InlineData("xplane12","XPlane",false)]
    public void BothSimulatorsShareTheProfileLibraryWithoutChangingTheDefaultOrOpeningOtherProfiles(string simulator,string provider,bool toolbar)
    {
        var root=Beta.ConfigurationDirectory;
        var preferences=new AppPreferences(Path.Combine(root,"Missions"),Path.Combine(root,"Library"),Simulator:new(1,simulator,8086));
        var options=Beta.EngineOptions(preferences);Beta.ValidateEngine(options);
        Assert.Equal(provider,options.Telemetry);Assert.Equal(toolbar,options.EnableToolbarBridge);Assert.Equal(preferences.ScienceLibraryDirectory,options.ScienceLibraryDirectory);
        Assert.Equal(root,options.ConfigurationDirectory);Assert.Equal(5092,options.Port);
        Assert.Equal("msfs2024",SimulatorPreferences.Effective(null).Id);
        options.DataDirectory=new ApplicationProfile(false,Beta080:true).ConfigurationDirectory;
        Assert.Throws<IOException>(()=>Beta.ValidateEngine(options));
    }
    [Fact] public void ToolbarCommandsRejectForeignVersionSourceAndPrivateBuildIdentityBeforeOriginalChecks()
    {
        string Body(string source,string version)=>JsonSerializer.Serialize(new{protocol=1,op="start",betaSource=source,betaVersion=version});
        Assert.Null(Beta.AuthorizeToolbar(Body(ApplicationProfile.SourceCommit,ApplicationProfile.Beta081Version)));
        Assert.NotNull(Beta.AuthorizeToolbar(Body(ApplicationProfile.SourceCommit,ApplicationProfile.BetaVersion)));
        Assert.NotNull(Beta.AuthorizeToolbar(Body(new string('f',40),ApplicationProfile.Beta081Version)));
        Assert.NotNull(Beta.AuthorizeToolbar(JsonSerializer.Serialize(new{validationSource=ApplicationProfile.SourceCommit,validationInstance=new string('a',32)})));
        Assert.NotNull(new ApplicationProfile(false,Beta080:true).AuthorizeToolbar(Body(ApplicationProfile.SourceCommit,ApplicationProfile.Beta081Version)));
    }
    [Fact] public async Task CachedPreferencesExplicitChecksAndSettingsCannotOfferStableOrUnrelatedUpdates()
    {
        var root=Path.Combine(Path.GetTempPath(),"beta081-updates-"+Guid.NewGuid().ToString("N"));Directory.CreateDirectory(root);
        try
        {
            PreferenceStore.WriteAtomic(Path.Combine(root,"updates.json"),new UpdateSnapshot("0.8.0-beta.1",new(true,true),
                new("v0.9.0","https://github.com/JustSeanC/AeroScience/releases/tag/v0.9.0","AeroScience-Setup-v0.9.0.exe",false)));
            using var client=new HttpClient(new NoNetwork());var updates=new ApplicationUpdates(root,client,Beta);
            Assert.Equal(ApplicationProfile.Beta081Version,updates.Get().CurrentVersion);Assert.Null(updates.Get().Available);Assert.False(updates.Get().Preferences.Automatic);
            var configured=updates.Configure(new(true,true));Assert.False(configured.Preferences.Automatic);
            var result=await updates.Check(true);Assert.Null(result.Available);Assert.Contains("owner-approved",result.Message);Assert.False(result.Preferences.Automatic);
        }finally{Directory.Delete(root,true);}
    }
    [Fact] public void ExistingFeedbackExporterRecordsTheActualBetaWithoutCollectingResearchOrUploading()
    {
        using var output=new MemoryStream();BetaFeedback.Write(output,new("Source selection","X-Plane","Observed state","Restart","Fixture"),profile:Beta);
        output.Position=0;using var zip=new ZipArchive(output);Assert.Equal(new[]{"build.json","REPORT.txt"},zip.Entries.Select(e=>e.FullName));
        using var reader=new StreamReader(zip.GetEntry("build.json")!.Open());using var data=JsonDocument.Parse(reader.ReadToEnd());
        Assert.Equal(ApplicationProfile.Beta081Version,data.RootElement.GetProperty("version").GetString());Assert.False(data.RootElement.GetProperty("uploaded").GetBoolean());
        Assert.False(data.RootElement.GetProperty("original_files_included").GetBoolean());
    }
    private sealed class NoNetwork:HttpMessageHandler
    {protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request,CancellationToken token)=>throw new InvalidOperationException("The controlled beta must not contact update services.");}
}
