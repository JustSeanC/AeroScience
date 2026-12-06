using System.Text.Json;
using AeroScience.Missions;

namespace AeroScience.Engine;

// Shared destination guard for private profiles and tester storage/toolbars.
public static class NativeValidationPaths
{
    public static void ValidateCommunity(string community,string bundle,IEnumerable<string>? protectedRoots=null)
    {
        var selected=Path.TrimEndingDirectorySeparator(Path.GetFullPath(community));
        if(!Directory.Exists(selected)||!(Path.GetFileName(selected).Equals("Community",StringComparison.OrdinalIgnoreCase)
            ||Path.GetFileName(selected).Equals("Community2024",StringComparison.OrdinalIgnoreCase)))
            throw new IOException("Select the actual existing MSFS Community/Community2024 folder; a data or application folder is not a package destination.");
        StorageManager.ValidateLocalPath(selected);
        var roots=protectedRoots??KnownDataRoots();
        foreach(var root in roots.Append(Path.GetDirectoryName(Path.GetFullPath(bundle))!))
        {
            var other=Path.TrimEndingDirectorySeparator(Path.GetFullPath(root));
            if(selected.Equals(other,StringComparison.OrdinalIgnoreCase)||selected.StartsWith(other+Path.DirectorySeparatorChar,StringComparison.OrdinalIgnoreCase)
                ||other.StartsWith(selected+Path.DirectorySeparatorChar,StringComparison.OrdinalIgnoreCase))
                throw new IOException("The selected Community folder overlaps an application, validation profile or scientific data root. Existing files were preserved.");
        }
    }
    public static IEnumerable<string> ProtectedStorageRoots(string ownConfigurationDirectory, IEnumerable<string>? profileRoots=null)
        => KnownDataRoots(profileRoots,ownConfigurationDirectory);
    private static IEnumerable<string> KnownDataRoots(IEnumerable<string>? profileRoots=null,string? excludeConfiguration=null)
    {
        var local=Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        var roots=new List<string>{Path.Combine(local,"AeroScience"),Path.Combine(local,"Programs","AeroScience")};
        roots.Add(Path.Combine(local,"AeroScience-Beta-v0.8.0"));
        roots.Add(Path.Combine(local,"AeroScience-Candidate-v0.8.1"));
        roots.Add(Path.Combine(local,"AeroScience-Development-v0.8.2"));
        roots.Add(Path.Combine(local,"AeroScience-Beta-v0.8.1"));
        roots.Add(Path.Combine(local,"AeroScience-Beta-v0.8.2"));
        roots.Add(Path.Combine(local,"Programs","AeroScience-Beta-v0.8.2"));
        roots.Add(Path.Combine(local,"Programs","AeroScience-Beta-v0.8.1"));
        roots.Add(Path.Combine(local,"Programs","AeroScience-Beta-v0.8.0"));
        foreach(var version in new[]{"0.7.0","0.8.0","0.8.1"})roots.Add(Path.Combine(local,"AeroScience-Validation-v"+version));
        if(Directory.Exists(local))roots.AddRange(Directory.EnumerateDirectories(local,"AeroScience-Validation-*"));
        if(profileRoots is not null)roots=profileRoots.ToList();
        if(excludeConfiguration is not null)roots.RemoveAll(p=>Path.TrimEndingDirectorySeparator(Path.GetFullPath(p)).Equals(Path.TrimEndingDirectorySeparator(Path.GetFullPath(excludeConfiguration)),StringComparison.OrdinalIgnoreCase));
        foreach(var root in roots.ToArray())
        {
            var settings=Path.Combine(root,"settings.json");if(!File.Exists(settings))continue;
            if((File.GetAttributes(settings)&FileAttributes.ReparsePoint)!=0||new FileInfo(settings).Length>65536)throw new IOException("Protected settings need local inspection before choosing a storage or toolbar destination.");
            using var doc=JsonDocument.Parse(File.ReadAllText(settings));
            foreach(var name in new[]{"MissionDirectory","ScienceLibraryDirectory"})
                if(doc.RootElement.TryGetProperty(name,out var value)&&value.ValueKind==JsonValueKind.String&&value.GetString() is {} path)roots.Add(path);
        }
        return roots;
    }
}
