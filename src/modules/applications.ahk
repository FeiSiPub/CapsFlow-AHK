RunConfiguredApp(appName) {
    global g_Paths
    try {
        appPath := g_Paths[appName]
        if SubStr(appPath, 1, 6) = "shell:" {
            Run('explorer.exe "' . appPath . '"')
        } else {
            if !FileExist(appPath) {
                ShowNotification("应用启动失败", appName . "未找到:`n" . appPath, 3000, "error")
                return false
            }
            Run('"' . appPath . '"')
        }
        return true
    } catch Error as err {
        ShowNotification("应用启动失败", appName . ":`n" . err.Message, 3000, "error")
        return false
    }
}

FindConfiguredAppWindow(appName) {
    global g_Paths
    previousMatchMode := A_TitleMatchMode
    previousHiddenWindows := A_DetectHiddenWindows
    try {
        SetTitleMatchMode 2
        DetectHiddenWindows false
        for hwnd in WinGetList("ahk_exe " . g_Paths[appName]) {
            try {
                if !(WinGetExStyle(hwnd) & 0x80) && WinGetTitle(hwnd) != ""
                    return hwnd
            }
        }
    } finally {
        SetTitleMatchMode previousMatchMode
        DetectHiddenWindows previousHiddenWindows
    }
    return 0
}

ToggleConfiguredApp(appName) {
    try {
        appWindow := FindConfiguredAppWindow(appName)
        if !appWindow {
            RunConfiguredApp(appName)
            return
        }
        ; 最小化动画期间前台状态可能尚未更新，优先显式恢复。
        if WinGetMinMax(appWindow) = -1 {
            WinRestore(appWindow)
            WinActivate(appWindow)
        } else if WinActive(appWindow)
            WinMinimize(appWindow)
        else
            WinActivate(appWindow)
    } catch Error as err {
        ShowNotification(appName . "操作失败", err.Message, 3000, "error")
    }
}

; 启动切换和上下文热键使用同一身份判定，兼容包版本变化。
IsCodexWindowIdentity(procPath, className) {
    return className = "Chrome_WidgetWin_1"
        && RegExMatch(procPath, "i)\\OpenAI\.Codex_[^\\]+\\app\\(?:ChatGPT|Codex)\.exe$") != 0
}

; 识别官方 Codex 桌面窗口，排除 ChatGPT、命令行进程及隐藏的辅助窗口。
FindCodexWindow() {
    previousMatchMode := A_TitleMatchMode
    previousHiddenWindows := A_DetectHiddenWindows
    try {
        SetTitleMatchMode 3
        DetectHiddenWindows false
        for hwnd in WinGetList("ahk_class Chrome_WidgetWin_1") {
            try {
                if !(WinGetExStyle(hwnd) & 0x80)
                    && IsCodexWindowIdentity(WinGetProcessPath(hwnd), WinGetClass(hwnd))
                    return hwnd
            }
        }
    } finally {
        SetTitleMatchMode previousMatchMode
        DetectHiddenWindows previousHiddenWindows
    }
    return 0
}

ToggleCodex() {
    try {
        codexWindow := FindCodexWindow()
        if codexWindow {
            if WinActive(codexWindow)
                WinMinimize(codexWindow)
            else
                WinActivate(codexWindow)
            return
        }

        ; 使用稳定的包应用标识启动，避免安装路径中的版本号随升级变化。
        RunConfiguredApp("Codex")
    } catch Error as err {
        ShowNotification("Codex操作失败", err.Message, 3000, "error")
    }
}

; 检查当前前台窗口是否为官方 Codex 桌面客户端
IsCodexActive() {
    activeHwnd := WinActive("A")
    if !activeHwnd
        return false
    try {
        if (WinGetExStyle(activeHwnd) & 0x80) ; 排除无标题工具浮窗 (WS_EX_TOOLWINDOW)
            return false
        return IsCodexWindowIdentity(WinGetProcessPath(activeHwnd), WinGetClass(activeHwnd))
    }
    return false
}

IsVisualStudioActive() {
    try {
        return WinGetProcessName("A") = "devenv.exe"
    }
    return false
}

; 文件管理和搜索场景沿用 Ditto 快捷键，编辑器保留自己的终端操作。
ShouldRedirectDitto(procName, dittoRunning) {
    static allowed := Map("explorer.exe", true, "everything.exe", true,
        "totalcmd.exe", true, "totalcmd64.exe", true)
    return dittoRunning && allowed.Has(StrLower(procName))
}

