[CmdletBinding()]
param(
    [string]$DestinationDirectory = '',
    [string]$AutoHotkeyPath = '',
    [ValidateSet('Host', 'Remote', '')][string]$Role = '',
    [switch]$AllowRoleChange,
    [switch]$SkipReload,
    [switch]$NoDesktopShortcut
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'validate.ps1') -AutoHotkeyPath $AutoHotkeyPath

try {
    $moduleRoot = Split-Path -Parent $PSScriptRoot
    $repoRoot = $moduleRoot
    if (-not $DestinationDirectory) { $DestinationDirectory = Get-AhkDefaultDestination }
    $runtime = [IO.Path]::GetFullPath($DestinationDirectory)
    $localInterpreter = Join-Path $runtime 'AutoHotkey.exe'
    $hasInterpreter = [IO.File]::Exists($localInterpreter)
    $interpreter = if ($hasInterpreter) {
        Resolve-AhkInterpreter -Path $localInterpreter
    } else {
        Resolve-AhkInterpreter -Path $AutoHotkeyPath -DestinationDirectory $runtime
    }
    $roleFile = Join-Path $runtime 'role.txt'
    if ([IO.File]::Exists($roleFile)) {
        $existingRole = [IO.File]::ReadAllText($roleFile).Trim()
        if ($existingRole -in @('Host', 'Remote')) {
            if ($Role -and $Role -ine $existingRole -and -not $AllowRoleChange) {
                throw "运行目录已设为 $existingRole。更新时可省略 -Role。需要切换角色时请明确指定 -Role 并传入 -AllowRoleChange。"
            }
            if (-not $Role) { $Role = $existingRole }
        } elseif (-not $Role) {
            throw '运行目录的角色需要更新，请指定 -Role Host（操作电脑）或 -Role Remote（远程电脑）。'
        }
    } elseif (-not $Role) {
        throw '首次安装请指定 -Role Host（操作电脑）或 -Role Remote（远程电脑）。'
    }

    $exe = Join-Path $runtime 'bridge\AhkBridge.exe'
    $ini = Join-Path $runtime 'remote-bridge.ini'
    if (-not $NoDesktopShortcut) {
        $desktop = [Environment]::GetFolderPath('DesktopDirectory')
        if (-not $desktop -or -not [IO.Directory]::Exists($desktop)) { throw '未找到当前用户的桌面目录。' }
        $link = Join-Path $desktop 'CapsFlow 控制面板.lnk'
        $shell = New-Object -ComObject WScript.Shell
        $shortcut = $shell.CreateShortcut($link)
        if ((Test-Path -LiteralPath $link) -and $shortcut.TargetPath -ine $exe) {
            throw "桌面已有指向其他安装的同名快捷方式：$link。可保留它并传入 -NoDesktopShortcut。"
        }
    }

    $project = Join-Path $moduleRoot 'bridge\AhkBridge\AhkBridge.csproj'
    $publish = Join-Path $moduleRoot 'bridge\publish'
    & dotnet publish $project -c Release -o $publish
    if ($LASTEXITCODE) { throw "AhkBridge 发布失败，退出码 $LASTEXITCODE。" }

    $deploy = Join-Path $PSScriptRoot 'deploy.ps1'
    $deployArgs = @('-DestinationDirectory', $runtime, '-AutoHotkeyPath', $interpreter, '-Role', $Role, '-RequireBridge')
    if (-not $hasInterpreter) { $deployArgs += '-InstallInterpreter' }
    if ($SkipReload) { $deployArgs += '-SkipReload' }
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $deploy @deployArgs
    if ($LASTEXITCODE) { throw "部署失败，退出码 $LASTEXITCODE。" }

    & $exe --version
    if ($LASTEXITCODE) { throw "已复制文件，但无法读取已安装的版本：$exe" }
    # 记录仓库位置，让托盘、AHK 菜单等没有 --repo 的入口打开面板时也能定位仓库。
    # 非受管文件：卸载不会移动它，下次安装时刷新。
    [IO.File]::WriteAllText((Join-Path $runtime 'repo-root.txt'), $repoRoot, (New-Object Text.UTF8Encoding($false)))
    if (-not $NoDesktopShortcut) {
        $shortcut.TargetPath = $exe
        $shortcut.Arguments = 'ui --config "' + $ini + '" --repo "' + $repoRoot + '" --start-ahk'
        $shortcut.WorkingDirectory = $repoRoot
        $shortcut.IconLocation = "$exe,0"
        $shortcut.Description = '打开已安装的 AhkBridge 面板，并按需启动本机 AutoHotkey'
        $shortcut.Save()
        Write-Host "桌面快捷方式：$link"
    }
    exit 0
} catch {
    Write-Error $_ -ErrorAction Continue
    exit 1
}
