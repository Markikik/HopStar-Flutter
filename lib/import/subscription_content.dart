// 订阅内容解析：Clash YAML / base64 分享链接清单 / 明文分享链接清单
// 三种形态自动识别（资料包第 4 节）。解析失败逐条计数指明，
// 不静默丢弃；整份识别不了抛 FormatException。
import 'dart:convert';

import '../models/profile.dart';
import 'clash_yaml.dart';
import 'share_link.dart';

/// 订阅内容解析结果。
class SubscriptionContentResult {
  const SubscriptionContentResult({
    required this.nodes,
    required this.skipped,
    required this.format,
  });

  final List<NodeProfile> nodes;

  /// 跳过原因计数。
  final Map<String, int> skipped;

  /// 识别到的格式：clash-yaml / base64-links / plain-links。
  final String format;

  int get skippedTotal => skipped.values.fold(0, (a, b) => a + b);
}

SubscriptionContentResult parseSubscriptionContent(
  String body, {
  required String groupId,
}) {
  final text = body.trim();
  if (text.isEmpty) throw const FormatException('订阅内容为空');
  if (RegExp(r'(^|\n)\s*proxies\s*:').hasMatch(text)) {
    final result = parseClashYaml(text, groupId: groupId);
    return SubscriptionContentResult(
      nodes: result.nodes,
      skipped: result.skipped,
      format: 'clash-yaml',
    );
  }
  if (text.contains('://')) {
    return _parseLinks(text, groupId, 'plain-links');
  }
  // base64 清单：去空白后解码，解出分享链接清单再解析。
  final compact = text.replaceAll(RegExp(r'\s+'), '');
  try {
    var padded = compact.replaceAll('-', '+').replaceAll('_', '/');
    while (padded.length % 4 != 0) {
      padded += '=';
    }
    final decoded = utf8.decode(base64.decode(padded));
    if (decoded.contains('://')) {
      return _parseLinks(decoded, groupId, 'base64-links');
    }
    if (RegExp(r'(^|\n)\s*proxies\s*:').hasMatch(decoded)) {
      final result = parseClashYaml(decoded, groupId: groupId);
      return SubscriptionContentResult(
        nodes: result.nodes,
        skipped: result.skipped,
        format: 'clash-yaml',
      );
    }
  } catch (e) {
    if (e is FormatException && e.message.contains('proxies')) rethrow;
  }
  throw const FormatException('订阅内容格式未识别（非 Clash YAML、非分享链接清单）');
}

SubscriptionContentResult _parseLinks(
  String text,
  String groupId,
  String format,
) {
  final nodes = <NodeProfile>[];
  final skipped = <String, int>{};
  for (final line in text.split('\n')) {
    final link = line.trim();
    if (link.isEmpty) continue;
    try {
      nodes.add(parseShareLink(link, groupId: groupId));
    } on FormatException catch (e) {
      skipped[e.message] = (skipped[e.message] ?? 0) + 1;
    }
  }
  if (nodes.isEmpty && skipped.isEmpty) {
    throw const FormatException('订阅内容无可用节点行');
  }
  return SubscriptionContentResult(
    nodes: nodes,
    skipped: skipped,
    format: format,
  );
}

/// 手动/剪贴板/文件导入文本：同订阅内容识别，落固定自定义分组
/// （资料包：剪贴板/文件/手动/订阅导入落固定自定义分组）。
SubscriptionContentResult parseImportText(String text) =>
    parseSubscriptionContent(text, groupId: customGroupId);
