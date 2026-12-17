# CapsFlow

[English](README.en.md) · [快捷键](docs/shortcuts.md) · [安装与迁移](docs/operations.md) · [设计与测试](docs/README.md)

CapsFlow 把 Windows 键盘上的 CapsLock 变成导航、应用切换与远程桌面控制键。日常操作由 AutoHotkey v2 在当前电脑处理。需要从全屏远程会话切回操作电脑时，可选用 AhkBridge。

| 操作 | 默认效果 |
| --- | --- |
| 轻按 CapsLock | Esc |
| 按住 CapsLock 加 I、J、K、L | 上、左、下、右 |
| CapsLock + D / E | 切换 Codex / Sublime Text |
| CapsLock + X | 切换远程桌面 |
| CapsLock + 0 | 查看快捷键帮助 |

## 快速开始

AHK 仅提供源码脚本，不制作安装包。可直接运行 `src/capsflow.ahk` 使用本机快捷键。下方部署脚本适用于需要独立运行目录、开机启动管理或 AhkBridge 的用户。

使用 Git 检出源码，在 Windows x64 上准备 [AutoHotkey v2](https://www.autohotkey.com/)、[.NET 10 SDK](https://dotnet.microsoft.com/download/dotnet/10.0) 和 Node.js。npm 仅用于命令入口，无需 npm install。脚本启动时会调整 CapsLock、NumLock 和 ScrollLock 状态。请先退出其他使用相同热键的脚本。

```powershell
npm run check:autohotkey
npm run install:autohotkey -- -Role Host
```

非标准安装路径可先设置 `$env:CAPSFLOW_AHK` 指向 AutoHotkey v2 x64 解释器。首次安装会编译桥接程序、复制解释器与脚本到独立目录、创建桌面快捷方式并启动热键。单机使用不需要开启桥接监听。旧版用户请先阅读 [4.0.3 迁移步骤](docs/operations.md#从-403-迁移)。

启动后，绿色小幽灵代表 AHK 脚本，黄色小幽灵代表 AhkBridge。只运行本机脚本时，可以只看到绿色图标。启动音默认开启，见[静音与自定义设置](docs/operations.md#托盘图标与启动音)。

## 双机使用

发起远程连接的电脑选择 Host，接受连接的电脑选择 Remote。两端使用相同源码和不同运行目录。仅在可信网络中按[配对指南](docs/operations.md#远程桌面桥接)操作。切勿提交连接密钥或共享运行目录。

## 开发

- `src/` 包含入口、默认设置和九个功能模块。个人覆盖配置见 [config/examples](config/examples)。
- `bridge/` 包含 .NET 10 Windows 桌面面板、服务与单元测试。
- `scripts/` 负责验证、部署、备份和卸载。`npm run assets` 单独校验素材。[图标预览、来源与重建](assets/source/README.md)
- `npm test` 执行素材校验、语法检查、桥接测试和隔离回归。测试会在临时目录模拟文件锁和失败回滚。
- `npm run ahkbridge:publish` 生成本地 Release 构建，`npm run test:install` 在临时目录验证完整安装与卸载。两者均需已有 Git 提交。
- 修改热键前请阅读[单键误触发复盘](docs/capslock-layer-recovery.md)。真机键盘、面板与双机验收见[清单](docs/review-and-acceptance.md)。

## 设计来源与许可

CapsLock 作为功能层的设计借鉴了 [Vonng/Capslock](https://github.com/Vonng/Capslock) 的思路。当前实现以 AutoHotkey v2 和 .NET 为基础。许可见 [Apache-2.0](LICENSE) 和 [NOTICE](NOTICE)。解释器与 .NET 运行时由用户自行安装。
