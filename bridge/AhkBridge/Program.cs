using System.Net;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Windows.Forms;
using AhkBridge.Ui;

namespace AhkBridge;

/// <summary>
/// AhkBridge 入口：同时支持局域网 HTTP 桥接守护（serve）、托盘/可视化面板（ui/--tray）与 AHK 部署运维命令行（deploy/check/test/status/startup/send）。
/// </summary>
public static class Program
{
    [STAThread]
    public static int Main(string[] args)
    {
        Console.OutputEncoding = new UTF8Encoding(false);
        var command = args.Length > 0 ? args[0].Trim().ToLowerInvariant() : "ui";
        var rest = args.Length > 1 ? args[1..] : Array.Empty<string>();

        try
        {
            return command switch
            {
                "version" or "--version" => PrintVersion(),
                "ui" or "--ui" or "panel" or "--panel" => RunTrayUi(rest, forceServerStart: false, showPanel: true),
                "serve" or "--serve" => RunServe(rest),
                "init-config" => RunInitConfig(rest),
                "health" => RunHealthAsync(rest).GetAwaiter().GetResult(),
                "send" => RunSendAsync(rest).GetAwaiter().GetResult(),
                "pair-info" => RunPairInfo(rest),
                "pair" => RunPairAsync(rest).GetAwaiter().GetResult(),
                "deploy" => RunDeploy(rest),
                "check" => RunCheck(rest),
                "test" => RunTest(rest),
                "status" => RunStartup(new[] { "status" }.Concat(rest).ToArray()),
                "startup" => RunStartup(rest),
                "-h" or "--help" or "help" => PrintUsage(),
                _ => throw new ArgumentException($"未知子命令：{command}")
            };
        }
        catch (Exception ex)
        {
            Console.Error.WriteLine($"错误：{ex.Message}");
            return 1;
        }
    }

    private static int RunServe(string[] args)
    {
        var withTray = HasFlag(args, "--tray") || HasFlag(args, "--panel") || HasFlag(args, "--ui");
        if (withTray)
        {
            var showPanel = HasFlag(args, "--panel") || HasFlag(args, "--ui");
            return RunTrayUi(args, forceServerStart: true, showPanel: showPanel);
        }

        return RunServeHeadlessAsync(args).GetAwaiter().GetResult();
    }

    private static async Task<int> RunServeHeadlessAsync(string[] args)
    {
        var configPath = GetOption(args, "--config") ?? ResolveDefaultConfigPath();
        var config = BridgeConfig.Load(configPath);
        if (!config.Enabled)
        {
            Console.WriteLine("remote-bridge.ini 中 Enabled=false，桥接服务未启动。");
            return 0;
        }

        var mutexName = BuildInstanceMutexName(configPath);
        using var instanceMutex = new Mutex(true, mutexName, out var createdNew);
        if (!createdNew)
        {
            Console.WriteLine("检测到已有同配置 AhkBridge 实例在运行，退出当前重复进程。");
            return 0;
        }

        var runtimeDir = Path.GetDirectoryName(Path.GetFullPath(configPath));
        var messenger = new AhkWindowMessenger(runtimeDir, config.TargetScriptName);
        await using var server = new BridgeHttpServer(config, messenger);

        using var cts = new CancellationTokenSource();
        Console.CancelKeyPress += (_, e) =>
        {
            e.Cancel = true;
            cts.Cancel();
        };

        Console.WriteLine($"AhkBridge 已启动监听：http://{config.ListenAddress}:{config.Port}/");
        await server.RunUntilCancelledAsync(cts.Token);
        return 0;
    }

