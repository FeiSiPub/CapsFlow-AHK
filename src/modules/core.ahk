; 初始化统一在入口加载完所有模块后执行。
InitializeCapsLockPlus() {
    global g_ShowKeyHints, g_ShowDebugTooltips, g_Paths
    ResetCapsLockPress()
    SendMode "Input"
    SetWorkingDir A_ScriptDir
    SetTitleMatchMode "RegEx"
    SetNumlockState "AlwaysOn"
    SetCapsLockState "Off"
    CoordMode "Mouse", "Screen"
    DetectHiddenWindows true
    SetScrollLockState "Off"

    g_ShowKeyHints := false
    g_ShowDebugTooltips := true
    g_Paths := GetConfiguredPaths()
    A_IconTip := "CapsFlow v" . GetCapsLockPlusVersion() . (IsCurrentProcessUiAccess() ? " (UIAccess)" : "")
    if FileExist(g_Paths["TrayIcon"])
        TraySetIcon(g_Paths["TrayIcon"])
    ShowStartupNotification()
    InitializeSessionMonitor()
    InitializeRemoteBridge()
    if GetUiSettings()["StartupSoundEnabled"]
        SetTimer(IntroSound.Bind(g_Paths["StartupSound"]), -1)
}

; 读取当前进程令牌的 TokenUIAccess (26) 标志，区分普通权限与跨提权窗口的 UIAccess 模式。
IsCurrentProcessUiAccess() {
    static cached := -1
    if cached != -1
        return cached
    hToken := 0
    if !DllCall("advapi32\OpenProcessToken", "Ptr", DllCall("kernel32\GetCurrentProcess", "Ptr"), "UInt", 0x0008, "Ptr*", &hToken, "Int") || !hToken {
        cached := false
        return false
    }
    try {
        uiAccess := 0
        returned := 0
        if DllCall("advapi32\GetTokenInformation", "Ptr", hToken, "Int", 26, "UInt*", &uiAccess, "UInt", 4, "UInt*", &returned, "Int")
            cached := (uiAccess != 0)
        else
            cached := false
    } finally {
        DllCall("kernel32\CloseHandle", "Ptr", hToken)
    }
    return cached
}

; 一次按压只有一个状态对象。取消时整体丢弃，迟到的组合键和 Up 均不能重新启用功能层。
ResetCapsLockPress() {
    global g_CapsLockPress
    g_CapsLockPress := 0
    SetTimer(WatchCapsLockPress, 0)
}

BeginCapsLockPress(modified := false, priorKey := "") {
    global g_CapsLockPress
    if !GetKeyState("CapsLock", "P")
        return
    now := A_TickCount
    if g_CapsLockPress && IsCapsLockContextCurrent(g_CapsLockPress) {
        ; 重复按下只刷新活动时间，不能重置 Esc 计时或清除已使用标记。
        ; 若重复前穿插过其他按键或附加了修饰键，锁定为已使用，防止自动重复覆盖 A_PriorKey 后误发 Esc。
        if modified || (priorKey != "" && priorKey != "CapsLock")
            g_CapsLockPress.Used := true
        g_CapsLockPress.LastActivity := now
        return
    }
    ; 首次按下时的 A_PriorKey 可能来自上一次输入，只有重复按下时才用它判断组合。
    ; Started 固定用于判断短按 Esc。LastActivity 可由 CapsLock 重复按下和连续导航续期。
    hwnd := WinActive("A")
    g_CapsLockPress := {Started: now, LastActivity: now, Used: modified,
        Window: hwnd, RemoteDesktop: IsRemoteDesktopActive(hwnd), HeldActions: Map()}
    SetTimer(WatchCapsLockPress, 100)
}

IsCapsLockContextCurrent(press) {
    ; 脚本与钩子都没收到 Up 时，普通字母不能反复延长旧按压。允许持续导航。
    static idleTimeout := 5000
    idle := A_TickCount - press.LastActivity
    if idle < 0 || idle >= idleTimeout
        return false
    ; 普通本地应用之间可连续操作。进入、离开或更换 mstsc 窗口时，旧按压作废。
    hwnd := WinActive("A")
    return hwnd = press.Window || (!press.RemoteDesktop && !IsRemoteDesktopActive(hwnd))
}

