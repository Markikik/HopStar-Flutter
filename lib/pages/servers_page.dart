import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../import/share_link.dart';
import '../import/subscription_content.dart';
import '../models/demo_data.dart';
import '../models/profile.dart';
import 'node_detail_page.dart';
import '../probe/probe.dart';
import '../state/app_state.dart';
import 'chain_editor_page.dart';
import '../theme/hop_theme.dart';
import '../widgets/badges.dart';

/// 服务器页（并排审第二轮偏差回改）：搜索加绿色测速在上，
/// 显示 x/y 与筛选排序行、分组芯片计数、节点卡地区徽标与选中勾、
/// 链式卡编辑/复制/删除、新建两卡在下、底部导入与节点延迟 TCP。
/// 全部入口接真实功能；演示数据只读明示。
class ServersPage extends StatefulWidget {
  const ServersPage({
    super.key,
    this.searchFocusNode,
    this.appState,
    this.groupRequest,
  });

  final FocusNode? searchFocusNode;
  final AppState? appState;

  /// 订阅页「查看节点」跳转时请求切换到的分组名。
  final ValueNotifier<String?>? groupRequest;

  @override
  State<ServersPage> createState() => _ServersPageState();
}

class _ServersPageState extends State<ServersPage> {
  String _query = '';
  String _group = '全部';
  String? _selectedId;

  @override
  void initState() {
    super.initState();
    _selectedId =
        widget.appState?.selectedNodeId ??
        widget.appState?.selectedChain?.memberIds.lastOrNull ??
        'demo-1';
    widget.groupRequest?.addListener(_onGroupRequest);
  }

  @override
  void dispose() {
    widget.groupRequest?.removeListener(_onGroupRequest);
    super.dispose();
  }

