# HopStar Windows 构建与打包【未真机验证：在 Windows 真机执行】
# 前置：Flutter SDK、Visual Studio 2022（C++ 桌面）、Inno Setup 6（可选）。
# 产物：build\installer\HopStar-0.1.0-windows-x64-setup.exe
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..\..")

flutter pub get
flutter analyze
flutter test
flutter build windows --release

$releaseDir = "build\windows\x64\runner\Release"
# 核心二进制：把 xray.exe / sing-box.exe 放到 packaging\windows\cores\ 后
# 随包分发；没有则跳过，应用运行时明确提示核心未接入。
if (Test-Path "packaging\windows\cores") {
    New-Item -ItemType Directory -Force "$releaseDir\cores" | Out-Null
    Copy-Item "packaging\windows\cores\*" "$releaseDir\cores\" -Recurse -Force
} else {
    Write-Warning "未找到 packaging\windows\cores，安装包不含核心二进制"
}

$iscc = Get-Command ISCC.exe -ErrorAction SilentlyContinue
if ($iscc) {
    & $iscc.Source "packaging\windows\hopstar.iss"
    Get-FileHash "build\installer\HopStar-0.1.0-windows-x64-setup.exe" -Algorithm SHA256
} else {
    Write-Warning "未找到 Inno Setup（ISCC.exe），只完成 Release 构建，未出安装包"
}
