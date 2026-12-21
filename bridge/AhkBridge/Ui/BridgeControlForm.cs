using System.Diagnostics;
using System.Drawing;
using System.Net;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace AhkBridge.Ui;

/// <summary>
/// AhkBridge 可视化配置与部署运维主面板：包含实时状态栏、桥接配置页与部署运维日志页。
/// </summary>
public sealed class BridgeControlForm : Form
{
    private readonly BridgeServiceController _controller;
    private readonly bool _hideOnClose;
    private readonly string? _repoRoot;

    private CancellationTokenSource? _opsCts;
    private bool _allowExit;
    private bool _connectionBusy;
    private int _statusRefreshVersion;
    private bool _applyingFirewall;

    // 顶部状态栏控件
    private Panel _pnlRoleBanner = null!;
    private Label _lblRoleGuidance = null!;
    private Label _lblConfigPath = null!;
    private Label _lblRoleStatus = null!;
    private Label _lblAhkStatus = null!;
    private Label _lblServerStatus = null!;
    private Label _lblLanIp = null!;
    private Label _lblFirewallStatus = null!;
    private Button _btnCopyConnection = null!;
    private Button _btnPasteConnection = null!;
    private Button _btnTestCurrentConnection = null!;
    private LinkLabel _lnkFixedAddress = null!;
    private TextBox _txtFixedAddress = null!;
    private Label _lblConnectionResult = null!;
    private bool _showFixedAddress;
    private Button _btnCopyFirewallCmd = null!;
    private Button _btnApplyFirewall = null!;
    private Button _btnServerToggle = null!;

    // 页签 1：桥接配置
    private CheckBox _chkEnabled = null!;
    private ComboBox _cboListenAddress = null!;
    private NumericUpDown _numPort = null!;
    private NumericUpDown _numDefaultTargetPort = null!;
    private CheckBox _chkAutoStartHost = null!;
    private CheckBox _chkAutoStartRemoteTray = null!;
    private CheckBox _chkAutoDetectRdp = null!;
    private CheckBox _chkAllowFallback = null!;
    private TextBox _txtScriptName = null!;
    private TextBox _txtToken = null!;
    private CheckBox _chkShowToken = null!;
    private DataGridView _dgvTargets = null!;
    private GroupBox _targetsGroup = null!;
    private Button _btnSaveRestart = null!;
    private TableLayoutPanel _configLayout = null!;

    // 页签 2：部署与运维
    private TabControl _tabs = null!;
    private TextBox _txtRepoRoot = null!;
    private TextBox _txtDestDir = null!;
    private ComboBox _cboDeployRole = null!;
    private CheckBox _chkDryRun = null!;
    private CheckBox _chkSkipReload = null!;
    private TextBox _txtLog = null!;
    private Button _btnCancelOps = null!;
    private readonly List<Button> _opsActionButtons = new();

    public BridgeControlForm(BridgeServiceController controller, Icon appIcon, bool hideOnClose, string? repoRoot = null)
    {
        _controller = controller;
        _hideOnClose = hideOnClose;
        _repoRoot = repoRoot;

        Text = $"AhkBridge {BridgeVersion.DisplayVersion} · 构建 {BridgeVersion.BuildId} - CapsFlow 桥接与部署";
        Icon = appIcon;
        AutoScaleMode = AutoScaleMode.Dpi;
        Size = new Size(880, 680);
        MinimumSize = new Size(780, 580);
        StartPosition = FormStartPosition.CenterScreen;

        InitializeLayout();
        LoadConfigToControls();
        _controller.ActivityLogged += OnControllerActivityLogged;

        FormClosing += OnPanelClosing;
    }

    public void SwitchToTabAndShow(int tabIndex = 0)
    {
        if (tabIndex >= 0 && tabIndex < _tabs.TabCount)
        {
            _tabs.SelectedIndex = tabIndex;
        }
        Show();
        if (WindowState == FormWindowState.Minimized)
        {
            WindowState = FormWindowState.Normal;
        }
        Activate();
        BringToFront();
        _ = RefreshRuntimeStatusAsync();
    }

    public void PrepareForExit()
    {
        _allowExit = true;
        CancelActiveOperation();
        _controller.ActivityLogged -= OnControllerActivityLogged;
    }

    public Task TriggerQuickCommandAsync(string title, string scriptRelativePath, IReadOnlyList<string> args)
    {
        SwitchToTabAndShow(2);
        return ExecuteOpsCommandAsync(title, scriptRelativePath, args);
    }

    private void InitializeLayout()
    {
        var connectionTab = new TabPage("连接") { Padding = new Padding(8) };
        var scroll = new Panel
        {
            Dock = DockStyle.Fill,
            AutoScroll = true
        };
        scroll.Controls.Add(BuildConnectionLayout(scroll));
        connectionTab.Controls.Add(scroll);

        _tabs = new TabControl { Dock = DockStyle.Fill };
        _tabs.TabPages.Add(connectionTab);
        _tabs.TabPages.Add(BuildConfigTab());
        _tabs.TabPages.Add(BuildOpsTab());
        var root = new Panel { Dock = DockStyle.Fill, Padding = new Padding(10) };
        root.Controls.Add(_tabs);
        Controls.Add(root);
    }

