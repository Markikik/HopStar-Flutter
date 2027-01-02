import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../config/config_generator.dart';
import '../l10n/app_strings.dart' as l10n;
import '../models/profile.dart';
import '../probe/probe.dart';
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

  /// 界面语言（13 语种，安卓 strings.xml 原件逐键替换）。
  String languageCode = 'zh-CN';

  /// 诊断日志开关（安卓 v0.2.3 同步）：开则记录探测/诊断明细，
  /// 关则只记常规日志。默认关。
  bool diagnosticLogEnabled = false;

  /// 30 分钟定时探测开关（安卓 v0.2.3 同步）。默认开。
  bool autoProbeEnabled = true;

  String tr(String key) => l10n.tr(languageCode, key);

  void setLanguage(String code) {
    if (!l10n.isSupportedLanguage(code)) return;
    languageCode = code;
    _save();
    notifyListeners();
  }

  void setDiagnosticLogEnabled(bool value) {
    diagnosticLogEnabled = value;
    addLog('诊断日志${value ? '开启' : '关闭'}');
    notifyListeners();
  }

  void setAutoProbeEnabled(bool value) {
    autoProbeEnabled = value;
    addLog('30 分钟定时探测${value ? '开启' : '关闭'}');
    notifyListeners();
  }

  /// 诊断明细：开关关时不记（不占日志保留配额）。
  void addDiagnosticLog(String message) {
    if (!diagnosticLogEnabled) return;
    addLog('[诊断] $message');
  }

  List<Subscription> subscriptions = [];

  /// 全部节点（订阅分组 + 固定自定义分组），持久化落库。
  List<NodeProfile> nodes = [];

  /// 链式组合，订阅更新原样保留。
  List<ProxyChain> chains = [];

  /// 当前选中链路 id（首页连接用）；null 表示未选链路。
  String? selectedChainId;

  /// 当前选中单节点 id（未选链路时首页连接用）；链路优先。
  String? selectedNodeId;

  /// 节点延迟实测结果（列表延迟，到节点服务器）：id → 毫秒，
  /// null 值表示测过但不可达；无键表示未测。只内存不落库，
  /// 过期口径待基线对照【未核实】。
  Map<String, int?> nodeLatencyMs = {};

  /// 出口延迟端点（用户可配置，默认 gstatic generate_204）。
  String exitLatencyUrl = defaultExitLatencyUrl;

  /// 节点域名 DoH 旧缓存兜底（域名 → IP），持久化。
  DohCache dohCache = DohCache();

  /// 今日流量日累计（持久化，跨会话累加，日期变更清零）。
  String dailyTrafficDate = '';
  int dailyUplinkBytes = 0;
  int dailyDownlinkBytes = 0;

  static String todayKey([DateTime? now]) {
    final d = now ?? DateTime.now();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  int get todayTrafficBytes => dailyTrafficDate == todayKey()
      ? dailyUplinkBytes + dailyDownlinkBytes
      : 0;

  void addDailyTraffic(int uplinkDelta, int downlinkDelta) {
    if (uplinkDelta <= 0 && downlinkDelta <= 0) return;
    final today = todayKey();
    if (dailyTrafficDate != today) {
      dailyTrafficDate = today;
      dailyUplinkBytes = 0;
      dailyDownlinkBytes = 0;
    }
    dailyUplinkBytes += uplinkDelta;
    dailyDownlinkBytes += downlinkDelta;
    _save();
    notifyListeners();
  }

  void setExitLatencyUrl(String url) {
    exitLatencyUrl = url.trim().isEmpty ? defaultExitLatencyUrl : url.trim();
    addLog('出口延迟端点改为 $exitLatencyUrl');
    notifyListeners();
  }

  void saveDohCache() => _save();

  /// 节点编辑落库：同 id 替换；订阅节点编辑后保留原分组。
  void upsertNode(NodeProfile node) {
    final exists = nodes.any((n) => n.id == node.id);
    nodes = exists
        ? [
            for (final n in nodes)
              if (n.id == node.id) node else n,
          ]
        : [...nodes, node];
    addLog('${exists ? '编辑' : '新建'}节点「${node.name}」');
    notifyListeners();
  }

  void deleteNode(String nodeId) {
    final removed = nodes.where((n) => n.id == nodeId).toList();
    nodes = nodes.where((n) => n.id != nodeId).toList();
    if (selectedNodeId == nodeId) selectedNodeId = null;
    addLog('删除节点${removed.isEmpty ? '' : '「${removed.first.name}」'}');
    notifyListeners();
  }

  /// 防泄露开关（资料包默认开）：关则配置生成不注入 STUN/QUIC
  /// 拦截，DNS 劫持仍保留；关闭须经警告确认（设置页）。
  bool antiLeakEnabled = true;

  /// 规则模式持久化（重启恢复，不再回默认绕过大陆）。
  RouteMode routeMode = RouteMode.bypass;

  /// 高级设置：mux 手动开关、DNS 细项、自定义规则、本地端口。
  bool muxEnabled = true;
  bool fakeIpEnabled = true;
  bool dohEnabled = true;
  bool ipv6Enabled = false;
  List<CustomRule> customRules = [];
  LocalPortConfig ports = const LocalPortConfig();

  ConfigOptions get configOptions => ConfigOptions(
    muxEnabled: muxEnabled,
    fakeIpEnabled: fakeIpEnabled,
    dohEnabled: dohEnabled,
    ipv6Enabled: ipv6Enabled,
    customRules: customRules,
    ports: ports,
  );

  void setRouteMode(RouteMode mode) {
    routeMode = mode;
    _save();
    notifyListeners();
  }

  void setMuxEnabled(bool value) {
    muxEnabled = value;
    addLog('mux 手动开关${value ? '开启' : '关闭'}');
    notifyListeners();
  }

  void setFakeIpEnabled(bool value) {
    fakeIpEnabled = value;
    addLog('Fake-IP ${value ? '开启' : '关闭'}');
    notifyListeners();
  }

  void setDohEnabled(bool value) {
    dohEnabled = value;
    addLog('DoH ${value ? '开启' : '关闭（明文 DNS）'}');
    notifyListeners();
  }

  void setIpv6Enabled(bool value) {
    ipv6Enabled = value;
    addLog('IPv6 解析${value ? '开启' : '关闭'}');
    notifyListeners();
  }

  void setPorts(LocalPortConfig value) {
    value.validate();
    ports = value;
    addLog(
      '本地端口改为 SOCKS ${value.socks}、DNS ${value.localDns}、侧车 ${value.singBoxSidecar}、统计 ${value.statsApi}',
    );
    notifyListeners();
  }

  void upsertCustomRule(CustomRule rule) {
    final normalized = rule.copyWith(
      value: CustomRule.validateValue(rule.type, rule.value),
    );
    final exists = customRules.any((r) => r.id == rule.id);
    customRules = exists
        ? [
            for (final r in customRules)
              if (r.id == rule.id) normalized else r,
          ]
        : [...customRules, normalized];
    addLog('${exists ? '编辑' : '新增'}自定义规则 ${normalized.value}');
    notifyListeners();
  }

  void deleteCustomRule(String id) {
    customRules = customRules.where((r) => r.id != id).toList();
    _save();
    notifyListeners();
  }

  void setCustomRuleEnabled(String id, bool enabled) {
    customRules = [
      for (final r in customRules)
        if (r.id == id) r.copyWith(enabled: enabled) else r,
    ];
    _save();
    notifyListeners();
  }

  /// 应用日志（脱敏后导出；保留最近 7 天，资料包口径）。
  List<String> logLines = [];

  static List<String> pruneLogs(List<String> lines, DateTime now) {
    final cutoff = now.subtract(const Duration(days: 7));
    return lines.where((line) {
      final stamp = line.split(' ').first;
      final at = DateTime.tryParse(stamp);
      // 无时间戳的旧行保留，不误删；有戳且超 7 天删。
      return at == null || !at.isBefore(cutoff);
    }).toList();
  }

  void addLog(String message) {
    final now = DateTime.now();
    logLines = pruneLogs([
      ...logLines,
      '${now.toIso8601String()} $message',
    ], now);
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

  ProxyChain? get selectedChain {
    for (final chain in chains) {
      if (chain.id == selectedChainId) return chain;
    }
    return null;
  }

  NodeProfile? get selectedNode {
    for (final node in nodes) {
      if (node.id == selectedNodeId) return node;
    }
    return null;
  }

  void selectNode(String? nodeId) {
    selectedNodeId = nodeId;
    _save();
    notifyListeners();
  }

  void clearLogs() {
    logLines = [];
    _save();
    notifyListeners();
  }

  void selectChain(String? chainId) {
    selectedChainId = chainId;
    _save();
    notifyListeners();
  }

  /// 新建或更新链路并落库。成员为空明确报错，不存空链。
  void upsertChain(ProxyChain chain) {
    if (chain.name.trim().isEmpty) {
      throw const FormatException('链路名称不能为空');
    }
    if (chain.memberIds.isEmpty) {
      throw FormatException('链路「${chain.name}」成员为空，至少选一跳');
    }
    final exists = chains.any((c) => c.id == chain.id);
    chains = exists
        ? [
            for (final c in chains)
              if (c.id == chain.id) chain else c,
          ]
        : [...chains, chain];
    addLog(
      '${exists ? '更新' : '新建'}链路「${chain.name}」${chain.memberIds.length} 跳',
    );
    notifyListeners();
  }

  /// 克隆链路（新 id、名称加副本），返回克隆体。
  ProxyChain cloneChain(String chainId) {
    final source = chains.firstWhere(
      (c) => c.id == chainId,
      orElse: () => throw FormatException('找不到链路 $chainId'),
    );
    final copy = source.clone(
      newId: 'chain-${DateTime.now().microsecondsSinceEpoch}',
    );
    chains = [...chains, copy];
    addLog('克隆链路「${source.name}」');
    notifyListeners();
    return copy;
  }

  void deleteChain(String chainId) {
    final removed = chains.where((c) => c.id == chainId).toList();
    chains = chains.where((c) => c.id != chainId).toList();
    if (selectedChainId == chainId) selectedChainId = null;
    addLog('删除链路${removed.isEmpty ? '' : '「${removed.first.name}」'}');
    notifyListeners();
  }

  /// 链路成员校验：逐跳指明失效位置，不静默少跳。
  /// 返回错误清单，空表示可连接生成。
  List<String> chainErrors(ProxyChain chain) {
    final byId = {for (final n in nodes) n.id: n};
    final errors = <String>[];
    if (chain.memberIds.isEmpty) {
      errors.add('链路「${chain.name}」成员为空');
    }
    for (var i = 0; i < chain.memberIds.length; i++) {
      if (!byId.containsKey(chain.memberIds[i])) {
        errors.add(
          '链路「${chain.name}」第 ${i + 1} 跳成员失效：'
          '找不到节点 ${chain.memberIds[i]}',
        );
      }
    }
    return errors;
  }

  /// 解析选中链路成员（跳序即成员顺序）；失效抛错指明哪一跳。
  List<NodeProfile> resolveSelectedChainMembers() {
    final chain = selectedChain;
    if (chain == null) throw const FormatException('尚未选择链路');
    final errors = chainErrors(chain);
    if (errors.isNotEmpty) throw FormatException(errors.join('；'));
    final byId = {for (final n in nodes) n.id: n};
    return [for (final id in chain.memberIds) byId[id]!];
  }

  /// 记录节点延迟实测（测速按钮结果），null 表示不可达。
  void recordNodeLatencies(Map<String, int?> results) {
    nodeLatencyMs = {...nodeLatencyMs, ...results};
    notifyListeners();
  }

  /// 备份导出 JSON（含订阅地址与节点凭据，属敏感文件，导出须警告）。
  String exportBackupJson() => jsonEncode({
    'app': 'HopStar',
    'version': '0.2.0',
    'exportedAt': DateTime.now().toIso8601String(),
    'brightness': brightness == Brightness.light ? 'light' : 'dark',
    'accentName': accentName,
    'languageCode': languageCode,
    'diagnosticLogEnabled': diagnosticLogEnabled,
    'autoProbeEnabled': autoProbeEnabled,
    'antiLeakEnabled': antiLeakEnabled,
    'routeMode': routeMode.name,
    'muxEnabled': muxEnabled,
    'fakeIpEnabled': fakeIpEnabled,
    'dohEnabled': dohEnabled,
    'ipv6Enabled': ipv6Enabled,
    'customRules': [for (final r in customRules) r.toJson()],
    'ports': ports.toJson(),
    'subscriptions': [for (final s in subscriptions) s.toJson()],
    'nodes': [for (final n in nodes) n.toJson()],
    'chains': [for (final c in chains) c.toJson()],
    'selectedChainId': selectedChainId,
    'selectedNodeId': selectedNodeId,
    'exitLatencyUrl': exitLatencyUrl,
    'dailyTrafficDate': dailyTrafficDate,
    'dailyUplinkBytes': dailyUplinkBytes,
    'dailyDownlinkBytes': dailyDownlinkBytes,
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
    _restoreSettings(json);
    selectedChainId = json['selectedChainId'] as String?;
    selectedNodeId = json['selectedNodeId'] as String?;
    exitLatencyUrl =
        (json['exitLatencyUrl'] as String?) ?? defaultExitLatencyUrl;
    dailyTrafficDate = (json['dailyTrafficDate'] as String?) ?? '';
    dailyUplinkBytes = (json['dailyUplinkBytes'] as num?)?.toInt() ?? 0;
    dailyDownlinkBytes = (json['dailyDownlinkBytes'] as num?)?.toInt() ?? 0;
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

  void _restoreSettings(Map<String, Object?> json) {
    final lang = json['languageCode'] as String?;
    if (lang != null && l10n.isSupportedLanguage(lang)) languageCode = lang;
    diagnosticLogEnabled = json['diagnosticLogEnabled'] == true;
    autoProbeEnabled = json['autoProbeEnabled'] != false;
    routeMode = RouteMode.values.firstWhere(
      (m) => m.name == json['routeMode'],
      orElse: () => RouteMode.bypass,
    );
    muxEnabled = json['muxEnabled'] != false;
    fakeIpEnabled = json['fakeIpEnabled'] != false;
    dohEnabled = json['dohEnabled'] != false;
    ipv6Enabled = json['ipv6Enabled'] == true;
    customRules = ((json['customRules'] as List?) ?? const [])
        .map((e) => CustomRule.fromJson((e as Map).cast<String, Object?>()))
        .toList();
    final restoredPorts = LocalPortConfig.fromJson(
      (json['ports'] as Map?)?.cast<String, Object?>(),
    );
    try {
      restoredPorts.validate();
      ports = restoredPorts;
    } on ConfigException {
      ports = const LocalPortConfig();
    }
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
      _restoreSettings(json);
      selectedChainId = json['selectedChainId'] as String?;
      selectedNodeId = json['selectedNodeId'] as String?;
      exitLatencyUrl =
          (json['exitLatencyUrl'] as String?) ?? defaultExitLatencyUrl;
      dailyTrafficDate = (json['dailyTrafficDate'] as String?) ?? '';
      dailyUplinkBytes = (json['dailyUplinkBytes'] as num?)?.toInt() ?? 0;
      dailyDownlinkBytes = (json['dailyDownlinkBytes'] as num?)?.toInt() ?? 0;
      dohCache = DohCache(
        ((json['dohCache'] as Map?) ?? const {}).map(
          (k, v) => MapEntry('$k', '$v'),
        ),
      );
      logLines = pruneLogs(
        ((json['logLines'] as List?) ?? const []).map((e) => '$e').toList(),
        DateTime.now(),
      );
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
          'languageCode': languageCode,
          'diagnosticLogEnabled': diagnosticLogEnabled,
          'autoProbeEnabled': autoProbeEnabled,
          'subscriptions': [for (final s in subscriptions) s.toJson()],
          'nodes': [for (final n in nodes) n.toJson()],
          'chains': [for (final c in chains) c.toJson()],
          'antiLeakEnabled': antiLeakEnabled,
          'routeMode': routeMode.name,
          'muxEnabled': muxEnabled,
          'fakeIpEnabled': fakeIpEnabled,
          'dohEnabled': dohEnabled,
          'ipv6Enabled': ipv6Enabled,
          'customRules': [for (final r in customRules) r.toJson()],
          'ports': ports.toJson(),
          'selectedChainId': selectedChainId,
          'selectedNodeId': selectedNodeId,
          'exitLatencyUrl': exitLatencyUrl,
          'dailyTrafficDate': dailyTrafficDate,
          'dailyUplinkBytes': dailyUplinkBytes,
          'dailyDownlinkBytes': dailyDownlinkBytes,
          'dohCache': dohCache.entries,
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
