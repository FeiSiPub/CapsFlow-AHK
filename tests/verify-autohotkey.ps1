[CmdletBinding()]
param([string]$AutoHotkeyPath = '', [switch]$UiOnly, [switch]$SkipUi)

$ErrorActionPreference = 'Stop'
$moduleRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $moduleRoot 'scripts\validate.ps1') -AutoHotkeyPath $AutoHotkeyPath
$interpreter = Resolve-AhkInterpreter -Path $AutoHotkeyPath
$tempRoot = if (Test-Path -LiteralPath $env:TEMP) { (Get-Item -LiteralPath $env:TEMP).FullName } else { $env:TEMP }
$fixtureRoot = Join-Path $tempRoot ('capsflow-ahk-test-' + [guid]::NewGuid().ToString('N'))
$utf8 = New-Object Text.UTF8Encoding($false)
$script:passed = 0
$script:fixtureProcesses = New-Object 'Collections.Generic.List[int]'

function Assert-Condition {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

function Check {
    param([string]$Name, [scriptblock]$Body, [switch]$UiTest)
    if ($UiOnly -and -not $UiTest) { return }
    if ($SkipUi -and $UiTest) { return }
    & $Body
    $script:passed++
    Write-Host ("PASS {0}: {1}" -f $script:passed, $Name)
}

function Write-Fixture {
    param([string]$Path, [string]$Content)
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $Path))
    [IO.File]::WriteAllText($Path, $Content, $utf8)
}

function Read-FixtureLog {
    param([string]$Path)
    $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    $reader = New-Object IO.StreamReader($stream, [Text.Encoding]::UTF8)
    try { $reader.ReadToEnd() } finally { $reader.Dispose() }
}

function New-PackageFixture {
    $root = Join-Path $fixtureRoot ('source with spaces-' + [guid]::NewGuid().ToString('N'))
    foreach ($file in @(Get-AhkManagedFiles)) {
        $target = Join-Path $root $file.Source
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $target))
        Copy-Item -LiteralPath (Join-Path $moduleRoot $file.Source) -Destination $target
    }
    [void][IO.Directory]::CreateDirectory((Join-Path $root 'scripts'))
    foreach ($name in @('validate.ps1', 'deploy.ps1')) {
        Copy-Item -LiteralPath (Join-Path $moduleRoot ('scripts\' + $name)) -Destination (Join-Path $root ('scripts\' + $name))
    }
    $root
}

function Invoke-FixtureDeployment {
    param([string]$SourceRoot, [string]$Destination, [string]$Flags = '-SkipReload')
    $arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path $SourceRoot 'scripts\deploy.ps1') + '" -AutoHotkeyPath "' + $interpreter + '" -DestinationDirectory "' + $Destination + '" ' + $Flags
    Invoke-AhkProcess -Interpreter (Get-Command powershell.exe).Source -Arguments $arguments -TimeoutMilliseconds 30000
}

