[CmdletBinding()]
param([string]$AutoHotkeyPath = '')

$ErrorActionPreference = 'Stop'
$moduleRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $moduleRoot 'scripts\validate.ps1') -AutoHotkeyPath $AutoHotkeyPath
$interpreter = Resolve-AhkInterpreter -Path $AutoHotkeyPath
$fixtureRoot = Join-Path $env:TEMP ('capsflow-ahk-layout-' + [guid]::NewGuid().ToString('N'))
$utf8 = New-Object Text.UTF8Encoding($false)

function Get-HotkeyFixtureFunction {
    param([string]$Source, [string]$Hotkey, [string]$FunctionName)
    $pattern = '(?im)^(?<indent>[ \t]*)' + [regex]::Escape($Hotkey) + '::(?<tail>[^\r\n]*)\r?$'
    $header = [regex]::Match($Source, $pattern)
    if (-not $header.Success) { throw "缺少需要验证的热键：$Hotkey" }
    $opening = $Source.IndexOf('{', $header.Index)
    $closingPattern = '(?m)^' + [regex]::Escape($header.Groups['indent'].Value) + '\}[ \t]*\r?$'
    $closing = [regex]::Match($Source.Substring($opening + 1), $closingPattern)
    if ($opening -lt 0 -or -not $closing.Success) { throw "无法提取热键函数体：$Hotkey" }
    $FunctionName + '() {' + $Source.Substring($opening + 1, $closing.Index) + "`r`n}"
}

