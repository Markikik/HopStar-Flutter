import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import 'package:flutter/services.dart';

import '../import/subscription_content.dart';
import '../models/profile.dart';
import '../state/app_state.dart';
import '../theme/hop_theme.dart';

/// 订阅页（资料包口径）：增删改、启用停用、用量到期、更新、导入。
/// 更新真实拉取内容并解析落库（Clash YAML/base64/明文分享链接），
/// 只替换该订阅分组，自定义与链式组合保留，失效成员明确提示；
/// 跳过条目计数指明原因。导入落固定自定义分组。
class SubscriptionsPage extends StatelessWidget {
  const SubscriptionsPage({super.key, required this.appState});

  final AppState appState;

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
            ),
          );
        }
        final parsed = parseSubscriptionContent(body, groupId: sub.id);
        final missing = appState.applySubscriptionNodes(sub.id, parsed.nodes);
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

  /// 导入：剪贴板/手动粘贴，落固定自定义分组（资料包口径）。
  /// 文件导入待文件选择器口径【未核实】，本版明示用粘贴替代。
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
              hintText: '已尝试从剪贴板带入；文件导入暂用粘贴替代',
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
                children: [
                  Text('订阅', style: Theme.of(context).textTheme.headlineMedium),
                  const Spacer(),
                  OutlinedButton.icon(
                    onPressed: subs.where((s) => s.enabled).isEmpty
                        ? null
                        : () async {
                            // 并行更新已启用订阅（资料包：四路并行口径，
                            // 本版全并行，路数上限待基线对照）。
                            await Future.wait([
                              for (final s in subs.where((s) => s.enabled))
                                _refresh(context, s),
                            ]);
                          },
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('更新全部'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => _import(context),
                    icon: const Icon(Icons.content_paste, size: 18),
                    label: const Text('导入节点'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: () => _edit(context),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('添加订阅'),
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
                                          color: HopColors.accent.withValues(
                                            alpha: sub.enabled ? 0.18 : 0.08,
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
                                                color: HopColors.accent,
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
                                              '节点 $nodeCount 个 · '
                                              '到期 ${sub.expireAt == null ? '未知' : sub.expireAt!.toLocal().toString().split(' ').first} · '
                                              '定时 ${sub.updateIntervalHours == 0 ? '关' : '${sub.updateIntervalHours} 小时'}',
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall,
                                            ),
                                          ],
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
                                      valueColor: const AlwaysStoppedAnimation(
                                        HopColors.accent,
                                      ),
                                    ),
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
                                          label: const Text('更新'),
                                        ),
                                      ),
                                      const SizedBox(width: HopLayout.cardGap),
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          onPressed: () => _edit(context, sub),
                                          icon: const Icon(
                                            Icons.edit_outlined,
                                            size: 18,
                                          ),
                                          label: const Text('编辑'),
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
