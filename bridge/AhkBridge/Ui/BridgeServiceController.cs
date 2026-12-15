using System.Diagnostics;
using System.Net;
using System.Net.Http.Headers;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;

namespace AhkBridge.Ui;

public sealed record RemoteProbeResult(bool Reachable, int? HttpStatusCode, string Message, long ElapsedMs);

public sealed record LocalRuntimeSnapshot(
    string ConfigPath,
    bool ConfigExists,
    string? ConfigError,
    string Role,
    bool ServerRunning,
    int? ServerPort,
    string? ServerError,
    AhkDispatchStatus AhkStatus,
    IReadOnlyList<string> LanIpv4Addresses);

/// <summary>
/// 包装 IAhkDispatcher 以向上层托盘/面板报告最近的入站远程指令记录。
/// </summary>
public sealed class ObservableAhkDispatcher : IAhkDispatcher
{
    private readonly IAhkDispatcher _inner;

    public event Action<string, bool, string>? Dispatched;

    public ObservableAhkDispatcher(IAhkDispatcher inner)
    {
        _inner = inner;
    }

    public AhkDispatchStatus Probe() => _inner.Probe();

    public bool TryDispatch(string action, out string error)
    {
        var ok = _inner.TryDispatch(action, out error);
        Dispatched?.Invoke(action, ok, error);
        return ok;
    }
}

/// <summary>
/// 桥接服务与本地状态协调器：解耦 HTTP 服务生命周期、AHK 探测、远端健康检查与 UI 展现。
/// </summary>
public sealed class BridgeServiceController : IAsyncDisposable
{
    private readonly Func<string?, string, IAhkDispatcher> _dispatcherFactory;
    private readonly SemaphoreSlim _lifecycleLock = new(1, 1);

    private BridgeHttpServer? _server;
    private ObservableAhkDispatcher? _observableDispatcher;

    public string ConfigPath { get; }
    public string DestinationDirectory { get; }
    public BridgeConfig CurrentConfig { get; private set; }
    public bool ConfigExists { get; private set; }
    public string? ConfigError { get; private set; }
    public string? ServerError { get; private set; }
    public bool IsServerRunning => _server is not null;
    public int? BoundPort => _server?.BoundPort;
    public IPAddress? ActiveListenAddress => _server?.Configuration.ListenAddress;

    public event Action<string>? ActivityLogged;

    public BridgeServiceController(
        string configPath,
        string? destinationDirectory = null,
        Func<string?, string, IAhkDispatcher>? dispatcherFactory = null)
    {
        ConfigPath = Path.GetFullPath(configPath);
        DestinationDirectory = string.IsNullOrWhiteSpace(destinationDirectory)
            ? DeploymentRunner.ResolveDefaultDestinationDirectory(ConfigPath)
            : Path.GetFullPath(destinationDirectory);
        _dispatcherFactory = dispatcherFactory ?? ((dir, script) => new AhkWindowMessenger(dir, script));
        CurrentConfig = LoadOrDraftConfig();
    }

    public BridgeConfig LoadOrDraftConfig()
    {
        ConfigExists = File.Exists(ConfigPath);
        if (!ConfigExists)
        {
            ConfigError = null;
            CurrentConfig = BridgeConfig.CreateDefaultDraft(generateToken: false);
            return CurrentConfig;
        }

        try
        {
            CurrentConfig = BridgeConfig.Load(ConfigPath);
            ConfigError = null;
        }
        catch (Exception ex)
        {
            ConfigError = ex.Message;
            CurrentConfig = BridgeConfig.CreateDefaultDraft(generateToken: false);
        }
        return CurrentConfig;
    }

    public async Task<bool> StartServerAsync()
    {
        await _lifecycleLock.WaitAsync();
        try
        {
            return StartServerCore();
        }
        finally
        {
            _lifecycleLock.Release();
        }
    }

    public async Task StopServerAsync()
    {
        await _lifecycleLock.WaitAsync();
        try
        {
            await StopServerCoreAsync();
        }
        finally
        {
            _lifecycleLock.Release();
        }
    }

