[CmdletBinding()]
param(
    [string]$DestinationDirectory = '',
    [string]$AutoHotkeyPath = '',
    [ValidateSet('Host', 'Remote', '')][string]$Role = '',
    [switch]$DryRun,
    [switch]$SkipReload,
    [switch]$InstallInterpreter,
    [switch]$RequireBridge
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'validate.ps1') -AutoHotkeyPath $AutoHotkeyPath

function Read-AhkRuntimeLog {
    param([string]$Path)
    if (-not [IO.File]::Exists($Path)) { return '' }
    $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    $reader = New-Object IO.StreamReader($stream, [Text.Encoding]::UTF8)
    try { $reader.ReadToEnd() } finally { $reader.Dispose() }
}

function Start-AhkRuntime {
    param([string]$Interpreter, [string]$EntryPath, [string]$LogDirectory)
    $runtimeDir = Split-Path -Parent $EntryPath
    $runtimeSpec = Resolve-AhkRuntimeInterpreter -DestinationDirectory $runtimeDir -FallbackInterpreter $Interpreter
    if ($runtimeSpec.UseUiAccess) {
        $beforePids = @(Get-AhkScriptProcessIds -Interpreter $Interpreter -ScriptPath $EntryPath)
        Start-AhkViaDesktopShell -FilePath $runtimeSpec.Path -Arguments ('/restart "' + $EntryPath + '"') -WorkingDirectory $runtimeDir
        $watch = [Diagnostics.Stopwatch]::StartNew()
        $activePid = 0
        do {
            Start-Sleep -Milliseconds 250
            $instances = @(Get-AhkScriptProcessIds -Interpreter $Interpreter -ScriptPath $EntryPath)
            if ($instances.Count -eq 1 -and ($beforePids -notcontains $instances[0])) {
                $activePid = $instances[0]
                break
            }
        } while ($watch.ElapsedMilliseconds -lt 10000)
        if (-not $activePid) { throw 'UIAccess 重载未能在 10 秒内收敛到唯一新实例。' }
        Start-Sleep -Milliseconds 1200
        $instances = @(Get-AhkScriptProcessIds -Interpreter $Interpreter -ScriptPath $EntryPath)
        if ($instances.Count -ne 1 -or $instances[0] -ne $activePid) {
            throw 'UIAccess 脚本启动后状态不稳定。'
        }
        return $activePid
    }

    $stderrPath = Join-Path $LogDirectory ('runtime-' + [guid]::NewGuid().ToString('N') + '.stderr.txt')
    $stdoutPath = $stderrPath.Replace('.stderr.txt', '.stdout.txt')
    $newProcess = New-AhkDetachedProcess -Interpreter $Interpreter -EntryPath $EntryPath -StdoutPath $stdoutPath -StderrPath $stderrPath
    try {
        $watch = [Diagnostics.Stopwatch]::StartNew()
        $ready = $false
        do {
            Start-Sleep -Milliseconds 250
            $newProcess.Refresh()
            if ($newProcess.HasExited) { throw "新脚本启动后退出，退出码：$($newProcess.ExitCode)" }
            $instances = @(Get-AhkScriptProcessIds -Interpreter $Interpreter -ScriptPath $EntryPath)
            $ready = $instances.Count -eq 1 -and $instances[0] -eq $newProcess.Id
        } while (-not $ready -and $watch.ElapsedMilliseconds -lt 10000)
        if (-not $ready) { throw '重载未能在 10 秒内收敛到唯一目标实例。' }
        Start-Sleep -Milliseconds 1200
        $newProcess.Refresh()
        $errorText = (Read-AhkRuntimeLog -Path $stderrPath) + (Read-AhkRuntimeLog -Path $stdoutPath)
        $instances = @(Get-AhkScriptProcessIds -Interpreter $Interpreter -ScriptPath $EntryPath)
        if ($newProcess.HasExited -or $errorText -or $instances.Count -ne 1 -or $instances[0] -ne $newProcess.Id) {
            throw "脚本启动后状态不稳定或报告错误：$errorText"
        }
        return $newProcess.Id
    } catch {
        $newProcess.Refresh()
        if (-not $newProcess.HasExited) {
            # 只结束本次部署创建的实例，不按进程名关闭用户程序。
            Stop-Process -Id $newProcess.Id -ErrorAction Stop
            [void]$newProcess.WaitForExit(5000)
        }
        $startupError = $_.Exception.Message
        $startupLog = (Read-AhkRuntimeLog -Path $stderrPath) + (Read-AhkRuntimeLog -Path $stdoutPath)
        throw "$startupError $startupLog"
    } finally {
        $newProcess.Dispose()
    }
}

