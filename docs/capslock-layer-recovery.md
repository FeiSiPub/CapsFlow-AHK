# 单按 E 误切换 Sublime Text 的复盘与回归指南

2026-12-15，操作电脑（Host）使用 AutoHotkey 2.0.30、独立前版本 4.0.2。用户单按 `E` 时，Sublime Text 被反复激活、还原或最小化。4.0.3 已修复这条误触发路径，用户在本机确认单按 `E` 正常输入，只有 `CapsLock + E` 触发切换。[验收记录](review-and-acceptance.md#403-功能层失效与恢复)

## 现场证据与结论

| 核对项 | 现场结果 | 能确定的事 |
| --- | --- | --- |
| 常驻实例与部署目录 | 只有一个目标 AHK 实例。入口及模块与当时工作区的可执行逻辑一致，通用热键文件仅有注释差异 | 排除了旧脚本与新脚本同时响应的解释 |
| AHK 最近执行行 | 连续 6 次从 `e::` 进入 `ToggleSublimeText()`，中间没有新的 CapsLock 按下或松开处理。随后 `*Tab::` 也进入远程桌面焦点切换 | 多个键共用的功能层误开启。Sublime 的窗口动作符合处理函数的设计 |
| AHK 已有的短时按键历史 | 保留下来的 E 按下事件命中热键，对应松开事件被抑制。该片段没有 CapsLock 事件 | 触发来自常驻脚本。历史有长度限制，无法还原最早异常的完整按键顺序 |
| 事后状态快照 | 旧脚本 `g_CapsLockPressed = 0`、`g_CapsLockUsedInCombo = 1`，Windows 大写锁定关闭 | 旧代码允许在没有有效按压时写入组合标记。快照和触发时刻不同，不能从快照推断最初丢失了哪个事件 |
| 对照实验 | 保持脚本空闲，单独让钩子返回按下。旧版选中 E 热键，新版让 E 通过。只开启大写锁定也不会触发组合 | 复现了足以导致故障的状态组合 |

**已证实的缺陷在快捷键的启用条件。** 4.0.2 的 `*CapsLock` 和 `*CapsLock Up` 维护按压记录，主要用于判定短按 Esc。通用、Codex 与 Visual Studio 热键则各自通过 `#HotIf GetKeyState("CapsLock", "P")` 判断。脚本已经结束按压时，只要键盘钩子的物理状态仍为按下，`e::` 就能匹配。之后 `MarkCapsLockCombo()` 又会无条件写下已组合标记。这个标记是执行结果，清掉它不能关闭旧版热键。

AutoHotkey 安装键盘钩子后，`"P"` 读取钩子跟踪的状态。`"T"` 表示大小写锁定开关。`KeyWait("e")` 在切窗之后等待 E 释放，负责避免按住 E 时连续执行，无法纠正 CapsLock 的判断。参见 [AHK 2.0.30 的 ScriptGetKeyState 实现](https://github.com/AutoHotkey/AutoHotkey/blob/v2.0.30/source/script2.cpp#L3496-L3527)、[条件热键的放行规则](https://github.com/AutoHotkey/AutoHotkeyDocs/blob/v2/docs/lib/_HotIf.htm#L31-L43)和 [KeyWait 的自动重复示例](https://github.com/AutoHotkey/AutoHotkeyDocs/blob/v2/docs/lib/KeyWait.htm#L94-L104)。

**最早的诱因尚未确定。** 全屏 RDP 移交键盘、会话断开或锁屏都有可能让按下和松开由不同环境接收。现场记录能确认的 Tab 切换发生在那 6 次 E 之后，不能用它证明 RDP 引发了第一次误切换。两个角色共用同一套修复逻辑，也覆盖没有打开 RDP 的情况。本次实际部署范围为操作电脑。

## 4.0.3 如何处理一次按压

[核心状态逻辑](../src/modules/core.ahk)只保留一个 `g_CapsLockPress`。空闲时值为 `0`，有效按压保存起点、最近活动、是否已组合、起始窗口及其 RDP 身份。初始化、正常释放和异常取消共享清理函数。只有正常释放会继续判断是否发送 Esc。

```mermaid
flowchart TD
    Idle["空闲，普通键交给应用"] -->|收到 CapsLock Down 且 P 为真| Hold["建立一次按压，开始定时检查"]
    Idle -->|只有钩子报按住| Idle
    Hold -->|候选组合键| Check{"按压存在、P 为真、未过期且未跨 RDP 窗口？"}
    Check -->|否| Pass["取消旧按压，放行原键"]
    Pass --> Idle
    Check -->|是| Act["标记本次按压已组合"]
    Act -->|执行普通操作| Hold
    Act -->|RDP 调度| Cancel["先取消按压，再移交键盘"]
    Cancel --> Idle
    Hold -->|失效、会话变更| Idle
    Hold -->|正常 Up| Tap{"已启用 Esc 且满足短按条件？"}
    Tap -->|是| Esc["发送一次 Esc"]
    Tap -->|否| Idle
    Esc --> Idle
```

### 热键匹配

- [通用键位](../src/modules/common-hotkeys.ahk)、[Codex](../src/modules/codex.ahk)、[Visual Studio](../src/modules/visual-studio.ahk) 在 `#HotIf` 阶段先调用 `IsCapsLockLayerActive()`，再判断应用。没有按压记录时立即返回假。原键由 Windows 投递，保留原有输入法、修饰键、连发和按键释放行为。不要在已拦截 E 的处理函数里用 `Send("e")` 补字。
- 新按压要求实际收到 `*CapsLock` 且 `"P"` 为真。正常重复按下只刷新活动时间，不重算首次按下时间，也不撤销已组合标记。已取消的按压无法通过迟到的 `MarkCapsLockCombo()` 或 Up 重新建立。
- Ditto 的 `Ctrl + sc029` 使用同一判断的反面。`CapsLock + sc029` 仍按物理扫描码切换大小写，`"T"` 只用于读取锁定状态。Win+T、Win+F、可选 Shift+Backspace 与 VS 调试鼠标键继续使用各自的独立条件。

### 丢失松键时的恢复

| 情况 | 处理方式 |
| --- | --- |
| 脚本空闲，钩子仍报按下 | 当次就放行 E、Tab、导航和应用专属键。无需等定时器 |
| 脚本仍有按压，钩子已松开 | 下一次匹配会拒绝并取消。按压期间另有约 100 ms 一次的检查。短按 Up 正在排队时，定时器给未组合的 Esc 判定保留时间 |
| 脚本和钩子都没有收到 Up | 进入、离开或更换 mstsc 会话窗口时取消。若仍在同一环境，距上次 CapsLock 按下或导航操作满 5 秒后失效。每次匹配同步检查，避免定时器延迟造成过期后仍能触发 |
| 长按导航 | I/J/K/L/O/P 和 Space 通过 `SendNavigation` 刷新活动时间。反复触发 E、D 等应用动作不能给旧按压续时。连续导航与 Esc 的计时起点相互独立 |
| 正常松开、重复松开或迟到松开 | 首次正常松开时取出记录并立即清空。仅未组合、前键为 CapsLock、有效时长小于 350 ms 且开启该设置时发送一次 Esc。已经取消的按压不补发 Esc |

5 秒是丢失释放事件的保护时间。若一直按住 CapsLock，键盘没有发出重复按下，期间也没有导航，超时后需松开再按。若两份状态都错误且没有可观察的环境变化，脚本在保护时间内无法区分真实长按和丢失松键。定时器只在按压存续期间运行。普通本地应用间切换不会单独取消按压。

### 远程桌面和系统会话

[应用调度](../src/modules/applications.ahk)将焦点往返、最小化／恢复、前后轮转、看板和全部最小化集中到 `DispatchRemoteDesktopAction`。操作电脑本地触发、远程电脑发出请求和操作电脑收到有效请求时均先结束旧按压。Tab 和 X 等待自身释放最多 1 秒，动作在等待之前执行。切换后再次使用组合键要重新按下 CapsLock。

未知指令和 `ahk-probe` 连通性探测不取消按压。远程切出请求 `rdp-focus-toggle` 到达时若前台已在本地，则保留用户刚开始的新按压。

[会话监听](../src/modules/session.ahk)独立于锁屏息屏选项。当前 Windows 会话连接、断开、锁定或解锁等通知都会清除旧按压，关闭息屏功能也保留这层保护。退出时注销监听。参见 [Windows 会话消息](https://learn.microsoft.com/en-us/windows/win32/termserv/wm-wtssession-change)和[注册与注销约定](https://learn.microsoft.com/en-us/windows/win32/api/wtsapi32/nf-wtsapi32-wtsregistersessionnotification)。

## 防止回归

旧测试把“功能层只依赖物理状态”写成了通过条件，测试数据也没有分别模拟脚本记录与钩子状态。新版[快捷键回归](../tests/verify-hotkey-layout.ps1)按真实入口的加载顺序提取 `#HotIf` 与处理函数，分别运行 Host 和 Remote。用替身隔离按键输出、窗口、程序启动、定时器与网络，避免切换真实会话或误归档对话。

在仓库根目录运行下列命令，前两条用于快速核对热键改动。

```powershell
npm.cmd run check:autohotkey
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests/verify-hotkey-layout.ps1
npm.cmd run ahkbridge:test
npm.cmd run test:autohotkey -- -SkipUi
```

维护时按以下顺序核查。

1. 新增功能层键位使用 `#HotIf IsCapsLockLayerActive()`，应用专属条件接在其后。测试会拒绝绕开判断的键位。确为独立热键时才加入测试的独立键清单，并为其添加正反用例。
2. 分别构造“脚本空闲但钩子仍按住”“脚本按住但钩子已松开”“两者都按住但会话已变或超时”。先验证原键放行，再验证新按压能重新触发。保持连续 6 次 E 后再按 Tab 的回归用例。
3. 新增 RDP 指令时走统一分发，覆盖本地触发、反向请求、迟到指令和失败路径。不得在 `#HotIf` 内执行网络请求、切窗、等待按键或发送按键。
4. 物理复测时在空白编辑区输入 `eeeeee`，再按一次 `CapsLock + E`。松开后在当前空白编辑区继续输入 `e`，检查 Tab、I/J/K/L。测试单击 Esc、长按松开、组合后松开和大写锁定。双机另测全屏切入、切出、鼠标切窗、连接恢复及锁屏解锁，见[验收表](review-and-acceptance.md#403-功能层失效与恢复)。

若再次发生，先在当前电脑单独按住 CapsLock 约半秒再松开，避开短按 Esc。需要定位时核对实际运行路径、脚本版本、角色、触发前后是否跨 RDP，以及 AHK 的相关执行行和按压状态。只记录相关状态和次数，避免保存完整按键历史、窗口标题、输入内容或桥接密钥。
