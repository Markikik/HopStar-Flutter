import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 安装器口径守卫（第十四步）：脚本/CI 改动不能悄悄丢掉
/// 卸载清理、数据保留、版本号与图标同源。
void main() {
  final iss = File('packaging/windows/hopstar.iss').readAsStringSync();
  final ci = File('.github/workflows/build-windows.yml').readAsStringSync();
  final ps1 = File('packaging/windows/build-windows.ps1').readAsStringSync();

  test('安装器选型与按用户安装口径写明', () {
    expect(iss, contains('Inno Setup 6'));
    expect(iss, contains('PrivilegesRequired=lowest'));
    expect(iss, contains(r'DefaultDirName={localappdata}\Programs'));
    // 同一 AppId 识别升级，改了会变成两个并存安装。
    expect(iss, contains('4DEA12B4-1A01-43BB-83D9-E2C4B6633345'));
  });

  test('包名带版本号且版本来自 pubspec', () {
    expect(
      iss,
      contains('OutputBaseFilename=HopStar-{#AppVersion}-windows-x64-setup'),
    );
    expect(ci, contains('/DAppVersion=\$version'));
    expect(ci, contains('pubspec.yaml'));
    expect(ci, contains('HopStar-\${{ env.APP_VERSION }}-windows-x64-setup'));
    expect(ps1, contains('/DAppVersion=\$version'));
  });

  test('缺核心二进制拒绝打包', () {
    for (final f in [
      'cores\\xray.exe',
      'cores\\sing-box.exe',
      'cores\\geosite.dat',
      'cores\\geoip.dat',
    ]) {
      expect(iss, contains(f), reason: f);
    }
    expect(iss, contains('#error'));
  });

  test('卸载清理 Run 值与系统代理残留', () {
    expect(iss, contains('DeleteRunValueOnUninstall'));
    expect(iss, contains('RestoreProxyOnUninstall'));
    expect(iss, contains('system-proxy-backup.json'));
    expect(iss, contains('socks=127.0.0.1:10808'));
    // 恢复后刷新 WinINet，浏览器即时感知。
    expect(iss, contains('InternetSetOptionW'));
  });

  test('卸载默认保留用户数据并明示', () {
    expect(iss, contains('KeepDataPrompt'));
    expect(iss, contains('保留用户数据'));
    // 静默卸载不删数据。
    expect(iss, contains('not UninstallSilent'));
  });

  test('图标五处同源', () {
    expect(iss, contains(r'SetupIconFile=..\..\windows\runner\resources\app_icon.ico'));
    expect(iss, contains(r'UninstallDisplayIcon={app}\{#AppExeName}'));
    expect(iss, contains(r'IconFilename: "{app}\{#AppExeName}"'));
  });

  test('简体中文语言文件随仓库带', () {
    expect(iss, contains(r'MessagesFile: "Languages\ChineseSimplified.isl"'));
    expect(
      File('packaging/windows/Languages/ChineseSimplified.isl').existsSync(),
      isTrue,
    );
    expect(
      File('packaging/windows/Languages/LICENSE-ChineseSimplified.txt')
          .existsSync(),
      isTrue,
    );
  });

  test('CI 含静默安装卸载冒烟', () {
    expect(ci, contains('安装包冒烟'));
    expect(ci, contains('/VERYSILENT'));
    expect(ci, contains('卸载后 Run 值残留'));
    expect(ci, contains('卸载误删用户数据'));
  });
}