try {
    [void][IO.Directory]::CreateDirectory($fixtureRoot)
    $sources = @{}
    foreach ($name in @('common-hotkeys.ahk', 'codex.ahk', 'visual-studio.ahk')) {
        $sources[$name] = [IO.File]::ReadAllText((Join-Path $moduleRoot ('src\modules\' + $name)), $utf8)
    }

    # 使用入口的真实注册顺序和条件，避免只验证手工重抄的键位表。
    $entry = [IO.File]::ReadAllText((Join-Path $moduleRoot 'src\capsflow.ahk'), $utf8)
    $bindings = New-Object 'Collections.Generic.List[string]'
    foreach ($include in [regex]::Matches($entry, '(?im)^#Include "[^"\r\n]*\\(?<file>[^\\"\r\n]+\.ahk)"')) {
        $name = $include.Groups['file'].Value
        if (-not $sources.ContainsKey($name)) { continue }
        $condition = 'true'
        foreach ($line in ($sources[$name] -split '\r?\n')) {
            if ($line -match '^\s*#HotIf(.*)$') {
                $condition = ($Matches[1] -split ';', 2)[0].Trim()
                if (-not $condition) { $condition = 'true' }
            } elseif ($line -match '^\s*([^;:\s][^:\r\n]*)::') {
                # 只有明确的独立热键可以跳过统一判断。新增 CapsLock 变体时默认要求同样的保护。
                $rawKey = $Matches[1].Trim()
                $standalone = @('*CapsLock', '*CapsLock Up', '+BackSpace', '#T', '#F', '^sc029',
                    'MButton', 'XButton1', 'XButton2', '^XButton1', '^XButton2')
                if ($rawKey -notin $standalone -and $condition -notmatch '^IsCapsLockLayerActive\(\)(?:$|\s+&&\s+)') {
                    throw "热键缺少统一 CapsLock 判断：$name / $rawKey"
                }
                $key = $rawKey.Replace('`', '``').Replace('"', '`"')
                $bindings.Add('    bindings.Push({Key: "' + $key + '", Module: "' + $name + '", Active: (_) => (' + $condition + ')})')
            }
        }
    }
    if ($bindings.Count -lt 70) { throw '实际热键表未完整提取。' }

    $handlers = @(
        Get-HotkeyFixtureFunction $sources['common-hotkeys.ahk'] 'd' 'FixtureToggleCodex'
        Get-HotkeyFixtureFunction $sources['common-hotkeys.ahk'] 'e' 'FixtureSublime'
        Get-HotkeyFixtureFunction $sources['common-hotkeys.ahk'] '*a' 'FixtureAntigravity'
        Get-HotkeyFixtureFunction $sources['common-hotkeys.ahk'] '*T' 'FixtureTickTick'
        Get-HotkeyFixtureFunction $sources['common-hotkeys.ahk'] '*b' 'FixtureSublimeAlias'
        Get-HotkeyFixtureFunction $sources['common-hotkeys.ahk'] '*q' 'FixtureFullScreen'
        Get-HotkeyFixtureFunction $sources['common-hotkeys.ahk'] '*0' 'FixtureHelp'
        Get-HotkeyFixtureFunction $sources['codex.ahk'] '*0' 'FixtureCodexHelp'
        Get-HotkeyFixtureFunction $sources['codex.ahk'] '*b' 'FixtureCodexView'
        Get-HotkeyFixtureFunction $sources['visual-studio.ahk'] '*b' 'FixtureVsBreakpoints'
        Get-HotkeyFixtureFunction $sources['visual-studio.ahk'] '*q' 'FixtureVsFullScreen'
        Get-HotkeyFixtureFunction $sources['common-hotkeys.ahk'] '*Tab' 'FixtureTab'
        Get-HotkeyFixtureFunction $sources['common-hotkeys.ahk'] '^x' 'FixtureGenericCtrlX'
        Get-HotkeyFixtureFunction $sources['common-hotkeys.ahk'] 'x' 'FixtureRdpToggle'
        Get-HotkeyFixtureFunction $sources['common-hotkeys.ahk'] '+x' 'FixtureRdpSwitcher'
        Get-HotkeyFixtureFunction $sources['common-hotkeys.ahk'] '!x' 'FixtureRdpMinimize'
        Get-HotkeyFixtureFunction $sources['common-hotkeys.ahk'] '*Enter' 'FixtureContextMenu'
        Get-HotkeyFixtureFunction $sources['common-hotkeys.ahk'] '*Backspace' 'FixtureBackspace'
        Get-HotkeyFixtureFunction $sources['common-hotkeys.ahk'] '*,' 'FixtureQuotes'
        Get-HotkeyFixtureFunction $sources['common-hotkeys.ahk'] '*n' 'FixtureEqualOrBraces'
        Get-HotkeyFixtureFunction $sources['common-hotkeys.ahk'] '*m' 'FixtureUnderscore'
        Get-HotkeyFixtureFunction $sources['codex.ahk'] '*o' 'FixtureCodexHome'
        Get-HotkeyFixtureFunction $sources['codex.ahk'] '*p' 'FixtureCodexEnd'
        Get-HotkeyFixtureFunction $sources['codex.ahk'] '^x' 'FixtureCodexArchive'
        Get-HotkeyFixtureFunction $sources['codex.ahk'] '*w' 'FixtureCodexCloseOthers'
        Get-HotkeyFixtureFunction $sources['visual-studio.ahk'] '*F4' 'FixtureStopDebugging'
    )

    $script = @'
#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Warn LocalSameAsGlobal, Off
#Include "__MODULE_ROOT__\src\config.ahk"
#Include "__MODULE_ROOT__\src\modules\core.ahk"
#Include "__MODULE_ROOT__\src\modules\applications.ahk"
#Include "__MODULE_ROOT__\src\modules\session.ahk"

EnvSet("CAPSFLOW_ROLE", A_Args[1])
global g_Keys := Map(), g_Sent := [], g_Waits := [], g_WaitOpts := [], g_Clicks := 0
global g_ProcName := "Code.exe", g_ProcPath := "C:\Apps\Code.exe"
global g_ClassName := "Chrome_WidgetWin_1", g_DittoRunning := true, g_Debugging := false
global g_CapsLockPress := 0, g_ActiveWindow := 1, g_Timers := Map(), g_Actions := []
global g_Paths := Map("Sublime Text", "fixture-sublime.exe", "Codex", "shell:fixture-codex",
    "Antigravity", "fixture-antigravity.exe", "Antigravity IDE", "fixture-ide.exe", "TickTick", "fixture-ticktick.exe")
global g_WaitTimeouts := []
global g_AssertCount := 0

GetKeyState(key, mode := "") {
    global g_Keys
    normalized := StrLower(key)
    if normalized = "control"
        normalized := "ctrl"
    if normalized = "capslock" && mode = "T"
        return g_Keys.Get("toggle", false)
    if mode != "P"
        throw Error("GetKeyState requires explicit physical mode P: " . key . " / " . mode)
    return g_Keys.Get(normalized, false)
}
Send(keys) {
    global g_Sent
    g_Sent.Push(keys)
}
SendText(text) {
    global g_Sent
    g_Sent.Push("TEXT:" . text)
}
KeyWait(key, options := "") {
    global g_Waits, g_WaitOpts, g_WaitTimeouts
    g_Waits.Push(key)
    g_WaitOpts.Push(options)
    ; 每项模拟一次超时，可在等待期间切换按压状态。队列耗尽后模拟动作键松开。
    if !g_WaitTimeouts.Length
        return true
    onTimeout := g_WaitTimeouts.RemoveAt(1)
    if onTimeout
        onTimeout.Call()
    return false
}
Click(args*) {
    global g_Clicks
    g_Clicks++
}
; 用空窗口列表和隔离的文件系统响应执行真实热键、角色分派和失败路径，不启动程序或访问网络。
WinActive(args*) => g_ActiveWindow
WinExist(args*) => 0
WinGetList(args*) => []
FileExist(path) => InStr(path, "fixture-") = 1
Run(target, args*) => g_Actions.Push(target)
ShowHelpWindow(args*) => g_Actions.Push("help")
ShowCodexHelpWindow() => g_Actions.Push("codex-help")
ShowRemoteDesktopSwitcher() => g_Actions.Push("switcher")
ShowNotification(title, args*) => g_Actions.Push(title)
SetTimer(callback, period, args*) {
    global g_Timers
    g_Timers[callback.Name] := period
}
WinGetProcessName(args*) {
    global g_ProcName
    return g_ProcName
}
WinGetProcessPath(args*) {
    global g_ProcPath
    return g_ProcPath
}
WinGetClass(args*) {
    global g_ClassName
    return g_ClassName
}
WinGetExStyle(args*) => 0
ProcessExist(name) {
    global g_DittoRunning
    return g_DittoRunning ? 1 : 0
}
ShowKeyHint(args*) {
}
ShowDebugTooltip(args*) {
}
IsVisualStudioDebugging() {
    global g_Debugging
    return IsVisualStudioActive() && g_Debugging
}
Assert(condition, name) {
    global g_AssertCount
    if !condition
        throw Error(name)
    g_AssertCount++
}
ResetKeys(ctrl := false, shift := false, alt := false, win := false, caps := true) {
    global g_Keys, g_Sent, g_Waits, g_WaitOpts, g_WaitTimeouts, g_Actions
    ResetCapsLockPress()
    g_Keys := Map("ctrl", ctrl, "shift", shift, "alt", alt, "lwin", win, "rwin", false, "capslock", caps)
    if caps
        BeginCapsLockPress(ctrl || shift || alt || win)
    g_Sent := []
    g_Waits := []
    g_WaitOpts := []
    g_WaitTimeouts := []
    g_Actions := []
}
SelectedModule(key) {
    static bindings := MakeBindings()
    for binding in bindings {
        if binding.Key = key && binding.Active()
            return binding.Module
    }
    return ""
}
MakeBindings() {
    bindings := []
__BINDINGS__
    return bindings
}
__HANDLERS__

try {
    Assert(GetMachineRole() = A_Args[1], "isolated machine role")
    ; 现场回归：钩子仍报按住，但脚本没有正在进行的按压。此时连按 E 和 Tab 必须原样通过。
    g_Keys["capslock"] := true
    loop 6
        Assert(SelectedModule("e") = "", "orphaned hook must not switch Sublime")
    Assert(SelectedModule("*Tab") = "", "orphaned hook must not switch RDP")

    Assert(IsCapsLockTap(50, 350, false, "CapsLock"), "short tap")
    Assert(IsCapsLockTap(349, 350, false, "CapsLock"), "below tap threshold")
    Assert(!IsCapsLockTap(350, 350, false, "CapsLock"), "tap threshold")
    Assert(!IsCapsLockTap(500, 350, false, "CapsLock"), "long hold")
    Assert(!IsCapsLockTap(50, 350, true, "CapsLock"), "registered combination consumes tap")
    Assert(!IsCapsLockTap(50, 350, false, "v"), "unregistered key consumes tap")
    Assert(!IsCapsLockTap(-1, 350, false, "CapsLock"), "invalid duration")
    BeginCapsLockPress()
    Assert(EndCapsLockPress("CapsLock"), "real state short tap")
    Assert(!EndCapsLockPress("CapsLock"), "duplicate release")
    BeginCapsLockPress()
    g_CapsLockPress.Started -= 500
    recordedTick := g_CapsLockPress.Started
    BeginCapsLockPress()
    Assert(g_CapsLockPress.Started = recordedTick, "repeat preserves first down")
    Assert(!EndCapsLockPress("CapsLock"), "real state long hold")
    BeginCapsLockPress()
    MarkCapsLockCombo()
    Assert(!EndCapsLockPress("CapsLock"), "combination state")
    BeginCapsLockPress(true)
    Assert(!EndCapsLockPress("CapsLock"), "existing modifier consumes tap")
    BeginCapsLockPress()
    Assert(!EndCapsLockPress("v"), "other physical key consumes tap")

    ResetKeys(false, false, false, false, false)
    g_Keys["toggle"] := true
    BeginCapsLockPress()
    Assert(!g_CapsLockPress && SelectedModule("e") = "", "toggle alone cannot arm the layer")
    ResetKeys()
    Assert(g_Timers["WatchCapsLockPress"] > 0, "watch only while holding")
    Assert(SelectedModule("e") = "common-hotkeys.ahk", "real Caps+E")
    g_CapsLockPress.LastActivity -= 2000
    previousActivity := g_CapsLockPress.LastActivity
    FixtureSublime()
    Assert(g_CapsLockPress.LastActivity = previousActivity, "E cannot extend a stale press")
    Assert(g_Actions.Length = 1 && InStr(g_Actions[1], "fixture-sublime.exe"), "one Sublime launch")
    Assert(g_Waits.Length = 1 && g_Waits[1] = "e", "E waits for release")
    BeginCapsLockPress()
    Assert(!EndCapsLockPress("CapsLock"), "repeat cannot turn combo into Esc")
    MarkCapsLockCombo()
    Assert(!g_CapsLockPress && g_Timers["WatchCapsLockPress"] = 0, "late mark cannot recreate press")
    Assert(SelectedModule("e") = "" && SelectedModule("*Tab") = "", "hook still held after Up")

    ResetKeys()
    g_Keys["capslock"] := false
    WatchCapsLockPress()
    Assert(EndCapsLockPress("CapsLock"), "queued tap Up survives timer")
    ResetKeys()
    g_Keys["capslock"] := false
    Assert(SelectedModule("e") = "" && !g_CapsLockPress, "script-only stale press")
    g_Keys["capslock"] := true
    Assert(SelectedModule("d") = "", "stale press cannot revive")
    ResetKeys()
    g_CapsLockPress.LastActivity -= 5000
    Assert(SelectedModule("e") = "" && !g_CapsLockPress, "idle before timer fires")
    ResetKeys()
    g_CapsLockPress.LastActivity -= 5000
    WatchCapsLockPress()
    Assert(!g_CapsLockPress && !EndCapsLockPress("CapsLock"), "lost Up expires without Esc")
    ResetKeys()
    g_CapsLockPress.Started -= 15000
    g_CapsLockPress.LastActivity -= 3000
    SendNavigation("{Left}")
    Assert(g_Sent[1] = "{Left}" && A_TickCount - g_CapsLockPress.LastActivity < 3000
        && SelectedModule("*j") != "", "navigation keeps a long hold active")

    ; 同一桌面的普通应用切换保留连续操作。鼠标切进、切出或切换 RDP 时要丢弃旧按压。
    g_ActiveWindow := 2
    Assert(SelectedModule("d") != "", "local app change")
    g_ActiveWindow := 3
    g_ProcName := "mstsc.exe", g_ClassName := "TscShellContainerClass"
    Assert(SelectedModule("e") = "" && !g_CapsLockPress, "enter RDP before timer")
    ResetKeys()
    g_ActiveWindow := 4
    WatchCapsLockPress()
    Assert(!g_CapsLockPress, "switch RDP sessions")
    ResetKeys()
    g_ActiveWindow := 1
    g_ProcName := "Code.exe", g_ClassName := "Chrome_WidgetWin_1"
    Assert(SelectedModule("*Tab") = "" && !g_CapsLockPress, "leave RDP")
    for event in [1, 2, 3, 4, 7, 8, 15] {
        ResetKeys()
        OnSessionChange(event, 0, 0x02B1, A_ScriptHwnd)
        Assert(!g_CapsLockPress && !EndCapsLockPress("CapsLock") && SelectedModule("e") = "", "WTS " event)
    }
    Assert(g_Timers["AsyncTurnOffDisplays"] < 0, "lock display timer preserved")

    for spec in [[FixtureTab, false, false], [FixtureTab, true, false], [FixtureTab, true, true],
        [FixtureRdpToggle, false, false], [FixtureRdpSwitcher, false, true], [FixtureRdpMinimize, false, false]] {
        handler := spec[1]
        ResetKeys(spec[2], spec[3], handler = FixtureRdpMinimize)
        handler.Call()
        Assert(!g_CapsLockPress && SelectedModule("e") = "" && !EndCapsLockPress("CapsLock"), "RDP reset " handler.Name)
        Assert(g_Actions.Length > 0 && (g_Actions[1] = "切窗桥接尚未连接") = IsRemoteRole(), "RDP routing " handler.Name)
    }
    ResetKeys()
    Assert(!DispatchRemoteDesktopAction("unknown", true) && IsCapsLockLayerActive(), "ignore invalid bridge command")
    Assert(!DispatchRemoteDesktopAction("rdp-focus-toggle", true) && IsCapsLockLayerActive(), "late remote request leaves new local press intact")
    DispatchRemoteDesktopAction("rdp-switcher", true)
    Assert(!g_CapsLockPress && g_Actions[1] = "switcher", "host dispatch cancels without retransmission")
    ResetKeys()
    Assert(SelectedModule("e") != "" && SelectedModule("*Tab") != "", "fresh press after cancellation")

    packagePath := "C:\Program Files\WindowsApps\OpenAI.Codex_26.1120.1.0_x64__2p2nqsd0c76g0\app\"
    ResetCapsLockPress()
    g_ProcName := "ChatGPT.exe", g_ProcPath := packagePath . "ChatGPT.exe"
    for key in ["^x", "*w", "*o", "*1", "x", "*j", "*sc029"]
        Assert(SelectedModule(key) = "", "no orphaned Codex or generic hotkey " key)
    g_ProcName := "devenv.exe", g_Debugging := true
    Assert(SelectedModule("*F4") = "" && SelectedModule("*b") = "", "no orphaned VS hotkey")
    g_Debugging := false
    g_ProcName := "explorer.exe"
    Assert(SelectedModule("^sc029") != "", "orphaned hook cannot block Ditto")
    Assert(IsCodexWindowIdentity(packagePath . "ChatGPT.exe", "Chrome_WidgetWin_1"), "official package")
    Assert(IsCodexWindowIdentity(packagePath . "Codex.exe", "Chrome_WidgetWin_1"), "package Codex executable")
    Assert(!IsCodexWindowIdentity("C:\Apps\ChatGPT\ChatGPT.exe", "Chrome_WidgetWin_1"), "ordinary ChatGPT")
    Assert(!IsCodexWindowIdentity("C:\Apps\Codex.exe", "Chrome_WidgetWin_1"), "unqualified basename")
    Assert(!IsCodexWindowIdentity(packagePath . "ChatGPT.exe", "AutoHotkeyGUI"), "wrong class")
    Assert(ShouldRedirectDitto("EXPLORER.EXE", true), "file manager and Ditto")
    Assert(ShouldRedirectDitto("TOTALCMD64.EXE", true), "commander and Ditto")
    Assert(!ShouldRedirectDitto("explorer.exe", false), "absent Ditto")
    Assert(!ShouldRedirectDitto("Code.exe", true), "VS Code native terminal")
    Assert(!ShouldRedirectDitto("Antigravity IDE.exe", true), "IDE native terminal")
    Assert(!ShouldRedirectDitto("ChatGPT.exe", true), "ChatGPT native keys")

    for key in ["*o", "*p", "*b", "*0"] {
        ResetKeys()
        g_ProcName := "ChatGPT.exe"
        g_ProcPath := packagePath . "ChatGPT.exe"
        Assert(SelectedModule(key) = "codex.ahk", "Codex variant before fallback " . key)
        g_ProcPath := "C:\Apps\ChatGPT\ChatGPT.exe"
        Assert(SelectedModule(key) = "common-hotkeys.ahk", "ChatGPT fallback " . key)
        ResetKeys(false, false, false, false, false)
        Assert(SelectedModule(key) = "", "Caps released " . key)
    }
    ResetKeys()
    g_ProcName := "devenv.exe"
    Assert(SelectedModule("*b") = "visual-studio.ahk", "VS variant before fallback")
    g_ProcName := "Code.exe"
    Assert(SelectedModule("*b") = "common-hotkeys.ahk", "ordinary editor fallback")
    Assert(SelectedModule("^sc029") = "", "native editor terminal")
    g_ProcName := "explorer.exe"
    Assert(SelectedModule("^sc029") = "", "Caps layer excludes Ditto redirect")
    Assert(SelectedModule("*sc029") = "common-hotkeys.ahk", "Caps physical key owns Caps layer")
    ResetKeys(false, false, false, false, false)
    Assert(SelectedModule("^sc029") = "common-hotkeys.ahk", "Ditto redirect in file manager")
    g_DittoRunning := false
    Assert(SelectedModule("^sc029") = "", "Ditto redirect disabled when absent")
    g_DittoRunning := true
    Assert(!GetUiSettings()["EnableShiftBackspaceDelete"], "Shift Backspace opt-in default")
    Assert(SelectedModule("+BackSpace") = "", "Shift Backspace native by default")
    GetUiSettings()["EnableShiftBackspaceDelete"] := true
    ResetKeys(false, true, false, false, false)
    Assert(SelectedModule("+BackSpace") = "common-hotkeys.ahk" && SelectedModule("*Backspace") = "",
        "legacy Shift Backspace only outside Caps layer")
    ResetKeys(false, true)
    Assert(SelectedModule("+BackSpace") = "" && SelectedModule("*Backspace") = "common-hotkeys.ahk",
        "legacy Shift Backspace must not shadow Caps Shift Backspace")
    FixtureBackspace()
    Assert(g_Sent.Length = 1 && g_Sent[1] = "+{Del}" && g_CapsLockPress.Used, "Caps Shift Backspace keeps Shift Delete")
    GetUiSettings()["EnableShiftBackspaceDelete"] := false

    for spec in [[FixtureCodexHome, "{Home}", "^!+o", "o"], [FixtureCodexEnd, "{End}", "^!p", "p"]] {
        handler := spec[1]
        for modifiers in [[false, false, false, ""], [true, false, false, "^"], [false, true, false, "+"],
            [true, true, false, "+^"], [true, false, true, "+^"], [false, true, true, "+"]] {
            ResetKeys(modifiers[1], modifiers[2], modifiers[3])
            handler.Call()
            Assert(g_Sent.Length = 1 && g_Sent[1] = modifiers[4] . spec[2], "navigation modifiers " . handler.Name)
            Assert(g_Waits.Length = 0, "navigation permits repeat " . handler.Name)
        }
        ResetKeys(false, false, true)
        handler.Call()
        Assert(g_Sent.Length = 1 && g_Sent[1] = spec[3], "Alt application action " . handler.Name)
        Assert(g_Waits.Length = 1 && g_Waits[1] = spec[4], "application action waits for release " . handler.Name)
    }

    for spec in [[FixtureCodexArchive, "^+a", "x"], [FixtureCodexCloseOthers, "^!w", "w"],
        [FixtureStopDebugging, "+{F5}", "F4"]] {
        handler := spec[1]
        for modifiers in [[false, false, false, false], [false, true, false, false], [false, false, true, false],
            [true, true, false, false], [true, false, true, false], [true, false, false, true]] {
            ResetKeys(modifiers[1], modifiers[2], modifiers[3], modifiers[4])
            handler.Call()
            Assert(g_Sent.Length = 0, "destructive action requires only Ctrl " . handler.Name)
            Assert(g_Waits.Length = 1 && g_Waits[1] = spec[3], "blocked action waits for release " . handler.Name)
        }
        ResetKeys(true)
        handler.Call()
        Assert(g_Sent.Length = 1 && g_Sent[1] = spec[2], "explicit destructive action " . handler.Name)
        Assert(g_Waits.Length = 1 && g_Waits[1] = spec[3], "destructive action waits for release " . handler.Name)
    }

    ResetKeys()
    FixtureContextMenu()
    Assert(g_Sent.Length = 1 && g_Sent[1] = "{AppsKey}", "context menu follows keyboard focus")
    Assert(g_Clicks = 0, "context menu does not click at cursor")
    Assert(g_Waits.Length = 1 && g_Waits[1] = "Enter" && g_WaitOpts[1] = "", "context menu single action")

    ; 快速重复 (<350ms) 竞态保护：首次按压前的历史键不影响短按 Esc；按住期间穿插未注册键或修饰键后，即使重复把 A_PriorKey 刷回 CapsLock 也不误发 Esc。
    ResetKeys(false, false, false, false, false)
    g_Keys["capslock"] := true
    BeginCapsLockPress(false, "a")
    Assert(EndCapsLockPress("CapsLock"), "prior typing before initial CapsLock down still allows tap Esc")
    ResetCapsLockPress()
    BeginCapsLockPress(false, "a")
    BeginCapsLockPress(false, "CapsLock")
    Assert(EndCapsLockPress("CapsLock"), "clean auto-repeat without intervening key preserves tap Esc")
    ResetCapsLockPress()
    BeginCapsLockPress(false, "a")
    BeginCapsLockPress(false, "v")
    Assert(!EndCapsLockPress("CapsLock"), "auto-repeat after unregistered key locks Used and blocks Esc")
    ResetCapsLockPress()
    BeginCapsLockPress(false, "a")
    BeginCapsLockPress(true, "CapsLock")
    Assert(!EndCapsLockPress("CapsLock"), "auto-repeat with modifier held locks Used and blocks Esc")

    ; 同一次按压跨过两次等待超时，动作只执行一次。松开动作键后可在同一层再次操作。
    for spec in [[FixtureToggleCodex, "d", 'explorer.exe "shell:fixture-codex"'], [FixtureSublime, "e", '"fixture-sublime.exe"'],
        [FixtureAntigravity, "a", '"fixture-antigravity.exe"'], [FixtureTickTick, "t", '"fixture-ticktick.exe"'],
        [FixtureSublimeAlias, "b", '"fixture-sublime.exe"'], [FixtureCodexView, "b", "^!b"], [FixtureVsBreakpoints, "b", "^!b"],
        [FixtureFullScreen, "q", "{F11}"], [FixtureVsFullScreen, "q", "!+{Enter}"],
        [FixtureHelp, "0", "help"], [FixtureCodexHelp, "0", "codex-help"]] {
        handler := spec[1]
        ResetKeys()
        g_ProcName := handler = FixtureVsFullScreen ? "devenv.exe" : "Code.exe"
        g_WaitTimeouts := [0, 0]
        handler.Call()
        Assert(g_Waits.Length = 3 && g_Actions.Length + g_Sent.Length = 1, "hold across timeouts " handler.Name)
        Assert(g_CapsLockPress.Used && (g_Actions.Length ? g_Actions[1] : g_Sent[1]) = spec[3], "action output " handler.Name)
        for i, key in g_Waits
            Assert(key = spec[2] && g_WaitOpts[i] = "T1", "bounded release wait " handler.Name)
        handler.Call()
        Assert(g_Waits.Length = 4 && g_Actions.Length + g_Sent.Length = 2, "press again after release " handler.Name)
    }
    ResetKeys(false, false, true)
    FixtureAntigravity()
    FixtureTickTick()
    FixtureCodexView()
    FixtureCodexHelp()
    Assert(g_Actions[1] = '"fixture-ide.exe"' && g_Sent[1] = "^!+P" && g_Sent[2] = "^+b" && g_Sent[3] = "^/",
        "Alt action variants")

    ResetKeys()
    g_WaitTimeouts := [FixtureFullScreen]
    FixtureSublime()
    Assert(g_Actions.Length = 1 && g_Sent.Length = 1 && g_Sent[1] = "{F11}", "other keys work during wait")

    ; 帮助窗体和切窗可能改变前台应用。另一变体收到同一按键的重复事件时也要抑制。
    for pair in [[FixtureCodexHelp, FixtureHelp], [FixtureVsFullScreen, FixtureFullScreen],
        [FixtureSublimeAlias, FixtureCodexView], [FixtureSublimeAlias, FixtureVsBreakpoints]] {
        ResetKeys()
        g_WaitTimeouts := [pair[2]]
        pair[1].Call()
        Assert(g_Waits.Length = 2 && g_Actions.Length + g_Sent.Length = 1, "hold across variants " pair[2].Name)
        pair[2].Call()
        Assert(g_Actions.Length + g_Sent.Length = 2, "new variant after release " pair[2].Name)
    }
    ; 切窗丢失动作键 Up 时，旧线程不能等待下一次按压。
    for event in [ResetCapsLockPress, () => (g_Keys["capslock"] := false),
        () => (g_CapsLockPress.LastActivity -= 5000), () => (ResetCapsLockPress(), BeginCapsLockPress())] {
        ResetKeys()
        g_WaitTimeouts := [event]
        FixtureSublime()
        Assert(g_Waits.Length = 1 && g_Actions.Length = 1, "end wait when press expires or changes")
    }
    Assert(IsCapsLockLayerActive() && !g_CapsLockPress.Used, "new press survives previous wait")

    ; 非 Codex 窗口消费 Ctrl + CapsLock + X，避免误穿透为 Ctrl + X 剪切代码。
    ResetKeys(true)
    g_ProcName := "ChatGPT.exe", g_ProcPath := packagePath . "ChatGPT.exe"
    Assert(SelectedModule("^x") = "codex.ahk", "Codex owns Ctrl+Caps+X")
    g_ProcName := "Code.exe", g_ProcPath := "C:\Apps\Code.exe"
    Assert(SelectedModule("^x") = "common-hotkeys.ahk", "non-Codex consumes Ctrl+Caps+X")
    FixtureGenericCtrlX()
    Assert(g_Sent.Length = 0 && g_Waits.Length = 1 && g_Waits[1] = "x" && g_WaitOpts[1] = "T1", "non-Codex Ctrl+Caps+X does not cut")
    ResetKeys(true, false, false, false, false)
    Assert(SelectedModule("^x") = "", "native Ctrl+X untouched when Caps released")

    ; *Backspace 保留 Ctrl / Shift 修饰，不泄漏 Alt。
    for spec in [[false, false, false, "{Del}"], [true, false, false, "^{Del}"],
        [false, true, false, "+{Del}"], [true, true, false, "^+{Del}"], [false, false, true, "{Del}"]] {
        ResetKeys(spec[1], spec[2], spec[3])
        FixtureBackspace()
        Assert(g_Sent.Length = 1 && g_Sent[1] = spec[4], "Backspace modifiers " . spec[4])
    }

    ; 符号输入统一使用 SendText，避免中文输入法与大写锁定干扰。
    ResetKeys()
    FixtureQuotes()
    Assert(g_Sent.Length = 2 && g_Sent[1] = 'TEXT:""' && g_Sent[2] = "{Left}", "quotes use SendText and center cursor")
    ResetKeys()
    FixtureEqualOrBraces()
    Assert(g_Sent.Length = 1 && g_Sent[1] = "TEXT:=", "N outputs literal =")
    ResetKeys(false, false, true)
    FixtureEqualOrBraces()
    Assert(g_Sent.Length = 2 && g_Sent[1] = "TEXT:{}" && g_Sent[2] = "{Left}", "Alt+N outputs literal {} and centers cursor")
    ResetKeys()
    FixtureUnderscore()
    Assert(g_Sent.Length = 1 && g_Sent[1] = "TEXT:_", "M outputs literal _")
    ResetKeys(false, false, true)
    FixtureUnderscore()
    Assert(g_Sent.Length = 1 && g_Sent[1] = "TEXT:m_", "Alt+M outputs literal m_")

    FileAppend("PASS " . g_AssertCount . " hotkey behavior assertions" . Chr(10), "*", "UTF-8")
    ExitApp(0)
} catch as fixtureFailure {
    FileAppend(fixtureFailure.Message . Chr(10) . fixtureFailure.Stack . Chr(10), "**", "UTF-8")
    ExitApp(1)
}
'@
    $script = $script.Replace('__MODULE_ROOT__', $moduleRoot).Replace('__BINDINGS__', ($bindings -join "`r`n")).Replace('__HANDLERS__', ($handlers -join "`r`n`r`n"))
    $entryPath = Join-Path $fixtureRoot 'hotkey-layout.ahk'
    [IO.File]::WriteAllText($entryPath, $script, $utf8)
    foreach ($role in @('Host', 'Remote')) {
        $result = Invoke-AhkProcess -Interpreter $interpreter -Arguments ('/ErrorStdOut=UTF-8 "' + $entryPath + '" ' + $role) -WorkingDirectory $fixtureRoot
        if ($result.ExitCode -ne 0 -or $result.ErrorText) { throw ("$role 快捷键行为回归失败：" + $result.ErrorText + $result.Output) }
        Write-Host $role $result.Output.Trim()
    }
} finally {
    $checkedRoot = [IO.Path]::GetFullPath($fixtureRoot)
    $tempPrefix = [IO.Path]::GetFullPath($env:TEMP).TrimEnd('\') + '\capsflow-ahk-layout-'
    if ($checkedRoot.StartsWith($tempPrefix, [StringComparison]::OrdinalIgnoreCase) -and [IO.Directory]::Exists($checkedRoot)) {
        Remove-Item -LiteralPath $checkedRoot -Recurse -Force
    }
}
