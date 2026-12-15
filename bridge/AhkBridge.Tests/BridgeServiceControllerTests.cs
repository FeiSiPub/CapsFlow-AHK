using System.Net;
using System.Net.Sockets;
using AhkBridge.Ui;

namespace AhkBridge.Tests;

public sealed class BridgeServiceControllerTests : IDisposable
{
    [Theory]
    [InlineData(6, "19847", @"D:\Tools\AhkBridge.exe", true)]
    [InlineData(6, "80, 19845-19849", null, true)]
    [InlineData(6, "19847", @"D:\Another\AhkBridge.exe", false)]
    [InlineData(17, "19847", null, false)]
    [InlineData(6, "Any", null, false)]
    public void FirewallRule_MatchesTcpPortAndCurrentProgram(int protocol, string ports, string? program, bool expected)
    {
        Assert.Equal(expected, BridgeServiceController.MatchesFirewallEndpoint(
            19847, @"D:\Tools\AhkBridge.exe", protocol, ports, program));
    }

    private readonly string _tempDir = Path.Combine(Path.GetTempPath(), "capsflow-ahk-bridge-ctrl-" + Guid.NewGuid().ToString("N"));

    [Fact]
    public void MissingConfig_LoadsDraftSafely()
    {
        Directory.CreateDirectory(_tempDir);
        var iniPath = Path.Combine(_tempDir, "remote-bridge.ini");

        var controller = new BridgeServiceController(iniPath, _tempDir, (_, _) => new StubDispatcher());

        Assert.False(controller.ConfigExists);
        Assert.Null(controller.ConfigError);
        Assert.True(controller.CurrentConfig.Enabled);
        Assert.False(controller.IsServerRunning);
    }

    [Fact]
    public async Task StartServer_ProbeHealth_SendAction_AndRestart_WorkEndToEnd()
    {
        Directory.CreateDirectory(_tempDir);
        var iniPath = Path.Combine(_tempDir, "remote-bridge.ini");
        BridgeConfig.Save(iniPath, new BridgeConfig
        {
            Enabled = true,
            ListenAddress = IPAddress.Loopback,
            Port = 19847,
            Token = "ctrl-token",
            Targets = new Dictionary<string, string>()
        });

        // 先探测默认配置加载；随后改用动态可用端口避开本机可能已占用的 19847
        using var probeSocket = new System.Net.Sockets.TcpListener(IPAddress.Loopback, 0);
        probeSocket.Start();
        var dynamicPort = ((IPEndPoint)probeSocket.LocalEndpoint).Port;
        probeSocket.Stop();

        BridgeConfig.Save(iniPath, new BridgeConfig
        {
            Enabled = true,
            ListenAddress = IPAddress.Loopback,
            Port = dynamicPort,
            Token = "ctrl-token",
            Targets = new Dictionary<string, string>()
        });

        var dispatcher = new StubDispatcher();
        var logs = new List<string>();
        await using var controller = new BridgeServiceController(iniPath, _tempDir, (_, _) => dispatcher);
        controller.ActivityLogged += logs.Add;

        Assert.True(await controller.StartServerAsync());
        Assert.True(controller.IsServerRunning);
        Assert.Equal(dynamicPort, controller.BoundPort);

        var baseUrl = $"http://127.0.0.1:{dynamicPort}";
        var health = await controller.ProbeHealthAsync(baseUrl);
        Assert.True(health.Reachable);
        Assert.Equal(200, health.HttpStatusCode);

        var cmd = await controller.SendActionAsync(baseUrl, "ctrl-token", "rdp-switcher");
        Assert.True(cmd.Reachable);
        Assert.Equal(200, cmd.HttpStatusCode);
        Assert.Contains("rdp-switcher", dispatcher.Actions);
        Assert.Contains(logs, l => l.Contains("action=rdp-switcher -> 成功"));

        var test = await controller.TestConnectionAsync(baseUrl, "ctrl-token");
        Assert.True(test.Reachable);
        Assert.Contains("已接收看板指令", test.Message);

        var invalidToken = await controller.TestConnectionAsync(baseUrl, "wrong-token");
        Assert.False(invalidToken.Reachable);
        Assert.Equal(401, invalidToken.HttpStatusCode);
        Assert.Contains("鉴权失败", invalidToken.Message);

        dispatcher.IsRunning = false;
        var notDispatched = await controller.TestConnectionAsync(baseUrl, "ctrl-token");
        Assert.False(notDispatched.Reachable);
        Assert.Equal(503, notDispatched.HttpStatusCode);
        Assert.Contains("未能将指令交给 AHK", notDispatched.Message);
        dispatcher.IsRunning = true;

        var remoteIni = Path.Combine(_tempDir, "remote-client.ini");
        BridgeConfig.Save(remoteIni, new BridgeConfig { Token = "old-token" });
        var originalInput = Console.In;
        try
        {
            var args = new[] { "pair", "--config", remoteIni, "--target", baseUrl };
            Console.SetIn(new StringReader("wrong-token"));
            Assert.Equal(1, Program.Main(args));
            Assert.Equal("old-token", BridgeConfig.Load(remoteIni).Token);

            Console.SetIn(new StringReader("ctrl-token"));
            Assert.Equal(0, Program.Main(args));
            var updated = BridgeConfig.Load(remoteIni);
            Assert.Equal("ctrl-token", updated.Token);
            Assert.Contains(baseUrl, updated.Targets.Values);
        }
        finally
        {
            Console.SetIn(originalInput);
        }

        Assert.True(await controller.RestartServerAsync());
        Assert.True(controller.IsServerRunning);

        await controller.StopServerAsync();
        Assert.False(controller.IsServerRunning);
    }

