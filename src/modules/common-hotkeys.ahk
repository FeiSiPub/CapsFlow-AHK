#HotIf

*CapsLock::BeginCapsLockPress(GetKeyState("Ctrl", "P") || GetKeyState("Alt", "P")
    || GetKeyState("Shift", "P") || GetKeyState("LWin", "P") || GetKeyState("RWin", "P"), A_PriorKey)
*CapsLock Up::
{
    if EndCapsLockPress(A_PriorKey)
        Send("{Esc}")
}

#HotIf IsCapsLockLayerActive()

;#region === CapsLock 基础功能 ===

; 用物理扫描码识别 Esc 下方的 ` / ~ 键，兼容 RDP 两端的键盘布局差异。
*sc029::
{
    MarkCapsLockCombo()

    ; 检查是否按住Alt键来切换按键提示模式
    if GetKeyState("Alt", "P") {
        global g_ShowKeyHints
        g_ShowKeyHints := !g_ShowKeyHints
        if (g_ShowKeyHints) {
            ShowNotification("按键提示模式", "已开启 - 将显示所有按键功能", 2000, "success")
        } else {
            ShowNotification("按键提示模式", "已关闭 - 隐藏按键功能提示", 2000, "info")
        }
    } else {
        ; 切换当前会话的锁定状态，让 Windows 保留对后续状态同步的控制。
        capsEnabled := !GetKeyState("CapsLock", "T")
        SetCapsLockState(capsEnabled)
        if capsEnabled
            ShowNotification("CapsLock开启", "大写锁定", 1500, "warning")
        else
            ShowNotification("CapsLock关闭", "启用CapsLock+组合键", 1500, "success")
    }

    KeyWait("sc029")
}

;--- 虚拟桌面与双屏管理 ---
*Up::
{
    MarkCapsLockCombo()
    Send("#^{Left}")     ; 虚拟桌面：切换到左侧桌面
}
*Down::
{
    MarkCapsLockCombo()
    Send("#^{Right}")    ; 虚拟桌面：切换到右侧桌面
}
*Left::
{
    MarkCapsLockCombo()
    Send("#+{Left}")     ; 双屏管理：移动当前窗口到左屏
}
*Right::
{
    MarkCapsLockCombo()
    Send("#+{Right}")    ; 双屏管理：移动当前窗口到右屏
}
;#endregion

;===============================================================================
;#region === CapsLock 导航功能 ===

;--- 方向键导航 (I/J/K/L) ---
; CapsLock + j/k/l/i = 左/下/右/上
; 支持 Ctrl、Alt 修饰键组合 - 使用优化的函数
*j:: {
    ShowKeyHint("CapsLock + J", "向左移动光标")
    SendNavigation("{Left}")
}
*k:: {
    ShowKeyHint("CapsLock + K", "向下移动光标")
    SendNavigation("{Down}")
}
*l:: {
    ShowKeyHint("CapsLock + L", "向右移动光标")
    SendNavigation("{Right}")
}
*i:: {
    ShowKeyHint("CapsLock + I", "向上移动光标")
    SendNavigation("{Up}")
}

*Space:: {
    ShowKeyHint("CapsLock + Space", "向右移动光标")
    SendNavigation("{Right}")
}

;--- Home/End 导航 ---
; CapsLock + o/p = Home/End
; 支持 Ctrl、Alt 修饰键组合 - 使用优化的函数
*o:: {
    ShowKeyHint("CapsLock + O", "跳转到行首 (Home)")
    SendNavigation("{Home}")
}
*p:: {
    ShowKeyHint("CapsLock + P", "跳转到行尾 (End)")
    SendNavigation("{End}")
}

;#endregion

;===============================================================================
;#region === CapsLock 编辑功能 ===

;--- 右键菜单增强 ---
*Enter::  ;和Enter组合
{
    MarkCapsLockCombo()
    Send("{AppsKey}")
    KeyWait("Enter")
}

;--- 编辑快捷键 ---
*Backspace::
{
    MarkCapsLockCombo()
    delModifiers := (GetKeyState("Ctrl", "P") ? "^" : "") . (GetKeyState("Shift", "P") ? "+" : "")
    Send(delModifiers . "{Del}")  ;删除（保留 Ctrl / Shift 组合）
}

; +BackSpace 的匹配优先级高于 *Backspace。旧映射须排除功能层，
; 否则开启该选项后，Shift+CapsLock+Backspace 会丢失 Shift，无法发送预期的 Shift+Delete。
#HotIf GetUiSettings()["EnableShiftBackspaceDelete"] && !IsCapsLockLayerActive()
+BackSpace:: Send("{Del}")
#HotIf IsCapsLockLayerActive()

*,::  ;双引号
{
    MarkCapsLockCombo()
    ShowKeyHint("CapsLock + ,", "插入双引号")
    SendText('""')
    Send("{Left}")   ; 插入双引号并自动居中光标
}

*.::   ;句号
{
    MarkCapsLockCombo()
    ShowKeyHint("CapsLock + .", "删除前一个单词 (Ctrl+BackSpace)")
    Send("^{BackSpace}")   ;Ctrl+BackSpace
}

*`;::  ;分号
{
    MarkCapsLockCombo()
    ShowKeyHint("CapsLock + 分号", "插入注释符号")
    SendText("// ")  ; 正确转义输出双斜杠
}


