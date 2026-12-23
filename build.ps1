# 编译 32 位 ARM (armeabi-v7a) Release APK
# 用法：
#   .\build.ps1
#   .\build.ps1 -Clean

[CmdletBinding()]
param(
    [switch]$Clean
)

$ErrorActionPreference = 'Stop'
$ProjectRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $ProjectRoot

$FlutterSdk = 'D:\app\flutter_windows_3.47.5-stable\flutter'
$AndroidSdk = 'C:\Users\opsad\AppData\Local\Android\Sdk'
$ApkPath = Join-Path $ProjectRoot 'build\app\outputs\flutter-apk\app-armeabi-v7a-release.apk'

function Resolve-Flutter {
    $cmd = Get-Command flutter -ErrorAction SilentlyContinue
    if ($cmd) {
        return $cmd.Source
    }

    $fallback = Join-Path $FlutterSdk 'bin\flutter.bat'
    if (Test-Path $fallback) {
        $env:PATH = "$(Join-Path $FlutterSdk 'bin');$env:PATH"
        return $fallback
    }

    throw "找不到 flutter。请确认已安装 Flutter，或把 $FlutterSdk\bin 加入 PATH。"
}

function Assert-ArmeabiV7aApk {
    param([string]$Path)

    if (-not (Test-Path $Path)) {
        throw "未找到 32 位 APK：$Path"
    }

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::OpenRead($Path)
    try {
        $libs = @(
            $zip.Entries |
                Where-Object { $_.FullName -like 'lib/*' } |
                ForEach-Object { $_.FullName }
        )
    }
    finally {
        $zip.Dispose()
    }

    if ($libs.Count -eq 0) {
        throw "APK 中没有 native 库，无法确认是否为 32 位包。"
    }

    $foreign = @($libs | Where-Object { $_ -notlike 'lib/armeabi-v7a/*' })
    if ($foreign.Count -gt 0) {
        throw ("APK 含有非 32 位库：`n" + ($foreign -join "`n"))
    }

    return $libs
}

if (-not $env:ANDROID_HOME) {
    $env:ANDROID_HOME = $AndroidSdk
}
if (-not $env:ANDROID_SDK_ROOT) {
    $env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
}

$flutter = Resolve-Flutter
Write-Host "项目目录: $ProjectRoot"
Write-Host "Flutter: $flutter"
Write-Host "目标架构: armeabi-v7a (32 位 ARM)"

if ($Clean) {
    Write-Host "正在清理旧编译产物..."
    & $flutter clean
    if ($LASTEXITCODE -ne 0) {
        throw "flutter clean 失败，退出码 $LASTEXITCODE"
    }
}

Write-Host "正在编译 32 位 Release APK..."
& $flutter build apk --release --split-per-abi --target-platform android-arm
if ($LASTEXITCODE -ne 0) {
    throw "flutter build apk 失败，退出码 $LASTEXITCODE"
}

$libs = Assert-ArmeabiV7aApk -Path $ApkPath
$apk = Get-Item $ApkPath
$sizeMb = [math]::Round($apk.Length / 1MB, 1)

Write-Host ""
Write-Host "编译完成"
Write-Host "APK: $($apk.FullName)"
Write-Host "大小: $sizeMb MB"
Write-Host "包含库:"
$libs | ForEach-Object { Write-Host "  $_" }
