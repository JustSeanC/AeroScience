using AeroScience.Engine;
using AeroScience.Telemetry;
using AeroScience.Missions;
using AeroScience.Shared;
using AeroScience.Tests;

if(args is ["--organization-notification-fixture","--rate-limited"]){await AeroScience.TestHost.OrganizationNotificationFixture.Run(true);return;}
if(args is ["--organization-notification-fixture"]){await AeroScience.TestHost.OrganizationNotificationFixture.Run();return;}
if(args is ["--terrain-elevation-probe",var terrainOriginal,var terrainOutput]){await AeroScience.TestHost.TerrainElevationProbe.Run(terrainOriginal,terrainOutput);return;}
if(args is ["--retained-raster-probe",var rasterSource,var rasterOutput]){AeroScience.TestHost.RetainedRasterProbe.Run(rasterSource,rasterOutput);return;}
if(args is ["--candidate-startup-081",var candidateStartupReceipt]){await Candidate081Probe.Startup(candidateStartupReceipt);return;}
if(args is ["--beta081-startup",var beta081StartupReceipt]){Candidate081Probe.StartupBeta(beta081StartupReceipt);return;}
if(args is ["--beta082-startup",var beta082StartupReceipt]){Candidate081Probe.StartupBeta(beta082StartupReceipt,beta082:true);return;}
if(args is ["--profile-probe-beta082",var beta082Assembly,var beta082Source]){Beta081Probe.Inspect(beta082Assembly,beta082Source,beta082:true);return;}
if(args is ["--profile-probe-beta081",var beta081Assembly,var beta081Source]){Beta081Probe.Inspect(beta081Assembly,beta081Source);return;}
if(args is ["--p05-persistence-fixture",var p05FixtureRoot]){Persistence081Probe.Create(p05FixtureRoot);return;}
if(args is ["--p05-persistence-verify",var p05VerifyRoot]){Persistence081Probe.Verify(p05VerifyRoot);return;}
if(args is ["--profile-probe-081",var candidateAssembly,var candidateSource,var candidateInstance]){Candidate081Probe.Inspect(candidateAssembly,candidateSource,candidateInstance);return;}
if(args is ["--profile-probe-beta080",var betaAssembly,var betaSource]){Native080ProfileProbe.RunBeta(betaAssembly,betaSource);return;}
if(args is ["--survey-view-probe",var surveyOriginal,var surveyTerrain,var surveyOutput]){await AeroScience.TestHost.SurveyViewProbe.Run(surveyOriginal,surveyTerrain,surveyOutput);return;}
if(args is ["--lidar-probe",var lidarMode,var lidarOriginal,var lidarOutput]){await AeroScience.TestHost.LidarProbe.Run(lidarMode,lidarOriginal,lidarOutput);return;}
if(args is ["--lidar-retained-probe",var lidarPrevious,var lidarRetainedOutput]){await AeroScience.TestHost.LidarProbe.Retained(lidarPrevious,lidarRetainedOutput);return;}
if(args is ["--lidar-delete-probe",var lidarDeletePrevious,var lidarDeleteReceipt]){AeroScience.TestHost.LidarProbe.DeleteManaged(lidarDeletePrevious,lidarDeleteReceipt);return;}
if (ScientificHdfWorker.IsCommand(args)) { Environment.ExitCode=ScientificHdfWorker.Run(); return; }
if(args is ["--deployment-evidence",var deploymentDirectory]){await AeroScience.TestHost.DeploymentEvidenceFixture.Run(deploymentDirectory);return;}
if (args.Length > 0 && args[0] == "--organization-database") { await AeroScience.TestHost.OrganizationFixture.Run(args[1..]); return; }
if (args.Length > 0 && args[0] == "--emit-product-probe") { await EmitProductProbe.Run(args[1..]); return; }

