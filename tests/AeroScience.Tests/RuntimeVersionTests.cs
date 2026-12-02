using System.Reflection;
using System.Reflection.Emit;
using AeroScience.Engine;
using Xunit;

namespace AeroScience.Tests;

public sealed class RuntimeVersionTests
{
    [Theory]
    [InlineData("0.8.1-beta.1+abc123", "0.8.1-beta.1")]
    [InlineData("9.4.2-development+fixture", "9.4.2-development")]
    public void DisplayVersionUsesActualAssemblyIdentityAndRetainsPrerelease(string identity,string expected)
    {
        var assembly=AssemblyBuilder.DefineDynamicAssembly(new AssemblyName("DisposableVersion"+Guid.NewGuid().ToString("N")),AssemblyBuilderAccess.Run);
        assembly.SetCustomAttribute(new CustomAttributeBuilder(typeof(AssemblyInformationalVersionAttribute).GetConstructor([typeof(string)])!,[identity]));
        Assert.Equal(expected,ApplicationUpdates.AssemblyVersion(assembly));
    }

    [Fact] public void MissingInformationalIdentityUsesTheActualAssemblyVersion()
    {
        var assembly=AssemblyBuilder.DefineDynamicAssembly(new AssemblyName("DisposableVersion"+Guid.NewGuid().ToString("N")){Version=new Version(9,4,2,0)},AssemblyBuilderAccess.Run);
        Assert.Equal("9.4.2",ApplicationUpdates.AssemblyVersion(assembly));
    }
}
