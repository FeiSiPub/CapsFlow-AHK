# CapsFlow 自审与验收基线

> 归档路径：`./docs/review-and-acceptance.md`
> 当前键位基线见 [4.1.1 快捷键清单](shortcuts.md)。历史实测记录按版本保留。
>
> 源码位置：`CapsFlow-AHK`

---

## 1. 交付范围与生产基线

| 维度 | 生产交付基线 | 关键约束与设计考量 |
| :--- | :--- | :--- |
| **源码管理** | CapsFlow 仓库 `./` | 唯一源码维护来源，按模块组织源码、配置、资源、帮助条目、部署与隔离回归 |
| **日常运行** | 两台电脑分别设置运行目录，例如 `%LOCALAPPDATA%\CapsFlow\Runtime`（`CAPSFLOW_DEST`） | 各自维护 `role.txt` 和 `remote-bridge.ini` |
| **双角色协同** | **操作电脑**调度本机 RDP 窗口，**远程电脑**在全屏会话处理热键 | 角色读取自 `role.txt` 或环境变量 |
| **应用与上下文入口** | `D` / `E` / `A` / `T` / `B` / `Q`、`codex.ahk`、`visual-studio.ahk` | 在当前电脑处理 |
| **远程桌面反向调度** | `CapsLock + X`、轮转、切回和看板 | 远程电脑通过桥接向操作电脑发送调度请求 |
| **界面** | `CapsLock + 0` 双栏帮助和 AhkBridge 面板 | 首次接入用「复制连接信息」「粘贴并测试」。已有配置用「测试当前连接」。监听与地址映射在「高级设置」调整 |
| **质量底线** | AhkBridge 单测和 AHK 核心回归 | 双机全屏体验另做实机验收 |

---

### 全屏 RDP 大小写切换

