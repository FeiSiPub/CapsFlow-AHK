# 必须先完成本地提交和 Release 编译。只使用临时目录，不启动正式热键。
[CmdletBinding()]
param([string]$AutoHotkeyPath = '')
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
. (Join-Path $repo 'scripts\validate.ps1') -AutoHotkeyPath $AutoHotkeyPath
$exe = Resolve-AhkInterpreter -Path $AutoHotkeyPath
$root = Join-Path ([IO.Path]::GetTempPath()) ('capsflow-install-' + [guid]::NewGuid().ToString('N'))
$runtime = Join-Path $root '临时 安装'
$entry = Join-Path $runtime 'capsflow.ahk'

function Invoke-Operation {
    param([string]$Name, [string[]]$Options, [int]$Expected = 0)
    $command = Join-Path $repo "scripts\$Name.ps1"
    $ErrorActionPreference = 'Continue'
    $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $command -DestinationDirectory $runtime @Options 2>&1
    $ErrorActionPreference = 'Stop'
    if ($LASTEXITCODE -ne $Expected) { throw "$Name 结果异常 $out" }
}
try {
    [void][IO.Directory]::CreateDirectory($runtime)
    $legacy = Join-Path $runtime 'AutoHotkey_legacy.ahk'
    [IO.File]::WriteAllText($legacy, '; legacy')
    $options = @('-SkipReload','-AutoHotkeyPath',$exe,'-RequireBridge')
    Invoke-Operation deploy ($options + @('-Role','Remote')) 1
    if ([IO.File]::Exists($entry)) { throw '不应覆盖旧版' }
    Remove-Item -LiteralPath $legacy
    Invoke-Operation install @('-SkipReload','-AutoHotkeyPath',$exe,'-NoDesktopShortcut','-Role','Remote')
    if ([IO.File]::ReadAllText((Join-Path $runtime 'repo-root.txt')).Trim() -ne $repo) { throw '安装未记录仓库路径，托盘面板将无法定位仓库' }
    $local = Join-Path $runtime 'local.ahk'
    Copy-Item -LiteralPath (Join-Path $repo 'config\examples\local.example.ahk') -Destination $local
    $ini = Join-Path $runtime 'local.ini'
    Copy-Item -LiteralPath (Join-Path $repo 'config\examples\local.ini.example') -Destination $ini
    [IO.File]::AppendAllText($ini, [Environment]::NewLine + 'Everything=C:\Tools\Custom Search.exe' + [Environment]::NewLine)
    $bridgeIni = Join-Path $runtime 'remote-bridge.ini'
    [IO.File]::WriteAllText($bridgeIni, '[Bridge]')
    $role = Join-Path $runtime 'role.txt'
    $preserved = @($local, $ini, $bridgeIni, $role)
    $hashes = $preserved | ForEach-Object { (Get-AhkFileHash $_).Hash }
    Invoke-Operation deploy $options
    if ([IO.File]::ReadAllText($role) -ne 'Remote') { throw '更新改变了角色' }
    Invoke-AhkValidation -Interpreter $exe -ScriptPath $entry
    foreach ($file in Get-AhkManagedFiles) {
        if ((Get-AhkFileHash (Join-Path $repo $file.Source)).Hash -ne (Get-AhkFileHash (Join-Path $runtime $file.Target)).Hash) {
            throw "部署文件不一致 $($file.Target)"
        }
    }
    $probe = Join-Path $runtime 'local-probe.ahk'
    [IO.File]::WriteAllText($probe, @'
#Requires AutoHotkey v2.0
#Include "%A_ScriptDir%\config.ahk"
if IsHostRole() || GetUiSettings()["EnableLockScreenDisplayOff"] || GetConfiguredPaths()["Everything"] != "C:\Tools\Custom Search.exe"
    ExitApp(9)
ExitApp(0)
'@)
    $result = Invoke-AhkProcess -Interpreter $exe -Arguments ('/ErrorStdOut=UTF-8 "' + $probe + '"')
    if ($result.ExitCode) { throw "本地配置错误 $($result.ErrorText)" }
    [IO.File]::WriteAllText($local, 'InvalidFunction(')
    Invoke-Operation deploy $options 1
    Copy-Item -LiteralPath (Join-Path $repo 'config\examples\local.example.ahk') -Destination $local -Force
    Invoke-Operation uninstall @()
    if (-not [IO.File]::Exists($entry)) { throw '预览改变了运行目录' }
    Invoke-Operation uninstall @('-Apply')
    if ([IO.File]::Exists($entry) -or [IO.File]::Exists((Join-Path $runtime 'bridge\AhkBridge.exe'))) { throw '卸载未完成' }
    $after = $preserved | ForEach-Object { (Get-AhkFileHash $_).Hash }
    if (Compare-Object $hashes $after) { throw '个人配置被改变' }
    Write-Host '通过：旧目录保护、安装、升级、个人配置、卸载预览与归档。'
} finally {
    $dir = Get-Item -LiteralPath $root -Force
    if ($dir.Parent.FullName -eq [IO.Path]::GetTempPath().TrimEnd('\') -and
        $dir.Name -match '^capsflow-install-[0-9a-f]{32}$' -and -not $dir.LinkType -and
        -not (Get-ChildItem -LiteralPath $root -Force -Recurse -Attributes ReparsePoint)) {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}
