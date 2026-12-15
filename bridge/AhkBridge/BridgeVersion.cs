using System.Reflection;

namespace AhkBridge;

/// <summary>
/// 版本来自当前加载的程序集。`+` 后通常为 .NET SDK 写入的 Git 提交。
/// </summary>
internal static class BridgeVersion
{
    private static readonly Assembly BridgeAssembly = typeof(BridgeVersion).Assembly;

    public static string ProductVersion { get; } =
        BridgeAssembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion
        ?? BridgeAssembly.GetName().Version?.ToString()
        ?? "未知";

    // 同一 Git 提交上的本地修改也可通过模块标识区分。
    public static string BuildId { get; } = BridgeAssembly.ManifestModule.ModuleVersionId.ToString("N")[..12];

    public static string DisplayVersion { get; } = ProductVersion.Split('+', 2)[0];
}