if (args.Length > 0 && args[0] == "--airspace-reference-probe") { await AirspaceReferenceProbe.Run(args[1..]); return; }
if (args.Length > 0 && args[0] == "--tfr-operations-probe") { await TfrOperationsProbe.Run(args[1..]); return; }
if (args.Length > 0 && args[0] == "--tfr-reference-probe") { await TfrReferenceProbe.Run(args[1..]); return; }
if (args.Length > 0 && args[0] == "--nasr-reference-probe") { await NasrReferenceProbe.Run(args[1..]); return; }
if (args.Length > 0 && args[0] == "--aviation-probe") { await AviationDownloadProbe.Run(args[1..]); return; }
if (args.Length > 0 && args[0] == "--library-probe") { LibraryProbe.Run(args[1..]); return; }
if (args.Length > 0 && args[0] == "--source-deletion-probe") { await SourceDeletionProbe.Run(args[1..]); return; }
if (args.Length > 0 && args[0] == "--evidence-probe") { EvidenceProbe.Run(args[1..]); return; }
if (args.Length > 0 && args[0] == "--earthdata-vault-probe")
{
    if(!OperatingSystem.IsWindows())throw new PlatformNotSupportedException("The real Windows credential-vault probe requires Windows.");
    var temporary=Path.Combine(Path.GetTempPath(),"aeroscience-vault-probe-"+Guid.NewGuid().ToString("N"));
    var first=new AeroScience.Desktop.WindowsEarthdataCredentials(Path.Combine(temporary,"production"));
    var isolated=new AeroScience.Desktop.WindowsEarthdataCredentials(Path.Combine(temporary,"validation"));
    var organizations=new AeroScience.Desktop.WindowsOrganizationCredentials(Path.Combine(temporary,"production"));
    var organizationProfile=new AeroScience.Desktop.WindowsOrganizationCredentials(Path.Combine(temporary,"validation"));
    var firstOrganization=Guid.NewGuid();var secondOrganization=Guid.NewGuid();
    using var ownership=System.Security.Cryptography.ECDsa.Create(System.Security.Cryptography.ECCurve.NamedCurves.nistP256);var privateOwnership=Convert.ToBase64String(ownership.ExportPkcs8PrivateKey());
    const string synthetic="synthetic_cloud_test_credential_not_a_nasa_token";
    try
    {
        organizations.SaveOwnerKey(firstOrganization,privateOwnership);if(organizations.ReadOwnerKey(firstOrganization)!=privateOwnership||organizations.Read(firstOrganization) is not null||organizationProfile.ReadOwnerKey(firstOrganization) is not null)throw new IOException("Ownership key vault isolation failed.");
        organizations.RemoveOwnerKey(firstOrganization);if(organizations.ReadOwnerKey(firstOrganization) is not null)throw new IOException("Ownership key deletion failed.");
        organizations.Save(firstOrganization,new string('a',64));organizations.Save(secondOrganization,new string('b',64));
        if(organizations.Read(firstOrganization)!=new string('a',64)||organizations.Read(secondOrganization)!=new string('b',64)||organizationProfile.Read(firstOrganization) is not null)throw new IOException("Organization server/profile vault isolation failed.");
        organizations.Remove(firstOrganization);if(organizations.Read(firstOrganization) is not null||organizations.Read(secondOrganization)!=new string('b',64))throw new IOException("Organization disconnect crossed credential identities.");
        first.Save(synthetic);
        if(first.ReadToken()!=synthetic||isolated.ReadToken() is not null)throw new IOException("OS credential round-trip/profile isolation failed.");
        isolated.Save(synthetic+"_isolated");isolated.Clear();
        if(first.ReadToken()!=synthetic||isolated.ReadToken() is not null)throw new IOException("Disconnect crossed profile identities.");
        first.Clear();if(first.ReadToken() is not null)throw new IOException("Windows credential removal failed.");
        Console.WriteLine("PASS: real Windows Credential Manager write/read/profile isolation/removal with disposable synthetic data; no NASA authorization or installed-device acceptance.");
    }finally{first.Clear();isolated.Clear();organizations.Remove(firstOrganization);organizations.Remove(secondOrganization);organizationProfile.Remove(firstOrganization);organizations.RemoveOwnerKey(firstOrganization);organizationProfile.RemoveOwnerKey(firstOrganization);}
    return;
}
if(args.Length==4&&args[0]=="--profile-probe-080")
{ Native080ProfileProbe.Run(args[1],args[2],args[3]);return; }
if (args.Length > 0 && args[0] == "--profile-probe")
{
    var profile=ApplicationProfile.Current;
    if(!profile.Validation || profile.Port!=5086 || profile.ToolbarPackage!="aeroscience-validation-v0-7-0-toolbar" || profile.CommandEvent==AeroScience.SimConnect.CommBusTransport.CommandEvent)
        throw new InvalidOperationException("The compiled validation profile was not isolated.");
    var preferences=profile.Preferences();var defaults=preferences.Load();
    profile.EngineOptions(defaults with{EnableLan=true,LanAddress="192.168.1.5"}).Validate();
    if(new AccessControl().SessionCookieName==AccessControl.CookieName)throw new InvalidOperationException("Validation reused the production browser cookie.");
    preferences.ValidateDirectory(defaults.MissionDirectory);preferences.ValidateDirectory(defaults.ScienceLibraryDirectory);
    try { preferences.ValidateDirectory(new ApplicationProfile(false).ConfigurationDirectory);throw new InvalidOperationException("Production path accepted."); } catch(IOException){}
    ValidationToolbarProbe.Run();
    Console.WriteLine("Compiled validation profile verified: separate roots, port, package and CommBus; shared one-active desktop mutex. No installation or MSFS acceptance claimed.");return;
}

