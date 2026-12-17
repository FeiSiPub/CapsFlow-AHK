using System.Drawing;
using System.Windows.Forms;

namespace AhkBridge.Ui;

/// <summary>
/// 系统托盘上下文：托管 NotifyIcon、右键快捷菜单与单实例面板唤醒事件。
/// </summary>
public sealed class TrayApplicationContext : ApplicationContext
{
    private readonly BridgeServiceController _controller;
    private readonly Icon _appIcon;
    private readonly Icon _trayIcon;
    private readonly NotifyIcon _notifyIcon;
    private readonly BridgeControlForm _form;
    private readonly SynchronizationContext _uiSyncContext;
    private readonly CancellationTokenSource _shutdownCts = new();

    private ToolStripMenuItem _mnuServerSummary = null!;
    private ToolStripMenuItem _mnuAhkSummary = null!;
    private ToolStripMenuItem _mnuToggleListen = null!;

    public TrayApplicationContext(
        BridgeServiceController controller,
        bool startServerOnLaunch,
        bool showPanelImmediately,
        string showUiEventName,
        string? repoRoot = null)
    {
        _controller = controller;
        _appIcon = LoadApplicationIcon();
        // 按系统小图标尺寸选帧，100% 缩放时直接用原版 16×16 像素图。
        _trayIcon = new Icon(_appIcon, SystemInformation.SmallIconSize);
        _form = new BridgeControlForm(_controller, _appIcon, hideOnClose: true, repoRoot);
        _uiSyncContext = SynchronizationContext.Current ?? new WindowsFormsSynchronizationContext();
        _notifyIcon = new NotifyIcon
        {
            Icon = _trayIcon,
            Visible = true,
            ContextMenuStrip = BuildContextMenu()
        };
        _notifyIcon.DoubleClick += (_, _) => ShowMainPanel();

        if (startServerOnLaunch)
        {
            _ = _controller.StartServerAsync().GetAwaiter().GetResult();
        }

        RefreshTraySummary();
        StartShowUiListener(showUiEventName);

        if (showPanelImmediately)
        {
            ShowMainPanel();
        }
    }

    private ContextMenuStrip BuildContextMenu()
    {
        var menu = new ContextMenuStrip();
        menu.Opening += (_, _) => RefreshTraySummary();

        _mnuServerSummary = new ToolStripMenuItem("桥接监听：检测中...") { Enabled = false };
        _mnuAhkSummary = new ToolStripMenuItem("本地 AHK：检测中...") { Enabled = false };

        var mnuOpen = new ToolStripMenuItem("打开配置与部署面板", null, (_, _) => ShowMainPanel())
        {
            Font = new Font(menu.Font, FontStyle.Bold)
        };
        var mnuHealth = new ToolStripMenuItem("查看桥接状态", null, async (_, _) => await RunQuickHealthTipAsync());

        var mnuDeploy = new ToolStripMenuItem("快速部署 AHK");
        foreach (var role in new[] { "Host", "Remote" })
        {
            var title = $"部署为{DeploymentRunner.GetRoleDisplayName(role)}";
            mnuDeploy.DropDownItems.Add(title, null, (_, _) => _ = _form.RunDeployFromUiAsync(role));
        }
        mnuDeploy.DropDownItems.Add("仅执行语法校验 (check)", null, (_, _) => _ = _form.TriggerQuickCommandAsync("语法校验", Path.Combine("scripts", "validate.ps1"), Array.Empty<string>()));

        var mnuStartup = new ToolStripMenuItem("AHK 开机自启");
        mnuStartup.DropDownItems.Add("查看自启状态", null, (_, _) => _ = _form.TriggerQuickCommandAsync("自启状态", Path.Combine("scripts", "manage-startup.ps1"), new[] { "-Action", "Status", "-DestinationDirectory", _controller.DestinationDirectory }));
        mnuStartup.DropDownItems.Add("启用开机自启", null, (_, _) => _ = _form.TriggerQuickCommandAsync("启用自启", Path.Combine("scripts", "manage-startup.ps1"), new[] { "-Action", "Enable", "-DestinationDirectory", _controller.DestinationDirectory }));
        mnuStartup.DropDownItems.Add("禁用开机自启", null, (_, _) => _ = _form.TriggerQuickCommandAsync("禁用自启", Path.Combine("scripts", "manage-startup.ps1"), new[] { "-Action", "Disable", "-DestinationDirectory", _controller.DestinationDirectory }));

        _mnuToggleListen = new ToolStripMenuItem("启动本地监听", null, async (_, _) => await ToggleListeningAsync());
        var mnuExit = new ToolStripMenuItem("退出 AhkBridge", null, async (_, _) => await ExitApplicationAsync());

        menu.Items.AddRange(new ToolStripItem[]
        {
            _mnuServerSummary,
            _mnuAhkSummary,
            new ToolStripSeparator(),
            mnuOpen,
            mnuHealth,
            mnuDeploy,
            mnuStartup,
            _mnuToggleListen,
            new ToolStripSeparator(),
            mnuExit
        });
        return menu;
    }

