; HopStar Windows 安装包脚本（Inno Setup 6）【未真机验证】
; 版本 0.1.0，交付包名带版本号：HopStar-0.1.0-windows-x64-setup.exe
; 图标五处同源：exe 图标（Runner.rc 的 app_icon.ico）、桌面快捷方式、
; 开始菜单快捷方式、托盘图标（assets 同源 PNG）、卸载入口（exe 图标）。
; 数据目录 %APPDATA%\HopStar 与安装目录分离：升级不丢节点/链路/订阅/
; 设置；卸载只删程序，保留用户数据（声明与行为一致，真机验）。
; 无代码签名【未定】：会有 SmartScreen 提示，验证清单记录。

#define AppName "HopStar"
#define AppVersion "0.1.0"
#define AppPublisher "HopStar"
#define AppExeName "hopstar.exe"
#define BuildDir "..\..\build\windows\x64\runner\Release"

[Setup]
AppId={{4DEA12B4-1A01-43BB-83D9-E2C4B6633345}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher={#AppPublisher}
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
OutputDir=..\..\build\installer
OutputBaseFilename=HopStar-{#AppVersion}-windows-x64-setup
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExeName}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; 普通用户可装（系统代理模式不需管理员）；TUN 提权在应用内按需触发。
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog

[Languages]
Name: "chinesesimplified"; MessagesFile: "compiler:Languages\ChineseSimplified.isl"

[Tasks]
Name: "desktopicon"; Description: "创建桌面快捷方式"; GroupDescription: "附加图标："

[Files]
Source: "{#BuildDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
; 核心二进制（xray.exe / sing-box.exe）放 cores 子目录随包分发，
; 构建脚本负责放入；缺失时应用明确提示核心未接入，不假装连通。
Source: "{#BuildDir}\cores\*"; DestDir: "{app}\cores"; Flags: ignoreversion recursesubdirs createallsubdirs skipifsourcedoesntexist

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExeName}"; IconFilename: "{app}\{#AppExeName}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; IconFilename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "启动 {#AppName}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; 只清理程序目录残留；%APPDATA%\HopStar 用户数据保留（与声明一致）。
Type: filesandordirs; Name: "{app}\cores"