IsDittoRedirectActive() {
    try {
        return ShouldRedirectDitto(WinGetProcessName("A"), ProcessExist("Ditto.exe") != 0)
    }
    return false
}

; A 触发 Antigravity；Alt 组合或显式参数选择 IDE。
ToggleAntigravity(useIde := "") {
    resolvedIde := (useIde = "") ? GetKeyState("Alt", "P") : !!useIde
    ToggleConfiguredApp(resolvedIde ? "Antigravity IDE" : "Antigravity")
}

ToggleSublimeText() {
    ToggleConfiguredApp("Sublime Text")
}

ActivateTickTick(isPomodoro := false) {
    if !isPomodoro {
        previousHiddenWindows := A_DetectHiddenWindows
        try {
            DetectHiddenWindows true
            if !WinExist("ahk_exe TickTick.exe") {
                RunConfiguredApp("TickTick")
                return
            }
        } finally {
            DetectHiddenWindows previousHiddenWindows
        }
        Send("^!+O") ; TickTick中手工配置 Ctrl+Alt+Shift+O
    } else {
        Send("^!+P") ; TickTick中手工配置 Ctrl+Alt+Shift+P
    }
}

; ==============================================================================
; 全屏与沉浸视界智能调度器 (ToggleFullScreen)
; 智能适配 Visual Studio, VS Code, Antigravity, Antigravity IDE, Sublime Text, Codex 及通用应用
; ==============================================================================
ToggleFullScreen() {
    isAlt := GetKeyState("Alt", "P")
    activeHwnd := WinActive("A")
    if !activeHwnd {
        Send(isAlt ? "!+{Enter}" : "{F11}")
        return
    }

    procName := ""
    procPath := ""
    try {
        procName := WinGetProcessName(activeHwnd)
        procPath := WinGetProcessPath(activeHwnd)
    }

    ; 1. Visual Studio (devenv.exe)
    ; 原生全屏快捷键为 Shift+Alt+Enter (避免误触 F11 单步调试进入函数)
    if (procName = "devenv.exe") {
        ShowKeyHint("CapsLock + Q", "Visual Studio 全屏切换 (Shift+Alt+Enter)")
        Send("!+{Enter}")
        return
    }

    ; 2. Visual Studio Code (Code.exe / Code - Insiders.exe / VSCodium.exe)
    if (procName = "Code.exe" || procName = "Code - Insiders.exe" || procName = "VSCodium.exe") {
        if isAlt {
            ShowKeyHint("Alt + CapsLock + Q", "VS Code 禅模式 (Zen Mode)")
            Send("{Blind}{Alt up}")
            Send("^k")
            Sleep(40)
            Send("z")
        } else {
            ShowKeyHint("CapsLock + Q", "VS Code 全屏切换 (F11)")
            Send("{F11}")
        }
        return
    }

    ; 3. Antigravity IDE (Antigravity IDE.exe - Google 深度定制 VS Code 架构)
    if (procName = "Antigravity IDE.exe") {
        if isAlt {
            ShowKeyHint("Alt + CapsLock + Q", "Antigravity IDE 禅模式 (Zen Mode)")
            Send("{Blind}{Alt up}")
            Send("^k")
            Sleep(40)
            Send("z")
        } else {
            ShowKeyHint("CapsLock + Q", "Antigravity IDE 全屏切换 (F11)")
            Send("{F11}")
        }
        return
    }

    ; 4. Antigravity (Antigravity.exe - Google 官方客户端)
    if (procName = "Antigravity.exe") {
        if isAlt {
            ShowKeyHint("Alt + CapsLock + Q", "Antigravity 窗口最大化/还原")
            ToggleWindowMaximize(activeHwnd)
        } else {
            ShowKeyHint("CapsLock + Q", "Antigravity 全屏切换 (F11)")
            Send("{F11}")
        }
        return
    }

    ; 5. Sublime Text (sublime_text.exe)
    if (procName = "sublime_text.exe") {
        if isAlt {
            ShowKeyHint("Alt + CapsLock + Q", "Sublime Text 免打扰全屏 (Shift+F11)")
            Send("+{F11}")
        } else {
            ShowKeyHint("CapsLock + Q", "Sublime Text 全屏切换 (F11)")
            Send("{F11}")
        }
        return
    }

    ; 6. OpenAI Codex (ChatGPT.exe - 桌面客户端)
    if (procName = "ChatGPT.exe" || InStr(procPath, "OpenAI.Codex")) {
        if isAlt {
            ShowKeyHint("Alt + CapsLock + Q", "Codex 窗口最大化/还原")
            ToggleWindowMaximize(activeHwnd)
        } else {
            ShowKeyHint("CapsLock + Q", "Codex 全屏切换 (F11)")
            Send("{F11}")
        }
        return
    }

    ; 7. 通用窗口 / 浏览器 / 终端兜底
    if isAlt {
        ShowKeyHint("Alt + CapsLock + Q", "窗口最大化/还原切换")
        ToggleWindowMaximize(activeHwnd)
    } else {
        ShowKeyHint("CapsLock + Q", "通用全屏切换 (F11)")
        Send("{F11}")
    }
}