    private static int RunTrayUi(string[] args, bool forceServerStart, bool showPanel)
    {
        var configPath = GetOption(args, "--config") ?? ResolveDefaultConfigPath();
        var destination = DeploymentRunner.ResolveDefaultDestinationDirectory(configPath);
        var repoRoot = GetOption(args, "--repo");
        if (HasFlag(args, "--start-ahk") &&
            !new AhkWindowMessenger(destination).Probe().AhkRunning)
        {
            DeploymentRunner.StartLocalAhk(destination);
        }
        var showUiEventName = BuildShowUiEventName(configPath);

        if (showPanel && TrySignalExistingTray(showUiEventName))
        {
            return 0;
        }

        var serviceMutexName = BuildInstanceMutexName(configPath);
        var uiMutexName = BuildUiMutexName(configPath);
        using var uiMutex = new Mutex(true, uiMutexName, out var uiCreatedNew);
        if (!uiCreatedNew)
        {
            _ = TrySignalExistingTray(showUiEventName);
            return 0;
        }

        Mutex? ownedServiceMutex = null;
        var startServer = false;
        try
        {
            var serviceMutex = new Mutex(true, serviceMutexName, out var serviceCreatedNew);
            if (serviceCreatedNew)
            {
                ownedServiceMutex = serviceMutex;
                if (forceServerStart)
                {
                    startServer = true;
                }
                else
                {
                    if (DeploymentRunner.ReadLocalRole(destination) == "Host" && File.Exists(configPath))
                    {
                        try
                        {
                            var parsed = BridgeConfig.Load(configPath);
                            startServer = parsed.Enabled && parsed.AutoStartOnHost;
                        }
                        catch
                        {
                            startServer = false;
                        }
                    }
                }
            }
            else
            {
                serviceMutex.Dispose();
                if (forceServerStart && !showPanel)
                {
                    Console.WriteLine("检测到已有同配置 AhkBridge 服务实例在运行，退出当前重复进程。");
                    return 0;
                }
            }

            ConsoleVisibilityHelper.HideIfStandaloneConsole();
            Application.SetHighDpiMode(HighDpiMode.PerMonitorV2);
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            var controller = new BridgeServiceController(configPath);
            using var context = new TrayApplicationContext(controller, startServer, showPanel, showUiEventName, repoRoot);
            Application.Run(context);
            return 0;
        }
        finally
        {
            ownedServiceMutex?.Dispose();
        }
    }

    private static bool TrySignalExistingTray(string showUiEventName)
    {
        try
        {
            if (EventWaitHandle.TryOpenExisting(showUiEventName, out var existing))
            {
                using (existing)
                {
                    existing.Set();
                    return true;
                }
            }
        }
        catch
        {
            // 忽略无权或不存在信号，回退按新实例处理
        }
        return false;
    }

    private static int RunInitConfig(string[] args)
    {
        var targetDir = GetOption(args, "--dir") ?? Path.GetDirectoryName(ResolveDefaultConfigPath())!;
        var iniPath = Path.Combine(targetDir, "remote-bridge.ini");
        var listen = GetOption(args, "--listen") ?? "0.0.0.0";
        var portText = GetOption(args, "--port");
        var port = string.IsNullOrWhiteSpace(portText) ? BridgeConfig.DefaultPort : int.Parse(portText);
        var token = GetOption(args, "--token");
        var force = HasFlag(args, "--force");

        var writtenToken = BridgeConfig.WriteDefaultConfig(iniPath, listen, port, token, force);
        Console.WriteLine($"已生成桥接配置：{iniPath}");
        Console.WriteLine($"共享 Bearer Token：{writtenToken}");
        return 0;
    }

    private static async Task<int> RunHealthAsync(string[] args)
    {
        var url = GetOption(args, "--target") ?? GetOption(args, "--url");
        if (string.IsNullOrWhiteSpace(url))
        {
            var config = BridgeConfig.Load(GetOption(args, "--config") ?? ResolveDefaultConfigPath());
            var host = IPAddress.IsLoopback(config.ListenAddress) || config.ListenAddress.Equals(IPAddress.Any)
                ? "127.0.0.1"
                : config.ListenAddress.ToString();
            url = $"http://{host}:{config.Port}";
        }

        using var client = new HttpClient { Timeout = TimeSpan.FromSeconds(2) };
        var response = await client.GetAsync(url.TrimEnd('/') + "/health");
        var body = await response.Content.ReadAsStringAsync();
        Console.WriteLine($"HTTP {(int)response.StatusCode}: {body}");
        return response.IsSuccessStatusCode ? 0 : 1;
    }

    private static async Task<int> RunSendAsync(string[] args)
    {
        var action = GetOption(args, "--action") ?? throw new ArgumentException("请通过 --action 指定动作。");
        var configPath = GetOption(args, "--config") ?? ResolveDefaultConfigPath();
        var targetArg = GetOption(args, "--target") ?? GetOption(args, "--url");
        var token = GetOption(args, "--token");

        BridgeConfig? config = File.Exists(configPath) ? BridgeConfig.Load(configPath) : null;
        if (string.IsNullOrWhiteSpace(token))
        {
            token = config?.Token ?? string.Empty;
        }

        var targetUrl = ResolveTargetUrl(targetArg, config);
        using var client = new HttpClient { Timeout = TimeSpan.FromSeconds(2) };
        using var request = new HttpRequestMessage(HttpMethod.Post, targetUrl.TrimEnd('/') + "/command")
        {
            Content = new StringContent(JsonSerializer.Serialize(new { action }), Encoding.UTF8, "application/json")
        };
        if (!string.IsNullOrWhiteSpace(token))
        {
            request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", token);
        }

        var response = await client.SendAsync(request);
        var body = await response.Content.ReadAsStringAsync();
        Console.WriteLine($"HTTP {(int)response.StatusCode}: {body}");
        return response.IsSuccessStatusCode ? 0 : 1;
    }

