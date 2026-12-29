import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../models/profile.dart';
import '../theme/hop_theme.dart';

/// 应用级状态：主题、订阅清单、节点与链路、防泄露开关、日志，
/// JSON 持久化到数据目录。订阅更新不删链式/自定义（模型层
/// applySubscriptionUpdate），节点 id 稳定重绑，失效成员明确提示。
class AppState extends ChangeNotifier {
  AppState({this.storePath});

  /// 持久化文件路径，null 时只内存（测试）。
  final String? storePath;

  Brightness brightness = Brightness.dark;
  String accentName = '祖母绿';
  List<Subscription> subscriptions = [];

  /// 全部节点（订阅分组 + 固定自定义分组），持久化落库。
  List<NodeProfile> nodes = [];

  /// 链式组合，订阅更新原样保留。
  List<ProxyChain> chains = [];

  /// 防泄露开关（资料包默认开）：关则配置生成不注入 STUN/QUIC
  /// 拦截，DNS 劫持仍保留；关闭须经警告确认（设置页）。
  bool antiLeakEnabled = true;

  /// 应用日志（脱敏后导出；保留最近 500 条）。
  List<String> logLines = [];

  void addLog(String message) {
    final now = DateTime.now().toIso8601String();
    logLines = [...logLines, '$now $message'];
    if (logLines.length > 500) {
      logLines = logLines.sublist(logLines.length - 500);
    }
    _save();
  }

  void setAntiLeak(bool value) {
    antiLeakEnabled = value;
    addLog('防泄露开关${value ? '开启' : '关闭（用户确认）'}');
    notifyListeners();
  }

  /// 订阅内容落库：只替换该订阅分组节点，自定义/链式原样保留；
  /// 返回失效链路成员名称（须提示用户，不静默少跳）。
  List<String> applySubscriptionNodes(
    String subscriptionId,
    List<NodeProfile> fetched,
  ) {
    final result = applySubscriptionUpdate(
      subscriptionId: subscriptionId,
      currentNodes: nodes,
      fetchedNodes: fetched,
      chains: chains,
    );
    nodes = result.nodes;
    chains = result.chains;
    addLog(
      '订阅 $subscriptionId 内容落库 ${fetched.length} 节点，'
      '失效链路成员 ${result.missingMemberNames.length}',
    );
    notifyListeners();
    return result.missingMemberNames;
  }

  /// 手动/剪贴板/文件导入落固定自定义分组；同 id 去重覆盖。
  int importCustomNodes(List<NodeProfile> imported) {
    final byId = {for (final n in nodes) n.id: n};
    for (final node in imported) {
      byId[node.id] = node.copyWith(groupId: customGroupId);
    }
    nodes = byId.values.toList();
    addLog('导入自定义节点 ${imported.length} 个');
    notifyListeners();
    return imported.length;
  }

  /// 备份导出 JSON（含订阅地址与节点凭据，属敏感文件，导出须警告）。
  String exportBackupJson() => jsonEncode({
    'app': 'HopStar',
    'version': '0.1.0',
    'exportedAt': DateTime.now().toIso8601String(),
    'brightness': brightness == Brightness.light ? 'light' : 'dark',
    'accentName': accentName,
    'antiLeakEnabled': antiLeakEnabled,
    'subscriptions': [for (final s in subscriptions) s.toJson()],
    'nodes': [for (final n in nodes) n.toJson()],
    'chains': [for (final c in chains) c.toJson()],
  });

