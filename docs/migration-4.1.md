# 4.1.0 独立版迁移说明

## 使用方式

AHK 只交付源码。使用 AutoHotkey v2 x64 运行 [src/capsflow.ahk](../src/capsflow.ahk) 即可使用本机快捷键，无需 Node.js、.NET、部署工具或安装包。源码运行时自定义配置放在 src 下，资源从仓库 assets 读取。退出脚本后再切换到独立运行目录，避免同时注册两套键位。

需要双机协同、部署和回滚时，按[运维指南](operations.md)执行。AhkBridge 独立编译。测试仅在本地执行，仓库不提供持续集成或自动打包。

| 项目 | 独立版本 |
| --- | --- |
| 源码 | src 下的统一入口、配置与九个模块 |
| 控制面板 | bridge 下的 .NET 10 Windows 应用 |
| 运行目录 | 默认 %LOCALAPPDATA%\CapsFlow\Runtime，可用 CAPSFLOW_DEST 覆盖 |
| 角色 | 每台机器自己的 role.txt，缺失时读取 CAPSFLOW_ROLE |
| 个人偏好 | local.ini 与 local.ahk，部署和卸载均保留 |
| 资源 | 从 4.1.0 升级后，AHK 使用绿色图标，AhkBridge 使用黄色图标。原版启动音默认开启，已有的静音设置继续生效。[图标和启动音](../assets/source/README.md) |
| 兼容性 | 保留 4.0.3 的桥接消息格式与剪贴板协议头。拒绝部署到含 AutoHotkey_*.ahk 的旧脚本目录 |
| 运行时 | 仓库不附带解释器或 .NET 运行时，部署可复制本机已有的 AHK 解释器 |

## 验收顺序

1. 执行 `npm test`，覆盖脚本语法、桥接、双角色键位、部署和失败回滚。
2. 已有本地提交时执行 `npm run ahkbridge:publish` 和 `npm run test:install`。后者只使用临时目录，不启动正式实例或写桌面快捷方式。
3. 在允许切换运行版本后，检查真实键盘的单按 E、CapsLock + E、松键后 E、锁屏、会话切换及托盘面板。完整测试清单见[验收表](review-and-acceptance.md)。
4. 双机实测包括初次配对、已配对复测、全屏切出以及再进入后的普通输入。未执行的真机测试不能用模拟结果替代。
