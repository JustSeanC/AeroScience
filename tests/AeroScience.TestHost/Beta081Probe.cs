using System.Diagnostics;
using System.Reflection;
using System.Runtime.Loader;
using System.Security.Cryptography;
using System.Text.Json;
using AeroScience.Engine;

// Maintainer-only inspection. Never shipped as a launcher and never opens a user profile.
internal static class Beta081Probe
{
    internal static void Inspect(string path,string source, bool beta082 = false)
    {
        var patch = beta082 ? 2 : 1;
        var version = beta082 ? "0.8.2-beta.1" : ApplicationProfile.Beta081Version;
        path=Path.GetFullPath(path);var folder=Path.GetDirectoryName(path)!;
        var context=new AssemblyLoadContext("beta081-published-metadata",isCollectible:true);
        try
        {
            string Hash(string name)=>Convert.ToHexStringLower(SHA256.HashData(File.ReadAllBytes(Path.Combine(folder,name))));
            var assemblies=new Dictionary<string,string>();
            foreach(var name in new[]{"AeroScience","AeroScience.Engine","AeroScience.Missions","AeroScience.Shared","AeroScience.Telemetry","AeroScience.XPlane","AeroScience.SimConnect"})
            {
                var assembly=context.LoadFromAssemblyPath(Path.Combine(folder,name+".dll"));
                if(assembly.GetName().Version!=new Version(0,8,patch,0)||assembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion!=version+"+"+source)
                    throw new IOException("Published beta081 assembly version/source differs: "+name);
                assemblies[name]=Hash(name+".dll");
            }
            var engine=context.Assemblies.Single(a=>a.GetName().Name=="AeroScience.Engine");var profile=ApplicationProfile.FromAssembly(engine);
            var executable=FileVersionInfo.GetVersionInfo(Path.Combine(folder,"AeroScience.exe"));
            if((beta082 ? !profile.Beta082 : !profile.Beta081)||profile.Validation||profile.Port!=5091+patch||profile.ToolbarPackage!=$"aeroscience-beta-v0-8-{patch}-toolbar"
                ||executable.FileVersion!=$"0.8.{patch}.1"||executable.ProductVersion!=version+"+"+source||executable.ProductName!=profile.Name)
                throw new IOException("Actual Windows beta081 executable/profile metadata differs.");
            var missions=context.Assemblies.Single(a=>a.GetName().Name=="AeroScience.Missions");var lidar=missions.GetType("AeroScience.Missions.LidarRuntimeIdentity",true)!;
            string Constant(string key)=>(string)lidar.GetField(key,BindingFlags.Static|BindingFlags.NonPublic)!.GetRawConstantValue()!;
            var shared=context.Assemblies.Single(a=>a.GetName().Name=="AeroScience.Shared");var resources=new Dictionary<string,string>();
            foreach(var name in new[]{"manifest","schema","en-US","es-ES","fr-FR","de-DE","pt-BR"})
            {using var stream=shared.GetManifestResourceStream("AeroScience.Presentation."+name+".json")??throw new IOException("Missing embedded beta locale.");resources[name]=Convert.ToHexStringLower(SHA256.HashData(stream));}
            Console.WriteLine(JsonSerializer.Serialize(new{profile=profile.BuildProfile,version,channel="beta",source_commit=source,
                configuration_directory="%LOCALAPPDATA%/"+profile.Folder,registry_key=profile.RegistryKey,port=profile.Port,cookie=profile.SessionCookieName,
                command_event=profile.CommandEvent,reply_event=profile.ReplyEvent,mutex=ApplicationProfile.DesktopMutex,
                engine_sha256=Hash("AeroScience.Engine.dll"),assemblies,lidar_source=Constant("Source"),lidar_sha256=Constant("Sha256"),
                desktop_sha256=Hash("AeroScience.exe"),desktop_file_version=executable.FileVersion,desktop_product_version=executable.ProductVersion,
                desktop_product_name=executable.ProductName,presentation_resources=resources,installed_acceptance="Not Tested"}));
        }finally{context.Unload();}
    }
}
