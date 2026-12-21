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

    [Fact]
    public void LocateAhkModuleRoot_UsesRepoRecordedInRuntimeDirectory()
    {
        // 托盘、AHK 菜单没有 --repo；install.ps1 在运行目录记录的仓库路径要能被面板读到。
        var repoDir = Path.Combine(_tempRoot, "recorded-repo");
        var runtimeDir = Path.Combine(_tempRoot, "recorded-runtime");
        Directory.CreateDirectory(Path.Combine(repoDir, "src"));
        Directory.CreateDirectory(Path.Combine(repoDir, "scripts"));
        Directory.CreateDirectory(runtimeDir);
        File.WriteAllText(Path.Combine(repoDir, "src", "capsflow.ahk"), "; entry");
        File.WriteAllText(Path.Combine(repoDir, "scripts", "deploy.ps1"), "# deploy");
        File.WriteAllText(Path.Combine(runtimeDir, DeploymentRunner.RepoRootRecordFileName), repoDir + "\r\n");

        Assert.Equal(repoDir, DeploymentRunner.ReadRecordedRepoRoot(runtimeDir));
        Assert.Equal(Path.GetFullPath(repoDir), DeploymentRunner.LocateAhkModuleRoot(null, runtimeDir));

        // 记录指向已不存在的目录时不得抛出，也不得当作有效仓库。
        File.WriteAllText(Path.Combine(runtimeDir, DeploymentRunner.RepoRootRecordFileName), Path.Combine(_tempRoot, "missing"));
        Assert.NotEqual(Path.Combine(_tempRoot, "missing"), DeploymentRunner.LocateAhkModuleRoot(null, runtimeDir));
        Assert.Null(DeploymentRunner.ReadRecordedRepoRoot(Path.Combine(_tempRoot, "no-such-runtime")));
    }

    [Fact]
    public void ResolveRuntimeInterpreter_RespectsLocalIniOptInAndFallback()
    {
        var runtimeDir = Path.Combine(_tempRoot, "runtime");
        var uiaDir = Path.Combine(_tempRoot, "trusted");
        Directory.CreateDirectory(runtimeDir);
        Directory.CreateDirectory(uiaDir);

        var normalExe = Path.Combine(runtimeDir, "AutoHotkey.exe");
        var uiaExe = Path.Combine(uiaDir, "AutoHotkey_UIA.exe");
        var localIni = Path.Combine(runtimeDir, "local.ini");
        File.WriteAllText(normalExe, "normal");

        // 1. 无 local.ini 时默认使用普通解释器
        Assert.Equal(normalExe, DeploymentRunner.ResolveRuntimeInterpreter(runtimeDir, uiaExe));

        // 2. EnableUIAccess=0 时使用普通解释器
        File.WriteAllText(localIni, "[UI]\r\nEnableUIAccess=0\r\n", System.Text.Encoding.Unicode);
        Assert.Equal(normalExe, DeploymentRunner.ResolveRuntimeInterpreter(runtimeDir, uiaExe));

        // 3. EnableUIAccess=1 但 UIAccess 解释器不存在时安全降级回普通解释器
        File.WriteAllText(localIni, "[UI]\r\nEnableUIAccess=1 ; opt-in\r\n", System.Text.Encoding.Unicode);
        Assert.Equal(normalExe, DeploymentRunner.ResolveRuntimeInterpreter(runtimeDir, uiaExe));

        // 4. EnableUIAccess=1 且 UIAccess 解释器存在时返回 UIAccess 解释器
        File.WriteAllText(uiaExe, "uia");
        Assert.Equal(Path.GetFullPath(uiaExe), DeploymentRunner.ResolveRuntimeInterpreter(runtimeDir, uiaExe));
    }

    public void Dispose()
    {
        if (Directory.Exists(_tempRoot))
        {
            Directory.Delete(_tempRoot, recursive: true);
        }
    }
}
