namespace AhkBridge.Tests;

public sealed class DeploymentRunnerTests : IDisposable
{
    private readonly string _tempRoot = Path.Combine(Path.GetTempPath(), "capsflow-ahk-deploy-loc-" + Guid.NewGuid().ToString("N"));

    [Fact]
    public void LocateAhkModuleRoot_FindsModuleFromRepoRoot()
    {
        var moduleDir = _tempRoot;
        Directory.CreateDirectory(Path.Combine(moduleDir, "src"));
        Directory.CreateDirectory(Path.Combine(moduleDir, "scripts"));
        File.WriteAllText(Path.Combine(moduleDir, "src", "capsflow.ahk"), "; entry");
        File.WriteAllText(Path.Combine(moduleDir, "scripts", "deploy.ps1"), "# deploy");

        var resolved = DeploymentRunner.LocateAhkModuleRoot(_tempRoot);

        Assert.Equal(Path.GetFullPath(moduleDir), resolved);
    }

    [Fact]
    public void RuntimeConfig_SelectsItsOwnInstallationDirectory()
    {
        Directory.CreateDirectory(_tempRoot);
        File.WriteAllText(Path.Combine(_tempRoot, "role.txt"), "Remote");

        Assert.Equal(Path.GetFullPath(_tempRoot),
            DeploymentRunner.ResolveDefaultDestinationDirectory(Path.Combine(_tempRoot, "remote-bridge.ini")));
    }

    [Theory]
    [InlineData("host", "Host", "操作电脑")]
    [InlineData("remote", "Remote", "远程电脑")]
    public void ReadLocalRole_NormalizesRoleFromFile(string fileValue, string expectedRole, string expectedDisplayName)
    {
        Directory.CreateDirectory(_tempRoot);
        File.WriteAllText(Path.Combine(_tempRoot, "role.txt"), fileValue + "\r\n");

        var role = DeploymentRunner.ReadLocalRole(_tempRoot);

        Assert.Equal(expectedRole, role);
        Assert.Equal(expectedDisplayName, DeploymentRunner.GetRoleDisplayName(role));
    }

    [Fact]
    public void BuildStartupScriptArgs_MapsVerbsAndOptionsCorrectly()
    {
        var statusArgs = DeploymentRunner.BuildStartupScriptArgs(new[] { "status" });
        Assert.Equal(new[] { "-Action", "Status" }, statusArgs);

        var enableArgs = DeploymentRunner.BuildStartupScriptArgs(new[] { "enable", "--start" });
        Assert.Equal(new[] { "-Action", "Enable", "-StartProcess" }, enableArgs);

        var explicitActionArgs = DeploymentRunner.BuildStartupScriptArgs(new[] { "-Action", "Status" });
        Assert.Equal(new[] { "-Action", "Status" }, explicitActionArgs);

        var optionsArgs = DeploymentRunner.BuildStartupScriptArgs(new[] { "disable", "--dest", @"C:\Ahk", "--ahk", @"C:\Ahk\AutoHotkey.exe" });
        Assert.Equal(new[] { "-Action", "Disable", "-DestinationDirectory", @"C:\Ahk", "-AutoHotkeyPath", @"C:\Ahk\AutoHotkey.exe" }, optionsArgs);
    }

    [Fact]
    public async Task RunScriptStreamingAsync_UsesRepositoryRootAsWorkingDirectory()
    {
        var moduleDir = Path.Combine(_tempRoot, "nested", "CapsFlow-AHK");
        Directory.CreateDirectory(Path.Combine(moduleDir, "scripts"));
        File.WriteAllText(Path.Combine(moduleDir, "scripts", "probe-cwd.ps1"), "[Console]::Out.WriteLine((Get-Location).Path)");

        var lines = new List<string>();
        var exitCode = await DeploymentRunner.RunScriptStreamingAsync(
            moduleDir,
            Path.Combine("scripts", "probe-cwd.ps1"),
            Array.Empty<string>(),
            (line, isErr) => { if (!isErr) lines.Add(line); });

        Assert.Equal(0, exitCode);
        Assert.Equal(new[] { Path.GetFullPath(moduleDir) }, lines);
    }

    public void Dispose()
    {
        if (Directory.Exists(_tempRoot))
        {
            Directory.Delete(_tempRoot, recursive: true);
        }
    }
}
