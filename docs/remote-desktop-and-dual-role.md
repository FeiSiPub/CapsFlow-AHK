# CapsFlow 远程桌面穿梭与双角色协同

> 归档路径：`./docs/remote-desktop-and-dual-role.md`
> 涉及模块：`config.ahk`, `modules/applications.ahk`, `modules/common-hotkeys.ahk`, `modules/ui.ahk`, `modules/visual-studio.ahk`, `scripts/deploy.ps1`, `bridge/AhkBridge/`
> 部署入口见[使用说明](operations.md#部署)。

---

## 1. 背景与核心问题域

在典型的工程师工作站场景中，开发者常态化维护两类核心计算环境：
1. **操作电脑**发起 RDP 连接，负责本机应用、多屏管理及远程桌面窗口调度。
2. **远程电脑**接受 RDP 连接，可用于日常开发、测试和构建，在会话内就地处理应用热键。

在此工作流下，存在三大关键工效学断裂点（Ergonomic Friction Points）：

```mermaid
flowchart LR
    A["多机器 RDP 混杂<br/>任务栏无法区分/切屏慢"] --> D["三大痛点"]
    B["全屏 RDP 无法逃逸<br/>鼠标找顶部悬浮条费时"] --> D
    C["常用工具切换割裂<br/>在 RDP 内按键会切本地或冲突"] --> D
    D --> E["双角色自适应协同体系"]
```

1. **多会话切换迟滞**：同时连入多台机器时，Windows 任务栏图标混杂重叠，无法通过键盘快速区分与直达。
2. **全屏沉浸下的逃逸壁垒**：RDP 进入全屏后接管全部基础快捷键，开发者需要移动鼠标至屏幕顶端等待悬浮条滑出，再点击最小化，极度破坏编码心流。
3. **两端 AHK 冲突与割裂**：
   - 若两端运行相同脚本，在 RDP 内触发应用快捷键（如切换 Codex、Antigravity），可能错误唤起操作电脑的本地应用；
   - 若两端维护不同分支脚本，极易导致代码分叉、更新不同步及文本导航手感割裂。

用户针对该架构提出了清晰的心智模型底线：
> **“常用的应用切换，本地归本地，远程归远程，但是远程桌面相关的切换是要明细区分角色的；人的思维是在主机中的，即使焦点进入了远程桌面，也希望能方便地将焦点在宿主和主机中进行切换。”**

---

## 2. 架构设计与角色模型

为彻底解决上述问题，本系统摒弃“多脚本分支”维护方案，采用**单一代码库 + 角色自适应驱动（Single Codebase, Role-Driven Adaptation）**架构。

### 2.1 角色判定与三级降级机制

运行时角色由 `config.ahk` 读取并缓存。操作电脑对应配置值 `Host`，远程电脑对应 `Remote`。

```mermaid
flowchart TD
    Start["获取机器角色 GetMachineRole()"] --> CacheCheck{"内存缓存是否存在？"}
    CacheCheck -- 是 --> ReturnCache["直接返回缓存结果 (Zero IO)"]
    CacheCheck -- 否 --> FileCheck{"运行目录是否存在 role.txt？"}
    FileCheck -- 是 --> ReadFile["读取并解析 role.txt<br/>(Host / Remote)"]
    FileCheck -- 否 --> EnvCheck{"系统环境变量 CAPSFLOW_ROLE？"}
    EnvCheck -- 是 --> ReadEnv["使用环境变量指定角色"]
    EnvCheck -- 否 --> Fallback["默认操作电脑（Host）"]
    ReadFile --> CacheSet["写入 static 缓存"]
    ReadEnv --> CacheSet
    Fallback --> CacheSet
    CacheSet --> End["生效对应行为画像"]
```

### 2.2 全屏按键与远程桌面调度

在 `mstsc.exe` 将键盘设为「仅在全屏模式下」时，全屏会话中的应用和编辑热键在远程电脑就地处理。涉及 `mstsc` 窗口的调度动作交给操作电脑。

从 4.0.3 起，`DispatchRemoteDesktopAction` 在本地切窗或向操作电脑发送调度请求前取消旧按压。接收端对有效调度同样处理，连接探测不改变按键状态。手动进入、离开或更换 mstsc 会话窗口时，功能层也会检查窗口变化。详见[松键丢失与恢复](capslock-layer-recovery.md)。

```mermaid
flowchart TB
    User["开发者物理键盘"] --> MstscMode{"mstsc 当前处于<br/>全屏焦距内吗？"}

    MstscMode -- "是" --> DevHook["远程电脑 AHK"]
    DevHook -- "D / E / A / T / B / Q<br/>codex.ahk / VS / I/J/K/L" --> DevNative["远程电脑就地执行"]
    DevHook -- "X / Alt+X / Shift+X / Tab" --> ReversePost["WinHttp POST /command"]
    ReversePost -->|Bearer Token| HostBridge["操作电脑 AhkBridge.exe"]
    HostBridge -->|Win32 WM_COPYDATA| HostDispatcher["操作电脑 capsflow.ahk"]

    MstscMode -- "否" --> HostHook["操作电脑 AHK"]
    HostHook -- "D / E / A / T / B / Q / IJKL" --> HostNative["操作电脑的本地应用"]
    HostHook -- "X / Alt+X / Shift+X / Tab" --> HostDispatcher

    HostDispatcher --> RdpControl["ToggleRemoteDesktop / CycleRemoteDesktop<br/>MinimizeAll / ShowRemoteDesktopSwitcher"]
```

按键分工和显示名称见 [快捷键清单](shortcuts.md#操作电脑与远程电脑协同)。

---

## 3. 远程桌面最小化与恢复 (`CapsLock + X`) 机制

`CapsLock + X` 最小化或恢复 RDP 窗口。只切换焦点时使用 `CapsLock + Tab`。

```mermaid
sequenceDiagram
    autonumber
    actor User as 用户
    participant RemoteAHK as 远程电脑 AHK
    participant Bridge as 操作电脑 AhkBridge.exe
    participant HostAHK as 操作电脑 AHK
    participant HostOS as 操作电脑窗口管理器 / mstsc

    Note over User, HostOS: 焦点在操作电脑桌面
    User->>HostAHK: 按下 CapsLock + X
    HostAHK->>HostAHK: 检测 IsRemoteDesktopActive() -> False
    HostAHK->>HostOS: WinRestore() + WinActivate(最近 mstsc 窗体)
    HostOS-->>User: 切入全屏 RDP 会话

    Note over User, HostOS: 焦点在远程电脑，准备返回操作电脑
    User->>RemoteAHK: 按下 CapsLock + X (mstsc 全屏键盘直通)
    RemoteAHK->>RemoteAHK: IsRemoteRole() -> 发送反向动作 "rdp-toggle"
    RemoteAHK->>Bridge: WinHttp POST /command (Bearer Token)
    Bridge->>HostAHK: 校验白名单后经 Win32 WM_COPYDATA 投递 "rdp-toggle"
    HostAHK->>HostAHK: ToggleRemoteDesktop() 识别前景为 mstsc
    HostAHK->>HostOS: WinMinimize(activeHwnd) + Sleep(40)
    HostOS-->>User: 全屏 RDP 收起，焦点回到操作电脑
```

### 核心实现细节 (`applications.ahk:ToggleRemoteDesktop`)
- 当操作电脑的活动窗口为 `TscShellContainerClass` 时，调用 `WinMinimize(activeHwnd)`，等候 `40ms` 后按当前工作区显示通知。
- 当焦点在操作电脑桌面且存在活动 RDP 窗口时，还原并激活 `mstsc`。
- 当未运行任何 RDP 连接时，智能启动系统的 `mstsc.exe`。

---

## 4. 远程桌面多机轮转与可视化看板系统

针对连接 2 台及以上远程服务器的高级场景，系统提供两级调度：

### 4.1 会话过滤与精准识别原理

Windows 系统中 `mstsc.exe` 存在两类窗体：
1. **配置/启动对话框**：窗口类名为 `#32770`（包含未连接前的“远程桌面连接”设置面板）。
2. **活动连接会话窗体**：窗口类名为 `TscShellContainerClass`。

系统通过 Windows API `WinGetList("ahk_class TscShellContainerClass")` 进行精准过滤，杜绝将配置窗口误判为活动连接。同时，通过正则表达式解析窗口标题提取目标主机标识：
```autohotkey
; 从形如 "192.168.1.100 - 远程桌面连接" 或 "DevServer - Remote Desktop Connection" 中提取主机名
if RegExMatch(title, "O)^(.+?)\s*-\s*(?:远程桌面连接|Remote Desktop Connection)", &match) {
    return match[1]
}
```

### 4.2 往返和多机轮转

- `CapsLock + Tab` 使用 `rdp-focus-toggle`。操作电脑激活可用的本地窗口并记住刚才的 RDP 会话。再次按键时激活该会话。
- `CapsLock + X` 使用 `rdp-toggle`，保留最小化和恢复行为。
- `Ctrl + CapsLock + Tab` 按稳定窗口顺序切换下一条会话，加 `Shift` 切换上一条。
- **轻量提示与自愈**：切屏时自动弹出平滑 HUD 通知，指示当前切入的机器序号与主机名称（如 `远程桌面穿梭 (2/3) ▶: 192.168.1.120`）。

### 4.3 方案3 可视化看板 (OSD Switcher)

按 `Shift + CapsLock + X` 可呼出沉浸式多机穿梭看板：
- **现代化视觉**：自动读取 `GetUiTheme()`，匹配深色/浅色工作区主题，并计算屏幕居中位置。
- **键盘极速直达**：
  - 数字键 `1`~`9`：主键盘或小键盘按下瞬间，直接激活对应序号的远程机器，看板秒级自动收起；
  - `Enter` 或双击：激活当前选中项；
  - `M` 键：一键将所有远程桌面全部最小化，瞬间清空桌面干扰；
  - `Esc` 键：随时关闭看板。
- **无活动会话**：显示通知，提示用 `CapsLock + X` 启动 `mstsc.exe`。

---

## 5. 反向 RDP 调度桥接

操作电脑监听 HTTP，接收远程电脑的焦点切换、窗口轮转等调度动作。远程电脑的应用热键由本机 AHK 处理。两端使用各自运行目录下的 `remote-bridge.ini`。

```mermaid
sequenceDiagram
    participant Remote as 远程电脑
    participant Session as 当前 RDP 会话
    participant Bridge as 操作电脑 AhkBridge
    participant Ahk as 操作电脑 AHK
    Note over Remote,Bridge: 操作电脑复制连接信息，远程电脑粘贴并测试
    Remote->>Session: 读取客户端电脑名和 IPv4
    Session-->>Remote: 返回会话信息
    Remote->>Remote: 解析实际目标
    Remote->>Bridge: POST /command，Bearer Token，rdp-switcher
    Bridge->>Ahk: 鉴权与白名单检查后，通过 WM_COPYDATA 投递
    Ahk-->>Bridge: 确认接收
    Bridge-->>Remote: HTTP 200
    Remote->>Remote: 原子保存连接设置
```

### 5.1 地址查找顺序

远程电脑先按 `[Targets]` 中的 `Host`、`Default`、当前 RDP 客户端电脑名查找显式映射。三者均未匹配时，若 `AutoDetectHostFromRdp=true`，通过 `WTSQuerySessionInformationW(WTSClientAddress)` 读取 RDP 客户端报告的 IPv4，并使用 `DefaultTargetPort`。如果启用了 `AllowDirectHostFallback`，还可按 RDP 客户端电脑名连接。选定目标后，请求失败会显示出错位置。

面板「粘贴并测试」用相同的地址顺序验证看板调度，测试通过才保存密钥和默认目标端口。手动指定地址时，优先更新已有的全局映射，否则以当前 RDP 客户端电脑名写入映射。读不到电脑名时使用 `Host`。其他映射保持原有含义。

### 5.2 监听和故障定位

- 操作电脑首次复制连接信息时初始化密钥并启动监听。面板可为本地子网创建入站允许规则。跨网段使用时，操作电脑需允许来自对应远程地址的连接。
- `GET /health` 检测监听可达性，并报告 `ahkRunning`。`POST /command` 返回 `401` 表示密钥不匹配，`503` 表示未能将动作交给 AHK。`200` 对应指令已被接收。看板前置与焦点由双机实测确认。
- 远程电脑的「测试当前连接」按已保存的配置解析目标，通过 `POST /command` 发送 `ahk-probe`。请求经过同样的密钥验证和 `WM_COPYDATA` 投递。操作电脑的 AHK 直接确认接收并保持当前窗口状态。面板按地址、网络、鉴权和 AHK 接收提示失败环节。[复测结果与排查步骤](operations.md#测试当前连接)
- 连接信息包含密钥。局域网默认使用 HTTP，适用于受信网络。双机接入步骤和全屏验收见 [远程桌面桥接](operations.md#远程桌面桥接)。

---


## 6. 历史冲突清理与键位纯化

在演化过程中，进行了两次关键的键位瘦身与纯化：

1. **彻底清理 Visual Studio (`devenv.exe`) 遗留映射**：
   - 历史版本中 `modules/visual-studio.ahk` 内注册了 `CapsLock & d::`（F12 查看定义）与 `Alt + CapsLock + D`。
   - 用户明确指示：“VS 已经很少打开，所有 VS 冲突脚本可以去掉”。
   - 移除 VS 的头文件与源文件切换绑定，确保 `CapsLock + X` 在 VS 内也能最小化或恢复远程桌面。
2. **释放 Tab 别名，纯化 Antigravity 语义**：
   - 早期版本将 `Tab` / `Alt+Tab` 作为 Antigravity 的备选别名。
   - `CapsLock + Tab` 现用于操作电脑与远程桌面往返，按住 Ctrl 时轮转。
   - Antigravity 统一使用正统唯一的 **`CapsLock + A`**（`A` = Antigravity），按键语义边界清晰，消除记忆负担。

---

## 7. 部署规范与运维指南

### 7.1 本地与远端部署命令

两台电脑各自在本机仓库执行 `npm run install:autohotkey` 更新。安装脚本读取本机角色，按顺序完成发布、受管文件同步和 AHK 重载，并保留桥接配置。[已有安装更新](operations.md#已有安装更新)

面板和托盘的正式部署复用安装脚本。分步部署和演练从当前检出读取发布产物，并在覆盖前核对版本和 Git 提交。[面板快速部署](operations.md#面板快速部署) · [分步部署与演练](operations.md#分步部署与演练)

### 7.2 自动化测试与质量守恒

修改 AHK 脚本或桥接逻辑时，使用 `npm run ahkbridge:test` 与 `tests/verify-autohotkey.ps1 -SkipUi` 验证以下行为。
1. **PASS 1**：完整入口从仓库外通过语法检查，函数模块不注册全局热键。
2. **PASS 2** 检查通用和应用专属映射共用 CapsLock 按压判断，应用专属变体先于通用变体加载。快捷键回归覆盖钩子状态残留、跨会话取消、Esc 计时、修饰键分派、应用身份和单次动作。`rdp-*` 反向动作与操作电脑分发逐一对齐。
3. **PASS 3**：双角色判定（含 `role.txt` 换行清理）、`Hwnd` 稳定排序与 3+ 台 RDP 循环索引、`remote-bridge.ini` 地址解析及 IPv4、IPv6 格式化。
4. **PASS 4~11**：覆盖环境变量与 `role.txt` 持久化、DryRun、路径空格兼容、哈希跳过、错误拦截、路径联接防护、故障自动回滚、单实例保证与进程监控。
5. **AhkBridge 单元测试**：覆盖剪贴板格式、自动探测和手动映射、INI 解析、HTTP 鉴权与分发结果、部署目录定位和 CLI 参数。

### 7.3 实例启动与常驻机制 (Windows Job Object 隔离与排坑)

在将 AHK 实例投入日常使用时，需注意 Windows 会话与作业对象的生命周期：

1. **交互式桌面运行（推荐日常启动）**：
   - 双击 `shell:startup\CapsFlow.lnk`（开机自启动快捷方式）或直接双击运行 `%LOCALAPPDATA%\CapsFlow\Runtime\capsflow.ahk`。
   - 由 Windows Shell（`explorer.exe`）拉起，属于交互式桌面外壳根进程，永久平稳常驻。
2. **CLI 运维与自启动管理**：
   - 通过 `npm run autohotkey:startup:enable` 创建开机自启动项并自动拉起实例；
   - 通过 `npm run autohotkey:startup` 查看当前常驻 PID 与快捷方式状态。
3. **终端 Job Object 排坑说明**：
   - 若在非交互式命令行工具或自动化 Agent 的子终端中通过临时脚本拉起 AHK，该进程默认隶属于终端的作业对象（Job Object）。
   - 一旦终端命令结束退出，系统可能连带清理整棵作业树（`JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`），导致外部观察到“刚启动后又退出”的现象。
   - 这并非 AHK 脚本存在语法错误或运行时崩溃（可通过 `validate.ps1` 检验）；日常在 Windows 桌面双击启动或自启即可完全免疫该问题。