    private Control BuildConnectionLayout(Panel viewport)
    {
        var mainLayout = new TableLayoutPanel
        {
            Dock = DockStyle.Top,
            ColumnCount = 1,
            RowCount = 6,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            Padding = new Padding(14)
        };
        mainLayout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        for (var row = 0; row < mainLayout.RowCount; row++)
        {
            mainLayout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        }

        // 按本机角色显示接入说明。
        _pnlRoleBanner = new Panel
        {
            Dock = DockStyle.Top,
            AutoSize = true,
            Padding = new Padding(12, 8, 12, 8),
            Margin = new Padding(0, 0, 0, 8),
            BorderStyle = BorderStyle.FixedSingle
        };
        _lblRoleGuidance = new Label
        {
            Dock = DockStyle.Top,
            AutoSize = true,
            Font = new Font(SystemFonts.DefaultFont, FontStyle.Regular)
        };
        _pnlRoleBanner.Controls.Add(_lblRoleGuidance);

        var connectionBar = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true, WrapContents = true };
        _btnCopyConnection = new Button { Text = "复制连接信息", AutoSize = true };
        _btnCopyConnection.Click += async (_, _) => await RunConnectionOperationAsync(CopyConnectionInfoAsync);
        _btnPasteConnection = new Button { Text = "粘贴并测试", AutoSize = true };
        _btnPasteConnection.Click += async (_, _) => await RunConnectionOperationAsync(PasteAndTestAsync);
        _btnTestCurrentConnection = new Button { Text = "测试当前连接", AutoSize = true };
        _btnTestCurrentConnection.Click += async (_, _) => await RunConnectionOperationAsync(TestCurrentConnectionAsync);
        _lnkFixedAddress = new LinkLabel
        {
            Text = "手动指定地址",
            AutoSize = true,
            Margin = new Padding(12, 8, 3, 0)
        };
        _lnkFixedAddress.LinkClicked += (_, _) => SetFixedAddressVisible(!_showFixedAddress);
        connectionBar.Controls.AddRange(new Control[] { _btnCopyConnection, _btnPasteConnection, _btnTestCurrentConnection, _lnkFixedAddress });
        _txtFixedAddress = new TextBox
        {
            AccessibleName = "操作电脑固定地址",
            PlaceholderText = "操作电脑的 IP、电脑名或 URL（如 Tailscale 地址）",
            Dock = DockStyle.Top,
            Visible = false
        };
        _txtFixedAddress.KeyDown += async (_, args) =>
        {
            if (args.KeyCode != Keys.Enter) return;
            args.SuppressKeyPress = true;
            await RunConnectionOperationAsync(PasteAndTestAsync);
        };
        _lblConnectionResult = new Label { Dock = DockStyle.Top, AutoSize = true, Visible = false, Margin = new Padding(3, 6, 3, 12) };
        var grid = new TableLayoutPanel
        {
            Dock = DockStyle.Top,
            ColumnCount = 2,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            Margin = new Padding(0, 10, 0, 0)
        };
        grid.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        grid.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));

        _lblConfigPath = CreateStatusValueLabel();
        _lblRoleStatus = CreateStatusValueLabel();
        _lblAhkStatus = CreateStatusValueLabel();
        _lblServerStatus = CreateStatusValueLabel();
        _lblLanIp = CreateStatusValueLabel();
        _lblFirewallStatus = CreateStatusValueLabel();

        var boldCaptionFont = new Font(SystemFonts.DefaultFont, FontStyle.Bold);
        AddStatusRow(grid, 0, "机器角色", _lblRoleStatus, boldCaptionFont);
        AddStatusRow(grid, 1, "本地 AHK", _lblAhkStatus, boldCaptionFont);
        AddStatusRow(grid, 2, "HTTP 监听", _lblServerStatus, boldCaptionFont);
        AddStatusRow(grid, 3, "连接地址", _lblLanIp, boldCaptionFont);
        AddStatusRow(grid, 4, "防火墙", _lblFirewallStatus, boldCaptionFont);
        AddStatusRow(grid, 5, "配置文件", _lblConfigPath, boldCaptionFont);

        void UpdateTextWidths()
        {
            var width = Math.Max(1, viewport.ClientSize.Width - mainLayout.Padding.Horizontal);
            SetMaximumTextWidth(_lblRoleGuidance, width - _pnlRoleBanner.Padding.Horizontal - 8);
            SetMaximumTextWidth(_lblConnectionResult, width - 8);
            var captionWidth = grid.GetColumnWidths().FirstOrDefault();
            foreach (Control control in grid.Controls)
            {
                if (grid.GetColumn(control) == 1)
                    SetMaximumTextWidth(control, width - captionWidth - 12);
            }
        }
        viewport.SizeChanged += (_, _) => UpdateTextWidths();
        grid.Layout += (_, _) => UpdateTextWidths();

        var bar = new FlowLayoutPanel
        {
            Dock = DockStyle.Top,
            AutoSize = true,
            FlowDirection = FlowDirection.LeftToRight,
            WrapContents = true,
            Margin = new Padding(0, 6, 0, 0)
        };
        var btnRefresh = new Button { Text = "刷新状态", AutoSize = true };
        btnRefresh.Click += async (_, _) => await RefreshRuntimeStatusAsync();

        _btnServerToggle = new Button { Text = "启动本地监听", AutoSize = true };
        _btnServerToggle.Click += async (_, _) => await ToggleServerAsync();

        _btnApplyFirewall = new Button { Text = "放行局域网防火墙", AutoSize = true };
        _btnApplyFirewall.Click += async (_, _) => await ApplyFirewallRuleAsAdminAsync();

        _btnCopyFirewallCmd = new Button { Text = "复制防火墙放行命令", AutoSize = true };
        _btnCopyFirewallCmd.Click += (_, _) => CopyFirewallCommand();

        bar.Controls.AddRange(new Control[] { btnRefresh, _btnServerToggle, _btnApplyFirewall, _btnCopyFirewallCmd });
        mainLayout.Controls.Add(_pnlRoleBanner, 0, 0);
        mainLayout.Controls.Add(connectionBar, 0, 1);
        mainLayout.Controls.Add(_txtFixedAddress, 0, 2);
        mainLayout.Controls.Add(_lblConnectionResult, 0, 3);
        mainLayout.Controls.Add(grid, 0, 4);
        mainLayout.Controls.Add(bar, 0, 5);
        return mainLayout;
    }

    private TabPage BuildConfigTab()
    {
        var tab = new TabPage("高级设置") { Padding = new Padding(8) };
        _configLayout = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            ColumnCount = 1,
            RowCount = 3
        };
        _configLayout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        _configLayout.RowStyles.Add(new RowStyle(SizeType.Percent, 100f));
        _configLayout.RowStyles.Add(new RowStyle(SizeType.AutoSize));

        // 1. [Bridge] 参数区
        var bridgeGroup = new GroupBox { Text = "[Bridge] 基础与安全参数", Dock = DockStyle.Top, AutoSize = true, Padding = new Padding(8) };
        var cfgGrid = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 4, AutoSize = true };
        cfgGrid.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        cfgGrid.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50f));
        cfgGrid.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        cfgGrid.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 50f));

        _cboListenAddress = new ComboBox { Dock = DockStyle.Fill, DropDownStyle = ComboBoxStyle.DropDown };
        _cboListenAddress.Items.AddRange(new object[] { "0.0.0.0", "127.0.0.1" });
        _numPort = new NumericUpDown { Minimum = 1, Maximum = 65535, Value = BridgeConfig.DefaultPort, Width = 110 };
        _numDefaultTargetPort = new NumericUpDown { Minimum = 1, Maximum = 65535, Value = BridgeConfig.DefaultPort, Width = 110 };
        _txtScriptName = new TextBox { Dock = DockStyle.Fill };

        _chkEnabled = new CheckBox { Text = "启用反向 RDP 桥接", AutoSize = true };
        _chkAutoStartHost = new CheckBox { Text = "操作电脑随 AHK 启动监听", AutoSize = true };
        _chkAutoStartRemoteTray = new CheckBox { Text = "远程电脑随 AHK 启动桥接托盘", AutoSize = true };
        _chkAutoDetectRdp = new CheckBox { Text = "从 RDP 会话自动探测操作电脑地址", AutoSize = true };
        _chkAllowFallback = new CheckBox { Text = "允许按 RDP 客户端电脑名连接", AutoSize = true };

        cfgGrid.Controls.Add(new Label { Text = "监听地址：", AutoSize = true, Anchor = AnchorStyles.Left }, 0, 0);
        cfgGrid.Controls.Add(_cboListenAddress, 1, 0);
        cfgGrid.Controls.Add(new Label { Text = "监听端口：", AutoSize = true, Anchor = AnchorStyles.Left }, 2, 0);
        cfgGrid.Controls.Add(_numPort, 3, 0);

        cfgGrid.Controls.Add(new Label { Text = "目标入口脚本：", AutoSize = true, Anchor = AnchorStyles.Left }, 0, 1);
        cfgGrid.Controls.Add(_txtScriptName, 1, 1);
        cfgGrid.Controls.Add(new Label { Text = "默认目标端口：", AutoSize = true, Anchor = AnchorStyles.Left }, 2, 1);
        cfgGrid.Controls.Add(_numDefaultTargetPort, 3, 1);

        var checkFlow = new FlowLayoutPanel { Dock = DockStyle.Fill, AutoSize = true, WrapContents = true };
        checkFlow.Controls.AddRange(new Control[] { _chkEnabled, _chkAutoStartHost, _chkAutoStartRemoteTray, _chkAutoDetectRdp, _chkAllowFallback });
        cfgGrid.Controls.Add(checkFlow, 0, 2);
        cfgGrid.SetColumnSpan(checkFlow, 4);

        // Token 行
        var tokenFlow = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 4, AutoSize = true, Margin = new Padding(0, 4, 0, 0) };
        tokenFlow.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100f));
        tokenFlow.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        tokenFlow.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        tokenFlow.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));

        _txtToken = new TextBox { Dock = DockStyle.Fill, UseSystemPasswordChar = true };
        _chkShowToken = new CheckBox { Text = "显示", AutoSize = true, Anchor = AnchorStyles.Left };
        _chkShowToken.CheckedChanged += (_, _) => _txtToken.UseSystemPasswordChar = !_chkShowToken.Checked;

        var btnGenToken = new Button { Text = "生成 256-bit Token", AutoSize = true };
        btnGenToken.Click += (_, _) => _txtToken.Text = BridgeConfig.GenerateToken();

        var btnCopyToken = new Button { Text = "复制 Token", AutoSize = true };
        btnCopyToken.Click += (_, _) => CopyTextToClipboard(_txtToken.Text, "已复制 Bearer Token");

        tokenFlow.Controls.Add(_txtToken, 0, 0);
        tokenFlow.Controls.Add(_chkShowToken, 1, 0);
        tokenFlow.Controls.Add(btnGenToken, 2, 0);
        tokenFlow.Controls.Add(btnCopyToken, 3, 0);

        cfgGrid.Controls.Add(new Label { Text = "Bearer Token：", AutoSize = true, Anchor = AnchorStyles.Left }, 0, 3);
        cfgGrid.Controls.Add(tokenFlow, 1, 3);
        cfgGrid.SetColumnSpan(tokenFlow, 3);
        bridgeGroup.Controls.Add(cfgGrid);

        // 2. [Targets] 表格区
        _targetsGroup = new GroupBox { Text = "操作电脑固定地址 [Targets]（普通局域网可留空）", Dock = DockStyle.Fill, Padding = new Padding(8) };
        var targetLayout = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 2 };
        targetLayout.RowStyles.Add(new RowStyle(SizeType.Percent, 100f));
        targetLayout.RowStyles.Add(new RowStyle(SizeType.AutoSize));

        _dgvTargets = new DataGridView
        {
            Dock = DockStyle.Fill,
            AllowUserToAddRows = false,
            AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill,
            SelectionMode = DataGridViewSelectionMode.FullRowSelect,
            MultiSelect = false
        };
        _dgvTargets.Columns.Add(new DataGridViewTextBoxColumn
        {
            Name = "HostKey",
            HeaderText = "目标键名 (Host / Default / 机器名)",
            FillWeight = 40
        });
        _dgvTargets.Columns.Add(new DataGridViewTextBoxColumn
        {
            Name = "TargetUrl",
            HeaderText = "操作电脑的桥接 URL（如 http://192.168.1.10:19847）",
            FillWeight = 60
        });

        var targetBar = new FlowLayoutPanel { Dock = DockStyle.Fill, AutoSize = true };
        var btnAddRow = new Button { Text = "新增映射行", AutoSize = true };
        btnAddRow.Click += (_, _) =>
        {
            var index = _dgvTargets.Rows.Add();
            _dgvTargets.CurrentCell = _dgvTargets.Rows[index].Cells[0];
            _dgvTargets.BeginEdit(true);
        };

        var btnRemoveRow = new Button { Text = "删除选中行", AutoSize = true };
        btnRemoveRow.Click += (_, _) =>
        {
            if (_dgvTargets.SelectedRows.Count > 0)
            {
                _dgvTargets.Rows.RemoveAt(_dgvTargets.SelectedRows[0].Index);
            }
        };

        var btnProbeTarget = new Button { Text = "探测选中 /health", AutoSize = true };
        btnProbeTarget.Click += async (_, _) => await ProbeSelectedTargetAsync(sendCommand: false);

        var btnTestCommand = new Button { Text = "测试选中地址的看板调度", AutoSize = true };
        btnTestCommand.Click += async (_, _) => await ProbeSelectedTargetAsync(sendCommand: true);

        targetBar.Controls.AddRange(new Control[] { btnAddRow, btnRemoveRow, btnProbeTarget, btnTestCommand });
        targetLayout.Controls.Add(_dgvTargets, 0, 0);
        targetLayout.Controls.Add(targetBar, 0, 1);
        _targetsGroup.Controls.Add(targetLayout);

        // 3. 底部保存操作栏
        var saveBar = new FlowLayoutPanel { Dock = DockStyle.Fill, AutoSize = true, FlowDirection = FlowDirection.RightToLeft };
        _btnSaveRestart = new Button { Text = "保存并重启本地监听", AutoSize = true };
        _btnSaveRestart.Click += async (_, _) => await SaveConfigAsync(restartServer: true);

        var btnSave = new Button { Text = "保存配置", AutoSize = true };
        btnSave.Click += async (_, _) => await SaveConfigAsync(restartServer: false);

        var btnReload = new Button { Text = "从磁盘重载", AutoSize = true };
        btnReload.Click += (_, _) =>
        {
            _controller.LoadOrDraftConfig();
            LoadConfigToControls();
            AppendLog("已重新读取 remote-bridge.ini。");
        };

        var btnInit = new Button { Text = "生成默认配置 (覆盖需确认)", AutoSize = true };
        btnInit.Click += async (_, _) => await InitDefaultConfigAsync();

        saveBar.Controls.AddRange(new Control[] { _btnSaveRestart, btnSave, btnReload, btnInit });

        _configLayout.Controls.Add(bridgeGroup, 0, 0);
        _configLayout.Controls.Add(_targetsGroup, 0, 1);
        _configLayout.Controls.Add(saveBar, 0, 2);
        tab.Controls.Add(_configLayout);
        return tab;
    }

    private TabPage BuildOpsTab()
    {
        var tab = new TabPage("部署与运维 (CapsFlow Ops)") { Padding = new Padding(8) };
        var layout = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            ColumnCount = 1,
            RowCount = 3
        };
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.RowStyles.Add(new RowStyle(SizeType.Percent, 100f));

        // 1. 路径与部署参数
        var paramGroup = new GroupBox { Text = "部署目录与参数", Dock = DockStyle.Top, AutoSize = true, Padding = new Padding(8) };
        var paramGrid = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 3, AutoSize = true };
        paramGrid.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        paramGrid.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100f));
        paramGrid.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));

        _txtRepoRoot = new TextBox
        {
            Dock = DockStyle.Fill,
            Text = DeploymentRunner.TryLocateAhkModuleRoot(out var foundRepo, _repoRoot, _controller.DestinationDirectory) ? foundRepo : _repoRoot ?? string.Empty
        };
        var btnBrowseRepo = new Button { Text = "浏览...", AutoSize = true };
        btnBrowseRepo.Click += (_, _) => BrowseFolder(_txtRepoRoot, "选择 CapsFlow 仓库根目录");

        _txtDestDir = new TextBox { Dock = DockStyle.Fill, Text = _controller.DestinationDirectory };
        var btnBrowseDest = new Button { Text = "浏览...", AutoSize = true };
        btnBrowseDest.Click += (_, _) => BrowseFolder(_txtDestDir, "选择 AutoHotkey 目标运行目录");

        _cboDeployRole = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Width = 140 };
        string[] roles = ["Host", "Remote"];
        _cboDeployRole.Items.AddRange(roles.Select(DeploymentRunner.GetRoleDisplayName).ToArray());
        var detectedRole = DeploymentRunner.ReadLocalRole(_controller.DestinationDirectory);
        _cboDeployRole.SelectedIndex = Array.IndexOf(roles, detectedRole);

        _chkDryRun = new CheckBox { Text = "演练模式 (-DryRun)", AutoSize = true };
        _chkSkipReload = new CheckBox { Text = "跳过重载旧实例 (-SkipReload)", AutoSize = true };

        paramGrid.Controls.Add(new Label { Text = "仓库目录：", AutoSize = true, Anchor = AnchorStyles.Left }, 0, 0);
        paramGrid.Controls.Add(_txtRepoRoot, 1, 0);
        paramGrid.Controls.Add(btnBrowseRepo, 2, 0);

        paramGrid.Controls.Add(new Label { Text = "运行目录：", AutoSize = true, Anchor = AnchorStyles.Left }, 0, 1);
        paramGrid.Controls.Add(_txtDestDir, 1, 1);
        paramGrid.Controls.Add(btnBrowseDest, 2, 1);

        var optsFlow = new FlowLayoutPanel { Dock = DockStyle.Fill, AutoSize = true };
        optsFlow.Controls.AddRange(new Control[]
        {
            new Label { Text = "目标角色：", AutoSize = true, Padding = new Padding(0, 6, 0, 0) },
            _cboDeployRole,
            _chkDryRun,
            _chkSkipReload
        });
        paramGrid.Controls.Add(optsFlow, 0, 2);
        paramGrid.SetColumnSpan(optsFlow, 3);
        paramGroup.Controls.Add(paramGrid);

        // 2. 操作按钮栏
        var cmdFlow = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true, WrapContents = true };
        RegisterOpsButton(cmdFlow, "按所选部署", () => RunDeployFromUiAsync(roles[_cboDeployRole.SelectedIndex]));
        RegisterOpsButton(cmdFlow, "语法检查 (check)", () => ExecuteOpsCommandAsync("语法检查", Path.Combine("scripts", "validate.ps1"), Array.Empty<string>()));
        RegisterOpsButton(cmdFlow, "核心回归 (test --skip-ui)", () => ExecuteOpsCommandAsync("核心回归测试", Path.Combine("tests", "verify-autohotkey.ps1"), new[] { "-SkipUi" }));
        RegisterOpsButton(cmdFlow, "启用自启", () => RunStartupFromUiAsync("Enable"));
        RegisterOpsButton(cmdFlow, "禁用自启", () => RunStartupFromUiAsync("Disable"));
        RegisterOpsButton(cmdFlow, "自启状态", () => RunStartupFromUiAsync("Status"));

        // 3. 日志控制台区
        var logGroup = new GroupBox { Text = "执行输出与实时活动日志", Dock = DockStyle.Fill, Padding = new Padding(8) };
        var logLayout = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 2 };
        logLayout.RowStyles.Add(new RowStyle(SizeType.Percent, 100f));
        logLayout.RowStyles.Add(new RowStyle(SizeType.AutoSize));

        _txtLog = new TextBox
        {
            Dock = DockStyle.Fill,
            Multiline = true,
            ReadOnly = true,
            ScrollBars = ScrollBars.Both,
            WordWrap = false,
            Font = new Font("Consolas", 9.5f),
            BackColor = Color.FromArgb(24, 24, 28),
            ForeColor = Color.FromArgb(230, 232, 236)
        };

        var logBar = new FlowLayoutPanel { Dock = DockStyle.Fill, AutoSize = true, FlowDirection = FlowDirection.RightToLeft };
        _btnCancelOps = new Button { Text = "终止当前命令", AutoSize = true, Enabled = false };
        _btnCancelOps.Click += (_, _) => CancelActiveOperation();

        var btnClearLog = new Button { Text = "清空日志", AutoSize = true };
        btnClearLog.Click += (_, _) => _txtLog.Clear();

        var btnCopyLog = new Button { Text = "复制日志", AutoSize = true };
        btnCopyLog.Click += (_, _) => CopyTextToClipboard(_txtLog.Text, "已复制控制台日志");

        logBar.Controls.AddRange(new Control[] { _btnCancelOps, btnClearLog, btnCopyLog });
        logLayout.Controls.Add(_txtLog, 0, 0);
        logLayout.Controls.Add(logBar, 0, 1);
        logGroup.Controls.Add(logLayout);

        layout.Controls.Add(paramGroup, 0, 0);
        layout.Controls.Add(cmdFlow, 0, 1);
        layout.Controls.Add(logGroup, 0, 2);
        tab.Controls.Add(layout);
        return tab;
    }

    private void RegisterOpsButton(FlowLayoutPanel panel, string text, Func<Task> action)
    {
        var btn = new Button { Text = text, AutoSize = true };
        btn.Click += async (_, _) => await action();
        _opsActionButtons.Add(btn);
        panel.Controls.Add(btn);
    }

    private void LoadConfigToControls()
    {
        var cfg = _controller.CurrentConfig;
        _chkEnabled.Checked = cfg.Enabled;

        // 动态构建带有友好分类标识的监听地址候选列表
        _cboListenAddress.Items.Clear();
        _cboListenAddress.Items.Add("0.0.0.0 (推荐：监听本机所有网卡)");
        foreach (var ipInfo in BridgeServiceController.GetClassifiedLocalIpv4Addresses())
        {
            _cboListenAddress.Items.Add(ipInfo.Description);
        }
        _cboListenAddress.Items.Add("127.0.0.1 (仅限本机回环/测试)");

        var cfgIp = cfg.ListenAddress.ToString();
        var matchedItem = _cboListenAddress.Items.Cast<string>()
            .FirstOrDefault(item => item.StartsWith(cfgIp + " ", StringComparison.OrdinalIgnoreCase) || item == cfgIp);
        _cboListenAddress.Text = matchedItem ?? cfgIp;

        _numPort.Value = cfg.Port;
        _numDefaultTargetPort.Value = cfg.DefaultTargetPort;
        _chkAutoStartHost.Checked = cfg.AutoStartOnHost;
        _chkAutoStartRemoteTray.Checked = cfg.AutoStartTrayOnRemote;
        _chkAutoDetectRdp.Checked = cfg.AutoDetectHostFromRdp;
        _chkAllowFallback.Checked = cfg.AllowDirectHostFallback;
        _txtScriptName.Text = cfg.TargetScriptName;
        _txtToken.Text = cfg.Token;

        _dgvTargets.Rows.Clear();
        foreach (var pair in cfg.Targets.OrderBy(p => p.Key, StringComparer.OrdinalIgnoreCase))
        {
            _dgvTargets.Rows.Add(pair.Key, pair.Value);
        }
    }

    private BridgeConfig BuildConfigFromControls()
    {
        var rawText = _cboListenAddress.Text.Trim();
        var rawIp = rawText.Split(' ')[0].Trim();
        if (!IPAddress.TryParse(rawIp, out var listenIp))
        {
            throw new FormatException($"监听地址格式无效：{_cboListenAddress.Text}");
        }

        if (!BridgeServiceController.IsValidListenAddress(listenIp))
        {
            throw new InvalidOperationException(
                $"监听地址 {listenIp} 不属于本机。请选择 0.0.0.0 或本机网卡地址。\n" +
                "远程电脑如需填写操作电脑的地址，请使用「连接」页的「手动指定地址」。");
        }

        var targets = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (DataGridViewRow row in _dgvTargets.Rows)
        {
            if (row.IsNewRow) continue;
            var key = Convert.ToString(row.Cells[0].Value)?.Trim() ?? string.Empty;
            var url = Convert.ToString(row.Cells[1].Value)?.Trim() ?? string.Empty;
            if (string.IsNullOrWhiteSpace(key) && string.IsNullOrWhiteSpace(url)) continue;
            if (string.IsNullOrWhiteSpace(key) || string.IsNullOrWhiteSpace(url))
            {
                throw new FormatException("Targets 映射表存在未填写完整的行。");
            }
            targets[key] = url;
        }

        return new BridgeConfig
        {
            Enabled = _chkEnabled.Checked,
            ListenAddress = listenIp,
            Port = (int)_numPort.Value,
            DefaultTargetPort = (int)_numDefaultTargetPort.Value,
            Token = _txtToken.Text.Trim(),
            AutoStartOnHost = _chkAutoStartHost.Checked,
            AutoStartTrayOnRemote = _chkAutoStartRemoteTray.Checked,
            AutoDetectHostFromRdp = _chkAutoDetectRdp.Checked,
            AllowDirectHostFallback = _chkAllowFallback.Checked,
            TargetScriptName = string.IsNullOrWhiteSpace(_txtScriptName.Text) ? "capsflow.ahk" : _txtScriptName.Text.Trim(),
            Targets = targets
        };
    }

    private async Task RefreshRuntimeStatusAsync((int Port, bool HasRule, string Summary)? firewallResult = null)
    {
        var version = ++_statusRefreshVersion;
        var snap = _controller.CaptureSnapshot();
        _lblConfigPath.Text = snap.ConfigExists
            ? snap.ConfigPath
            : $"{snap.ConfigPath}（尚未创建）";

        var isHost = snap.Role == "Host";
        _pnlRoleBanner.BackColor = isHost ? Color.FromArgb(240, 246, 255) : Color.FromArgb(240, 253, 244);
        _lblRoleGuidance.ForeColor = isHost ? Color.FromArgb(20, 60, 140) : Color.FromArgb(20, 100, 50);
        _lblRoleGuidance.Text = isHost
            ? "操作电脑发起远程桌面连接，并接收切窗和看板指令。点击「复制连接信息」，然后到远程电脑粘贴。"
            : "远程电脑在全屏内处理应用热键，并把切窗指令发回操作电脑。在 RDP 会话中点击「粘贴并测试」即可接入。";
        _lblRoleStatus.Text = DeploymentRunner.GetRoleDisplayName(snap.Role);
        _lblRoleStatus.ForeColor = _lblRoleGuidance.ForeColor;
        _btnCopyConnection.Visible = isHost;
        _btnPasteConnection.Visible = _btnTestCurrentConnection.Visible = _lnkFixedAddress.Visible = !isHost;
        _txtFixedAddress.Visible = !isHost && _showFixedAddress;
        _btnServerToggle.Visible = isHost || snap.ServerRunning;
        _btnApplyFirewall.Visible = _btnCopyFirewallCmd.Visible = isHost;
        _btnSaveRestart.Visible = isHost;
        _targetsGroup.Visible = !isHost;
        _configLayout.RowStyles[1].SizeType = isHost ? SizeType.AutoSize : SizeType.Percent;
        _configLayout.RowStyles[1].Height = isHost ? 0 : 100;

        _lblAhkStatus.Text = snap.AhkStatus.AhkRunning
            ? $"运行中 (PID {snap.AhkStatus.ProcessId})"
            : "未检测到常驻实例";
        _lblAhkStatus.ForeColor = snap.AhkStatus.AhkRunning ? Color.DarkGreen : Color.Gray;

        _lblServerStatus.Text = snap.ServerRunning
            ? $"监听中（端口 {snap.ServerPort}）"
            : !isHost ? "无需监听" : snap.ServerError ?? "未启动";
        _lblServerStatus.ForeColor = snap.ServerRunning
            ? Color.DarkGreen
            : (string.IsNullOrWhiteSpace(snap.ServerError) ? Color.Gray : Color.Firebrick);
        _btnServerToggle.Text = snap.ServerRunning ? "停止本地监听" : "启动本地监听";

        var listenAddress = _controller.ActiveListenAddress ?? _controller.CurrentConfig.ListenAddress;
        var localAddresses = BridgeServiceController.GetClassifiedLocalIpv4Addresses();
        var lanAddresses = !isHost || listenAddress.Equals(IPAddress.Any)
            ? localAddresses.Where(ip => ip.IsPhysical).Select(ip => ip.IpAddress).Distinct().ToArray()
            : new[] { listenAddress.ToString() };
        _lblLanIp.Text = lanAddresses.Length > 0
            ? string.Join("、", lanAddresses)
            : "未检测到局域网 IPv4";

        var listenPort = snap.ServerPort ?? _controller.CurrentConfig.Port;
        if (!isHost)
        {
            _lblFirewallStatus.Text = "此端只发送指令，无需入站规则";
            _lblFirewallStatus.ForeColor = Color.DimGray;
            return;
        }

        _lblFirewallStatus.Text = "正在检测...";
        _lblFirewallStatus.ForeColor = Color.DimGray;
        var fw = firewallResult is { } observed && observed.Port == listenPort
            ? (observed.HasRule, observed.Summary)
            : await BridgeServiceController.CheckFirewallInboundAsync(listenPort, Environment.ProcessPath);
        if (!IsDisposed && version == _statusRefreshVersion)
        {
            _lblFirewallStatus.Text = fw.Summary;
            _lblFirewallStatus.ForeColor = fw.HasRule ? Color.DarkGreen : Color.DarkGoldenrod;
        }
    }

    private async Task ApplyFirewallRuleAsAdminAsync()
    {
        if (_applyingFirewall) return;
        _applyingFirewall = true;
        _btnApplyFirewall.Enabled = false;
        var port = _controller.BoundPort ?? _controller.CurrentConfig.Port;
        var exePath = Environment.ProcessPath;
        try
        {
            var cmd = BridgeServiceController.BuildFirewallAllowCommand(port, exePath);
            var encodedCommand = Convert.ToBase64String(System.Text.Encoding.Unicode.GetBytes(cmd));
            var psi = new ProcessStartInfo
            {
                FileName = "powershell.exe",
                Arguments = $"-NoProfile -NonInteractive -EncodedCommand {encodedCommand}",
                Verb = "runas",
                UseShellExecute = true,
                WindowStyle = ProcessWindowStyle.Hidden
            };
            using var proc = Process.Start(psi);
            if (proc is not null)
            {
                await proc.WaitForExitAsync();
                if (proc.ExitCode != 0)
                {
                    throw new InvalidOperationException($"防火墙命令退出码为 {proc.ExitCode}。可复制命令并在管理员 PowerShell 中查看错误。");
                }
                var verified = await BridgeServiceController.CheckFirewallInboundAsync(port, exePath);
                if (IsDisposed) return;
                AppendLog($"已执行防火墙命令，复查结果：{verified.Summary}");
                await RefreshRuntimeStatusAsync((port, verified.HasRule, verified.Summary));
                if (!IsDisposed)
                {
                    MessageBox.Show(this, verified.HasRule
                            ? $"{verified.Summary}。请在远程电脑点击「粘贴并测试」验证实际连接。"
                            : $"放行命令已执行。{verified.Summary}。",
                        "防火墙复查", MessageBoxButtons.OK,
                        verified.HasRule ? MessageBoxIcon.Information : MessageBoxIcon.Warning);
                }
            }
        }
        catch (System.ComponentModel.Win32Exception ex) when (ex.NativeErrorCode == 1223)
        {
            AppendLog("用户取消了防火墙 UAC 提权操作。");
        }
        catch (Exception ex)
        {
            if (!IsDisposed)
                MessageBox.Show(this, $"执行防火墙放行失败：{ex.Message}", "错误", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
        finally
        {
            _applyingFirewall = false;
            if (!IsDisposed) _btnApplyFirewall.Enabled = true;
        }
    }

    private async Task ToggleServerAsync()
    {
        if (_controller.IsServerRunning)
        {
            await _controller.StopServerAsync();
        }
        else if (DeploymentRunner.ReadLocalRole(_controller.DestinationDirectory) == "Host")
        {
            _ = await _controller.StartServerAsync();
        }
        await RefreshRuntimeStatusAsync();
    }

    private async Task InitDefaultConfigAsync()
    {
        try
        {
            var exists = File.Exists(_controller.ConfigPath);
            if (exists)
            {
                var confirm = MessageBox.Show(
                    this,
                    $"配置文件已存在：\n{_controller.ConfigPath}\n\n确认使用新随机 Token 覆盖初始化吗？",
                    "确认覆盖初始化",
                    MessageBoxButtons.YesNo,
                    MessageBoxIcon.Warning);
                if (confirm != DialogResult.Yes) return;
            }

            BridgeConfig.WriteDefaultConfig(_controller.ConfigPath, "0.0.0.0", BridgeConfig.DefaultPort, overwrite: exists);
            _controller.LoadOrDraftConfig();
            LoadConfigToControls();
            AppendLog($"已生成初始配置：{_controller.ConfigPath}");
            await RefreshRuntimeStatusAsync();
        }
        catch (Exception ex)
        {
            MessageBox.Show(this, ex.Message, "初始化失败", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }

    private async Task SaveConfigAsync(bool restartServer)
    {
        try
        {
            var cfg = BuildConfigFromControls();
            SaveBridgeConfig(cfg);
            if (restartServer)
            {
                _ = await _controller.RestartServerAsync();
            }
            await RefreshRuntimeStatusAsync();
        }
        catch (Exception ex)
        {
            MessageBox.Show(this, ex.Message, "保存配置失败", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }

    private async Task ProbeSelectedTargetAsync(bool sendCommand)
    {
        string? url = null;
        if (_dgvTargets.SelectedRows.Count > 0)
        {
            url = Convert.ToString(_dgvTargets.SelectedRows[0].Cells[1].Value)?.Trim();
        }
        else if (_dgvTargets.Rows.Count > 0)
        {
            url = Convert.ToString(_dgvTargets.Rows[0].Cells[1].Value)?.Trim();
        }

        if (string.IsNullOrWhiteSpace(url))
        {
            MessageBox.Show(this, "请先在 [Targets] 表格中选择或添加一条目标 URL。", "提示", MessageBoxButtons.OK, MessageBoxIcon.Information);
            return;
        }

        var result = sendCommand
            ? await _controller.TestConnectionAsync(url, _txtToken.Text)
            : await _controller.ProbeHealthAsync(url);

        var advice = !sendCommand && !result.Reachable
            ? "\n请确认操作电脑正在监听，且防火墙允许访问该地址及端口。"
            : string.Empty;

        AppendLog($"[远端探测] {url} => HTTP={result.HttpStatusCode?.ToString() ?? "N/A"} ({result.ElapsedMs}ms) {result.Message}");
        MessageBox.Show(
            this,
            $"目标：{url}\n状态：{(result.Reachable ? "成功" : "失败")}\nHTTP：{result.HttpStatusCode?.ToString() ?? "无响应"}\n耗时：{result.ElapsedMs} ms\n返回：{result.Message}{advice}",
            sendCommand ? "指令测试结果" : "健康检查结果",
            MessageBoxButtons.OK,
            result.Reachable ? MessageBoxIcon.Information : MessageBoxIcon.Warning);
    }

    public Task RunDeployFromUiAsync(string role)
    {
        var args = new List<string> { "-Role", role };
        if (!string.IsNullOrWhiteSpace(_txtDestDir.Text))
        {
            args.AddRange(new[] { "-DestinationDirectory", _txtDestDir.Text.Trim() });
        }
        if (_chkSkipReload.Checked) args.Add("-SkipReload");
        SwitchToTabAndShow(2);
        var title = $"部署为{DeploymentRunner.GetRoleDisplayName(role)}";
        if (_chkDryRun.Checked)
        {
            args.AddRange(new[] { "-DryRun", "-RequireBridge" });
            return ExecuteOpsCommandAsync(title, Path.Combine("scripts", "deploy.ps1"), args);
        }

        if (_opsCts is not null)
        {
            MessageBox.Show(this, "请先等待当前运维任务完成。", "部署 AHK", MessageBoxButtons.OK, MessageBoxIcon.Information);
            return Task.CompletedTask;
        }
        try
        {
            var moduleRoot = DeploymentRunner.LocateAhkModuleRoot(_txtRepoRoot.Text, _controller.DestinationDirectory);
            args.AddRange(new[] { "-AllowRoleChange", "-NoDesktopShortcut" });
            DeploymentRunner.RunInstallationInConsole(moduleRoot, args);
        }
        catch (Exception ex)
        {
            MessageBox.Show(this, ex.Message, "无法启动部署", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
        return Task.CompletedTask;
    }

    private Task RunStartupFromUiAsync(string action)
    {
        var args = new List<string> { "-Action", action };
        if (!string.IsNullOrWhiteSpace(_txtDestDir.Text))
        {
            args.AddRange(new[] { "-DestinationDirectory", _txtDestDir.Text.Trim() });
        }
        return ExecuteOpsCommandAsync($"自启管理 ({action})", Path.Combine("scripts", "manage-startup.ps1"), args);
    }

    private async Task ExecuteOpsCommandAsync(string title, string scriptRelativePath, IReadOnlyList<string> args)
    {
        if (_opsCts is not null)
        {
            MessageBox.Show(this, "当前已有运维任务正在运行，请等待完成或先点击终止。", "任务运行中", MessageBoxButtons.OK, MessageBoxIcon.Information);
            return;
        }

        string moduleRoot;
        try
        {
            moduleRoot = DeploymentRunner.LocateAhkModuleRoot(_txtRepoRoot.Text, _controller.DestinationDirectory);
            _txtRepoRoot.Text = moduleRoot;
        }
        catch (Exception ex)
        {
            MessageBox.Show(this, ex.Message, "未找到仓库", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return;
        }

        _opsCts = new CancellationTokenSource();
        SetOpsBusy(true);
        AppendLog($"=== 开始执行：{title} ({scriptRelativePath} {string.Join(" ", args)}) ===");

        try
        {
            var exitCode = await DeploymentRunner.RunScriptStreamingAsync(
                moduleRoot,
                scriptRelativePath,
                args,
                (line, isErr) => BeginInvoke(() => AppendLog(isErr ? $"[ERR] {line}" : line)),
                _opsCts.Token);

            AppendLog($"=== 执行结束：{title}，退出码={exitCode} ===");
            await RefreshRuntimeStatusAsync();
        }
        catch (OperationCanceledException)
        {
            AppendLog($"=== 已取消执行：{title} ===");
        }
        catch (Exception ex)
        {
            AppendLog($"[异常] {ex.Message}");
        }
        finally
        {
            _opsCts.Dispose();
            _opsCts = null;
            SetOpsBusy(false);
        }
    }

    private void SetOpsBusy(bool busy)
    {
        foreach (var btn in _opsActionButtons)
        {
            btn.Enabled = !busy;
        }
        _btnCancelOps.Enabled = busy;
    }

    private void CancelActiveOperation()
    {
        try
        {
            _opsCts?.Cancel();
        }
        catch
        {
            // 已释放时忽略
        }
    }

    private void OnControllerActivityLogged(string message)
    {
        if (IsDisposed || !IsHandleCreated) return;
        BeginInvoke(() => AppendLog(message));
    }

    private void AppendLog(string line)
    {
        if (_txtLog.IsDisposed) return;
        _txtLog.AppendText($"[{DateTime.Now:HH:mm:ss}] {line}{Environment.NewLine}");
    }

    private async Task RunConnectionOperationAsync(Func<Task> operation)
    {
        if (_connectionBusy) return;
        _connectionBusy = true;
        _btnCopyConnection.Enabled = _btnPasteConnection.Enabled = _btnServerToggle.Enabled = false;
        _btnTestCurrentConnection.Enabled = false;
        _configLayout.Enabled = false;
        _lnkFixedAddress.Enabled = _txtFixedAddress.Enabled = false;
        try
        {
            await operation();
        }
        catch (ExternalException)
        {
            ShowConnectionResult("无法读取或写入剪贴板，请关闭占用剪贴板的程序后重试。", Color.Firebrick);
        }
        catch (Exception ex)
        {
            ShowConnectionResult(ex.Message, Color.Firebrick);
        }
        finally
        {
            _connectionBusy = false;
            if (!IsDisposed)
            {
                _btnCopyConnection.Enabled = _btnPasteConnection.Enabled = _btnServerToggle.Enabled = true;
                _btnTestCurrentConnection.Enabled = true;
                _configLayout.Enabled = true;
                _lnkFixedAddress.Enabled = _txtFixedAddress.Enabled = true;
            }
        }
    }

    private async Task CopyConnectionInfoAsync()
    {
        var config = _controller.LoadOrDraftConfig();
        if (_controller.ConfigError is not null)
        {
            throw new InvalidOperationException("操作电脑的配置无法读取，请在高级设置中修正配置后重试。");
        }
        if (!config.Enabled)
        {
            throw new InvalidOperationException("桥接已停用，请在高级设置中启用并保存后重试。");
        }
        if (IPAddress.IsLoopback(config.ListenAddress))
        {
            throw new InvalidOperationException("当前监听配置仅限本机。请在高级设置中选择 0.0.0.0 或本机局域网地址并保存。");
        }
        if (!_controller.ConfigExists || string.IsNullOrWhiteSpace(config.Token))
        {
            SaveBridgeConfig(config with { Token = BridgeConfig.GenerateToken() });
        }
        if (!await _controller.StartServerAsync())
        {
            await RefreshRuntimeStatusAsync();
            throw new InvalidOperationException(_controller.ServerError ?? "无法启动操作电脑的桥接监听。");
        }
        if (IsDisposed) return;

        var info = _controller.GetConnectionInfo();
        info.CopyToClipboard();
        AppendLog($"已复制操作电脑连接信息（TCP {info.Port}）");
        ShowConnectionResult(
            "已复制含密钥的连接信息。请从这台电脑打开远程桌面，在远程电脑的面板点击「粘贴并测试」。",
            Color.DarkGreen);
        await RefreshRuntimeStatusAsync();
    }

    private async Task TestCurrentConnectionAsync()
    {
        ShowConnectionResult("正在测试已保存的连接…", Color.DimGray);
        var result = await _controller.TestSavedConnectionAsync(RdpClientSession.ReadCurrent());
        ShowConnectionResult(result.Message, result.Reachable ? Color.DarkGreen : Color.Firebrick);
    }

    private async Task PasteAndTestAsync()
    {
        var info = BridgeConnectionInfo.ParseClipboardText(Clipboard.GetText());
        var config = _controller.LoadOrDraftConfig();
        if (_controller.ConfigError is not null)
        {
            throw new InvalidOperationException("远程电脑的配置无法读取，请在高级设置中修正配置后重试。");
        }

        var fixedAddress = _showFixedAddress ? _txtFixedAddress.Text.Trim() : string.Empty;
        var session = RdpClientSession.ReadCurrent();
        var candidate = info.ApplyToRemote(config, fixedAddress, session.ComputerName);
        var target = RdpBridgeTarget.Resolve(candidate, session);
        if (target is null)
        {
            SetFixedAddressVisible(true);
            var reason = candidate.AutoDetectHostFromRdp
                ? $"当前会话未报告可用的操作电脑 IPv4。请从 {info.ComputerName} 建立 RDP 会话，或手动指定地址。"
                : "此电脑已关闭 RDP 自动探测。请在高级设置中启用并保存，或手动指定地址。";
            throw new InvalidOperationException($"{reason}\n连接信息中的地址：{string.Join("、", info.Addresses)}");
        }
        if (fixedAddress.Length == 0 && !info.IncludesTarget(target.Url))
        {
            SetFixedAddressVisible(true);
            var reason = target.MappingKey is not null
                ? $"已有映射指向 {target.Url}，与复制的连接信息不同。"
                : $"当前 RDP 会话解析到 {target.Url}，与复制的连接信息不同。";
            throw new InvalidOperationException(
                $"{reason}\n请核对操作电脑，或手动指定地址。连接信息中的地址：{string.Join("、", info.Addresses)}");
        }

        if (fixedAddress.Length != 0 && target.MappingKey is { } key &&
            config.Targets.TryGetValue(key, out var previous) &&
            !string.Equals(previous, target.Url, StringComparison.OrdinalIgnoreCase) &&
            MessageBox.Show(this, $"将把固定地址「{key}」从 {previous} 更新为 {target.Url}。测试通过后保存。",
                "更新固定地址", MessageBoxButtons.OKCancel, MessageBoxIcon.Information) != DialogResult.OK)
        {
            return;
        }

        ShowConnectionResult($"正在测试 {info.ComputerName} · {target.Source}\n{target.Url}", Color.DimGray);
        var result = await _controller.TestConnectionAsync(target.Url, info.Token);
        if (IsDisposed) return;
        var summary = $"{target.Source} · {target.Url}";
        if (!result.Reachable)
        {
            if (result.HttpStatusCode is null)
            {
                SetFixedAddressVisible(true);
            }
            var addressHint = result.HttpStatusCode is null
                ? $"\n连接信息中的地址：{string.Join("、", info.Addresses)}"
                : string.Empty;
            ShowConnectionResult($"{summary}\n{result.Message}{addressHint}", Color.Firebrick);
            return;
        }

        SaveBridgeConfig(candidate);
        SetFixedAddressVisible(false);
        _txtFixedAddress.Clear();
        ShowConnectionResult($"已保存连接 · {summary}\n{result.Message}", Color.DarkGreen);
        await RefreshRuntimeStatusAsync();
    }

    private void SaveBridgeConfig(BridgeConfig config)
    {
        BridgeConfig.Save(_controller.ConfigPath, config);
        _controller.LoadOrDraftConfig();
        LoadConfigToControls();
        AppendLog($"配置已保存：{_controller.ConfigPath}");
    }

    private void SetFixedAddressVisible(bool visible)
    {
        _showFixedAddress = _txtFixedAddress.Visible = visible;
        _lnkFixedAddress.Text = visible ? "收起地址输入" : "手动指定地址";
        if (visible) _txtFixedAddress.Focus();
    }

    private void ShowConnectionResult(string message, Color color)
    {
        if (IsDisposed) return;
        _lblConnectionResult.Text = message;
        _lblConnectionResult.ForeColor = color;
        _lblConnectionResult.Visible = true;
    }

    private void CopyFirewallCommand()
    {
        if (Environment.ProcessPath is not { } exePath)
        {
            MessageBox.Show(this, "无法获取 AhkBridge 程序路径。", "复制防火墙命令", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return;
        }
        var port = _controller.BoundPort ?? _controller.CurrentConfig.Port;
        CopyTextToClipboard("& {\r\n" + BridgeServiceController.BuildFirewallAllowCommand(port, exePath) + "\r\n}", "已复制管理员 PowerShell 防火墙放行命令");
    }

    private void CopyTextToClipboard(string text, string logMessage)
    {
        if (string.IsNullOrEmpty(text)) return;
        Clipboard.SetText(text);
        AppendLog(logMessage);
    }

    private static void BrowseFolder(TextBox target, string description)
    {
        using var dialog = new FolderBrowserDialog { Description = description };
        if (Directory.Exists(target.Text))
        {
            dialog.SelectedPath = target.Text;
        }
        if (dialog.ShowDialog() == DialogResult.OK)
        {
            target.Text = dialog.SelectedPath;
        }
    }

    private void OnPanelClosing(object? sender, FormClosingEventArgs e)
    {
        if (!_allowExit && _hideOnClose && e.CloseReason == CloseReason.UserClosing)
        {
            e.Cancel = true;
            Hide();
            return;
        }
        PrepareForExit();
    }

    private static Label CreateStatusValueLabel() => new()
    {
        AutoSize = true,
        AutoEllipsis = true,
        Anchor = AnchorStyles.Left
    };

    private static void SetMaximumTextWidth(Control control, int width)
    {
        var maximumSize = new Size(Math.Max(1, width), 0);
        if (control.MaximumSize != maximumSize)
            control.MaximumSize = maximumSize;
    }

    private static void AddStatusRow(TableLayoutPanel grid, int row, string caption, Control valueControl, Font captionFont)
    {
        grid.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        grid.Controls.Add(new Label { Text = caption, AutoSize = true, Anchor = AnchorStyles.Top | AnchorStyles.Left, Font = captionFont, Margin = new Padding(3, 5, 12, 5) }, 0, row);
        grid.Controls.Add(valueControl, 1, row);
    }
}