    private void RefreshTraySummary()
    {
        var snap = _controller.CaptureSnapshot();
        var serverText = snap.ServerRunning
            ? $"监听中 ({_controller.CurrentConfig.ListenAddress}:{snap.ServerPort})"
            : (snap.Role == "Host" ? "未监听" : "无需监听");
        var ahkText = snap.AhkStatus.AhkRunning
            ? $"运行中 (PID {snap.AhkStatus.ProcessId})"
            : "未运行";

        var roleLabel = DeploymentRunner.GetRoleDisplayName(snap.Role);
        _mnuServerSummary.Text = $"[{roleLabel}] 桥接: {serverText}";
        _mnuAhkSummary.Text = $"本地 AHK: {ahkText}";
        _mnuToggleListen.Text = snap.ServerRunning ? "停止本地 HTTP 监听" : "启动本地 HTTP 监听";
        _mnuToggleListen.Visible = snap.Role == "Host" || snap.ServerRunning;

        var tip = $"AhkBridge [{roleLabel}] {serverText}";
        _notifyIcon.Text = tip.Length > 63 ? tip[..63] : tip;
    }

    private void ShowMainPanel()
    {
        _form.SwitchToTabAndShow();
        RefreshTraySummary();
    }

    private async Task ToggleListeningAsync()
    {
        if (_controller.IsServerRunning)
        {
            await _controller.StopServerAsync();
        }
        else
        {
            var started = await _controller.StartServerAsync();
            if (!started && !string.IsNullOrWhiteSpace(_controller.ServerError))
            {
                _notifyIcon.ShowBalloonTip(3000, "AhkBridge 监听未启动", _controller.ServerError, ToolTipIcon.Warning);
            }
        }
        RefreshTraySummary();
    }

    private async Task RunQuickHealthTipAsync()
    {
        var snap = _controller.CaptureSnapshot();
        var lines = new List<string>
        {
            $"角色: {DeploymentRunner.GetRoleDisplayName(snap.Role)} | 本地 AHK: {(snap.AhkStatus.AhkRunning ? $"PID {snap.AhkStatus.ProcessId}" : "未运行")}",
            $"本机监听: {(snap.ServerRunning ? $"端口 {snap.ServerPort}" : "未启动")}"
        };

        if (snap.Role == "Remote")
        {
            var target = RdpBridgeTarget.Resolve(_controller.CurrentConfig, RdpClientSession.ReadCurrent());
            if (target is null)
            {
                lines.Add("未定位到操作电脑，请打开面板连接。");
            }
            else
            {
                var probe = await _controller.ProbeHealthAsync(target.Url);
                lines.Add($"操作电脑 {target.Url} · {(probe.Reachable ? $"在线 ({probe.ElapsedMs}ms)" : "不可达")}");
            }
        }

        _notifyIcon.ShowBalloonTip(3500, "AhkBridge 连通性体检", string.Join("\n", lines), ToolTipIcon.Info);
    }

    private void StartShowUiListener(string showUiEventName)
    {
        _ = Task.Run(() =>
        {
            try
            {
                using var evt = new EventWaitHandle(false, EventResetMode.AutoReset, showUiEventName);
                var handles = new WaitHandle[] { evt, _shutdownCts.Token.WaitHandle };
                while (!_shutdownCts.IsCancellationRequested)
                {
                    if (WaitHandle.WaitAny(handles) != 0)
                    {
                        break;
                    }
                    if (!_form.IsDisposed)
                    {
                        _uiSyncContext.Post(_ =>
                        {
                            if (!_form.IsDisposed)
                            {
                                ShowMainPanel();
                            }
                        }, null);
                    }
                }
            }
            catch
            {
                // 命名事件异常不阻塞托盘运行
            }
        }, _shutdownCts.Token);
    }

    private async Task ExitApplicationAsync()
    {
        _shutdownCts.Cancel();
        _notifyIcon.Visible = false;
        _notifyIcon.Dispose();
        _form.PrepareForExit();
        _form.Dispose();
        await _controller.DisposeAsync();
        ExitThread();
    }

    private static Icon LoadApplicationIcon()
    {
        var candidates = new[]
        {
            Path.Combine(AppContext.BaseDirectory, "assets", "capsflow.ico"),
            Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "assets", "capsflow.ico")),
            Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "..", "assets", "capsflow.ico"))
        };

        foreach (var path in candidates)
        {
            if (File.Exists(path))
            {
                try
                {
                    return new Icon(path);
                }
                catch
                {
                    // 损坏图标则继续回退默认图标
                }
            }
        }

        return (Icon)SystemIcons.Application.Clone();
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            _shutdownCts.Cancel();
            _shutdownCts.Dispose();
            _notifyIcon.Dispose();
            _trayIcon.Dispose();
            _appIcon.Dispose();
        }
        base.Dispose(disposing);
    }
}
