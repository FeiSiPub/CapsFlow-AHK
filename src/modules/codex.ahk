;===============================================================================
; Codex 专属工效学增强模块 (modules/codex.ahk)
; OpenAI Codex 桌面客户端的高频快捷键封装与操作增强
; 官方文档依据: https://learn.chatgpt.com/docs/app/commands
; 适用目标: 官方 OpenAI.Codex 包窗口
; 约定: 模块开头显式开启 #HotIf IsCapsLockLayerActive() && IsCodexActive()，末尾显式重置 #HotIf
;===============================================================================

#HotIf IsCapsLockLayerActive() && IsCodexActive()

; -----------------------------------------------------------------------------
; 1. 会话物理路径提取 (Path Extraction)
; -----------------------------------------------------------------------------

; CapsLock + Y: 复制会话路径 (Copy Conversation Path - Codex only)
; 官方快捷键: Ctrl + Alt + Shift + C (反人类四键大跨度杂技组合)
; 封装后: CapsLock + Y 两键优雅直达
; Alt + CapsLock + Y: 复制会话深层链接 (Copy Chat Deep Link)
; 官方快捷键: Ctrl + Alt + L
*y::
{
    MarkCapsLockCombo()
    if !GetKeyState("Alt", "P")
    {
        ShowKeyHint("CapsLock + Y", "Codex: 复制会话路径 (Ctrl+Alt+Shift+C)")
        Send("^!+c")
    }
    else
    {
        ShowKeyHint("Alt + CapsLock + Y", "Codex: 复制深层链接 (Ctrl+Alt+L)")
        Send("^!l")
    }
}

; -----------------------------------------------------------------------------
; 2. 会话穿梭与列表导航 (Chats Navigation)
; -----------------------------------------------------------------------------

; CapsLock + [ : 切换到上一个对话或标签 (Previous Chat or Tab)
; 官方快捷键: Ctrl + Shift + [ / Ctrl + Shift + Tab / Ctrl + Page Up
; 对齐 Visual Studio 的 CapsLock + [ 上一位置记忆模型
*[::
{
    MarkCapsLockCombo()
    ShowKeyHint("CapsLock + [", "Codex: 上一个会话/标签 (Ctrl+Shift+[)")
    Send("^+[")
}

; CapsLock + ] : 切换到下一个对话或标签 (Next Chat or Tab)
; 官方快捷键: Ctrl + Shift + ] / Ctrl + Tab / Ctrl + Page Down
; 对齐 Visual Studio 的 CapsLock + ] 下一位置记忆模型
*]::
{
    MarkCapsLockCombo()
    ShowKeyHint("CapsLock + ]", "Codex: 下一个会话/标签 (Ctrl+Shift+])")
    Send("^+]")
}

; -----------------------------------------------------------------------------
; 3. 会话生命周期与任务管理 (Chats Lifecycle & Management)
; -----------------------------------------------------------------------------

; CapsLock + R: 重命名当前会话 (Rename Chat)
; 官方快捷键: Ctrl + Alt + R
; 对齐 Visual Studio 的 CapsLock + R 符号重命名心智模型
*r::
{
    MarkCapsLockCombo()
    ShowKeyHint("CapsLock + R", "Codex: 重命名会话 (Ctrl+Alt+R)")
    Send("^!r")
}

; Ctrl + CapsLock + X: 归档当前会话 (Archive Chat)
; 官方快捷键: Ctrl + Shift + A
^x::
{
    MarkCapsLockCombo()
    if IsOnlyCtrlPressed()
    {
        ShowKeyHint("Ctrl + CapsLock + X", "Codex: 归档当前会话 (Ctrl+Shift+A)")
        Send("^+a")
    }
    KeyWait("x")
}

; CapsLock + P: 保持文本导航 End；Alt 组合触发置顶/固定会话 (Pin or Unpin Chat)
; 官方快捷键: Ctrl + Alt + P
*p::
{
    MarkCapsLockCombo()
    if IsOnlyAltPressed()
    {
        ShowKeyHint("Alt + CapsLock + P", "Codex: 置顶/取消置顶 (Ctrl+Alt+P)")
        Send("^!p")
        KeyWait("p")
    }
    else
    {
        ShowKeyHint("CapsLock + P", "跳转到行尾 (End)")
        SendNavigation("{End}")
    }
}

; CapsLock + O: 保持文本导航 Home；Alt 组合打开项目选择器 (Open Project Picker)
; 官方快捷键: Ctrl + Alt + Shift + O (反人类四键大跨度组合)
*o::
{
    MarkCapsLockCombo()
    if IsOnlyAltPressed()
    {
        ShowKeyHint("Alt + CapsLock + O", "Codex: 项目选择器 (Ctrl+Alt+Shift+O)")
        Send("^!+o")
        KeyWait("o")
    }
    else
    {
        ShowKeyHint("CapsLock + O", "跳转到行首 (Home)")
        SendNavigation("{Home}")
    }
}

