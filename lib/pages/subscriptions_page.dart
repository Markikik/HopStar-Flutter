import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import 'package:flutter/services.dart';

import '../core/file_import.dart';
import '../import/subscription_content.dart';
import '../models/profile.dart';
import '../state/app_state.dart';
import '../theme/hop_theme.dart';

/// 订阅页（资料包口径）：增删改、启用停用、用量到期、更新、导入。
/// 更新真实拉取内容并解析落库（Clash YAML/base64/明文分享链接），
/// 只替换该订阅分组，自定义与链式组合保留，失效成员明确提示；
/// 跳过条目计数指明原因。导入落固定自定义分组。
class SubscriptionsPage extends StatelessWidget {
  const SubscriptionsPage({
    super.key,
    required this.appState,
    this.onViewNodes,
  });

  final AppState appState;

  /// 查看某订阅节点：主壳切到服务器页并切到该分组。
  final ValueChanged<Subscription>? onViewNodes;

  void _snack(BuildContext context, String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _edit(BuildContext context, [Subscription? existing]) async {
    final nameCtl = TextEditingController(text: existing?.name ?? '');
    final urlCtl = TextEditingController(text: existing?.url ?? '');
    final intervalCtl = TextEditingController(
      text: '${existing?.updateIntervalHours ?? 0}',
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(existing == null ? '添加订阅' : '编辑订阅'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtl,
                decoration: const InputDecoration(labelText: '名称'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: urlCtl,
                decoration: const InputDecoration(labelText: '订阅地址（https）'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: intervalCtl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '定时更新间隔（小时，0 不定时）',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final name = nameCtl.text.trim();
    final url = urlCtl.text.trim();
    final uri = Uri.tryParse(url);
    if (name.isEmpty || uri == null || uri.scheme != 'https') {
      _snack(context, '名称不能为空，订阅地址须为 https 链接，未保存');
      return;
    }
    final interval = int.tryParse(intervalCtl.text.trim()) ?? 0;
    if (existing == null) {
      appState.addSubscription(
        Subscription(
          id: 'sub-${DateTime.now().millisecondsSinceEpoch}',
          name: name,
          url: url,
          updateIntervalHours: interval,
        ),
      );
    } else {
      appState.updateSubscription(
        existing.copyWith(name: name, url: url, updateIntervalHours: interval),
      );
    }
  }

  /// 真实更新：拉取内容解析落库 + 用量头。保链路：只替换本订阅
  /// 分组，失效成员弹窗/提示指明，不静默少跳。
  Future<void> _refresh(BuildContext context, Subscription sub) async {
    _snack(context, '正在更新「${sub.name}」…');
    try {
      final client = HttpClient();
      try {
        final request = await client.getUrl(Uri.parse(sub.url));
        // 内容与用量请求 UA 分开（资料包口径）；用户 UA 优先待设置项。
        request.headers.set(HttpHeaders.userAgentHeader, 'HopStar/0.1.0');
        final response = await request.close();
        final userinfo = response.headers.value('subscription-userinfo');
        final body = await response.transform(utf8.decoder).join();
        if (response.statusCode != 200) {
          if (context.mounted) {
            _snack(context, '更新失败：HTTP ${response.statusCode}');
          }
          return;
        }
        if (userinfo != null) {
          appState.updateSubscription(
            Subscription.fromUserinfo(
              id: sub.id,
              name: sub.name,
              url: sub.url,
              userinfo: userinfo,
              enabled: sub.enabled,
              updateIntervalHours: sub.updateIntervalHours,
              lastUpdatedAt: sub.lastUpdatedAt,
            ),
          );
        }
        final parsed = parseSubscriptionContent(body, groupId: sub.id);
        final missing = appState.applySubscriptionNodes(sub.id, parsed.nodes);
        final current = appState.subscriptions.firstWhere(
          (e) => e.id == sub.id,
          orElse: () => sub,
        );
        appState.updateSubscription(
          current.copyWith(lastUpdatedAt: DateTime.now()),
        );
        if (!context.mounted) return;
        final skippedText = parsed.skippedTotal == 0
            ? ''
            : '，跳过 ${parsed.skippedTotal} 条（${parsed.skipped.entries.map((e) => '${e.key}×${e.value}').join('、')}）';
        _snack(
          context,
          '「${sub.name}」已更新 ${parsed.nodes.length} 个节点$skippedText',
        );
        if (missing.isNotEmpty) {
          await showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('链路成员失效'),
              content: Text(
                '更新后以下链路成员已不存在，链路组合本身未删除，'
                '连接时会明确报错：\n${missing.join('、')}',
              ),
              actions: [
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('知道了'),
                ),
              ],
            ),
          );
        }
      } finally {
        client.close(force: true);
      }
    } catch (e) {
      if (context.mounted) _snack(context, '更新失败：$e');
    }
  }

  /// 导入：文件选择器/剪贴板/手动粘贴，落固定自定义分组。
  Future<void> _import(BuildContext context) async {
    final ctl = TextEditingController();
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    if (clipboard?.text != null && clipboard!.text!.contains('://')) {
      ctl.text = clipboard.text!;
    }
    if (!context.mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('导入节点到自定义分组'),
        content: SizedBox(
          width: 520,
          child: TextField(
            controller: ctl,
            maxLines: 8,
            decoration: const InputDecoration(
              labelText: '分享链接 / Clash YAML / base64 清单',
              hintText: '已尝试从剪贴板带入；也可点导入按钮旁的文件图标选文件',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      final parsed = parseImportText(ctl.text);
      appState.importCustomNodes(parsed.nodes);
      _snack(
        context,
        '已导入 ${parsed.nodes.length} 个节点到自定义分组'
        '${parsed.skippedTotal == 0 ? '' : '，跳过 ${parsed.skippedTotal} 条'}',
      );
    } catch (e) {
      _snack(context, '导入失败：$e');
    }
  }

  Future<void> _importFromFile(BuildContext context) async {
    try {
      final picked = await pickTextFile(
        dialogTitle: '选择节点文件（分享链接/YAML/base64）',
      );
      if (picked == null || !context.mounted) return;
      final parsed = parseImportText(picked.text);
      appState.importCustomNodes(parsed.nodes);
      _snack(
        context,
        '已从 ${picked.name} 导入 ${parsed.nodes.length} 个节点到自定义分组'
        '${parsed.skippedTotal == 0 ? '' : '，跳过 ${parsed.skippedTotal} 条'}',
      );
    } catch (e) {
      if (context.mounted) _snack(context, '文件导入失败：$e');
    }
  }

  String _bytes(int? value) {
    if (value == null) return '未知';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var v = value.toDouble();
    var i = 0;
    while (v >= 1024 && i < units.length - 1) {
      v /= 1024;
      i++;
    }
    return '${v.toStringAsFixed(v >= 100 ? 0 : 1)} ${units[i]}';
  }

  String _maskedUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return '***';
    return '${uri.scheme}://${uri.host}/***';
  }

  String _dateText(DateTime? value) =>
      value == null ? '未知' : value.toLocal().toString().split(' ').first;

  Future<void> _viewNodes(BuildContext context, Subscription sub) async {
    if (onViewNodes != null) {
      onViewNodes!(sub);
      return;
    }
    final nodes = appState.nodes.where((n) => n.groupId == sub.id).toList();
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('「${sub.name}」节点（${nodes.length}）'),
        content: SizedBox(
          width: 460,
          child: nodes.isEmpty
              ? const Text('暂无节点，更新订阅后再看。')
              : SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final node in nodes)
                        ListTile(
                          dense: true,
                          title: Text(node.name),
                          subtitle: Text(
                            '${node.type.label} · '
                            '${node.regionCode.isEmpty ? '地区未知' : node.regionCode}',
                          ),
                        ),
                    ],
                  ),
                ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final subs = appState.subscriptions;
        return Padding(
          padding: const EdgeInsets.all(HopLayout.pagePadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '订阅',
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        Text(
                          '节点按订阅分组，更新后自动同步到服务器列表',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ],
                    ),
                  ),
                  IconButton.outlined(
                    tooltip: '更新全部',
                    onPressed: subs.where((s) => s.enabled).isEmpty
                        ? null
                        : () async {
                            await Future.wait([
                              for (final s in subs.where((s) => s.enabled))
                                _refresh(context, s),
                            ]);
                          },
                    icon: const Icon(Icons.refresh, size: 19),
                  ),
                  const SizedBox(width: 8),
                  IconButton.outlined(
                    tooltip: '粘贴导入节点',
                    onPressed: () => _import(context),
                    icon: const Icon(Icons.content_paste, size: 19),
                  ),
                  const SizedBox(width: 8),
                  IconButton.outlined(
                    tooltip: '从文件导入节点',
                    onPressed: () => _importFromFile(context),
                    icon: const Icon(Icons.folder_open_outlined, size: 19),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: '添加订阅',
                    onPressed: () => _edit(context),
                    icon: const Icon(Icons.add, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Expanded(
                child: subs.isEmpty
                    ? Center(
                        child: Text(
                          '暂无订阅。添加后更新将解析节点内容落库；'
                          '也可先导入节点到自定义分组。',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      )
                    : ListView.separated(
                        itemCount: subs.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: HopLayout.cardGap),
                        itemBuilder: (context, index) {
                          final sub = subs[index];
                          final used =
                              (sub.uploadBytes ?? 0) + (sub.downloadBytes ?? 0);
                          final total = sub.totalBytes;
                          final ratio = (total == null || total <= 0)
                              ? null
                              : (used / total).clamp(0.0, 1.0);
                          final nodeCount = appState.nodes
                              .where((n) => n.groupId == sub.id)
                              .length;
                          return Card(
                            child: Padding(
                              padding: const EdgeInsets.all(
                                HopLayout.cardPadding,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      // 首字块：订阅名首字，层级标识。
                                      Container(
                                        width: HopLayout.flagBlock,
                                        height: HopLayout.flagBlock,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary
                                              .withValues(
                                                alpha: sub.enabled
                                                    ? 0.18
                                                    : 0.08,
                                              ),
                                          borderRadius: BorderRadius.circular(
                                            HopLayout.flagRadius,
                                          ),
                                        ),
                                        child: Text(
                                          sub.name.isEmpty
                                              ? '?'
                                              : sub.name.substring(0, 1),
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodyLarge
                                              ?.copyWith(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .primary,
                                                fontWeight: FontWeight.w800,
                                              ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              sub.name,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodyLarge,
                                            ),
                                            Text(
                                              _maskedUrl(sub.url),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall,
                                            ),
                                            const SizedBox(height: 4),
                                            Wrap(
                                              spacing: HopLayout.tagGap,
                                              children: [
                                                Chip(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  label: Text(
                                                    '节点 $nodeCount 个',
                                                  ),
                                                ),
                                                Chip(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  label: Text(
                                                    sub.enabled ? '已启用' : '已停用',
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: '编辑订阅',
                                        onPressed: () => _edit(context, sub),
                                        icon: const Icon(
                                          Icons.edit_outlined,
                                          size: 19,
                                        ),
                                      ),
                                      Switch(
                                        value: sub.enabled,
                                        onChanged: (v) =>
                                            appState.updateSubscription(
                                              sub.copyWith(enabled: v),
                                            ),
                                      ),
                                      IconButton(
                                        tooltip: '删除',
                                        onPressed: () {
                                          final missing = appState
                                              .removeSubscription(sub.id);
                                          if (missing.isNotEmpty) {
                                            _snack(
                                              context,
                                              '已删除订阅；链路成员失效：${missing.join('、')}',
                                            );
                                          }
                                        },
                                        icon: const Icon(Icons.delete_outline),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '用量 ${_bytes(used)} / ${_bytes(total)}'
                                          '${ratio == null ? '（总量未知）' : ' · ${(ratio * 100).toStringAsFixed(1)}%'}',
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  // 用量进度条：总量未知时不画假进度，
                                  // 只留轨道并在上方明示未知。
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(999),
                                    child: LinearProgressIndicator(
                                      value: ratio ?? 0,
                                      minHeight: 8,
                                      backgroundColor: HopColors.surface3,
                                      valueColor: AlwaysStoppedAnimation(
                                        Theme.of(context).colorScheme.primary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    '到期 ${_dateText(sub.expireAt)} · '
                                    '上次更新 ${sub.lastUpdatedAt == null ? '未更新' : _dateText(sub.lastUpdatedAt)} · '
                                    '定时 ${sub.updateIntervalHours == 0 ? '关' : '${sub.updateIntervalHours} 小时'}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: FilledButton.icon(
                                          onPressed: sub.enabled
                                              ? () => _refresh(context, sub)
                                              : null,
                                          icon: const Icon(
                                            Icons.refresh,
                                            size: 18,
                                          ),
                                          label: const Text('更新订阅'),
                                        ),
                                      ),
                                      const SizedBox(width: HopLayout.cardGap),
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          onPressed: () =>
                                              _viewNodes(context, sub),
                                          icon: const Icon(
                                            Icons.dns_outlined,
                                            size: 18,
                                          ),
                                          label: const Text('查看节点'),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// json 保留：订阅导出预留口径。
String subscriptionsExportJson(List<Subscription> subs) =>
    jsonEncode([for (final s in subs) s.toJson()]);
