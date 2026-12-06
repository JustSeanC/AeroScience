using System.Reflection;
using System.Text.Json;
using AeroScience.Missions;

namespace AeroScience.Engine;

// Selected at compilation, never by editable preferences or a command-line switch.
public sealed record ApplicationProfile(bool Validation, string ValidationVersion = "0.7.0", string? Instance = null, bool Beta080 = false, bool Candidate081 = false, bool Beta081 = false, bool Beta082 = false)
{
    public const string BetaVersion = "0.8.0-beta.1";
    public const string Beta081Version = "0.8.1-beta.1";
    public bool TesterBeta => Beta080 || Beta081 || Beta082;
    public bool SupportsCustomBetaStorage => Beta081 || Beta082;
    public string BuildProfile => NativeDevelopment ? "local-development" : Beta082 ? "beta082" : Beta081 ? "beta081" : Beta080 ? "beta080" : Validation ? "validation" : "production";
    public string ToolbarVariant => Beta082 ? "toolbar-beta-082" : Beta081 ? "toolbar-beta-081" : Native081 ? "toolbar-candidate-081" : Beta080 ? "toolbar-beta-080" : Native080 ? "toolbar-validation-080" : Validation ? "toolbar-validation" : "toolbar-full";
    public static bool LocalDevelopment { get; } = typeof(ApplicationProfile).Assembly.GetCustomAttributes<AssemblyMetadataAttribute>()
        .Any(a => a.Key == "AeroScienceLocalDevelopment" && a.Value == "true");
    public static bool LocalOffline => LocalDevelopment && Environment.GetEnvironmentVariable("AEROSCIENCE_P08_SIMULATOR") == "Offline";
    public string TesterVersion => Beta082 ? "0.8.2-beta.1" : Beta081 ? Beta081Version : BetaVersion;
    public bool Isolated => Validation || TesterBeta;
    public string Channel => TesterBeta ? "beta" : Validation ? "validation" : "prerelease";
    public static ApplicationProfile Current { get; } = FromAssembly(typeof(ApplicationProfile).Assembly);
    public static ApplicationProfile FromAssembly(Assembly assembly)
    {
        var metadata=assembly.GetCustomAttributes<AssemblyMetadataAttribute>().GroupBy(a=>a.Key).ToDictionary(g=>g.Key,g=>g.Last().Value);
        if((metadata.GetValueOrDefault("AeroScienceProfile") is "beta081" or "beta082") && assembly.GetCustomAttributes<AssemblyMetadataAttribute>().Count(a=>a.Key=="AeroScienceProfile")!=1)
            throw new InvalidOperationException("Beta081 cannot adopt another compiled profile.");
        return new(metadata.GetValueOrDefault("AeroScienceProfile") is "validation" or "candidate081",
            metadata.GetValueOrDefault("AeroScienceValidationVersion")??"0.7.0",metadata.GetValueOrDefault("AeroScienceValidationInstance"),metadata.GetValueOrDefault("AeroScienceProfile")=="beta080",metadata.GetValueOrDefault("AeroScienceProfile")=="candidate081",metadata.GetValueOrDefault("AeroScienceProfile")=="beta081",metadata.GetValueOrDefault("AeroScienceProfile")=="beta082");
    }
    private bool NativeDevelopment => LocalDevelopment && Native081;
    public bool Native081 => Candidate081 && Validation && !Beta080 && ValidationVersion=="0.8.1"
        ? true : Candidate081 ? throw new InvalidOperationException("Invalid compiled v0.8.1 candidate profile.") : false;
    public bool Native080 => !Native081 && Validation && (ValidationVersion switch
    { "0.8.0" => true, "0.7.0" => false, _ => throw new InvalidOperationException("Unknown compiled validation profile.") });
    private string PrivateInstance => Guid.TryParseExact(Instance,"N",out var id)&&id!=Guid.Empty&&Instance==id.ToString("N")
        ? Instance : throw new InvalidOperationException(Native081?"The v0.8.1 candidate requires a compiled, nonempty attempt identity.":"The 0.8.0 private build requires a compiled, nonempty attempt identity.");
    public string Name => NativeDevelopment ? "AeroScience Local Development ["+PrivateInstance[..8]+"]" : Beta082 ? "AeroScience v0.8.2 Beta 1" : Beta081 ? "AeroScience v0.8.1 Beta 1" : Native081 ? "AeroScience 0.8.1 Candidate ["+PrivateInstance[..8]+"]" : Beta080 ? "AeroScience v0.8.0 Beta 1" : Native080 ? "AeroScience 0.8.0 Validation ["+PrivateInstance[..8]+"]" : Validation ? "AeroScience 0.7.0 Validation" : "AeroScience";
    public string Folder => NativeDevelopment ? Path.Combine("AeroScience-Development-v0.8.2",PrivateInstance) : Beta082 ? "AeroScience-Beta-v0.8.2" : Beta081 ? "AeroScience-Beta-v0.8.1" : Native081 ? Path.Combine("AeroScience-Candidate-v0.8.1",PrivateInstance) : Beta080 ? "AeroScience-Beta-v0.8.0" : Native080 ? Path.Combine("AeroScience-Validation-v0.8.0",PrivateInstance) : Validation ? "AeroScience-Validation-v0.7.0" : "AeroScience";
    public string ConfigurationDirectory => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), Folder);
    public string RegistryKey => NativeDevelopment ? @"Software\AeroScience\Development\v0.8.2\"+PrivateInstance : Beta082 ? @"Software\AeroScience\Beta\v0.8.2" : Beta081 ? @"Software\AeroScience\Beta\v0.8.1" : Native081 ? @"Software\AeroScience\Candidate\v0.8.1\"+PrivateInstance : Beta080 ? @"Software\AeroScience\Beta\v0.8.0" : Native080 ? @"Software\AeroScience\Validation\v0.8.0\"+PrivateInstance : Validation ? @"Software\AeroScience\Validation\v0.7.0" : @"Software\AeroScience";
    public int Port => Beta082 ? 5093 : Beta081 ? 5092 : Native081 ? 5091 : Beta080 ? 5089 : Native080 ? 5088 : Validation ? 5086 : 5080;
    // Deliberately shared: preserve the older application's exclusion mechanism.
    public const string DesktopMutex = @"Local\AeroScience.Desktop";
    public string ToolbarPackage => NativeDevelopment ? "aeroscience-development-v0-8-2-toolbar" : Beta082 ? "aeroscience-beta-v0-8-2-toolbar" : Beta081 ? "aeroscience-beta-v0-8-1-toolbar" : Native081 ? "aeroscience-candidate-v0-8-1-toolbar" : Beta080 ? "aeroscience-beta-v0-8-0-toolbar" : Native080 ? "aeroscience-validation-v0-8-0-toolbar" : Validation ? "aeroscience-validation-v0-7-0-toolbar" : "aeroscience-toolbar";
    public string ToolbarTitle => NativeDevelopment ? Name : Beta082 ? Name : Beta081 ? Name : Native081 ? "AeroScience 0.8.1 Candidate" : Beta080 ? "AeroScience v0.8.0 Beta 1" : Native080 ? "AeroScience 0.8.0 Validation" : Validation ? "AeroScience 0.7.0 Validation" : "AeroScience";
    public string ToolbarFolder => NativeDevelopment ? "AeroScienceDevelopmentV082" : Beta082 ? "AeroScienceBetaV082" : Beta081 ? "AeroScienceBetaV081" : Native081 ? "AeroScienceCandidateV081" : Beta080 ? "AeroScienceBetaV080" : Native080 ? "AeroScienceValidationV080" : Validation ? "AeroScienceValidationV070" : "AeroScience";
    public string ToolbarRegistrationPath => NativeDevelopment ? "InGamePanels/aeroscience_development_v082_panel.spb" : Beta082 ? "InGamePanels/aeroscience_beta_v082_panel.spb" : Beta081 ? "InGamePanels/aeroscience_beta_v081_panel.spb" : Native081 ? "InGamePanels/aeroscience_candidate_v081_panel.spb" : Beta080 ? "InGamePanels/aeroscience_beta_v080_panel.spb" : Native080 ? "InGamePanels/aeroscience_validation_v080_panel.spb" : Validation ? "InGamePanels/aeroscience_validation_v070_panel.spb" : "InGamePanels/aeroscience_panel.spb";
    public string CommandEvent => NativeDevelopment ? "AeroScience.Development.0_8_2.Command.v1" : Beta082 ? "AeroScience.Beta.0_8_2.Command.v1" : Beta081 ? "AeroScience.Beta.0_8_1.Command.v1" : Native081 ? "AeroScience.Candidate.0_8_1.Command.v1" : Beta080 ? "AeroScience.Beta.0_8_0.Command.v1" : Native080 ? "AeroScience.Validation.0_8_0.Command.v1" : Validation ? "AeroScience.Validation.0_7_0.Command.v1" : "AeroScience.Command.v1";
    public string ReplyEvent => NativeDevelopment ? "AeroScience.Development.0_8_2.Reply.v1" : Beta082 ? "AeroScience.Beta.0_8_2.Reply.v1" : Beta081 ? "AeroScience.Beta.0_8_1.Reply.v1" : Native081 ? "AeroScience.Candidate.0_8_1.Reply.v1" : Beta080 ? "AeroScience.Beta.0_8_0.Reply.v1" : Native080 ? "AeroScience.Validation.0_8_0.Reply.v1" : Validation ? "AeroScience.Validation.0_7_0.Reply.v1" : "AeroScience.Reply.v1";
    public string SessionCookieName => NativeDevelopment ? "AeroScience.Development.0_8_2."+PrivateInstance+".Session" : Beta082 ? "AeroScience.Beta.0_8_2.Session" : Beta081 ? "AeroScience.Beta.0_8_1.Session" : Native081 ? "AeroScience.Candidate.0_8_1."+PrivateInstance+".Session" : Beta080 ? "AeroScience.Beta.0_8_0.Session" : Native080 ? "AeroScience.Validation.0_8_0."+PrivateInstance+".Session" : Validation ? "AeroScience.Validation.0_7_0.Session" : AccessControl.CookieName;
    public EngineOptions EngineOptions(AppPreferences preferences)
    {
        var simulator = SimulatorPreferences.Effective(preferences.Simulator);
        return new()
        {
        Telemetry = simulator.Id == SimulatorPreferences.XPlane12 ? "XPlane" : "SimConnect",
        XPlanePort = simulator.XPlanePort, EnableToolbarBridge = simulator.Id == SimulatorPreferences.Msfs2024,
        ConfigurationDirectory=ConfigurationDirectory, DataDirectory=preferences.MissionDirectory,
        ScienceLibraryDirectory=preferences.ScienceLibraryDirectory, Port=Port, RequireExistingDatabase=true,
        EnableLan=preferences.EnableLan,LanAddress=preferences.LanAddress,SamplingIntervalMs=preferences.SamplingIntervalMs
        };
    }
    public PreferenceStore Preferences(string? configurationDirectory = null, AppPreferences? defaults = null)
    {
        var directory=configurationDirectory??ConfigurationDirectory;
        if(Isolated && !Path.TrimEndingDirectorySeparator(Path.GetFullPath(directory)).Equals(Path.TrimEndingDirectorySeparator(Path.GetFullPath(ConfigurationDirectory)),StringComparison.OrdinalIgnoreCase))
            throw new IOException($"{Name} must use its own settings folder: {ConfigurationDirectory}. Existing settings were not opened.");
        if(Native080||Native081)ValidatePrivateMarker(directory);
        // Tester-selected data may live on another local drive. Settings, source
        // identity and ports remain isolated; private/legacy profiles keep confinement.
        return new(directory, Isolated && !SupportsCustomBetaStorage ? ConfigurationDirectory : null, defaults,
            excludedDirectories:SupportsCustomBetaStorage?NativeValidationPaths.ProtectedStorageRoots(ConfigurationDirectory):null);
    }
    public void ValidatePrivateMarker(string directory)
    {
        if(!Native080&&!Native081)return;
        new PreferenceStore(directory,directory).ValidateDirectory(directory);
        var marker=Path.Combine(directory,Native081?"candidate-profile.json":"validation-profile.json");
        if(!File.Exists(marker)||(File.GetAttributes(marker)&FileAttributes.ReparsePoint)!=0||Native081&&new FileInfo(marker).Length>65536)
            throw new IOException(NativeDevelopment ? "Start this profile through Start-LocalDevelopment.ps1." : Native081?"Start this candidate through Start-081Candidate.ps1; its isolated profile has not been verified.":"Start this private build through Start-080Validation.ps1; its isolated profile has not been verified.");
        using var doc=JsonDocument.Parse(File.ReadAllText(marker));var root=doc.RootElement;
        if(!root.TryGetProperty("version",out var version)||version.ValueKind!=JsonValueKind.Number||!version.TryGetInt32(out var value)||value!=1
            ||!root.TryGetProperty("source_commit",out var source)||source.ValueKind!=JsonValueKind.String||source.GetString()!=SourceCommit
            ||!root.TryGetProperty("instance",out var instance)||instance.ValueKind!=JsonValueKind.String||instance.GetString()!=PrivateInstance)
            throw new IOException("Private profile identity differs from this compiled attempt. Existing data was not opened.");
    }
    public static string SourceCommit => typeof(ApplicationProfile).Assembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion.Split('+').LastOrDefault() ?? "unknown";
    public string? AuthorizeToolbar(string command)
    {
        if(TesterBeta)
        {
            using var data=JsonDocument.Parse(command);var body=data.RootElement;
            return body.TryGetProperty("betaSource",out var betaSource)&&betaSource.ValueKind==JsonValueKind.String&&betaSource.GetString()==SourceCommit
                &&body.TryGetProperty("betaVersion",out var betaVersion)&&betaVersion.ValueKind==JsonValueKind.String&&betaVersion.GetString()==TesterVersion
                ? null : "Beta toolbar source mismatch. Close MSFS and install the matching Beta 1 toolbar from Settings.";
        }
        if(!Validation)return null;
        using var json=JsonDocument.Parse(command);var root=json.RootElement;
        return root.TryGetProperty("validationSource",out var source) && source.ValueKind==JsonValueKind.String && source.GetString()==SourceCommit
            && (!(Native080||Native081)||root.TryGetProperty("validationInstance",out var instance)&&instance.ValueKind==JsonValueKind.String&&instance.GetString()==PrivateInstance)
            ? null : "Validation toolbar source mismatch. Install this candidate's matching validation toolbar in Settings.";
    }
    public void ValidateEngine(EngineOptions options)
    {
        if (!Isolated) return;
        if (options.Port != Port || options.ConfigurationDirectory is null ||
            !Path.GetFullPath(options.ConfigurationDirectory).Equals(Path.GetFullPath(ConfigurationDirectory), StringComparison.OrdinalIgnoreCase))
            throw new IOException(SupportsCustomBetaStorage?$"{Name} requires its own settings folder and port {Port}. Existing settings were not opened.":$"Validation requires its isolated configuration root and port {Port}. Production was not opened.");
        var preferences = Preferences();
        preferences.ValidateDirectory(options.DataDirectory);
        preferences.ValidateDirectory(options.ScienceLibraryDirectory ?? throw new IOException("Validation requires an explicit isolated science library."));
    }
}