function Get-FixtureHashes {
    param([string]$Root)
    $resolvedRoot = if (Test-Path -LiteralPath $Root) { (Get-Item -LiteralPath $Root).FullName } else { [IO.Path]::GetFullPath($Root) }
    $prefix = $resolvedRoot.TrimEnd('\') + '\'
    $pairs = @(Get-ChildItem -LiteralPath $Root -Recurse -File | Where-Object { -not $_.FullName.StartsWith($prefix + 'Backup\', [StringComparison]::OrdinalIgnoreCase) } | ForEach-Object {
        $_.FullName.Substring($prefix.Length) + '=' + (Get-AhkFileHash -LiteralPath $_.FullName).Hash
    } | Sort-Object)
    $pairs -join '|'
}

function Get-NativeSmokeSource {
    @'
#Requires AutoHotkey v2.0
#SingleInstance Off
#WinActivateForce
#Include "__MODULE_ROOT__\src\config.ahk"
#Include "__MODULE_ROOT__\src\modules\core.ahk"
#Include "__MODULE_ROOT__\src\modules\shortcut-catalog.ahk"
#Include "__MODULE_ROOT__\src\modules\ui.ahk"
#Include "__MODULE_ROOT__\src\modules\applications.ahk"
#Include "__MODULE_ROOT__\src\modules\session.ahk"

AssertSmoke(condition, message) {
    if !condition
        throw Error(message)
}

WaitForSmoke(predicate, message, timeout := 2000) {
    deadline := A_TickCount + timeout
    loop {
        if predicate()
            return
        if A_TickCount >= deadline
            throw Error(message)
        Sleep 25
    }
}

AssertInsideWorkArea(guiObj, area, message) {
    rect := GetUiWindowRect(guiObj)
    AssertSmoke(rect.Left >= area.Left && rect.Top >= area.Top
        && rect.Left + rect.Width <= area.Right && rect.Top + rect.Height <= area.Bottom, message)
}

GetControlWidth(control) {
    control.GetPos(,, &width)
    return width
}

g_Paths := Map(
    "A", "__FIXTURE_ROOT__\fixture-a.exe",
    "B", "__FIXTURE_ROOT__\fixture-b.exe",
    "C", "__FIXTURE_ROOT__\fixture-c.exe")
SetTitleMatchMode "RegEx"
DetectHiddenWindows true
originalActive := WinExist("A")
anchor := Gui(, "AHK smoke focus owner")
anchor.Add("Edit",, "fixture")
anchor.Show("NA x20 y120 w180 h80")
help := 0
startup := 0
notice := 0
exitCode := 0
try {
    WinActivate(anchor.Hwnd)
    WaitForSmoke(() => WinActive(anchor.Hwnd), "Focus fixture did not activate")
    IntroSound()
    notice := ShowNotification("AHK test", "No focus change", 400)
    Sleep 50
    AssertSmoke(DllCall("IsWindowVisible", "Ptr", notice.Hwnd), "First notification did not become visible")
    AssertSmoke(WinActive(anchor.Hwnd), "Notification stole foreground")
    AssertSmoke(WinGetExStyle(notice.Hwnd) & 0x08000000, "Notification permits activation")
    noticeHwnd := notice.Hwnd
    WaitForSmoke(() => !DllCall("IsWindowVisible", "Ptr", noticeHwnd), "Notification timer did not hide window")
    notice := ShowNotification("old", "old timer", 150)
    obsoleteTimer := GetNotificationState().Timer
    Sleep 50
    updated := ShowNotification("new", "new timer", 400)
    AssertSmoke(updated.Hwnd = noticeHwnd, "Notification created another window")
    obsoleteTimer.Call()
    Sleep 150
    AssertSmoke(DllCall("IsWindowVisible", "Ptr", noticeHwnd), "Old timer hid updated notification")
    AssertSmoke(updated["NoticeTitle"].Text = "new", "Notification did not update content")
    AssertSmoke(WinActive(anchor.Hwnd), "Updated notification stole foreground")
    WaitForSmoke(() => !DllCall("IsWindowVisible", "Ptr", noticeHwnd), "Updated notification did not expire")
    ShowNotification("warning", "keep this warning", 300, "warning")
    ShowNotification("hint", "routine hint", 2000)
    AssertSmoke(updated["NoticeMessage"].Value = "keep this warning", "Routine hint replaced warning")
    WaitForSmoke(() => !DllCall("IsWindowVisible", "Ptr", noticeHwnd), "Ignored hint extended warning timer")
    startup := ShowStartupNotification()
    Sleep 50
    AssertSmoke(WinActive(anchor.Hwnd), "Startup notification stole foreground")
    AssertSmoke(WinGetExStyle(startup.Hwnd) & 0x08000000, "Startup notification permits activation")
    AssertSmoke(startup.Hwnd = noticeHwnd, "Startup notification did not reuse notification window")
    AssertSmoke(startup["NoticeTitle"].Text = "CapsFlow v" . GetCapsLockPlusVersion(), "Startup version did not update")
    longMessage := ""
    loop 50
        longMessage .= "C:\long folder\路径 with spaces\sample.txt" . Chr(10)
    ShowNotification("long error", longMessage, 1000, "error")
    AssertSmoke(updated["NoticeMessage"].Value = longMessage, "Long error content was lost")
    AssertSmoke(WinGetStyle(updated["NoticeMessage"].Hwnd) & 0x200000, "Long error has no vertical scrollbar")
    AssertInsideWorkArea(updated, GetUiWorkArea(anchor.Hwnd), "Notification extends outside work area")
    HideNotification()
    FileAppend("PASS native: notification reuse, stale timers, priority, long messages and focus" . Chr(10), "*", "UTF-8")

    ; 在实际显示器上检查定位；另覆盖负坐标与不同缩放后的窗口尺寸。
    previousMouseMode := A_CoordModeMouse
    loop MonitorGetCount() {
        MonitorGetWorkArea(A_Index, &left, &top, &right, &bottom)
        anchor.Move(left + 20, top + 20)
        WinActivate(anchor.Hwnd)
        area := GetUiWorkArea(anchor.Hwnd)
        AssertSmoke(area.Monitor = A_Index, "Active window selected wrong monitor")
        notice := ShowNotification("monitor", "work area", 100)
        AssertInsideWorkArea(notice, area, "Monitor notification overlaps desktop boundary")
        rect := GetUiWindowRect(notice)
        AssertSmoke(Abs(area.Right - rect.Left - rect.Width - Round(16 * GetUiScale())) <= 2
            && Abs(area.Bottom - rect.Top - rect.Height - Round(16 * GetUiScale())) <= 2, "Notification is not anchored to work-area corner")
        HideNotification()
    }
    AssertSmoke(A_CoordModeMouse = previousMouseMode, "Work-area query changed mouse coordinate mode")
    for area in [{Left: -1920, Top: 40, Right: 0, Bottom: 1040},
        {Left: 0, Top: -1080, Right: 1600, Bottom: -40}] {
        for scale in [1, 1.5, 2] {
            w := Round(360 * scale), h := Round(180 * scale)
            for alignment in ["center", "bottom-right"] {
                pos := GetUiPosition(w, h, area, alignment, Round(16 * scale))
                AssertSmoke(pos.X >= area.Left && pos.Y >= area.Top
                    && pos.X + w <= area.Right && pos.Y + h <= area.Bottom, "Negative-origin/scaled placement escaped bounds")
            }
        }
    }
    FileAppend("PASS native: work areas, negative coordinates and scaled positioning" . Chr(10), "*", "UTF-8")

    help := ShowHelpWindow()
    helpHwnd := help.Hwnd
    list := help["ShortcutList"]
    AssertSmoke(help["HelpCategory"].Text = "常用应用", "Help did not start with common applications")
    AssertSmoke(list.GetText(1, 2) = "Codex", "Help did not put Codex first")
    AssertSmoke(list.GetText(1, 3) = "全局", "Help lost shortcut scope")
    help["HelpCategory"].Focus()
    ControlSend("{Home}{Down 3}", help["HelpCategory"])
    WaitForSmoke(() => help["HelpCategory"].Text = "Visual Studio" && list.GetText(1, 3) = "VS", "Category keyboard change did not refresh table")
    list.Focus()
    ControlSend("{Home}{Down}", list)
    WaitForSmoke(() => InStr(help["ShortcutDetails"].Value, "断点"), "Selected-row details did not update")
    help.Opt("+MinSize320x300")
    help.Show("w520 h400")
    WaitForSmoke(() => GetControlWidth(list) <= 500, "Help list did not resize with window")
    help.GetClientPos(,, &clientW, &clientH)
    list.GetPos(&listX,, &listW)
    help["ShortcutDetails"].GetPos(,, &detailsW)
    AssertSmoke(listX + listW <= clientW && detailsW = listW, "Resized help controls extend beyond client")
    AssertSmoke(ShowHelpWindow().Hwnd = helpHwnd, "Duplicate help window")
    AssertSmoke(help["HelpCategory"].Text = "Visual Studio", "Repeated help reset category")
    AssertInsideWorkArea(help, GetUiWorkArea(help.Hwnd), "Help extends outside work area")
    help.Maximize()
    WaitForSmoke(() => WinGetMinMax(helpHwnd) = 1, "Help did not maximize")
    maximizedRect := GetUiWindowRect(help)
    ShowHelpWindow()
    actualRect := GetUiWindowRect(help)
    AssertSmoke(WinGetMinMax(helpHwnd) = 1
        && Abs(actualRect.Width - maximizedRect.Width) <= 2
        && Abs(actualRect.Height - maximizedRect.Height) <= 2,
        "Repeated help shrank a maximized window without restoring its state")
    WinMinimize(helpHwnd)
    ShowHelpWindow()
    AssertSmoke(WinGetMinMax(helpHwnd) = 1, "Minimized maximized help lost its state")
    loop MonitorGetCount() {
        HideHelpWindow(help)
        MonitorGetWorkArea(A_Index, &left, &top)
        anchor.Move(left + 20, top + 20)
        WinActivate(anchor.Hwnd)
        WaitForSmoke(() => WinActive(anchor.Hwnd), "Help monitor fixture did not activate")
        ShowHelpWindow()
        AssertSmoke(WinGetMinMax(helpHwnd) = 1 && GetUiWorkArea(helpHwnd).Monitor = A_Index,
            "Maximized help did not reopen on the foreground monitor")
    }
    help.Restore()
    WinMinimize(helpHwnd)
    ShowHelpWindow()
    WaitForSmoke(() => WinGetMinMax(helpHwnd) != -1, "Help did not restore")
    PostMessage(0x10, 0, 0,, helpHwnd)
    WaitForSmoke(() => !DllCall("IsWindowVisible", "Ptr", helpHwnd), "Help Close did not hide")
    AssertSmoke(ShowHelpWindow().Hwnd = helpHwnd, "Help Close destroyed reusable window")
    PostMessage(0x100, 0x1B, 0x10001,, helpHwnd)
    PostMessage(0x101, 0x1B, 0xC0010001,, helpHwnd)
    WaitForSmoke(() => !DllCall("IsWindowVisible", "Ptr", helpHwnd), "Help Escape did not hide")
    AssertSmoke(ShowHelpWindow().Hwnd = helpHwnd, "Help Escape destroyed reusable window")
    ShowCodexHelpWindow()
    AssertSmoke(help["HelpCategory"].Text = "Codex 增强", "ShowCodexHelpWindow did not select Codex category")
    AssertSmoke(list.GetText(1, 3) = "Codex", "Codex category list did not load Codex items")
    help.Hide()
    FileAppend("PASS native: help categories, details, resizing, maximize, singleton, Close and Escape" . Chr(10), "*", "UTF-8")

    WaitForSmoke(() => FindConfiguredAppWindow("A") && FindConfiguredAppWindow("B"), "App fixtures did not start")
    a := FindConfiguredAppWindow("A")
    b := FindConfiguredAppWindow("B")
    AssertSmoke(a != b, "Two executable paths matched the same window")
    AssertSmoke(StrLower(WinGetProcessPath(a)) = StrLower(g_Paths["A"]), "App A path mismatch")
    AssertSmoke(StrLower(WinGetProcessPath(b)) = StrLower(g_Paths["B"]), "App B path mismatch")
    AssertSmoke(A_TitleMatchMode = "RegEx" && A_DetectHiddenWindows, "App search leaked matching settings")
    WinActivate(anchor.Hwnd)
    ToggleConfiguredApp("A")
    WaitForSmoke(() => WinActive(a), "Background app did not activate")
    ToggleConfiguredApp("A")
    WaitForSmoke(() => WinGetMinMax(a) = -1, "Active app did not minimize")
    ToggleConfiguredApp("A")
    WaitForSmoke(() => WinActive(a) && WinGetMinMax(a) != -1, "Minimized app did not restore")
    AssertSmoke(!FindConfiguredAppWindow("C"), "Cold-start fixture already exists")
    ToggleConfiguredApp("C")
    WaitForSmoke(() => FindConfiguredAppWindow("C"), "Quoted executable path failed to launch")
    FileAppend("PASS native: path isolation, activate, minimize, restore and cold launch" . Chr(10), "*", "UTF-8")
} catch Error as err {
    FileAppend(err.Message . " at line " . err.Line . Chr(10), "**", "UTF-8")
    exitCode := 1
} finally {
    ; 仅当前台仍属于测试窗口时恢复进入测试前的前台窗口。
    current := WinExist("A")
    owned := false
    if current {
        try {
            currentPath := StrLower(WinGetProcessPath(current))
            owned := WinGetPID(current) = DllCall("GetCurrentProcessId")
            for name, path in g_Paths
                owned := owned || currentPath = StrLower(path)
        }
    }
    if owned && originalActive && WinExist(originalActive)
        try WinActivate(originalActive)
    if IsObject(help)
        help.Destroy()
    if IsObject(startup)
        try startup.Destroy()
    anchor.Destroy()
    ; 冷启动子进程可能继承测试的输出管道，在测试解释器退出前结束它。
    coldWindow := FindConfiguredAppWindow("C")
    if coldWindow && StrLower(WinGetProcessPath(coldWindow)) = StrLower(g_Paths["C"])
        ProcessClose(WinGetPID(coldWindow))
}
ExitApp(exitCode)
'@
}

$originalFixtureRole = [Environment]::GetEnvironmentVariable('CAPSFLOW_ROLE', 'Process')
try {
    $env:CAPSFLOW_ROLE = 'Host'
    [void][IO.Directory]::CreateDirectory($fixtureRoot)

    Check '完整入口从仓库外通过语法检查，函数模块不注册热键' {
        Assert-AhkPackage -ModuleRoot $moduleRoot
        Invoke-AhkValidation -Interpreter $interpreter -ScriptPath (Join-Path $moduleRoot 'src\capsflow.ahk') -WorkingDirectory $fixtureRoot
        $project = [xml][IO.File]::ReadAllText((Join-Path $moduleRoot 'bridge\AhkBridge\AhkBridge.csproj'), $utf8)
        $config = [IO.File]::ReadAllText((Join-Path $moduleRoot 'src\config.ahk'), $utf8)
        $scriptVersion = [regex]::Match($config, 'GetCapsLockPlusVersion\(\)\s*\{\s*return "([^"]+)"').Groups[1].Value
        Assert-Condition ($scriptVersion -and $scriptVersion -ceq $project.Project.PropertyGroup.Version) '脚本与 AhkBridge 版本不一致'
        foreach ($name in @('core.ahk', 'shortcut-catalog.ahk', 'ui.ahk', 'applications.ahk', 'session.ahk')) {
            $text = [IO.File]::ReadAllText((Join-Path $moduleRoot ('src\modules\' + $name)), $utf8)
            Assert-Condition (-not [regex]::IsMatch($text, '(?m)^[ \t]*[^;\r\n]+::')) ('函数模块注册了热键：' + $name)
        }
    }

    Check 'A 只存在全局映射，候选键与 Everything 保持原范围' {
        $common = [IO.File]::ReadAllText((Join-Path $moduleRoot 'src\modules\common-hotkeys.ahk'), $utf8)
        $core = [IO.File]::ReadAllText((Join-Path $moduleRoot 'src\modules\core.ahk'), $utf8)
        $vs = [IO.File]::ReadAllText((Join-Path $moduleRoot 'src\modules\visual-studio.ahk'), $utf8)
        Assert-Condition ([regex]::IsMatch($common, '(?im)^\*sc029::')) '大小写组合键应匹配物理扫描码'
        Assert-Condition ($common.Contains('KeyWait("sc029")') -and $common.Contains('SetCapsLockState(capsEnabled)')) '大小写切换应等待同一物理键释放，并切换当前会话状态'
        Assert-Condition (-not [regex]::IsMatch(($common + $core), '(?i)SetCapsLockState\s*\(?\s*"Always(On|Off)"')) 'CapsLock 不应强制锁定状态'
        Assert-Condition ([regex]::IsMatch($common, '(?im)^\*a::')) '缺少通用 A'
        Assert-Condition (-not [regex]::IsMatch($vs, '(?im)^\s*\*a::')) 'VS 仍覆盖 A'
        $context = ''
        foreach ($line in ($common -split '\r?\n')) {
            if ($line -match '^#HotIf(.*)$') { $context = ($Matches[1] -split ';')[0].Trim() }
            if ($line -match '(?i)^(\*a|\*Tab|d|e|[+!]?x)::') { Assert-Condition ($context -ceq 'IsCapsLockLayerActive()') '通用应用及 RDP 热键必须经过统一的 CapsLock 功能层判断' }
        }
        Assert-Condition ($common -match '(?m)^\*a::[^\r\n]*\s*\{\s*RunCapsLockAction\("a", ToggleAntigravity\)') '缺少全局 A 的 Antigravity 映射'
        $tab = [regex]::Match($common, '(?sm)^\*Tab::.*?^\}').Value
        Assert-Condition ($tab.Contains('GetKeyState("Ctrl", "P")') -and $tab.Contains('GetKeyState("Shift", "P")') -and
            $tab.Contains('DispatchRemoteDesktopAction("rdp-focus-toggle")') -and
            $tab.Contains('DispatchRemoteDesktopAction(isReverse ? "rdp-cycle-prev" : "rdp-cycle-next")')) 'Tab 往返或 Ctrl/Shift 轮转映射错误'
        $moduleSource = (Get-ChildItem -LiteralPath (Join-Path $moduleRoot 'src\modules') -Filter '*.ahk' -File |
            ForEach-Object { [IO.File]::ReadAllText($_.FullName, $utf8) }) -join "`n"
        Assert-Condition (([regex]::Matches($moduleSource, '(?im)^\s*\*Tab\s*::')).Count -eq 1 -and
            $common -match '(?ms)^x::[^}]*DispatchRemoteDesktopAction\("rdp-toggle"\)') 'Tab 重复绑定或 X 往返映射缺失'
        Assert-Condition ($moduleSource -notmatch '(?im)^\s*#HotIf[^\r\n]*GetKeyState\(\s*"CapsLock"') '热键条件不能绕过功能层直接读取 CapsLock'
        Assert-Condition ($common -match '(?m)^d::\s*\{\s*RunCapsLockAction\("d", ToggleCodex\)' -and
            $common -match '(?m)^e::\s*\{\s*RunCapsLockAction\("e", ToggleSublimeText\)') 'D/E 应分别唤起 Codex 和 Sublime Text'
        Assert-Condition ($common -match '(?ms)^\+x::[^}]*"rdp-switcher"' -and
            $common -match '(?ms)^!x::[^}]*"rdp-minimize-all"' -and
            $moduleSource -notmatch '(?m)^\s*\*x::' -and
            $moduleSource -match '(?m)^\^x::\s*\{\s*MarkCapsLockCombo\(\)\s*if IsOnlyCtrlPressed\(') 'X 修饰键分配或归档保护错误'
        Assert-Condition ($common.Contains('#F::') -and -not [regex]::IsMatch($common, '(?im)^\s*\*f::')) 'Everything 键位被更改'
        foreach ($key in @('b', 's', 'g', 'h', 'y', 'f')) {
            Assert-Condition ([regex]::IsMatch($vs, '(?im)^\s*\*' + $key + '::')) ('VS 候选或保留键丢失：' + $key)
        }
        foreach ($text in @($common, $vs)) {
            Assert-Condition ($text.Trim().StartsWith('#HotIf') -and $text.Trim().EndsWith('#HotIf')) '热键模块缺少首尾条件重置'
        }
        # 带 Ctrl 修饰的侧键兜底不能拼成 {^XButton1} 这类非法键名，须原样放行 Ctrl + 侧键。
        foreach ($n in 1, 2) {
            Assert-Condition ($vs -match ('(?s)\^XButton' + $n + '::(?:(?!A_ThisHotkey).)*?SendInput\("\{Blind\}\{XButton' + $n + '\}"\)')) ("VS 调试 Ctrl+侧键 $n 兜底分支键名错误")
        }
        $catalog = [IO.File]::ReadAllText((Join-Path $moduleRoot 'src\modules\shortcut-catalog.ahk'), $utf8)
        Assert-Condition (-not [regex]::IsMatch($catalog, '\["Visual Studio",\s*"(Alt \+ )?CapsLock \+ D"')) '帮助目录仍残留已删除的 VS CapsLock+D 条目'
        $apps = [IO.File]::ReadAllText((Join-Path $moduleRoot 'src\modules\applications.ahk'), $utf8)
        $focus = [regex]::Match($apps, '(?sm)^FocusLocalWindowFromRdp\(.*?(?=^ToggleRemoteDesktop\()').Value
        Assert-Condition ($focus.Contains('WinActivate(hwnd)') -and -not $focus.Contains('WinMinimize(')) '焦点切换不得最小化 RDP'
        Assert-Condition ($focus.Contains('if fromRemote') -and $apps.Contains('ToggleRemoteDesktopFocus(fromRemote)') -and
            $apps.Contains('DispatchRemoteDesktopAction(action, true)')) '远程切出请求不得反向激活 RDP'
        $bridgeMatches = [regex]::Matches($common, '"(rdp-[a-z-]+)"')
        Assert-Condition ($bridgeMatches.Count -eq 6) '六种远程桌面动作必须全部覆盖'
        foreach ($m in $bridgeMatches) {
            $actionName = $m.Groups[1].Value
            Assert-Condition ($apps.Contains('"' + $actionName + '"') -and $apps.Contains('case "' + $actionName + '":')) ('缺少 Host 反向桥接动作分发处理：' + $actionName)
        }
        Assert-Condition (-not $common.Contains('InvokeHostOrRemoteAction')) '仍残留旧版从操作电脑转发应用热键的钩子'
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'verify-hotkey-layout.ps1') -AutoHotkeyPath $interpreter
        Assert-Condition ($LASTEXITCODE -eq 0) '快捷键分配与状态机回归失败'
    }

    Check '启动音文件释放、双角色判定、RDP 稳定排序与局域网桥接规则回归' {
        Write-Fixture (Join-Path $fixtureRoot 'role.txt') "Remote`r`n"
        # 保留原版 PCM WAV 的 44 字节文件头和时长，清空采样数据，避免测试发声。
        $silent = [IO.File]::ReadAllBytes((Join-Path $moduleRoot 'assets\startup.wav'))
        [Array]::Clear($silent, 44, $silent.Length - 44)
        [IO.File]::WriteAllBytes((Join-Path $fixtureRoot 'startup.wav'), $silent)
        $unitScript = @'
#Requires AutoHotkey v2.0
#SingleInstance Off
#Include "__MODULE_ROOT__\src\config.ahk"
#Include "__MODULE_ROOT__\src\modules\core.ahk"
#Include "__MODULE_ROOT__\src\modules\shortcut-catalog.ahk"
#Include "__MODULE_ROOT__\src\modules\ui.ahk"
#Include "__MODULE_ROOT__\src\modules\applications.ahk"
#Include "__MODULE_ROOT__\src\modules\session.ahk"

AssertEq(actual, expected, msg) {
    if actual != expected
        throw Error(msg . " (actual=" . actual . ", expected=" . expected . ")")
}

try {
    ; 在脚本仍常驻时模拟部署覆盖。进程退出后再检查会漏掉 SoundPlay 持有的句柄。
    wav := A_ScriptDir "\startup.wav"
    IntroSound(wav)
    Sleep(3000)
    try FileCopy("__MODULE_ROOT__\assets\startup.wav", wav, true)
    catch as copyError
        throw Error("播放结束后无法覆盖 startup.wav：" . copyError.Message)

    AssertEq(GetMachineRole(), "Remote", "GetMachineRole from role.txt")
    AssertEq(IsRemoteRole(), true, "IsRemoteRole")
    AssertEq(IsHostRole(), false, "IsHostRole")

    sorted := SortHwndsAscending([300, 100, 200])
    AssertEq(sorted[1], 100, "SortHwndsAscending[1]")
    AssertEq(sorted[2], 200, "SortHwndsAscending[2]")
    AssertEq(sorted[3], 300, "SortHwndsAscending[3]")

    ; 3 台机器在稳定排序下的正向与逆向轮转闭环验证
    AssertEq(GetNextRemoteDesktopIndex(3, 1, false), 2, "Cycle forward 1->2")
    AssertEq(GetNextRemoteDesktopIndex(3, 2, false), 3, "Cycle forward 2->3")
    AssertEq(GetNextRemoteDesktopIndex(3, 3, false), 1, "Cycle forward 3->1")
    AssertEq(GetNextRemoteDesktopIndex(3, 1, true), 3, "Cycle reverse 1->3")
    AssertEq(GetNextRemoteDesktopIndex(3, 3, true), 2, "Cycle reverse 3->2")
    AssertEq(GetNextRemoteDesktopIndex(3, 0, false), 1, "Cycle from host forward")
    AssertEq(GetNextRemoteDesktopIndex(3, 0, true), 3, "Cycle from host reverse")

    AssertEq(IsSupportedRemoteBridgeAction("rdp-toggle"), true, "Supported action rdp-toggle")
    AssertEq(IsSupportedRemoteBridgeAction("rdp-focus-toggle"), true, "Supported action rdp-focus-toggle")
    AssertEq(IsSupportedRemoteBridgeAction("rdp-switcher"), true, "Supported action rdp-switcher")
    AssertEq(IsSupportedRemoteBridgeAction("rdp-cycle-next"), true, "Supported action rdp-cycle-next")
    AssertEq(IsSupportedRemoteBridgeAction("rdp-cycle-prev"), true, "Supported action rdp-cycle-prev")
    AssertEq(IsSupportedRemoteBridgeAction("rdp-minimize-all"), true, "Supported action rdp-minimize-all")
    AssertEq(IsSupportedRemoteBridgeAction("codex"), false, "Reject legacy forward action codex")
    AssertEq(IsSupportedRemoteBridgeAction("unknown-cmd"), false, "Reject unknown action")

    probe := "ahk-probe"
    payload := Buffer(StrPut(probe, "UTF-8"))
    StrPut(probe, payload, "UTF-8")
    copyData := Buffer(A_PtrSize * 3, 0)
    NumPut("UPtr", 0x53474252, "UInt", payload.Size, copyData)
    NumPut("Ptr", payload.Ptr, copyData, A_PtrSize * 2)
    AssertEq(OnRemoteBridgeCopyData(0, copyData.Ptr, 0x004A, 0), 1, "ACK the connection probe")

    iniPath := "__FIXTURE_ROOT__\bridge-test.ini"
    IniWrite("http://100.64.0.9:19847/", iniPath, "Targets", "Host")
    IniWrite("http://100.64.0.8:19847", iniPath, "Targets", "Default")
    AssertEq(ResolveRemoteBridgeTargetUrl(iniPath, "host", 19847, false), "http://100.64.0.9:19847", "Case-insensitive target lookup")
    AssertEq(ResolveRemoteBridgeTargetUrl(iniPath, "OtherBox", 19847, false), "http://100.64.0.8:19847", "Default fallback lookup")
    IniDelete(iniPath, "Targets", "Default")
    AssertEq(ResolveRemoteBridgeTargetUrl(iniPath, "192.168.1.55", 19847, true), "http://192.168.1.55:19847", "Direct host fallback")
    AssertEq(ResolveRemoteBridgeTargetUrl(iniPath, "192.168.1.55:3390", 19847, true), "http://192.168.1.55:19847", "Strip custom RDP port before formatting bridge URL")
    AssertEq(ResolveRemoteBridgeTargetUrl(iniPath, "fe80::1", 19847, true), "http://[fe80::1]:19847", "Bracket bare IPv6 host")
    AssertEq(ResolveRemoteBridgeTargetUrl(iniPath, "bad host name", 19847, true), "", "Reject unsafe host fallback")
    AssertEq(ResolveHostBridgeTarget(iniPath, 19847, false, true), "http://100.64.0.9:19847", "Prefer explicit Host target")
    IniDelete(iniPath, "Targets", "Host")
    IniWrite("http://100.64.0.8:19847", iniPath, "Targets", "Default")
    AssertEq(ResolveHostBridgeTarget(iniPath, 19847, false, true), "http://100.64.0.8:19847", "Prefer existing Default over automatic detection")
    ExitApp(0)
} catch as err {
    FileAppend(err.Message . Chr(10), "*", "UTF-8")
    ExitApp(1)
}
'@
        $unitPath = Join-Path $fixtureRoot 'remote-unit-smoke.ahk'
        Write-Fixture $unitPath ($unitScript.Replace('__MODULE_ROOT__', $moduleRoot).Replace('__FIXTURE_ROOT__', $fixtureRoot))
        $res = Invoke-AhkProcess -Interpreter $interpreter -Arguments ('/ErrorStdOut=UTF-8 "' + $unitPath + '"') -WorkingDirectory $fixtureRoot
        Assert-Condition ($res.ExitCode -eq 0) ('AHK 单元测试失败：' + $res.ErrorText + $res.Output)
    }

    Check 'CAPSFLOW_DEST 与 CAPSFLOW_ROLE 环境变量及 role.txt 持久化' {
        $hadEnvDest = Test-Path Env:CAPSFLOW_DEST
        $prevDest = $env:CAPSFLOW_DEST
        $hadEnvRole = Test-Path Env:CAPSFLOW_ROLE
        $prevRole = $env:CAPSFLOW_ROLE
        try {
            $customDest = Join-Path $fixtureRoot 'custom dest'
            $env:CAPSFLOW_DEST = ' "' + $customDest + '" '
            Assert-Condition ((Get-AhkDefaultDestination) -eq [IO.Path]::GetFullPath($customDest)) '未优先读取 CAPSFLOW_DEST'
            $env:CAPSFLOW_DEST = '   '
            Assert-Condition ([string]::IsNullOrWhiteSpace((Get-AhkConfiguredSetting -Name 'CAPSFLOW_DEST'))) '进程空白覆写 CAPSFLOW_DEST 时不应穿透到注册表'

            $source = New-PackageFixture
            $roleTarget = Join-Path $fixtureRoot 'role runtime'
            $env:CAPSFLOW_ROLE = 'remote'
            $result = Invoke-FixtureDeployment $source $roleTarget
            Assert-Condition ($result.ExitCode -eq 0) $result.ErrorText
            $roleFile = Join-Path $roleTarget 'role.txt'
            $roleBytes = [IO.File]::ReadAllBytes($roleFile)
            Assert-Condition (-not ($roleBytes.Length -ge 3 -and $roleBytes[0] -eq 0xEF -and $roleBytes[1] -eq 0xBB -and $roleBytes[2] -eq 0xBF)) 'role.txt 不应包含 UTF-8 BOM'
            Assert-Condition ([IO.File]::ReadAllText($roleFile, $utf8) -ceq 'Remote') 'role.txt 未规范化为 Remote'

            Write-Fixture $roleFile 'OldRole'
            $ini = Join-Path $roleTarget 'remote-bridge.ini'
            Write-Fixture $ini "[Bridge]`r`nAutoStartTrayOnRemote=true`r`n"
            $iniHash = (Get-AhkFileHash -LiteralPath $ini).Hash
            $before = Get-FixtureHashes $roleTarget
            $result = Invoke-FixtureDeployment $source $roleTarget
            Assert-Condition ($result.ExitCode -ne 0 -and (Get-FixtureHashes $roleTarget) -eq $before) '无法识别的角色应要求显式选择，且不修改运行目录'
            $result = Invoke-FixtureDeployment $source $roleTarget '-SkipReload -Role Remote'
            Assert-Condition ($result.ExitCode -eq 0) $result.ErrorText
            Assert-Condition ([IO.File]::ReadAllText($roleFile, $utf8) -ceq 'Remote') '显式部署未将原角色更新为 Remote'
            Assert-Condition ((Get-AhkFileHash -LiteralPath $ini).Hash -eq $iniHash) '角色更新不应覆盖桥接配置'
        } finally {
            if (-not $hadEnvDest) { Remove-Item Env:CAPSFLOW_DEST -ErrorAction SilentlyContinue }
            else { $env:CAPSFLOW_DEST = $prevDest }
            if (-not $hadEnvRole) { Remove-Item Env:CAPSFLOW_ROLE -ErrorAction SilentlyContinue }
            else { $env:CAPSFLOW_ROLE = $prevRole }
        }
    }

    Check 'DryRun 不写目标，已有桥接安装需要完整发布产物' {
        $source = New-PackageFixture
        $target = Join-Path $fixtureRoot 'dry run existing'
        Write-Fixture (Join-Path $target 'keep.txt') 'unchanged'
        $before = Get-FixtureHashes $target
        $result = Invoke-FixtureDeployment $source $target '-DryRun'
        Assert-Condition ($result.ExitCode -eq 0) $result.ErrorText
        Assert-Condition ((Get-FixtureHashes $target) -eq $before -and -not (Test-Path -LiteralPath (Join-Path $target 'Backup'))) 'DryRun 修改了目标'
        $newTarget = Join-Path $fixtureRoot 'dry run absent'
        $result = Invoke-FixtureDeployment $source $newTarget '-DryRun'
        Assert-Condition ($result.ExitCode -eq 0 -and -not (Test-Path -LiteralPath $newTarget)) 'DryRun 创建了目录'

        Write-Fixture (Join-Path $target 'bridge\AhkBridge.exe') '旧桥接程序'
        $before = Get-FixtureHashes $target
        $result = Invoke-FixtureDeployment $source $target '-DryRun'
        Assert-Condition ($result.ExitCode -ne 0 -and $result.ErrorText.Contains('发布产物缺少')) '已有桥接安装时缺少产物应拦截部署'
        Assert-Condition ((Get-FixtureHashes $target) -eq $before) '产物校验失败时修改了目标'
    }

    Check '含空格路径部署完整包，旧入口名称、备份和无关文件均正确' {
        $source = New-PackageFixture
        $target = Join-Path $fixtureRoot 'runtime with spaces'
        Write-Fixture (Join-Path $target 'capsflow.ahk') 'legacy entry'
        Write-Fixture (Join-Path $target 'capsflow-Surface.ahk') 'surface untouched'
        Write-Fixture (Join-Path $target 'lib\keep.txt') 'shared lib untouched'
        Write-Fixture (Join-Path $target 'modules\unmanaged.txt') 'unmanaged module untouched'
        $result = Invoke-FixtureDeployment $source $target
        Assert-Condition ($result.ExitCode -eq 0) $result.ErrorText
        foreach ($file in @(Get-AhkManagedFiles)) {
            Assert-Condition ((Get-AhkFileHash (Join-Path $source $file.Source)).Hash -eq (Get-AhkFileHash (Join-Path $target $file.Target)).Hash) ('部署文件不一致：' + $file.Target)
        }
        Assert-Condition ([IO.File]::ReadAllText((Join-Path $target 'capsflow-Surface.ahk')) -eq 'surface untouched') 'Surface 被修改'
        Assert-Condition ([IO.File]::ReadAllText((Join-Path $target 'lib\keep.txt')) -eq 'shared lib untouched') '共享 lib 被修改'
        Assert-Condition ([IO.File]::ReadAllText((Join-Path $target 'modules\unmanaged.txt')) -eq 'unmanaged module untouched') '无关模块被修改'
        $savedEntry = @(Get-ChildItem -LiteralPath (Join-Path $target 'Backup') -Recurse -File -Filter 'capsflow.ahk')
        Assert-Condition ($savedEntry.Count -eq 1 -and [IO.File]::ReadAllText($savedEntry[0].FullName) -eq 'legacy entry') '缺少原入口备份'
        Invoke-AhkValidation -Interpreter $interpreter -ScriptPath (Join-Path $target 'capsflow.ahk') -WorkingDirectory $fixtureRoot

        # 分别验证源码和部署后的资源路径、默认启动音和本地静音。只加载图标，不播放声音。
        Write-Fixture (Join-Path $target 'local.ini') "[UI]`r`nStartupSoundEnabled=0`r`n"
        foreach ($dir in @((Join-Path $source 'src'), $target)) {
            $probe = Join-Path $dir 'asset-probe.ahk'
            Write-Fixture $probe @'
#Requires AutoHotkey v2.0
#NoTrayIcon
#Include "%A_ScriptDir%\config.ahk"
paths := GetConfiguredPaths()
if GetUiSettings()["StartupSoundEnabled"] != Integer(A_Args[1]) || !FileExist(paths["StartupSound"])
    ExitApp(1)
SplitPath(paths["TrayIcon"], &iconFile)
if iconFile != "capsflow-ahk.ico"
    ExitApp(3)
icon := LoadPicture(paths["TrayIcon"], "w16 h16", &kind)
if !icon || kind != 1
    ExitApp(2)
DllCall("DestroyIcon", "Ptr", icon)
ExitApp(0)
'@
            $sound = [int]($dir -ne $target)
            $result = Invoke-AhkProcess -Interpreter $interpreter -Arguments ('/ErrorStdOut=UTF-8 "' + $probe + '" ' + $sound)
            Assert-Condition ($result.ExitCode -eq 0) "资源加载失败：$dir ($($result.ExitCode)) $($result.ErrorText)"
        }
    }

    Check '重复部署跳过未变且被占用的资源' {
        $source = New-PackageFixture
        $target = Join-Path $fixtureRoot 'unchanged locked resource'
        $result = Invoke-FixtureDeployment $source $target
        Assert-Condition ($result.ExitCode -eq 0) $result.ErrorText
        $audio = Join-Path $target 'assets\startup.wav'
        $beforeHash = (Get-AhkFileHash -LiteralPath $audio).Hash
        $beforeWrite = [IO.File]::GetLastWriteTimeUtc($audio)
        $lock = [IO.File]::Open($audio, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
        try { $result = Invoke-FixtureDeployment $source $target }
        finally { $lock.Dispose() }
        Assert-Condition ($result.ExitCode -eq 0) ('未变资源被重复覆盖：' + $result.ErrorText)
        Assert-Condition ((Get-AhkFileHash -LiteralPath $audio).Hash -eq $beforeHash -and [IO.File]::GetLastWriteTimeUtc($audio) -eq $beforeWrite) '重复部署改变了未变资源'
    }

    Check '缺失依赖或语法错误时返回失败，运行目录不写入' {
        foreach ($fault in @('missing', 'syntax')) {
            $source = New-PackageFixture
            if ($fault -eq 'missing') { Remove-Item -LiteralPath (Join-Path $source 'src\modules\ui.ahk') }
            else { Write-Fixture (Join-Path $source 'src\capsflow.ahk') "#Requires AutoHotkey v2.0`r`nthis is not valid (`r`n" }
            $target = Join-Path $fixtureRoot ('invalid-' + $fault)
            $result = Invoke-FixtureDeployment $source $target
            Assert-Condition ($result.ExitCode -ne 0 -and -not (Test-Path -LiteralPath $target)) '错误源包仍写入了目标'
        }
    }

    Check '拒绝磁盘根目录、源码目录、目标及祖先目录联接' {
        $source = New-PackageFixture
        foreach ($target in @([IO.Path]::GetPathRoot($fixtureRoot), $source)) {
            $result = Invoke-FixtureDeployment $source $target '-DryRun'
            Assert-Condition ($result.ExitCode -ne 0) '未拒绝不合适的目标目录'
        }
        $target = Join-Path $fixtureRoot 'junction runtime'
        $outside = Join-Path $fixtureRoot 'outside assets'
        Write-Fixture (Join-Path $outside 'keep.txt') 'outside untouched'
        [void][IO.Directory]::CreateDirectory($target)
        $junction = Join-Path $target 'assets'
        [void](New-Item -ItemType Junction -Path $junction -Target $outside)
        try {
            $result = Invoke-FixtureDeployment $source $target '-DryRun'
            Assert-Condition ($result.ExitCode -ne 0) '未拒绝联接目标'
            Assert-Condition ([IO.File]::ReadAllText((Join-Path $outside 'keep.txt')) -eq 'outside untouched') '联接指向内容被修改'
        } finally {
            # 只移除联接本身，不递归遍历联接目标。
            [IO.Directory]::Delete($junction)
        }
        $realParent = Join-Path $fixtureRoot 'real runtime parent'
        $realTarget = Join-Path $realParent 'runtime'
        Write-Fixture (Join-Path $realTarget 'keep.txt') 'parent junction target untouched'
        $before = Get-FixtureHashes $realTarget
        $parentAlias = Join-Path $fixtureRoot 'parent junction'
        [void](New-Item -ItemType Junction -Path $parentAlias -Target $realParent)
        try {
            $result = Invoke-FixtureDeployment $source (Join-Path $parentAlias 'runtime') '-DryRun'
            Assert-Condition ($result.ExitCode -ne 0) '未拒绝经过祖先目录联接的目标'
            Assert-Condition ((Get-FixtureHashes $realTarget) -eq $before) '祖先联接指向内容被修改'
            Assert-Condition (-not [IO.Directory]::Exists((Join-Path $realTarget 'Backup'))) '拒绝目标时仍创建了备份'
        } finally {
            [IO.Directory]::Delete($parentAlias)
        }
    }

    Check '复制中途失败后恢复原文件，移除本次新增文件' {
        $source = New-PackageFixture
        $target = Join-Path $fixtureRoot 'locked runtime'
        Write-Fixture (Join-Path $target 'config.ahk') 'old config'
        Write-Fixture (Join-Path $target 'modules\ui.ahk') 'locked old ui'
        Write-Fixture (Join-Path $target 'capsflow.ahk') 'old entry'
        Write-Fixture (Join-Path $target 'keep.txt') 'unrelated'
        $before = Get-FixtureHashes $target
        $lock = [IO.File]::Open((Join-Path $target 'modules\ui.ahk'), [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
        try { $result = Invoke-FixtureDeployment $source $target }
        finally { $lock.Dispose() }
        Assert-Condition ($result.ExitCode -ne 0) '锁定文件未导致预期部署失败'
        Assert-Condition ((Get-FixtureHashes $target) -eq $before) ('复制失败未正确回退：' + $result.ErrorText)
    }

    Check '重载失败后恢复旧入口并重新启动旧实例，不挂载正式热键' {
        $source = New-PackageFixture
        $target = Join-Path $fixtureRoot 'reload failure runtime'
        $oldScript = "#Requires AutoHotkey v2.0`r`n#SingleInstance Force`r`nPersistent()`r`n"
        $entry = Join-Path $target 'capsflow.ahk'
        Write-Fixture $entry $oldScript
        Write-Fixture (Join-Path $source 'src\capsflow.ahk') "#Requires AutoHotkey v2.0`r`n#SingleInstance Force`r`nExitApp(73)`r`n"
        $oldProcess = Start-Process -FilePath $interpreter -ArgumentList @('/ErrorStdOut=UTF-8', ('"' + $entry + '"')) -PassThru -WindowStyle Hidden
        $oldProcessId = $oldProcess.Id
        $script:fixtureProcesses.Add($oldProcessId)
        $oldProcess.Dispose()
        Start-Sleep -Milliseconds 250
        $result = Invoke-FixtureDeployment $source $target ''
        $restored = @(Get-AhkScriptProcessIds -Interpreter $interpreter -ScriptPath $entry)
        foreach ($processId in $restored) { $script:fixtureProcesses.Add($processId) }
        Assert-Condition ($result.ExitCode -ne 0) '预期失败的启动返回了成功'
        Assert-Condition ([IO.File]::ReadAllText($entry, $utf8) -ceq $oldScript) '未恢复旧入口'
        Assert-Condition ($restored.Count -eq 1 -and $restored[0] -ne $oldProcessId) ('旧实例未恢复：' + $result.ErrorText)
    }

    Check '可选 UIAccess 清单修补、编码保留、降级回退与无静默提权保护' {
        $uiaBox = Join-Path $fixtureRoot 'uiaccess sandbox'
        $isolatedOnly = Join-Path $uiaBox 'only-uia'
        $withSibling = Join-Path $uiaBox 'with-sibling'
        [void][IO.Directory]::CreateDirectory($isolatedOnly)
        [void][IO.Directory]::CreateDirectory($withSibling)

        $patchedOnly = Join-Path $isolatedOnly 'AutoHotkey_UIA.exe'
        Copy-Item -LiteralPath $interpreter -Destination $patchedOnly
        $beforeManifest = Get-AhkEmbeddedManifestInfo -LiteralPath $patchedOnly
        Assert-Condition (-not $beforeManifest.HasUiAccess -and $beforeManifest.Languages.Count -ge 1) '基础解释器不应默认开启 uiAccess'

        [CapsFlow.AhkPeManifestHelper]::EnableUiAccessManifest($patchedOnly)
        $afterManifest = Get-AhkEmbeddedManifestInfo -LiteralPath $patchedOnly
        Assert-Condition ($afterManifest.HasUiAccess -and ($afterManifest.Languages -join ',') -eq ($beforeManifest.Languages -join ',')) 'RT_MANIFEST 未原地启用 uiAccess=true 或语言项被破坏'

        $tempCert = $null
        try {
            Initialize-AhkSecurityModules
            $tempCert = New-SelfSignedCertificate -Subject 'CN=CapsFlow UIAccess Fixture' -Type CodeSigningCert `
                -KeyAlgorithm RSA -KeyLength 2048 -HashAlgorithm SHA256 -KeyExportPolicy NonExportable `
                -CertStoreLocation 'Cert:\CurrentUser\My' -NotAfter (Get-Date).AddYears(1)
            [void](Set-AuthenticodeSignature -LiteralPath $patchedOnly -Certificate $tempCert -HashAlgorithm SHA256)
            # 对已签名二进制再次执行清单修补，确认 StripCertificates 可幂等剥离旧签名表
            [CapsFlow.AhkPeManifestHelper]::EnableUiAccessManifest($patchedOnly)
            Assert-Condition ((Get-AuthenticodeSignature -LiteralPath $patchedOnly).Status -eq [Management.Automation.SignatureStatus]::NotSigned) '未剥离旧 PE 签名表'
            Assert-Condition (Get-AhkEmbeddedManifestInfo -LiteralPath $patchedOnly).HasUiAccess '重打补丁后丢失 uiAccess=true'
        } finally {
            if ($null -ne $tempCert) {
                $certPath = Join-Path 'Cert:\CurrentUser\My' $tempCert.Thumbprint
                if (Test-Path -LiteralPath $certPath) {
                    Remove-Item -LiteralPath $certPath -DeleteKey -Force -ErrorAction SilentlyContinue
                }
            }
        }

        $rejectedUiaBase = $false
        try {
            [void](Resolve-AhkInterpreter -Path $patchedOnly)
        } catch {
            $rejectedUiaBase = $_.Exception.Message.Contains('740')
        }
        Assert-Condition $rejectedUiaBase '单放 uiAccess=true 解释器时应明确拦截并提示错误 740 原因'

        $siblingUia = Join-Path $withSibling 'AutoHotkey_UIA.exe'
        $siblingNormal = Join-Path $withSibling 'AutoHotkey.exe'
        Copy-Item -LiteralPath $patchedOnly -Destination $siblingUia
        Copy-Item -LiteralPath $interpreter -Destination $siblingNormal
        Assert-Condition ((Resolve-AhkInterpreter -Path $siblingUia) -ieq [IO.Path]::GetFullPath($siblingNormal)) '存在同目录普通解释器时应自动回退至普通解释器做语法校验'

        # 验证 UTF-16 LE 含中文路径的 local.ini 读写不丢失编码与自定义键
        $utf16Ini = Join-Path $uiaBox 'local.ini'
        $initialIni = "[UI]`r`nStartupSoundEnabled=0`r`n`r`n[Paths]`r`nEverything=D:\工具箱\Everything\Everything.exe`r`n"
        [IO.File]::WriteAllText($utf16Ini, $initialIni, [Text.Encoding]::Unicode)
        Assert-Condition (-not (Test-AhkUiAccessRequested -DestinationDirectory $uiaBox)) '默认不应请求 UIAccess'
        Set-AhkLocalIniValue -IniPath $utf16Ini -Section 'UI' -Key 'EnableUIAccess' -Value '1'
        Assert-Condition (Test-AhkUiAccessRequested -DestinationDirectory $uiaBox) '写入 EnableUIAccess=1 后未生效'
        $iniBytes = [IO.File]::ReadAllBytes($utf16Ini)
        Assert-Condition ($iniBytes.Length -ge 2 -and $iniBytes[0] -eq 0xFF -and $iniBytes[1] -eq 0xFE) 'UTF-16 LE BOM 丢失'

        # 未受 LocalMachine\Root 信任或文件不存在时，Resolve-AhkRuntimeInterpreter 必须安全降级回普通解释器
        $fallbackSpec = Resolve-AhkRuntimeInterpreter -DestinationDirectory $uiaBox -FallbackInterpreter $interpreter -UiaPath $patchedOnly -Quiet
        Assert-Condition (-not $fallbackSpec.UseUiAccess -and $fallbackSpec.Path -ieq $interpreter) '未信任的 UIAccess 二进制未安全降级至普通解释器'

        $uiaProbe = Join-Path $uiaBox 'uia-probe.ahk'
        $uiaProbeSource = @'
#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Include "__MODULE_ROOT__\src\config.ahk"
#Include "__MODULE_ROOT__\src\modules\core.ahk"
#Include "__MODULE_ROOT__\src\modules\shortcut-catalog.ahk"
#Include "__MODULE_ROOT__\src\modules\ui.ahk"
#Include "__MODULE_ROOT__\src\modules\applications.ahk"
#Include "__MODULE_ROOT__\src\modules\session.ahk"
if GetUiSettings()["EnableUIAccess"] != 1
    ExitApp(11)
if GetConfiguredPaths()["Everything"] != "D:\工具箱\Everything\Everything.exe"
    ExitApp(12)
if IsCurrentProcessUiAccess()
    ExitApp(13)
if !DllCall("user32\ChangeWindowMessageFilterEx", "Ptr", A_ScriptHwnd, "UInt", 0x004A, "UInt", 1, "Ptr", 0, "Int")
    ExitApp(14)
ExitApp(0)
'@
        Write-Fixture $uiaProbe ($uiaProbeSource.Replace('__MODULE_ROOT__', $moduleRoot))
        $probeRes = Invoke-AhkProcess -Interpreter $interpreter -Arguments ('/ErrorStdOut=UTF-8 "' + $uiaProbe + '"') -WorkingDirectory $uiaBox
        Assert-Condition ($probeRes.ExitCode -eq 0) ("UIAccess AHK 运行时探测失败 (code=$($probeRes.ExitCode))：" + $probeRes.ErrorText + $probeRes.Output)

        # 验证 manage-uiaccess.ps1 Status 免提权可用，且非受信任路径与非提权 Enable 快速拒绝（绝不弹窗提权）
        $manageScript = Join-Path $moduleRoot 'scripts\manage-uiaccess.ps1'
        $statusRes = Invoke-AhkProcess -Interpreter (Get-Command powershell.exe).Source -TimeoutMilliseconds 30000 `
            -Arguments ('-NoProfile -ExecutionPolicy Bypass -File "' + $manageScript + '" -Action Status -DestinationDirectory "' + $uiaBox + '" -AutoHotkeyPath "' + $interpreter + '" -UiaInterpreterPath "' + $patchedOnly + '"')
        Assert-Condition ($statusRes.ExitCode -eq 0 -and $statusRes.Output.Contains('EnableUIAccess=1')) ('Status 执行失败：' + $statusRes.ErrorText + $statusRes.Output)

        $untrustedRes = Invoke-AhkProcess -Interpreter (Get-Command powershell.exe).Source -TimeoutMilliseconds 30000 `
            -Arguments ('-NoProfile -ExecutionPolicy Bypass -File "' + $manageScript + '" -Action Enable -DestinationDirectory "' + $uiaBox + '" -AutoHotkeyPath "' + $interpreter + '" -UiaInterpreterPath "' + $patchedOnly + '"')
        Assert-Condition ($untrustedRes.ExitCode -ne 0 -and $untrustedRes.ErrorText.Contains('受保护系统目录')) '未拦截非受信任系统目录的 UIAccess 路径'

        # 受保护目录内的非约定文件名也要拒绝，防止 Enable 覆盖、Disable 删除其他程序。路径不存在，不会写入任何文件。
        $wrongLeafPath = Join-Path $env:ProgramFiles 'CapsFlow\notepad.exe'
        $wrongLeafRes = Invoke-AhkProcess -Interpreter (Get-Command powershell.exe).Source -TimeoutMilliseconds 30000 `
            -Arguments ('-NoProfile -ExecutionPolicy Bypass -File "' + $manageScript + '" -Action Enable -DestinationDirectory "' + $uiaBox + '" -AutoHotkeyPath "' + $interpreter + '" -UiaInterpreterPath "' + $wrongLeafPath + '"')
        Assert-Condition ($wrongLeafRes.ExitCode -ne 0 -and $wrongLeafRes.ErrorText.Contains('文件名必须为')) '未拦截非约定文件名的 UIAccess 目标路径'

        $isAdminNow = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        if (-not $isAdminNow) {
            $nonAdminRes = Invoke-AhkProcess -Interpreter (Get-Command powershell.exe).Source -TimeoutMilliseconds 30000 `
                -Arguments ('-NoProfile -ExecutionPolicy Bypass -File "' + $manageScript + '" -Action Enable -DestinationDirectory "' + $uiaBox + '" -AutoHotkeyPath "' + $interpreter + '"')
            Assert-Condition ($nonAdminRes.ExitCode -ne 0 -and $nonAdminRes.ErrorText.Contains('管理员 PowerShell')) '非管理员环境下未给出明确管理员指引'
        }
    }

    Check '函数模块实测通知、帮助和应用窗口切换' {
        # 测试代码保存在本脚本后续生成的临时夹具中，不加载正式热键模块。
        $nativeSource = Get-NativeSmokeSource
        $nativeSource = $nativeSource.Replace('__MODULE_ROOT__', $moduleRoot).Replace('__FIXTURE_ROOT__', $fixtureRoot)
        Write-Fixture (Join-Path $fixtureRoot 'window-smoke.ahk') $nativeSource
        foreach ($name in @('fixture-a', 'fixture-b', 'fixture-c')) {
            Copy-Item -LiteralPath $interpreter -Destination (Join-Path $fixtureRoot ($name + '.exe'))
            $fixtureScript = "#Requires AutoHotkey v2.0`r`n#SingleInstance Off`r`nfixtureGui := Gui(, `"AHK $name`")`r`nfixtureGui.Add(`"Text`",, `"isolated fixture`")`r`nfixtureGui.Show(`"NA x20 y20 w180 h80`")`r`nSetTimer(() => ExitApp(), -30000)`r`n"
            Write-Fixture (Join-Path $fixtureRoot ($name + '.ahk')) $fixtureScript
            if ($name -ne 'fixture-c') {
                $fixtureProcess = Start-Process -FilePath (Join-Path $fixtureRoot ($name + '.exe')) -PassThru -WindowStyle Hidden
                $script:fixtureProcesses.Add($fixtureProcess.Id)
                $fixtureProcess.Dispose()
            }
        }
        Start-Sleep -Milliseconds 250
        $nativeEntry = Join-Path $fixtureRoot 'window-smoke.ahk'
        $stdout = Join-Path $fixtureRoot 'window-smoke.stdout.txt'
        $stderr = Join-Path $fixtureRoot 'window-smoke.stderr.txt'
        $nativeProcess = New-AhkDetachedProcess -Interpreter $interpreter -EntryPath $nativeEntry -StdoutPath $stdout -StderrPath $stderr
        try {
            [void]$nativeProcess.Handle
            $watch = [Diagnostics.Stopwatch]::StartNew()
            do {
                $nativeProcess.Refresh()
                if ($nativeProcess.HasExited) { break }
                Start-Sleep -Milliseconds 50
            } while ($watch.ElapsedMilliseconds -lt 20000)
            $finished = $nativeProcess.HasExited
            Write-Host (Read-FixtureLog $stdout)
            Assert-Condition $finished ('窗口回归未能在 20 秒内退出：' + (Read-FixtureLog $stderr))
            Assert-Condition ($nativeProcess.ExitCode -eq 0) (Read-FixtureLog $stderr)
        } finally {
            if (-not $nativeProcess.HasExited) {
                Stop-Process -Id $nativeProcess.Id -ErrorAction SilentlyContinue
                [void]$nativeProcess.WaitForExit(3000)
            }
            $nativeProcess.Dispose()
        }
    } -UiTest

    Write-Host ("通过全部 {0} 项 AutoHotkey 回归检查。" -f $script:passed)
    exit 0
} catch {
    Write-Error $_ -ErrorAction Continue
    exit 1
} finally {
    [Environment]::SetEnvironmentVariable('CAPSFLOW_ROLE', $originalFixtureRole, 'Process')
    foreach ($processId in @($script:fixtureProcesses.ToArray() | Select-Object -Unique)) {
        $process = Get-Process -Id $processId -ErrorAction SilentlyContinue
        if ($process) {
            $owned = $process.Path -and $process.Path.StartsWith($fixtureRoot + '\', [StringComparison]::OrdinalIgnoreCase)
            if (-not $owned -and $process.Path -eq $interpreter) {
                $entry = Join-Path $fixtureRoot 'reload failure runtime\capsflow.ahk'
                $owned = @(Get-AhkScriptProcessIds -Interpreter $interpreter -ScriptPath $entry) -contains $processId
            }
            if ($owned) {
                Stop-Process -Id $processId -ErrorAction SilentlyContinue
                [void]$process.WaitForExit(3000)
            }
            $process.Dispose()
        }
    }
    # 冷启动夹具的 PID 由窗口测试产生，按本次专属完整路径定位后结束。
    foreach ($process in @(Get-Process -Name 'fixture-c' -ErrorAction SilentlyContinue)) {
        if ($process.Path -eq (Join-Path $fixtureRoot 'fixture-c.exe')) {
            Stop-Process -Id $process.Id -ErrorAction SilentlyContinue
            [void]$process.WaitForExit(3000)
        }
        $process.Dispose()
    }
    Start-Sleep -Milliseconds 100
    $checkedRoot = [IO.Path]::GetFullPath($fixtureRoot)
    $tempPrefix = [IO.Path]::GetFullPath($env:TEMP).TrimEnd('\') + '\capsflow-ahk-test-'
    if ($checkedRoot.StartsWith($tempPrefix, [StringComparison]::OrdinalIgnoreCase) -and [IO.Directory]::Exists($checkedRoot)) {
        try { Remove-Item -LiteralPath $checkedRoot -Recurse -Force } catch { Write-Warning "测试目录保留：$checkedRoot" }
    }
}
