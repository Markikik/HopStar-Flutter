import 'package:flutter/material.dart';

import '../models/demo_data.dart';
import '../theme/hop_theme.dart';

/// 服务器页切片：搜索、分组筛选、节点行、选中态（脱敏假数据）。
class ServersPage extends StatefulWidget {
  const ServersPage({super.key});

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
              Text('服务器', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(width: 12),
              const Chip(label: Text('演示数据')),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            decoration: const InputDecoration(
              hintText: '搜索节点名称或协议',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (value) => setState(() => _query = value.trim()),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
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
                : ListView.separated(
                    itemCount: nodes.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final node = nodes[index];
                      final selected = node.id == _selectedId;
                      return Card(
                        child: ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              HopLayout.cardRadius,
                            ),
                          ),
                          leading: Icon(
                            selected
                                ? Icons.check_circle
                                : Icons.circle_outlined,
                            color: selected
                                ? HopColors.accent
                                : HopColors.textMuted,
                          ),
                          title: Text(node.name),
                          subtitle: Text('${node.group} · ${node.protocol}'),
                          trailing: Text(
                            node.demoLatencyMs == null
                                ? '未知'
                                : '${node.demoLatencyMs} ms（演示）',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          onTap: () => setState(() => _selectedId = node.id),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
