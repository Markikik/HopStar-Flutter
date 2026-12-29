import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'system_proxy.dart';

/// Windows 系统代理后端：reg.exe 读写 HKCU Internet Settings，
/// 写入后经原生通道调 WinINet InternetSetOption
/// （SETTINGS_CHANGED + REFRESH）通知系统刷新（第十二步）。
/// 纯 dart:io + MethodChannel，导入不崩非 Windows 环境，
/// 调用前由上层守卫平台。刷新失败不回滚注册表写入，
/// 结果记在 [lastRefreshOk]/[lastRefreshError] 供上层提示；
/// 残留恢复同样走 write，刷新随之触发。
/// 【未真机验证】真机判读见 docs/Windows真机验证清单.md 第 5 项。
class WindowsRegistryProxyBackend implements SystemProxyBackend {
  WindowsRegistryProxyBackend({
    Future<bool> Function()? refresher,
    this._registryWriter,
  }) : _refresher = refresher ?? _channelRefresh;

  final Future<bool> Function() _refresher;

  /// 注册表写入注入（测试用）；默认 reg.exe 真写。
  final void Function(SystemProxySettings settings)? _registryWriter;

  static const _channel = MethodChannel('hopstar/wininet');

  static Future<bool> _channelRefresh() async {
    if (!Platform.isWindows) return false;
    final ok = await _channel.invokeMethod<bool>('refresh');
    return ok ?? false;
  }

  /// 最近一次 WinINet 刷新结果（null 表示尚未刷新）。
  bool? lastRefreshOk;
  Object? lastRefreshError;

  void _refresh() {
    unawaited(
      _refresher()
          .then((ok) {
            lastRefreshOk = ok;
            lastRefreshError = ok ? null : 'InternetSetOption 返回失败';
          })
          .catchError((Object e) {
            lastRefreshOk = false;
            lastRefreshError = e;
          }),
    );
  }

  static const _key =
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings';

  String? _query(String name) {
    final result = Process.runSync('reg', ['query', _key, '/v', name]);
    if (result.exitCode != 0) return null;
    return parseRegQueryValue(result.stdout as String, name);
  }

  @override
  SystemProxySettings read() {
    final enable = _query('ProxyEnable');
    return SystemProxySettings(
      enabled: enable != null && int.tryParse(enable) != 0,
      server: _query('ProxyServer') ?? '',
      bypassList: _query('ProxyOverride') ?? '',
    );
  }

  void _set(String name, String type, String value) {
    final result = Process.runSync('reg', [
      'add',
      _key,
      '/v',
      name,
      '/t',
      type,
      '/d',
      value,
      '/f',
    ]);
    if (result.exitCode != 0) {
      throw StateError('写入系统代理 $name 失败：${result.stderr}');
    }
  }

  void _delete(String name) {
    // 值不存在时 reg delete 返回非零，视为已清除不报错。
    Process.runSync('reg', ['delete', _key, '/v', name, '/f']);
  }

  @override
  void write(SystemProxySettings settings) {
    final injected = _registryWriter;
    if (injected != null) {
      injected(settings);
      _refresh();
      return;
    }
    _set('ProxyEnable', 'REG_DWORD', settings.enabled ? '1' : '0');
    if (settings.server.isEmpty) {
      _delete('ProxyServer');
    } else {
      _set('ProxyServer', 'REG_SZ', settings.server);
    }
    if (settings.bypassList.isEmpty) {
      _delete('ProxyOverride');
    } else {
      _set('ProxyOverride', 'REG_SZ', settings.bypassList);
    }
    // 注册表写完立即通知 WinINet 刷新，浏览器等应用即时感知。
    _refresh();
  }
}

/// 解析 `reg query` 输出中指定值的数据部分（纯函数，可测）。
/// DWORD 输出形如 0x1，返回十进制字符串；REG_SZ 原样返回。
String? parseRegQueryValue(String output, String name) {
  for (final line in output.split('\n')) {
    final trimmed = line.trim();
    if (!trimmed.startsWith(name)) continue;
    final rest = trimmed.substring(name.length).trim();
    final match = RegExp(r'^(REG_\w+)\s+(.*)$').firstMatch(rest);
    if (match == null) continue;
    final type = match.group(1)!;
    final data = match.group(2)!.trim();
    if (type == 'REG_DWORD') {
      final value = int.tryParse(data.replaceFirst('0x', ''), radix: 16);
      return value?.toString();
    }
    return data;
  }
  return null;
}