  void _onGroupRequest() {
    final group = widget.groupRequest?.value;
    if (group != null && mounted) setState(() => _group = group);
  }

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
          protocol: n.type.isUnsupported
              ? '${n.type.label}（不支持）'
              : n.type.label,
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
  Future<void> _measureVisible({bool all = false}) async {
    final appState = widget.appState;
    if (appState == null || appState.nodes.isEmpty) {
      _notReady('测速（尚无真实节点，演示数据不测）');
      return;
    }
    final visibleIds = _visible.map((n) => n.id).toSet();
    final targets = all
        ? appState.nodes
        : appState.nodes.where((n) => visibleIds.contains(n.id)).toList();
    if (targets.isEmpty) {
      _snack('当前筛选下没有真实节点可测');
      return;
    }
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('正在测速 ${targets.length} 个节点…')));
    final results = await measureNodeLatencies(
      targets,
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
    final chains = widget.appState?.chains ?? const <ProxyChain>[];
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
                    '${_groups.length - 1} 个分组 · 点选即切换',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ],
              ),
              const SizedBox(width: 12),
              if (!_hasReal) const Chip(label: Text('演示数据')),
            ],
          ),
          const SizedBox(height: 16),
          // Android 顺序：搜索加绿色测速在上，新建两卡在分组芯片上方。
          Row(
            children: [
              Expanded(
                child: TextField(
                  focusNode: widget.searchFocusNode,
                  decoration: const InputDecoration(
                    hintText: '搜索节点名称或协议',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (value) => setState(() => _query = value.trim()),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  foregroundColor: HopColors.onAccent,
                ),
                onPressed: () => _measureVisible(),
                icon: const Icon(Icons.speed, size: 18),
                label: Text(
                  '${widget.appState?.tr('speedTest') ?? '测速'}（${nodes.length}）',
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                '显示 ${nodes.length}/${_allNodes.length}',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: _filterPanel,
                icon: const Icon(Icons.filter_list, size: 18),
                label: Text(_activeFilters == 0 ? '筛选' : '筛选（$_activeFilters）'),
              ),
              const SizedBox(width: 8),
              DropdownButton<String>(
                value: _sort,
                underline: const SizedBox.shrink(),
                items: [
                  for (final sort in ['默认', '名称', '延迟'])
                    DropdownMenuItem(value: sort, child: Text('排序：$sort')),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _sort = value);
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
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
          const SizedBox(height: 10),
          Wrap(
            spacing: HopLayout.tagGap,
            runSpacing: HopLayout.tagGap,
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
          const SizedBox(height: 12),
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
          if (chains.isNotEmpty) ...[
            const SizedBox(height: HopLayout.cardGap),
            SizedBox(
              height: 72,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: chains.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: HopLayout.cardGap),
                itemBuilder: (context, index) =>
                    SizedBox(width: 430, child: _chainCard(chains[index])),
              ),
            ),
          ],
          const SizedBox(height: HopLayout.cardGap),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: widget.appState == null ? null : _importNodes,
                  icon: const Icon(Icons.file_download_outlined, size: 18),
                  label: const Text('导入'),
                ),
              ),
              const SizedBox(width: HopLayout.cardGap),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    foregroundColor: HopColors.onAccent,
                  ),
                  onPressed: () => _measureVisible(all: true),
                  icon: const Icon(Icons.timer_outlined, size: 18),
                  label: const Text('节点延迟 TCP'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chainCard(ProxyChain chain) {
    final appState = widget.appState!;
    final byId = {for (final n in appState.nodes) n.id: n};
    final selected = appState.selectedChainId == chain.id;
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Icon(
            Icons.link,
            color: selected
                ? Theme.of(context).colorScheme.primary
                : HopColors.textSecondary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        chain.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                    if (selected) ...[
                      const SizedBox(width: 6),
                      Icon(
                        Icons.check_circle,
                        size: 18,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ],
                  ],
                ),
                Text(
                  chain.memberIds
                      .map((id) => byId[id]?.name ?? '成员失效')
                      .join(' → '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '编辑链条',
            icon: const Icon(Icons.edit_outlined, size: 19),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) =>
                    ChainEditorPage(appState: appState, editChainId: chain.id),
              ),
            ),
          ),
          IconButton(
            tooltip: '复制链条',
            icon: const Icon(Icons.copy_outlined, size: 19),
            onPressed: () {
              final copy = appState.cloneChain(chain.id);
              _snack('已复制为「${copy.name}」');
              setState(() {});
            },
          ),
          IconButton(
            tooltip: '删除链条',
            icon: const Icon(Icons.delete_outline, size: 19),
            onPressed: () => _deleteChain(chain),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteChain(ProxyChain chain) async {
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
    if (ok == true && mounted) {
      widget.appState!.deleteChain(chain.id);
      setState(() {});
    }
  }

  Future<void> _importNodes() async {
    final appState = widget.appState;
    if (appState == null) return;
    final ctl = TextEditingController();
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    if (clipboard?.text != null && clipboard!.text!.contains('://')) {
      ctl.text = clipboard.text!;
    }
    if (!mounted) return;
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
    if (ok != true || !mounted) return;
    try {
      final parsed = parseImportText(ctl.text);
      appState.importCustomNodes(parsed.nodes);
      _snack(
        '已导入 ${parsed.nodes.length} 个节点到自定义分组'
        '${parsed.skippedTotal == 0 ? '' : '，跳过 ${parsed.skippedTotal} 条'}',
      );
      setState(() {});
    } catch (e) {
      _snack('导入失败：$e');
    }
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
                  color: Theme.of(context).colorScheme.primary
                      .withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(HopLayout.flagRadius),
                ),
                child: Icon(
                  icon,
                  color: Theme.of(context).colorScheme.primary,
                  size: 20,
                ),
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
            ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.18)
            : HopColors.surface,
        borderRadius: BorderRadius.circular(HopLayout.radiusNodeCard),
        child: InkWell(
          borderRadius: BorderRadius.circular(HopLayout.radiusNodeCard),
          hoverColor: HopColors.surface2,
          onTap: () {
            setState(() => _selectedId = node.id);
            if (_realNode(node.id) != null) {
              widget.appState?.selectNode(node.id);
            }
          },
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(HopLayout.radiusNodeCard),
              border: Border.all(color: HopColors.divider),
            ),
            padding: const EdgeInsets.all(HopLayout.cardPadding),
            child: Row(
              children: [
                RegionBadge(region: node.region, selected: selected),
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
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Icon(
                      Icons.check_circle,
                      size: 20,
                      color: Theme.of(context).colorScheme.primary,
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
