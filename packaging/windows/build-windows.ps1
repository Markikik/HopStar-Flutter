# HopStar Windows 构建与打包【未真机验证：在 Windows 真机执行】
# 前置：Flutter SDK、Visual Studio 2022（C++ 桌面）、Inno Setup 6。
# 产物：build\installer\HopStar-<版本>-windows-x64-setup.exe
# 版本号单一来源 pubspec.yaml，经 /DAppVersion 传给 hopstar.iss。
param(
    # 只构建 Release 不出安装包（开发自测用，交付不用）。
    [switch]$SkipInstaller
)
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..\..")

flutter pub get
flutter analyze
flutter test
flutter build windows --release

$releaseDir = "build\windows\x64\runner\Release"
# 核心二进制：把 xray.exe / sing-box.exe / geosite.dat / geoip.dat
# 放到 packaging\windows\cores\ 后随包分发；CI 是下载官方固定
# 版本入 cores（见 .github\workflows\build-windows.yml）。
if (Test-Path "packaging\windows\cores") {
    New-Item -ItemType Directory -Force "$releaseDir\cores" | Out-Null
    Copy-Item "packaging\windows\cores\*" "$releaseDir\cores\" -Recurse -Force
}
foreach ($f in "cores\xray.exe", "cores\sing-box.exe", "cores\geosite.dat", "cores\geoip.dat") {
    if (-not (Test-Path "$releaseDir\$f")) {
        throw "缺核心文件 $releaseDir\$f，拒绝打包（装上也不能连）"
    }
}

if ($SkipInstaller) {
    Write-Host "已跳过安装包，只完成 Release 构建"
    return
}

$versionLine = Select-String -Path pubspec.yaml -Pattern '^version:\s*([0-9]+\.[0-9]+\.[0-9]+)'
if (-not $versionLine) { throw "pubspec.yaml 未解析出版本号" }
$version = $versionLine.Matches[0].Groups[1].Value

$iscc = (Get-Command ISCC.exe -ErrorAction SilentlyContinue).Source
if (-not $iscc) { $iscc = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe" }
if (-not (Test-Path $iscc)) {
    throw "未找到 Inno Setup 6（ISCC.exe），请先安装 Inno Setup 6"
}
& $iscc "/DAppVersion=$version" "packaging\windows\hopstar.iss"
if ($LASTEXITCODE -ne 0) { throw "ISCC 编译失败：$LASTEXITCODE" }
$setup = "build\installer\HopStar-$version-windows-x64-setup.exe"
if (-not (Test-Path $setup)) { throw "安装包未生成：$setup" }
Get-FileHash $setup -Algorithm SHA256
