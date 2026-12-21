<#
.SYNOPSIS
    CapsFlow UIAccess 模式管理脚本（跨管理员窗口热键支持，免以管理员身份运行 AHK）
.DESCRIPTION
    管理受信任系统目录下的已签名 AutoHotkey_UIA.exe、本机根证书公钥、运行目录 local.ini 开关及开机自启联动。
    默认部署保持纯用户目录免提权模式；仅在显式启用 UIAccess 时需要一次管理员 PowerShell 执行 Enable。
    私钥在完成本地签名后立即销毁（-DeleteKey），不在系统中留存任何可用于再次签名的私钥。
.PARAMETER Action
    Status (默认，无需管理员)、Enable (需管理员 PowerShell)、Disable (清理系统组件时需管理员 PowerShell)
#>
[CmdletBinding()]
param(
    [ValidateSet('Status', 'Enable', 'Disable')]
    [string]$Action = 'Status',
    [string]$DestinationDirectory = '',
    [string]$AutoHotkeyPath = '',
    [string]$UiaInterpreterPath = '',
    [switch]$SkipReload
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object Text.UTF8Encoding($false)

. (Join-Path $PSScriptRoot 'validate.ps1') -AutoHotkeyPath $AutoHotkeyPath

$script:UiaCertSubject = 'CN=CapsFlow UIAccess'
$script:UiaCertFriendlyName = 'CapsFlow UIAccess Local Signing'

function Test-AhkCurrentAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-AhkTrustedUiaLocation {
    param([Parameter(Mandatory = $true)][string]$Path)
    $full = [IO.Path]::GetFullPath($Path)
    $roots = New-Object 'Collections.Generic.List[string]'
    foreach ($candidate in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, (Join-Path $env:SystemRoot 'System32'))) {
        if (-not [string]::IsNullOrWhiteSpace($candidate)) {
            $roots.Add([IO.Path]::GetFullPath($candidate).TrimEnd('\') + '\')
        }
    }
    foreach ($prefix in $roots) {
        if ($full.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }
    return $false
}

# Enable 会覆盖、Disable 会删除该路径，管理员误传 -UiaInterpreterPath 时不得波及其他程序。
function Assert-AhkUiaTargetPath {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-AhkTrustedUiaLocation -Path $Path)) {
        throw "Windows 安全策略要求 UIAccess 解释器必须位于受保护系统目录（如 $env:ProgramFiles\CapsFlow\AutoHotkey_UIA.exe），当前路径无效：$Path"
    }
    if ((Split-Path -Leaf $Path) -ine 'AutoHotkey_UIA.exe') {
        throw "UIAccess 解释器文件名必须为 AutoHotkey_UIA.exe，避免误覆盖或误删其他程序：$Path"
    }
}

function Get-AhkUiaRootCertificates {
    $store = New-Object System.Security.Cryptography.X509Certificates.X509Store('Root', 'LocalMachine')
    $store.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadOnly)
    try {
        @($store.Certificates | Where-Object { $_.Subject -eq $script:UiaCertSubject })
    } finally {
        $store.Close()
    }
}

function Update-AhkStartupShortcutInterpreter {
    param([string]$TargetDirectory, [string]$InterpreterPath)
    $startupDir = [Environment]::GetFolderPath([Environment+SpecialFolder]::Startup)
    if ([string]::IsNullOrWhiteSpace($startupDir)) { return $false }
    $shortcutPath = Join-Path $startupDir 'CapsFlow.lnk'
    if (-not [IO.File]::Exists($shortcutPath)) { return $false }

    $wscript = New-Object -ComObject WScript.Shell
    try {
        $shortcut = $wscript.CreateShortcut($shortcutPath)
        if ($shortcut.WorkingDirectory -ieq $TargetDirectory -and $shortcut.Arguments -ieq '"capsflow.ahk"') {
            $shortcut.TargetPath = $InterpreterPath
            $iconPath = Join-Path $TargetDirectory 'assets\capsflow-ahk.ico'
            if ([IO.File]::Exists($iconPath)) {
                $shortcut.IconLocation = "$iconPath,0"
            }
            $shortcut.Save()
            return $true
        }
    } finally {
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($wscript)
    }
    return $false
}

