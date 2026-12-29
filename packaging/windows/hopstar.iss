; HopStar Windows 安装包脚本（Inno Setup 6）【未真机验证】
; 第十四步真实接入（2026-12-29）。
;
; 选型：Inno Setup 6，不选 NSIS/MSIX，理由：
; 1. GitHub windows-latest 运行器预装 Inno Setup 6，CI 直接 ISCC
;    编译，不用额外下载安装打包工具；
; 2. Pascal 脚本可做卸载清理（删 Run 值、按备份恢复系统代理
;    原值、保留/删除用户数据二选一），NSIS 也能做但本项目已有
;    .iss 骨架，沿用成本最低；
; 3. MSIX 需要代码签名与包身份，签名【未定】，且 TUN 提权、
;    注册表 Run 键、系统代理这类系统级动作在 MSIX 沙箱里受限，
;    现阶段不适合。
; 简体中文语言文件随仓库带（Languages\ChineseSimplified.isl，
; MIT，来源与许可见同目录 LICENSE 文件）：Inno Setup 6 不自带
; 简体中文（7 才自带），CI 运行器上没有，靠 compiler: 路径会
; 编译失败，所以用相对路径指向仓库内文件。
;
; 安装口径：
; - 按当前用户安装（PrivilegesRequired=lowest），默认装到
;   %LOCALAPPDATA%\Programs\HopStar，不需要管理员；TUN 提权在
;   应用内按需触发。卸载清理的 Run 键与系统代理都在 HKCU，
;   与安装用户一致，不会出现管理员装、普通用户卸清不掉。
; - 数据目录 %APPDATA%\HopStar 与安装目录分离：升级覆盖安装
;   不丢订阅/节点/链路/设置（同一 AppId 识别为升级）。
; - 卸载默认保留用户数据并弹窗明示，选「否」才删除；静默
;   卸载一律保留。卸载自动删开机自启 Run 值；系统代理残留
;   按 %APPDATA%\HopStar\system-proxy-backup.json 恢复原值
;   （当前值已被用户改动则不覆盖），无备份但代理仍指向
;   HopStar 本地端口时弹窗询问关闭，静默卸载直接关闭。
; - HopStar 正在运行时拒绝安装/升级/卸载并明示先退出，
;   不强杀进程、不留半装状态。
; - 包名带版本号：HopStar-<版本>-windows-x64-setup.exe，
;   版本由构建脚本/CI 从 pubspec.yaml 读出经 /DAppVersion 传入，
;   脚本内默认值只作本地直跑兜底。
; - 图标五处同源：安装包图标与 exe 图标同为 app_icon.ico
;   （Runner.rc），桌面/开始菜单快捷方式与卸载入口指向 exe，
;   任务栏用 exe 图标，托盘用同源 PNG（assets/icon）。
; - 无代码签名【未定】：会有 SmartScreen 提示，清单记录。

#ifndef AppVersion
  #define AppVersion "0.1.0"
#endif
#define AppName "HopStar"
#define AppPublisher "HopStar"
#define AppExeName "hopstar.exe"
#define ReleaseDir SourcePath + "..\..\build\windows\x64\runner\Release"

; 缺核心二进制的安装包装上也不能连，直接编译失败不产出坏包。
#if !FileExists(ReleaseDir + "\hopstar.exe")
  #error 未找到 Release 产物 hopstar.exe，先跑 flutter build windows --release
#endif
#if !FileExists(ReleaseDir + "\cores\xray.exe")
  #error 未找到 cores\xray.exe，核心二进制未入产物，拒绝打包
#endif
#if !FileExists(ReleaseDir + "\cores\sing-box.exe")
  #error 未找到 cores\sing-box.exe，核心二进制未入产物，拒绝打包
#endif
#if !FileExists(ReleaseDir + "\cores\geosite.dat")
  #error 未找到 cores\geosite.dat，绕过大陆规则会启动失败，拒绝打包
#endif
#if !FileExists(ReleaseDir + "\cores\geoip.dat")
  #error 未找到 cores\geoip.dat，绕过大陆规则会启动失败，拒绝打包
#endif

