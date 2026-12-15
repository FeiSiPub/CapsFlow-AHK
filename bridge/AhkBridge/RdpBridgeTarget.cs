using System.Net;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;

namespace AhkBridge;

public sealed record RdpClientSession(string ComputerName, IPAddress? Ipv4)
{
    private const int CurrentSession = -1;
    private const int ClientName = 10;
    private const int ClientAddress = 14;
    private const int AfInet = 2;
    private const int Ipv4Offset = 6;

    public static RdpClientSession ReadCurrent()
    {
        var name = Query(ClientName, (buffer, length) =>
            Marshal.PtrToStringUni(buffer, length / sizeof(char))?.TrimEnd('\0').Trim());
        var address = Query(ClientAddress, (buffer, length) =>
        {
            // WTS_CLIENT_ADDRESS 的 DWORD 之后，IPv4 从 Address 的第三个字节开始。
            if (length < Ipv4Offset + 4 || Marshal.ReadInt32(buffer) != AfInet)
            {
                return null;
            }
            var bytes = new byte[4];
            Marshal.Copy(buffer + Ipv4Offset, bytes, 0, bytes.Length);
            var ipv4 = new IPAddress(bytes);
            return ipv4.Equals(IPAddress.Any) || IPAddress.IsLoopback(ipv4) ? null : ipv4;
        });
        return new RdpClientSession(name ?? string.Empty, address);
    }

    private static T? Query<T>(int infoClass, Func<IntPtr, int, T?> read) where T : class
    {
        if (!WTSQuerySessionInformationW(IntPtr.Zero, CurrentSession, infoClass, out var buffer, out var length) ||
            buffer == IntPtr.Zero)
        {
            return null;
        }
        try
        {
            return read(buffer, length);
        }
        finally
        {
            WTSFreeMemory(buffer);
        }
    }

    [DllImport("wtsapi32.dll", ExactSpelling = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool WTSQuerySessionInformationW(
        IntPtr server, int sessionId, int infoClass, out IntPtr buffer, out int bytesReturned);

    [DllImport("wtsapi32.dll", ExactSpelling = true)]
    private static extern void WTSFreeMemory(IntPtr memory);
}

public sealed record RdpBridgeTarget(string Url, string Source)
{
    public string? MappingKey { get; init; }

    public static RdpBridgeTarget? Resolve(BridgeConfig config, RdpClientSession session)
    {
        // 保持与 applications.ahk 的 ResolveHostBridgeTarget 相同的优先级。
        foreach (var key in new[] { "Host", "Default", session.ComputerName })
        {
            if (key.Length != 0 && config.Targets.TryGetValue(key, out var url) && !string.IsNullOrWhiteSpace(url))
            {
                return new RdpBridgeTarget(url.Trim().TrimEnd('/'), $"固定地址（{key}）") { MappingKey = key };
            }
        }
        if (config.AutoDetectHostFromRdp && session.Ipv4 is not null)
        {
            return new RdpBridgeTarget($"http://{session.Ipv4}:{config.DefaultTargetPort}", "RDP 自动探测");
        }
        if (config.AllowDirectHostFallback && Regex.IsMatch(session.ComputerName, @"^[A-Za-z0-9.\-]+$"))
        {
            return new RdpBridgeTarget($"http://{session.ComputerName}:{config.DefaultTargetPort}", "按 RDP 客户端电脑名连接");
        }
        return null;
    }
}