旧版以反引号字符注册组合键，匹配依赖当前键盘布局。同一个物理键在 RDP 两端的布局不同时，可能无法匹配。旧版的 `AlwaysOn` / `AlwaysOff` 也会让 AHK 持续强制锁定状态，干预 Windows 会话后续同步。此次同时修正这两处。 [AutoHotkey 锁定状态文档](https://www.autohotkey.com/docs/v2/lib/SetNumScrollCapsLockState.htm)

AhkBridge `1.0.3` 随部署同步的 AHK 脚本通过扫描码 `sc029` 识别 Esc 下方的反引号／波浪号物理键，并等待同一键释放。按下时读取并切换当前 Windows 会话的锁定状态。Alt 组合仍用于切换按键提示，切回操作电脑仍由 `CapsLock + X` 的桥接路径处理。

2026-11-14 在 Nuc11 全屏 RDP 中实测通过 `CapsLock + ~` 大小写切换。该实测记录覆盖大小写组合键。AHK 核心回归另行核对扫描码和锁定状态设置。

### 全屏 RDP 焦点往返

2026-11-16，用户确认 AhkBridge `1.0.5` 的双机 `CapsLock + Tab` 焦点往返测试通过。该键通过 `rdp-focus-toggle` 切换前台窗口，切回操作电脑时保持 RDP 窗口状态。`CapsLock + X` 使用 `rdp-toggle` 执行最小化和恢复。

#### 1.0.7 焦点切换验收

2026-11-16，用户确认下列行为符合预期。实际双屏复测待完成。

| 场景 | 预期 |
| --- | --- |
| 操作电脑有可见应用 | 优先激活先前的本地应用。无效时按窗口顺序选择其他可见应用 |
| 可见应用均无法激活 | 优先尝试还原先前的本地应用，再尝试其他符合条件的最小化应用 |
| 没有可用应用 | 保留当前焦点并提示原因，任务栏和桌面外壳不参与应用选取 |
| 双屏焦点往返 | 确认目标成为前台后，在目标屏显示约 1.2 秒的非激活提示。鼠标保留原位，悬停滚动继续遵循 Windows 设置 |
| 远程切出指令延迟，操作电脑已在本地窗口 | 忽略该指令，避免再次切回 RDP |

#### 3.0.0 版本统一

2026-11-16，按照单一真实源原则，将 AhkBridge、AHK 脚本本体、托盘提示及启动卡片统一对齐为 `v3.0.0`，终结 `v2.4`/`v2.5` 历史残留。通过 `GetCapsLockPlusVersion()` 与 `AhkBridge.csproj` 同步版本标识。

待双机复测双屏和单屏的前台焦点、可见和最小化应用的选择、无可用应用时的提示，以及 `CapsLock + X` 的最小化／恢复。桥接响应只确认指令已接收。若切出指令到达时另一条 RDP 会话已在前台，当前协议无法区分该指令属于哪条会话，需要另行设计会话标识。

#### 4.0.0 远程电脑角色命名

远程电脑的持久化角色统一为 `Remote`，部署入口为 `npm run deploy:autohotkey:remote`。维护脚本遇到无法识别的角色时要求显式选择，避免将已安装的远程电脑部署成操作电脑。 [旧安装升级步骤](operations.md#从-40-以前的版本升级)

#### 4.0.1 部署校验与连接复测

面板和托盘的正式部署复用一键安装。分步部署在覆盖目标前核对程序集的版本与 Git 提交，两者须与当前检出一致。回环测试覆盖连接成功、找不到地址、网络失败、密钥不匹配及 AHK 未运行。双机验收时先核对实际安装版本，再在远程电脑执行「测试当前连接」，通过后实测全屏 `CapsLock + Tab` 和 `CapsLock + X`。[核对程序版本](operations.md#核对程序版本) · [双机复测](operations.md#测试当前连接)

### 4.0.2 键位与修饰键复测

2026-11-21，CapsLock 功能层改为根据物理按下状态启用。单击 Escape 依据真实按下和释放事件计算时长。应用专属映射先于通用映射加载，Codex 和 VS 按进程身份判断上下文。下面是本轮手工复测项，双机及应用交互结果待确认。

自动化验证已通过入口语法校验、37 项 AhkBridge 测试、11 项 AHK 核心回归，以及其中集成的 119 条快捷键行为断言。行为夹具执行实际处理函数，并用记录桩替代按键发送和窗口身份，覆盖 Esc 状态、修饰键分支、应用变体优先级、Ditto 范围与焦点菜单输出。真实物理按键时序及全屏 RDP 需按下表复测。

| 场景 | 操作与预期 |
| --- | --- |
| CapsLock 单击与长按 | 短按少于 350ms 且未组合时发送一次 Escape；长按再释放时保持当前界面。组合键释放后继续输入正常。 |
| 通用导航与选区 | 在编辑器按 CapsLock+I/J/K/L/O/P 导航，叠加 Shift 选择，叠加 Ctrl+Shift 按词、段或文档边界选择。Alt+I/J/K/L 的兼容选区可用。 |
| Codex 的 O/P | 纯 Alt+CapsLock+O/P 打开项目选择器或切换置顶；附加 Shift 或 Ctrl 时优先执行 Home/End 导航或选区。 |
| 当前焦点上下文菜单 | 鼠标停在另一窗口时按 CapsLock+Enter，菜单应由当前焦点控件响应。 |
| Shift+Backspace | 默认交给应用原生处理。启用 EnableShiftBackspaceDelete 后，Shift+Backspace 发送 Delete。CapsLock+Backspace 继续发送 Delete。 |
| Codex 会话动作 | Ctrl+CapsLock+X 归档，Ctrl+CapsLock+W 关闭其他标签。Ctrl 为唯一附加修饰键，按住 X/W 只执行一次。CapsLock+X 切换远程桌面，CapsLock+W 保持标签。 |
| VS 停止调试 | 在调试窗口用 Ctrl+CapsLock+F4 停止。按住 F4 只执行一次。旧 CapsLock+F4 消费组合键并保持调试。中键短按发送原生点击，长按超过 400ms 设置下一条语句。 |
| 应用上下文 | 普通 ChatGPT 和标题含 Visual Studio 的其他应用保持各自输入。官方 Codex 包窗口和 devenv.exe 分别启用专属映射。 |
| Ditto 适用范围 | Ditto 运行时，在资源管理器、Everything 或 Total Commander 按 Ctrl+Esc 下方物理键可调用已配置的 Ditto 热键。编辑器按相同组合由自身处理。 |
| 全屏 RDP | 测试当前连接通过后，在远程电脑按 CapsLock+sc029 切换大小写，再测试 CapsLock+Tab 焦点往返、CapsLock+X 最小化/恢复、Ctrl+CapsLock+Tab 轮转和 Shift 反向。 |
| 帮助入口 | CapsLock+0 或 CapsLock+) 打开帮助，当前分类逻辑与既有使用方式一致。 |

键位对照与配置说明见[快捷键清单](shortcuts.md)和[模块说明](operations.md#ui-行为工效学与配置)。

### 4.0.3 功能层失效与恢复

2026-12-15，修复普通 E 误触发 Sublime Text。故障模拟用例先在旧逻辑上失败，修复后通过。[现场证据、状态流程与防复发规则](capslock-layer-recovery.md)

| 验证范围 | 结果 |
| --- | --- |
| 本机物理键盘 | 用户确认单按 E 正常输入，只有 CapsLock + E 切换 Sublime Text |
| 快捷键隔离回归 | Host、Remote 各 179 条断言通过。覆盖单按 E 连续 6 次后按 Tab、两种状态不一致、迟到的 Up、空闲超时、导航续时、六种 RDP 调度、会话变更和再次按下 |
| 定时器补充检查 | 使用真实 AutoHotkey 定时器与模拟的 CapsLock 状态，验证钩子已松开、超时、取消后短按恢复。未向用户窗口发送按键 |
| 交付检查 | 入口语法检查、11 项 AHK 核心回归和 37 项 AhkBridge 测试通过。Host 运行目录的 13 项脚本与资源、5 项桥接文件逐一校验。角色与配对配置不变，`/health` 指向唯一目标 AHK 实例 |
| 版本依据 | 4.0.3 的历史现场验收记录，独立版需要另行验收 |
| 双机实测 | 本轮只部署了本机 Host。Remote 角色经过隔离测试，尚未在两台电脑上实测全屏切换或重连 |

双机验收时，两端更新后分别测试以下路径。每次切换后先松开所有键，在空白输入区单按 E、Tab、I/J/K/L，再重新按下 CapsLock 使用组合键。

1. 用 CapsLock + Tab 往返，用 CapsLock + X 最小化和恢复。分别在焦点转移前、后松开 CapsLock。原键应交给应用，取消的按压不补发 Esc。
2. 用 Ctrl + CapsLock + Tab 和附加 Shift 的反向组合轮转。用鼠标切换 mstsc 窗口。每次重新按下 CapsLock 后都能正常操作。
3. 在按压中断开并重新连接远程会话，或锁屏再解锁。即使关闭锁屏息屏设置，旧按压也应失效。
4. 在任一电脑上长按导航键超过 5 秒，检查光标持续移动。松开后输入字母，确认没有额外 Esc、切窗或导航。

### 4.1.1 托盘图标与启动音

2026-12-17，本机 Host 部署提交 `38406ca` 后重启 AHK 和 AhkBridge。用户确认绿色 AHK 图标、黄色 AhkBridge 图标和原版启动音均符合预期。[素材与预览](../assets/source/README.md)

| 范围 | 验收结果 |
| --- | --- |
| 素材 | 两套图标各含 11 种尺寸。黄色 16×16 图标逐像素匹配原图，启动音与 StarGate 原文件的 SHA-256 一致 |
| 本机部署 | 14 项脚本及资源、5 项桥接文件的哈希均匹配。角色、个人设置和配对配置保持不变 |
| 运行状态 | 仅有一个目标 AHK 实例。AhkBridge 监听 19847，`/health` 返回的脚本进程号与该实例一致 |
| 隔离测试 | 37 项 AhkBridge 测试、11 项 AHK 核心回归及临时安装、升级和卸载验证通过。Host、Remote 各通过 281 条热键断言 |

本次实机验收限于本机 Host。双机全屏切换与重连仍需[单独复测](operations.md#全屏验收)。

## 2. 自动化回归测试套件

在仓库根目录运行 `npm test` 可执行下列全部检查，也可以单独运行其中一项。

```powershell
npm run assets                         # 两套图标与原版启动音校验
npm run check:autohotkey              # 语法与文件完整性校验
npm run ahkbridge:test                # AhkBridge .NET 单元测试
powershell -NoProfile -ExecutionPolicy Bypass -File tests/verify-autohotkey.ps1 -SkipUi    # 11 项 AHK 核心回归检查
```

| 测试编号 | 核心断言内容 | 安全与架构意义 |
| :---: | :--- | :--- |
| **PASS 1** | 完整入口从仓库外通过语法检查，函数模块不注册热键 | 验证 `core`、`ui`、`applications` 等函数模块纯洁性，杜绝加载期副作用 |
| **PASS 2** | CapsLock 按压与钩子双重校验、应用上下文优先和反向 `rdp-*` 分发对齐 | 验证残留状态下的原键放行、按压恢复和桥接动作完整性 |
| **PASS 3** | 播放静音 WAV 后在同一进程内覆盖文件，检查双角色判定、HWND 排序、轮转和桥接规则 | 检测播放结束后残留的文件锁，验证角色、轮转、地址格式和静默复测回执 |
| **PASS 4** | `CAPSFLOW_DEST`、`CAPSFLOW_ROLE` 与无 BOM `role.txt` 持久化 | 验证配置隔离、显式角色更新和桥接配置保留 |
| **PASS 5** | DryRun 不写目标，也不创建不存在的目标目录 | 验证试运行安全边界，杜绝脏文件写入 |
| **PASS 6** | 含空格路径部署完整包，旧入口名称、备份和无关文件均正确 | 保证复杂 Windows 路径下的部署与备份一致性 |
| **PASS 7** | 重复部署跳过未变且被占用的资源 | 避免部署时对正被常驻实例占用的音频、图标等静态资产产生写锁冲突 |
| **PASS 8** | 缺失依赖或语法错误时返回失败，运行目录不写入 | 严格阻断错误代码流入生产运行环境 |
| **PASS 9** | 拒绝磁盘根目录、源码目录、目标及祖先目录联接 (Junction/Symlink) | 防范目录穿透与危险路径覆写 |
| **PASS 10** | 复制中途失败后恢复原文件，移除本次新增文件 | 事务级文件写入与原子回退机制 |
| **PASS 11** | 重载失败后恢复旧入口并重新启动旧实例，不挂载正式热键 | 保障生产实例的高可用与平滑故障自愈 |

---

## 3. 核心功能验收归档

### 3.1 全屏与沉浸视界重构 (`CapsLock + Q`)
- **前台环境智能分流**：
  - **Visual Studio** (`devenv.exe`)：发送 `Shift + Alt + Enter` 原生全屏，杜绝误触 `F11` 进入单步调试；
  - **VS Code / Antigravity IDE**：单击 Q 切换全屏 (`F11`)，Alt+Q 触发禅模式 (`Ctrl+K, Z`)；
  - **Sublime Text**：单击 Q 全屏 (`F11`)，Alt+Q 触发免打扰全屏 (`Shift + F11`)；
  - **Codex / 通用窗口**：单击 Q 全屏 (`F11`)，Alt+Q 触发窗口最大化/还原切换。
- **收敛别名**：彻底废除 `Alt + CapsLock + Q` 劫持唤起 Sublime Text 的冗余入口，Q 键语义 100% 专职化。

### 3.2 OpenAI Codex 桌面端专属工效学增强 (`modules/codex.ahk`)
- **反人类大跨度热键重构**：
  - 路径提取：`CapsLock + Y` 直达复制会话路径（对齐原生 `Ctrl+Alt+Shift+C`）；`Alt + CapsLock + Y` 复制深层链接 (`Ctrl+Alt+L`)；
  - 会话穿梭：`CapsLock + [` / `]` 穿梭上一个/下一个会话；
  - 会话生命周期：`CapsLock + R` 重命名、`Ctrl + CapsLock + X` 归档、`Alt + CapsLock + P` 置顶、`Alt + CapsLock + O` 项目选择器、`Ctrl + CapsLock + W` 关闭其他标签；
  - 视图审查：`CapsLock + B` 切换分栏（`Ctrl+Alt+B`），`Alt + CapsLock + B` 循环切换工作区布局（单栏/分栏/审查）；
  - 数字直达：`CapsLock + 1..9` 瞬时切换左侧会话（Alt 组合切换最近对话）；
  - 帮助入口：`CapsLock + 0` 呼出帮助并自动定位至「Codex 增强」；`Alt + CapsLock + 0` 呼出 Codex 官方全量快捷键面板 (`Ctrl+/`)。
- **官方原生快捷键速查强化**：在帮助面板集中收录 20 项官方原生高频快捷键，标注为「Codex 原生」，实现一站式查阅学习。
- **环境隔离**：排除 Ditto 剪贴板全局终端热键冲突，保证 Codex 内置终端正常弹出。

### 3.3 远程桌面 (mstsc) 多机穿梭看板与乒乓调度 (`modules/applications.ahk`)
- **窗体与会话精准识别**：基于 `TscShellContainerClass` 窗口类名精确抓取活动会话，严格排除 `#32770` 启动配置对话框；正则表达式动态解析远端 IP / 计算机名。
- **双向乒乓逃逸回路 (`CapsLock + X`)**：
  - 在操作电脑桌面或窗口化 RDP 中，操作电脑的 AHK 直接调度 RDP 窗口。
  - 在全屏远程电脑中，通过桥接向操作电脑发送 `rdp-toggle`，由操作电脑最小化 `mstsc`。
- **往返与多机轮转**：
  - `CapsLock + Tab` 切换前台焦点，保留 RDP 窗口状态。`CapsLock + X` 负责最小化和恢复会话。
  - `Ctrl + CapsLock + Tab` 正向轮转，加 `Shift` 反向。
  - 释放 `Tab` 备选别名，Antigravity 统一收敛至正统唯一的 `CapsLock + A`。
- **方案3 可视化穿梭看板 (OSD Switcher)**：
  - 按 `Shift + CapsLock + X` 呼出半透明主题看板；
  - 按数字键 `1`~`9` 瞬间直达目标机器；
  - 支持 `Enter` 激活、`M` 键全量最小化、`Esc` 关闭看板；无会话时友好提示并支持一键新建连接。

### 3.4 Table 左表右表双栏结构帮助系统 (`modules/ui.ahk`)
- **交互重构**：告别传统单一下拉框（DropDownList），升级为纵向排列的 `ListBox` 左表（常驻呈现 9 大分类）+ `ListView` 右表（四列自适应伸缩展示）+ 下沉式多行富文本详情框；
- **键盘工效学穿梭**：`Tab` / `Shift+Tab` 键在左表与右表之间毫秒级穿梭，左表聚焦时按 `↑` / `↓` 实时联动刷新右表；
- **智能场景感知**：在远程桌面内部按 `CapsLock + 0` 自动直达「远程桌面」分类；在 Codex 内部按 `CapsLock + 0` 自动直达「Codex 增强」；本地桌面默认聚焦「常用应用」。

### 3.5 Route 1 双角色自适应协同架构 (`config.ahk` / `applications.ahk` / `AhkBridge.exe`)
- **单一代码库 + 角色自适应驱动**：
  - `GetMachineRole()` 按照三级降级判定：运行目录 `role.txt` ➔ 环境变量 `CAPSFLOW_ROLE` ➔ 缺省兜底 `Host`；
  - 内存静态缓存保障高频热键零额外 I/O 损耗。
- **全屏直通与反向 RDP 调度（Route 1）**：
  - `mstsc.exe` 采用「仅在全屏模式下应用 Windows 组合键」，全屏时由远程电脑处理应用热键和依赖前台窗口的快捷键。
  - 远程电脑通过 `[Targets]` 或 `WTSClientAddress` 解析操作电脑地址。操作电脑验证 Token 和动作白名单，然后通过 `WM_COPYDATA` 将指令交给 AHK。
  - 两端从「复制连接信息」和「粘贴并测试」接入。普通局域网应显示「RDP 自动探测」并保存配置，错误密钥应提示鉴权失败且保留原配置。 [双机验收](operations.md#全屏验收)
- **清理 Visual Studio 遗留冲突**：
  - 彻底移除 `modules/visual-studio.ahk` 内历史 `CapsLock & d::` 原映射，确保全局远程桌面调度 100% 畅行无阻。
- **部署工程化集成**：
  - `deploy.ps1` 支持 `-Role Host|Remote` 参数并在部署时持久化 `role.txt`，同时原子同步 `bridge/publish/*` 到 `<运行目录>\bridge\`；
  - `package.json` 提供专属脚本 `ahkbridge:publish`、`ahkbridge:test`、`deploy:autohotkey:host` 与 `deploy:autohotkey:remote`。

---

## 4. 运行环境与生命周期边界澄清

1. **Windows 作业对象 (Job Object) 隔离机制**：
   - 在无头命令行工具或自动化 Agent 的子终端中执行临时脚本时，Windows 默认将子进程归入终端作业对象（Job Object）；终端会话结束时，系统将级联终止整棵作业树（`JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`），导致外部观察到“刚启动后又退出”的现象。
   - 这并非 AHK 脚本存在语法错误或运行时崩溃；日常通过 Windows 资源管理器（Explorer.exe）双击入口脚本或通过开机自启快捷方式（`shell:startup\CapsFlow.lnk`）启动，进程直属于桌面外壳，脱离终端作业限制，永久平稳常驻。
2. **部署回退规范**：
   - 每次部署前自动在 `Backup\capsflow\<时间戳>-<唯一标识>\` 建立备份，包含 `manifest.json` 与各受管文件哈希；
   - 发生异常时按备份清单逆向恢复文件并校验哈希，保障生产环境绝对安全。