function Format-AhkElevatedCommandHint {
    param([string]$TargetAction)
    $scriptFull = [IO.Path]::GetFullPath($PSCommandPath)
    $parts = New-Object 'Collections.Generic.List[string]'
    $parts.Add("powershell -NoProfile -ExecutionPolicy Bypass -File `"$scriptFull`" -Action $TargetAction")
    if ($DestinationDirectory) { $parts.Add("-DestinationDirectory `"$([IO.Path]::GetFullPath($DestinationDirectory))`"") }
    if ($AutoHotkeyPath) { $parts.Add("-AutoHotkeyPath `"$([IO.Path]::GetFullPath($AutoHotkeyPath))`"") }
    if ($UiaInterpreterPath) { $parts.Add("-UiaInterpreterPath `"$([IO.Path]::GetFullPath($UiaInterpreterPath))`"") }
    if ($SkipReload) { $parts.Add('-SkipReload') }
    ($parts -join ' ')
}

try {
    $targetDir = if ($DestinationDirectory) {
        [IO.Path]::GetFullPath($DestinationDirectory).TrimEnd('\')
    } else {
        (Get-AhkDefaultDestination).TrimEnd('\')
    }
    $uiaPath = if ($UiaInterpreterPath) {
        [IO.Path]::GetFullPath($UiaInterpreterPath)
    } else {
        [IO.Path]::GetFullPath((Get-AhkDefaultUiaPath))
    }
    $entryScript = Join-Path $targetDir 'capsflow.ahk'
    $localIniPath = Join-Path $targetDir 'local.ini'
    $normalInterpreter = Resolve-AhkInterpreter -Path $AutoHotkeyPath -DestinationDirectory $targetDir

    switch ($Action) {
        'Status' {
            $requested = Test-AhkUiAccessRequested -DestinationDirectory $targetDir
            $binary = Test-AhkUiaBinaryReady -UiaPath $uiaPath
            $certs = @(Get-AhkUiaRootCertificates)
            $runningPids = if ([IO.File]::Exists($entryScript)) {
                @(Get-AhkScriptProcessIds -Interpreter $normalInterpreter -ScriptPath $entryScript)
            } else {
                @()
            }
            $runningUiAccess = $false
            $runningElevated = $false
            foreach ($procId in $runningPids) {
                $tok = Get-AhkProcessTokenState -ProcessId $procId
                if ($tok.IsUiAccess) { $runningUiAccess = $true }
                if ($tok.IsElevated) { $runningElevated = $true }
            }

            Write-Host '=====================================================' -ForegroundColor Cyan
            Write-Host '  CapsFlow UIAccess 状态诊断' -ForegroundColor Cyan
            Write-Host '=====================================================' -ForegroundColor Cyan
            Write-Host "运行目录:         $targetDir"
            Write-Host "基础解释器:       $normalInterpreter"
            Write-Host "UIAccess 解释器:  $uiaPath"
            Write-Host ("local.ini 开关:   {0}" -f ($(if ($requested) { '已开启 (EnableUIAccess=1)' } else { '未开启 (默认普通模式)' })))
            Write-Host ("受信任签名二进制: {0}" -f ($(if ($binary.Ready) { "就绪 (v$($binary.FileVersion), 签名 Valid)" } else { "未就绪 ($($binary.Reason))" })))
            Write-Host ("本机根证书公钥:   {0}" -f ($(if ($certs.Count -gt 0) { "已安装 ($($certs.Count) 项)" } else { '未安装' })))
            if ($runningPids.Count -gt 0) {
                $modeLabel = if ($runningElevated) { '管理员高完整性 (注意：会影响子应用拖拽)' } elseif ($runningUiAccess) { 'UIAccess 模式 (跨提权窗口生效，子应用保持普通权限)' } else { '普通用户模式' }
                Write-Host ("当前运行实例:     PID {0} · {1}" -f ($runningPids -join ', '), $modeLabel) -ForegroundColor Green
            } else {
                Write-Host '当前运行实例:     未运行' -ForegroundColor DarkGray
            }
            Write-Host '=====================================================' -ForegroundColor Cyan

            return [pscustomobject]@{
                Requested         = $requested
                BinaryReady       = $binary.Ready
                BinaryPath        = $uiaPath
                BinaryReason      = $binary.Reason
                CertificateCount  = $certs.Count
                RunningPids       = $runningPids
                RunningUiAccess   = $runningUiAccess
                RunningElevated   = $runningElevated
            }
        }

        'Enable' {
            Assert-AhkUiaTargetPath -Path $uiaPath
            if (-not (Test-AhkCurrentAdministrator)) {
                $cmdHint = Format-AhkElevatedCommandHint -TargetAction 'Enable'
                throw "启用 UIAccess 需要写入受保护系统目录并注册本机根证书公钥。请在【管理员 PowerShell】中执行：`n  $cmdHint"
            }

            $moduleRoot = Split-Path -Parent $PSScriptRoot
            $scriptToValidate = if ([IO.File]::Exists($entryScript)) { $entryScript } else { Join-Path $moduleRoot 'src\capsflow.ahk' }
            Invoke-AhkValidation -Interpreter $normalInterpreter -ScriptPath $scriptToValidate

            $tempBuildDir = Join-Path $env:TEMP ('capsflow-uia-build-' + [guid]::NewGuid().ToString('N'))
            $stagedExe = Join-Path $tempBuildDir 'AutoHotkey_UIA.exe'
            $cerFile = Join-Path $tempBuildDir 'capsflow-uiaccess.cer'
            $ephemeralCert = $null
            try {
                [void][IO.Directory]::CreateDirectory($tempBuildDir)
                Copy-Item -LiteralPath $normalInterpreter -Destination $stagedExe -Force
                Initialize-AhkNativeHelpers
                Initialize-AhkSecurityModules
                [CapsFlow.AhkPeManifestHelper]::EnableUiAccessManifest($stagedExe)

                # 生成不可导出的一次性代码签名证书；仅将公钥写入 LocalMachine\Root，签名完成后立即销毁私钥。
                $ephemeralCert = New-SelfSignedCertificate `
                    -Subject $script:UiaCertSubject `
                    -FriendlyName $script:UiaCertFriendlyName `
                    -Type CodeSigningCert `
                    -KeyAlgorithm RSA `
                    -KeyLength 2048 `
                    -HashAlgorithm SHA256 `
                    -KeyExportPolicy NonExportable `
                    -CertStoreLocation 'Cert:\CurrentUser\My' `
                    -NotAfter (Get-Date).AddYears(10)

                $publicBytes = $ephemeralCert.Export([Security.Cryptography.X509Certificates.X509ContentType]::Cert)
                [IO.File]::WriteAllBytes($cerFile, $publicBytes)
                $publicCert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($cerFile)

                $rootStore = New-Object System.Security.Cryptography.X509Certificates.X509Store('Root', 'LocalMachine')
                $rootStore.Open([Security.Cryptography.X509Certificates.OpenFlags]::ReadWrite)
                try {
                    foreach ($old in @($rootStore.Certificates | Where-Object { $_.Subject -eq $script:UiaCertSubject })) {
                        $rootStore.Remove($old)
                    }
                    $rootStore.Add($publicCert)
                } finally {
                    $rootStore.Close()
                }

                $sigResult = Set-AuthenticodeSignature -LiteralPath $stagedExe -Certificate $ephemeralCert -HashAlgorithm SHA256
                if ($sigResult.Status -ne [Management.Automation.SignatureStatus]::Valid) {
                    throw "AutoHotkey_UIA.exe 数字签名校验未通过：$($sigResult.Status) ($($sigResult.StatusMessage))"
                }
            } finally {
                if ($null -ne $ephemeralCert) {
                    $certItemPath = Join-Path 'Cert:\CurrentUser\My' $ephemeralCert.Thumbprint
                    if (Test-Path -LiteralPath $certItemPath) {
                        Remove-Item -LiteralPath $certItemPath -DeleteKey -Force -ErrorAction SilentlyContinue
                    }
                }
            }

            try {
                $stagedCheck = Test-AhkUiaBinaryReady -UiaPath $stagedExe
                if (-not $stagedCheck.Ready) {
                    throw "暂存的 UIAccess 解释器自检失败：$($stagedCheck.Reason)"
                }

                $existingPids = if ([IO.File]::Exists($entryScript)) {
                    @(Get-AhkScriptProcessIds -Interpreter $normalInterpreter -ScriptPath $entryScript)
                } else {
                    @()
                }
                foreach ($procId in $existingPids) {
                    Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue
                }
                if ($existingPids.Count -gt 0) { Start-Sleep -Milliseconds 300 }

                $uiaDir = Split-Path -Parent $uiaPath
                if (-not [IO.Directory]::Exists($uiaDir)) {
                    [void][IO.Directory]::CreateDirectory($uiaDir)
                }
                Copy-Item -LiteralPath $stagedExe -Destination $uiaPath -Force

                $finalCheck = Test-AhkUiaBinaryReady -UiaPath $uiaPath
                if (-not $finalCheck.Ready) {
                    throw "目标位置的 UIAccess 解释器校验失败：$($finalCheck.Reason)"
                }

                if ([IO.Directory]::Exists($targetDir)) {
                    Assert-AhkWritablePath -Root $targetDir -Path $localIniPath
                }
                Set-AhkLocalIniValue -IniPath $localIniPath -Section 'UI' -Key 'EnableUIAccess' -Value '1'
                $updatedShortcut = Update-AhkStartupShortcutInterpreter -TargetDirectory $targetDir -InterpreterPath $uiaPath

                Write-Host "已生成并签名 UIAccess 解释器（一次性签名私钥已销毁）：$uiaPath" -ForegroundColor Green
                Write-Host "已更新运行配置：$localIniPath (EnableUIAccess=1)" -ForegroundColor Green
                if ($updatedShortcut) {
                    Write-Host '已同步更新开机自启动快捷方式 CapsFlow.lnk 指向 UIAccess 解释器。' -ForegroundColor Green
                }

                if (-not $SkipReload -and [IO.File]::Exists($entryScript)) {
                    Start-AhkViaDesktopShell -FilePath $uiaPath -Arguments ('/restart "' + $entryScript + '"') -WorkingDirectory $targetDir
                    $watch = [Diagnostics.Stopwatch]::StartNew()
                    $activePid = 0
                    do {
                        Start-Sleep -Milliseconds 250
                        $pids = @(Get-AhkScriptProcessIds -Interpreter $normalInterpreter -ScriptPath $entryScript)
                        if ($pids.Count -eq 1) { $activePid = $pids[0]; break }
                    } while ($watch.ElapsedMilliseconds -lt 10000)

                    if (-not $activePid) {
                        throw 'UIAccess 实例未能在 10 秒内完成启动，请确认当前桌面 explorer.exe 正在运行。'
                    }
                    $tok = Get-AhkProcessTokenState -ProcessId $activePid
                    if (-not $tok.IsUiAccess) {
                        throw "实例已启动 (PID=$activePid)，但未获得 TokenUIAccess=1。请确认系统组策略未禁用 UIAccess，且通过标准桌面会话运行。"
                    }
                    Write-Host "已通过桌面外壳拉起 UIAccess 常驻实例：PID=$activePid (TokenUIAccess=1, IsElevated=$($tok.IsElevated))" -ForegroundColor Green
                }
            } finally {
                if ([IO.Directory]::Exists($tempBuildDir)) {
                    Remove-Item -LiteralPath $tempBuildDir -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
            exit 0
        }

        'Disable' {
            $certs = @(Get-AhkUiaRootCertificates)
            $runningPids = if ([IO.File]::Exists($entryScript)) {
                @(Get-AhkScriptProcessIds -Interpreter $normalInterpreter -ScriptPath $entryScript)
            } else {
                @()
            }
            $hasRunningUia = $false
            foreach ($procId in $runningPids) {
                if ((Get-AhkProcessTokenState -ProcessId $procId).IsUiAccess) { $hasRunningUia = $true }
            }
            $needsAdmin = [IO.File]::Exists($uiaPath) -or ($certs.Count -gt 0) -or $hasRunningUia
            if ($needsAdmin -and -not (Test-AhkCurrentAdministrator)) {
                $cmdHint = Format-AhkElevatedCommandHint -TargetAction 'Disable'
                throw "禁用并清理系统级 UIAccess 组件（移除受保护目录文件、停止 UIAccess 进程及清理根证书）需要管理员权限。请在【管理员 PowerShell】中执行：`n  $cmdHint"
            }

            # 任何改动之前先确认待删文件确为本脚本生成的 UIAccess 解释器，避免半途失败留下不一致状态。
            if ([IO.File]::Exists($uiaPath)) {
                Assert-AhkUiaTargetPath -Path $uiaPath
                if (-not (Get-AhkEmbeddedManifestInfo -LiteralPath $uiaPath).HasUiAccess) {
                    throw "拒绝删除：目标文件的清单未启用 uiAccess，不是本脚本生成的解释器，请人工核对：$uiaPath"
                }
            }

            foreach ($procId in $runningPids) {
                Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue
            }
            if ($runningPids.Count -gt 0) { Start-Sleep -Milliseconds 300 }

            if ([IO.File]::Exists($localIniPath)) {
                Assert-AhkWritablePath -Root $targetDir -Path $localIniPath
                Set-AhkLocalIniValue -IniPath $localIniPath -Section 'UI' -Key 'EnableUIAccess' -Value '0'
                Write-Host "已关闭运行目录 UIAccess 开关：$localIniPath (EnableUIAccess=0)" -ForegroundColor Green
            }

            $localAhk = Join-Path $targetDir 'AutoHotkey.exe'
            $restoreExe = if ([IO.File]::Exists($localAhk)) { $localAhk } else { $normalInterpreter }
            if (Update-AhkStartupShortcutInterpreter -TargetDirectory $targetDir -InterpreterPath $restoreExe) {
                Write-Host "已恢复开机自启动快捷方式 CapsFlow.lnk 指向普通解释器：$restoreExe" -ForegroundColor Green
            }

            if ([IO.File]::Exists($uiaPath)) {
                Remove-Item -LiteralPath $uiaPath -Force
                Write-Host "已移除 UIAccess 解释器：$uiaPath" -ForegroundColor Green
                $uiaDir = Split-Path -Parent $uiaPath
                $defaultCapsFlowDir = Join-Path $env:ProgramFiles 'CapsFlow'
                if ($uiaDir -ieq $defaultCapsFlowDir -and [IO.Directory]::Exists($uiaDir) -and
                    @(Get-ChildItem -LiteralPath $uiaDir -Force).Count -eq 0) {
                    Remove-Item -LiteralPath $uiaDir -Force
                }
            }

            if ($certs.Count -gt 0) {
                $rootStore = New-Object System.Security.Cryptography.X509Certificates.X509Store('Root', 'LocalMachine')
                $rootStore.Open([Security.Cryptography.X509Certificates.OpenFlags]::ReadWrite)
                try {
                    foreach ($old in @($rootStore.Certificates | Where-Object { $_.Subject -eq $script:UiaCertSubject })) {
                        $rootStore.Remove($old)
                    }
                } finally {
                    $rootStore.Close()
                }
                Write-Host "已清理本机根证书公钥 ($($script:UiaCertSubject))。" -ForegroundColor Green
            }

            if (-not $SkipReload -and $runningPids.Count -gt 0 -and [IO.File]::Exists($entryScript)) {
                Start-AhkViaDesktopShell -FilePath $restoreExe -Arguments ('"' + $entryScript + '"') -WorkingDirectory $targetDir
                Start-Sleep -Milliseconds 800
                $newPids = @(Get-AhkScriptProcessIds -Interpreter $normalInterpreter -ScriptPath $entryScript)
                if ($newPids.Count -gt 0) {
                    Write-Host ("已恢复启动普通模式常驻实例 (PID: {0})。" -f ($newPids -join ', ')) -ForegroundColor Green
                }
            }
            exit 0
        }
    }
} catch {
    Write-Error $_ -ErrorAction Continue
    exit 1
}
