using System.Runtime.InteropServices;

namespace AhkBridge.Ui;

/// <summary>
/// 控制台可见性辅助：保持 Exe 子系统 CLI 同步能力，仅在独立双击启动进入托盘/面板时释放多余黑窗。
/// </summary>
internal static class ConsoleVisibilityHelper
{
    public static void HideIfStandaloneConsole()
    {
        if (Console.IsOutputRedirected || Console.IsInputRedirected || Console.IsErrorRedirected)
        {
            return;
        }

        if (GetConsoleWindow() == IntPtr.Zero)
        {
            return;
        }

        // 若进程列表计数 == 1，说明由资源管理器/快捷方式单独分配了控制台，而非挂载在现有终端中
        var pids = new uint[2];
        if (GetConsoleProcessList(pids, (uint)pids.Length) == 1)
        {
            _ = FreeConsole();
        }
    }

    [DllImport("kernel32.dll")]
    private static extern IntPtr GetConsoleWindow();

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint GetConsoleProcessList([Out] uint[] processList, uint processCount);

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool FreeConsole();
}