    [Theory]
    [InlineData("saved-token", true, 200, "连接正常")]
    [InlineData("different-token", true, 401, "密钥鉴权失败")]
    [InlineData("saved-token", false, 503, "AHK 接收失败")]
    public async Task TestSavedConnection_ProbesWithoutSwitchingWindowsOrSaving(
        string token, bool ahkRunning, int expectedStatus, string expectedMessage)
    {
        var dispatcher = new StubDispatcher { IsRunning = ahkRunning };
        await using var server = new BridgeHttpServer(new BridgeConfig
        {
            ListenAddress = IPAddress.Loopback, Port = 0, Token = "saved-token"
        }, dispatcher);
        server.Start();

        var iniPath = Path.Combine(_tempDir, "remote-bridge.ini");
        BridgeConfig.Save(iniPath, new BridgeConfig
        {
            Token = token,
            Targets = new Dictionary<string, string> { ["Default"] = $"http://127.0.0.1:{server.BoundPort}" }
        });
        var original = File.ReadAllText(iniPath);
        await using var controller = new BridgeServiceController(iniPath, _tempDir);
        var session = new RdpClientSession("Operator-PC", IPAddress.Parse("192.168.1.10"));

        var result = await controller.TestSavedConnectionAsync(session);

        Assert.Equal(expectedStatus == 200, result.Reachable);
        Assert.Equal(expectedStatus, result.HttpStatusCode);
        Assert.Contains("固定地址（Default）", result.Message);
        Assert.Contains(expectedMessage, result.Message);
        Assert.DoesNotContain(token, result.Message);
        Assert.Equal(original, File.ReadAllText(iniPath));
        if (result.Reachable)
            Assert.Equal(new[] { "ahk-probe" }, dispatcher.Actions);
        else
            Assert.Empty(dispatcher.Actions);
    }

