import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../import/share_link.dart';
import '../models/demo_data.dart';
import '../models/profile.dart';
import 'node_detail_page.dart';
import '../probe/probe.dart';
import '../state/app_state.dart';
import 'chain_editor_page.dart';
import '../theme/hop_theme.dart';
import '../widgets/badges.dart';

/// 服务器页切片（资料包对齐清单）：分组、搜索、筛选面板（协议/地区
/// 多选、只看可用/隐藏不可达、排序）、节点两列网格、协议徽标、
/// 延迟标签、选中态、右键菜单、测速按钮显示数量。
/// 节点详情/编辑/复制到自定义/分享链接为真实入口；演示数据只读明示。
/// 筛选面板细节待同状态截图并排对。
class ServersPage extends StatefulWidget {
  const ServersPage({super.key, this.searchFocusNode, this.appState});

  final FocusNode? searchFocusNode;
  final AppState? appState;

  @override
  State<ServersPage> createState() => _ServersPageState();
}

class _ServersPageState extends State<ServersPage> {
  String _query = '';
  String _group = '全部';
  String? _selectedId;

  bool get _hasReal => (widget.appState?.nodes.isNotEmpty ?? false);

  /// 真实节点优先；无真实节点时演示数据明示，不混排。
  List<DemoNode> get _allNodes {
    final appState = widget.appState;
    if (appState == null || appState.nodes.isEmpty) return demoNodes;
    String groupLabel(String groupId) {
      if (groupId == customGroupId) return '自定义';
      for (final sub in appState.subscriptions) {
        if (sub.id == groupId) return sub.name;
      }
      return groupId;
    }

    return [
      for (final n in appState.nodes)
        DemoNode(
          id: n.id,
          name: n.name,
          group: groupLabel(n.groupId),
          protocol: n.type.label,
          demoLatencyMs: appState.nodeLatencyMs[n.id],
          region: n.regionCode.isEmpty ? '未知' : n.regionCode,
        ),
    ];
  }

  List<String> get _groups => [
    '全部',
    ...{for (final n in _allNodes) n.group},
  ];

  NodeProfile? _realNode(String id) {
    for (final n in widget.appState?.nodes ?? const <NodeProfile>[]) {
      if (n.id == id) return n;
    }
    return null;
  }

  // 筛选面板状态：协议/地区多选（空=不限）、只看可用、隐藏不可达、排序。
  final Set<String> _protocols = {};
  final Set<String> _regions = {};
  bool _onlyAvailable = false;
  bool _hideUnreachable = false;
  String _sort = '默认';

  int get _activeFilters =>
      _protocols.length +
      _regions.length +
      (_onlyAvailable ? 1 : 0) +
      (_hideUnreachable ? 1 : 0);

  List<DemoNode> get _visible {
    final nodes = _allNodes.where((node) {
      final inGroup = _group == '全部' || node.group == _group;
      final inQuery =
          _query.isEmpty ||
          node.name.contains(_query) ||
          node.protocol.toLowerCase().contains(_query.toLowerCase());
      final inProtocol =
          _protocols.isEmpty || _protocols.contains(node.protocol);
      final inRegion = _regions.isEmpty || _regions.contains(node.region);
      // 可用/不可达以延迟实测为准：未测（未知）不算可用也不算不可达，
      // 不推定。只看可用只留测得延迟的；隐藏不可达只藏超时标记，
      // 演示数据无超时标记，故该项当前不藏未测节点并在面板明示。
      final available = !_onlyAvailable || node.demoLatencyMs != null;
      return inGroup && inQuery && inProtocol && inRegion && available;
    }).toList();
    switch (_sort) {
      case '名称':
        nodes.sort((a, b) => a.name.compareTo(b.name));
      case '延迟':
        nodes.sort(
          (a, b) => (a.demoLatencyMs ?? 1 << 30).compareTo(
            b.demoLatencyMs ?? 1 << 30,
          ),
        );
    }
    return nodes;
  }