    public async Task<bool> RestartServerAsync()
    {
        await _lifecycleLock.WaitAsync();
        try
        {
            await StopServerCoreAsync();
            LoadOrDraftConfig();
            return StartServerCore();
        }
        finally
        {
            _lifecycleLock.Release();
        }
    }

    public LocalRuntimeSnapshot CaptureSnapshot()
    {
        var role = DeploymentRunner.ReadLocalRole(DestinationDirectory);
        var dispatcher = _observableDispatcher ?? CreateDispatcher(CurrentConfig);
        var ahkStatus = dispatcher.Probe();
        var lanIps = GetLanIpv4Addresses();
        return new LocalRuntimeSnapshot(
            ConfigPath,
            ConfigExists,
            ConfigError,
            role,
            IsServerRunning,
            BoundPort,
            ServerError,
            ahkStatus,
            lanIps);
    }

    public BridgeConnectionInfo GetConnectionInfo()
    {
        var server = _server ?? throw new InvalidOperationException("请先启动操作电脑的桥接监听。");
        var config = server.Configuration;
        if (ConfigError is not null || config.Port != CurrentConfig.Port ||
            !config.ListenAddress.Equals(CurrentConfig.ListenAddress) || config.Token != CurrentConfig.Token || !CurrentConfig.Enabled)
        {
            throw new InvalidOperationException("操作电脑的监听与已保存配置不一致。请在高级设置中保存并重启本地监听。");
        }

        return BridgeConnectionInfo.FromListener(config, server.BoundPort);
    }

    public async Task<RemoteProbeResult> ProbeHealthAsync(string baseUrl, CancellationToken cancellationToken = default)
    {
        var normalized = baseUrl.Trim().TrimEnd('/');
        if (!Uri.TryCreate(normalized, UriKind.Absolute, out _))
        {
            return new RemoteProbeResult(false, null, "目标 URL 无效", 0);
        }

        var sw = Stopwatch.StartNew();
        try
        {
            using var client = CreateBridgeClient();
            using var resp = await client.GetAsync(normalized + "/health", cancellationToken);
            var body = await resp.Content.ReadAsStringAsync(cancellationToken);
            sw.Stop();
            return new RemoteProbeResult(resp.IsSuccessStatusCode, (int)resp.StatusCode, body.Trim(), sw.ElapsedMilliseconds);
        }
        catch (Exception ex)
        {
            sw.Stop();
            return new RemoteProbeResult(false, null, ex.Message, sw.ElapsedMilliseconds);
        }
    }

