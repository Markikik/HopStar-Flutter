import 'dart:io';

import 'system_proxy_windows.dart' show parseRegQueryValue;

/// 开机自启（第十三步真实接入）。
///
/// 选注册表 Run 键，不选启动文件夹，理由：
/// 1. 与系统代理同一 reg.exe 读写路径，无需 COM 建快捷方式；
/// 2. 实际状态可直接读回校验，开关显示与系统一致；
/// 3. 卸载清理只需删一个值，安装器与应用共用同一口径。
/// 键：HKCU\Software\Microsoft\Windows\CurrentVersion\Run，
/// 值名 HopStar，数据为带引号的当前 exe 绝对路径。
/// HKCU 无需管理员权限，只影响当前用户。
/// 【未真机验证】判读见 docs/Windows真机验证清单.md 第 19 项。

enum AutoStartStatus {
  /// Run 值存在且指向当前 exe。
  enabled,

  /// Run 值不存在。
  disabled,

  /// Run 值存在但指向别的路径（移动/重装后残留）。
  stalePath,

  /// 非 Windows，无此能力，明示不留假开关。
  unsupported,
}

class AutoStartState {
  const AutoStartState(this.status, {this.registeredPath});

  final AutoStartStatus status;

  /// 注册表里实际登记的 exe 路径（无则 null）。
  final String? registeredPath;
}

/// 注册表后端抽象，测试注入假后端。
abstract class AutoStartBackend {
  /// 读 Run 值原始数据，不存在返回 null。
  String? readRaw();

  void writeRaw(String value);

  void deleteRaw();
}

class WindowsRunKeyBackend implements AutoStartBackend {
  static const key =
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
  static const valueName = 'HopStar';

  @override
  String? readRaw() {
    final result = Process.runSync('reg', ['query', key, '/v', valueName]);
    if (result.exitCode != 0) return null;
    return parseRegQueryValue(result.stdout as String, valueName);
  }

  @override
  void writeRaw(String value) {
    final result = Process.runSync('reg', [
      'add', key, '/v', valueName, '/t', 'REG_SZ', '/d', value, '/f',
    ]);
    if (result.exitCode != 0) {
      throw StateError('写入开机自启失败：${result.stderr}');
    }
  }

  @override
  void deleteRaw() {
    // 值不存在时 reg delete 返回非零，视为已清除不报错。
    Process.runSync('reg', ['delete', key, '/v', valueName, '/f']);
  }
}

/// 从 Run 值数据解析 exe 路径：去首尾引号与尾随参数。
/// 只认本应用写入的形态 `"C:\...\hopstar.exe"`，
/// 无引号时取第一个 .exe 结尾片段。
String? parseAutoStartExe(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.startsWith('"')) {
    final end = trimmed.indexOf('"', 1);
    if (end > 1) return trimmed.substring(1, end);
    return null;
  }
  final match = RegExp(r'^(.+?\.exe)\b', caseSensitive: false)
      .firstMatch(trimmed);
  return match?.group(1)?.trim();
}

String _normalize(String path) =>
    path.replaceAll('/', r'\').toLowerCase();

class AutoStartService {
  AutoStartService({AutoStartBackend? backend, String? exePath})
      : _backend = backend ??
            (Platform.isWindows ? WindowsRunKeyBackend() : null),
        _exePath = exePath ?? Platform.resolvedExecutable;

  final AutoStartBackend? _backend;
  final String _exePath;

  String get exePath => _exePath;

  /// 读系统实际状态，不读本地偏好。
  AutoStartState readState() {
    final backend = _backend;
    if (backend == null) {
      return const AutoStartState(AutoStartStatus.unsupported);
    }
    final registered = parseAutoStartExe(backend.readRaw());
    if (registered == null) {
      return const AutoStartState(AutoStartStatus.disabled);
    }
    if (_normalize(registered) == _normalize(_exePath)) {
      return AutoStartState(
        AutoStartStatus.enabled,
        registeredPath: registered,
      );
    }
    return AutoStartState(
      AutoStartStatus.stalePath,
      registeredPath: registered,
    );
  }

  /// 开启：写入当前 exe 路径，写后读回校验，不一致抛错。
  AutoStartState enable() {
    final backend = _backend;
    if (backend == null) {
      throw StateError('当前平台不支持开机自启');
    }
    backend.writeRaw('"$_exePath"');
    final state = readState();
    if (state.status != AutoStartStatus.enabled) {
      throw StateError('开机自启写入后读回不一致：${state.registeredPath}');
    }
    return state;
  }

  /// 关闭：删 Run 值，删后读回校验。
  AutoStartState disable() {
    final backend = _backend;
    if (backend == null) {
      throw StateError('当前平台不支持开机自启');
    }
    backend.deleteRaw();
    final state = readState();
    if (state.status != AutoStartStatus.disabled) {
      throw StateError('开机自启删除后仍有残留：${state.registeredPath}');
    }
    return state;
  }

  /// 启动自愈：登记路径已失效（文件不存在）时改指当前 exe，
  /// 返回提示文案；登记路径仍存在（另一份安装）不覆盖，
  /// 返回 null，设置页明示由用户决定。
  String? healOnStartup({bool Function(String path)? fileExists}) {
    final exists = fileExists ?? (p) => File(p).existsSync();
    final state = readState();
    if (state.status != AutoStartStatus.stalePath) return null;
    final registered = state.registeredPath!;
    if (exists(registered)) return null;
    enable();
    return '开机自启登记路径已失效，已改指当前程序位置';
  }
}
