<#
.SYNOPSIS
    AhkBridge 命令行配对与联调入口。
.DESCRIPTION
    HostInfo 复制操作电脑的连接信息，RemoteSetup 测试后保存远程电脑的配置，Test 检查监听可达性。
#>
[CmdletBinding()]
param(
    [ValidateSet('HostInfo', 'RemoteSetup', 'Test')]
    [string]$Mode = 'HostInfo',
    [string]$HostUrl = '',
    [string]$Token = '',
    [string]$DestinationDirectory = ''
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'validate.ps1')

if (-not $DestinationDirectory) { $DestinationDirectory = Get-AhkDefaultDestination }
$runtimeDir = [IO.Path]::GetFullPath($DestinationDirectory)
$ini = Join-Path $runtimeDir 'remote-bridge.ini'
$exe = Join-Path $runtimeDir 'bridge\AhkBridge.exe'
if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
    throw '运行目录没有 AhkBridge.exe，请先发布并部署新版。'
}

switch ($Mode) {
    'HostInfo' {
        & $exe pair-info --config $ini
    }
    'RemoteSetup' {
        if (-not $HostUrl -or -not $Token) { throw '请通过 -HostUrl 和 -Token 指定操作电脑的地址及密钥。' }
        $Token | & $exe pair --config $ini --target $HostUrl
    }
    'Test' {
        if ($HostUrl) { & $exe health --target $HostUrl }
        else { & $exe health --config $ini }
    }
}
exit $LASTEXITCODE
