using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;

namespace AhkBridge;

/// <summary>
/// 基于 TcpListener 的轻量 HTTP/1.1 服务，供操作电脑接收来自远程电脑的 RDP 调度指令并校验白名单与 Bearer Token。
/// </summary>
public sealed class BridgeHttpServer : IAsyncDisposable
{
    internal const string AhkProbeAction = "ahk-probe";

    public static readonly IReadOnlySet<string> AllowedActions = new HashSet<string>(StringComparer.Ordinal)
    {
        AhkProbeAction,
        "rdp-toggle",
        "rdp-focus-toggle",
        "rdp-cycle-next",
        "rdp-cycle-prev",
        "rdp-minimize-all",
        "rdp-switcher"
    };

    private const int MaxHeaderBytes = 8192;
    private const int MaxBodyBytes = 4096;

    private readonly BridgeConfig _config;
    private readonly IAhkDispatcher _dispatcher;
    private readonly TcpListener _listener;
    private readonly CancellationTokenSource _cts = new();
    private Task? _acceptLoop;

    internal BridgeConfig Configuration => _config;
    public int BoundPort => ((IPEndPoint)_listener.LocalEndpoint).Port;

    public BridgeHttpServer(BridgeConfig config, IAhkDispatcher dispatcher)
    {
        _config = config;
        _dispatcher = dispatcher;
        _listener = new TcpListener(config.ListenAddress, config.Port);
    }

    public void Start()
    {
        _listener.Start();
        _acceptLoop = Task.Run(() => AcceptLoopAsync(_cts.Token));
    }

