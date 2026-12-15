using System.Net;
using System.Security.Cryptography;
using System.Text;

namespace AhkBridge;

/// <summary>
/// 远程指令桥接与目标主机映射配置（对应 remote-bridge.ini）。
/// </summary>
public sealed record BridgeConfig
{
    public const int DefaultPort = 19847;

    public bool Enabled { get; init; } = true;
    public IPAddress ListenAddress { get; init; } = IPAddress.Loopback;
    public int Port { get; init; } = DefaultPort;
    public string Token { get; init; } = string.Empty;
    public bool AutoStartOnHost { get; init; } = true;
    public bool AutoStartTrayOnRemote { get; init; }
    public bool AutoDetectHostFromRdp { get; init; } = true;
    public int DefaultTargetPort { get; init; } = DefaultPort;
    public bool AllowDirectHostFallback { get; init; }
    public string TargetScriptName { get; init; } = "capsflow.ahk";
    public IReadOnlyDictionary<string, string> Targets { get; init; } = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);

    // 记录的默认字符串表示会包含 Token。
    public override string ToString() => nameof(BridgeConfig);

    /// <summary>
    /// 解析并校验配置，确保非回环地址监听时必须提供强 Token。
    /// </summary>
    public static BridgeConfig Load(string iniPath)
    {
        if (!File.Exists(iniPath))
        {
            throw new FileNotFoundException($"未找到桥接配置文件：{iniPath}", iniPath);
        }

        var bridgeValues = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        var targets = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        var section = string.Empty;

        foreach (var rawLine in File.ReadAllLines(iniPath, Encoding.UTF8))
        {
            var line = rawLine.Trim();
            if (line.Length == 0 || line.StartsWith(';') || line.StartsWith('#'))
            {
                continue;
            }

            if (line.StartsWith('[') && line.EndsWith(']') && line.Length >= 2)
            {
                section = line[1..^1].Trim();
                continue;
            }

            var eqIndex = line.IndexOf('=');
            if (eqIndex <= 0)
            {
                continue;
            }

            var key = line[..eqIndex].Trim();
            var value = StripInlineComment(line[(eqIndex + 1)..]);
            if (section.Equals("Bridge", StringComparison.OrdinalIgnoreCase))
            {
                bridgeValues[key] = value;
            }
            else if (section.Equals("Targets", StringComparison.OrdinalIgnoreCase) && !string.IsNullOrWhiteSpace(value))
            {
                targets[key] = value.TrimEnd('/');
            }
        }

        var enabled = ParseBool(bridgeValues, "Enabled", true);
        var listenText = bridgeValues.GetValueOrDefault("ListenAddress", "127.0.0.1");
        if (!IPAddress.TryParse(listenText, out var listenAddress))
        {
            throw new FormatException($"无效的 ListenAddress：{listenText}");
        }

        var port = ParsePort(bridgeValues, "Port", DefaultPort);
        var defaultTargetPort = ParsePort(bridgeValues, "DefaultTargetPort", port);
        var token = bridgeValues.GetValueOrDefault("Token", string.Empty).Trim();
        var autoStartHost = ParseBool(bridgeValues, "AutoStartOnHost", true);
        var autoStartRemoteTray = ParseBool(bridgeValues, "AutoStartTrayOnRemote", false);
        var autoDetectHostFromRdp = ParseBool(bridgeValues, "AutoDetectHostFromRdp", true);
        var allowFallback = ParseBool(bridgeValues, "AllowDirectHostFallback", false);
        var scriptName = bridgeValues.GetValueOrDefault("TargetScriptName", "capsflow.ahk").Trim();
        if (string.IsNullOrWhiteSpace(scriptName))
        {
            scriptName = "capsflow.ahk";
        }

        if (!IPAddress.IsLoopback(listenAddress) && string.IsNullOrWhiteSpace(token))
        {
            throw new InvalidOperationException("安全限制：非 127.0.0.1 监听必须配置非空 Token。");
        }

        return new BridgeConfig
        {
            Enabled = enabled,
            ListenAddress = listenAddress,
            Port = port,
            Token = token,
            AutoStartOnHost = autoStartHost,
            AutoStartTrayOnRemote = autoStartRemoteTray,
            AutoDetectHostFromRdp = autoDetectHostFromRdp,
            DefaultTargetPort = defaultTargetPort,
            AllowDirectHostFallback = allowFallback,
            TargetScriptName = scriptName,
            Targets = targets
        };
    }

    /// <summary>
    /// 生成包含随机 256-bit Bearer Token 的标准 remote-bridge.ini 文件。
    /// </summary>
    public static string WriteDefaultConfig(
        string iniPath,
        string listenAddress = "0.0.0.0",
        int port = DefaultPort,
        string? token = null,
        bool overwrite = false)
    {
        if (File.Exists(iniPath) && !overwrite)
        {
            throw new IOException($"配置文件已存在（如需覆盖请传入 --force）：{iniPath}");
        }

        if (!IPAddress.TryParse(listenAddress, out _))
        {
            throw new FormatException($"无效的 ListenAddress：{listenAddress}");
        }

        if (port is < 1 or > 65535)
        {
            throw new ArgumentOutOfRangeException(nameof(port), "端口必须在 1..65535 之间。");
        }

        var effectiveToken = string.IsNullOrWhiteSpace(token) ? GenerateToken() : token.Trim();
        var draft = new BridgeConfig
        {
            Enabled = true,
            ListenAddress = IPAddress.Parse(listenAddress),
            Port = port,
            Token = effectiveToken,
            AutoStartOnHost = true,
            AutoStartTrayOnRemote = false,
            AutoDetectHostFromRdp = true,
            DefaultTargetPort = port,
            AllowDirectHostFallback = false,
            TargetScriptName = "capsflow.ahk"
        };

        Save(iniPath, draft);
        return effectiveToken;
    }

    /// <summary>
    /// 创建尚未落盘时的默认可视化配置草稿（不写入磁盘）。
    /// </summary>
    public static BridgeConfig CreateDefaultDraft(bool generateToken = true) => new()
    {
        Enabled = true,
        ListenAddress = IPAddress.Any,
        Port = DefaultPort,
        Token = generateToken ? GenerateToken() : string.Empty,
        AutoStartOnHost = true,
        AutoStartTrayOnRemote = false,
        AutoDetectHostFromRdp = true,
        DefaultTargetPort = DefaultPort,
        AllowDirectHostFallback = false,
        TargetScriptName = "capsflow.ahk"
    };

    /// <summary>
    /// 校验并将 BridgeConfig 原子写入 remote-bridge.ini（UTF-8 无 BOM / CRLF）。
    /// </summary>
    public static void Save(string iniPath, BridgeConfig config)
    {
        ArgumentNullException.ThrowIfNull(config);
        if (config.Port is < 1 or > 65535)
        {
            throw new ArgumentOutOfRangeException(nameof(config), "监听端口必须在 1..65535 之间。");
        }
        if (config.DefaultTargetPort is < 1 or > 65535)
        {
            throw new ArgumentOutOfRangeException(nameof(config), "默认目标端口必须在 1..65535 之间。");
        }

        var trimmedToken = (config.Token ?? string.Empty).Trim();
        if (!IPAddress.IsLoopback(config.ListenAddress) && string.IsNullOrWhiteSpace(trimmedToken))
        {
            throw new InvalidOperationException("安全限制：非 127.0.0.1 监听必须配置非空 Token。");
        }

        var scriptName = string.IsNullOrWhiteSpace(config.TargetScriptName)
            ? "capsflow.ahk"
            : config.TargetScriptName.Trim();

        var normalizedTargets = new SortedDictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (var pair in config.Targets)
        {
            var key = pair.Key?.Trim() ?? string.Empty;
            var url = pair.Value?.Trim().TrimEnd('/') ?? string.Empty;
            if (string.IsNullOrWhiteSpace(key) || string.IsNullOrWhiteSpace(url))
            {
                continue;
            }
            if (key.Contains('=') || key.Contains('\r') || key.Contains('\n'))
            {
                throw new FormatException($"Targets 键名包含非法字符：{key}");
            }
            if (!Uri.TryCreate(url, UriKind.Absolute, out var uri) ||
                (!uri.Scheme.Equals("http", StringComparison.OrdinalIgnoreCase) &&
                 !uri.Scheme.Equals("https", StringComparison.OrdinalIgnoreCase)))
            {
                throw new FormatException($"Targets[{key}] 必须是有效的 http/https URL：{url}");
            }
            normalizedTargets[key] = url;
        }

        var lines = new List<string>
        {
            "; CapsFlow 局域网反向 RDP 桥接配置（远程电脑发送，操作电脑调度）",
            "; 此文件不随 Git 同步，也不应覆盖到 OneDrive 共享目录。",
            "[Bridge]",
            $"Enabled={config.Enabled.ToString().ToLowerInvariant()}",
            $"ListenAddress={config.ListenAddress}",
            $"Port={config.Port}",
            $"Token={trimmedToken}",
            $"AutoStartOnHost={config.AutoStartOnHost.ToString().ToLowerInvariant()}",
            $"AutoStartTrayOnRemote={config.AutoStartTrayOnRemote.ToString().ToLowerInvariant()}",
            $"AutoDetectHostFromRdp={config.AutoDetectHostFromRdp.ToString().ToLowerInvariant()}",
            $"DefaultTargetPort={config.DefaultTargetPort}",
            $"AllowDirectHostFallback={config.AllowDirectHostFallback.ToString().ToLowerInvariant()}",
            $"TargetScriptName={scriptName}",
            "",
            "[Targets]",
            "; 远程电脑可留空，使用当前 RDP 会话自动探测操作电脑的 IPv4。",
            "; 示例：Host=http://192.168.1.10:19847",
            "; 显式地址按 Host、Default、RDP 客户端电脑名查找，均优先于自动探测。"
        };

        foreach (var pair in normalizedTargets)
        {
            lines.Add($"{pair.Key}={pair.Value}");
        }
        lines.Add(string.Empty);

        var fullPath = Path.GetFullPath(iniPath);
        var directory = Path.GetDirectoryName(fullPath);
        if (!string.IsNullOrEmpty(directory))
        {
            Directory.CreateDirectory(directory);
        }

        var tempPath = fullPath + ".tmp-" + Guid.NewGuid().ToString("N");
        try
        {
            File.WriteAllText(tempPath, string.Join("\r\n", lines), new UTF8Encoding(false));
            File.Move(tempPath, fullPath, overwrite: true);
        }
        catch
        {
            if (File.Exists(tempPath))
            {
                File.Delete(tempPath);
            }
            throw;
        }
    }

    /// <summary>
    /// 生成 URL 安全的 256-bit 随机密钥。
    /// </summary>
    public static string GenerateToken()
    {
        Span<byte> bytes = stackalloc byte[32];
        RandomNumberGenerator.Fill(bytes);
        return Convert.ToHexString(bytes).ToLowerInvariant();
    }

    /// <summary>
    /// 常量时间校验 Bearer Token，防止时序侧信道泄露。
    /// </summary>
    public bool ValidateToken(string? providedToken)
    {
        if (string.IsNullOrWhiteSpace(Token))
        {
            return IPAddress.IsLoopback(ListenAddress);
        }

        if (string.IsNullOrEmpty(providedToken))
        {
            return false;
        }

        var expectedBytes = Encoding.UTF8.GetBytes(Token);
        var actualBytes = Encoding.UTF8.GetBytes(providedToken.Trim());
        return CryptographicOperations.FixedTimeEquals(expectedBytes, actualBytes);
    }

    private static string StripInlineComment(string raw)
    {
        var commentIndex = raw.IndexOf(" ;", StringComparison.Ordinal);
        if (commentIndex >= 0)
        {
            return raw[..commentIndex].Trim();
        }
        return raw.Trim();
    }

    private static bool ParseBool(IReadOnlyDictionary<string, string> values, string key, bool fallback)
    {
        if (!values.TryGetValue(key, out var text) || string.IsNullOrWhiteSpace(text))
        {
            return fallback;
        }

        if (bool.TryParse(text, out var parsed))
        {
            return parsed;
        }

        return text switch
        {
            "1" => true,
            "0" => false,
            _ => throw new FormatException($"配置项 {key} 不是有效布尔值：{text}")
        };
    }

    private static int ParsePort(IReadOnlyDictionary<string, string> values, string key, int fallback)
    {
        if (!values.TryGetValue(key, out var text) || string.IsNullOrWhiteSpace(text))
        {
            return fallback;
        }

        if (!int.TryParse(text, out var port) || port is < 1 or > 65535)
        {
            throw new FormatException($"配置项 {key} 端口无效：{text}");
        }

        return port;
    }
}
