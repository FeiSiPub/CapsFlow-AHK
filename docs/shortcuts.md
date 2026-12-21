# CapsFlow 全量快捷键与热字串清单

> 归档路径：`./docs/shortcuts.md`
> 当前键位基线为 4.2.0。应用原生对应命令以当前客户端配置为准。

下表省略 `CapsLock +` 前缀。`Alt+` 表示额外按住 Alt。全屏 RDP 内的应用热键在远程电脑执行，远程桌面窗口切换由操作电脑执行。

单按 `E` 输入字母，`CapsLock + E` 切换 Sublime Text。调度远程桌面或切换 Windows 会话后，请松开再按 CapsLock。连续 5 秒没有 CapsLock 按下事件或导航操作时，旧按压会失效。[功能层恢复说明](capslock-layer-recovery.md)

## 应用入口

按住 CapsLock 时，D、E、A、T、B、Q 和 0 每次按下只执行一次。松开动作键再按即可再次执行，无需松开 CapsLock。导航键仍可长按连发。

| 键位 | 功能与范围 |
| --- | --- |
| A／Alt+A | 在当前电脑切换 Antigravity／Antigravity IDE |
| Tab | 在全屏 RDP 与操作电脑应用之间切换键盘焦点，保留 RDP 窗口状态和鼠标位置。成功后在目标屏提示 |
| Ctrl+Tab／Ctrl+Shift+Tab | 在操作电脑按稳定 HWND 顺序切换下一条／上一条 RDP 会话，可从远程电脑触发 |
| D／E | 在当前电脑切换 Codex／Sublime Text |
| T／Alt+T | TickTick：未运行时启动，已运行时发送 `Ctrl+Alt+Shift+O`；Alt 发送 `Ctrl+Alt+Shift+P`；两端均就地原生切换 |
| Win+T（不需 CapsLock） | Total Commander |
| Win+F（不需 CapsLock） | Everything，保持原键位 |
| B | 非 VS、非 Codex 时切换 Sublime Text。VS 中发送 `Ctrl+Alt+B`，Codex 中切换会话分栏 |
| X／Alt+X／Shift+X | 最小化或恢复远程桌面／全部最小化／打开看板。看板支持 1~9 直达、Enter 激活、M 最小化、Esc 关闭。多机轮转使用 Ctrl+Tab |
| Q／Alt+Q | 在当前电脑切换全屏（VS 用 `Shift+Alt+Enter`，VS Code 等用 `F11`）／禅模式（`Ctrl+K Z`、`Shift+F11` 或最大化） |

两款 Antigravity 按各自完整 EXE 路径识别：后台唤回、前台再次按键最小化、最小化后再次按键恢复；没有窗口时启动。Codex 匹配官方桌面包窗口，避免与 ChatGPT、命令行进程混淆。Sublime Text、Everything 等既有切换机制保留。

## 操作电脑与远程电脑协同