ToggleWindowMaximize(hwnd) {
    try {
        if WinGetMinMax(hwnd) = 1
            WinRestore(hwnd)
        else
            WinMaximize(hwnd)
    }
}


; ==============================================================================
; 远程桌面连接多窗口调度器 (Remote Desktop / mstsc.exe)
; 支持多机器进程精准识别、一键还原/最小化逃逸、多机器循环轮转穿梭与全量最小化
; ==============================================================================

GetRemoteDesktopWindows() {
    previousMatchMode := A_TitleMatchMode
    previousHiddenWindows := A_DetectHiddenWindows
    windows := []
    try {
        SetTitleMatchMode 2
        DetectHiddenWindows false
        ; 精确匹配活动会话窗体类名 TscShellContainerClass，排除启动配置对话框 (#32770)
        for hwnd in WinGetList("ahk_class TscShellContainerClass ahk_exe mstsc.exe") {
            try {
                if !(WinGetExStyle(hwnd) & 0x80) && WinGetTitle(hwnd) != ""
                    windows.Push(hwnd)
            }
        }
    } finally {
        SetTitleMatchMode previousMatchMode
        DetectHiddenWindows previousHiddenWindows
    }
    return windows
}

SortHwndsAscending(windows) {
    sorted := []
    for hwnd in windows {
        inserted := false
        for idx, existing in sorted {
            if (hwnd < existing) {
                sorted.InsertAt(idx, hwnd)
                inserted := true
                break
            }
        }
        if !inserted
            sorted.Push(hwnd)
    }
    return sorted
}

GetOrderedRemoteDesktopWindows() {
    return SortHwndsAscending(GetRemoteDesktopWindows())
}

GetRemoteDesktopHostName(hwnd) {
    try {
        title := WinGetTitle(hwnd)
        if RegExMatch(title, "i)^(?<Host>.+?)\s*-\s*(?:远程桌面连接|Remote Desktop Connection)", &match)
            return match["Host"]
        return title != "" ? title : "Remote Desktop"
    }
    return "Remote Desktop"
}

IsRemoteDesktopActive(activeHwnd := WinActive("A")) {
    if !activeHwnd
        return false
    try {
        if (WinGetExStyle(activeHwnd) & 0x80)
            return false
        procName := WinGetProcessName(activeHwnd)
        if (procName = "mstsc.exe") {
            className := WinGetClass(activeHwnd)
            if (className = "TscShellContainerClass")
                return true
        }
    }
    return false
}

GetRemoteDesktopSessions() {
    ; 按 HWND 稳定排序，确保多机看板 1~9 序号不随切换后的 Z-Order 洗牌
    windows := GetOrderedRemoteDesktopWindows()
    sessions := []
    activeHwnd := WinActive("A")
    for i, hwnd in windows {
        try {
            title := WinGetTitle(hwnd)
            host := GetRemoteDesktopHostName(hwnd)
            pid := WinGetPID(hwnd)
            minMax := WinGetMinMax(hwnd)
            isActive := (hwnd = activeHwnd)
            stateStr := minMax = -1 ? "最小化" : (isActive ? "活动中" : "正常")
            sessions.Push({
                Index: i,
                Hwnd: hwnd,
                Host: host,
                Title: title,
                Pid: pid,
                MinMax: minMax,
                IsActive: isActive,
                State: stateStr
            })
        }
    }
    return sessions
}

ActivateRemoteDesktop(hwnd) {
    try {
        if (WinGetMinMax(hwnd) = -1)
            WinRestore(hwnd)
        WinActivate(hwnd)
        return true
    } catch {
        return false
    }
}

IsLocalRdpFocusTarget(hwnd) {
    if (WinGetProcessName(hwnd) = "mstsc.exe" || !WinGetTitle(hwnd)
        || !(WinGetStyle(hwnd) & 0x10000000) || (WinGetExStyle(hwnd) & 0x08000080)
        || DllCall("GetWindow", "Ptr", hwnd, "UInt", 4, "Ptr"))
        return false
    if (WinGetClass(hwnd) ~= "^(Shell_TrayWnd|Shell_SecondaryTrayWnd|Progman|WorkerW)$")
        return false
    cloaked := 0
    ; 跳过其他虚拟桌面上被 DWM 隐藏的窗口。
    return DllCall("dwmapi\DwmGetWindowAttribute", "Ptr", hwnd, "UInt", 14, "UInt*", &cloaked, "UInt", 4, "Int") = 0 && !cloaked
}

FocusLocalWindowFromRdp(lastLocalHwnd) {
    candidates := WinGetList()
    if lastLocalHwnd
        candidates.InsertAt(1, lastLocalHwnd)
    minimized := []
    visited := Map()
    eligible := false
    for hwnd in candidates {
        if visited.Has(hwnd)
            continue
        visited[hwnd] := true
        try {
            if !IsLocalRdpFocusTarget(hwnd)
                continue
            eligible := true
            if WinGetMinMax(hwnd) = -1 {
                minimized.Push(hwnd)
                continue
            }
            WinActivate(hwnd)
            if WinActive(hwnd)
                return {Hwnd: hwnd, Eligible: true}
        }
    }
    ; 可见窗口优先。尚无可激活窗口时，按同一优先顺序还原本地应用。
    for hwnd in minimized {
        try {
            if !IsLocalRdpFocusTarget(hwnd)
                continue
            if WinGetMinMax(hwnd) = -1
                WinRestore(hwnd)
            WinActivate(hwnd)
            if WinActive(hwnd)
                return {Hwnd: hwnd, Eligible: true}
        }
    }
    return {Hwnd: 0, Eligible: eligible}
}

ToggleRemoteDesktopFocus(fromRemote := false) {
    static lastRdpHwnd := 0, lastLocalHwnd := 0
    activeHwnd := WinActive("A")
    try {
        ; 用同一次前台窗口快照判断是否为 RDP，并保存同一个窗口句柄。
        if IsRemoteDesktopActive(activeHwnd) {
            lastRdpHwnd := activeHwnd
            result := FocusLocalWindowFromRdp(lastLocalHwnd)
            if result.Hwnd {
                lastLocalHwnd := result.Hwnd
                ShowNotification("远程桌面焦点", "已切至操作电脑", 1200, "info", result.Hwnd)
            } else if !result.Eligible {
                ShowNotification("远程桌面焦点", "操作电脑没有可切换的应用窗口。", 2500, "warning")
            } else {
                ShowNotification("焦点切换失败", "Windows 未能激活操作电脑上的应用。", 2500, "warning")
            }
            return
        }
        ; 远程端发来的是切出意图。延迟到达时，不应把已在本地的用户切回 RDP。
        if fromRemote
            return

        sessions := GetRemoteDesktopWindows()
        if sessions.Length {
            target := sessions[1]
            for hwnd in sessions {
                if (hwnd = lastRdpHwnd) {
                    target := hwnd
                    break
                }
            }
            if ActivateRemoteDesktop(target) && WinActive(target) {
                if activeHwnd
                    lastLocalHwnd := activeHwnd
                ShowNotification("远程桌面焦点", "已切入: " . GetRemoteDesktopHostName(target), 1200, "success", target)
                return
            }
        } else {
            ShowNotification("远程桌面", "当前没有正在运行的远程桌面连接", 2000, "info")
            return
        }
    } catch Error as err {
        ShowNotification("焦点切换失败", err.Message, 2500, "warning")
        return
    }
    ShowNotification("焦点切换失败", "Windows 未能激活目标窗口。", 2500, "warning")
}

ToggleRemoteDesktop() {
    static lastMinimizedHwnd := 0
    try {
        activeHwnd := WinActive("A")
        rdpWindows := GetRemoteDesktopWindows()

        ; 场景 1: 当前已经在某个 RDP 窗体中 -> 先最小化回到本地桌面，短暂等待完成再按本地屏定位提示
        if (activeHwnd && IsRemoteDesktopActive()) {
            host := GetRemoteDesktopHostName(activeHwnd)
            WinMinimize(activeHwnd)
            lastMinimizedHwnd := activeHwnd
            Sleep(40)
            ShowNotification("远程桌面", "最小化: " . host, 1500, "info")
            return
        }

        ; 场景 2: 存在已连接的 RDP 窗体 -> 唤回首选/最近窗体
        if (rdpWindows.Length > 0) {
            ; 优先恢复刚才最小化的会话，避免多窗口时 Z-Order 变化切到另一台。
            target := rdpWindows[1]
            for hwnd in rdpWindows {
                if (hwnd = lastMinimizedHwnd) {
                    target := hwnd
                    break
                }
            }
            if !ActivateRemoteDesktop(target) {
                ShowNotification("远程桌面操作失败", "无法恢复会话，请从看板重新选择。", 2500, "warning")
                return
            }
            lastMinimizedHwnd := 0
            host := GetRemoteDesktopHostName(target)
            countText := rdpWindows.Length > 1 ? " (共 " . rdpWindows.Length . " 台)" : ""
            ShowNotification("远程桌面", "已切入: " . host . countText, 1500, "success")
            return
        }

        ; 场景 3: 尚未启动任何远程桌面 -> 启动 mstsc.exe
        ShowNotification("远程桌面", "启动系统远程桌面连接 (mstsc)...", 2000, "info")
        Run("mstsc.exe")
    } catch Error as err {
        ShowNotification("远程桌面操作失败", err.Message, 3000, "error")
    }
}

GetNextRemoteDesktopIndex(count, currentIndex, reverse := false) {
    if (count <= 0)
        return 0
    if reverse
        return (currentIndex <= 1 || currentIndex > count) ? count : currentIndex - 1
    return (currentIndex >= count || currentIndex = 0) ? 1 : currentIndex + 1
}

CycleRemoteDesktop(reverse := false) {
    try {
        ; 使用 HWND 稳定排序避免 Z-Order 变化导致 3 台以上机器只在最近两台之间死循环
        rdpWindows := GetOrderedRemoteDesktopWindows()
        if (rdpWindows.Length = 0) {
            ShowNotification("远程桌面", "当前没有正在运行的远程桌面连接", 2000, "warning")
            return
        }
        if (rdpWindows.Length = 1) {
            target := rdpWindows[1]
            host := GetRemoteDesktopHostName(target)
            ActivateRemoteDesktop(target)
            ShowNotification("远程桌面", "唯一活跃机器: " . host, 1500, "info")
            return
        }

        activeHwnd := WinActive("A")
        currentIndex := 0
        for i, hwnd in rdpWindows {
            if (hwnd = activeHwnd) {
                currentIndex := i
                break
            }
        }

        nextIndex := GetNextRemoteDesktopIndex(rdpWindows.Length, currentIndex, reverse)
        target := rdpWindows[nextIndex]
        host := GetRemoteDesktopHostName(target)

        ActivateRemoteDesktop(target)
        direction := reverse ? " ◀ " : " ▶ "
        ShowNotification("远程桌面穿梭 (" . nextIndex . "/" . rdpWindows.Length . ")" . direction, host, 1500, "success")
    } catch Error as err {
        ShowNotification("远程桌面切换失败", err.Message, 3000, "error")
    }
}

MinimizeAllRemoteDesktops() {
    try {
        rdpWindows := GetRemoteDesktopWindows()
        if (rdpWindows.Length = 0) {
            ShowNotification("远程桌面", "当前没有正在运行的远程桌面连接", 1500, "info")
            return
        }
        for hwnd in rdpWindows {
            try WinMinimize(hwnd)
        }
        ShowNotification("远程桌面", "已将 " . rdpWindows.Length . " 台远程机器全部最小化", 1500, "success")
    } catch Error as err {
        ShowNotification("远程桌面最小化失败", err.Message, 3000, "error")
    }
}

; ==============================================================================
; 反向 RDP 调度桥接：远程电脑处理本机热键，通过操作电脑的 AhkBridge 请求切窗。
; ==============================================================================

GetRemoteBridgeIniPath() {
    return A_ScriptDir . "\remote-bridge.ini"
}

IsIniTrue(value) {
    normalized := StrLower(Trim(value))
    return (normalized = "true" || normalized = "1" || normalized = "yes")
}

IsSupportedRemoteBridgeAction(action) {
    static supported := Map(
        "rdp-toggle", true,
        "rdp-focus-toggle", true,
        "rdp-cycle-next", true,
        "rdp-cycle-prev", true,
        "rdp-minimize-all", true,
        "rdp-switcher", true
    )
    return supported.Has(StrLower(Trim(action)))
}

DispatchRemoteDesktopAction(action, fromRemote := false) {
    normalized := StrLower(Trim(action))
    if !IsSupportedRemoteBridgeAction(normalized)
        return false
    ; 延迟的切出请求到达时，用户可能已在本地开始了下一次按压。
    if fromRemote && normalized = "rdp-focus-toggle" && !IsRemoteDesktopActive()
        return false
    ; 发送端、操作电脑本地热键和桥接接收端都在移交键盘前取消按压，不能依赖切窗后收到 Up。
    ResetCapsLockPress()
    if !fromRemote && IsRemoteRole()
        return SendRemoteBridgeToHost(normalized)

    switch normalized {
        case "rdp-toggle":
            ToggleRemoteDesktop()
        case "rdp-focus-toggle":
            ToggleRemoteDesktopFocus(fromRemote)
        case "rdp-cycle-next":
            CycleRemoteDesktop(false)
        case "rdp-cycle-prev":
            CycleRemoteDesktop(true)
        case "rdp-minimize-all":
            MinimizeAllRemoteDesktops()
        case "rdp-switcher":
            ShowRemoteDesktopSwitcher()
    }
}

IsRemoteSession() {
    ; SM_REMOTESESSION = 0x1000
    return DllCall("user32\GetSystemMetrics", "Int", 0x1000, "Int") != 0
}

GetRdpClientName() {
    pBuffer := 0
    bytesReturned := 0
    ; WTS_CURRENT_SERVER_HANDLE = 0, WTS_CURRENT_SESSION = -1 (0xFFFFFFFF), WTSClientName = 10
    if !DllCall("wtsapi32\WTSQuerySessionInformationW", "Ptr", 0, "UInt", 0xFFFFFFFF, "Int", 10, "Ptr*", &pBuffer, "UInt*", &bytesReturned, "Int") || !pBuffer
        return ""
    try {
        return Trim(StrGet(pBuffer, "UTF-16"))
    } finally {
        DllCall("wtsapi32\WTSFreeMemory", "Ptr", pBuffer)
    }
}

GetRdpClientIpv4() {
    pBuffer := 0
    bytesReturned := 0
    ; WTSClientAddress = 14: struct WTS_CLIENT_ADDRESS { DWORD AddressFamily; BYTE Address[20]; }
    if !DllCall("wtsapi32\WTSQuerySessionInformationW", "Ptr", 0, "UInt", 0xFFFFFFFF, "Int", 14, "Ptr*", &pBuffer, "UInt*", &bytesReturned, "Int") || !pBuffer
        return ""
    try {
        if (bytesReturned >= 10 && NumGet(pBuffer, 0, "UInt") = 2) { ; AF_INET = 2
            ip := NumGet(pBuffer, 6, "UChar") . "."
                . NumGet(pBuffer, 7, "UChar") . "."
                . NumGet(pBuffer, 8, "UChar") . "."
                . NumGet(pBuffer, 9, "UChar")
            if (ip != "0.0.0.0" && !RegExMatch(ip, "^127\."))
                return ip
        }
    } finally {
        DllCall("wtsapi32\WTSFreeMemory", "Ptr", pBuffer)
    }
    return ""
}

FormatRemoteBridgeHttpUrl(hostOrIp, defaultPort := 19847) {
    cleaned := Trim(hostOrIp)
    if (cleaned = "")
        return ""
    if RegExMatch(cleaned, "^\[([0-9A-Fa-f:]+)\](?:[:]\d+)?$", &ipv6BracketMatch) {
        return "http://[" . ipv6BracketMatch[1] . "]:" . defaultPort
    }
    ; IPv4/主机名附带自定义端口（如 192.168.1.50:3390）剥离原端口，禁止误包成 IPv6 方括号
    if RegExMatch(cleaned, "^([A-Za-z0-9.\-]+):(\d+)$", &hostPortMatch) {
        return "http://" . hostPortMatch[1] . ":" . defaultPort
    }
    if RegExMatch(cleaned, "^[0-9A-Fa-f:]+$") && InStr(cleaned, ":", false, 1, 2) {
        return "http://[" . cleaned . "]:" . defaultPort
    }
    if RegExMatch(cleaned, "^[A-Za-z0-9.\-]+$") {
        return "http://" . cleaned . ":" . defaultPort
    }
    return ""
}

ResolveRemoteBridgeTargetUrl(iniPath, targetHost, defaultPort := 19847, allowDirectFallback := false) {
    if targetHost != "" {
        mapped := Trim(IniRead(iniPath, "Targets", targetHost, ""))
        if mapped != ""
            return RTrim(mapped, "/")
    }

    fallbackUrl := Trim(IniRead(iniPath, "Targets", "Default", ""))
    if fallbackUrl != ""
        return RTrim(fallbackUrl, "/")

    if allowDirectFallback && targetHost != "" {
        return FormatRemoteBridgeHttpUrl(targetHost, defaultPort)
    }
    return ""
}

ResolveHostBridgeTarget(iniPath, defaultPort := 19847, allowFallback := false, autoDetectRdp := true) {
    ; 查找顺序与 AhkBridge 面板的 RdpBridgeTarget.Resolve 一致：Host、Default、客户端电脑名、WTS IPv4。
    explicitHost := ResolveRemoteBridgeTargetUrl(iniPath, "Host", defaultPort, false)
    if explicitHost != ""
        return explicitHost

    clientName := GetRdpClientName()
    if clientName != "" {
        namedTarget := ResolveRemoteBridgeTargetUrl(iniPath, clientName, defaultPort, false)
        if namedTarget != ""
            return namedTarget
    }

    if autoDetectRdp {
        clientIp := GetRdpClientIpv4()
        if clientIp != "" {
            url := FormatRemoteBridgeHttpUrl(clientIp, defaultPort)
            if url != ""
                return url
        }
    }

    return allowFallback ? FormatRemoteBridgeHttpUrl(clientName, defaultPort) : ""
}

SendRemoteBridgeToHost(action) {
    if !IsSupportedRemoteBridgeAction(action)
        return false

    iniPath := GetRemoteBridgeIniPath()
    if !FileExist(iniPath) {
        ShowNotification("切窗桥接尚未连接", "请从操作电脑复制连接信息，在此电脑的 AhkBridge 面板点击「粘贴并测试」。`n可按 Ctrl+Alt+Pause 退出全屏。", 2800, "warning")
        return false
    }

    enabled := IsIniTrue(IniRead(iniPath, "Bridge", "Enabled", "true"))
    if !enabled {
        ShowNotification("反向桥接已禁用", "请在 remote-bridge.ini 中设置 Enabled=true", 2000, "warning")
        return false
    }

    defaultPort := Integer(IniRead(iniPath, "Bridge", "DefaultTargetPort", "19847"))
    allowFallback := IsIniTrue(IniRead(iniPath, "Bridge", "AllowDirectHostFallback", "false"))
    autoDetectRdp := IsIniTrue(IniRead(iniPath, "Bridge", "AutoDetectHostFromRdp", "true"))
    targetUrl := ResolveHostBridgeTarget(iniPath, defaultPort, allowFallback, autoDetectRdp)
    if targetUrl = "" {
        ShowNotification("未找到操作电脑", "请在当前 RDP 会话中打开 AhkBridge 面板，测试自动探测或手动指定地址。`n可按 Ctrl+Alt+Pause 退出全屏。", 2800, "warning")
        return false
    }

    token := Trim(IniRead(iniPath, "Bridge", "Token", ""))
    ; 通过一次性定时器脱离 WH_KEYBOARD_LL 钩子线程执行网络请求，避免阻塞键盘输入
    SetTimer(ExecuteRemoteBridgeHttpPost.Bind(targetUrl, token, action), -1)
    return true
}

ExecuteRemoteBridgeHttpPost(targetUrl, token, action) {
    try {
        req := ComObject("WinHttp.WinHttpRequest.5.1")
        req.SetTimeouts(150, 150, 200, 350)
        req.Open("POST", targetUrl . "/command", false)
        req.SetProxy(1) ; 直接连接，和 AhkBridge 面板的测试请求一致
        req.Option[6] := false ; 禁用重定向，密钥只发往选定地址
        req.SetRequestHeader("Content-Type", "application/json")
        if token != ""
            req.SetRequestHeader("Authorization", "Bearer " . token)
        req.Send('{"action":"' . action . '"}')
        if req.Status != 200
            ShowNotification("操作电脑切窗失败 (" . req.Status . ")", targetUrl . " · " . action . "`n可按 Ctrl+Alt+Pause 退出全屏。", 2500, "warning")
    } catch Error {
        ShowNotification("无法连接操作电脑", targetUrl . "`n可按 Ctrl+Alt+Pause 退出全屏。", 2500, "warning")
    }
}

OnRemoteBridgeCopyData(wParam, lParam, msg, hwnd) {
    ; Magic (0x53474252 = 'SGBR') 用于识别消息格式，不能据此确认发送进程的身份。
    if (lParam = 0)
        return 0
    dwData := NumGet(lParam, 0, "UPtr")
    if (dwData != 0x53474252)
        return 0
    cbData := NumGet(lParam, A_PtrSize, "UInt")
    lpData := NumGet(lParam, A_PtrSize * 2, "Ptr")
    if (cbData <= 0 || cbData > 256 || lpData = 0)
        return 0

    action := Trim(StrGet(lpData, cbData, "UTF-8"), Chr(0) . " `t`r`n")
    ; 连接复测只确认当前 AHK 能接收投递，保持窗口焦点。
    if (action = "ahk-probe")
        return 1
    if !IsSupportedRemoteBridgeAction(action)
        return 0

    ; 先向桥接端确认指令已入队，窗口操作留给定时器执行。ACK=1 时焦点可能还未切换。
    SetTimer(() => DispatchRemoteDesktopAction(action, true), -1)
    return 1
}

GetAhkBridgeExePath() {
    return A_ScriptDir . "\bridge\AhkBridge.exe"
}

LaunchAhkBridgeUi(*) {
    bridgeExe := GetAhkBridgeExePath()
    if !FileExist(bridgeExe) {
        ShowNotification("未找到 AhkBridge.exe", "请先运行 deploy 同步 bridge 组件", 2500, "warning")
        return
    }

    bridgeDir := A_ScriptDir . "\bridge"
    iniPath := GetRemoteBridgeIniPath()
    try Run('"' . bridgeExe . '" ui --config "' . iniPath . '"', bridgeDir, "Hide")
}

AddRemoteBridgeTrayMenuItem() {
    static menuAdded := false
    if menuAdded
        return
    menuAdded := true
    try {
        A_TrayMenu.Add()
        A_TrayMenu.Add("打开 AhkBridge 配置与部署面板", LaunchAhkBridgeUi)
    }
}

InitializeRemoteBridge() {
    AddRemoteBridgeTrayMenuItem()

    iniPath := GetRemoteBridgeIniPath()
    bridgeDir := A_ScriptDir . "\bridge"
    bridgeExe := GetAhkBridgeExePath()

    if IsHostRole() {
        ; 允许普通中完整性的本机 AhkBridge.exe 向启用 UIAccess 的 AHK 主窗口投递 WM_COPYDATA (0x004A)。
        DllCall("user32\ChangeWindowMessageFilterEx", "Ptr", A_ScriptHwnd, "UInt", 0x004A, "UInt", 1, "Ptr", 0)
        OnMessage(0x004A, OnRemoteBridgeCopyData)
        if !FileExist(iniPath)
            return
        if !IsIniTrue(IniRead(iniPath, "Bridge", "Enabled", "true"))
            return
        if !IsIniTrue(IniRead(iniPath, "Bridge", "AutoStartOnHost", "true"))
            return
        if FileExist(bridgeExe) {
            try Run('"' . bridgeExe . '" serve --tray --config "' . iniPath . '"', bridgeDir, "Hide")
        }
        return
    }

    if FileExist(iniPath) && IsIniTrue(IniRead(iniPath, "Bridge", "AutoStartTrayOnRemote", "false")) {
        if FileExist(bridgeExe) {
            try Run('"' . bridgeExe . '" ui --config "' . iniPath . '"', bridgeDir, "Hide")
        }
    }
}
