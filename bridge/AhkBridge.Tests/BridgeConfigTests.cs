using System.Net;

namespace AhkBridge.Tests;

public sealed class BridgeConfigTests : IDisposable
{
    private readonly string _tempDir = Path.Combine(Path.GetTempPath(), "capsflow-ahk-bridge-cfg-" + Guid.NewGuid().ToString("N"));

    [Fact]
    public void WriteDefaultConfig_ThenLoad_PreservesTokenAndDefaults()
    {
        Directory.CreateDirectory(_tempDir);
        var iniPath = Path.Combine(_tempDir, "remote-bridge.ini");

        var token = BridgeConfig.WriteDefaultConfig(iniPath, "0.0.0.0", 20123);
        var loaded = BridgeConfig.Load(iniPath);

        Assert.True(loaded.Enabled);
        Assert.Equal(IPAddress.Any, loaded.ListenAddress);
        Assert.Equal(20123, loaded.Port);
        Assert.Equal(token, loaded.Token);
        Assert.True(loaded.ValidateToken(token));
        Assert.False(loaded.ValidateToken(token + "x"));
    }

    [Fact]
    public void Load_NonLoopbackWithoutToken_ThrowsSecurityError()
    {
        Directory.CreateDirectory(_tempDir);
        var iniPath = Path.Combine(_tempDir, "remote-bridge.ini");
        File.WriteAllText(iniPath, """
[Bridge]
Enabled=true
ListenAddress=0.0.0.0
Port=19847
Token=
""");

        var ex = Assert.Throws<InvalidOperationException>(() => BridgeConfig.Load(iniPath));
        Assert.Contains("Token", ex.Message);
    }

    [Fact]
    public void Load_ParsesTargetsAndInlineComments()
    {
        Directory.CreateDirectory(_tempDir);
        var iniPath = Path.Combine(_tempDir, "remote-bridge.ini");
        File.WriteAllText(iniPath, """
[Bridge]
Enabled=true
ListenAddress=127.0.0.1 ; loopback only
Port=19999
Token=abc123
AllowDirectHostFallback=true
DefaultTargetPort=20001

[Targets]
Office-PC=http://100.64.0.10:19847/
Default=http://100.64.0.10:19847
""");

        var config = BridgeConfig.Load(iniPath);

        Assert.Equal(IPAddress.Loopback, config.ListenAddress);
        Assert.Equal(19999, config.Port);
        Assert.True(config.AllowDirectHostFallback);
        Assert.Equal(20001, config.DefaultTargetPort);
        Assert.Equal("http://100.64.0.10:19847", config.Targets["office-pc"]);
        Assert.Equal("http://100.64.0.10:19847", config.Targets["Default"]);
    }

    [Fact]
    public void Save_ThenLoad_RoundTripsAllFieldsAndTargets()
    {
        Directory.CreateDirectory(_tempDir);
        var iniPath = Path.Combine(_tempDir, "remote-bridge.ini");
        var cfg = new BridgeConfig
        {
            Enabled = true,
            ListenAddress = IPAddress.Any,
            Port = 20456,
            DefaultTargetPort = 20457,
            Token = "secret-token-xyz",
            AutoStartOnHost = false,
            AutoStartTrayOnRemote = true,
            AutoDetectHostFromRdp = false,
            AllowDirectHostFallback = true,
            TargetScriptName = "Custom.ahk",
            Targets = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase)
            {
                ["Host"] = "http://192.168.1.10:20456/"
            }
        };

        BridgeConfig.Save(iniPath, cfg);
        var loaded = BridgeConfig.Load(iniPath);

        Assert.Contains("AutoStartTrayOnRemote=true", File.ReadLines(iniPath));
        Assert.True(loaded.Enabled);
        Assert.Equal(IPAddress.Any, loaded.ListenAddress);
        Assert.Equal(20456, loaded.Port);
        Assert.Equal(20457, loaded.DefaultTargetPort);
        Assert.Equal("secret-token-xyz", loaded.Token);
        Assert.False(loaded.AutoStartOnHost);
        Assert.True(loaded.AutoStartTrayOnRemote);
        Assert.False(loaded.AutoDetectHostFromRdp);
        Assert.True(loaded.AllowDirectHostFallback);
        Assert.Equal("Custom.ahk", loaded.TargetScriptName);
        Assert.Equal("http://192.168.1.10:20456", loaded.Targets["host"]);
    }

    [Fact]
    public void ResolveDefaultConfigPath_InsideBridgeDirectory_ResolvesParentAhkRoot()
    {
        var bridgeDir = Path.Combine(_tempDir, "bridge");
        Directory.CreateDirectory(bridgeDir);

        var resolved = Program.ResolveDefaultConfigPath(bridgeDir);

        Assert.Equal(Path.Combine(Path.GetFullPath(_tempDir), "remote-bridge.ini"), resolved);
    }

    [Fact]
    public void Save_NonLoopbackWithoutToken_ThrowsSecurityError()
    {
        Directory.CreateDirectory(_tempDir);
        var iniPath = Path.Combine(_tempDir, "remote-bridge.ini");
        var cfg = new BridgeConfig
        {
            ListenAddress = IPAddress.Any,
            Token = ""
        };

        Assert.Throws<InvalidOperationException>(() => BridgeConfig.Save(iniPath, cfg));
    }

    [Fact]
    public void Save_InvalidTargetUrl_ThrowsFormatException()
    {
        Directory.CreateDirectory(_tempDir);
        var iniPath = Path.Combine(_tempDir, "remote-bridge.ini");
        var cfg = new BridgeConfig
        {
            ListenAddress = IPAddress.Loopback,
            Targets = new Dictionary<string, string> { ["Host"] = "not-a-url" }
        };

        Assert.Throws<FormatException>(() => BridgeConfig.Save(iniPath, cfg));
    }

    public void Dispose()
    {
        if (Directory.Exists(_tempDir))
        {
            Directory.Delete(_tempDir, recursive: true);
        }
    }
}
