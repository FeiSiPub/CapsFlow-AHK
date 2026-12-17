# CapsFlow 文档体系与工程设计中心

> 归档路径：`./docs/README.md`
> 日常使用见[安装、部署与双机验收](operations.md#远程桌面桥接)。

欢迎查阅 CapsFlow 模块设计与运维文档中心。本目录集中收纳系统架构白皮书、全量快捷键清单、工效学演进复盘、代码审查与自动化验收记录。

---

## 1. 文档索引与阅读路径

独立版本见 [4.1.0 迁移说明](migration-4.1.md)。4.0.x 及之前的记录用于复盘，当前操作以[安装与运维](operations.md)为准。

```mermaid
flowchart TD
    Index["文档中心 README.md"] --> Arch["架构白皮书<br/>remote-desktop-and-dual-role.md"]
    Index --> Journey["演进复盘与决策记录<br/>design-journey-and-decisions.md"]
    Index --> Shortcuts["全量键位清单<br/>shortcuts.md"]
    Index --> Review["代码审查报告<br/>code-review.md"]
    Index --> Acceptance["自审与验收记录<br/>review-and-acceptance.md"]
    Index --> Recovery["单按 E 误切换复盘<br/>capslock-layer-recovery.md"]

    Arch -.-> Shortcuts
    Journey -.-> Arch
    Acceptance -.-> Review
```

| 文档名称 | 核心职责与内容 | 适用场景 |
| :--- | :--- | :--- |
| [单按 E 误切换复盘](capslock-layer-recovery.md) | CapsLock 按压与钩子状态、RDP 切窗处理、超时恢复和回归用例 | 普通键误触发、修改功能层或新增组合键 |
| [**remote-desktop-and-dual-role.md**](remote-desktop-and-dual-role.md) | **远程桌面穿梭与双角色协同**<br/>操作电脑与远程电脑分工、全屏按键流、看板与桥接地址解析 | 理解双机协同与故障定位 |
| [**design-journey-and-decisions.md**](design-journey-and-decisions.md) | **工效学演进与决策全流程复盘记录**<br/>• 痛点演进：从任务栏混杂到方案 1/2/3 综合落地<br/>• UI 重构：从 DropDownList 到 Table 左表右表双栏结构<br/>• 按键优化：消除 Chording Pain，升级为 `CapsLock + Tab`<br/>• 阶段 6：第一性原理审计与 Route 1 架构反转复盘 | 查阅历史决策背景、架构重构动因与工效学推演全过程 |
| [**shortcuts.md**](shortcuts.md) | **全量快捷键与热字串清单 (Cheat Sheet)**<br/>• Route 1 全屏直通与反向 RDP 调度双角色能力矩阵<br/>• 文本导航（I/J/K/L）、智能单击 Esc 与标点居中<br/>• OpenAI Codex 桌面端专属工效学增强与官方原生速查<br/>• Visual Studio 常用编辑、编译与调试热键<br/>• 全局/工程原生热字串 (Hotstrings) 与代码模板 | 日常操作速查、键位配置查阅与肌肉记忆建立 |
| [**code-review.md**](code-review.md) | **深度代码审查与缺陷排查报告**<br/>• Route 1 第一性原理架构重审与 P0/P1 缺陷收敛<br/>• 无头 CLI 隔离审查与 Win32 API 安全边界<br/>• 多屏工作区坐标与高 DPI 缩放适配机制 | 源码重构、底层缺陷排查与工程质量审计 |
| [**review-and-acceptance.md**](review-and-acceptance.md) | **版本自审与交付验收记录**<br/>• 部署校验、连接复测与全屏焦点验收<br/>• AHK 核心回归与 `AhkBridge` 单元测试<br/>• 部署回退与异常恢复 | 版本发布核验、部署备份审计与回归测试跟踪 |
| [**autohotkey-bridge-ops (Skill)**](../.agents/skills/autohotkey-bridge-ops/SKILL.md) | **自动化运维与发布管理技能 (Agent Skill)**<br/>• Route 1 架构与第一性原理<br/>• 日常极速发布（`npm run install:autohotkey`）与双机免 IP 配对<br/>• Job Object 作业对象隔离与物理扫描码（`sc029`）兼容 | AI Agent 自动化运维与发布排障指引 |

---

## 2. 核心架构摘要

### 2.1 操作电脑与远程电脑

- **操作电脑**发起 RDP，运行 AhkBridge 监听切窗、轮转和看板指令。首次接入点击「复制连接信息」。
- **远程电脑**全屏时在本机会话处理应用和导航快捷键。点击「粘贴并测试」接入。普通局域网从 RDP 会话自动探测地址。已配对时可点击「测试当前连接」复测。[连接复测与排查](operations.md#测试当前连接)

### 2.2 Table 左表右表双栏帮助系统 (`CapsLock + 0`)
- **左表**：`ListBox` 常驻展示全部 9 大功能分类；
- **右表**：`ListView` 自适应展示快捷键、功能、作用范围与说明；
- **键盘工效学**：`Tab` 双向切表，`↑` / `↓` 即时联动刷新；
- **情境感知**：在远程桌面内按 `CapsLock + 0` 自动直达「远程桌面」分类，在 Codex 内自动直达「Codex 增强」。

---

## 3. 实例启动方式与常驻运维指南

更新时在两台电脑分别使用 `npm run install:autohotkey`，也可从面板选择当前角色执行部署。[已有安装更新](operations.md#已有安装更新) · [面板快速部署](operations.md#面板快速部署)

为确保 CapsFlow 脚本稳定常驻、不被非交互式终端会话异常终止，推荐以下启动与运行模式：

### 3.1 桌面手工运行（最直观、推荐）
- 双击桌面的「CapsFlow 控制面板」打开面板，并按需启动本机 AHK。
- 已启用开机自启时，也可按 `Win + R` 输入 `shell:startup`，双击 `CapsFlow.lnk`。直接启动脚本时，使用本机运行目录的 `capsflow.ahk`。
- **启动成功标志**
  1. 默认播放原版启动音（`startup.wav`），可在 [local.ini 中关闭](operations.md#ui-行为工效学与配置)。
  2. 屏幕右上角显示“已就绪 · CapsLock + 0 查看快捷键”。
  3. 系统托盘中，绿色小幽灵代表 AHK 脚本，黄色小幽灵代表 AhkBridge。
  4. 按 `CapsLock + 0` 呼出双栏帮助窗口，底部显示「操作电脑」或「远程电脑」。

### 3.2 开机自启动管理 (CLI)
CapsFlow 提供了专属的开机自启运维脚本：
```powershell
npm run autohotkey:startup          # 查看自启动快捷方式与实例常驻状态
npm run autohotkey:startup:enable   # 启用开机自启 (创建 shell:startup\CapsFlow.lnk 并可选拉起)
npm run autohotkey:startup:disable  # 禁用开机自启 (移除快捷方式)
```

### 3.3 终端环境排坑：Windows 作业对象 (Job Object) 机制
> [!NOTE] 为什么终端子进程启动 AHK 会在终端关闭时退出？
> 当在某些命令行终端（如自动化 Agent 或特定任务宿主）中执行 `powershell` 启动命令时，Windows 默认将子进程置于宿主**作业对象（Job Object）**中。
> 如果作业对象设置了 `JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`，一旦命令结束或终端关闭，Windows 会强制级联终止该作业对象内的所有子进程。
> **解决方案**：日常使用建议通过 Windows 资源管理器（Explorer.exe）双击运行或通过开机自启快捷方式启动，脱离终端作业对象，避免随临时终端退出。

---

## 4. 常用维护指令

```powershell
# 1. 语法检查 (验证全部受管模块与入口)
npm run check:autohotkey

# 2. AhkBridge 单元测试
npm run ahkbridge:test

# 3. 自动化回归测试 (11 项核心回归，支持无头环境)
powershell -NoProfile -ExecutionPolicy Bypass -File tests/verify-autohotkey.ps1 -SkipUi

# 4. 开机自启管理
npm run autohotkey:startup          # 查看自启动状态
npm run autohotkey:startup:enable   # 启用开机自启
npm run autohotkey:startup:disable  # 禁用开机自启
```

按角色部署或只读演练见[分步部署与演练](operations.md#分步部署与演练)。
