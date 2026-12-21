using System.Diagnostics;
using System.Text;

namespace AhkBridge;

/// <summary>
/// AHK 部署与运维编排器：定位 CapsFlow 仓库并委托现有 PowerShell 权威脚本执行，避免重复实现校验与回滚逻辑。
/// </summary>
public static class DeploymentRunner
{
    /// <summary>安装脚本写入运行目录的仓库路径记录文件名。</summary>
    public const string RepoRootRecordFileName = "repo-root.txt";

    /// <summary>
    /// 读取 install.ps1 记录在运行目录中的仓库路径。托盘或 AHK 菜单打开面板时没有 --repo 参数，
    /// 已有后台实例时桌面快捷方式的 --repo 也会被丢弃，因此需要这条持久来源。
    /// </summary>
    public static string? ReadRecordedRepoRoot(string? runtimeDirectory)
    {
        if (string.IsNullOrWhiteSpace(runtimeDirectory))
        {
            return null;
        }

        try
        {
            var record = Path.Combine(runtimeDirectory, RepoRootRecordFileName);
            if (!File.Exists(record))
            {
                return null;
            }

            var text = File.ReadAllText(record, Encoding.UTF8).Trim().Trim('"');
            return text.Length == 0 ? null : text;
        }
        catch (IOException)
        {
            return null;
        }
        catch (UnauthorizedAccessException)
        {
            return null;
        }
    }

    /// <summary>
    /// 尝试定位 CapsFlow 仓库根目录。
    /// </summary>
    public static bool TryLocateAhkModuleRoot(out string moduleRoot, string? explicitRepoRoot = null, string? runtimeDirectory = null)
    {
        var candidates = new List<string>();
        if (!string.IsNullOrWhiteSpace(explicitRepoRoot))
        {
            candidates.Add(explicitRepoRoot.Trim());
        }

        var envRepo = Environment.GetEnvironmentVariable("CAPSFLOW_REPO");
        if (!string.IsNullOrWhiteSpace(envRepo))
        {
            candidates.Add(envRepo.Trim());
        }

        var recorded = ReadRecordedRepoRoot(string.IsNullOrWhiteSpace(runtimeDirectory)
            ? ResolveDefaultDestinationDirectory()
            : runtimeDirectory);
        if (recorded is not null)
        {
            candidates.Add(recorded);
        }

        foreach (var seed in new[] { Environment.CurrentDirectory, AppContext.BaseDirectory })
        {
            var cursor = new DirectoryInfo(Path.GetFullPath(seed));
            while (cursor is not null)
            {
                candidates.Add(cursor.FullName);
                cursor = cursor.Parent;
            }
        }

        foreach (var candidate in candidates.Distinct(StringComparer.OrdinalIgnoreCase))
        {
            var direct = Path.Combine(candidate, "scripts", "deploy.ps1");
            if (File.Exists(direct) && File.Exists(Path.Combine(candidate, "src", "capsflow.ahk")))
            {
                moduleRoot = Path.GetFullPath(candidate);
                return true;
            }
        }

        moduleRoot = string.Empty;
        return false;
    }

    /// <summary>
    /// 按显式参数 -> 环境变量 CAPSFLOW_REPO -> 运行目录 repo-root.txt -> 向上遍历查找 CapsFlow 仓库根目录。
    /// </summary>
    public static string LocateAhkModuleRoot(string? explicitRepoRoot = null, string? runtimeDirectory = null)
    {
        if (TryLocateAhkModuleRoot(out var moduleRoot, explicitRepoRoot, runtimeDirectory))
        {
            return moduleRoot;
        }

        throw new DirectoryNotFoundException("未找到 CapsFlow 仓库目录，请通过 --repo 或环境变量 CAPSFLOW_REPO 指定。");
    }

