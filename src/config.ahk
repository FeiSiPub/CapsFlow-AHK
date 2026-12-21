GetCapsLockPlusVersion() {
    return "4.1.1"
}

GetUiSettings() {
    static settings := LoadLocalSettings("UI", Map(
        "StartupDuration", 2000,
        "StartupSoundEnabled", true,
        "NotificationWidth", 360,
        "NotificationMaxHeight", 360,
        "EnableCapsLockEscape", true,
        "CapsLockEscapeTimeout", 350,
        "EnableShiftBackspaceDelete", false,
        "EnableLockScreenDisplayOff", true,
        "LockScreenOffDelayMs", 400,
        "EnableUIAccess", false
    ))
    return settings
}

LoadLocalSettings(section, defaults) {
    file := A_ScriptDir . "\local.ini"
    if FileExist(file) {
        for key in defaults {
            value := IniRead(file, section, key, "")
            if value = ""
                continue
            if section = "Paths"
                defaults[key] := value
            else if IsInteger(value) && value >= 0 && value <= 60000
                defaults[key] := Integer(value)
        }
    }
    return defaults
}

GetConfiguredPaths() {
    toolsRoot := GetToolsRoot()
    assets := DirExist(A_ScriptDir . "\assets") ? A_ScriptDir . "\assets" : A_ScriptDir . "\..\assets"
    localProgramsRoot := EnvGet("LOCALAPPDATA") . "\Programs\"
    return LoadLocalSettings("Paths", Map(
        "Codex", "shell:AppsFolder\OpenAI.Codex_2p2nqsd0c76g0!App",
        "Antigravity", localProgramsRoot . "Antigravity\Antigravity.exe",
        "Antigravity IDE", localProgramsRoot . "Antigravity IDE\Antigravity IDE.exe",
        "Sublime Text", A_ProgramFiles . "\Sublime Text\sublime_text.exe",
        "TickTick", A_ProgramsCommon . "\TickTick\TickTick.lnk",
        "Total Commander", GetTotalCommanderPath(toolsRoot),
        "Everything", GetEverythingPath(toolsRoot),
        "TrayIcon", assets . "\capsflow-ahk.ico",
        "StartupSound", assets . "\startup.wav"
    ))
}

GetEverythingPath(toolsRoot) {
    candidates := [
        toolsRoot . "Everything\Everything.exe",
        A_ProgramFiles . "\Everything\Everything.exe",
        A_ProgramFiles . "\Everything 1.5a\Everything.exe",
        EnvGet("LOCALAPPDATA") . "\Programs\Everything\Everything.exe"
    ]
    for path in candidates {
        if FileExist(path)
            return path
    }
    return candidates[1]
}

GetTotalCommanderPath(toolsRoot) {
    candidates := [
        toolsRoot . "TotalCommander\TOTALCMD64.EXE",
        toolsRoot . "TotalCommander\TOTALCMD.EXE",
        A_ProgramFiles . "\totalcmd\TOTALCMD64.EXE",
        A_ProgramFiles . "\totalcmd\TOTALCMD.EXE"
    ]
    for path in candidates {
        if FileExist(path)
            return path
    }
    return candidates[2]
}

GetToolsRoot() {
    root := EnvGet("CAPSFLOW_TOOLS")
    return RTrim(root != "" ? root : A_ProgramFiles, "\") . "\"
}

; ==============================================================================
; 机器角色画像 (Role Profiles)
; "Host"   : 操作电脑（发起 RDP，负责本机 mstsc 调度）
; "Remote" : 远程电脑（接受 RDP 连接，在当前会话处理热键）
; 优先级: 运行目录 role.txt > 环境变量 CAPSFLOW_ROLE > 默认 "Host"
; ==============================================================================

GetMachineRole() {
    static cachedRole := ""
    if cachedRole != ""
        return cachedRole

    roleFile := A_ScriptDir . "\role.txt"
    if FileExist(roleFile) {
        try {
            content := Trim(FileRead(roleFile, "UTF-8"), " `t`r`n")
            if (content = "Remote" || content = "Host") {
                cachedRole := content
                return cachedRole
            }
        }
    }

    envRole := Trim(EnvGet("CAPSFLOW_ROLE"), " `t`r`n")
    if (envRole = "Remote" || envRole = "Host") {
        cachedRole := envRole
        return cachedRole
    }

    cachedRole := "Host"
    return cachedRole
}

IsHostRole() {
    return GetMachineRole() = "Host"
}

IsRemoteRole() {
    return GetMachineRole() = "Remote"
}
