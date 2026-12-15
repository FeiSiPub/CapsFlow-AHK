---
name: autohotkey-bridge-ops
description: CapsFlow 的独立安装、双机配对、版本验证与故障排查。
---

# CapsFlow 运维

先读 [部署指南](../../../docs/operations.md) 和 [验收表](../../../docs/review-and-acceptance.md)。仅在明确要求时操作真实运行目录。源码预检使用 npm run check:autohotkey。日常更新按现有角色执行 npm run install:autohotkey。首次安装明确选择 Host 或 Remote。

- Host 发起 RDP，按需监听 19847，向本机脚本投递白名单指令。Remote 在当前会话处理应用热键，使用反向请求切换操作电脑窗口，无需开启入站监听。保留 4.0.3 配对协议头，保留物理扫描码 sc029 处理大小写。
- 连接故障先检查角色、监听、物理网卡与目标地址。避免将对端地址作为本机绑定地址，避免使用虚拟网卡或 TUN 地址。不要打印密钥或擅自修改防火墙。
- 启动后立即退出时，检查 Windows 作业对象、解释器版本及脚本日志。通过受管脚本或桌面快捷方式启动，不按进程名批量终止。
- 版本以 src/config.ahk、AhkBridge.csproj 和 package.json 为准。发布前执行 npm test、npm run ahkbridge:publish 和 npm run test:install。核对检出提交、编译目录、运行目录及监听进程，分别记录结果。
- 回滚依据部署清单。禁止提交 role.txt、INI、个人热字串、安装备份与编译产物。