    /// <summary>
    /// 解析本机 AHK 默认部署目标目录，与 validate.ps1 保持一致。
    /// </summary>
    public static string ResolveDefaultDestinationDirectory(string? configPath = null)
    {
        if (!string.IsNullOrWhiteSpace(configPath))
        {
            var cfgDir = Path.GetDirectoryName(Path.GetFullPath(configPath));
            if (!string.IsNullOrWhiteSpace(cfgDir) &&
                (File.Exists(Path.Combine(cfgDir, "capsflow.ahk")) || File.Exists(Path.Combine(cfgDir, "role.txt"))))
            {
                return cfgDir;
            }
        }

        var envDest = Environment.GetEnvironmentVariable("CAPSFLOW_DEST");
        if (!string.IsNullOrWhiteSpace(envDest))
        {
            return Path.GetFullPath(envDest.Trim().Trim('"'));
        }

        var parentDir = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, ".."));
        if (File.Exists(Path.Combine(parentDir, "capsflow.ahk")) || File.Exists(Path.Combine(parentDir, "role.txt")))
        {
            return parentDir;
        }

        return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "CapsFlow", "Runtime");
    }

    /// <summary>
    /// 读取指定部署目录与环境变量对应的机器角色（Remote / Host）。
    /// </summary>
    public static string ReadLocalRole(string destinationDirectory)
    {
        if (!string.IsNullOrWhiteSpace(destinationDirectory))
        {
            var roleFile = Path.Combine(destinationDirectory, "role.txt");
            if (File.Exists(roleFile))
            {
                var content = File.ReadAllText(roleFile, Encoding.UTF8).Trim();
                if (content.Equals("Remote", StringComparison.OrdinalIgnoreCase)) return "Remote";
                if (content.Equals("Host", StringComparison.OrdinalIgnoreCase)) return "Host";
            }
        }

        var envRole = Environment.GetEnvironmentVariable("CAPSFLOW_ROLE")?.Trim();
        if (string.Equals(envRole, "Remote", StringComparison.OrdinalIgnoreCase)) return "Remote";
        if (string.Equals(envRole, "Host", StringComparison.OrdinalIgnoreCase)) return "Host";
        return "Host";
    }

    public static string GetRoleDisplayName(string role) =>
        string.Equals(role, "Remote", StringComparison.OrdinalIgnoreCase) ? "远程电脑" : "操作电脑";

    public static string GetDefaultUiaInterpreterPath() =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "CapsFlow", "AutoHotkey_UIA.exe");

    public static bool IsUiAccessEnabledInLocalIni(string localIniPath)
    {
        if (string.IsNullOrWhiteSpace(localIniPath) || !File.Exists(localIniPath))
        {
            return false;
        }

        using var reader = new StreamReader(localIniPath, Encoding.UTF8, detectEncodingFromByteOrderMarks: true);
        var inUiSection = false;
        while (reader.ReadLine() is { } rawLine)
        {
            var line = rawLine.Trim();
            if (line.Length == 0 || line.StartsWith(';') || line.StartsWith('#'))
            {
                continue;
            }
            if (line.StartsWith('[') && line.EndsWith(']') && line.Length >= 2)
            {
                inUiSection = line[1..^1].Trim().Equals("UI", StringComparison.OrdinalIgnoreCase);
                continue;
            }
            if (!inUiSection)
            {
                continue;
            }
            var eq = line.IndexOf('=');
            if (eq <= 0)
            {
                continue;
            }
            var key = line[..eq].Trim();
            if (!key.Equals("EnableUIAccess", StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }
            var valText = line[(eq + 1)..];
            var commentIdx = valText.IndexOf(" ;", StringComparison.Ordinal);
            if (commentIdx >= 0)
            {
                valText = valText[..commentIdx];
            }
            return int.TryParse(valText.Trim(), out var numeric) && numeric is > 0 and <= 60000;
        }
        return false;
    }

    public static string ResolveRuntimeInterpreter(string destinationDirectory, string? uiaInterpreterPath = null)
    {
        var fallback = Path.Combine(destinationDirectory, "AutoHotkey.exe");
        var localIni = Path.Combine(destinationDirectory, "local.ini");
        if (!IsUiAccessEnabledInLocalIni(localIni))
        {
            return fallback;
        }

        var candidateUia = string.IsNullOrWhiteSpace(uiaInterpreterPath)
            ? GetDefaultUiaInterpreterPath()
            : Path.GetFullPath(uiaInterpreterPath);
        return File.Exists(candidateUia) ? candidateUia : fallback;
    }

    public static void StartLocalAhk(string destinationDirectory)
    {
        var script = Path.Combine(destinationDirectory, "capsflow.ahk");
        var fallbackInterpreter = Path.Combine(destinationDirectory, "AutoHotkey.exe");
        if (!File.Exists(script) || !File.Exists(fallbackInterpreter))
        {
            throw new FileNotFoundException($"运行目录缺少 AutoHotkey.exe 或 capsflow.ahk：{destinationDirectory}");
        }

        var preferredInterpreter = ResolveRuntimeInterpreter(destinationDirectory);
        try
        {
            using var process = Process.Start(new ProcessStartInfo(preferredInterpreter)
            {
                Arguments = $"\"{script}\"",
                WorkingDirectory = destinationDirectory,
                UseShellExecute = true
            }) ?? throw new InvalidOperationException("无法启动本机 AutoHotkey。");
            return;
        }
        catch (System.ComponentModel.Win32Exception) when (!string.Equals(preferredInterpreter, fallbackInterpreter, StringComparison.OrdinalIgnoreCase))
        {
            // 若 UIAccess 签名或证书失效触发系统拦截，平滑回退至运行目录普通解释器。
        }

        using var fallbackProcess = Process.Start(new ProcessStartInfo(fallbackInterpreter)
        {
            Arguments = $"\"{script}\"",
            WorkingDirectory = destinationDirectory,
            UseShellExecute = true
        }) ?? throw new InvalidOperationException("无法启动本机 AutoHotkey。");
    }

    public static void RunInstallationInConsole(string moduleRoot, IReadOnlyList<string> args)
    {
        // 更新面板自身时，脚本可能结束调用者。将部署结果保留在独立的 PowerShell 窗口。
        var install = CreatePowerShellStartInfo(moduleRoot, Path.Combine("scripts", "install.ps1"), args, redirectOutput: false);
        var command = "& powershell.exe " + string.Join(" ", install.ArgumentList.Select(arg => "'" + arg.Replace("'", "''") + "'"));
        var startInfo = new ProcessStartInfo("powershell.exe")
        {
            Arguments = "-NoProfile -NoExit -EncodedCommand " + Convert.ToBase64String(Encoding.Unicode.GetBytes(command)),
            WorkingDirectory = install.WorkingDirectory,
            UseShellExecute = true
        };
        using var process = Process.Start(startInfo) ?? throw new InvalidOperationException("无法打开部署窗口。");
    }

    /// <summary>
    /// 将 AhkBridge 命令行参数映射转换为受管脚本 manage-startup.ps1 的参数列表。
    /// </summary>
    public static IReadOnlyList<string> BuildStartupScriptArgs(IReadOnlyList<string> args)
    {
        var psArgs = new List<string>();
        for (var i = 0; i < args.Count; i++)
        {
            var token = args[i];
            if (token.Equals("--repo", StringComparison.OrdinalIgnoreCase)) { i++; continue; }
            if (token.Equals("-Action", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Count) { psArgs.AddRange(new[] { "-Action", args[++i] }); continue; }
            if (token.Equals("enable", StringComparison.OrdinalIgnoreCase)) { psArgs.AddRange(new[] { "-Action", "Enable" }); continue; }
            if (token.Equals("disable", StringComparison.OrdinalIgnoreCase)) { psArgs.AddRange(new[] { "-Action", "Disable" }); continue; }
            if (token.Equals("status", StringComparison.OrdinalIgnoreCase)) { psArgs.AddRange(new[] { "-Action", "Status" }); continue; }
            if (token.Equals("--dest", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Count) { psArgs.AddRange(new[] { "-DestinationDirectory", args[++i] }); continue; }
            if (token.Equals("--ahk", StringComparison.OrdinalIgnoreCase) && i + 1 < args.Count) { psArgs.AddRange(new[] { "-AutoHotkeyPath", args[++i] }); continue; }
            if (token.Equals("--start", StringComparison.OrdinalIgnoreCase)) { psArgs.Add("-StartProcess"); continue; }
            psArgs.Add(token);
        }
        return psArgs;
    }

    /// <summary>
    /// 调用指定的受管 PowerShell 脚本并返回退出码。
    /// </summary>
    public static int RunScript(string moduleRoot, string relativeScriptPath, IReadOnlyList<string> scriptArgs)
    {
        var startInfo = CreatePowerShellStartInfo(moduleRoot, relativeScriptPath, scriptArgs, redirectOutput: false);
        using var process = Process.Start(startInfo)
            ?? throw new InvalidOperationException($"无法启动 powershell.exe 执行 {relativeScriptPath}");
        process.WaitForExit();
        return process.ExitCode;
    }

    /// <summary>
    /// 异步执行受管 PowerShell 脚本并实时流式转发 stdout/stderr 日志行，适用于 UI 运维面板。
    /// </summary>
    public static async Task<int> RunScriptStreamingAsync(
        string moduleRoot,
        string relativeScriptPath,
        IReadOnlyList<string> scriptArgs,
        Action<string, bool> onOutputLine,
        CancellationToken cancellationToken = default)
    {
        ArgumentNullException.ThrowIfNull(onOutputLine);
        var startInfo = CreatePowerShellStartInfo(moduleRoot, relativeScriptPath, scriptArgs, redirectOutput: true);
        using var process = new Process { StartInfo = startInfo, EnableRaisingEvents = true };

        var stdoutClosed = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var stderrClosed = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);

        process.OutputDataReceived += (_, e) =>
        {
            if (e.Data is null) stdoutClosed.TrySetResult();
            else onOutputLine(e.Data, false);
        };
        process.ErrorDataReceived += (_, e) =>
        {
            if (e.Data is null) stderrClosed.TrySetResult();
            else onOutputLine(e.Data, true);
        };

        if (!process.Start())
        {
            throw new InvalidOperationException($"无法启动 powershell.exe 执行 {relativeScriptPath}");
        }

        process.BeginOutputReadLine();
        process.BeginErrorReadLine();

        using var reg = cancellationToken.Register(() =>
        {
            try
            {
                if (!process.HasExited)
                {
                    process.Kill(entireProcessTree: true);
                }
            }
            catch
            {
                // 进程可能已自然退出
            }
        });

        await process.WaitForExitAsync(cancellationToken);
        await Task.WhenAll(stdoutClosed.Task, stderrClosed.Task);
        return process.ExitCode;
    }

    private static ProcessStartInfo CreatePowerShellStartInfo(
        string moduleRoot,
        string relativeScriptPath,
        IReadOnlyList<string> scriptArgs,
        bool redirectOutput)
    {
        var scriptPath = Path.GetFullPath(Path.Combine(moduleRoot, relativeScriptPath));
        if (!File.Exists(scriptPath))
        {
            throw new FileNotFoundException($"受管脚本不存在：{scriptPath}", scriptPath);
        }

        var startInfo = new ProcessStartInfo
        {
            FileName = "powershell.exe",
            WorkingDirectory = Path.GetFullPath(moduleRoot),
            UseShellExecute = false,
            CreateNoWindow = redirectOutput,
            RedirectStandardOutput = redirectOutput,
            RedirectStandardError = redirectOutput
        };

        if (redirectOutput)
        {
            var utf8 = new UTF8Encoding(false);
            startInfo.StandardOutputEncoding = utf8;
            startInfo.StandardErrorEncoding = utf8;
        }

        startInfo.ArgumentList.Add("-NoProfile");
        startInfo.ArgumentList.Add("-ExecutionPolicy");
        startInfo.ArgumentList.Add("Bypass");
        startInfo.ArgumentList.Add("-File");
        startInfo.ArgumentList.Add(scriptPath);
        foreach (var arg in scriptArgs)
        {
            startInfo.ArgumentList.Add(arg);
        }

        return startInfo;
    }
}
