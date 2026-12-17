[CmdletBinding()]
param([string]$AutoHotkeyPath = '')

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object Text.UTF8Encoding($false)

# 此文件可被部署和测试脚本点加载；点加载时只定义函数。
function Get-AhkConfiguredSetting {
    param([Parameter(Mandatory = $true)][string]$Name)
    # 进程显式覆写（含置空）优先；仅在未定义时回退到注册表持久配置，兼容已打开的终端。
    if (Test-Path ("Env:" + $Name)) {
        return [Environment]::GetEnvironmentVariable($Name, 'Process')
    }
    $userValue = [Environment]::GetEnvironmentVariable($Name, 'User')
    if (-not [string]::IsNullOrWhiteSpace($userValue)) {
        return $userValue
    }
    [Environment]::GetEnvironmentVariable($Name, 'Machine')
}

function Get-AhkDefaultDestination {
    $configuredDest = Get-AhkConfiguredSetting -Name 'CAPSFLOW_DEST'
    if (-not [string]::IsNullOrWhiteSpace($configuredDest)) {
        return [IO.Path]::GetFullPath($configuredDest.Trim().Trim('"'))
    }
    Join-Path $env:LOCALAPPDATA 'CapsFlow\Runtime'
}

function Resolve-AhkInterpreter {
    param([string]$Path, [string]$DestinationDirectory = '')
    if ([string]::IsNullOrWhiteSpace($Path)) {
        if (-not $DestinationDirectory) { $DestinationDirectory = Get-AhkDefaultDestination }
        $Path = Join-Path $DestinationDirectory 'AutoHotkey.exe'
        if (-not [IO.File]::Exists($Path)) {
            $Path = Get-AhkConfiguredSetting -Name 'CAPSFLOW_AHK'
            if (-not $Path) { $Path = Join-Path $env:ProgramFiles 'AutoHotkey\v2\AutoHotkey64.exe' }
        }
    }
    $resolved = [IO.Path]::GetFullPath($Path)
    if (-not [IO.File]::Exists($resolved)) { throw "AutoHotkey 解释器不存在：$resolved" }
    if ([Diagnostics.FileVersionInfo]::GetVersionInfo($resolved).FileMajorPart -ne 2) {
        throw "需要 AutoHotkey v2 解释器：$resolved"
    }
    $resolved
}

