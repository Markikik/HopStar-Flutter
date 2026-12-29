import 'dart:convert';
import 'dart:io';

/// 系统代理设置快照（Windows Internet Settings 三项）。
class SystemProxySettings {
  const SystemProxySettings({
    required this.enabled,
    required this.server,
    required this.bypassList,
  });

  final bool enabled;

  /// 如 socks=127.0.0.1:10808；未设置为空串。
  final String server;

  /// ProxyOverride（绕过列表）；未设置为空串。
  final String bypassList;

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'server': server,
    'override': bypassList,
  };

  factory SystemProxySettings.fromJson(Map<String, Object?> json) =>
      SystemProxySettings(
        enabled: json['enabled'] == true,
        server: json['server'] as String? ?? '',
        bypassList: json['override'] as String? ?? '',
      );

  @override
  bool operator ==(Object other) =>
      other is SystemProxySettings &&
      other.enabled == enabled &&
      other.server == server &&
      other.bypassList == bypassList;

  @override
  int get hashCode => Object.hash(enabled, server, bypassList);

  @override
  String toString() =>
      'SystemProxySettings(enabled: $enabled, server: $server, override: $bypassList)';
}

/// 系统代理读写后端。Windows 实现走注册表【未真机验证】，
/// 测试注入假后端。
abstract interface class SystemProxyBackend {
  SystemProxySettings read();
  void write(SystemProxySettings settings);
}

/// 备份状态存储：原值 + 我们写入的值，异常退出后下次启动靠它清理。
abstract interface class ProxyStateStore {
  Map<String, Object?>? read();
  void write(Map<String, Object?> state);
  void clear();
}

class FileProxyStateStore implements ProxyStateStore {
  FileProxyStateStore(this.path);
  final String path;

  @override
  Map<String, Object?>? read() {
    final file = File(path);
    if (!file.existsSync()) return null;
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      return decoded is Map ? decoded.cast<String, Object?>() : null;
    } on FormatException {
      return null;
    }
  }

  @override
  void write(Map<String, Object?> state) {
    final file = File(path);
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(jsonEncode(state));
  }

  @override
  void clear() {
    final file = File(path);
    if (file.existsSync()) file.deleteSync();
  }
}

/// 启动残留清理结果。
enum ProxyRecovery {
  /// 无残留。
  none,

  /// 发现上次异常退出残留，已恢复原值（须提示用户）。
  restored,

  /// 残留期间用户已改动系统代理，不覆盖，只清备份。
  userChanged,
}

/// 系统代理守卫：开启前备份原值，关闭时恢复原值；
/// 异常退出后下次启动检测残留并清理恢复（资料包口径：
/// 残留期间断网可接受、泄露不可接受，恢复后明确提示）。
class SystemProxyGuard {
  SystemProxyGuard({required this.backend, required this.store});

  final SystemProxyBackend backend;
  final ProxyStateStore store;

  bool get isActive => store.read() != null;

  /// 开启系统代理指向本地入站。重复开启先恢复再备份，避免原值被
  /// 我们自己的值覆盖。
  void enable({required String server}) {
    if (isActive) disable();
    final original = backend.read();
    final ours = SystemProxySettings(
      enabled: true,
      server: server,
      bypassList: original.bypassList,
    );
    store.write({'original': original.toJson(), 'ours': ours.toJson()});
    backend.write(ours);
  }

  /// 关闭并恢复开启前的原值。
  void disable() {
    final state = store.read();
    if (state == null) return;
    final original = SystemProxySettings.fromJson(
      (state['original'] as Map).cast<String, Object?>(),
    );
    backend.write(original);
    store.clear();
  }

  /// 启动时调用：有备份说明上次没正常关闭。
  /// 当前值仍是我们写入的 → 恢复原值；已被用户改动 → 不覆盖。
  ProxyRecovery recoverOnStartup() {
    final state = store.read();
    if (state == null) return ProxyRecovery.none;
    final original = SystemProxySettings.fromJson(
      (state['original'] as Map).cast<String, Object?>(),
    );
    final ours = SystemProxySettings.fromJson(
      (state['ours'] as Map).cast<String, Object?>(),
    );
    final current = backend.read();
    store.clear();
    if (current == ours) {
      backend.write(original);
      return ProxyRecovery.restored;
    }
    return ProxyRecovery.userChanged;
  }
}