在操作电脑的 `mstsc.exe` 中，将「本地资源 → 键盘」设为「仅在全屏模式下」。桥接接入使用「复制连接信息」和「粘贴并测试」，详见 [远程桌面桥接](operations.md#远程桌面桥接)。

两台电脑均为 4.0.1 或更新版本时，可以先在远程电脑的「连接」页点击「测试当前连接」，通过后再实测切窗键。[复测结果与排查步骤](operations.md#测试当前连接)

| 能力 | 操作电脑 | 远程电脑 |
| :--- | :--- | :--- |
| `CapsLock + X`、`Alt + CapsLock + X`、`Shift + CapsLock + X` | 调度本机的 RDP 窗口，或呼出看板 | 通过桥接请求操作电脑执行 |
| `CapsLock + Tab` | 激活刚才的 RDP 会话 | 通过桥接激活操作电脑上的窗口，保留 RDP 窗口状态 |
| `Ctrl + CapsLock + Tab` / `Ctrl + Shift + CapsLock + Tab` | 按稳定顺序切换下一个或上一个 RDP 窗口 | 通过桥接请求轮转 |
| 应用、编辑器、导航和热字串 | 作用于当前电脑 | 全屏时作用于远程电脑 |
| `CapsLock + 0` | 帮助底部显示「操作电脑」 | 帮助底部显示「远程电脑」 |


## 系统、导航与编辑

| 键位 | 行为 |
| --- | --- |
| CapsLock 单击／长按 | 从物理按下到释放计时；未组合的短按（<350ms）发送 Escape，长按用作功能层 |
| Esc 下方的波浪号键／Alt + 该键 | 切换当前电脑的大小写锁定／切换按键提示。全屏 RDP 内作用于远程电脑 |
| 0（同一物理键的 `)` 也可） | 显示帮助；Tab/方向键切换列表；在 Codex 或操作电脑的前台 RDP 窗口中定位专属分类 |
| ↑／↓ | 切换左／右虚拟桌面 |
| ←／→ | 当前窗口移到左／右显示器 |
| I／J／K／L | 上／左／下／右，实际为 I/J/K/L 方案 |
| Space | 向右移动光标 |
| O／P | Home／End |
| Ctrl + 导航键位 | Ctrl 对应的词、段或文档边界导航 |
| Shift + 导航键位 | I/J/K/L/O/P 与 Space 均发送 Shift 选区；再加 Ctrl 按词、段或文档边界选择 |
| Alt + I/J/K/L | 兼容既有 Alt 选区习惯；Ctrl+Alt 按词选择 |
| Enter | 发送 AppsKey，在当前焦点控件打开上下文菜单 |
| Backspace | 发送 `Delete`，保留 Ctrl 和 Shift。例如 `Shift+CapsLock+Backspace` 发送 `Shift+Delete` |
| Shift+Backspace（未按 CapsLock） | 默认交给当前应用。在运行目录的 `local.ini` 中将 `[UI]` 下的 `EnableShiftBackspaceDelete` 设为 `1` 可启用旧 Delete 映射。此设置只在 CapsLock 功能层外生效 |
| 逗号 | 插入一对双引号并自动居中光标 (`""{Left}`) |
| 句号 | `Ctrl+Backspace` 删除前一个单词 |
| 分号 | 插入 `// ` |
| N／Alt+N | 插入 `=`／成对大括号并自动居中光标 (`{{}{}}{Left}`) |
| M／Alt+M | 插入 `_`／`m_` |
| Ctrl+Esc 下方的键（不需 CapsLock） | 按物理扫描码 `sc029` 识别。Ditto 运行且资源管理器、Everything 或 Total Commander 在前台时转发到 Ditto；编辑器使用原生行为 |

初始化仍将 NumLock 设为常开、CapsLock 默认关闭、ScrollLock 关闭。Ditto 和 TickTick 的对应快捷键需在应用中配置，沿用原约定。

## OpenAI Codex 专属工效学增强

在官方 `OpenAI.Codex` 包窗口激活时生效。应用上下文按进程身份识别，实际发送命令列在下表。客户端原生命令可从应用自身的快捷键面板核对。

| 键位 | 动作与工效学收益 | 原生对应键位 |
| --- | --- | --- |
| Y | 复制会话路径：两键优雅直达，免去 4 键大跨度杂技式盲打 | `Ctrl+Alt+Shift+C` |
| Alt+Y | 复制深层链接：生成用于团队分享或回溯的历史会话链接 | `Ctrl+Alt+L` |
| [／] | 上一个／下一个会话或标签：沿用 VS 上下位置记忆模型，键盘主区极速穿梭 | `Ctrl+Shift+[`／`Ctrl+Shift+]` |
| R | 重命名当前会话：沿用 VS 符号重命名心智模型，快速编辑会话标题 | `Ctrl+Alt+R` |
| Ctrl+X | 归档当前会话。Ctrl 为唯一附加修饰键，按住 X 只执行一次 | `Ctrl+Shift+A` |
| Alt+P | 纯 Alt 组合置顶/取消置顶。附加 Shift 或 Ctrl 时优先行尾导航或选择 | `Ctrl+Alt+P` |
| Alt+O | 纯 Alt 组合打开项目选择器。附加 Shift 或 Ctrl 时优先行首导航或选择 | `Ctrl+Alt+Shift+O` |
| Ctrl+W | 关闭其他标签页。Ctrl 为唯一附加修饰键，按住 W 只执行一次 | `Ctrl+Alt+W` |
| B | 切换会话与分栏视图；Alt+B 循环切换工作区布局 (Chat / Split / Full) | `Ctrl+Alt+B`／`Ctrl+Shift+B` |
| G | 变更审阅面板：极速打开审查视图 (Review tab - Codex only) | `Ctrl+Shift+G` |
| 1..9 | 直达第 1~9 个对话：快速切换左侧会话（Alt 组合切换最近 1~6 个对话） | `Ctrl+1..9`／`Ctrl+Alt+1..6` |
| 0 | 快捷键帮助速查：打开 CapsLock+ 帮助窗口并直接定位至「Codex 增强」专属分类 | 自定义帮助集成 |
| Alt+0 | Codex 官方快捷键：一键呼出 ChatGPT / Codex 官方原生快捷键速查面板 | `Ctrl+/` |

在 Codex 输入区，选到行首/行尾统一使用 `Shift + CapsLock + O/P`。`CapsLock + X` 最小化或恢复远程桌面，`CapsLock + W` 保持当前标签。

### Codex 常用官方原生快捷键速查（内置参考）

在「Codex 增强」帮助面板末尾一并提供官方原生高频快捷键速查说明，无需 CapsLock 即可直接原生使用：

| 官方键位 | 功能说明 | 适用范围 |
| --- | --- | --- |
| `Ctrl + K` / `Ctrl + Shift + P` | 呼出官方命令与动作菜单 (Command Palette) | 通用 |
| `Ctrl + P` | 在当前工程工作区中快速检索并打开文件 (Go to File) | Codex 专属 |
| `Ctrl + Shift + E` | 展开或折叠项目工作区文件树目录 (Explorer) | Codex 专属 |
| `Ctrl + B` | 展开或折叠左侧会话历史与项目列表侧边栏 | 通用 |
| `Ctrl + J` | 显示或折叠底部集成面板/控制台 (Bottom Panel) | Codex 专属 |
| `Ctrl + `` | 呼出或收起底部内置终端（已解除与 Ditto 冲突） | Codex 专属 |
| `Ctrl + N` | 创建新会话（`Ctrl+Shift+O` 为新建会话并关联指定项目） | 通用 |
| `Ctrl + Alt + O` | 开启独立无项目轻量任务 (New Standalone Chat) | Codex 专属 |
| `Ctrl + Shift + N` | 开启无历史记录的临时测试会话 (New Temporary Chat) | 通用 |
| `Ctrl + Enter` | 提交当前输入并在后台排队处理 (Submit in Background) | 通用 |
| `Ctrl + Shift + ;` | 复制上一条回复的代码块 (Copy Code Block) | 通用 |
| `Ctrl + Shift + C` | 复制当前会话工作树工程路径 (Copy Path) | Codex 专属 |
| `Ctrl + U` | 快速唤起文件添加选择框 (Add Files) | 通用 |
| `Ctrl + Shift + 4` | 截屏并注入当前会话 (Screenshot to Chat) | 通用 |
| `Ctrl + F` | 在当前会话记录中检索文本 (Find in Chat) | 通用 |
| `Ctrl + Shift + M` | 打开 AI 模型选择菜单（`Alt+M` 切换最近使用模型） | 通用 |
| `Alt + 1 / 2 / 3` | 快速切换 Code / Chat / Ask 交互工作模式 | 通用 |
| `Ctrl + ,` | 打开 Codex 桌面客户端设置窗口 | 通用 |
| `Shift + Esc` | 一键消除所有会话的未读小圆点指示器 | Codex 专属 |
| `Esc` | 退出面板并聚焦到输入框，或取消/拒绝权限审批请求 | 通用 |

## Visual Studio

编辑和调试映射仅在 `devenv.exe` 前台窗口生效。

| 键位 | 原有动作／输出 |
| --- | --- |
| [／] | 上一个／下一个位置，发送 `Ctrl+-`／`Ctrl++` (`^+{+}`) |
| F／Alt+F | `Ctrl+E, Ctrl+F` 格式化／`Ctrl+Alt+F` 文档结构 |
| U | `Ctrl+E, Ctrl+U` 包围代码 |
| G／Alt+G | `Ctrl+M, Ctrl+M`／`Ctrl+M, Ctrl+O` |
| Y | `Ctrl+R, Ctrl+S` 更改签名 |
| R | `Ctrl+R, Ctrl+R` 重命名 |
| C／Alt+C | `Alt+\`／`Ctrl+T` |
| W／Alt+W | `Ctrl+Shift+/`／`Ctrl+Alt+/` |
| S／Alt+S | `Ctrl+Shift+Backspace`／`Ctrl+Shift+,` |
| V／Alt+V | `Shift+F12`／`Ctrl+Alt+Shift+F12` |
| H／Alt+H | `Shift+Alt+F11`／`Ctrl+Alt+Shift+C` |
| Z／Alt+Z | `Alt+F12` 速览定义／`Ctrl+Alt+Shift+Q` |
| / | 先 `Ctrl+E`，再 C |
| 反斜杠 | `Ctrl+\`，再 `Ctrl+C`，原 Copilot Chat 组合 |
| 1／2 | `Ctrl+B` 编译／`Alt+F10` 应用代码更改 |
| 3／4／5 | Git 更改／定位解决方案资源管理器／搜索解决方案 |
| 6／7／8／9 | 文件结构／单元测试／待办／断点窗口，沿用原输出 |
| F2 | 编译后等待 1.5 秒，`Shift+Alt+P` 重新附加 |
| F3 | `Ctrl+Alt+P` 附加进程 |

VS 中 D 唤起 Codex，X 最小化或恢复远程桌面。VS A 不再提取变量，A／Alt+A 使用全局应用入口。F／Alt+F 与 Win+F 不重新分配。

仅在原有调试条件（`devenv.exe` 且标题含 `(Debugging)` 或 `(正在运行)`）满足时：

| 键位 | 行为 |
| --- | --- |
| F1 | 切换调试提示 |
| Ctrl+F4 | 停止调试。Ctrl 为唯一附加修饰键，按住 F4 只执行一次；旧 CapsLock+F4 消费按键并保持调试 |
| 鼠标中键短按 | 原生中键点击 |
| 鼠标中键长按 | 设置下一条语句 |
| 鼠标侧键 1 短按／长按 | 单步跳过 (F10)／原生运行到光标 (`Ctrl+F10`) |
| 鼠标侧键 2 短按／长按 | 单步进入／继续 |
| Ctrl+鼠标侧键 1／2 | 调用堆栈向下／向上 |

## 快速输入与代码片段 (Hotstrings)

输入对应触发词后跟空格或结束符即可瞬间展开，全部采用原生 Unicode 注入与自动剪贴板暂存还原：

| 触发词 | 作用域 | 展开内容与说明 |
| --- | --- | --- |
| `dts` | 全局 | 当前时间戳，格式 `yyyy-MM-dd HH:mm:ss` |
| `dtiso` | 全局 | ISO 8601 标准时间戳，格式 `yyyy-MM-ddTHH:mm:sszzz` |
| `guid` | 全局 | 动态生成 36 位标准小写 GUID |
| `cfchk` | 全局 | `npm run check:autohotkey` |
| `cfdep` | 全局 | `npm run deploy:autohotkey` |
| `cfdry` | 全局 | `npm run deploy:autohotkey -- -DryRun` |
| `cftest` | 全局 | `npm test` |
| `acadtr` | VS (`devenv.exe`) | AutoCAD .NET 标准 ModelSpace 读写事务块与提交模板 |
| `acadcmd` | VS (`devenv.exe`) | `[CommandMethod("MyGroup", "MyCommand", CommandFlags.Modal)]` 声明骨架 |
| `acaded` | VS (`devenv.exe`) | `Editor ed = Application.DocumentManager.MdiActiveDocument.Editor;` |
| `acadlock` | VS (`devenv.exe`) | `using (DocumentLock docLock = doc.LockDocument()) { }` |
| `propn` | VS (`devenv.exe`) | WPF MVVM `SetProperty(ref _field, value)` 属性实现 |
| `relaycmd` | VS (`devenv.exe`) | `public ICommand MyCommand => _myCommand ??= new RelayCommand(...);` |
| `propdp` | VS (`devenv.exe`) | WPF `DependencyProperty.Register(...)` 完整注册声明 |
| `nl` | AutoCAD (`acad.exe`) | 快速输入 `NETLOAD` 并回车 |
| `rg` | AutoCAD (`acad.exe`) | 快速输入 `REGEN` 并回车 |

---

## 核心设计约束与维护指引

1. **Route 1 双角色核心约束**：
   - **远程电脑**在全屏会话处理应用热键、导航和热字串，按下远程桌面调度热键时通过桥接发送指令。
   - **操作电脑**接收 `rdp-*` 指令，执行窗口最小化、轮转和看板。
2. **单一代码库与配置自愈**：
   - 所有键位与逻辑统一定义于 `./`，通过 `role.txt` 实现角色自适应，严禁维护多套分叉源码。
3. **快捷键元数据对齐**：
   - 帮助窗口条目定义于 `modules/shortcut-catalog.ahk`，修改按键映射时须同步维护该模块及本清单。
   - 部署与运维详见 [模块说明](../README.md)，架构白皮书参见 [双角色架构设计](remote-desktop-and-dual-role.md)。
