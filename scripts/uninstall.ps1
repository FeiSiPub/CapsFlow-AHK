[CmdletBinding()]
param([string]$DestinationDirectory = '', [switch]$Apply)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'validate.ps1')
if (-not $DestinationDirectory) { $DestinationDirectory = Get-AhkDefaultDestination }
$root = [IO.Path]::GetFullPath($DestinationDirectory).TrimEnd('\')
if ($root -eq [IO.Path]::GetPathRoot($root + '\').TrimEnd('\')) { throw '拒绝磁盘根目录。' }
$entry = Get-AhkContainedPath $root 'capsflow.ahk'
Assert-AhkWritablePath $root $entry
if (-not [IO.File]::Exists($entry) -or -not [IO.File]::Exists((Join-Path $root 'role.txt')) -or
    -not [IO.Directory]::Exists((Join-Path $root 'Backup\capsflow'))) { throw '无法识别 CapsFlow 运行目录。' }

# 只移走受管文件。用户解释器、配置、角色和备份均保留。
$archive = Join-Path $root ('Backup\uninstall-' + [guid]::NewGuid().ToString('N'))
Assert-AhkWritablePath $root $archive
$items = [ordered]@{}
foreach ($name in (@((Get-AhkManagedFiles).Target) + @(Get-AhkBridgeTargets))) {
    $file = Get-AhkContainedPath $root $name
    Assert-AhkWritablePath $root $file
    if ([IO.File]::Exists($file)) { $items[$file] = $name }
}
$bridge = Join-Path $root 'bridge\AhkBridge.exe'
$ahk = Join-Path $root 'AutoHotkey.exe'
$uia = Get-AhkDefaultUiaPath
foreach ($spec in @(
    @{ Folder = 'Startup'; Name = 'CapsFlow.lnk'; AllowedExes = @($ahk, $uia); IsBridge = $false }
    @{ Folder = 'DesktopDirectory'; Name = 'CapsFlow 控制面板.lnk'; AllowedExes = @($bridge); IsBridge = $true }
)) {
    $folder = [Environment]::GetFolderPath($spec.Folder)
    if (-not $folder) { continue }
    $file = Join-Path $folder $spec.Name
    if (-not [IO.File]::Exists($file)) { continue }
    $link = (New-Object -ComObject WScript.Shell).CreateShortcut($file)
    if (($spec.AllowedExes -icontains $link.TargetPath) -and ($spec.IsBridge -or
        ($link.WorkingDirectory -ieq $root -and $link.Arguments -eq '"capsflow.ahk"'))) {
        $items[$file] = $spec.Name
    }
}
$items.Keys | ForEach-Object { Write-Host "准备归档 $_" }
if (-not $Apply) { Write-Host '仅预览。关闭本安装的脚本与面板后，加 -Apply 执行。'; return }
$scriptRunning = if ([IO.File]::Exists($ahk)) {
    @(Get-AhkScriptProcessIds -Interpreter $ahk -ScriptPath $entry).Count -gt 0
} else {
    $false
}
if ($scriptRunning -or (Get-Process -Name AhkBridge,AutoHotkey,AutoHotkey_UIA -ErrorAction SilentlyContinue | Where-Object { $_.Path -in @($bridge,$ahk) })) {
    throw '请先关闭本安装的脚本和面板。'
}
$moved = [Collections.Generic.Stack[string]]::new()
try {
    foreach ($file in $items.Keys) {
        $target = Get-AhkContainedPath $archive $items[$file]
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $target))
        Move-Item -LiteralPath $file -Destination $target
        $moved.Push($file)
    }
} catch {
    while ($moved.Count) {
        $file = $moved.Pop()
        Move-Item -LiteralPath (Join-Path $archive $items[$file]) -Destination $file
    }
    throw
}
Write-Host "卸载完成，受管文件归档至 $archive。保留个人设置、角色、解释器及备份。"
if ([IO.File]::Exists($uia)) {
    Write-Host "提示：检测到系统级 UIAccess 解释器仍存在 ($uia)，如需一并清理可在管理员 PowerShell 运行 scripts\manage-uiaccess.ps1 -Action Disable。"
}