function Get-AhkManagedFiles {
    # 只部署这些文件，入口必须最后替换；不扫描或清理运行目录其他内容。
    foreach ($relativePath in @(
        'config.ahk',
        'modules\core.ahk',
        'modules\shortcut-catalog.ahk',
        'modules\ui.ahk',
        'modules\applications.ahk',
        'modules\common-hotkeys.ahk',
        'modules\visual-studio.ahk',
        'modules\codex.ahk',
        'modules\snippets.ahk',
        'modules\session.ahk',
        'assets\capsflow.ico',
        'assets\capsflow-ahk.ico',
        'assets\startup.wav',
        'capsflow.ahk'
    )) {
        $source = if ($relativePath.StartsWith('assets\')) { $relativePath } else { 'src\' + $relativePath }
        [pscustomobject]@{ Source = $source; Target = $relativePath }
    }
}

function Assert-AhkPackage {
    param([Parameter(Mandatory = $true)][string]$ModuleRoot)
    foreach ($file in @(Get-AhkManagedFiles)) {
        $filePath = Join-Path $ModuleRoot $file.Source
        if (-not [IO.File]::Exists($filePath)) { throw "部署源文件缺失：$filePath" }
    }
}

function Get-AhkContainedPath {
    param([string]$Root, [string]$RelativePath)
    $rootPath = [IO.Path]::GetFullPath($Root).TrimEnd('\')
    $fullPath = [IO.Path]::GetFullPath((Join-Path $rootPath $RelativePath))
    if (-not $fullPath.StartsWith($rootPath + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw "目标超出受管目录：$fullPath"
    }
    $fullPath
}

function Assert-AhkWritablePath {
    param([string]$Root, [string]$Path)
    $rootPath = [IO.Path]::GetFullPath($Root).TrimEnd('\')
    $cursor = [IO.Path]::GetFullPath($Path)
    if ($cursor -ne $rootPath -and -not $cursor.StartsWith($rootPath + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw "目标超出受管目录：$cursor"
    }
    # 运行目录自身可能是普通目录，但上层联接仍会把写入重定向到其他位置。
    # 检查直到磁盘根目录，不在运行目录处提前结束。
    while ($cursor) {
        if (Test-Path -LiteralPath $cursor) {
            $item = Get-Item -LiteralPath $cursor -Force
            # OneDrive 云文件的 ReparsePoint 属性不等于符号链接，按 LinkType 判断。
            if ($item.LinkType -in @('SymbolicLink', 'Junction')) {
                throw "受管目标不能通过符号链接或联接写入：$cursor"
            }
            if ($cursor -ne $Path -and -not $item.PSIsContainer) {
                throw "目标的父路径不是目录：$cursor"
            }
        }
        $parent = Split-Path -Parent $cursor
        if ($parent -eq $cursor) { break }
        $cursor = $parent
    }
}

function Get-AhkBridgeTargets {
    @('bridge\AhkBridge.exe','bridge\AhkBridge.dll','bridge\AhkBridge.deps.json',
        'bridge\AhkBridge.runtimeconfig.json','bridge\AhkBridge.pdb')
}

function Get-AhkFileHash {
    param([Parameter(Mandatory = $true)][string]$LiteralPath)
    # 直接使用 .NET，避免 npm 从 PowerShell 7 继承 PSModulePath 后，
    # Windows PowerShell 5.1 无法自动发现 Get-FileHash 的情况。
    $algorithm = [Security.Cryptography.SHA256]::Create()
    $stream = [IO.File]::OpenRead($LiteralPath)
    try {
        $hash = [BitConverter]::ToString($algorithm.ComputeHash($stream)).Replace('-', '')
        [pscustomobject]@{ Hash = $hash; Path = $LiteralPath; Algorithm = 'SHA256' }
    } finally {
        $stream.Dispose()
        $algorithm.Dispose()
    }
}

function Invoke-AhkProcess {
    param(
        [Parameter(Mandatory = $true)][string]$Interpreter,
        [Parameter(Mandatory = $true)][string]$Arguments,
        [string]$InputText,
        [string]$WorkingDirectory = $env:TEMP,
        [int]$TimeoutMilliseconds = 10000
    )
    $utf8 = New-Object Text.UTF8Encoding($false)
    $startInfo = New-Object Diagnostics.ProcessStartInfo
    $startInfo.FileName = $Interpreter
    $startInfo.Arguments = $Arguments
    $startInfo.WorkingDirectory = $WorkingDirectory
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.StandardOutputEncoding = $utf8
    $startInfo.StandardErrorEncoding = $utf8
    if ($PSBoundParameters.ContainsKey('InputText')) {
        $startInfo.RedirectStandardInput = $true
    }
    $process = [Diagnostics.Process]::Start($startInfo)
    try {
        $stdoutTask = $process.StandardOutput.ReadToEndAsync()
        $stderrTask = $process.StandardError.ReadToEndAsync()
        if ($startInfo.RedirectStandardInput) {
            # .NET Framework 的 ProcessStartInfo 没有 StandardInputEncoding；
            # 直接写 UTF-8 字节，兼容 Windows PowerShell 5.1。
            $cleanInput = $InputText.TrimStart([char]0xFEFF); $inputBytes = $utf8.GetBytes($cleanInput)
            $process.StandardInput.BaseStream.Write($inputBytes, 0, $inputBytes.Length)
            $process.StandardInput.Close()
        }
        if (-not $process.WaitForExit($TimeoutMilliseconds)) {
            $process.Kill()
            $process.WaitForExit()
            $diagnostic = ''
            if ($stdoutTask.Wait(1000)) { $diagnostic += $stdoutTask.GetAwaiter().GetResult() }
            if ($stderrTask.Wait(1000)) { $diagnostic += $stderrTask.GetAwaiter().GetResult() }
            throw "AutoHotkey 检查超时（$TimeoutMilliseconds ms）。 $diagnostic"
        }
        if (-not $stdoutTask.Wait(2000) -or -not $stderrTask.Wait(2000)) {
            throw '检查进程退出后输出管道仍被子进程占用。'
        }
        [pscustomobject]@{
            ExitCode = $process.ExitCode
            Output = $stdoutTask.GetAwaiter().GetResult()
            ErrorText = $stderrTask.GetAwaiter().GetResult()
        }
    } finally {
        $process.StandardOutput.Dispose()
        $process.StandardError.Dispose()
        $process.Dispose()
    }
}

function Invoke-AhkValidation {
    param(
        [Parameter(Mandatory = $true)][string]$Interpreter,
        [Parameter(Mandatory = $true)][string]$ScriptPath,
        [string]$WorkingDirectory = $env:TEMP
    )
    $result = Invoke-AhkProcess -Interpreter $Interpreter -Arguments ('/ErrorStdOut=UTF-8 /Validate "' + $ScriptPath + '"') -WorkingDirectory $WorkingDirectory
    if ($result.ExitCode -ne 0) {
        throw "AutoHotkey 语法检查失败：$ScriptPath`n$($result.ErrorText)$($result.Output)"
    }
}

function Get-AhkScriptProcessIds {
    param(
        [Parameter(Mandatory = $true)][string]$Interpreter,
        [Parameter(Mandatory = $true)][string]$ScriptPath
    )
    # AHK 隐藏主窗口包含完整脚本路径，兼容旧快捷方式使用相对参数的实例。
    # 不根据进程名称或文件名猜测目标，也不操作其他 AHK 脚本。
    $escape = [string][char]96
    $escapedPath = $ScriptPath.Replace($escape, $escape + $escape)
    $probe = @'
#Requires AutoHotkey v2.0
#SingleInstance Off
DetectHiddenWindows true
targetPrefix := "__TARGET__ - AutoHotkey v"
for hwnd in WinGetList("ahk_class AutoHotkey") {
    try {
        if SubStr(WinGetTitle(hwnd), 1, StrLen(targetPrefix)) = targetPrefix
            FileAppend(WinGetPID(hwnd) . Chr(10), "*", "UTF-8")
    }
}
ExitApp()
'@
    $probe = $probe.Replace('__TARGET__', $escapedPath)
    $tempFile = Join-Path $env:TEMP ('capsflow-probe-' + [guid]::NewGuid().ToString('N') + '.ahk')
    try {
        [IO.File]::WriteAllText($tempFile, $probe, (New-Object Text.UTF8Encoding($false)))
        $result = Invoke-AhkProcess -Interpreter $Interpreter -Arguments ('/ErrorStdOut=UTF-8 "' + $tempFile + '"') -TimeoutMilliseconds 5000
        if ($result.ExitCode -ne 0) { throw "无法检查 AHK 运行实例：$($result.ErrorText)" }
        @($result.Output -split '\r?\n' | Where-Object { $_ -match '^\d+$' } | ForEach-Object { [int]$_ } | Sort-Object -Unique)
    } finally {
        if ([IO.File]::Exists($tempFile)) { [void][IO.File]::Delete($tempFile) }
    }
}

function New-AhkDetachedProcess {
    param([string]$Interpreter, [string]$EntryPath, [string]$StdoutPath, [string]$StderrPath)
    # .NET Framework 启动的子进程可能继承 npm/测试进程的输出管道，
    # 导致部署命令随常驻 AHK 一直不退出。只传入本实例的三个标准句柄。
    if (-not ('CapsFlow.AhkProcessLauncher' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
namespace CapsFlow {
    public static class AhkProcessLauncher {
        [StructLayout(LayoutKind.Sequential)]
        struct SecurityAttributes {
            public int Length;
            public IntPtr Descriptor;
            public int InheritHandle;
        }
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct StartupInfo {
            public int Size;
            public string Reserved, Desktop, Title;
            public int X, Y, XSize, YSize, XCount, YCount, FillAttribute, Flags;
            public short ShowWindow, ReservedSize;
            public IntPtr ReservedPointer, Stdin, Stdout, Stderr;
        }
        [StructLayout(LayoutKind.Sequential)]
        struct StartupInfoEx {
            public StartupInfo Info;
            public IntPtr Attributes;
        }
        [StructLayout(LayoutKind.Sequential)]
        struct ProcessInfo {
            public IntPtr Process, Thread;
            public int ProcessId, ThreadId;
        }
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern IntPtr CreateFile(string path, uint access, uint share, ref SecurityAttributes security, uint creation, uint flags, IntPtr template);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool InitializeProcThreadAttributeList(IntPtr list, int count, int flags, ref IntPtr size);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool UpdateProcThreadAttribute(IntPtr list, uint flags, IntPtr attribute, IntPtr value, IntPtr size, IntPtr previous, IntPtr returned);
        [DllImport("kernel32.dll")]
        static extern void DeleteProcThreadAttributeList(IntPtr list);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        static extern bool CreateProcess(string app, StringBuilder command, IntPtr processSecurity, IntPtr threadSecurity, bool inherit, uint flags, IntPtr environment, string directory, ref StartupInfoEx startup, out ProcessInfo info);
        [DllImport("kernel32.dll")]
        static extern bool CloseHandle(IntPtr handle);
        static IntPtr OpenLog(string path, uint access, uint creation) {
            var security = new SecurityAttributes { Length = Marshal.SizeOf(typeof(SecurityAttributes)), InheritHandle = 1 };
            // 允许读取、写入及删除日志，避免已退出子进程的延迟句柄阻塞清理。
            var handle = CreateFile(path, access, 7, ref security, creation, 0x80, IntPtr.Zero);
            if (handle == new IntPtr(-1)) throw new Win32Exception(Marshal.GetLastWin32Error());
            return handle;
        }
        public static Process Start(string app, string entry, string stdout, string stderr) {
            IntPtr input = IntPtr.Zero, output = IntPtr.Zero, error = IntPtr.Zero;
            IntPtr list = IntPtr.Zero, values = IntPtr.Zero;
            bool initialized = false;
            ProcessInfo info = new ProcessInfo();
            try {
                input = OpenLog("NUL", 0x80000000, 3);
                output = OpenLog(stdout, 0x40000000, 2);
                error = OpenLog(stderr, 0x40000000, 2);
                IntPtr size = IntPtr.Zero;
                InitializeProcThreadAttributeList(IntPtr.Zero, 1, 0, ref size);
                list = Marshal.AllocHGlobal(size);
                if (!InitializeProcThreadAttributeList(list, 1, 0, ref size)) throw new Win32Exception(Marshal.GetLastWin32Error());
                initialized = true;
                values = Marshal.AllocHGlobal(IntPtr.Size * 3);
                Marshal.WriteIntPtr(values, 0, input);
                Marshal.WriteIntPtr(values, IntPtr.Size, output);
                Marshal.WriteIntPtr(values, IntPtr.Size * 2, error);
                if (!UpdateProcThreadAttribute(list, 0, new IntPtr(0x20002), values, new IntPtr(IntPtr.Size * 3), IntPtr.Zero, IntPtr.Zero))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                var startup = new StartupInfoEx();
                startup.Info.Size = Marshal.SizeOf(typeof(StartupInfoEx));
                startup.Info.Flags = 0x101;
                startup.Info.Stdin = input;
                startup.Info.Stdout = output;
                startup.Info.Stderr = error;
                startup.Attributes = list;
                var command = new StringBuilder("\"" + app + "\" /restart /ErrorStdOut=UTF-8 \"" + entry + "\"");
                if (!CreateProcess(app, command, IntPtr.Zero, IntPtr.Zero, true, 0x08080000, IntPtr.Zero, System.IO.Path.GetDirectoryName(entry), ref startup, out info))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                var process = Process.GetProcessById(info.ProcessId);
                // 在释放原生句柄前保留监测句柄，允许读取快速退出实例的状态。
                IntPtr monitor = process.Handle;
                return process;
            } finally {
                if (info.Thread != IntPtr.Zero) CloseHandle(info.Thread);
                if (info.Process != IntPtr.Zero) CloseHandle(info.Process);
                if (initialized) DeleteProcThreadAttributeList(list);
                if (list != IntPtr.Zero) Marshal.FreeHGlobal(list);
                if (values != IntPtr.Zero) Marshal.FreeHGlobal(values);
                foreach (var handle in new[] { input, output, error })
                    if (handle != IntPtr.Zero) CloseHandle(handle);
            }
        }
    }
}
'@
    }
    [CapsFlow.AhkProcessLauncher]::Start($Interpreter, $EntryPath, $StdoutPath, $StderrPath)
}

if ($MyInvocation.InvocationName -ne '.') {
    try {
        $moduleRoot = Split-Path -Parent $PSScriptRoot
        Assert-AhkPackage -ModuleRoot $moduleRoot
        $interpreter = Resolve-AhkInterpreter -Path $AutoHotkeyPath
        Invoke-AhkValidation -Interpreter $interpreter -ScriptPath (Join-Path $moduleRoot 'src\capsflow.ahk')
        Write-Host '通过：模块文件、资源和 AutoHotkey v2 语法检查；未启动正式热键。'
        exit 0
    } catch {
        Write-Error $_ -ErrorAction Continue
        exit 1
    }
}
