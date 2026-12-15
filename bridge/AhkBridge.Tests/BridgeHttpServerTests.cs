using System.Net;
using System.Net.Http.Headers;
using System.Reflection;
using System.Text;
using System.Text.Json;

namespace AhkBridge.Tests;

public sealed class BridgeHttpServerTests
{
    private sealed class FakeDispatcher : IAhkDispatcher
    {
        public bool IsRunning { get; set; } = true;
        public string? LastAction { get; private set; }
        public string DispatchError { get; set; } = "AHK 未运行";

        public AhkDispatchStatus Probe() => new(IsRunning, IsRunning ? 4321 : null, IsRunning ? "capsflow.ahk" : null);

        public bool TryDispatch(string action, out string error)
        {
            if (!IsRunning)
            {
                error = DispatchError;
                return false;
            }
            LastAction = action;
            error = string.Empty;
            return true;
        }
    }

    private static BridgeConfig CreateLoopbackConfig(string token = "secret-token-123") => new()
    {
        Enabled = true,
        ListenAddress = IPAddress.Loopback,
        Port = 0,
        Token = token
    };

    [Fact]
    public async Task HealthEndpoint_ReturnsRunningStatus()
    {
        var dispatcher = new FakeDispatcher { IsRunning = true };
        await using var server = new BridgeHttpServer(CreateLoopbackConfig(), dispatcher);
        server.Start();

        using var client = new HttpClient();
        var response = await client.GetAsync($"http://127.0.0.1:{server.BoundPort}/health");
        var body = await response.Content.ReadAsStringAsync();

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        using var json = JsonDocument.Parse(body);
        var health = json.RootElement;
        var assembly = typeof(BridgeHttpServer).Assembly;
        Assert.True(health.GetProperty("ahkRunning").GetBoolean());
        Assert.Equal(4321, health.GetProperty("ahkPid").GetInt32());
        Assert.Equal(assembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()!.InformationalVersion,
            health.GetProperty("version").GetString());
        Assert.Equal(assembly.ManifestModule.ModuleVersionId.ToString("N")[..12], health.GetProperty("buildId").GetString());
    }

    [Fact]
    public async Task CommandEndpoint_RejectsMissingOrInvalidToken()
    {
        var dispatcher = new FakeDispatcher();
        await using var server = new BridgeHttpServer(CreateLoopbackConfig("expected-secret"), dispatcher);
        server.Start();

        using var client = new HttpClient();
        using var req = new HttpRequestMessage(HttpMethod.Post, $"http://127.0.0.1:{server.BoundPort}/command")
        {
            Content = new StringContent("{\"action\":\"rdp-toggle\"}", Encoding.UTF8, "application/json")
        };
        req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", "wrong-secret");

        var response = await client.SendAsync(req);

        Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
        Assert.Null(dispatcher.LastAction);
    }

    [Fact]
    public async Task CommandEndpoint_RejectsUnknownAction()
    {
        var dispatcher = new FakeDispatcher();
        await using var server = new BridgeHttpServer(CreateLoopbackConfig("expected-secret"), dispatcher);
        server.Start();

        using var client = new HttpClient();
        using var req = new HttpRequestMessage(HttpMethod.Post, $"http://127.0.0.1:{server.BoundPort}/command")
        {
            Content = new StringContent("{\"action\":\"rm-rf\"}", Encoding.UTF8, "application/json")
        };
        req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", "expected-secret");

        var response = await client.SendAsync(req);

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
        Assert.Null(dispatcher.LastAction);
    }

    [Theory]
    [InlineData("rdp-cycle-next")]
    [InlineData("rdp-focus-toggle")]
    public async Task CommandEndpoint_ValidRequest_DispatchesToAhk(string action)
    {
        var dispatcher = new FakeDispatcher();
        await using var server = new BridgeHttpServer(CreateLoopbackConfig("expected-secret"), dispatcher);
        server.Start();

        using var client = new HttpClient();
        using var req = new HttpRequestMessage(HttpMethod.Post, $"http://127.0.0.1:{server.BoundPort}/command")
        {
            Content = new StringContent(JsonSerializer.Serialize(new { action }), Encoding.UTF8, "application/json")
        };
        req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", "expected-secret");

        var response = await client.SendAsync(req);

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Equal(action, dispatcher.LastAction);
    }

    [Fact]
    public async Task CommandEndpoint_RejectsLegacyForwardAction()
    {
        var dispatcher = new FakeDispatcher();
        await using var server = new BridgeHttpServer(CreateLoopbackConfig("expected-secret"), dispatcher);
        server.Start();

        using var client = new HttpClient();
        using var req = new HttpRequestMessage(HttpMethod.Post, $"http://127.0.0.1:{server.BoundPort}/command")
        {
            Content = new StringContent("{\"action\":\"codex\"}", Encoding.UTF8, "application/json")
        };
        req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", "expected-secret");

        var response = await client.SendAsync(req);

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
        Assert.Null(dispatcher.LastAction);
    }

    [Fact]
    public async Task CommandEndpoint_WhenAhkNotRunning_Returns503()
    {
        var dispatcher = new FakeDispatcher { IsRunning = false };
        await using var server = new BridgeHttpServer(CreateLoopbackConfig("expected-secret"), dispatcher);
        server.Start();

        using var client = new HttpClient();
        using var req = new HttpRequestMessage(HttpMethod.Post, $"http://127.0.0.1:{server.BoundPort}/command")
        {
            Content = new StringContent("{\"action\":\"rdp-toggle\"}", Encoding.UTF8, "application/json")
        };
        req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", "expected-secret");

        var response = await client.SendAsync(req);

        Assert.Equal(HttpStatusCode.ServiceUnavailable, response.StatusCode);
    }
}
