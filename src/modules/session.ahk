;===============================================================================
; Windows 会话管理与电源控制模块 (Session & Power)
; Description: 会话变更时取消旧按压，按配置处理锁屏息屏
; 遵循规范: 只定义函数，不注册热键，由 InitializeSessionMonitor 统一启动
;===============================================================================
#Requires AutoHotkey v2.0

InitializeSessionMonitor() {
    ; 键盘状态恢复独立于锁屏息屏设置。仅监听当前会话，退出时对称注销。
    if DllCall("wtsapi32.dll\WTSRegisterSessionNotification", "Ptr", A_ScriptHwnd, "UInt", 0) {
        OnMessage(0x02B1, OnSessionChange)
        OnExit(UnregisterSessionMonitor)
    }
}

UnregisterSessionMonitor(*) {
    DllCall("wtsapi32.dll\WTSUnRegisterSessionNotification", "Ptr", A_ScriptHwnd)
}

OnSessionChange(wParam, lParam, msg, hwnd) {
    static WTS_SESSION_LOCK := 0x7
    ; 控制台、远程连接、锁定和解锁等边界都可能把松键交给另一端。取消不能补发 Esc。
    ResetCapsLockPress()

    if (wParam = WTS_SESSION_LOCK) {
        uiSettings := GetUiSettings()
        if (uiSettings.Get("EnableLockScreenDisplayOff", true)) {
            delayMs := uiSettings.Get("LockScreenOffDelayMs", 400)
            ; 异步定时器延迟触发，避免阻塞 AHK 主消息泵，且完美避开 Win11 LockApp 渲染重绘反弹
            SetTimer(AsyncTurnOffDisplays, -delayMs)
        }
    }
}

AsyncTurnOffDisplays() {
    TurnOffDisplays()
}

TurnOffDisplays() {
    ; SC_MONITORPOWER = 0xF170, 2 = Turn off display
    ; 向 Program Manager 发送关闭显示器信号
    SendMessage(0x0112, 0xF170, 2,, "Program Manager")
}