    public async Task RunUntilCancelledAsync(CancellationToken cancellationToken)
    {
        Start();
        using var linked = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken, _cts.Token);
        try
        {
            await Task.Delay(Timeout.Infinite, linked.Token);
        }
        catch (OperationCanceledException)
        {
            // 正常退出
        }
    }

    private async Task AcceptLoopAsync(CancellationToken token)
    {
        while (!token.IsCancellationRequested)
        {
            TcpClient client;
            try
            {
                client = await _listener.AcceptTcpClientAsync(token);
            }
            catch (OperationCanceledException)
            {
                break;
            }
            catch (ObjectDisposedException)
            {
                break;
            }
            catch (SocketException)
            {
                continue;
            }

            _ = Task.Run(() => HandleClientAsync(client, token), token);
        }
    }

    private async Task HandleClientAsync(TcpClient client, CancellationToken token)
    {
        using (client)
        {
            client.ReceiveTimeout = 2000;
            client.SendTimeout = 2000;
            await using var stream = client.GetStream();

            try
            {
                var request = await ReadHttpRequestAsync(stream, token);
                if (request is null)
                {
                    await WriteJsonResponseAsync(stream, 400, new { ok = false, error = "请求格式无效或超出长度限制" }, token);
                    return;
                }

                if (request.BodyTooLarge)
                {
                    await WriteJsonResponseAsync(stream, 413, new { ok = false, error = "请求体过大" }, token);
                    return;
                }

                if (request.Method.Equals("GET", StringComparison.OrdinalIgnoreCase) &&
                    request.Path.Equals("/health", StringComparison.OrdinalIgnoreCase))
                {
                    var probe = _dispatcher.Probe();
                    await WriteJsonResponseAsync(stream, 200, new
                    {
                        ok = true,
                        version = BridgeVersion.ProductVersion,
                        buildId = BridgeVersion.BuildId,
                        ahkRunning = probe.AhkRunning,
                        ahkPid = probe.ProcessId
                    }, token);
                    return;
                }

                if (!request.Method.Equals("POST", StringComparison.OrdinalIgnoreCase) ||
                    !request.Path.Equals("/command", StringComparison.OrdinalIgnoreCase))
                {
                    await WriteJsonResponseAsync(stream, 404, new { ok = false, error = "未知路由" }, token);
                    return;
                }

                var providedToken = ExtractBearerToken(request.Headers.GetValueOrDefault("authorization"));
                if (!_config.ValidateToken(providedToken))
                {
                    await WriteJsonResponseAsync(stream, 401, new { ok = false, error = "未授权：Token 无效" }, token);
                    return;
                }

                if (!TryParseAction(request.Body, out var action))
                {
                    await WriteJsonResponseAsync(stream, 400, new { ok = false, error = "无效或不允许的 action" }, token);
                    return;
                }

                if (!_dispatcher.TryDispatch(action, out var dispatchError))
                {
                    await WriteJsonResponseAsync(stream, 503, new { ok = false, error = dispatchError }, token);
                    return;
                }

                await WriteJsonResponseAsync(stream, 200, new { ok = true, action }, token);
            }
            catch (OperationCanceledException)
            {
                // 停止中
            }
            catch (Exception ex) when (ex is IOException or SocketException)
            {
                // 对端断开，静默忽略
            }
        }
    }

    private static async Task<ParsedHttpRequest?> ReadHttpRequestAsync(NetworkStream stream, CancellationToken token)
    {
        var buffer = new byte[MaxHeaderBytes];
        var total = 0;
        var headerEnd = -1;

        while (total < MaxHeaderBytes)
        {
            var read = await stream.ReadAsync(buffer.AsMemory(total, MaxHeaderBytes - total), token);
            if (read == 0)
            {
                break;
            }
            total += read;
            headerEnd = FindHeaderEnd(buffer.AsSpan(0, total));
            if (headerEnd >= 0)
            {
                break;
            }
        }

        if (headerEnd < 0)
        {
            return null;
        }

        var headerText = Encoding.ASCII.GetString(buffer, 0, headerEnd);
        var lines = headerText.Split("\r\n", StringSplitOptions.None);
        if (lines.Length == 0)
        {
            return null;
        }

        var requestLineParts = lines[0].Split(' ', StringSplitOptions.RemoveEmptyEntries);
        if (requestLineParts.Length < 2)
        {
            return null;
        }

        var method = requestLineParts[0];
        var rawPath = requestLineParts[1];
        var queryIndex = rawPath.IndexOf('?');
        var path = queryIndex >= 0 ? rawPath[..queryIndex] : rawPath;

        var headers = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        for (var i = 1; i < lines.Length; i++)
        {
            var line = lines[i];
            var colon = line.IndexOf(':');
            if (colon <= 0)
            {
                continue;
            }
            headers[line[..colon].Trim().ToLowerInvariant()] = line[(colon + 1)..].Trim();
        }

        var contentLength = 0;
        if (headers.TryGetValue("content-length", out var lenText))
        {
            if (!int.TryParse(lenText, out contentLength) || contentLength < 0)
            {
                return null;
            }
            if (contentLength > MaxBodyBytes)
            {
                return new ParsedHttpRequest(method, path, headers, string.Empty, BodyTooLarge: true);
            }
        }

        var bodyOffset = headerEnd + 4;
        var bodyBytes = new byte[contentLength];
        var alreadyRead = Math.Min(contentLength, total - bodyOffset);
        if (alreadyRead > 0)
        {
            Buffer.BlockCopy(buffer, bodyOffset, bodyBytes, 0, alreadyRead);
        }

        while (alreadyRead < contentLength)
        {
            var read = await stream.ReadAsync(bodyBytes.AsMemory(alreadyRead, contentLength - alreadyRead), token);
            if (read == 0)
            {
                return null;
            }
            alreadyRead += read;
        }

        var body = Encoding.UTF8.GetString(bodyBytes);
        return new ParsedHttpRequest(method, path, headers, body, BodyTooLarge: false);
    }

    private static int FindHeaderEnd(ReadOnlySpan<byte> data)
    {
        for (var i = 0; i <= data.Length - 4; i++)
        {
            if (data[i] == '\r' && data[i + 1] == '\n' && data[i + 2] == '\r' && data[i + 3] == '\n')
            {
                return i;
            }
        }
        return -1;
    }

    private static string? ExtractBearerToken(string? authHeader)
    {
        if (string.IsNullOrWhiteSpace(authHeader))
        {
            return null;
        }

        const string prefix = "Bearer ";
        return authHeader.StartsWith(prefix, StringComparison.OrdinalIgnoreCase)
            ? authHeader[prefix.Length..].Trim()
            : null;
    }

    private static bool TryParseAction(string body, out string action)
    {
        action = string.Empty;
        if (string.IsNullOrWhiteSpace(body))
        {
            return false;
        }

        try
        {
            using var doc = JsonDocument.Parse(body);
            if (doc.RootElement.ValueKind != JsonValueKind.Object ||
                !doc.RootElement.TryGetProperty("action", out var prop) ||
                prop.ValueKind != JsonValueKind.String)
            {
                return false;
            }

            var candidate = prop.GetString()?.Trim().ToLowerInvariant();
            if (string.IsNullOrEmpty(candidate) || !AllowedActions.Contains(candidate))
            {
                return false;
            }

            action = candidate;
            return true;
        }
        catch (JsonException)
        {
            return false;
        }
    }

    private static async Task WriteJsonResponseAsync(NetworkStream stream, int statusCode, object payload, CancellationToken token)
    {
        var json = JsonSerializer.Serialize(payload);
        var bodyBytes = Encoding.UTF8.GetBytes(json);
        var reason = statusCode switch
        {
            200 => "OK",
            400 => "Bad Request",
            401 => "Unauthorized",
            404 => "Not Found",
            413 => "Payload Too Large",
            503 => "Service Unavailable",
            _ => "Error"
        };

        var header = $"HTTP/1.1 {statusCode} {reason}\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: {bodyBytes.Length}\r\nConnection: close\r\n\r\n";
        var headerBytes = Encoding.ASCII.GetBytes(header);
        await stream.WriteAsync(headerBytes, token);
        await stream.WriteAsync(bodyBytes, token);
        await stream.FlushAsync(token);
    }

    public async ValueTask DisposeAsync()
    {
        await _cts.CancelAsync();
        try
        {
            _listener.Stop();
        }
        catch
        {
            // 忽略关闭异常
        }

        if (_acceptLoop is not null)
        {
            try
            {
                await _acceptLoop.WaitAsync(TimeSpan.FromSeconds(2));
            }
            catch
            {
                // 忽略超时
            }
        }
        _cts.Dispose();
    }

    private sealed record ParsedHttpRequest(
        string Method,
        string Path,
        IReadOnlyDictionary<string, string> Headers,
        string Body,
        bool BodyTooLarge);
}
