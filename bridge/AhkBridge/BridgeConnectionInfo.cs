using System.Net;
using System.Text.Json;
using System.Windows.Forms;

namespace AhkBridge;

/// <summary>
/// 操作电脑复制的连接信息。默认目标由 RDP 会话解析，并与连接信息中的地址核对。
/// </summary>
public sealed record BridgeConnectionInfo(string ComputerName, int Port, string Token, string[] Addresses)
{
    // 保持与 4.0.3 双向配对兼容，协议标识不随产品改名。
    private const string ClipboardHeader = "StarGate AhkBridge 1";
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);

    public override string ToString() => $"{ComputerName}:{Port}";

    public static BridgeConnectionInfo FromListener(BridgeConfig config, int port)
    {
        if (IPAddress.IsLoopback(config.ListenAddress) || string.IsNullOrWhiteSpace(config.Token))
        {
            throw new InvalidOperationException("当前配置仅供本机测试。请在操作电脑设置局域网监听地址和 Token。");
        }

        var addresses = config.ListenAddress.Equals(IPAddress.Any)
            ? Ui.BridgeServiceController.GetClassifiedLocalIpv4Addresses().OrderByDescending(ip => ip.IsPhysical)
                .Select(ip => ip.IpAddress).Distinct(StringComparer.Ordinal).Take(64).ToArray()
            : config.ListenAddress.Equals(IPAddress.IPv6Any) ? [] : new[] { config.ListenAddress.ToString() };
        if (addresses.Length == 0)
        {
            throw new InvalidOperationException("当前监听未找到可复制的地址。请在高级设置中选择有效网卡地址。");
        }
        return new BridgeConnectionInfo(Environment.MachineName, port, config.Token, addresses);
    }

    public string ToClipboardText()
    {
        Validate();
        return $"{ClipboardHeader}\r\n{JsonSerializer.Serialize(this, JsonOptions)}";
    }

    public void CopyToClipboard()
    {
        var data = new DataObject();
        data.SetText(ToClipboardText(), TextDataFormat.UnicodeText);
        // 允许会话剪贴板重定向，排除本机历史记录和云同步。
        data.SetData("CanIncludeInClipboardHistory", new MemoryStream(new byte[4]));
        data.SetData("CanUploadToCloudClipboard", new MemoryStream(new byte[4]));
        Clipboard.SetDataObject(data, true, 5, 100);
    }

    public static BridgeConnectionInfo ParseClipboardText(string text)
    {
        text = text.Trim();
        var separator = text.IndexOf('\n');
        if (text.Length > 8192 || separator < 0 || text[..separator].TrimEnd('\r') != ClipboardHeader)
        {
            throw new FormatException("请先在操作电脑点击「复制连接信息」，再到这里粘贴。");
        }

        BridgeConnectionInfo? info;
        try
        {
            info = JsonSerializer.Deserialize<BridgeConnectionInfo>(text[(separator + 1)..], JsonOptions);
        }
        catch (JsonException)
        {
            throw new FormatException("连接信息不完整，请在操作电脑重新复制。");
        }
        if (info is null)
        {
            throw new FormatException("连接信息不完整，请在操作电脑重新复制。");
        }
        info.Validate();
        return info;
    }

    public BridgeConfig ApplyToRemote(BridgeConfig config, string fixedAddress, string rdpClientName)
    {
        Validate();
        var candidate = config with { Enabled = true, Token = Token, DefaultTargetPort = Port };
        if (string.IsNullOrWhiteSpace(fixedAddress))
        {
            return candidate;
        }

        // 优先写入当前操作电脑的专用条目。已有全局条目保持原优先级，由用户显式更新。
        var targets = new Dictionary<string, string>(config.Targets, StringComparer.OrdinalIgnoreCase)
        {
            [GetManualTargetKey(config, rdpClientName)] = ParseFixedAddress(fixedAddress.Trim(), Port)
        };
        return candidate with { Targets = targets };
    }

    private static string GetManualTargetKey(BridgeConfig config, string rdpClientName)
    {
        if (config.Targets.ContainsKey("Host")) return "Host";
        if (config.Targets.ContainsKey("Default")) return "Default";
        return string.IsNullOrWhiteSpace(rdpClientName) ? "Host" : rdpClientName;
    }

    public bool IncludesTarget(string url) =>
        Uri.TryCreate(url, UriKind.Absolute, out var uri) && uri.Scheme is "http" or "https" &&
        uri.Port == Port && uri.UserInfo.Length == 0 &&
        (string.Equals(uri.IdnHost, ComputerName, StringComparison.OrdinalIgnoreCase) ||
         (IPAddress.TryParse(uri.Host, out var ip) && Addresses.Any(address => IPAddress.Parse(address).Equals(ip))));

    private void Validate()
    {
        if (string.IsNullOrWhiteSpace(ComputerName) || ComputerName.Length > 255 || ComputerName.Any(char.IsControl) ||
            Port is < 1 or > 65535 ||
            string.IsNullOrWhiteSpace(Token) || Token.Length > 512 || Token.Any(ch => ch is < '!' or > '~') ||
            Token[0] is '\'' or '"' || Token[^1] is '\'' or '"' ||
            Addresses is null || Addresses.Length > 64 || Addresses.Any(address => !IPAddress.TryParse(address, out _)))
        {
            throw new FormatException("连接信息的电脑名、端口、密钥或地址无效，请核对操作电脑的配置后重新复制。");
        }
    }

    internal static string ParseFixedAddress(string text, int port)
    {
        if (IPAddress.TryParse(text, out var ip))
        {
            return new UriBuilder("http", ip.ToString(), port).Uri.AbsoluteUri.TrimEnd('/');
        }
        if (Uri.CheckHostName(text) == UriHostNameType.Dns)
        {
            return new UriBuilder("http", text, port).Uri.AbsoluteUri.TrimEnd('/');
        }
        var url = text.Contains("://", StringComparison.Ordinal) ? text : $"http://{text}";
        if (!Uri.TryCreate(url, UriKind.Absolute, out var uri) ||
            uri.Scheme is not ("http" or "https") || uri.Host.Length == 0 || uri.Port == 0 ||
            uri.UserInfo.Length != 0 || uri.AbsolutePath != "/" || uri.Query.Length != 0 || uri.Fragment.Length != 0)
        {
            throw new FormatException("指定地址应为 IP、电脑名或带端口的 HTTP(S) 地址，例如 http://192.168.1.10:19847。");
        }
        return uri.AbsoluteUri.TrimEnd('/');
    }
}