    private static int RunDeploy(string[] args)
    {
        var moduleRoot = DeploymentRunner.LocateAhkModuleRoot(GetOption(args, "--repo"));
        var psArgs = new List<string>();
        AddMappedOption(args, psArgs, "--role", "-Role");
        AddMappedOption(args, psArgs, "--dest", "-DestinationDirectory");
        AddMappedOption(args, psArgs, "--ahk", "-AutoHotkeyPath");
        if (HasFlag(args, "--dry-run")) psArgs.Add("-DryRun");
        if (HasFlag(args, "--skip-reload")) psArgs.Add("-SkipReload");
        return DeploymentRunner.RunScript(moduleRoot, Path.Combine("scripts", "deploy.ps1"), psArgs);
    }

    private static int RunPairInfo(string[] args)
    {
        var path = GetOption(args, "--config") ?? ResolveDefaultConfigPath();
        var config = BridgeConfig.Load(path);
        if (!config.Enabled)
        {
            throw new InvalidOperationException("桥接已停用，请在操作电脑的面板启用并启动监听。");
        }
        var info = BridgeConnectionInfo.FromListener(config, config.Port);
        info.CopyToClipboard();
        Console.WriteLine("已复制操作电脑的连接信息。请确认操作电脑正在监听，然后在远程电脑的面板点击「粘贴并测试」。");
        return 0;
    }

    private static async Task<int> RunPairAsync(string[] args)
    {
        var path = GetOption(args, "--config") ?? ResolveDefaultConfigPath();
        var address = GetOption(args, "--target") ?? throw new ArgumentException("请通过 --target 指定操作电脑地址。");
        var url = BridgeConnectionInfo.ParseFixedAddress(address.Trim(), BridgeConfig.DefaultPort);
        var uri = new Uri(url);
        var token = Console.ReadLine()?.Trim() ?? string.Empty;
        var info = new BridgeConnectionInfo(uri.IdnHost, uri.Port, token, []);
        await using var controller = new BridgeServiceController(path);
        if (controller.ConfigError is not null)
        {
            throw new InvalidOperationException("远程电脑的配置无法读取，请修正配置后重试。");
        }
        var candidate = info.ApplyToRemote(controller.CurrentConfig, url, RdpClientSession.ReadCurrent().ComputerName);
        var result = await controller.TestConnectionAsync(url, token);
        Console.WriteLine(result.Message);
        if (!result.Reachable) return 1;

        BridgeConfig.Save(path, candidate);
        Console.WriteLine($"已保存远程电脑的连接配置：{path}");
        return 0;
    }

    private static int RunCheck(string[] args)
    {
        var moduleRoot = DeploymentRunner.LocateAhkModuleRoot(GetOption(args, "--repo"));
        var psArgs = new List<string>();
        AddMappedOption(args, psArgs, "--ahk", "-AutoHotkeyPath");
        return DeploymentRunner.RunScript(moduleRoot, Path.Combine("scripts", "validate.ps1"), psArgs);
    }

    private static int RunTest(string[] args)
    {
        var moduleRoot = DeploymentRunner.LocateAhkModuleRoot(GetOption(args, "--repo"));
        var psArgs = new List<string>();
        AddMappedOption(args, psArgs, "--ahk", "-AutoHotkeyPath");
        if (HasFlag(args, "--skip-ui")) psArgs.Add("-SkipUi");
        if (HasFlag(args, "--ui-only")) psArgs.Add("-UiOnly");
        return DeploymentRunner.RunScript(moduleRoot, Path.Combine("tests", "verify-autohotkey.ps1"), psArgs);
    }

    private static int RunStartup(string[] args)
    {
        var moduleRoot = DeploymentRunner.LocateAhkModuleRoot(GetOption(args, "--repo"));
        var psArgs = DeploymentRunner.BuildStartupScriptArgs(args);
        return DeploymentRunner.RunScript(moduleRoot, Path.Combine("scripts", "manage-startup.ps1"), psArgs);
    }

