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
    A_IconTip := "CapsFlow v" . GetCapsLockPlusVersion()
    if FileExist(g_Paths["TrayIcon"])
        TraySetIcon(g_Paths["TrayIcon"])
    ShowStartupNotification()
    InitializeSessionMonitor()
    InitializeRemoteBridge()
    if GetUiSettings()["StartupSoundEnabled"]
        SetTimer(IntroSound.Bind(g_Paths["StartupSound"]), -1)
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

; 切窗后同一动作键可能命中另一个 #HotIf 变体。它们共享本次按压的记录，直到动作键松开。
RunCapsLockAction(key, action) {
    global g_CapsLockPress
    press := g_CapsLockPress
    if !press || press.HeldActions.Has(key)
        return
    MarkCapsLockCombo()
    press.HeldActions[key] := true
    try {
        action.Call()
        ; 超时只用于复查原按压。丢失动作键 Up 时，取消、过期或重新按下 CapsLock 都能结束等待。
        while g_CapsLockPress = press && IsCapsLockLayerActive() {
            if KeyWait(key, "T1")
                break
        }
    } finally {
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