  /// 备份恢复：整份校验通过才替换，失败抛 FormatException 不动现状。
  void restoreBackupJson(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } catch (_) {
      throw const FormatException('备份文件不是有效 JSON');
    }
    if (decoded is! Map || decoded['app'] != 'HopStar') {
      throw const FormatException('不是 HopStar 备份文件');
    }
    final json = decoded.cast<String, Object?>();
    final newSubs = ((json['subscriptions'] as List?) ?? const [])
        .map((e) => Subscription.fromJson((e as Map).cast<String, Object?>()))
        .toList();
    final newNodes = ((json['nodes'] as List?) ?? const [])
        .map((e) => NodeProfile.fromJson((e as Map).cast<String, Object?>()))
        .toList();
    final newChains = ((json['chains'] as List?) ?? const [])
        .map((e) => ProxyChain.fromJson((e as Map).cast<String, Object?>()))
        .toList();
    subscriptions = newSubs;
    nodes = newNodes;
    chains = newChains;
    antiLeakEnabled = json['antiLeakEnabled'] != false;
    brightness = json['brightness'] == 'light'
        ? Brightness.light
        : Brightness.dark;
    final name = json['accentName'] as String?;
    if (name != null && HopColors.themeAccents.containsKey(name)) {
      accentName = name;
    }
    addLog(
      '备份恢复：订阅 ${newSubs.length}、节点 ${newNodes.length}、链路 ${newChains.length}',
    );
    notifyListeners();
  }

  /// 脱敏日志文本：抹掉链接凭据与订阅地址参数。
  String exportLogText() {
    return logLines.map(desensitizeLogLine).join('\n');
  }

  Color get accent => HopColors.themeAccents[accentName] ?? HopColors.accent;

  void setBrightness(Brightness value) {
    brightness = value;
    _save();
    notifyListeners();
  }

  void setAccent(String name) {
    if (!HopColors.themeAccents.containsKey(name)) return;
    accentName = name;
    _save();
    notifyListeners();
  }

  void addSubscription(Subscription sub) {
    subscriptions = [...subscriptions, sub];
    _save();
    notifyListeners();
  }

  void updateSubscription(Subscription sub) {
    subscriptions = [
      for (final s in subscriptions)
        if (s.id == sub.id) sub else s,
    ];
    _save();
    notifyListeners();
  }

  /// 删除订阅：连带删该分组节点，自定义节点与链式组合保留；
  /// 返回因此失效的链路成员名称。
  List<String> removeSubscription(String id) {
    final removed = nodes.where((n) => n.groupId == id).toList();
    subscriptions = subscriptions.where((s) => s.id != id).toList();
    nodes = nodes.where((n) => n.groupId != id).toList();
    final alive = nodes.map((n) => n.id).toSet();
    final removedById = {for (final n in removed) n.id: n.name};
    final missing = <String>[];
    for (final chain in chains) {
      for (final memberId in chain.memberIds) {
        if (!alive.contains(memberId) && removedById.containsKey(memberId)) {
          missing.add(removedById[memberId]!);
        }
      }
    }
    addLog('删除订阅 $id，移除节点 ${removed.length}，失效成员 ${missing.length}');
    notifyListeners();
    return missing;
  }

  void load() {
    final path = storePath;
    if (path == null) return;
    try {
      final file = File(path);
      if (!file.existsSync()) return;
      final json = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
      brightness = json['brightness'] == 'light'
          ? Brightness.light
          : Brightness.dark;
      final name = json['accentName'] as String?;
      if (name != null && HopColors.themeAccents.containsKey(name)) {
        accentName = name;
      }
      subscriptions = ((json['subscriptions'] as List?) ?? const [])
          .map((e) => Subscription.fromJson((e as Map).cast<String, Object?>()))
          .toList();
      nodes = ((json['nodes'] as List?) ?? const [])
          .map((e) => NodeProfile.fromJson((e as Map).cast<String, Object?>()))
          .toList();
      chains = ((json['chains'] as List?) ?? const [])
          .map((e) => ProxyChain.fromJson((e as Map).cast<String, Object?>()))
          .toList();
      antiLeakEnabled = json['antiLeakEnabled'] != false;
      logLines = ((json['logLines'] as List?) ?? const [])
          .map((e) => '$e')
          .toList();
    } catch (_) {
      // 状态文件损坏不阻断启动，用默认值；不静默删文件。
    }
  }

  void _save() {
    final path = storePath;
    if (path == null) return;
    try {
      final file = File(path);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        jsonEncode({
          'brightness': brightness == Brightness.light ? 'light' : 'dark',
          'accentName': accentName,
          'subscriptions': [for (final s in subscriptions) s.toJson()],
          'nodes': [for (final n in nodes) n.toJson()],
          'chains': [for (final c in chains) c.toJson()],
          'antiLeakEnabled': antiLeakEnabled,
          'logLines': logLines,
        }),
      );
    } catch (_) {
      // 写失败不崩界面；下次变更再试。
    }
  }
}

/// 日志脱敏：分享链接凭据、URL 查询参数、UUID 抹掉再导出
/// （资料包：日志脱敏、不记 SSID）。
String desensitizeLogLine(String line) {
  var out = line.replaceAllMapped(
    RegExp(r'([a-z0-9+.-]+://)[^/@\s]+@'),
    (m) => '${m[1]}***@',
  );
  out = out.replaceAllMapped(
    RegExp(r'(https?://[^?\s]+)\?[^\s]+'),
    (m) => '${m[1]}?***',
  );
  out = out.replaceAll(
    RegExp(
      r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}',
    ),
    '***-uuid-***',
  );
  return out;
}