    public async Task<RemoteProbeResult> SendActionAsync(
        string baseUrl,
        string token,
        string action,
        CancellationToken cancellationToken = default)
    {
        var normalized = baseUrl.Trim().TrimEnd('/');
        if (!Uri.TryCreate(normalized, UriKind.Absolute, out _))
        {
            return new RemoteProbeResult(false, null, "目标 URL 无效", 0);
        }

        var sw = Stopwatch.StartNew();
        try
        {
            using var client = CreateBridgeClient();
            using var request = new HttpRequestMessage(HttpMethod.Post, normalized + "/command")
            {
                Content = new StringContent(JsonSerializer.Serialize(new { action }), Encoding.UTF8, "application/json")
            };
            if (!string.IsNullOrWhiteSpace(token))
            {
                request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token.Trim());
            }

            using var resp = await client.SendAsync(request, cancellationToken);
            var body = await resp.Content.ReadAsStringAsync(cancellationToken);
            sw.Stop();
            return new RemoteProbeResult(resp.IsSuccessStatusCode, (int)resp.StatusCode, body.Trim(), sw.ElapsedMilliseconds);
        }
        catch (Exception ex)
        {
            sw.Stop();
            return new RemoteProbeResult(false, null, ex.Message, sw.ElapsedMilliseconds);
        }
    }

    public async Task<RemoteProbeResult> TestConnectionAsync(string baseUrl, string token)
    {
        const string action = "rdp-switcher";
        var result = await SendActionAsync(baseUrl, token, action);
        if (result.HttpStatusCode is null)
        {
            return result with { Message = "连接失败。请确认操作电脑正在监听，且防火墙允许远程电脑访问该地址与端口。" };
        }
        if (result.HttpStatusCode == 200 && IsActionAcknowledged(result.Message, action))
        {
            return result with { Message = "鉴权通过，操作电脑已接收看板指令。请确认看板出现在操作电脑上。" };
        }

        var message = result.HttpStatusCode switch
        {
            401 => "鉴权失败。请从操作电脑重新复制连接信息。",
            503 => "操作电脑未能将指令交给 AHK。请确认它的 AutoHotkey 正在运行。",
            _ => "该地址未返回有效的桥接响应。请核对操作电脑的地址、端口和部署版本。"
        };
        return result with { Reachable = false, Message = message };
    }

    public async Task<RemoteProbeResult> TestSavedConnectionAsync(RdpClientSession session)
    {
        var config = LoadOrDraftConfig();
        if (!ConfigExists)
        {
            return new RemoteProbeResult(false, null, "配置检查失败。请先从操作电脑复制连接信息，再点击「粘贴并测试」。", 0);
        }
        if (ConfigError is not null)
        {
            return new RemoteProbeResult(false, null, "配置检查失败。无法读取已保存的配置，请在高级设置中修正并保存。", 0);
        }
        if (!config.Enabled)
        {
            return new RemoteProbeResult(false, null, "配置检查失败。桥接已停用，请在高级设置中启用并保存。", 0);
        }

        var target = RdpBridgeTarget.Resolve(config, session);
        if (target is null)
        {
            var reason = config.AutoDetectHostFromRdp
                ? "当前会话未提供可用的操作电脑 IPv4。请从操作电脑建立 RDP 会话，或保存固定地址。"
                : "自动探测已关闭，且没有匹配的固定地址。请在高级设置中启用自动探测或保存固定地址。";
            return new RemoteProbeResult(false, null, $"地址探测失败。{reason}", 0);
        }

        const string action = BridgeHttpServer.AhkProbeAction;
        var result = await SendActionAsync(target.Url, config.Token, action);
        var passed = result.HttpStatusCode == 200 && IsActionAcknowledged(result.Message, action);
        var message = result.HttpStatusCode switch
        {
            null => "网络连通失败。请检查操作电脑是否正在监听，以及网络和入站规则。",
            401 => "密钥鉴权失败。请从操作电脑重新复制连接信息，再点击「粘贴并测试」。",
            503 => "AHK 接收失败。请确认操作电脑上的 AutoHotkey 正在运行，且已随 AhkBridge 一起更新。",
            400 => "桥接接口校验失败。请核对地址和端口，并确认操作电脑的 AhkBridge 为 4.0.1 或更新版本。",
            200 when passed => "连接正常。网络连通、鉴权和操作电脑 AHK 接收均通过。",
            _ => "桥接响应校验失败。请核对操作电脑的地址、端口和桥接版本。"
        };
        var details = result.HttpStatusCode is { } status ? $"（HTTP {status}，{result.ElapsedMs} ms）" : string.Empty;
        return result with { Reachable = passed, Message = $"{target.Source} · {target.Url}\n{message}{details}" };
    }

    private static bool IsActionAcknowledged(string response, string action)
    {
        try
        {
            using var json = JsonDocument.Parse(response);
            var root = json.RootElement;
            return root.ValueKind == JsonValueKind.Object &&
                root.TryGetProperty("ok", out var ok) && ok.ValueKind == JsonValueKind.True &&
                root.TryGetProperty("action", out var name) && name.ValueKind == JsonValueKind.String &&
                name.GetString() == action;
        }
        catch (JsonException)
        {
            return false;
        }
    }

    private static HttpClient CreateBridgeClient() =>
        new(new HttpClientHandler { UseProxy = false, AllowAutoRedirect = false }) { Timeout = TimeSpan.FromSeconds(2) };

    public sealed record LocalIpInfo(string IpAddress, string Description, bool IsPhysical);

    public static IReadOnlyList<LocalIpInfo> GetClassifiedLocalIpv4Addresses()
    {
        var list = new List<LocalIpInfo>();
        try
        {
            foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (ni.OperationalStatus != OperationalStatus.Up ||
                    ni.NetworkInterfaceType == NetworkInterfaceType.Loopback)
                {
                    continue;
                }

                var name = ni.Name.ToLowerInvariant();
                var desc = ni.Description.ToLowerInvariant();
                bool isVirtual = name.Contains("wsl") || name.Contains("vethernet") || name.Contains("hyper-v") ||
                                 name.Contains("clash") || name.Contains("meta") || name.Contains("tun") ||
                                 desc.Contains("virtual") || desc.Contains("wsl") || desc.Contains("hyper-v");

                foreach (var unicast in ni.GetIPProperties().UnicastAddresses)
                {
                    if (unicast.Address.AddressFamily == AddressFamily.InterNetwork &&
                        !IPAddress.IsLoopback(unicast.Address))
                    {
                        var text = unicast.Address.ToString();
                        if (!text.StartsWith("169.254.", StringComparison.Ordinal))
                        {
                            var actualVirtual = isVirtual || text.StartsWith("198.18.", StringComparison.Ordinal);
                            string remark = actualVirtual ? "(TUN/WSL/虚拟网卡)" : "(本机物理局域网)";
                            list.Add(new LocalIpInfo(text, $"{text} {remark}", !actualVirtual));
                        }
                    }
                }
            }
        }
        catch
        {
            // 忽略网卡枚举异常
        }
        return list;
    }

    public static bool IsValidListenAddress(IPAddress address)
    {
        if (address.Equals(IPAddress.Any) || address.Equals(IPAddress.IPv6Any) || IPAddress.IsLoopback(address))
        {
            return true;
        }

        var localIps = GetLanIpv4Addresses();
        return localIps.Contains(address.ToString(), StringComparer.OrdinalIgnoreCase);
    }

    public static string FormatFriendlyServerError(Exception ex, IPAddress listenAddress, int port)
    {
        if (ex is SocketException se)
        {
            return se.SocketErrorCode switch
            {
                SocketError.AddressNotAvailable => $"监听地址无效(10049)：指定的 IP【{listenAddress}】不是本机的网卡地址。请改用 0.0.0.0 (推荐) 或本机的真实物理 IP。",
                SocketError.AddressAlreadyInUse => $"端口冲突(10048)：端口 {port} 已被占用，请更换端口或关闭冲突程序。",
                SocketError.AccessDenied => $"访问被拒绝(10013)：系统限制绑定此端口，请以管理员身份运行或更换端口。",
                _ => $"网络套接字错误({se.ErrorCode})：{se.Message}"
            };
        }

        if (ex is HttpListenerException hle)
        {
            return hle.ErrorCode switch
            {
                5 => $"权限不足(错误码 5)：需要管理员权限以注册 HTTP URL 前缀，或使用 netsh http add urlacl 放行。",
                32 or 183 => $"端口/URL 前缀已被占用：端口 {port} 正在被其他服务监听，请更换端口。",
                _ => $"HTTP 监听异常({hle.ErrorCode})：{hle.Message}"
            };
        }

        var msg = ex.Message;
        if (msg.Contains("在其上下文中, 该请求的地址无效") || msg.Contains("10049"))
        {
            return $"监听地址无效(10049)：指定的 IP【{listenAddress}】不是本机的网卡地址。请改用 0.0.0.0 (推荐) 或本机真实物理 IP。";
        }

        return ex.Message;
    }

    public static IReadOnlyList<string> GetLanIpv4Addresses()
    {
        var ips = new List<string>();
        try
        {
            foreach (var ni in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (ni.OperationalStatus != OperationalStatus.Up ||
                    ni.NetworkInterfaceType == NetworkInterfaceType.Loopback)
                {
                    continue;
                }

                foreach (var unicast in ni.GetIPProperties().UnicastAddresses)
                {
                    if (unicast.Address.AddressFamily == AddressFamily.InterNetwork &&
                        !IPAddress.IsLoopback(unicast.Address))
                    {
                        var text = unicast.Address.ToString();
                        if (!text.StartsWith("169.254.", StringComparison.Ordinal))
                        {
                            ips.Add(text);
                        }
                    }
                }
            }
        }
        catch
        {
            // 网络接口枚举失败时返回空列表
        }

        return ips.Distinct(StringComparer.Ordinal).ToList();
    }

    public static Task<(bool HasRule, string Summary)> CheckFirewallInboundAsync(int port, string? exePath) =>
        Task.Run(() => CheckFirewallInbound(port, exePath));

    private static (bool HasRule, string Summary) CheckFirewallInbound(int port, string? exePath)
    {
        object? policy = null;
        object? rules = null;
        try
        {
            // Windows PowerShell 的 NetSecurity 查询在未提升的面板中可能拒绝访问。
            policy = Activator.CreateInstance(Type.GetTypeFromProgID("HNetCfg.FwPolicy2", throwOnError: true)!)!;
            dynamic firewall = policy;
            var profiles = (int)firewall.CurrentProfileTypes;
            rules = firewall.Rules;
            foreach (dynamic rule in (System.Collections.IEnumerable)rules)
            {
                try
                {
                    if (!(bool)rule.Enabled || (int)rule.Direction != FirewallInbound || (int)rule.Action != FirewallAllow ||
                        ((int)rule.Profiles & profiles) == 0)
                    {
                        continue;
                    }
                    var protocol = (int)rule.Protocol;
                    if (!MatchesFirewallEndpoint(port, exePath, protocol,
                            protocol == FirewallTcp ? (string?)rule.LocalPorts : null, (string?)rule.ApplicationName))
                    {
                        continue;
                    }
                    var scope = (string?)rule.RemoteAddresses;
                    return (true, $"检测到 TCP {port} 入站允许规则（来源：{FormatFirewallScope(scope)}）");
                }
                finally
                {
                    Marshal.ReleaseComObject(rule);
                }
            }
            return (false, $"当前网络配置下未找到匹配程序与 TCP {port} 的入站允许规则");
        }
        catch (Exception ex)
        {
            return (false, $"无法读取防火墙状态（{ex.Message}）");
        }
        finally
        {
            if (rules is not null) Marshal.ReleaseComObject(rules);
            if (policy is not null) Marshal.ReleaseComObject(policy);
        }
    }

    private static string FormatFirewallScope(string? scope) => scope switch
    {
        null or "" or "*" => "任意地址",
        "LocalSubnet" => "本地子网",
        _ => scope
    };

    private const int FirewallInbound = 1;
    private const int FirewallAllow = 1;
    private const int FirewallTcp = 6;

    public static bool MatchesFirewallEndpoint(int port, string? exePath, int protocol, string? localPorts, string? application)
    {
        // 核对明确的 TCP 端口，避免把通用规则显示为桥接放行。
        if (protocol != FirewallTcp || string.IsNullOrWhiteSpace(localPorts))
        {
            return false;
        }
        if (!string.IsNullOrWhiteSpace(application) && application != "*" &&
            !string.Equals(Environment.ExpandEnvironmentVariables(application.Trim('"')), exePath, StringComparison.OrdinalIgnoreCase))
        {
            return false;
        }
        foreach (var item in localPorts.Split(',', StringSplitOptions.TrimEntries))
        {
            var bounds = item.Split('-', 2);
            if (int.TryParse(bounds[0], out var low) &&
                (bounds.Length == 1 ? low == port : int.TryParse(bounds[1], out var high) && port >= low && port <= high))
            {
                return true;
            }
        }
        return false;
    }

    public static string BuildFirewallAllowCommand(int port, string? exePath = null)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(exePath);
        var program = exePath.Replace("'", "''");
        var displayName = $"CapsFlow AhkBridge TCP {port}";
        var pathHash = System.Security.Cryptography.SHA256.HashData(Encoding.UTF8.GetBytes(exePath.ToUpperInvariant()));
        var ruleName = $"CapsFlow-AhkBridge-{port}-{Convert.ToHexString(pathHash)[..16]}";

        // 兼容旧版创建的同名规则。只复用条件完全相符的规则，且只更新新版管理的规则。
        return $$"""
            $ErrorActionPreference = 'Stop'
            $program = '{{program}}'
            $name = '{{ruleName}}'
            $displayName = '{{displayName}}'
            $rules = @(Get-NetFirewallRule -PolicyStore PersistentStore | Where-Object { $_.DisplayName -eq $displayName -or $_.Name -eq $name })
            foreach ($rule in $rules) {
                if ($rule.Enabled -ne 'True' -or $rule.Direction -ne 'Inbound' -or $rule.Action -ne 'Allow' -or $rule.Profile -ne 'Any') { continue }
                $portFilter = $rule | Get-NetFirewallPortFilter
                $app = $rule | Get-NetFirewallApplicationFilter
                $address = $rule | Get-NetFirewallAddressFilter
                if ($portFilter.Protocol -eq 'TCP' -and ($portFilter.LocalPort -join ',') -eq '{{port}}' -and
                    ($portFilter.RemotePort -join ',') -eq 'Any' -and $app.Program -eq $program -and
                    ($address.LocalAddress -join ',') -eq 'Any' -and ($address.RemoteAddress -join ',') -eq 'LocalSubnet') { return }
            }
            $options = @{ PolicyStore = 'PersistentStore'; Enabled = 'True'; Profile = 'Any'; Direction = 'Inbound'; Action = 'Allow'; Protocol = 'TCP'; LocalPort = '{{port}}'; RemotePort = 'Any'; LocalAddress = 'Any'; RemoteAddress = 'LocalSubnet'; Program = $program }
            if ($rules.Name -contains $name) { Set-NetFirewallRule -Name $name -NewDisplayName $displayName @options }
            else { New-NetFirewallRule -Name $name -DisplayName $displayName @options | Out-Null }
            """;
    }

    private bool StartServerCore()
    {
        if (_server is not null)
        {
            return true;
        }

        LoadOrDraftConfig();
        if (!ConfigExists)
        {
            ServerError = "未找到 remote-bridge.ini，请先初始化配置。";
            ActivityLogged?.Invoke($"[监听] {ServerError}");
            return false;
        }
        if (ConfigError is not null)
        {
            ServerError = ConfigError;
            ActivityLogged?.Invoke($"[监听] 配置无效：{ServerError}");
            return false;
        }
        if (!CurrentConfig.Enabled)
        {
            ServerError = "配置中 Enabled=false，未启动监听。";
            ActivityLogged?.Invoke($"[监听] {ServerError}");
            return false;
        }

        try
        {
            var observable = new ObservableAhkDispatcher(CreateDispatcher(CurrentConfig));
            observable.Dispatched += (action, ok, error) =>
            {
                var detail = ok ? "成功" : $"失败（{error}）";
                ActivityLogged?.Invoke($"[远端指令] action={action} -> {detail}");
            };

            var server = new BridgeHttpServer(CurrentConfig, observable);
            server.Start();
            _observableDispatcher = observable;
            _server = server;
            ServerError = null;
            ActivityLogged?.Invoke($"[监听] 已启动：http://{CurrentConfig.ListenAddress}:{server.BoundPort}/");
            return true;
        }
        catch (Exception ex)
        {
            ServerError = FormatFriendlyServerError(ex, CurrentConfig.ListenAddress, CurrentConfig.Port);
            ActivityLogged?.Invoke($"[监听] 启动失败：{ServerError}");
            return false;
        }
    }

    private async Task StopServerCoreAsync()
    {
        if (_server is null)
        {
            return;
        }

        try
        {
            await _server.DisposeAsync();
            ActivityLogged?.Invoke("[监听] 已停止 HTTP 监听。");
        }
        finally
        {
            _server = null;
            _observableDispatcher = null;
        }
    }

    private IAhkDispatcher CreateDispatcher(BridgeConfig config)
    {
        var runtimeDir = Path.GetDirectoryName(ConfigPath);
        return _dispatcherFactory(runtimeDir, config.TargetScriptName);
    }

    public async ValueTask DisposeAsync()
    {
        await StopServerAsync();
        _lifecycleLock.Dispose();
    }
}
