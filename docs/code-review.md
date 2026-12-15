# CapsFlow 代码审查与架构基线报告

> 归档路径：`./docs/code-review.md`
> 审查基线：CapsFlow v2.7+ | 操作电脑与远程电脑协同
>
> 审查对象：`CapsFlow-AHK` 全量源码、模块体系及部署/回归脚本

---

## 一、 审查背景与核心原则

本模块系 AutoHotkey v2 编写的现代化开发机工效学中枢，集成了光标导航、文本编辑、常用开发工具呼出（Codex / Antigravity / Sublime Text / TickTick / Total Commander / Everything）、多机远程桌面穿梭（mstsc 乒乓与看板）以及针对宿主与开发机的双角色自适应协同架构。

审查始终遵循**第一性原理**与**最小扰动、根因优先**原则，杜绝推测性重构与无关格式调整，严守 Win32/DWM 交互安全与进程生命周期稳定性。


---

## 二、 功能正确性与缺陷排查 (Functional Defects)

### 1. 【已修复】Visual Studio 光标前进语法错误 (`Send("^+")`)
* **文件位置**：[`modules/visual-studio.ahk:L15`](../src/modules/visual-studio.ahk)
* **原始代码**：
  ```autohotkey
  CapsLock & ]::
  {
      MarkCapsLockCombo()
      ShowKeyHint("CapsLock + ]", "光标到下一个位置")
      Send("^+")    ;让光标移到下一个位置 Ctrl+ +)
  }
  ```
* **根因分析**：
  在 AutoHotkey 的 `Send` 字符串中，字符 `+` 属于 **Shift 修饰键**。直接书写 `^+` 而不加后置目标键，AHK 内核仅会发送 `Ctrl + Shift` 两个修饰符的按下与释放，并没有输出字面量 `+` 键，导致 `CapsLock + ]` 无法使光标向后导航。
* **修复方案**：已修复为字面量大括号转义：
  ```autohotkey
  Send("^{+}")    ; 让光标移到下一个位置 Ctrl+ +)
  ```

---

### 2. 【已在 v2.5 优化】Visual Studio 调试鼠标长按宏的时序竞态风险
* **文件位置**：[`modules/visual-studio.ahk:L374-L380`](../src/modules/visual-studio.ahk)
* **原始代码**：
  ```autohotkey
  ShowDebugTooltip("Run to Cursor")
  SendInput("{LButton}{F9}") ; 在当前行设置临时断点
  Sleep(300)
  SendInput("{F5}")          ; 运行到断点
  Sleep(300)
  SendInput("{F9}")          ; 清除临时断点
  ```
* **分析与优化**：
  使用“打断点 -> 运行 -> 睡 300ms -> 删断点”模拟“运行到光标”。在大型项目（如 AutoCAD ObjectARX C++ 或大型 WPF 解决方案）中容易造成断点残留。
  **v2.5 方案**：已优化替换为 Visual Studio 原生“运行到光标处 (Run to Cursor)”标准指令 `SendInput("{LButton}^{F10}")`，彻底消除异步延时竞争与临时断点残留。

---

### 3. 【已在 v2.5 修复】Visual Studio `CapsLock + Z` 语义与提示不一致
* **文件位置**：[`modules/visual-studio.ahk:L182-L196`](../src/modules/visual-studio.ahk)
* **现状与修复**：
  `CapsLock + Z` 提示为“速览定义 (Peek Definition)”，但此前实际发送了 `+{F12}`（与 `CapsLock + V` 查找所有引用冲突）。
  **v2.5 方案**：已对齐为 Visual Studio 原生速览定义快捷键 `Send("!{F12}")`。

---

### 4. 【4.0.2 已修复】`CapsLock + Enter` 盲发鼠标点击夺焦隐患
* **文件位置**：[`modules/common-hotkeys.ahk:L128-L136`](../src/modules/common-hotkeys.ahk)
* **修复前**：
  ```autohotkey
  CapsLock & Enter::
  {
      MarkCapsLockCombo()
      Click "Left"
      Click "Right"
      Send("{Down}")
  }
  ```
* **分析**：
  `Click "Left"` 和 `Click "Right"` 是在鼠标指针当前物理坐标处点击。如果在编码过程中鼠标恰好停留在其他应用程序、任务栏或窗口关闭按钮上，按下组合键会瞬间引发焦点跳出或误操作。