// This executable is built only for automated tests and never published with the app.
var app = EngineApplication.Create(args, services =>
{
    services.AddSingleton<IOrganizationCredentials,AeroScience.TestHost.OrganizationConnectionFixture>();
    services.AddSingleton<AviationBrowserFixture>();
    services.AddSingleton(sp => new AviationReference(
        sp.GetRequiredService<EngineOptions>().ConfigurationDirectory ?? sp.GetRequiredService<EngineOptions>().DataDirectory,
        sp.GetRequiredService<EngineOptions>().DataDirectory,
        new HttpClient(sp.GetRequiredService<AviationBrowserFixture>()),sp.GetRequiredService<AviationBrowserFixture>().Clock,
        flightActive: () => sp.GetRequiredService<MissionCoordinator>().Snapshot().ActiveMission is not null,
        chartRenderer:new SyntheticChartRenderer(sp.GetRequiredService<AviationBrowserFixture>()),chartDefinitions:[AviationBrowserFixture.ChartDefinition]));
    services.AddSingleton(sp=>new LibraryHttpFixture(sp.GetRequiredService<EngineOptions>().DataDirectory));
    services.AddSingleton<IEarthdataCredentials,FixtureEarthdata>();
    services.AddSingleton(sp=>{_=sp.GetRequiredService<StorageManagement>();return new AutomaticScientificData(sp.GetRequiredService<ScienceStore>(),sp.GetRequiredService<ScientificAccessSettings>(),new ScientificHttp(sp.GetRequiredService<LibraryHttpFixture>(),cacheEnabled:false));});
    // Keep Library HTTP sources isolated from unrelated legacy science fixtures even
    // when a later test intentionally rewrites normal application preferences.
    services.AddSingleton(sp=>{_=sp.GetRequiredService<StorageManagement>();return new ResearchOperations(sp.GetRequiredService<MissionStore>(),sp.GetRequiredService<ScienceStore>(),sp.GetRequiredService<ScienceUnitSettings>().Get,()=>
    {
        var preferences=sp.GetRequiredService<ScientificAccessSettings>().Get().Preferences;
        return preferences with{ExcludedSourceIds=(preferences.ExcludedSourceIds??[]).Concat(sp.GetRequiredService<LibraryHttpFixture>().InactiveSources).Distinct().ToArray()};
    });});
    services.AddSingleton(sp => new BrowserTelemetryProvider(sp.GetRequiredService<EngineOptions>().SamplingIntervalMs));
    services.AddSingleton<ITelemetryProvider>(sp => sp.GetRequiredService<BrowserTelemetryProvider>());
});
var options=app.Services.GetRequiredService<EngineOptions>();
app.MapPost("/api/testing/operating/input",(SensorTelemetryFixture fixture,BrowserTelemetryProvider provider)=>{provider.SensorFixture=fixture;return new{synthetic=true};});
app.MapPost("/api/testing/operating/clear",(BrowserTelemetryProvider provider)=>{provider.SensorFixture=null;return new{synthetic=true};});
app.MapPost("/api/testing/research/custom/{card:guid}/{revision:int}/{scenario}",(Guid card,int revision,string scenario,MissionStore missions,MissionCoordinator coordinator)=>CustomFlightTestFixture.Create(card,revision,scenario,missions,coordinator));
app.MapPost("/api/testing/research/procedure/{card:guid}/{revision:int}/{scenario}",(Guid card,int revision,string scenario,MissionStore missions,MissionCoordinator coordinator)=>AeroScience.TestHost.FlightTestProcedureFixture.Create(card,revision,scenario,missions,coordinator));
app.MapPost("/api/testing/research/automatic/{card:guid}/{revision:int}/{scenario}",(Guid card,int revision,string scenario,MissionStore missions,MissionCoordinator coordinator)=>AeroScience.TestHost.AutomaticAttemptFixture.Create(card,revision,scenario,missions,coordinator));
app.MapPost("/api/testing/research/sensor/{scenario}",(string scenario,MissionStore missions,ScienceStore science,MissionCoordinator coordinator)=>ExperimentalSensorFixture.Create(scenario,missions,science,coordinator));
app.MapPost("/api/testing/research/observations/{count:int}",(int count,MissionStore missions,MissionCoordinator coordinator)=>ObservationResearchFixture.Create(count,missions,coordinator));
app.MapPost("/api/testing/research/transect/{locations:int}",(int locations,MissionStore missions,ScienceStore science,MissionCoordinator coordinator)=>AtmosphericTransectFixture.Create(locations,missions,science,coordinator));
app.MapPost("/api/testing/research/survey/{cloudy:bool}",(bool cloudy,MissionStore missions,ScienceStore science,MissionCoordinator coordinator)=>SurveyResearchFixture.Create(cloudy,options.DataDirectory,missions,science,coordinator));
app.MapPost("/api/testing/research/atmosphere/{bands:int}",(int bands,MissionStore missions,ScienceStore science,MissionCoordinator coordinator)=>AtmosphericResearchFixture.Create(bands,missions,science,coordinator));
app.Services.GetRequiredService<MapSettings>().InitializeDefaults(true); // Existing offline browser fixtures; new-install tests reset explicitly.
app.Services.GetRequiredService<ApplicationUpdates>().Configure(new(false)); // No real update traffic in synthetic browser tests.
app.MapPost("/api/testing/aviation/{mode}",(string mode,AviationBrowserFixture fixture,AviationReference aviation)=>
{
    if(mode=="fast-resume")
    {
        if(fixture.Mode!="slow")throw new ArgumentException("Fast resume only changes delivery pacing of the same synthetic large asset.");
        fixture.FastSlowTransfers=true;return new{synthetic=true,fixture.Calls};
    }
    fixture.FastSlowTransfers=false;
    if(mode is not("reset" or "normal" or "outage" or "malformed" or "slow" or "airspace" or "airspace-composite" or "airspace-volumes" or "tfr" or "tfr-originals" or "charts"))throw new ArgumentException("Unknown synthetic aviation fixture.");
    fixture.Clock.Advance();fixture.Mode=mode=="reset"?"normal":mode;fixture.Calls=0;
    if(mode=="reset")aviation.Configure(false);
    return new{synthetic=true,fixture.Calls};
});
app.MapGet("/api/testing/aviation",(AviationBrowserFixture fixture)=>new{synthetic=true,fixture.Calls});
app.MapPost("/api/testing/library/setup",(LibraryHttpFixture fixture,ScientificAccessSettings settings)=>{fixture.Enable();settings.Save(new(true,true));return new{synthetic=true};});
app.MapPost("/api/testing/emit/select",async(EmitLibrary emit)=>{await emit.SelectLocal(Directory.GetFiles(Path.Combine(AppContext.BaseDirectory,"EmitApplicationFixtures","standard"),"*.nc"));return new{synthetic=true};});
app.MapPost("/api/testing/nasa/connection",(IEarthdataCredentials credentials)=>{((FixtureEarthdata)credentials).Connected=true;return new{synthetic=true};});
// Synthetic SDK transport only; commands execute the production coordinator/SQLite handler.
app.MapPost("/api/testing/toolbar",(System.Text.Json.JsonElement command,ToolbarCommandHandler toolbar)=>Results.Text(toolbar.Handle(command.GetRawText()),"application/json"));
app.MapPost("/api/testing/library/teardown",async(LibraryHttpFixture fixture,ScienceStore science,AutomaticScientificData automatic)=>
{
    automatic.Configure(new());using var deadline=new CancellationTokenSource(TimeSpan.FromSeconds(10));
    while(automatic.QueueSummary().Downloading>0)await Task.Delay(10,deadline.Token);
    fixture.Disable();var ids=science.Sources().Where(s=>s.Manifest.Notes?.Contains("SYNTHETIC NASA browser test",StringComparison.Ordinal)==true||s.Manifest.Acquisition?.ProviderMetadataJson is {} metadata&&(metadata.Contains("SYNTHETIC browser test service",StringComparison.Ordinal)||metadata.Contains("aeroscience:test_fixture",StringComparison.Ordinal))).Select(s=>s.Id).ToArray();
    fixture.InactiveSources=ids;automatic.Configure(new(ExcludedSourceIds:ids));return new{synthetic=true,excludedSources=ids.Length};
});
app.MapPost("/api/testing/library/reuse",async(ScienceStore science,AutomaticScientificData automatic,ScientificCatalog catalog,ScientificAccessSettings settings)=>
{
    var area=new GeographicBounds(-75.01,39.99,-74.99,40.01);var item=(await catalog.Search(new("usgs-3dep",area))).Items.Single();var ids=new List<Guid>();
    foreach(var part in new GeographicBounds[]{new(-75.01,39.99,-75,40),new(-75,39.99,-74.99,40),new(-75.01,40,-75,40.01),new(-75,40,-74.99,40.01)})
    {
        var d=(await automatic.Provider("usgs-3dep").Discover(RemoteKind.Terrain,part,settings.Get().Preferences,new(1048576),default))!;var folder=Path.Combine(options.DataDirectory,"reuse-test-fixtures",Guid.NewGuid().ToString("N"));Directory.CreateDirectory(folder);RemoteFixtureFiles.GeoTiff(Path.Combine(folder,"elevation.tif"),123.25f,10,(part.East-part.West)/10,west:part.West,north:part.North);
        var provenance=new AutomaticSourceProvenance("usgs-3dep-numeric",d.Catalog,d.Item,[],part,DateTimeOffset.UtcNow,"Synthetic source windows; not genuine-data acceptance",d.Quality,d.Resolution,0,[],d.ProviderMetadataJson,100,100,item.Revision);
        ids.Add((await science.ImportSourceAsync(d.Manifest with{Acquisition=provenance},folder)).Id);
    }
    return new{synthetic=true,sourceIds=ids,area};
});
app.MapPost("/api/testing/library/mode/{mode}",(string mode,LibraryHttpFixture fixture)=>{fixture.Mode=mode;return new{synthetic=true,mode};});
// Actual production import/persistence with explicitly synthetic originals; no flight observations.
app.MapPost("/api/testing/sources/unreferenced/{kind}",async(string kind,ScienceStore science)=>{
    var folder=Path.Combine(options.DataDirectory,"synthetic-local-original-"+Guid.NewGuid().ToString("N"));
    var file=RemoteFixtureFiles.Create(folder,Enum.Parse<RemoteKind>(kind,true));var manifest=ScienceStore.ReadSourceManifest(file) with{SceneId="synthetic-unreferenced-"+Guid.NewGuid().ToString("N")};var source=await science.ImportSourceAsync(manifest,folder);return new{sourceId=source.Id,synthetic=true};
});
app.MapPost("/api/testing/preparation/local",async(ScienceStore science,AutomaticScientificData automatic)=>{
    var folder=Path.Combine(options.DataDirectory,"synthetic-preparation-original-"+Guid.NewGuid().ToString("N"));Directory.CreateDirectory(folder);
    RemoteFixtureFiles.GeoTiff(Path.Combine(folder,"elevation.tif"),123.25f,west:-76.01,north:.05);
    var manifest=new ScientificSourceManifest(1,"SYNTHETIC 204-region reuse fixture",RemoteKind.Terrain,"Isolated browser fixture","Synthetic only","Not genuine scientific acceptance","synthetic-preparation-cell",DateTimeOffset.Parse("2020-01-01T00:00:00Z"),"Unknown",[new("elevation","elevation.tif","geotiff",Unit:"m")]);
    var source=await science.ImportSourceAsync(manifest,folder);automatic.RefreshLocalReadiness();return new{sourceId=source.Id,synthetic=true};
});
app.MapPost("/api/testing/preparation/advisory-source",async(ScienceStore science,AutomaticScientificData automatic)=>{
    var folder=Path.Combine(options.DataDirectory,"synthetic-advisory-original-"+Guid.NewGuid().ToString("N"));Directory.CreateDirectory(folder);
    RemoteFixtureFiles.GeoTiff(Path.Combine(folder,"elevation.tif"),123.25f,size:128,pixel:.00065625,west:-75.001,north:40.041);
    var manifest=new ScientificSourceManifest(1,"SYNTHETIC readiness advisory fixture",RemoteKind.Terrain,"Isolated browser fixture","Synthetic only","Not genuine scientific acceptance","synthetic-advisory-window",DateTimeOffset.Parse("2020-01-01T00:00:00Z"),"Unknown",[new("elevation","elevation.tif","geotiff",Unit:"m")]);
    var source=await science.ImportSourceAsync(manifest,folder);automatic.RefreshLocalReadiness();return new{sourceId=source.Id,synthetic=true};
});
IDisposable? startMaintenance=null;
app.MapPost("/api/testing/start/maintenance/{enabled:bool}",(bool enabled,MissionCoordinator coordinator)=>{
    if(enabled)startMaintenance??=coordinator.EnterMaintenance();else{startMaintenance?.Dispose();startMaintenance=null;}return new{synthetic=true,maintenance=startMaintenance is not null};
});
app.MapPost("/api/testing/maps/new-install",()=>{File.Delete(Path.Combine(options.ConfigurationDirectory??options.DataDirectory,"maps.json"));return new {reset=true};});
app.MapPost("/api/testing/workstation",async(WorkstationFixtureRequest request,ScienceStore science,MissionStore missions,MissionCoordinator coordinator,BrowserTelemetryProvider provider)=>
{
    // Keep automatic synthetic packets inside the same retained source while seeding.
    // Otherwise a default-position packet can invalidate the manually offered acquisition.
    using var location=provider.UseRemoteFixtureLocation();
    return await WorkstationFixtures.Create(request,science,missions,coordinator,new(options.DataDirectory));
});
app.MapPost("/api/testing/remote/{kind}",async (string kind,ScienceStore science,MissionCoordinator coordinator,BrowserTelemetryProvider provider)=>
{
    var parsed=Enum.Parse<RemoteKind>(kind,true);
    if(coordinator.Snapshot().ActiveMission is {} active)coordinator.End(active.Id);
    var folder=Path.Combine(options.DataDirectory,"test-inputs",Guid.NewGuid().ToString("N"));
    var manifestPath=RemoteFixtureFiles.Create(folder,parsed);var manifest=System.Text.Json.JsonSerializer.Deserialize<ScientificSourceManifest>(File.ReadAllText(manifestPath),WireJson.Options)!;
    await science.ImportSourceAsync(manifest,folder,reuseExisting:true);
    var id=RemoteAcquisition.Instruments.Single(p=>p.Value==parsed).Key;
    using var location = provider.UseRemoteFixtureLocation();
    var mission=coordinator.Start(new StartMissionRequest("SYNTHETIC BROWSER FIXTURE — "+kind,Instruments:[new(id,true)]));
    try
    {
    var time=DateTimeOffset.UtcNow;var frame=new TelemetryFrame(time,TelemetrySource.Simulated,"SYNTHETIC browser fixture, no MSFS",40,-75,1000,328.0839895,140,150,160,0,0,0,0,0);
    coordinator.Apply(new(new(ConnectionState.Connected,TelemetrySource.Simulated,"Synthetic browser fixture",time),frame));
    var deadline = System.Diagnostics.Stopwatch.StartNew();
    while(science.Products(mission.Id).Length==0)
    {
        if(deadline.Elapsed > TimeSpan.FromSeconds(10)) throw new TimeoutException("Synthetic remote fixture did not publish: " + System.Text.Json.JsonSerializer.Serialize(coordinator.Snapshot().Research, WireJson.Options));
        await Task.Delay(10);
    }
    return new{missionId=mission.Id,product=science.Products(mission.Id).Single()};
    }
    finally { if(coordinator.Snapshot().ActiveMission?.Id == mission.Id) coordinator.End(mission.Id); }
});
app.MapPost("/api/testing/nasa/files/{family}",async(string family,ScientificImportSession session)=>
{
    var item=session.Snapshot().NasaSelection??throw new InvalidOperationException("Choose a NASA granule through the production endpoint first.");
    if(item.Provider!="nasa-"+family)throw new ArgumentException("Fixture family mismatch.");
    var folder=Path.Combine(options.DataDirectory,"nasa-test-inputs",Guid.NewGuid().ToString("N"));
    var header=NasaFixtureFiles.Cube(folder,item,family=="classic"?224:425);
    await session.Select(header);await session.Configure(new(Name:"SYNTHETIC NASA browser test — "+family,Notes:"SYNTHETIC NASA browser test; not genuine numeric or installed acceptance"));
    return session.Snapshot();
});
app.MapPost("/api/testing/guided/{kind}",async(string kind,ScientificImportSession session)=>
{
    var parsed=Enum.Parse<RemoteKind>(kind,true);var folder=Path.Combine(options.DataDirectory,"guided-test-inputs",Guid.NewGuid().ToString("N"));
    _=RemoteFixtureFiles.Create(folder,parsed);
    await session.Select(parsed==RemoteKind.Hyperspectral?Path.Combine(folder,"cube.hdr"):parsed==RemoteKind.Terrain?Path.Combine(folder,"elevation.tif"):folder,parsed);
    await session.Configure(new(Name:"SYNTHETIC UI TEST FIXTURE — "+kind,Provider:"Isolated automated browser fixture",License:"Synthetic test data; not a genuine scientific observation",Notes:"Test-only generated values; no Windows/MSFS acceptance",Unit:parsed==RemoteKind.Terrain?"m":"reflectance",VerticalDatum:"Unknown",SceneId:"synthetic-fixture",Scale:.0001,Offset:0));
    return session.Snapshot();
});
app.MapPost("/api/testing/sources/regions",async(ScienceStore science,string? batch)=>
{
    for(var i=0;i<32;i++){var folder=Path.Combine(options.DataDirectory,"grouped-test-regions",Guid.NewGuid().ToString("N"));var manifest=RemoteFixtureFiles.Create(folder,RemoteKind.Terrain);var value=System.Text.Json.JsonSerializer.Deserialize<ScientificSourceManifest>(File.ReadAllText(manifest),WireJson.Options)!;PreferenceStore.WriteAtomic(manifest,value with{Notes="SYNTHETIC grouping fixture region "+i+" "+(batch is {Length:<=32}&&batch.All(char.IsAsciiLetterOrDigit)?batch:"")});await science.ImportSourceAsync(manifest);}
    return new{synthetic=true,imported=32};
});
app.MapPost("/api/testing/terrain-completion",async(MissionStore missions,ScienceStore science,ILoggerFactory logs)=>{
    try{return await AeroScience.TestHost.TerrainCompletionFixture.Create(missions,science,options.DataDirectory);}
    catch(Microsoft.Data.Sqlite.SqliteException error){
        // Test-only disposable fixture diagnostics. Preserve the failure; never retry
        // a partially seeded mission or hide it from the evidence-byte assertion.
        logs.CreateLogger("AeroScience.TestHost.TerrainCompletionFixture").LogError(error,"Synthetic terrain fixture setup failed: SQLite {Code}/{ExtendedCode}",error.SqliteErrorCode,error.SqliteExtendedErrorCode);
        throw;
    }
});
app.MapPost("/api/testing/lidar-workflow",(MissionStore missions,ScienceStore science)=>AeroScience.TestHost.LidarWorkflowFixture.Create(missions,science,options.DataDirectory));
app.MapPost("/api/testing/lidar-import-selection",async(LidarImportSession session)=>{var path=AeroScience.Tests.LidarFixture.Write(Path.Combine(options.DataDirectory,"synthetic-lidar-local-picker"));await session.Select(path);return session.Snapshot();});
app.Run();