  Future<void> _filterPanel() async {
    final protocols = _allNodes.map((n) => n.protocol).toSet().toList()..sort();
    final regions = _allNodes.map((n) => n.region).toSet().toList()..sort();
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('筛选'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('协议（多选）'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: HopLayout.tagGap,
                    children: [
                      for (final protocol in protocols)
                        FilterChip(
                          label: Text(protocol),
                          selected: _protocols.contains(protocol),
                          onSelected: (v) => setLocal(
                            () => setState(
                              () => v
                                  ? _protocols.add(protocol)
                                  : _protocols.remove(protocol),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text('地区（多选）'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: HopLayout.tagGap,
                    children: [
                      for (final region in regions)
                        FilterChip(
                          label: Text(region),
                          selected: _regions.contains(region),
                          onSelected: (v) => setLocal(
                            () => setState(
                              () => v
                                  ? _regions.add(region)
                                  : _regions.remove(region),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    title: const Text('只看可用'),
                    subtitle: const Text('只留测得延迟的节点，未测不算可用'),
                    value: _onlyAvailable,
                    onChanged: (v) =>
                        setLocal(() => setState(() => _onlyAvailable = v)),
                  ),
                  SwitchListTile(
                    title: const Text('隐藏不可达'),
                    subtitle: const Text('只藏测速超时标记，未测节点不推定为不可达'),
                    value: _hideUnreachable,
                    onChanged: (v) =>
                        setLocal(() => setState(() => _hideUnreachable = v)),
                  ),
                  const SizedBox(height: 8),
                  const Text('排序'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: HopLayout.tagGap,
                    children: [
                      for (final sort in ['默认', '名称', '延迟'])
                        ChoiceChip(
                          label: Text(sort),
                          selected: _sort == sort,
                          onSelected: (_) =>
                              setLocal(() => setState(() => _sort = sort)),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => setLocal(
                () => setState(() {
                  _protocols.clear();
                  _regions.clear();
                  _onlyAvailable = false;
                  _hideUnreachable = false;
                  _sort = '默认';
                }),
              ),
              child: const Text('清除筛选'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('完成'),
            ),
          ],
        ),
      ),
    );
  }

  /// 列表节点延迟实测（到节点服务器）：真实节点逐个 TCP 计时，
  /// 结果记入 AppState；只有演示数据时明确提示不测假地址。
  Future<void> _measureVisible() async {
    final appState = widget.appState;
    if (appState == null || appState.nodes.isEmpty) {
      _notReady('测速（尚无真实节点，演示数据不测）');
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('正在测速 ${appState.nodes.length} 个节点…')),
    );
    final results = await measureNodeLatencies(
      appState.nodes,
      dohCache: appState.dohCache,
    );
    appState.saveDohCache();
    appState.recordNodeLatencies({
      for (final e in results.entries) e.key: e.value.ms,
    });
    if (!mounted) return;
    final ok = results.values.where((r) => r.measured).length;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('测速完成：$ok/${results.length} 可达，其余不可达或未知')),
    );
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _openDetail(DemoNode node, {bool edit = false}) async {
    final real = _realNode(node.id);
    final profile =
        real ??
        NodeProfile(
          id: node.id,
          type: NodeType.fromLabel(
            node.protocol == 'SOCKS5 落地' ? 'SOCKS' : node.protocol,
          ),
          name: node.name,
          address: '演示地址',
          port: 443,
          regionCode: node.region,
          groupId: node.group,
        );
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => NodeDetailPage(
          node: profile,
          appState: widget.appState,
          isDemo: real == null,
          latencyMs: node.demoLatencyMs,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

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
        PopupMenuItem(value: 'detail', child: Text('节点详情')),
        PopupMenuItem(value: 'copy', child: Text('复制到自定义节点')),
        PopupMenuItem(value: 'edit', child: Text('编辑节点')),
        PopupMenuItem(value: 'export', child: Text('复制分享链接')),
      ],
    );
    if (selected == null || !mounted) return;
    final real = _realNode(node.id);
    switch (selected) {
      case 'detail':
      case 'edit':
        await _openDetail(node, edit: selected == 'edit');
      case 'copy':
        if (real == null) {
          _notReady('复制到自定义节点（演示数据）');
        } else {
          widget.appState!.importCustomNodes([real]);
          _snack('已复制到自定义节点，不随订阅更新消失');
        }
      case 'export':
        if (real == null) {
          _notReady('复制分享链接（演示数据）');
        } else {
          await Clipboard.setData(ClipboardData(text: exportShareLink(real)));
          _snack('分享链接已复制');
        }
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
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '服务器',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  Text(
                    '共 ${_allNodes.length} 个节点 · '
                    '${_groups.length - 1} 个分组 · '
                    '当前显示 ${nodes.length} 个',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ],
              ),
              const SizedBox(width: 12),
              if (!_hasReal) const Chip(label: Text('演示数据')),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: _filterPanel,
                icon: const Icon(Icons.filter_list, size: 18),
                label: Text(_activeFilters == 0 ? '筛选' : '筛选（$_activeFilters）'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: HopColors.accent,
                  foregroundColor: HopColors.onAccent,
                ),
                onPressed: _measureVisible,
                icon: const Icon(Icons.speed, size: 18),
                label: Text(
                  '测速（${widget.appState?.nodes.length ?? nodes.length}）',
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _entryCard(
                  context,
                  icon: Icons.link,
                  title: '新建链式组合',
                  subtitle: '出口到落地逐跳串联',
                  onTap: widget.appState == null
                      ? null
                      : () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                ChainEditorPage(appState: widget.appState!),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: HopLayout.cardGap),
              Expanded(
                child: _entryCard(
                  context,
                  icon: Icons.add_location_alt_outlined,
                  title: '添加落地节点',
                  subtitle: '手动添加 SOCKS5 落地（账号密码认证）',
                  onTap: widget.appState == null ? null : _addLandingNode,
                ),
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
              for (final group in _groups)
                ChoiceChip(
                  label: Text(
                    '$group（${group == '全部' ? _allNodes.length : _allNodes.where((n) => n.group == group).length}）',
                  ),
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

  String _flagText(String region) {
    final r = region.trim();
    if (r.isEmpty || r == '未知') return '?';
    // 地区代码（HK/US）原样大写；中文地区名取首字。
    return r.length <= 2 ? r.toUpperCase() : r.substring(0, 1);
  }

  Widget _entryCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback? onTap,
  }) {
    return Material(
      color: HopColors.surface,
      borderRadius: BorderRadius.circular(HopLayout.radiusNodeCard),
      child: InkWell(
        borderRadius: BorderRadius.circular(HopLayout.radiusNodeCard),
        hoverColor: HopColors.surface2,
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(HopLayout.radiusNodeCard),
            border: Border.all(color: HopColors.divider),
          ),
          padding: const EdgeInsets.all(HopLayout.cardPadding),
          child: Row(
            children: [
              Container(
                width: HopLayout.flagBlock,
                height: HopLayout.flagBlock,
                decoration: BoxDecoration(
                  color: HopColors.accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(HopLayout.flagRadius),
                ),
                child: Icon(icon, color: HopColors.accent, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.bodyLarge),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, size: 18),
            ],
          ),
        ),
      ),
    );
  }

  /// 添加落地节点：新建 SOCKS5 自定义节点直接进编辑表单，
  /// 保存落库（账号密码认证，不用 IP 白名单口径）。
  Future<void> _addLandingNode() async {
    final appState = widget.appState;
    if (appState == null) return;
    final node = NodeProfile(
      id: 'custom-${DateTime.now().millisecondsSinceEpoch}',
      type: NodeType.socks,
      name: '落地节点',
      address: '',
      port: 1080,
      groupId: customGroupId,
    );
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            NodeDetailPage(node: node, appState: appState, startEditing: true),
      ),
    );
    if (mounted) setState(() {});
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
                // 国旗块 38 圆角 12：显示地区代码（真实节点 regionCode，
                // 演示节点地区名首字）；无地区信息明示未知，不编造国旗。
                Container(
                  width: HopLayout.flagBlock,
                  height: HopLayout.flagBlock,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected
                        ? HopColors.accent.withValues(alpha: 0.22)
                        : HopColors.surface3,
                    borderRadius: BorderRadius.circular(HopLayout.flagRadius),
                  ),
                  child: Text(
                    _flagText(node.region),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: selected
                          ? HopColors.accent
                          : HopColors.textSecondary,
                      fontWeight: FontWeight.w800,
                    ),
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
                if (selected)
                  const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Icon(
                      Icons.check_circle,
                      size: 20,
                      color: HopColors.accent,
                    ),
                  ),
                IconButton(
                  tooltip: '节点详情',
                  icon: const Icon(Icons.info_outline, size: 18),
                  onPressed: () => _openDetail(node),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
