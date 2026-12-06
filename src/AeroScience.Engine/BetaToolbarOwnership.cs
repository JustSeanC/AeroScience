using System.Security.Cryptography;
using System.Text.Json;
using AeroScience.Missions;

namespace AeroScience.Engine;

internal static class BetaToolbarOwnership
{
    public static string ReceiptPath(string community) => Path.Combine(Path.GetDirectoryName(Path.GetFullPath(community))!,
        ".aeroscience-beta-toolbar-" + Path.GetFileName(community).ToLowerInvariant() + ".json");

    public static Dictionary<string, string>? Read(string path)
    {
        StorageManager.ValidateLocalPath(path);
        if (!File.Exists(path)) return null;
        var file = new FileInfo(path);
        if ((file.Attributes & FileAttributes.ReparsePoint) != 0 || file.Length > 65536)
            throw new IOException("The beta toolbar ownership receipt is invalid.");
        return JsonSerializer.Deserialize<Dictionary<string, string>>(File.ReadAllText(path))
            ?? throw new IOException("The beta toolbar ownership receipt is invalid.");
    }

    public static void Verify(IReadOnlyDictionary<string, string> installed, Dictionary<string, string>? previous)
    {
        using var resource = typeof(BetaToolbarOwnership).Assembly.GetManifestResourceStream("AeroScience.Beta081ToolbarOwnership.json")!;
        var legacy = JsonSerializer.Deserialize<Dictionary<string, string>>(resource)!;
        if (Matches(installed, legacy) || previous is not null && Matches(installed, previous)) return;
        throw new IOException("The existing toolbar differs from an owned beta package. Its files were preserved.");
    }

    private static bool Matches(IReadOnlyDictionary<string, string> installed, Dictionary<string, string> receipt)
    {
        if (receipt.Count == 0 || installed.Count != receipt.Count) return false;
        foreach (var (name, expected) in receipt)
        {
            if (!installed.TryGetValue(name, out var path)) return false;
            using var file = File.OpenRead(path);
            if (!string.Equals(Convert.ToHexString(SHA256.HashData(file)), expected, StringComparison.OrdinalIgnoreCase)) return false;
        }
        return true;
    }
}