    private static string ResolveTargetUrl(string? targetArg, BridgeConfig? config)
    {
        if (!string.IsNullOrWhiteSpace(targetArg))
        {
            if (targetArg.StartsWith("http://", StringComparison.OrdinalIgnoreCase) ||
                targetArg.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
            {
                return targetArg;
            }

            if (config is not null && config.Targets.TryGetValue(targetArg, out var mapped))
            {
                return mapped;
            }

            var port = config?.DefaultTargetPort ?? BridgeConfig.DefaultPort;
            return $"http://{targetArg}:{port}";
        }

        if (config is not null &&
            (config.Targets.TryGetValue("Host", out var configuredUrl) ||
             config.Targets.TryGetValue("Default", out configuredUrl)))
        {
            return configuredUrl;
        }

        throw new ArgumentException("请通过 --target 指定目标主机/URL，或在配置文件 [Targets] 中配置 Host / Default。");
    }

    public static string ResolveDefaultConfigPath(string? baseDirectory = null)
    {
        var baseDir = Path.GetFullPath(string.IsNullOrWhiteSpace(baseDirectory) ? AppContext.BaseDirectory : baseDirectory)
            .TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar);
        var localIni = Path.Combine(baseDir, "remote-bridge.ini");
        var parentDir = Directory.GetParent(baseDir)?.FullName;
        if (!string.IsNullOrWhiteSpace(parentDir))
        {
            var parentIni = Path.Combine(parentDir, "remote-bridge.ini");
            if (File.Exists(parentIni))
            {
                return parentIni;
            }

            var isBridgeFolder = string.Equals(Path.GetFileName(baseDir), "bridge", StringComparison.OrdinalIgnoreCase);
            var parentIsAhkRuntime = File.Exists(Path.Combine(parentDir, "capsflow.ahk")) ||
                                     File.Exists(Path.Combine(parentDir, "role.txt"));
            if ((isBridgeFolder || parentIsAhkRuntime) && !File.Exists(localIni))
            {
                return parentIni;
            }
        }

        return localIni;
    }

    private static string BuildInstanceMutexName(string configPath) => BuildNamedHash("Local\\CapsFlow.AhkBridge.", configPath);
    private static string BuildUiMutexName(string configPath) => BuildNamedHash("Local\\CapsFlow.AhkBridge.Ui.", configPath);
    private static string BuildShowUiEventName(string configPath) => BuildNamedHash("Local\\CapsFlow.AhkBridge.ShowUi.", configPath);

    private static string BuildNamedHash(string prefix, string configPath)
    {
        var hash = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(Path.GetFullPath(configPath).ToLowerInvariant())));
        return prefix + hash[..16];
    }

    private static string? GetOption(string[] args, string name)
    {
        for (var i = 0; i < args.Length - 1; i++)
        {
            if (args[i].Equals(name, StringComparison.OrdinalIgnoreCase))
            {
                return args[i + 1];
            }
        }
        return null;
    }

    private static bool HasFlag(string[] args, string name) =>
        args.Any(a => a.Equals(name, StringComparison.OrdinalIgnoreCase));

    private static void AddMappedOption(string[] args, List<string> psArgs, string cliName, string psName)
    {
        var value = GetOption(args, cliName);
        if (!string.IsNullOrWhiteSpace(value))
        {
            psArgs.Add(psName);
            psArgs.Add(value);
        }
    }

    private static int PrintVersion()
    {
        Console.WriteLine($"AhkBridge {BridgeVersion.ProductVersion}（构建 {BridgeVersion.BuildId}）");
        return 0;
    }

    private static int PrintUsage()
    {
        Console.WriteLine("""
AhkBridge - CapsFlow 局域网指令桥接与部署工具

用法:
  AhkBridge --version                                  显示程序版本、Git 提交与构建标识
  AhkBridge [ui] [--config <ini>] [--repo <路径>] [--start-ahk]  打开面板，可同时启动本机 AHK
  AhkBridge serve [--tray] [--panel] [--config <ini>]    启动局域网桥接监听（可附带托盘）
  AhkBridge init-config [--dir <目录>] [--listen 0.0.0.0] [--port 19847] [--force]
  AhkBridge health [--target <url>]
  AhkBridge send --action <rdp-toggle|rdp-focus-toggle|rdp-cycle-next|rdp-cycle-prev|rdp-minimize-all|rdp-switcher> [--target <hostOrUrl>] [--token <token>]
  AhkBridge pair-info [--config <ini>]                  复制操作电脑的连接信息
  AhkBridge pair --target <url> [--config <ini>]        从标准输入读取 Token，测试后保存远程电脑配置
  AhkBridge deploy [--role Host|Remote] [--dest <目录>] [--dry-run] [--skip-reload] [--repo <路径>]
  AhkBridge check [--repo <路径>]
  AhkBridge test [--skip-ui|--ui-only] [--repo <路径>]
  AhkBridge status | startup <enable|disable|status> [--start] [--repo <路径>]
""");
        return 0;
    }
}