; 所有 CapsLock 热键在 #HotIf 选路时统一判断，条件不成立时由当前应用接收原键。
; RDP 切窗可能丢失 Up，钩子仍报告物理按下。必须同时有脚本记录，避免单按 E 误切应用。
IsCapsLockLayerActive() {
    global g_CapsLockPress
    if !IsSet(g_CapsLockPress) || !g_CapsLockPress
        return false
    if GetKeyState("CapsLock", "P") && IsCapsLockContextCurrent(g_CapsLockPress)
        return true
    ResetCapsLockPress()
    return false
}

WatchCapsLockPress() {
    global g_CapsLockPress
    if !g_CapsLockPress
        return
    ; 钩子可能已看见松键，而 *CapsLock Up 仍在排队。给正常短按保留发送 Esc 的机会。
    if !g_CapsLockPress.Used && !GetKeyState("CapsLock", "P")
        && A_TickCount - g_CapsLockPress.Started < GetUiSettings()["CapsLockEscapeTimeout"]
        return
    IsCapsLockLayerActive()
}

MarkCapsLockCombo(navigation := false) {
    global g_CapsLockPress
    if g_CapsLockPress {
        g_CapsLockPress.Used := true
        if navigation
            g_CapsLockPress.LastActivity := A_TickCount
    }
}

; 用于每次按下只执行一次的动作。需要连发的导航键走 SendNavigation。
; 例如在 Codex 按 CapsLock+0 打开帮助后，重复事件可能命中通用映射。两处须传入相同的 key。
RunCapsLockAction(key, action) {
    global g_CapsLockPress
    press := g_CapsLockPress
    if !press || press.HeldActions.Has(key)
        return
    MarkCapsLockCombo()
    press.HeldActions[key] := true
    try {
        action.Call()
        ; T1 超时只表示尚未观察到松键。此时退出会让长按超过一秒的动作再次触发。
        ; 等待期间可能丢失 Up 或开始新按压，先核对对象身份，再检查原按压是否仍有效。
        while g_CapsLockPress = press && IsCapsLockLayerActive() {
            if KeyWait(key, "T1")
                break
        }
    } finally {
        ; 只清理原按压中的这个键，保留同时按住的其他动作键和新按压的记录。
        press.HeldActions.Delete(key)
    }
}

EndCapsLockPress(priorKey) {
    global g_CapsLockPress
    press := g_CapsLockPress
    if !press
        return false
    ResetCapsLockPress()
    settings := GetUiSettings()
    return settings["EnableCapsLockEscape"]
        && IsCapsLockTap(A_TickCount - press.Started, settings["CapsLockEscapeTimeout"], press.Used, priorKey)
        && IsCapsLockContextCurrent(press)
}

IsCapsLockTap(duration, timeout, usedInCombo, priorKey) {
    ; 未配置为热键的按键也会消费这次 CapsLock，避免松手后额外取消操作。
    return duration >= 0 && duration < timeout && !usedInCombo && priorKey = "CapsLock"
}

IsOnlyCtrlPressed() {
    return GetKeyState("Ctrl", "P") && !GetKeyState("Alt", "P")
        && !GetKeyState("Shift", "P") && !GetKeyState("LWin", "P") && !GetKeyState("RWin", "P")
}

IsOnlyAltPressed() {
    return GetKeyState("Alt", "P") && !GetKeyState("Ctrl", "P")
        && !GetKeyState("Shift", "P") && !GetKeyState("LWin", "P") && !GetKeyState("RWin", "P")
}

SendNavigation(baseKey, ctrlKey := "", altKey := "", shiftKey := "") {
    MarkCapsLockCombo(true)  ; 长按导航期间保持功能层，不改变短按 Esc 的起点。

    isCtrl := GetKeyState("Ctrl", "P")
    isShift := GetKeyState("Shift", "P") || GetKeyState("Alt", "P")

    ; 构建发送字符串
    sendStr := ""
    if (isCtrl && isShift) {
        sendStr := "+^" . (shiftKey != "" ? shiftKey : baseKey)
    } else if (isCtrl) {
        sendStr := "^" . (ctrlKey != "" ? ctrlKey : baseKey)
    } else if (isShift) {
        sendStr := "+" . (altKey != "" ? altKey : baseKey)
    } else {
        sendStr := baseKey
    }

    Send(sendStr)
}
