import 'package:flutter/material.dart';

import '../models/demo_data.dart';
import '../theme/hop_theme.dart';
import '../widgets/badges.dart';

/// 服务器页切片（资料包对齐清单）：分组、搜索、节点两列网格、
/// 协议徽标、延迟标签、选中态、右键菜单、测速按钮显示数量。
/// 筛选排序/多选导出/节点编辑等待截图与数据层接入，不放假入口；
/// 未接入动作明确提示，不假装可用。
class ServersPage extends StatefulWidget {
  const ServersPage({super.key, this.searchFocusNode});

  final FocusNode? searchFocusNode;

  @override
  State<ServersPage> createState() => _ServersPageState();
}

class _ServersPageState extends State<ServersPage> {
  String _query = '';
  String _group = demoGroups.first;
  String? _selectedId = demoNodes.first.id;

  List<DemoNode> get _visible => demoNodes.where((node) {
    final inGroup = _group == demoGroups.first || node.group == _group;
    final inQuery =
        _query.isEmpty ||
        node.name.contains(_query) ||
        node.protocol.toLowerCase().contains(_query.toLowerCase());
    return inGroup && inQuery;
  }).toList();

  void _notReady(String action) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$action 待核心与数据层接入，当前为演示切片')));
  }

  Future<void> _contextMenu(DemoNode node, Offset position) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        position & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: const [
        PopupMenuItem(value: 'copy', child: Text('复制到自定义节点')),
        PopupMenuItem(value: 'edit', child: Text('编辑节点')),
        PopupMenuItem(value: 'export', child: Text('导出')),
      ],
    );
    if (selected != null && mounted) {
      _notReady(switch (selected) {
        'copy' => '复制到自定义节点',
        'edit' => '编辑节点',
        _ => '导出',
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final nodes = _visible;
    return Padding(
      padding: const EdgeInsets.all(HopLayout.pagePadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('服务器', style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(width: 12),
              const Chip(label: Text('演示数据')),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: () => _notReady('测速'),
                icon: const Icon(Icons.speed, size: 18),
                label: Text('测速（${nodes.length}）'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            focusNode: widget.searchFocusNode,
            decoration: const InputDecoration(
              hintText: '搜索节点名称或协议',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (value) => setState(() => _query = value.trim()),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: HopLayout.tagGap,
            children: [
              for (final group in demoGroups)
                ChoiceChip(
                  label: Text(group),
                  selected: _group == group,
                  onSelected: (_) => setState(() => _group = group),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: nodes.isEmpty
                ? Center(
                    child: Text(
                      '没有符合条件的节点',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      // 服务器两列网格，单卡不拉宽。
                      final columns = constraints.maxWidth >= 720 ? 2 : 1;
                      return GridView.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          crossAxisSpacing: HopLayout.cardGap,
                          mainAxisSpacing: HopLayout.cardGap,
                          mainAxisExtent: 92,
                        ),
                        itemCount: nodes.length,
                        itemBuilder: (context, index) =>
                            _nodeCard(context, nodes[index]),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _nodeCard(BuildContext context, DemoNode node) {
    final selected = node.id == _selectedId;
    return GestureDetector(
      onSecondaryTapDown: (details) =>
          _contextMenu(node, details.globalPosition),
      child: Material(
        color: selected
            ? HopColors.accent.withValues(alpha: 0.18)
            : HopColors.surface,
        borderRadius: BorderRadius.circular(HopLayout.radiusNodeCard),
        child: InkWell(
          borderRadius: BorderRadius.circular(HopLayout.radiusNodeCard),
          hoverColor: HopColors.surface2,
          onTap: () => setState(() => _selectedId = node.id),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(HopLayout.radiusNodeCard),
              border: Border.all(color: HopColors.divider),
            ),
            padding: const EdgeInsets.all(HopLayout.cardPadding),
            child: Row(
              children: [
                // 国旗块 38 圆角 12；演示数据无地区信息，用地球图标占位，
                // 真实国旗待数据口径与截图确认。
                Container(
                  width: HopLayout.flagBlock,
                  height: HopLayout.flagBlock,
                  decoration: BoxDecoration(
                    color: HopColors.surface3,
                    borderRadius: BorderRadius.circular(HopLayout.flagRadius),
                  ),
                  child: const Icon(
                    Icons.public,
                    size: 20,
                    color: HopColors.textSecondary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        node.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          ProtocolBadge(protocol: node.protocol),
                          const SizedBox(width: HopLayout.tagGap),
                          Text(
                            node.group,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                LatencyLabel(ms: node.demoLatencyMs),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
