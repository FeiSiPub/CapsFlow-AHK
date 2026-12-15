using System.Runtime.InteropServices;
using System.Text;

namespace AhkBridge;

/// <summary>
/// AHK 动作分发接口，便于在单测中注入替身。
/// </summary>
public interface IAhkDispatcher
{
    AhkDispatchStatus Probe();
    bool TryDispatch(string action, out string error);
}

public sealed record AhkDispatchStatus(bool AhkRunning, int? ProcessId, string? WindowTitle);

/// <summary>
/// 通过 Win32 WM_COPYDATA 将验证后的动作名称投递给本机 AutoHotkey v2 常驻隐藏主窗体。
/// </summary>
public sealed class AhkWindowMessenger : IAhkDispatcher
{
    public const uint CopyDataMessage = 0x004A;
    public static readonly IntPtr MagicDwData = new(0x53474252); // "SGBR"

    private readonly string _expectedScriptSuffix;

    public AhkWindowMessenger(string? runtimeDirectory = null, string scriptFileName = "capsflow.ahk")
    {
        var baseDir = string.IsNullOrWhiteSpace(runtimeDirectory)
            ? Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, ".."))
            : Path.GetFullPath(runtimeDirectory);

        var candidateEntry = Path.Combine(baseDir, scriptFileName);
        _expectedScriptSuffix = File.Exists(candidateEntry)
            ? candidateEntry + " - AutoHotkey v"
            : "\\" + scriptFileName + " - AutoHotkey v";
    }

    public AhkDispatchStatus Probe()
    {
        var match = FindTargetWindow();
        if (match is null)
        {
            return new AhkDispatchStatus(false, null, null);
        }

        return new AhkDispatchStatus(true, match.Value.Pid, match.Value.Title);
    }

    public bool TryDispatch(string action, out string error)
    {
        var match = FindTargetWindow();
        if (match is null)
        {
            error = $"未找到运行中的 AHK 实例（匹配：{_expectedScriptSuffix}）。";
            return false;
        }

        var payload = Encoding.UTF8.GetBytes(action + "\0");
        var buffer = Marshal.AllocHGlobal(payload.Length);
        try
        {
            Marshal.Copy(payload, 0, buffer, payload.Length);
            var cds = new CopyDataStruct
            {
                dwData = MagicDwData,
                cbData = payload.Length,
                lpData = buffer
            };

            var sent = SendMessageTimeout(
                match.Value.Hwnd,
                CopyDataMessage,
                IntPtr.Zero,
                ref cds,
                0x0002, // SMTO_ABORTIFHUNG
                1000,
                out var result);

            if (sent == IntPtr.Zero)
            {
                var err = Marshal.GetLastWin32Error();
                error = $"WM_COPYDATA 发送超时或失败 (Win32={err})。";
                return false;
            }

            if (result == IntPtr.Zero)
            {
                error = $"AHK 实例拒绝或未识别动作：{action}";
                return false;
            }

            error = string.Empty;
            return true;
        }
        finally
        {
            Marshal.FreeHGlobal(buffer);
        }
    }

    private (IntPtr Hwnd, int Pid, string Title)? FindTargetWindow()
    {
        (IntPtr Hwnd, int Pid, string Title)? found = null;
        var exactPrefixMatch = !_expectedScriptSuffix.StartsWith('\\');

        EnumWindows((hwnd, lParam) =>
        {
            var className = GetWindowClassName(hwnd);
            if (!string.Equals(className, "AutoHotkey", StringComparison.Ordinal))
            {
                return true;
            }

            var title = GetWindowTitle(hwnd);
            if (string.IsNullOrEmpty(title))
            {
                return true;
            }

            var isMatch = exactPrefixMatch
                ? title.StartsWith(_expectedScriptSuffix, StringComparison.OrdinalIgnoreCase)
                : title.Contains(_expectedScriptSuffix, StringComparison.OrdinalIgnoreCase);

            if (!isMatch)
            {
                return true;
            }

            _ = GetWindowThreadProcessId(hwnd, out var pid);
            found = (hwnd, (int)pid, title);
            return false;
        }, IntPtr.Zero);

        return found;
    }

    private static string GetWindowClassName(IntPtr hwnd)
    {
        var sb = new StringBuilder(64);
        var len = GetClassName(hwnd, sb, sb.Capacity);
        return len > 0 ? sb.ToString(0, len) : string.Empty;
    }

    private static string GetWindowTitle(IntPtr hwnd)
    {
        var length = GetWindowTextLength(hwnd);
        if (length <= 0)
        {
            return string.Empty;
        }

        var sb = new StringBuilder(length + 1);
        var copied = GetWindowText(hwnd, sb, sb.Capacity);
        return copied > 0 ? sb.ToString(0, copied) : string.Empty;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct CopyDataStruct
    {
        public IntPtr dwData;
        public int cbData;
        public IntPtr lpData;
    }

    private delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetClassName(IntPtr hWnd, StringBuilder lpClassName, int nMaxCount);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetWindowTextLength(IntPtr hWnd);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetWindowText(IntPtr hWnd, StringBuilder lpString, int nMaxCount);

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern IntPtr SendMessageTimeout(
        IntPtr hWnd,
        uint msg,
        IntPtr wParam,
        ref CopyDataStruct lParam,
        uint fuFlags,
        uint uTimeout,
        out IntPtr lpdwResult);
}
