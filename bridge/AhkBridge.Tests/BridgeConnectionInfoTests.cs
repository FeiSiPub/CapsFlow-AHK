using System.Net;

namespace AhkBridge.Tests;

public sealed class BridgeConnectionInfoTests
{
    [Fact]
    public void ClipboardRoundTrip_UsesRdpAddressWithoutWritingFixedTarget()
    {
        var info = new BridgeConnectionInfo("DESK", 19851, BridgeConfig.GenerateToken(), ["192.168.1.10", "100.64.0.10"]);
        var parsed = BridgeConnectionInfo.ParseClipboardText(info.ToClipboardText().Replace("\r\n", "\n"));
        var config = parsed.ApplyToRemote(new BridgeConfig { Enabled = false }, "", "DESK");
        var target = RdpBridgeTarget.Resolve(config, new RdpClientSession("DESK", IPAddress.Parse("192.168.1.10")));

        Assert.True(config.Enabled);
        Assert.Equal(info.Token, config.Token);
        Assert.Equal(info.Addresses, parsed.Addresses);
        Assert.Empty(config.Targets);
        Assert.Equal("http://192.168.1.10:19851", target?.Url);
        Assert.Null(target?.MappingKey);
        Assert.True(info.IncludesTarget("http://192.168.1.10:19851"));
        Assert.False(info.IncludesTarget("http://192.168.1.11:19851"));
        Assert.False(info.IncludesTarget("http://192.168.1.10:19847"));
        Assert.Null(RdpBridgeTarget.Resolve(config, new RdpClientSession("", null)));
    }

    [Fact]
    public void ManualAddressAndExistingMappings_KeepTheirPrecedence()
    {
        var session = new RdpClientSession("DESK", IPAddress.Parse("192.168.1.10"));
        var saved = new BridgeConfig
        {
            Targets = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase)
            {
                ["Default"] = "http://100.64.0.10:19847/",
                ["desk"] = "http://192.168.1.11:19847"
            }
        };
        var info = new BridgeConnectionInfo("DESK", 19847, BridgeConfig.GenerateToken(), ["192.168.1.10", "100.64.0.10"]);
        var automatic = info.ApplyToRemote(saved, "", session.ComputerName);
        var mapped = RdpBridgeTarget.Resolve(automatic, session);
        Assert.Equal("Default", mapped?.MappingKey);
        Assert.True(info.IncludesTarget(Assert.IsType<RdpBridgeTarget>(mapped).Url));
        Assert.Equal("http://100.64.0.10:19847", mapped?.Url);

        var manual = info.ApplyToRemote(saved, "100.64.0.12:19851", session.ComputerName);
        Assert.Equal("http://100.64.0.12:19851", RdpBridgeTarget.Resolve(manual, session)?.Url);
        Assert.Equal(saved.Targets["desk"], manual.Targets["desk"]);
        Assert.Equal("http://100.64.0.10:19847/", saved.Targets["Default"]);
        Assert.False(saved.Targets.ContainsKey("Host"));

        var named = info.ApplyToRemote(new BridgeConfig(), "100.64.0.12", session.ComputerName);
        Assert.Equal("http://100.64.0.12:19847", RdpBridgeTarget.Resolve(named, session)?.Url);
        Assert.Equal("http://192.168.1.10:19847", RdpBridgeTarget.Resolve(named, session with { ComputerName = "OTHER" })?.Url);
        Assert.Null(RdpBridgeTarget.Resolve(named with { AutoDetectHostFromRdp = false }, session with { ComputerName = "OTHER" }));
    }

    [Fact]
    public void InvalidClipboardOrAddress_IsRejected()
    {
        var info = new BridgeConnectionInfo("DESK", 19847, BridgeConfig.GenerateToken(), ["192.168.1.10"]);
        Assert.Throws<FormatException>(() => BridgeConnectionInfo.ParseClipboardText("任意剪贴板文本"));
        Assert.Throws<FormatException>(() => BridgeConnectionInfo.ParseClipboardText("StarGate AhkBridge 1\n{}"));
        Assert.Throws<FormatException>(() => (info with { Token = "secret\r\nOther=1" }).ToClipboardText());
        Assert.Throws<FormatException>(() => info.ApplyToRemote(new BridgeConfig(), "http://user@192.168.1.10", "DESK"));
        Assert.Throws<FormatException>(() => info.ApplyToRemote(new BridgeConfig(), "http://192.168.1.10/command", "DESK"));
    }
}
