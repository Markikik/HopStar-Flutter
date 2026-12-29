import 'package:flutter_test/flutter_test.dart';
import 'package:hopstar/core/autostart.dart';

class FakeBackend implements AutoStartBackend {
  String? raw;
  @override
  String? readRaw() => raw;
  @override
  void writeRaw(String value) => raw = value;
  @override
  void deleteRaw() => raw = null;
}

void main() {
  const exe = r'C:\Program Files\HopStar\hopstar.exe';

  test('解析 Run 值路径', () {
    expect(parseAutoStartExe('"$exe"'), exe);
    expect(parseAutoStartExe(exe), exe);
    expect(parseAutoStartExe(null), isNull);
    expect(parseAutoStartExe(''), isNull);
  });

  test('开关读系统实际值并读回校验', () {
    final backend = FakeBackend();
    final svc = AutoStartService(backend: backend, exePath: exe);
    expect(svc.readState().status, AutoStartStatus.disabled);
    expect(svc.enable().status, AutoStartStatus.enabled);
    expect(backend.raw, '"$exe"');
    expect(svc.disable().status, AutoStartStatus.disabled);
    expect(backend.raw, isNull);
  });

  test('登记路径不一致判 stalePath', () {
    final backend = FakeBackend()..raw = r'"D:\Old\hopstar.exe"';
    final svc = AutoStartService(backend: backend, exePath: exe);
    final state = svc.readState();
    expect(state.status, AutoStartStatus.stalePath);
    expect(state.registeredPath, r'D:\Old\hopstar.exe');
  });

  test('自愈只改失效路径，不覆盖仍存在的另一份安装', () {
    final backend = FakeBackend()..raw = r'"D:\Old\hopstar.exe"';
    final svc = AutoStartService(backend: backend, exePath: exe);
    expect(svc.healOnStartup(fileExists: (_) => true), isNull);
    expect(backend.raw, r'"D:\Old\hopstar.exe"');
    expect(svc.healOnStartup(fileExists: (_) => false), isNotNull);
    expect(backend.raw, '"$exe"');
  });
}