*n::       ;等于, #ToDo
{
    MarkCapsLockCombo()
    if !GetKeyState("Alt", "P")
    {
        SendText("=") ;等于
    }
    else
    {
        SendText("{}")
        Send("{Left}") ; 插入成对大括号并自动居中光标
    }
}

*m::       ;下划线 #ToDo
{
    MarkCapsLockCombo()
    if !GetKeyState("Alt", "P")
    {
        SendText("_")
    }
    else
    {
        SendText("m_")
    }
}
;#endregion

;===============================================================================

; D 和 E 始终在当前电脑切换应用，全屏 RDP 内由远程电脑处理。
d::
{
    RunCapsLockAction("d", ToggleCodex)
}

e::
{
    RunCapsLockAction("e", ToggleSublimeText)
}

*a:: ; 全局 Antigravity；Alt 组合切换 IDE，包含 VS 环境。
{
    RunCapsLockAction("a", ToggleAntigravity)
}

*Tab:: ; 往返切换，按住 Ctrl 时轮转
{
    MarkCapsLockCombo()
    if GetKeyState("Ctrl", "P") {
        isReverse := GetKeyState("Shift", "P")
        hint := isReverse ? "Ctrl + Shift + CapsLock + Tab" : "Ctrl + CapsLock + Tab"
        ShowKeyHint(hint, isReverse ? "远程桌面: 上一条会话" : "远程桌面: 下一条会话")
        DispatchRemoteDesktopAction(isReverse ? "rdp-cycle-prev" : "rdp-cycle-next")
    } else {
        ShowKeyHint("CapsLock + Tab", "切换远程桌面焦点")
        DispatchRemoteDesktopAction("rdp-focus-toggle")
    }
    ; 焦点已经转移，动作键的 Up 也可能由另一端接收。
    KeyWait("Tab", "T1")
}

*T:: ;启动TickTick
{
    RunCapsLockAction("t", () => ActivateTickTick(GetKeyState("Alt", "P")))
}

; 远程桌面由操作电脑调度。Ctrl + CapsLock + X 留给 Codex 归档，非 Codex 窗口消费避免误触发剪切。
^x::
{
    MarkCapsLockCombo()
    KeyWait("x", "T1")
}

x::
{
    MarkCapsLockCombo()
    ShowKeyHint("CapsLock + X", "远程桌面: 唤回 / 最小化")
    DispatchRemoteDesktopAction("rdp-toggle")
    KeyWait("x", "T1")
}

+x::
{
    MarkCapsLockCombo()
    ShowKeyHint("Shift + CapsLock + X", "远程桌面: 穿梭看板 (OSD Switcher)")
    DispatchRemoteDesktopAction("rdp-switcher")
    KeyWait("x", "T1")
}

!x::
{
    MarkCapsLockCombo()
    ShowKeyHint("Alt + CapsLock + X", "远程桌面: 全部最小化")
    DispatchRemoteDesktopAction("rdp-minimize-all")
    KeyWait("x", "T1")
}

; Win+H 已禁用 (原OneNote功能)

;Win+T
#HotIf
#T::
{
	DetectHiddenWindows true
	If !WinExist("ahk_class TTOTAL_CMD")
		RunConfiguredApp("Total Commander")
	Else
		If !WinActive("ahk_class TTOTAL_CMD")
			WinActivate()
		Else
			WinMinimize()
}


;Win+X ;屏蔽系统的X,系统的默认功能是 打开开始菜单按钮的邮件菜单
;#X:: ; ToDo 屏蔽系统的X


#F:: ;Win+F 启动Everything
{
    DetectHiddenWindows true
    If !WinExist("ahk_class EVERYTHING")
        RunConfiguredApp("Everything")
    Else
        If !WinActive("ahk_class EVERYTHING")
            WinActivate()
        Else
            WinMinimize()
}

#HotIf IsCapsLockLayerActive()
*0::                   ; Show Help Window
{
    RunCapsLockAction("0", ShowContextHelp)
    ShowContextHelp() {
        ShowKeyHint("CapsLock + 0", "显示帮助窗体")
        if IsRemoteDesktopActive()
            ShowHelpWindow("远程桌面")
        else
            ShowHelpWindow()
    }
}

#HotIf IsCapsLockLayerActive()
*q::
{
    RunCapsLockAction("q", ToggleFullScreen)
}

#HotIf IsCapsLockLayerActive()
*b::
{
    RunCapsLockAction("b", SwitchSublime)
    SwitchSublime() {
        if GetKeyState("Alt", "P")
            return
        ShowKeyHint("CapsLock + B", "启动/切换 Sublime Text")
        ToggleSublimeText()
    }
}

; 文件管理场景且 Ditto 正在运行时才使用剪贴板重定向。
#HotIf !IsCapsLockLayerActive() && IsDittoRedirectActive()
^sc029::
{
    Send("#^+{sc029}")
    KeyWait("sc029")
}
#HotIf

#HotIf