[Setup]
AppId={{4DEA12B4-1A01-43BB-83D9-E2C4B6633345}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
VersionInfoVersion={#AppVersion}
AppPublisher={#AppPublisher}
DefaultDirName={localappdata}\Programs\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
OutputDir=..\..\build\installer
OutputBaseFilename=HopStar-{#AppVersion}-windows-x64-setup
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
UninstallDisplayName={#AppName} {#AppVersion}
UninstallDisplayIcon={app}\{#AppExeName}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
CloseApplications=no
RestartApplications=no

[Languages]
Name: "chinesesimplified"; MessagesFile: "Languages\ChineseSimplified.isl"

[CustomMessages]
AppRunning=HopStar 正在运行（可能在右下角托盘）。请先从托盘菜单退出 HopStar，再继续。%n%n现在不退出的话，本次操作已取消，不会留下半装状态。
KeepDataPrompt=卸载将删除 HopStar 程序。%n%n是否保留用户数据（订阅、节点、链路和设置，位于 %APPDATA%\HopStar）？%n%n选「是」保留数据，重装后可恢复；选「否」一并删除数据，删除后不可恢复。
ProxyResidualPrompt=检测到系统代理仍指向 HopStar 本地端口（socks=127.0.0.1:10808），卸载后该端口将失效。%n%n是否关闭这个系统代理？选「否」则保持现状，之后需自行在系统设置里改。

[Tasks]
Name: "desktopicon"; Description: "创建桌面快捷方式"; GroupDescription: "附加图标："

[Files]
Source: "{#ReleaseDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExeName}"; WorkingDir: "{app}"; IconFilename: "{app}\{#AppExeName}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; WorkingDir: "{app}"; IconFilename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}"; Description: "启动 {#AppName}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; 程序目录残留（核心子目录可能被应用写过文件）；用户数据在
; %APPDATA%\HopStar，默认保留，删除与否由卸载弹窗决定。
Type: filesandordirs; Name: "{app}\cores"

[Code]
const
  RunKey = 'Software\Microsoft\Windows\CurrentVersion\Run';
  InternetSettingsKey =
    'Software\Microsoft\Windows\CurrentVersion\Internet Settings';
  HopStarProxyServer = 'socks=127.0.0.1:10808';

function InternetSetOptionW(hInternet: Integer; dwOption: Integer;
  lpBuffer: Integer; dwBufferLength: Integer): Boolean;
  external 'InternetSetOptionW@wininet.dll stdcall';

procedure RefreshWinINet;
begin
  { INTERNET_OPTION_SETTINGS_CHANGED=39, INTERNET_OPTION_REFRESH=37，
    与应用内 WinINet 刷新同一口径，浏览器即时感知。 }
  InternetSetOptionW(0, 39, 0, 0);
  InternetSetOptionW(0, 37, 0, 0);
end;

function AppRunning: Boolean;
begin
  Result := FindWindowByWindowName('HopStar') <> 0;
end;

function InitializeSetup: Boolean;
begin
  Result := True;
  if AppRunning then
  begin
    if not WizardSilent then
      MsgBox(ExpandConstant('{cm:AppRunning}'), mbError, MB_OK);
    Log('HopStar 正在运行，取消安装/升级');
    Result := False;
  end;
end;

function InitializeUninstall: Boolean;
begin
  Result := True;
  if AppRunning then
  begin
    if not UninstallSilent then
      MsgBox(ExpandConstant('{cm:AppRunning}'), mbError, MB_OK);
    Log('HopStar 正在运行，取消卸载');
    Result := False;
  end;
end;

{ 从 system-proxy-backup.json 的一段里取字段。备份格式由应用
  SystemProxyGuard 写：{"original":{...},"ours":{...}}，每段含
  enabled/server/override。只解析本应用写的形态，不做通用 JSON。 }
function JsonSection(const Json, Section: String): String;
var
  P: Integer;
begin
  Result := '';
  P := Pos('"' + Section + '"', Json);
  if P > 0 then
    Result := Copy(Json, P, Length(Json));
end;

function JsonBool(const Section, Key: String): Boolean;
var
  P: Integer;
  Rest: String;
begin
  Result := False;
  P := Pos('"' + Key + '":', Section);
  if P > 0 then
  begin
    Rest := Copy(Section, P + Length(Key) + 3, 8);
    Result := Pos('true', Rest) = 1;
  end;
end;

function JsonStr(const Section, Key: String): String;
var
  P, Q: Integer;
  Rest: String;
begin
  Result := '';
  P := Pos('"' + Key + '":"', Section);
  if P > 0 then
  begin
    Rest := Copy(Section, P + Length(Key) + 4, Length(Section));
    Q := Pos('"', Rest);
    if Q > 0 then
      Result := Copy(Rest, 1, Q - 1);
  end;
end;

procedure WriteProxyValue(const Name, Value: String);
begin
  if Value = '' then
    RegDeleteValue(HKCU, InternetSettingsKey, Name)
  else
    RegWriteStringValue(HKCU, InternetSettingsKey, Name, Value);
end;

procedure RestoreProxyOnUninstall;
var
  BackupPath, Json, Original, Ours: String;
  CurEnable: Cardinal;
  CurServer, CurOverride: String;
  OrigEnabled, OursEnabled: Boolean;
  OrigServer, OrigOverride, OursServer, OursOverride: String;
  Raw: AnsiString;
begin
  BackupPath := ExpandConstant('{userappdata}\HopStar\system-proxy-backup.json');
  if not RegQueryDWordValue(HKCU, InternetSettingsKey, 'ProxyEnable',
    CurEnable) then
    CurEnable := 0;
  if not RegQueryStringValue(HKCU, InternetSettingsKey, 'ProxyServer',
    CurServer) then
    CurServer := '';
  if not RegQueryStringValue(HKCU, InternetSettingsKey, 'ProxyOverride',
    CurOverride) then
    CurOverride := '';

  if LoadStringFromFile(BackupPath, Raw) then
  begin
    Json := String(Raw);
    Original := JsonSection(Json, 'original');
    Ours := JsonSection(Json, 'ours');
    OrigEnabled := JsonBool(Original, 'enabled');
    OrigServer := JsonStr(Original, 'server');
    OrigOverride := JsonStr(Original, 'override');
    OursEnabled := JsonBool(Ours, 'enabled');
    OursServer := JsonStr(Ours, 'server');
    OursOverride := JsonStr(Ours, 'override');
    if ((CurEnable <> 0) = OursEnabled) and (CurServer = OursServer) and
      (CurOverride = OursOverride) then
    begin
      { 当前值仍是 HopStar 写入的，恢复开启前的原值。 }
      if OrigEnabled then
        RegWriteDWordValue(HKCU, InternetSettingsKey, 'ProxyEnable', 1)
      else
        RegWriteDWordValue(HKCU, InternetSettingsKey, 'ProxyEnable', 0);
      WriteProxyValue('ProxyServer', OrigServer);
      WriteProxyValue('ProxyOverride', OrigOverride);
      RefreshWinINet;
      Log('卸载已恢复系统代理原值');
    end
    else
      { 残留期间用户已改动系统代理，不覆盖，只清备份。 }
      Log('系统代理已被用户改动，卸载不覆盖当前设置');
    DeleteFile(BackupPath);
    Exit;
  end;

  { 无备份但代理仍指向 HopStar 本地端口：卸载后端口失效，
    弹窗询问关闭；静默卸载直接关闭并记日志，不留死代理。 }
  if (CurEnable <> 0) and (CurServer = HopStarProxyServer) then
  begin
    if UninstallSilent or
      (MsgBox(ExpandConstant('{cm:ProxyResidualPrompt}'),
        mbConfirmation, MB_YESNO) = IDYES) then
    begin
      RegWriteDWordValue(HKCU, InternetSettingsKey, 'ProxyEnable', 0);
      RefreshWinINet;
      Log('卸载已关闭指向 HopStar 本地端口的系统代理残留');
    end
    else
      Log('用户选择保留系统代理残留，卸载不改动');
  end;
end;

procedure DeleteRunValueOnUninstall;
var
  Registered, AppExe: String;
begin
  if RegQueryStringValue(HKCU, RunKey, 'HopStar', Registered) then
  begin
    AppExe := Lowercase(ExpandConstant('{app}\{#AppExeName}'));
    if Pos(AppExe, Lowercase(Registered)) > 0 then
    begin
      RegDeleteValue(HKCU, RunKey, 'HopStar');
      Log('卸载已删除开机自启 Run 值');
    end
    else
      { 登记指向另一份安装，不删别人的自启。 }
      Log('Run 值指向另一份安装，卸载保留：' + Registered);
  end;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  DataDir: String;
begin
  if CurUninstallStep = usUninstall then
  begin
    RestoreProxyOnUninstall;
    DeleteRunValueOnUninstall;
    DataDir := ExpandConstant('{userappdata}\HopStar');
    if DirExists(DataDir) and not UninstallSilent then
    begin
      { 默认「是」保留数据；选「否」才删，静默卸载一律保留。 }
      if MsgBox(ExpandConstant('{cm:KeepDataPrompt}'),
        mbConfirmation, MB_YESNO) = IDNO then
      begin
        DelTree(DataDir, True, True, True);
        Log('用户选择卸载时删除用户数据：' + DataDir);
      end
      else
        Log('卸载保留用户数据：' + DataDir);
    end;
  end;
end;