    [Fact]
    public async Task TestSavedConnection_ReportsAddressAndNetworkFailures()
    {
        var iniPath = Path.Combine(_tempDir, "remote-bridge.ini");
        var config = new BridgeConfig { Token = "saved-token" };
        BridgeConfig.Save(iniPath, config);
        await using var controller = new BridgeServiceController(iniPath, _tempDir);
        var session = new RdpClientSession(string.Empty, null);

        var missingAddress = await controller.TestSavedConnectionAsync(session);
        Assert.False(missingAddress.Reachable);
        Assert.Contains("地址探测失败", missingAddress.Message);

        using var socket = new Socket(AddressFamily.InterNetwork, SocketType.Stream, ProtocolType.Tcp);
        socket.Bind(new IPEndPoint(IPAddress.Loopback, 0));
        var port = ((IPEndPoint)socket.LocalEndPoint!).Port;
        BridgeConfig.Save(iniPath, config with
        {
            Targets = new Dictionary<string, string> { ["Host"] = $"http://127.0.0.1:{port}" }
        });

        var unreachable = await controller.TestSavedConnectionAsync(session);
        Assert.False(unreachable.Reachable);
        Assert.Null(unreachable.HttpStatusCode);
        Assert.Contains("网络连通失败", unreachable.Message);
    }

    [Fact]
    public void FormatFriendlyServerError_TranslatesCommonSocketAndHttpErrors()
    {
        var se10049 = new System.Net.Sockets.SocketException((int)System.Net.Sockets.SocketError.AddressNotAvailable);
        var msg10049 = BridgeServiceController.FormatFriendlyServerError(se10049, IPAddress.Parse("192.168.28.30"), 19847);
        Assert.Contains("监听地址无效(10049)", msg10049);
        Assert.Contains("192.168.28.30", msg10049);
        Assert.Contains("0.0.0.0", msg10049);

        var se10048 = new System.Net.Sockets.SocketException((int)System.Net.Sockets.SocketError.AddressAlreadyInUse);
        var msg10048 = BridgeServiceController.FormatFriendlyServerError(se10048, IPAddress.Loopback, 19847);
        Assert.Contains("端口冲突(10048)", msg10048);
        Assert.Contains("19847", msg10048);

        var hle5 = new HttpListenerException(5, "Access Denied");
        var msgHle5 = BridgeServiceController.FormatFriendlyServerError(hle5, IPAddress.Loopback, 19847);
        Assert.Contains("权限不足(错误码 5)", msgHle5);
    }

    [Fact]
    public void IsValidListenAddress_DistinguishesLocalAndExternalIps()
    {
        Assert.True(BridgeServiceController.IsValidListenAddress(IPAddress.Any));
        Assert.True(BridgeServiceController.IsValidListenAddress(IPAddress.IPv6Any));
        Assert.True(BridgeServiceController.IsValidListenAddress(IPAddress.Loopback));
        Assert.True(BridgeServiceController.IsValidListenAddress(IPAddress.IPv6Loopback));

        // 外部保留不可达 IP 测试防呆拦截
        Assert.False(BridgeServiceController.IsValidListenAddress(IPAddress.Parse("203.0.113.199")));
    }

    [Fact]
    public void GetClassifiedLocalIpv4Addresses_ReturnsValidList()
    {
        var list = BridgeServiceController.GetClassifiedLocalIpv4Addresses();
        Assert.NotNull(list);
        foreach (var item in list)
        {
            Assert.True(IPAddress.TryParse(item.IpAddress, out _));
            Assert.NotEmpty(item.Description);
        }
    }

    [Fact]
    public void ReadCurrentRdpSession_HandlesCurrentWindowsSession()
    {
        var session = RdpClientSession.ReadCurrent();
        Assert.NotNull(session.ComputerName);
    }

    public void Dispose()
    {
        if (Directory.Exists(_tempDir))
        {
            Directory.Delete(_tempDir, recursive: true);
        }
    }

    private sealed class StubDispatcher : IAhkDispatcher
    {
        public List<string> Actions { get; } = new();
        public bool IsRunning { get; set; } = true;

        public AhkDispatchStatus Probe() => new(IsRunning, IsRunning ? 9999 : null, null);

        public bool TryDispatch(string action, out string error)
        {
            if (!IsRunning)
            {
                error = "AHK 未运行";
                return false;
            }
            Actions.Add(action);
            error = string.Empty;
            return true;
        }
    }
}