; Ctrl + CapsLock + W: 关闭其他标签页 (Close Other Tabs)
; 官方快捷键: Ctrl + Alt + W
*w::
{
    MarkCapsLockCombo()
    if IsOnlyCtrlPressed()
    {
        ShowKeyHint("Ctrl + CapsLock + W", "Codex: 关闭其他标签页 (Ctrl+Alt+W)")
        Send("^!w")
    }
    KeyWait("w")
}

; -----------------------------------------------------------------------------
; 4. 视图分栏与审查面板 (Review & Views)
; -----------------------------------------------------------------------------

; CapsLock + B: 切换会话与标签页/审查分栏 (Switch Between Chat and Tabs)
; 官方快捷键: Ctrl + Alt + B
; Alt + CapsLock + B: 循环切换工作区布局 (Cycle Workspace Layouts)
; 官方快捷键: Ctrl + Shift + B
*b::
{
    RunCapsLockAction("b", SwitchCodexView)
    SwitchCodexView() {
        if !GetKeyState("Alt", "P") {
            ShowKeyHint("CapsLock + B", "Codex: 切换会话/标签视图 (Ctrl+Alt+B)")
            Send("^!b")
        } else {
            ShowKeyHint("Alt + CapsLock + B", "Codex: 循环工作区布局 (Ctrl+Shift+B)")
            Send("^+b")
        }
    }
}

; CapsLock + G: 打开 Review / 变更审查面板 (Open Review Tab - Codex only)
; 官方快捷键: Ctrl + Shift + G
*g::
{
    MarkCapsLockCombo()
    ShowKeyHint("CapsLock + G", "Codex: 变更审阅面板 (Ctrl+Shift+G)")
    Send("^+g")
}

; -----------------------------------------------------------------------------
; 5. 数字键会话直达 (Chat Number Switching: 1-9)
; -----------------------------------------------------------------------------
; CapsLock + 1..9: 快速跳转到第 1~9 个会话 (Go to Chat 1–9: Ctrl+1–9)
; Alt + CapsLock + 1..6: 快速跳转到最近第 1~6 个会话 (Open Recent Chat 1–6: Ctrl+Alt+1–6)
*1:: HandleCodexThreadSwitch(1)
*2:: HandleCodexThreadSwitch(2)
*3:: HandleCodexThreadSwitch(3)
*4:: HandleCodexThreadSwitch(4)
*5:: HandleCodexThreadSwitch(5)
*6:: HandleCodexThreadSwitch(6)
*7:: HandleCodexThreadSwitch(7)
*8:: HandleCodexThreadSwitch(8)
*9:: HandleCodexThreadSwitch(9)

HandleCodexThreadSwitch(num) {
    MarkCapsLockCombo()
    if !GetKeyState("Alt", "P")
    {
        ShowKeyHint("CapsLock + " . num, "Codex: 切换到会话 " . num . " (Ctrl+" . num . ")")
        Send("^" . num)
    }
    else
    {
        if (num <= 6)
        {
            ShowKeyHint("Alt + CapsLock + " . num, "Codex: 最近会话 " . num . " (Ctrl+Alt+" . num . ")")
            Send("^!" . num)
        }
        else
        {
            ShowKeyHint("Alt + CapsLock + " . num, "Codex: 切换到会话 " . num . " (Ctrl+" . num . ")")
            Send("^" . num)
        }
    }
}

; -----------------------------------------------------------------------------
; 6. 快捷键帮助与官方速查入口 (Help & Official Shortcuts)
; -----------------------------------------------------------------------------

; CapsLock + 0: 打开 CapsLock+ 帮助窗口并直达「Codex 增强」分类
; Alt + CapsLock + 0: 呼出 ChatGPT/Codex 官方原生快捷键面板 (Ctrl + /)
; 官方快捷键: Ctrl + / (Show shortcuts / 官方全量快捷键速查)
*0::
{
    RunCapsLockAction("0", ShowCodexShortcuts)
    ShowCodexShortcuts() {
        if !GetKeyState("Alt", "P") {
            ShowKeyHint("CapsLock + 0", "Codex: 快捷键速查 (Codex 增强)")
            ShowCodexHelpWindow()
        } else {
            ShowKeyHint("Alt + CapsLock + 0", "Codex: 官方原生快捷键 (Ctrl+/)")
            Send("^/")
        }
    }
}

#HotIf ; 重置条件
