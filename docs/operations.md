# CapsFlow 安装与运维

## 部署

在 Windows 上使用 Git 检出独立仓库。源码部署通过 Git 提交号核对程序集，请勿直接在没有 Git 历史的下载压缩包内运行安装。需要 AutoHotkey v2 x64、Node.js 和 .NET 10 Windows 桌面开发环境。

### 首次安装

在仓库根目录运行。每台电脑只选一个角色，单机选 Host。先退出其他占用 CapsLock 的脚本。

```powershell
# 非标准安装位置可显式指定 AutoHotkey v2 解释器
$env:CAPSFLOW_AHK = "C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe"
npm run install:autohotkey -- -Role Host
# 在接受远程连接的另一台电脑使用下方命令
# npm run install:autohotkey -- -Role Remote
```

默认目录为 `%LOCALAPPDATA%\CapsFlow\Runtime`。新目录首次安装会复制解释器，创建角色文件、受管脚本、桥接文件及桌面面板快捷方式。可用 `-NoDesktopShortcut` 跳过快捷方式，`-SkipReload` 跳过脚本启动。单机无需连接配对或防火墙入站规则。开机启动由用户另行启用。

### 从 4.0 以前的版本升级

请按照下方旧版迁移步骤重新配置。旧的正向调度方式不适用于当前反向桥接。

### 从 4.0.3 迁移

1. 保留原运行目录和原自启项信息，记录角色与自定义路径。使用独立新目录，不复用旧目录或跨机器同步角色、密钥。
2. 在切换前先用 `-SkipReload -NoDesktopShortcut` 安装到新目录。对照示例迁入本地偏好，保留原始配置用于回退。独立版入口改为 `capsflow.ahk`，环境变量改用 `CAPSFLOW_` 前缀，运维热字串前缀改为 `cf`。
3. 正式切换时先退出旧脚本和旧监听器，禁用旧自启。启动独立版并重新配对。旧协议头保留用于过渡，旧配置可能指向不同入口，请勿直接覆盖新配置。
4. 验证普通输入、快捷键、锁屏恢复和 RDP 往返后再启用新自启。回退时先退出新版并禁用其自启，再恢复旧脚本与原自启。不要同时运行两个热键层。

### 已有安装更新

在对应版本的 Git 检出中执行 `npm run install:autohotkey`。角色从运行目录的 `role.txt` 读取。修改角色时需显式指定 `-Role` 及 `-AllowRoleChange`。桥接可能因更新而重启，避开工作会话。

