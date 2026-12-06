using AeroScience.Engine;
using System.Security.Cryptography;
using Xunit;

namespace AeroScience.Tests;

public sealed class Beta082UpgradeTests
{
    private readonly string root = Path.Combine(Path.GetTempPath(), "beta082-" + Guid.NewGuid().ToString("N"));

    [Fact]
    public void TesterReleaseRetainsTheExistingBetaIdentity()
    {
        var old = new ApplicationProfile(false, Beta081: true);
        var current = new ApplicationProfile(false, Beta082: true);
        Assert.Equal("0.8.2-beta.1", current.TesterVersion);
        Assert.Equal("AeroScience.Beta.0_8_1.Session", current.SessionCookieName);
        Assert.Equal("AeroScienceBetaV081", current.ToolbarFolder);
        Assert.True(current.SupportsCustomBetaStorage);
        Assert.Equal(old.ConfigurationDirectory, current.ConfigurationDirectory);
        Assert.Equal(old.ToolbarPackage, current.ToolbarPackage);
        Assert.Equal(old.Port, current.Port);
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
    public void ToolbarOwnershipRejectsUnknownOrChangedCommunityContent()
    {
        Directory.CreateDirectory(root);
        try
        {
            var file = Path.Combine(root, "manifest.json");
            File.WriteAllText(file, "fixture");
            var receipt = new Dictionary<string, string> { ["manifest.json"] = Convert.ToHexString(SHA256.HashData(File.ReadAllBytes(file))) };
            var files = new Dictionary<string, string> { ["manifest.json"] = file };
            BetaToolbarOwnership.Verify(files, receipt);
            Assert.Throws<IOException>(() => BetaToolbarOwnership.Verify(files, null));
            File.WriteAllText(file, "changed");
            Assert.Throws<IOException>(() => BetaToolbarOwnership.Verify(files, receipt));
            Assert.Equal("changed", File.ReadAllText(file));
        }
        finally { Directory.Delete(root, recursive: true); }
    }
}
