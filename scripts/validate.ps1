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
    $manifestInfo = Get-AhkEmbeddedManifestInfo -LiteralPath $resolved
    if ($manifestInfo.HasUiAccess) {
        $dir = Split-Path -Parent $resolved
        foreach ($candidateName in @('AutoHotkey.exe', 'AutoHotkey64.exe')) {
            $sibling = Join-Path $dir $candidateName
            if ($sibling -ine $resolved -and [IO.File]::Exists($sibling) -and
                [Diagnostics.FileVersionInfo]::GetVersionInfo($sibling).FileMajorPart -eq 2 -and
                -not (Get-AhkEmbeddedManifestInfo -LiteralPath $sibling).HasUiAccess) {
                return [IO.Path]::GetFullPath($sibling)
            }
        }
        throw "基础校验解释器不能启用 uiAccess=true（CreateProcess 会触发 Win32 错误 740），请传入普通 AutoHotkey.exe / AutoHotkey64.exe：$resolved"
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

function Initialize-AhkNativeHelpers {
    if ('CapsFlow.AhkPeManifestHelper' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

namespace CapsFlow {
    public sealed class AhkManifestSnapshot {
        public ushort[] Languages { get; set; }
        public string Xml { get; set; }
        public bool HasUiAccess { get; set; }
    }

    public sealed class AhkTokenSnapshot {
        public bool QuerySucceeded { get; set; }
        public bool IsUiAccess { get; set; }
        public bool IsElevated { get; set; }
    }

    public static class AhkPeManifestHelper {
        const ushort CERT_SECTION_TYPE_ANY = 0xFF;
        const uint TOKEN_QUERY = 0x0008;
        const uint PROCESS_QUERY_LIMITED_INFORMATION = 0x1000;
        const int TokenElevation = 20;
        const int TokenUIAccess = 26;

        delegate bool EnumResLangProc(IntPtr hModule, IntPtr lpszType, IntPtr lpszName, ushort wIDLanguage, IntPtr lParam);

        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        static extern IntPtr LoadLibraryEx(string lpFileName, IntPtr hReservedNull, uint dwFlags);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool EnumResourceLanguages(IntPtr hModule, IntPtr lpType, IntPtr lpName, EnumResLangProc lpEnumFunc, IntPtr lParam);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern IntPtr FindResourceEx(IntPtr hModule, IntPtr lpType, IntPtr lpName, ushort wLanguage);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern IntPtr LoadResource(IntPtr hModule, IntPtr hResInfo);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern IntPtr LockResource(IntPtr hResData);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern uint SizeofResource(IntPtr hModule, IntPtr hResInfo);
        [DllImport("kernel32.dll")]
        static extern bool FreeLibrary(IntPtr hModule);

        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        static extern IntPtr BeginUpdateResource(string pFileName, bool bDeleteExistingResources);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool UpdateResource(IntPtr hUpdate, IntPtr lpType, IntPtr lpName, ushort wLanguage, byte[] lpData, uint cb);
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool EndUpdateResource(IntPtr hUpdate, bool fDiscard);

        [DllImport("imagehlp.dll", SetLastError = true)]
        static extern bool ImageEnumerateCertificates(IntPtr FileHandle, ushort TypeFilter, out uint CertificateCount, IntPtr Indices, uint IndexCount);
        [DllImport("imagehlp.dll", SetLastError = true)]
        static extern bool ImageRemoveCertificate(IntPtr FileHandle, uint Index);

        [DllImport("kernel32.dll", SetLastError = true)]
        static extern IntPtr OpenProcess(uint dwDesiredAccess, bool bInheritHandle, int dwProcessId);
        [DllImport("advapi32.dll", SetLastError = true)]
        static extern bool OpenProcessToken(IntPtr ProcessHandle, uint DesiredAccess, out IntPtr TokenHandle);
        [DllImport("advapi32.dll", SetLastError = true)]
        static extern bool GetTokenInformation(IntPtr TokenHandle, int TokenInformationClass, out uint TokenInformation, uint TokenInformationLength, out uint ReturnLength);
        [DllImport("kernel32.dll")]
        static extern bool CloseHandle(IntPtr hObject);

        public static void StripCertificates(string path) {
            using (var fs = new FileStream(path, FileMode.Open, FileAccess.ReadWrite, FileShare.None)) {
                uint count;
                if (!ImageEnumerateCertificates(fs.SafeFileHandle.DangerousGetHandle(), CERT_SECTION_TYPE_ANY, out count, IntPtr.Zero, 0))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                for (int i = (int)count - 1; i >= 0; i--) {
                    if (!ImageRemoveCertificate(fs.SafeFileHandle.DangerousGetHandle(), (uint)i))
                        throw new Win32Exception(Marshal.GetLastWin32Error());
                }
            }
        }

        public static AhkManifestSnapshot ReadManifest(string path) {
            IntPtr hMod = LoadLibraryEx(path, IntPtr.Zero, 0x00000002);
            if (hMod == IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
            try {
                var langs = new List<ushort>();
                EnumResourceLanguages(hMod, new IntPtr(24), new IntPtr(1), (m, t, n, lang, p) => {
                    langs.Add(lang);
                    return true;
                }, IntPtr.Zero);
                if (langs.Count == 0) {
                    return new AhkManifestSnapshot { Languages = new ushort[0], Xml = string.Empty, HasUiAccess = false };
                }
                IntPtr hRes = FindResourceEx(hMod, new IntPtr(24), new IntPtr(1), langs[0]);
                uint size = SizeofResource(hMod, hRes);
                IntPtr pData = LockResource(LoadResource(hMod, hRes));
                byte[] bytes = new byte[size];
                Marshal.Copy(pData, bytes, 0, (int)size);
                string xml = Encoding.UTF8.GetString(bytes);
                bool hasUia = xml.IndexOf("uiAccess=\"true\"", StringComparison.OrdinalIgnoreCase) >= 0 ||
                              xml.IndexOf("uiAccess='true'", StringComparison.OrdinalIgnoreCase) >= 0;
                return new AhkManifestSnapshot { Languages = langs.ToArray(), Xml = xml, HasUiAccess = hasUia };
            } finally {
                FreeLibrary(hMod);
            }
        }

        public static void EnableUiAccessManifest(string path) {
            StripCertificates(path);
            var info = ReadManifest(path);
            if (info.Languages.Length == 0 || string.IsNullOrEmpty(info.Xml))
                throw new InvalidOperationException("未在解释器中找到 RT_MANIFEST 资源：" + path);
            string updated = info.Xml
                .Replace("uiAccess=\"false\"", "uiAccess=\"true\"")
                .Replace("uiAccess='false'", "uiAccess='true'")
                .Replace("uiAccess=\"FALSE\"", "uiAccess=\"true\"");
            if (updated.IndexOf("uiAccess=\"true\"", StringComparison.OrdinalIgnoreCase) < 0 &&
                updated.IndexOf("uiAccess='true'", StringComparison.OrdinalIgnoreCase) < 0) {
                throw new InvalidOperationException("嵌入式清单中未找到 requestedExecutionLevel uiAccess 属性：" + path);
            }
            byte[] payload = Encoding.UTF8.GetBytes(updated);
            IntPtr hUpdate = BeginUpdateResource(path, false);
            if (hUpdate == IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
            bool committed = false;
            try {
                ushort primaryLang = info.Languages[0];
                for (int i = 1; i < info.Languages.Length; i++) {
                    if (!UpdateResource(hUpdate, new IntPtr(24), new IntPtr(1), info.Languages[i], null, 0))
                        throw new Win32Exception(Marshal.GetLastWin32Error());
                }
                if (!UpdateResource(hUpdate, new IntPtr(24), new IntPtr(1), primaryLang, payload, (uint)payload.Length))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                if (!EndUpdateResource(hUpdate, false))
                    throw new Win32Exception(Marshal.GetLastWin32Error());
                committed = true;
            } finally {
                if (!committed) EndUpdateResource(hUpdate, true);
            }
        }

        public static AhkTokenSnapshot QueryProcessToken(int pid) {
            var snap = new AhkTokenSnapshot();
            IntPtr hProc = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid);
            if (hProc == IntPtr.Zero) return snap;
            try {
                IntPtr hToken;
                if (!OpenProcessToken(hProc, TOKEN_QUERY, out hToken) || hToken == IntPtr.Zero) return snap;
                try {
                    uint uia = 0, elev = 0, ret = 0;
                    bool ok1 = GetTokenInformation(hToken, TokenUIAccess, out uia, 4, out ret);
                    bool ok2 = GetTokenInformation(hToken, TokenElevation, out elev, 4, out ret);
                    snap.QuerySucceeded = ok1 && ok2;
                    snap.IsUiAccess = ok1 && uia != 0;
                    snap.IsElevated = ok2 && elev != 0;
                    return snap;
                } finally {
                    CloseHandle(hToken);
                }
            } finally {
                CloseHandle(hProc);
            }
        }
    }
}
'@
}

function Get-AhkDefaultUiaPath {
    Join-Path $env:ProgramFiles 'CapsFlow\AutoHotkey_UIA.exe'
}

function Initialize-AhkSecurityModules {
    # 兼容从 PowerShell 7 / npm 子进程启动 Windows PowerShell 5.1 时继承的 PSModulePath 缺失 $PSHOME\Modules 的情况。
    $psHomeModules = Join-Path $PSHOME 'Modules'
    if ([IO.Directory]::Exists($psHomeModules)) {
        $segments = @($env:PSModulePath -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        if ($segments -inotcontains $psHomeModules) {
            $env:PSModulePath = $psHomeModules + ';' + $env:PSModulePath
        }
    }
    if (-not (Get-Command Get-AuthenticodeSignature -ErrorAction SilentlyContinue) -or -not (Test-Path 'Cert:\')) {
        Import-Module (Join-Path $psHomeModules 'Microsoft.PowerShell.Security\Microsoft.PowerShell.Security.psd1') -ErrorAction Stop
    }
    if (-not (Get-Command New-SelfSignedCertificate -ErrorAction SilentlyContinue)) {
        $pkiManifest = Join-Path $psHomeModules 'PKI\PKI.psd1'
        if ([IO.File]::Exists($pkiManifest)) {
            Import-Module $pkiManifest -ErrorAction Stop
        } else {
            Import-Module PKI -ErrorAction Stop
        }
    }
}

function Get-AhkEmbeddedManifestInfo {
    param([Parameter(Mandatory = $true)][string]$LiteralPath)
    Initialize-AhkNativeHelpers
    [CapsFlow.AhkPeManifestHelper]::ReadManifest($LiteralPath)
}

function Get-AhkProcessTokenState {
    param([Parameter(Mandatory = $true)][int]$ProcessId)
    Initialize-AhkNativeHelpers
    [CapsFlow.AhkPeManifestHelper]::QueryProcessToken($ProcessId)
}

function Test-AhkUiAccessRequested {
    param([string]$DestinationDirectory = '')
    if (-not $DestinationDirectory) { $DestinationDirectory = Get-AhkDefaultDestination }
    $iniPath = Join-Path $DestinationDirectory 'local.ini'
    if (-not [IO.File]::Exists($iniPath)) { return $false }
    $reader = New-Object IO.StreamReader($iniPath, [Text.Encoding]::UTF8, $true)
    try {
        $content = $reader.ReadToEnd()
    } finally {
        $reader.Dispose()
    }
    $inUi = $false
    foreach ($rawLine in ($content -split '\r?\n')) {
        $line = $rawLine.Trim()
        if (-not $line -or $line.StartsWith(';') -or $line.StartsWith('#')) { continue }
        if ($line -match '^\[(.+)\]$') {
            $inUi = $Matches[1].Trim() -ieq 'UI'
            continue
        }
        if ($inUi -and $line -match '^([^=]+)=(.*)$') {
            if ($Matches[1].Trim() -ieq 'EnableUIAccess') {
                $val = ($Matches[2] -split '\s+;', 2)[0].Trim()
                $parsed = 0
                if ([int]::TryParse($val, [ref]$parsed)) {
                    return ($parsed -gt 0 -and $parsed -le 60000)
                }
                return $false
            }
        }
    }
    return $false
}

function Set-AhkLocalIniValue {
    param(
        [Parameter(Mandatory = $true)][string]$IniPath,
        [Parameter(Mandatory = $true)][string]$Section,
        [Parameter(Mandatory = $true)][string]$Key,
        [Parameter(Mandatory = $true)][string]$Value
    )
    $encoding = [Text.Encoding]::ASCII
    $lines = New-Object 'Collections.Generic.List[string]'
    if ([IO.File]::Exists($IniPath)) {
        $rawBytes = [IO.File]::ReadAllBytes($IniPath)
        if ($rawBytes.Length -ge 2 -and $rawBytes[0] -eq 0xFF -and $rawBytes[1] -eq 0xFE) {
            $encoding = [Text.Encoding]::Unicode
        } elseif ($rawBytes.Length -ge 3 -and $rawBytes[0] -eq 0xEF -and $rawBytes[1] -eq 0xBB -and $rawBytes[2] -eq 0xBF) {
            $encoding = New-Object Text.UTF8Encoding($true)
        } else {
            $hasNonAscii = $false
            foreach ($b in $rawBytes) { if ($b -gt 127) { $hasNonAscii = $true; break } }
            $encoding = if ($hasNonAscii) { [Text.Encoding]::Unicode } else { [Text.Encoding]::ASCII }
        }
        $reader = New-Object IO.StreamReader($IniPath, [Text.Encoding]::UTF8, $true)
        try {
            foreach ($item in ($reader.ReadToEnd() -split '\r?\n')) {
                $lines.Add($item)
            }
        } finally {
            $reader.Dispose()
        }
        while ($lines.Count -gt 0 -and $lines[$lines.Count - 1] -eq '') {
            $lines.RemoveAt($lines.Count - 1)
        }
    } elseif (($Section + $Key + $Value) -match '[^\x00-\x7F]') {
        $encoding = [Text.Encoding]::Unicode
    }

    $inTargetSection = $false
    $sectionFound = $false
    $keyUpdated = $false
    $insertIndex = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $trimmed = $lines[$i].Trim()
        if ($trimmed -match '^\[(.+)\]$') {
            if ($inTargetSection -and -not $keyUpdated) {
                $insertIndex = $i
            }
            $inTargetSection = ($Matches[1].Trim() -ieq $Section)
            if ($inTargetSection) { $sectionFound = $true }
            continue
        }
        if ($inTargetSection -and -not $trimmed.StartsWith(';') -and -not $trimmed.StartsWith('#') -and $trimmed -match '^([^=]+)=(.*)$') {
            if ($Matches[1].Trim() -ieq $Key) {
                $lines[$i] = "$Key=$Value"
                $keyUpdated = $true
                break
            }
        }
    }

    if (-not $keyUpdated) {
        if ($sectionFound) {
            if ($insertIndex -ge 0) {
                $lines.Insert($insertIndex, "$Key=$Value")
            } else {
                $lines.Add("$Key=$Value")
            }
        } else {
            if ($lines.Count -gt 0) { $lines.Add('') }
            $lines.Add("[$Section]")
            $lines.Add("$Key=$Value")
        }
    }

    $lines.Add('')
    $dir = Split-Path -Parent $IniPath
    if ($dir -and -not [IO.Directory]::Exists($dir)) {
        [void][IO.Directory]::CreateDirectory($dir)
    }
    [IO.File]::WriteAllText($IniPath, ($lines -join "`r`n"), $encoding)
}

function Test-AhkUiaBinaryReady {
    param([string]$UiaPath = '')
    if (-not $UiaPath) { $UiaPath = Get-AhkDefaultUiaPath }
    $fullPath = [IO.Path]::GetFullPath($UiaPath)
    if (-not [IO.File]::Exists($fullPath)) {
        return [pscustomobject]@{
            Ready = $false; Path = $fullPath; FileVersion = ''; SignatureStatus = 'Missing'; HasUiAccessManifest = $false
            Reason = "文件不存在：$fullPath"
        }
    }
    $verInfo = [Diagnostics.FileVersionInfo]::GetVersionInfo($fullPath)
    if ($verInfo.FileMajorPart -ne 2) {
        return [pscustomobject]@{
            Ready = $false; Path = $fullPath; FileVersion = $verInfo.FileVersion; SignatureStatus = 'InvalidVersion'; HasUiAccessManifest = $false
            Reason = "不是 AutoHotkey v2 解释器：$fullPath"
        }
    }
    Initialize-AhkSecurityModules
    $manifest = Get-AhkEmbeddedManifestInfo -LiteralPath $fullPath
    $sig = Get-AuthenticodeSignature -LiteralPath $fullPath
    $sigStatus = [string]$sig.Status
    if (-not $manifest.HasUiAccess) {
        return [pscustomobject]@{
            Ready = $false; Path = $fullPath; FileVersion = $verInfo.FileVersion; SignatureStatus = $sigStatus; HasUiAccessManifest = $false
            Reason = "嵌入式清单未启用 uiAccess=true"
        }
    }
    if ($sig.Status -ne [Management.Automation.SignatureStatus]::Valid) {
        return [pscustomobject]@{
            Ready = $false; Path = $fullPath; FileVersion = $verInfo.FileVersion; SignatureStatus = $sigStatus; HasUiAccessManifest = $true
            Reason = "数字签名未受本机信任 ($sigStatus)"
        }
    }
    [pscustomobject]@{
        Ready = $true; Path = $fullPath; FileVersion = $verInfo.FileVersion; SignatureStatus = $sigStatus; HasUiAccessManifest = $true
        Reason = 'OK'
    }
}

function Resolve-AhkRuntimeInterpreter {
    param(
        [Parameter(Mandatory = $true)][string]$DestinationDirectory,
        [Parameter(Mandatory = $true)][string]$FallbackInterpreter,
        [string]$UiaPath = '',
        [switch]$Quiet
    )
    if (-not (Test-AhkUiAccessRequested -DestinationDirectory $DestinationDirectory)) {
        return [pscustomobject]@{ Path = $FallbackInterpreter; UseUiAccess = $false; UiaStatus = $null }
    }
    $uiaStatus = Test-AhkUiaBinaryReady -UiaPath $UiaPath
    if (-not $uiaStatus.Ready) {
        if (-not $Quiet) {
            Write-Warning ("local.ini 已配置 EnableUIAccess=1，但受信任的 UIAccess 解释器未就绪（{0}），本次回退为普通模式。可在管理员 PowerShell 运行 npm run autohotkey:uiaccess:enable 完成签名部署。" -f $uiaStatus.Reason)
        }
        return [pscustomobject]@{ Path = $FallbackInterpreter; UseUiAccess = $false; UiaStatus = $uiaStatus }
    }
    $fallbackVer = [Diagnostics.FileVersionInfo]::GetVersionInfo($FallbackInterpreter).FileVersion
    if (-not $Quiet -and $fallbackVer -and $uiaStatus.FileVersion -and $fallbackVer -ne $uiaStatus.FileVersion) {
        Write-Warning ("UIAccess 解释器版本 ({0}) 与运行目录解释器 ({1}) 不一致，建议在管理员 PowerShell 重新运行 npm run autohotkey:uiaccess:enable 同步版本。" -f $uiaStatus.FileVersion, $fallbackVer)
    }
    [pscustomobject]@{ Path = $uiaStatus.Path; UseUiAccess = $true; UiaStatus = $uiaStatus }
}

function Start-AhkViaDesktopShell {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $true)][string]$Arguments,
        [Parameter(Mandatory = $true)][string]$WorkingDirectory
    )
    # 优先委托桌面常驻 explorer.exe (中完整性且在终端 Job Object 之外) 执行 ShellExecute：
    # 1. 从管理员 PowerShell 调用时不会错误继承高完整性管理员令牌，确保子应用拖拽正常；
    # 2. 对受信任目录中已签名的 uiAccess=true 解释器，由系统 AppInfo 服务授予 TokenUIAccess=1；
    # 3. 脱离自动化终端的 Job Object，终端关闭后常驻脚本不会被连带终止。
    $launchedViaDesktop = $false
    $shell = $null
    try {
        if (Get-Process -Name 'explorer' -ErrorAction SilentlyContinue) {
            $shell = New-Object -ComObject Shell.Application
            $hwnd = 0
            $desktopView = $shell.Windows().FindWindowSW(0, 0, 8, [ref]$hwnd, 1)
            if ($null -ne $desktopView -and $null -ne $desktopView.Document -and $null -ne $desktopView.Document.Application) {
                $desktopView.Document.Application.ShellExecute($FilePath, $Arguments, $WorkingDirectory, 'open', 1)
                $launchedViaDesktop = $true
            }
        }
    } catch {
        $launchedViaDesktop = $false
    } finally {
        if ($null -ne $shell) {
            [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)
        }
    }

    if (-not $launchedViaDesktop) {
        $psi = New-Object Diagnostics.ProcessStartInfo
        $psi.FileName = $FilePath
        $psi.Arguments = $Arguments
        $psi.WorkingDirectory = $WorkingDirectory
        $psi.UseShellExecute = $true
        $proc = [Diagnostics.Process]::Start($psi)
        if ($null -ne $proc) { $proc.Dispose() }
    }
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