* **4.0.2 修正**：向当前焦点发送 `AppsKey` 打开上下文菜单，并等待 Enter 释放后允许再次触发。隔离回归核对输出为 `AppsKey`，双屏下的实际菜单位置见[手工复测步骤](review-and-acceptance.md#402-键位与修饰键复测)。

---

### 5. 【已在 v2.5 增强】`SendNavigation` 忽略物理 `Shift` 键
* **文件位置**：[`modules/core.ahk:L31-L50`](../src/modules/core.ahk)
* **分析与优化**：
  `SendNavigation` 原仅支持 `Ctrl`（按词跳）与 `Alt`（选区 `+`），未检测物理 `Shift` 键。
  **v2.5 方案**：已优化为 `isShift := GetKeyState("shift") || GetKeyState("alt")`，同时兼顾 CapsLock+ 老用户的 `Alt` 习惯与通用操作系统的 `Shift` 选区直觉。

---

### 6. 【已在 v2.5 优化】成对符号插入时光标未居中
* **文件位置**：[`modules/common-hotkeys.ahk`](../src/modules/common-hotkeys.ahk)
* **分析与优化**：
  `CapsLock + ,` 原插入 `""` 后光标位于末尾；`Alt + CapsLock + N` 插入 `{}` 同样位于末尾。
  **v2.5 方案**：已分别优化为 `SendInput('""{Left}')` 与 `SendInput('{{}{}}{Left}')`，插入成对符号时光标自动居中。

---

## 三、 代码可维护性与架构审查 (Maintainability & Architecture)

### 1. 【已在 v2.5 激活】CapsLock 状态机与智能单击 Escape
* **4.0.3 修复了单按 E 误切换 Sublime Text 的问题。** 旧版的按压记录只保护 Esc，热键条件仍可能在脚本空闲时误触发。现由 `g_CapsLockPress` 记录本次按压，所有功能层键位通过 `IsCapsLockLayerActive()` 判断。[现场证据、修复与回归](capslock-layer-recovery.md)
* `core.ahk` 中原定义的全局变量 `g_CapsLockPressed` 与 `g_CapsLockUsedInCombo` 此前未被消费。
* **v2.5 方案**：已重新激活为智能 Esc 状态机，短按（<350ms 且未触发任何组合键）自动发送 `Escape`，并由 `config.ahk` 中的 `EnableCapsLockEscape` 与 `CapsLockEscapeTimeout` 统一治理。

### 2. 应用程序定位与匹配方式碎片化
* `config.ahk` 返回的 `g_Paths` 混合了 `.exe`、`shell:`（Codex）、`.lnk`（TickTick）以及音频图标资源。
* `applications.ahk` 中的通用查找函数 `FindConfiguredAppWindow` 仅支持 `ahk_exe`。遇到 `shell:` 或 `.lnk` 时无法统一定位，导致各调用方分散编写 `WinExist("ahk_class ...")` 或独立函数，后续若新增应用需跨多文件维护。

### 3. 多重应用入口冗余收敛
* Sublime Text 此前同时绑定了 `Alt + CapsLock + E`、`CapsLock + B`、`Alt + CapsLock + Q` 三个入口，占用了高频单手键位。
* **收敛落地**：已将 `Alt + CapsLock + Q` 彻底释放并重构为跨编辑器沉浸视界/禅模式；`CapsLock + E` 作为 Sublime Text 主入口，`CapsLock + B` 作为备选，语义边界清晰。

---

## 四、 UI / UX 现状与演进建议 (UI / UX Review)

根据实用主义与稳定性原则，**不建议在 `ui.ahk` 中增加重量级搜索功能**（快捷键主要依靠肌肉记忆形成，日常查阅频次较低，增加搜索框徒增代码复杂度与维护成本）。

当前已成功落地 **Table 左表右表双栏结构**（ListBox 左表分类 + ListView 右表详情 + 下沉富文本框），并实现深色/浅色工作区主题自适应与场景感知直达。

---

## 五、 面向 AutoCAD 与 WPF 开发者的工效学建议

针对 AutoCAD .NET API / ObjectARX 及 WPF XAML/C# 深度开发场景：

1. **CapsLock 单击赋能 `Escape`（已落地）**：
   在 AutoCAD 绘图、命令调试以及 Vim 态中，`Escape` 键使用极其频繁。已在 `CapsLock::` 中加入短按松开释放 `{Esc}`，长按/组合键作为功能键，大幅减少手掌向键盘左上角的位移损耗。
2. **VS 编译重附加 (`CapsLock + F2`)**：
   当前编译后等待固定的 `Sleep(1500)` 再触发重附加。在大型 CAD 插件工程中编译时长常在数秒以上，建议日常使用中关注 1.5 秒延时是否足够，或拆分为纯编译与随时重附加。

---

## 六、 结论与架构基线记录

| 审查维度 | 核心落地成果 | 状态 | 规范要求 |
| :--- | :--- | :--- | :--- |
| **基础语法与转义** | 修复 `Send("^{+}")` 光标导航、速览定义 `!{F12}`、调试原子 `SendInput` | **已完成** | 修正字面量转义，消除延时竞态与断点残留 |
| **工效学与标点** | 成对双引号 `""` 与大括号 `{}` 插入自动居中光标 | **已完成** | 提升 XAML 与 JSON 编写流程度 |
| **按键状态机** | CapsLock 短按 Escape（<350ms）与长按功能键双模 | **已完成** | 由 `config.ahk` 提供阈值开关 |
| **全屏与视界** | `CapsLock + Q` / `Alt + Q` 智能全屏与禅模式适配 | **已完成** | 释放历史冗余别名，统一全屏交互 |
| **Codex 桌面增强** | 逆向 340+ 原生指令，落地 12 项 Caps 增强与 20 项原生速查 | **已完成** | 消除 4 键大跨度杂技，对齐 VS 心智模型 |
| **远程桌面与双角色** | `CapsLock + X` 和 `CapsLock + Tab` 往返，`Ctrl + CapsLock + Tab` 轮转 | **已完成** | 操作电脑调度 RDP 窗口，远程电脑处理全屏应用热键 |
| **UI 双栏架构** | Table 左表右表结构，Tab 双向穿梭与情境自动直达 | **已完成** | 淘汰传统 DropDownList 下拉框 |
| **自动化测试守恒** | `verify-autohotkey.ps1 -SkipUi` 9 项核心自动化回归 | **已落实** | 守恒代码质量，杜绝任何未测逻辑流入生产 |

---

## 七、 Route 1 第一性原理架构重审与 P0/P1 缺陷收敛 (v3.0)

在架构复审阶段，对照 Windows `WH_KEYBOARD_LL` 与 `mstsc.exe` 全屏键盘模型完成端到端静态审查，落地如下改进与 Bug 修复：

1. **桥接方向调整为由远程电脑向操作电脑发送调度请求**：
   - 删除 `common-hotkeys.ahk` 中 `InvokeHostOrRemoteAction` 正向转发钩子；`D`/`E`/`A`/`T`/`B` 两端均原生本地执行；
   - `BridgeHttpServer.AllowedActions` 限于五个 RDP 调度动作，监听与自启迁移到操作电脑（`AutoStartOnHost=true`）。
   - 远程电脑通过 `WTSQuerySessionInformationW` 读取客户端电脑名及 IPv4。
2. **【P0 BugFix】`Program.ResolveDefaultConfigPath()` 路径位置修复**：
   - 原实现先探测 `bridge\remote-bridge.ini` 并在不存在时直接返回，导致位于 `<Dest>\bridge\AhkBridge.exe` 运行 `init-config` 时把配置写进 `bridge\` 子目录而非 AHK 根目录；现当位于 `bridge` 目录或上级含 `capsflow.ahk` / `role.txt` 时默认解析为 `..\remote-bridge.ini`。
3. **【P1 BugFix】`FormatRemoteBridgeHttpUrl()` 修复 IPv4+Port 被误判为 IPv6 的问题**：
   - 原 `InStr(hostOnly, ":")` 会将 `192.168.1.50:3390` 错误包裹为 `http://[192.168.1.50:3390]:19847`；现精确识别单个 `host:port` 并剥离自定义端口，同时保留对裸 IPv6 与 `[IPv6]:port` 的正确包裹。
4. **【P1 UX Fix】跨全屏弹窗聚焦与最小化通知定位时序**：
   - `ShowRemoteDesktopSwitcher()` 尝试在操作电脑激活看板窗口，以便接收 `1~9` 和 `Esc`。
   - `ToggleRemoteDesktop()` 在 `WinMinimize(activeHwnd)` 后等待 `40ms`，再按操作电脑当前工作区定位通知。
