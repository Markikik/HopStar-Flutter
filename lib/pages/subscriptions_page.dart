import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../models/profile.dart';
import '../state/app_state.dart';
import '../theme/hop_theme.dart';

/// 订阅页（资料包口径）：增删改、启用停用、用量到期、更新。
/// 真实入口：清单持久化；更新真实拉取 Subscription-Userinfo 并展示用量。
/// 节点内容解析（分享链接/Clash YAML）尚未接入，更新时明示，
/// 不假装节点已导入；更新不删链式/自定义的口径在模型层已备。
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

  /// 真实更新：拉取订阅头用量。内容解析未接入，明示不假装导入节点。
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
        await response.drain<void>();
        if (response.statusCode != 200) {
          if (context.mounted) {
            _snack(context, '更新失败：HTTP ${response.statusCode}');
          }
          return;
        }
        if (userinfo != null) {
          final parsed = Subscription.fromUserinfo(
            id: sub.id,
            name: sub.name,
            url: sub.url,
            userinfo: userinfo,
            enabled: sub.enabled,
            updateIntervalHours: sub.updateIntervalHours,
          );
          appState.updateSubscription(parsed);
        }
        if (context.mounted) {
          _snack(
            context,
            userinfo == null
                ? '已拉取，但服务未返回用量信息；节点内容解析尚未接入'
                : '用量已更新；节点内容解析尚未接入，未导入节点',
          );
        }
      } finally {
        client.close(force: true);
      }
    } catch (e) {
      if (context.mounted) _snack(context, '更新失败：$e');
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
                          '暂无订阅。添加后可更新用量；节点内容解析尚未接入，'
                          '更新不会假装导入节点。',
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
                          return Card(
                            child: Padding(
                              padding: const EdgeInsets.all(
                                HopLayout.cardPadding,
                              ),
                              child: Row(
                                children: [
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
                                        const SizedBox(height: 4),
                                        Text(
                                          '用量 ${_bytes(used)} / ${_bytes(sub.totalBytes)}'
                                          ' · 到期 ${sub.expireAt == null ? '未知' : sub.expireAt!.toLocal().toString().split(' ').first}'
                                          ' · 定时 ${sub.updateIntervalHours == 0 ? '关' : '${sub.updateIntervalHours} 小时'}',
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
                                    tooltip: '更新',
                                    onPressed: sub.enabled
                                        ? () => _refresh(context, sub)
                                        : null,
                                    icon: const Icon(Icons.refresh),
                                  ),
                                  IconButton(
                                    tooltip: '编辑',
                                    onPressed: () => _edit(context, sub),
                                    icon: const Icon(Icons.edit_outlined),
                                  ),
                                  IconButton(
                                    tooltip: '删除',
                                    onPressed: () =>
                                        appState.removeSubscription(sub.id),
                                    icon: const Icon(Icons.delete_outline),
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