如果更新提示 `assets\startup.wav` 正被占用，先查看部署输出，确认[自动回滚](#部署与失败恢复)成功。退出该安装的 AHK 脚本，待文件释放后重新执行 `npm run install:autohotkey`。无需删除 WAV 或个人配置。

### 面板快速部署

桌面快捷方式可打开已安装的面板。在部署与运维页指定独立仓库根目录及运行目录。也可设置 `CAPSFLOW_REPO` 指向仓库。仅使用可信的本地检出，面板会调用其中的 PowerShell 脚本。

### 分步部署与演练

```powershell
npm run check:autohotkey
npm run ahkbridge:publish
npm run deploy:autohotkey -- -Role Host -RequireBridge -DryRun
```

确认部署目标后再安装。只运行 deploy 不会自动执行 dotnet publish。可用 `CAPSFLOW_DEST` 自定义目录，或显式传入 `-DestinationDirectory`。不要将运行目录设为仓库或其父子目录。

### 核对程序版本

```powershell
.\bridge\publish\AhkBridge.exe --version
& "$env:LOCALAPPDATA\CapsFlow\Runtime\bridge\AhkBridge.exe" --version
```

第一条检查本地编译结果，第二条检查默认运行目录。当前监听服务需要另行检查面板连接状态。请勿公开包含路径或密钥的诊断输出。

## UI 行为、工效学与配置

把 [local.ini 示例](../config/examples/local.ini.example) 复制到运行目录并改名为 `local.ini`。直接运行源码时放在 `src` 下。使用 UTF-16 LE 或纯 ASCII 保存，重载脚本后生效。

数值开关使用 0 和 1。锁屏息屏默认开启，Shift+Backspace 删除功能默认关闭。应用路径支持绝对路径。

个人热字串可复制 [示例](../config/examples/local.example.ahk) 到运行目录并改名为 `local.ahk`。这是可执行代码，只使用自己信任的内容。重载后生效。

### 托盘图标与启动音

绿色小幽灵代表 AHK 脚本，黄色小幽灵代表 AhkBridge。只运行脚本时无需启动桥接。要确认监听是否正常，请在面板的「连接」页查看状态。[图标预览和原版启动音](../assets/source/README.md)

AHK 启动和重载时默认播放一次提示音。更新会保留 `local.ini`。按需修改对应分节下的设置，保存后重载脚本。

| 分节 | 设置 | 作用 |
| --- | --- | --- |
| `[UI]` | `StartupSoundEnabled=0` | 静音。改为 `1` 恢复播放 |
| `[UI]` | `EnableUIAccess=1` | 可选启用跨管理员窗口热键支持（需先在管理员 PowerShell 运行一次 `autohotkey:uiaccess:enable`） |
| `[Paths]` | `TrayIcon` | 填写 ICO 文件的绝对路径，仅更换 AHK 托盘图标 |
| `[Paths]` | `StartupSound` | 填写 WAV 文件的绝对路径，更换 AHK 启动音 |

### 跨管理员窗口支持（可选 UIAccess 模式）

默认部署采用纯用户目录模式（`EnableUIAccess=0`），无需管理员权限。若日常需要在管理员权限窗口（如提权运行的 Visual Studio、任务管理器、管理员终端）内继续使用 CapsLock 导航、短按 `Esc` 与窗口切换，可按需启用 Windows 官方 `UIAccess` 模式（**切勿直接“以管理员身份运行”AHK**，否则由快捷键唤起的编辑器与文件管理器会继承管理员权限，导致资源管理器无法向其拖拽文件）：

```powershell
# 1. 查看当前 UIAccess 状态（无需管理员）
npm run autohotkey:uiaccess

# 2. 启用 UIAccess（在【管理员 PowerShell】中执行一次）
npm run autohotkey:uiaccess:enable

# 3. 停用并彻底移除系统目录签名副本与本机根证书公钥（在【管理员 PowerShell】中执行）
npm run autohotkey:uiaccess:disable
```

- **安全与权限边界**：`enable` 会在 `%ProgramFiles%\CapsFlow\AutoHotkey_UIA.exe` 生成开启 `uiAccess="true"` 清单的解释器副本，使用一次性不可导出证书完成本地签名后**立即销毁私钥（`-DeleteKey`）**，仅在 `LocalMachine\Root` 保留公钥用于系统校验；随后通过桌面 `explorer.exe` 拉起实例（`TokenUIAccess=1` 且非管理员高完整性），子应用继续保持普通用户权限与正常拖拽。
- **日常更新与自动降级**：启用后，日常在普通终端运行 `npm run install:autohotkey` 或 `autohotkey:startup:enable` 会自动沿用 `UIAccess` 模式重载与配置自启；若受信任二进制缺失或签名失效，启动逻辑会自动告警并平滑回退至运行目录的普通 `AutoHotkey.exe`，不会阻断日常按键功能。
- **Host 桥接兼容**：操作电脑启用 `UIAccess` 后，主窗口已通过 `ChangeWindowMessageFilterEx` 仅对 `WM_COPYDATA` 放行 UIPI 过滤，无需提升 `AhkBridge.exe` 权限即可正常接收远程电脑的切窗指令。
- **信任边界（启用前请知悉）**：`AutoHotkey_UIA.exe` 是被本机信任的 UIAccess 解释器，它执行任意传入的 `.ahk` 脚本。同一用户下的任何程序都能用它运行脚本，并向管理员窗口注入键鼠输入，等同于绕过 UIPI。这与 AutoHotkey 官方安装器的 UI Access 选项风险相同。只在本机账户可信、不运行不可信脚本时启用。证书私钥签名后即销毁，不会被用来再签其他程序。`Enable` / `Disable` 只处理受保护目录下名为 `AutoHotkey_UIA.exe` 的文件，`Disable` 还会先核对清单确为 UIAccess 解释器才删除。

## 自启与卸载

`npm run autohotkey:startup` 查看状态，命令末尾加 `:enable` 或 `:disable` 控制当前用户自启。先退出脚本和面板，运行 `npm run uninstall:autohotkey` 查看清单，确认后使用 `npm run uninstall:autohotkey -- -Apply`。卸载将受管文件和匹配的快捷方式移至运行目录下的 `Backup`，保留解释器、历史备份、角色和个人配置。手动创建的网络规则需另行检查。归档中可能含私人信息。

## 部署与失败恢复

运行目录已有文件会按部署批次备份到 `Backup\capsflow`，部署失败时自动尝试回滚。若需主动回退，先退出当前实例，核对该批次 `manifest.json` 的目标和文件哈希，再从同批次 `files` 恢复原有文件。仅移走确认由该次安装新增的文件。保留本地配置和其余文件。重新执行语法检查后再启动。

## 远程桌面桥接

连接使用 HTTP 和共享密钥。仅限可信网络或受保护的隧道，勿将监听端口暴露到公网。连接信息包含密钥，操作后请清理剪贴板历史。

### 复制连接信息，粘贴并测试

首次接入时，在操作电脑的 `mstsc`「显示选项 → 本地资源」页启用「剪贴板」，键盘设为「仅在全屏模式下」。两台电脑均打开 AhkBridge 面板。

1. **操作电脑**打开「连接」页，点击 **「复制连接信息」**。首次点击会生成共享密钥并启动监听，默认端口为 `19847`。若未检测到匹配的防火墙规则，点击「放行局域网防火墙」并确认管理员提示。面板会复查并显示匹配规则的来源地址范围，跨机可达性以远程电脑的测试为准。
2. **远程电脑**在从这台操作电脑发起的 RDP 会话内打开面板，点击 **「粘贴并测试」**。面板会显示本次使用的地址，向操作电脑发送看板指令。鉴权和分发均通过后，配置会自动保存。请在操作电脑确认看板出现。

普通局域网从当前 RDP 会话自动探测操作电脑的 IPv4，并与连接信息核对。连接信息携带电脑名、端口、密钥和可用地址。自动探测通过时，地址不会写成固定映射。远程电脑按需发送指令，入站监听和防火墙放行在操作电脑处理。

```mermaid
flowchart LR
    Copy["操作电脑<br/>启动监听并复制连接信息"] -->|RDP 剪贴板| Paste["远程电脑<br/>粘贴并测试"]
    Paste --> Address{"确定操作电脑地址"}
    Address -->|普通局域网| WTS["读取当前 RDP 会话"]
    Address -->|跨网段或自动探测失败| Manual["手动指定地址"]
    WTS --> Test["测试看板调度"]
    Manual --> Test
    Test -->|鉴权与分发通过| Save["保存连接"]
```

### 手动指定地址与排查

- **Tailscale、跨网段或取不到会话地址**：在远程电脑点「手动指定地址」，填操作电脑的 IP、可解析的电脑名或桥接 URL，再点「粘贴并测试」。操作电脑的防火墙需允许对应远程地址；面板的「放行局域网防火墙」仅创建本地子网规则。
- **粘贴后提示内容无效**：在操作电脑重新复制，并检查 `mstsc` 的剪贴板重定向。已有策略禁止重定向时，可通过受信渠道传递连接信息，复制到远程电脑的本地剪贴板再测试。连接信息含密钥，请勿发到公开渠道。
- **已有固定地址**：原 `[Targets]` 映射继续优先。需回到纯自动探测时，可在「高级设置」删除覆盖当前会话的固定映射并保存。测试失败时，原配置保留。
- **「粘贴并测试」通过但没有看板**：测试确认指令交给了操作电脑的 AHK。请确认操作电脑有活动的 `mstsc` 会话，再观察看板是否获得焦点。

`npm run bridge:info` 和 `npm run bridge:pair` 默认从已部署的操作电脑复制同格式的连接信息。先在面板启动监听。需要显式指定目标或仅检查连通性时，直接调用 `scripts/pair-bridge.ps1`，它支持 `-Mode RemoteSetup` 和 `-Mode Test`。

### 测试当前连接

两端更新到 4.0.1 或更高版本后，可用已保存的配置复测。

1. 在操作电脑的「连接」页确认 HTTP 正在监听，且本地 AHK 显示「运行中」。
2. 在远程电脑的 RDP 会话中打开「连接」页，点「测试当前连接」。面板会显示实际地址、来源和检查结果。已保存的固定映射优先，普通局域网可从当前 RDP 会话自动探测。
3. 看到「连接正常」即表示网络、鉴权和操作电脑的 AHK 接收均通过。复测只读已保存的配置，操作电脑保持当前窗口焦点。实际切窗效果可继续做[全屏验收](#全屏验收)。

| 面板结果 | 下一步 |
| --- | --- |
| 配置检查失败 | 按提示首次接入，或在「高级设置」修正、启用并保存配置。 |
| 地址探测失败 | 确认当前 RDP 会话来自操作电脑。跨网段时检查已保存的固定地址。 |
| 网络连通失败 | 核对显示的地址和端口。检查操作电脑是否监听、两台电脑能否互通，以及入站规则的来源范围。 |
| 密钥鉴权失败（HTTP 401） | 在操作电脑重新复制连接信息，在远程电脑点击「粘贴并测试」。 |
| AHK 接收失败（HTTP 503） | 在操作电脑确认 AHK 正在运行，且已随 AhkBridge 一起更新并重载。 |
| 桥接接口校验失败（HTTP 400）或桥接响应校验失败 | 核对目标地址、端口和两台电脑的面板版本。 |

### 全屏验收

两台电脑分别更新到 4.0.3 后，每次切换完成都要松开 CapsLock，再单按 E、Tab 和导航字母，确认它们由当前应用接收。执行步骤与实测范围见[自审与验收清单](review-and-acceptance.md#403-功能层失效与恢复)。

- `CapsLock + E` 在远程电脑唤起 Sublime Text，`CapsLock + D` 唤起 Codex。
- 在远程电脑打开记事本，按 `CapsLock + ~`（Esc 下方的键，无需 Shift）切换大写，再按一次恢复小写。 [大小写切换修复与实测](review-and-acceptance.md#全屏-rdp-大小写切换)
- `CapsLock + Tab` 激活操作电脑上的应用，保留 RDP 窗口状态和鼠标位置。没有可激活的可见应用时，可还原本地最小化的应用。再次按键可返回原 RDP 会话，成功时在目标屏显示提示。`CapsLock + X` 用于最小化／恢复。按 `CapsLock + 0` 可在「远程桌面」分类查看键位。 [焦点往返实测记录](review-and-acceptance.md#全屏-rdp-焦点往返)
- `Shift + CapsLock + X` 在操作电脑打开看板。连接两台以上远程电脑时，验证 `Ctrl + CapsLock + Tab` 正向轮转和 `Ctrl + Shift + CapsLock + Tab` 反向轮转。也可用 `Alt + CapsLock + X` 全部最小化。桥接不可达时可按 `Ctrl + Alt + Pause` 退出全屏。
