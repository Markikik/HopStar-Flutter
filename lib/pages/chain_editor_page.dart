import 'package:flutter/material.dart';

import '../models/profile.dart';
import '../state/app_state.dart';
import '../theme/hop_theme.dart';
import '../widgets/badges.dart';

/// 链路编辑器（资料包链式组合口径）：可视化编辑
/// （本机→各跳→互联网）、增删排序、链路增删改克隆、
/// 成员失效明确报错指明哪一跳。细节待同状态截图并排对。
class ChainEditorPage extends StatefulWidget {
  const ChainEditorPage({super.key, required this.appState, this.editChainId});

  final AppState appState;

  /// 从服务器页链式卡进入时直接打开该链条编辑弹窗。
  final String? editChainId;

  @override
  State<ChainEditorPage> createState() => _ChainEditorPageState();
}

class _ChainEditorPageState extends State<ChainEditorPage> {
  AppState get appState => widget.appState;

  @override
  void initState() {
    super.initState();
    final editChainId = widget.editChainId;
    if (editChainId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final chain in appState.chains) {
          if (chain.id == editChainId && mounted) {
            _editChain(context, chain);
            break;
          }
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('链式组合')),
      body: ListenableBuilder(
        listenable: appState,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(HopLayout.pagePadding),
          children: [
            Row(
              children: [
                Text(
                  '链路（${appState.chains.length}）',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: appState.nodes.isEmpty
                      ? null
                      : () => _editChain(context, null),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('新建链路'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              appState.nodes.isEmpty
                  ? '还没有真实节点：先在订阅页导入订阅或分享链接，'
                        '再回来组链。演示节点不能组真实链路。'
                  : '成员顺序即跳序，第一跳在前、落地在最后；'
                        '选中链路后首页连接按链生成配置。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            if (appState.chains.isEmpty)
              const Center(child: Text('暂无链路'))
            else
              for (final chain in appState.chains)
                Padding(
                  padding: const EdgeInsets.only(bottom: HopLayout.cardGap),
                  child: _chainCard(context, chain),
                ),
          ],
        ),
      ),
    );
  }

  Widget _chainCard(BuildContext context, ProxyChain chain) {
    final byId = {for (final n in appState.nodes) n.id: n};
    final errors = appState.chainErrors(chain);
    final selected = appState.selectedChainId == chain.id;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  chain.name,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
              if (selected) const Chip(label: Text('当前链路')),
              IconButton(
                tooltip: '编辑',
                icon: const Icon(Icons.edit_outlined, size: 20),
                onPressed: () => _editChain(context, chain),
              ),
              IconButton(
                tooltip: '克隆',
                icon: const Icon(Icons.copy_outlined, size: 20),
                onPressed: () {
                  final copy = appState.cloneChain(chain.id);
                  _snack(context, '已克隆为「${copy.name}」');
                },
              ),
              IconButton(
                tooltip: '删除',
                icon: const Icon(Icons.delete_outline, size: 20),
                onPressed: () => _confirmDelete(context, chain),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // 可视化：本机 → 各跳 → 互联网。
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Chip(label: Text('本机')),
              for (var i = 0; i < chain.memberIds.length; i++) ...[
                const Icon(Icons.arrow_forward, size: 16),
                Chip(
                  label: Text(
                    byId[chain.memberIds[i]]?.name ?? '第 ${i + 1} 跳失效',
                  ),
                  backgroundColor: byId.containsKey(chain.memberIds[i])
                      ? null
                      : HopColors.red.withValues(alpha: 0.18),
                ),
              ],
              const Icon(Icons.arrow_forward, size: 16),
              const Chip(label: Text('互联网')),
            ],
          ),
          if (errors.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final error in errors)
              Text(
                error,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: HopColors.red),
              ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              OutlinedButton(
                onPressed: errors.isEmpty
                    ? () {
                        appState.selectChain(chain.id);
                        _snack(context, '已选中链路「${chain.name}」，回首页连接');
                      }
                    : null,
                child: const Text('选为当前链路'),
              ),
              if (selected)
                TextButton(
                  onPressed: () => appState.selectChain(null),
                  child: const Text('取消选中'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, ProxyChain chain) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('删除链路「${chain.name}」？'),
        content: const Text('只删链式组合，成员节点保留。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok == true) appState.deleteChain(chain.id);
  }

  Future<void> _editChain(BuildContext context, ProxyChain? existing) async {
    final saved = await showDialog<ProxyChain>(
      context: context,
      builder: (context) =>
          _ChainEditDialog(appState: appState, existing: existing),
    );
    if (saved == null || !context.mounted) return;
    try {
      appState.upsertChain(saved);
      _snack(context, '链路「${saved.name}」已保存');
    } on FormatException catch (e) {
      _snack(context, e.message);
    }
  }

  void _snack(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

/// 新建/编辑链路：名称 + 逐跳选节点、排序、增删。
class _ChainEditDialog extends StatefulWidget {
  const _ChainEditDialog({required this.appState, required this.existing});

  final AppState appState;
  final ProxyChain? existing;

  @override
  State<_ChainEditDialog> createState() => _ChainEditDialogState();
}

class _ChainEditDialogState extends State<_ChainEditDialog> {
  late final _nameController = TextEditingController(
    text: widget.existing?.name ?? '',
  );
  late final List<String> _memberIds = List.of(
    widget.existing?.memberIds ?? const [],
  );
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  NodeProfile? _node(String id) {
    for (final node in widget.appState.nodes) {
      if (node.id == id) return node;
    }
    return null;
  }

  Future<void> _addHop() async {
    final picked = await showDialog<NodeProfile>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('选择第几跳节点'),
        children: [
          for (final node in widget.appState.nodes)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, node),
              child: Row(
                children: [
                  ProtocolBadge(protocol: node.type.label),
                  const SizedBox(width: 8),
                  Expanded(child: Text(node.name)),
                  Text(
                    node.groupId == customGroupId ? '自定义' : '订阅',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    if (picked != null) setState(() => _memberIds.add(picked.id));
  }

  void _save() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '链路名称不能为空');
      return;
    }
    if (_memberIds.isEmpty) {
      setState(() => _error = '至少选一跳节点');
      return;
    }
    Navigator.pop(
      context,
      ProxyChain(
        id:
            widget.existing?.id ??
            'chain-${DateTime.now().microsecondsSinceEpoch}',
        name: name,
        memberIds: List.of(_memberIds),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? '新建链路' : '编辑链路'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _nameController,
                decoration: const InputDecoration(labelText: '链路名称'),
              ),
              const SizedBox(height: 16),
              const Text('跳序（本机 → 各跳 → 互联网，落地在最后）'),
              const SizedBox(height: 8),
              if (_memberIds.isEmpty)
                const Text('尚未添加节点')
              else
                for (var i = 0; i < _memberIds.length; i++)
                  ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      radius: 14,
                      child: Text(
                        '${i + 1}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    title: Text(_node(_memberIds[i])?.name ?? '成员失效（节点已不存在）'),
                    subtitle: Text(
                      _node(_memberIds[i])?.type.label ?? _memberIds[i],
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: '上移',
                          icon: const Icon(Icons.arrow_upward, size: 18),
                          onPressed: i == 0
                              ? null
                              : () => setState(() {
                                  final id = _memberIds.removeAt(i);
                                  _memberIds.insert(i - 1, id);
                                }),
                        ),
                        IconButton(
                          tooltip: '下移',
                          icon: const Icon(Icons.arrow_downward, size: 18),
                          onPressed: i == _memberIds.length - 1
                              ? null
                              : () => setState(() {
                                  final id = _memberIds.removeAt(i);
                                  _memberIds.insert(i + 1, id);
                                }),
                        ),
                        IconButton(
                          tooltip: '移除这一跳',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () =>
                              setState(() => _memberIds.removeAt(i)),
                        ),
                      ],
                    ),
                  ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _addHop,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('添加一跳'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: HopColors.red),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _save, child: const Text('保存')),
      ],
    );
  }
}