function Restore-AhkFiles {
    param([string]$Root, [string]$BackupDirectory, [object[]]$Records, [string[]]$AttemptedFiles)
    $restoreErrors = New-Object 'Collections.Generic.List[string]'
    foreach ($relativePath in @($AttemptedFiles | Select-Object -Unique)) {
        try {
            $record = @($Records | Where-Object { $_.RelativePath -eq $relativePath })[0]
            $target = Get-AhkContainedPath -Root $Root -RelativePath $relativePath
            Assert-AhkWritablePath -Root $Root -Path $target
            if ($record.Existed) {
                if ([IO.File]::Exists($target) -and (Get-AhkFileHash -LiteralPath $target).Hash -eq $record.Hash) {
                    continue
                }
                $saved = Get-AhkContainedPath -Root $BackupDirectory -RelativePath ('files\' + $relativePath)
                Copy-Item -LiteralPath $saved -Destination $target -Force
                if ((Get-AhkFileHash -LiteralPath $target).Hash -ne $record.Hash) {
                    throw "恢复后哈希不匹配：$relativePath"
                }
            } elseif ([IO.File]::Exists($target)) {
                Remove-Item -LiteralPath $target -Force
            }
        } catch {
            $restoreErrors.Add($_.Exception.Message)
        }
    }
    if ($restoreErrors.Count) { throw ('文件恢复未完成：' + ($restoreErrors -join '；')) }
}

function Get-AhkBridgePublishFiles {
    param([string]$PublishDirectory)
    if (-not [IO.Directory]::Exists($PublishDirectory)) { return @() }
    $managed = @(Get-AhkBridgeTargets)
    @(Get-ChildItem -LiteralPath $PublishDirectory -File | Where-Object { ('bridge\' + $_.Name) -in $managed } | ForEach-Object {
        [pscustomobject]@{
            SourceFullPath = $_.FullName
            SourceRelative = 'bridge\publish\' + $_.Name
            Target         = 'bridge\' + $_.Name
        }
    })
}

function Get-ExpectedAhkBridgeProductVersion {
    param([string]$ModuleRoot)
    $projectPath = Join-Path $ModuleRoot 'bridge\AhkBridge\AhkBridge.csproj'
    $project = [xml][IO.File]::ReadAllText($projectPath)
    $version = $project.Project.PropertyGroup.Version
    if (-not $version) { throw 'AhkBridge.csproj 未声明版本。' }

    $commit = & git -C $ModuleRoot rev-parse --verify HEAD 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $commit) { throw '无法读取当前检出的 Git 提交。' }
    "$version+$commit"
}

function Assert-AhkBridgePublishVersion {
    param([string]$Directory, [string]$ExpectedVersion)
    # Git 提交标识写入托管程序集。读取元数据即可校验，避免执行旧程序。
    $actual = [Diagnostics.FileVersionInfo]::GetVersionInfo((Join-Path $Directory 'AhkBridge.dll')).ProductVersion
    if ($actual -cne $ExpectedVersion) {
        throw "AhkBridge 发布产物的版本或 Git 提交不符。期望 $ExpectedVersion，实际 $actual。请先运行 npm run ahkbridge:publish。"
    }
}

function Write-AhkBridgeVersion {
    param([string]$Directory, [string]$Label)
    $exe = Join-Path $Directory 'AhkBridge.exe'
    if (-not [IO.File]::Exists($exe)) { return }

    # 用托管程序集的版本，避免启动旧进程或依赖目标机的 .NET 运行时。
    $dll = Join-Path $Directory 'AhkBridge.dll'
    $versionFile = if ([IO.File]::Exists($dll)) { $dll } else { $exe }
    $version = [Diagnostics.FileVersionInfo]::GetVersionInfo($versionFile).ProductVersion
    if (-not $version) { $version = '未知版本' }
    Write-Host ("${Label} AhkBridge {0}：{1}" -f $version, $exe)
}

function Stop-AhkBridgeProcesses {
    param([string]$BridgeExePath)
    $fullTarget = [IO.Path]::GetFullPath($BridgeExePath)
    foreach ($proc in @(Get-Process -Name 'AhkBridge' -ErrorAction SilentlyContinue)) {
        try {
            if ($proc.Path -and [IO.Path]::GetFullPath($proc.Path) -eq $fullTarget) {
                Stop-Process -Id $proc.Id -Force -ErrorAction Stop
                [void]$proc.WaitForExit(3000)
            }
        } catch {
            Write-Verbose "停止旧 AhkBridge 进程失败：$($_.Exception.Message)"
        }
    }
}

function Invoke-AhkDeployment {
    $moduleRoot = [IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot)).TrimEnd('\')
    Assert-AhkPackage -ModuleRoot $moduleRoot
    if (-not $DestinationDirectory) { $DestinationDirectory = Get-AhkDefaultDestination }
    $destination = [IO.Path]::GetFullPath($DestinationDirectory).TrimEnd('\')
    if ($destination -eq [IO.Path]::GetPathRoot($destination).TrimEnd('\')) { throw '部署目录不能是磁盘根目录。' }
    if ($destination -eq $moduleRoot -or $destination.StartsWith($moduleRoot + '\', [StringComparison]::OrdinalIgnoreCase) -or $moduleRoot.StartsWith($destination + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw '运行目录必须与仓库源码目录及其父子目录分离。'
    }
    if ([IO.File]::Exists($destination)) { throw '部署目标是文件，不是目录。' }
    if ([IO.Directory]::Exists($destination) -and (Get-ChildItem -LiteralPath $destination -File -Filter 'AutoHotkey_*.ahk')) { throw '检测到旧版运行目录，请改用独立新目录并按迁移指南操作。' }
    $interpreter = Resolve-AhkInterpreter -Path $AutoHotkeyPath -DestinationDirectory $destination
    $files = @(Get-AhkManagedFiles)
    $publishDirectory = Join-Path $moduleRoot 'bridge\publish'
    $bridgeFiles = @(Get-AhkBridgePublishFiles -PublishDirectory $publishDirectory)
    $bridgeExe = Get-AhkContainedPath -Root $destination -RelativePath 'bridge\AhkBridge.exe'
    if ($RequireBridge -or $bridgeFiles.Count -or [IO.File]::Exists($bridgeExe)) {
        foreach ($name in @('AhkBridge.exe', 'AhkBridge.dll', 'AhkBridge.runtimeconfig.json', 'AhkBridge.deps.json')) {
            if ($bridgeFiles.Target -notcontains "bridge\$name") {
                throw "AhkBridge 发布产物缺少 $name。请先运行 npm run ahkbridge:publish。"
            }
        }
        $expectedBridgeVersion = Get-ExpectedAhkBridgeProductVersion -ModuleRoot $moduleRoot
        Assert-AhkBridgePublishVersion -Directory $publishDirectory -ExpectedVersion $expectedBridgeVersion
    }
    if ($bridgeFiles.Count -eq 0) {
        Write-Warning '本次仅部署 AHK 脚本。需要桥接时请先运行 npm run ahkbridge:publish。'
    }
    $payload = @($files | ForEach-Object { [pscustomobject]@{ SourceFullPath = Join-Path $moduleRoot $_.Source; Target = $_.Target } }) + $bridgeFiles
    if ($InstallInterpreter) {
        $payload += [pscustomobject]@{ SourceFullPath = $interpreter; Target = 'AutoHotkey.exe' }
    }
    $managedTargets = @($payload.Target) + 'role.txt'
    foreach ($relativePath in $managedTargets) {
        $target = Get-AhkContainedPath -Root $destination -RelativePath $relativePath
        Assert-AhkWritablePath -Root $destination -Path $target
        if ([IO.Directory]::Exists($target)) { throw "受管文件位置已存在目录：$target" }
    }
    $rolePath = Get-AhkContainedPath -Root $destination -RelativePath 'role.txt'
    $currentRole = if ([IO.File]::Exists($rolePath)) { [IO.File]::ReadAllText($rolePath, [Text.Encoding]::UTF8).Trim() } else { '' }
    $resolvedRole = if ($Role) { $Role } elseif ($currentRole) { $currentRole } else {
        ([string](Get-AhkConfiguredSetting -Name 'CAPSFLOW_ROLE')).Trim()
    }
    if ($resolvedRole -notin @('', 'Host', 'Remote')) {
        throw '无法识别运行目录或 CAPSFLOW_ROLE 中的角色，请指定 -Role Host（操作电脑）或 -Role Remote（远程电脑）。'
    }
    $resolvedRole = if ($resolvedRole -ieq 'Remote') { 'Remote' } else { 'Host' }

    Invoke-AhkValidation -Interpreter $interpreter -ScriptPath (Join-Path $moduleRoot 'src\capsflow.ahk')
    if ($DryRun) {
        Write-Host "预览部署目标：$destination (角色: $resolvedRole)"
        foreach ($file in $files) { Write-Host ("  {0} -> {1}" -f $file.Source, $file.Target) }
        foreach ($file in $bridgeFiles) { Write-Host ("  {0} -> {1}" -f $file.SourceRelative, $file.Target) }
        if ($InstallInterpreter) { Write-Host "  $interpreter -> AutoHotkey.exe" }
        $previewSpec = Resolve-AhkRuntimeInterpreter -DestinationDirectory $destination -FallbackInterpreter $interpreter -Quiet
        if ($previewSpec.UseUiAccess) { Write-Host "  运行模式：UIAccess ($($previewSpec.Path))" }
        Write-AhkBridgeVersion -Directory $publishDirectory -Label '待部署'
        Write-Host 'DryRun 完成：目标目录未写入，运行实例未重载。'
        return
    }

    $stageDirectory = Join-Path $env:TEMP ('capsflow-ahk-stage-' + [guid]::NewGuid().ToString('N'))
    $backupDirectory = ''
    $records = New-Object 'Collections.Generic.List[object]'
    $attempted = New-Object 'Collections.Generic.List[string]'
    $createdDirectories = New-Object 'Collections.Generic.List[string]'
    $entryPath = Get-AhkContainedPath -Root $destination -RelativePath 'capsflow.ahk'
    $previousInstances = @()
    if (-not $SkipReload) { $previousInstances = @(Get-AhkScriptProcessIds -Interpreter $interpreter -ScriptPath $entryPath) }
    $originalInterpreter = $interpreter
    try {
        [void][IO.Directory]::CreateDirectory($stageDirectory)
        foreach ($file in $payload) {
            $staged = Get-AhkContainedPath -Root $stageDirectory -RelativePath $file.Target
            [void][IO.Directory]::CreateDirectory((Split-Path -Parent $staged))
            Copy-Item -LiteralPath $file.SourceFullPath -Destination $staged
        }
        if ($bridgeFiles.Count) {
            Assert-AhkBridgePublishVersion -Directory (Join-Path $stageDirectory 'bridge') -ExpectedVersion $expectedBridgeVersion
        }
        # 本地扩展不受部署管理，但必须与新版一起通过语法检查。
        $localExtension = Join-Path $destination 'local.ahk'
        if ([IO.File]::Exists($localExtension)) {
            Copy-Item -LiteralPath $localExtension -Destination (Join-Path $stageDirectory 'local.ahk')
        }
        Invoke-AhkValidation -Interpreter $interpreter -ScriptPath (Join-Path $stageDirectory 'capsflow.ahk')

        $backupRelative = 'Backup\capsflow\' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N')
        $backupDirectory = Get-AhkContainedPath -Root $destination -RelativePath $backupRelative
        Assert-AhkWritablePath -Root $destination -Path $backupDirectory
        [void][IO.Directory]::CreateDirectory($backupDirectory)
        foreach ($relativePath in $managedTargets) {
            $target = Get-AhkContainedPath -Root $destination -RelativePath $relativePath
            $exists = [IO.File]::Exists($target)
            $hash = ''
            if ($exists) {
                $saved = Get-AhkContainedPath -Root $backupDirectory -RelativePath ('files\' + $relativePath)
                [void][IO.Directory]::CreateDirectory((Split-Path -Parent $saved))
                Copy-Item -LiteralPath $target -Destination $saved
                $hash = (Get-AhkFileHash -LiteralPath $saved).Hash
                if ($hash -ne (Get-AhkFileHash -LiteralPath $target).Hash) { throw '备份期间目标文件发生变化。' }
            }
            $records.Add([pscustomobject]@{ RelativePath = $relativePath; Existed = $exists; Hash = $hash })
        }
        $manifest = [ordered]@{
            SourceDirectory = $moduleRoot
            DestinationDirectory = $destination
            Interpreter = $interpreter
            CreatedAt = [DateTimeOffset]::Now.ToString('o')
            Files = @($records.ToArray())
        }
        [IO.File]::WriteAllText((Join-Path $backupDirectory 'manifest.json'), ($manifest | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding($false)))

        $stoppedBridge = $false
        foreach ($file in $payload) {
            $target = Get-AhkContainedPath -Root $destination -RelativePath $file.Target
            Assert-AhkWritablePath -Root $destination -Path $target
            $staged = Get-AhkContainedPath -Root $stageDirectory -RelativePath $file.Target
            $stagedHash = (Get-AhkFileHash -LiteralPath $staged).Hash
            # 常驻脚本可能仍占用音频等资源；相同内容无须再次覆盖。
            if ([IO.File]::Exists($target) -and (Get-AhkFileHash -LiteralPath $target).Hash -eq $stagedHash) {
                Write-Verbose "内容未变化，保留：$($file.Target)"
                continue
            }
            if (-not $stoppedBridge -and $file.Target.StartsWith('bridge\')) {
                Stop-AhkBridgeProcesses -BridgeExePath $bridgeExe
                $stoppedBridge = $true
            }
            $parent = Split-Path -Parent $target
            if (-not [IO.Directory]::Exists($parent)) {
                $createdDirectories.Add($parent)
                [void][IO.Directory]::CreateDirectory($parent)
            }
            $attempted.Add($file.Target)
            Copy-Item -LiteralPath $staged -Destination $target -Force
            if ($stagedHash -ne (Get-AhkFileHash -LiteralPath $target).Hash) {
                throw "部署后哈希不匹配：$($file.Target)"
            }
        }
        if ($currentRole -cne $resolvedRole) {
            Assert-AhkWritablePath -Root $destination -Path $rolePath
            $attempted.Add('role.txt')
            [IO.File]::WriteAllText($rolePath, $resolvedRole, (New-Object Text.UTF8Encoding($false)))
        }

        if ($InstallInterpreter) { $interpreter = Join-Path $destination 'AutoHotkey.exe' }
        if (-not $SkipReload) {
            $runtimeProcessId = Start-AhkRuntime -Interpreter $interpreter -EntryPath $entryPath -LogDirectory $backupDirectory
            Write-Host "已重载唯一运行实例，PID=$runtimeProcessId (角色: $resolvedRole)"
        }
        Write-Host "部署成功：$entryPath (角色: $resolvedRole)"
        $bridgeLabel = if ($bridgeFiles.Count -gt 0) { '已部署' } else { '保留现有' }
        Write-AhkBridgeVersion -Directory (Join-Path $destination 'bridge') -Label $bridgeLabel
        Write-Host "本轮备份：$backupDirectory"
    } catch {
        $deploymentError = $_.Exception.Message
        $recoveryError = ''
        try {
            if ($attempted.Count) {
                Restore-AhkFiles -Root $destination -BackupDirectory $backupDirectory -Records $records.ToArray() -AttemptedFiles $attempted.ToArray()
            }
            foreach ($directory in @($createdDirectories.ToArray() | Sort-Object Length -Descending)) {
                $checkedDirectory = [IO.Path]::GetFullPath($directory)
                if (-not $checkedDirectory.StartsWith($destination + '\', [StringComparison]::OrdinalIgnoreCase)) { throw '清理路径超出运行目录。' }
                if ([IO.Directory]::Exists($checkedDirectory) -and @(Get-ChildItem -LiteralPath $checkedDirectory -Force).Count -eq 0) {
                    Remove-Item -LiteralPath $checkedDirectory -Force
                }
            }
            if (-not $SkipReload -and $previousInstances.Count -and [IO.File]::Exists($entryPath)) {
                $remaining = @(Get-AhkScriptProcessIds -Interpreter $originalInterpreter -ScriptPath $entryPath)
                if (-not $remaining.Count) {
                    [void](Start-AhkRuntime -Interpreter $originalInterpreter -EntryPath $entryPath -LogDirectory $backupDirectory)
                }
            }
        } catch {
            $recoveryError = $_.Exception.Message
        }
        if ($recoveryError) { throw "部署失败：$deploymentError`n回退未完成：$recoveryError`n备份：$backupDirectory" }
        throw "部署失败，已恢复本次尝试修改的受管文件：$deploymentError`n备份：$backupDirectory"
    } finally {
        # 只递归删除本次创建的、已验证绝对路径的临时暂存目录。
        $tempRoot = [IO.Path]::GetFullPath($env:TEMP).TrimEnd('\')
        $checkedStage = [IO.Path]::GetFullPath($stageDirectory)
        if ($checkedStage.StartsWith($tempRoot + '\capsflow-ahk-stage-', [StringComparison]::OrdinalIgnoreCase) -and [IO.Directory]::Exists($checkedStage)) {
            try { Remove-Item -LiteralPath $checkedStage -Recurse -Force } catch { Write-Warning "暂存目录保留：$checkedStage" }
        }
    }
}

try {
    Invoke-AhkDeployment
    exit 0
} catch {
    Write-Error $_ -ErrorAction Continue
    exit 1
}
