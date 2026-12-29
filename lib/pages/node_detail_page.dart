import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../import/share_link.dart';
import '../models/profile.dart';
import '../state/app_state.dart';
import '../theme/hop_theme.dart';
import '../widgets/badges.dart';

/// 节点详情与编辑页：详情逐项展示（凭据打码），编辑保存落库；
/// 演示节点只读明示，不假装可编辑。细节待同状态截图并排对。
class NodeDetailPage extends StatefulWidget {
  const NodeDetailPage({
    super.key,
    required this.node,
    this.appState,
    this.isDemo = false,
    this.latencyMs,
    this.startEditing = false,
  });

  final NodeProfile node;
  final AppState? appState;
  final bool isDemo;

  /// 列表延迟实测（到节点服务器），null 显示未知。
  final int? latencyMs;

  /// 新建节点直接进编辑表单（添加落地节点入口）。
  final bool startEditing;

  @override
  State<NodeDetailPage> createState() => _NodeDetailPageState();
}

class _NodeDetailPageState extends State<NodeDetailPage> {
  late final _name = TextEditingController(text: widget.node.name);
  late final _address = TextEditingController(text: widget.node.address);
  late final _port = TextEditingController(text: '${widget.node.port}');
  late final _credential = TextEditingController(text: widget.node.credential);
  late final _username = TextEditingController(text: widget.node.username);
  late final _sni = TextEditingController(text: widget.node.sni);
  late final _region = TextEditingController(text: widget.node.regionCode);
  late TransportType _transport = widget.node.transportType;
  late TlsSecurity _tls = widget.node.tlsSecurityType;
  late bool _editing = widget.startEditing;

  @override
  void dispose() {
    for (final c in [
      _name,
      _address,
      _port,
      _credential,
      _username,
      _sni,
      _region,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _save() async {
    final port = int.tryParse(_port.text.trim());
    if (_name.text.trim().isEmpty || _address.text.trim().isEmpty) {
      _snack('名称和地址不能为空');
      return;
    }
    if (port == null || port < 1 || port > 65535) {
      _snack('端口须为 1–65535');
      return;
    }
    final updated = widget.node.copyWith(
      name: _name.text.trim(),
      address: _address.text.trim(),
      port: port,
      credential: _credential.text,
      username: _username.text.trim(),
      sni: _sni.text.trim(),
      regionCode: _region.text.trim().toUpperCase(),
      transportType: _transport,
      tlsSecurityType: _tls,
    );
    widget.appState?.upsertNode(updated);
    _snack('节点已保存');
    if (mounted) Navigator.pop(context, updated);
  }

  Future<void> _copyShareLink() async {
    try {
      final link = exportShareLink(widget.node);
      await Clipboard.setData(ClipboardData(text: link));
      _snack('分享链接已复制（非标准格式已在链接内标明）');
    } catch (e) {
      _snack('导出失败：$e');
    }
  }

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 110,
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        Expanded(
          child: SelectableText(
            value.isEmpty ? '—' : value,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ],
    ),
  );

  Widget _field(
    String label,
    TextEditingController ctl, {
    bool obscure = false,
    TextInputType? keyboard,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: ctl,
      obscureText: obscure,
      keyboardType: keyboard,
      decoration: InputDecoration(labelText: label),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final node = widget.node;
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? '编辑节点' : '节点详情'),
        actions: [
          if (!widget.isDemo && !_editing)
            IconButton(
              tooltip: '编辑',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => setState(() => _editing = true),
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(HopLayout.pagePadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    node.name,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                ),
                ProtocolBadge(protocol: node.type.label),
                const SizedBox(width: HopLayout.tagGap),
                LatencyLabel(ms: widget.latencyMs),
              ],
            ),
            if (widget.isDemo) ...[
              const SizedBox(height: 8),
              Text(
                '演示数据，只读展示；导入真实节点后可编辑。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 16),
            if (!_editing) ...[
              _row('类型', node.type.label),
              _row('地址', node.address),
              _row('端口', '${node.port}'),
              _row('凭据', node.credential.isEmpty ? '' : '••••••••'),
              _row('用户名', node.username),
              _row('传输', node.transport),
              _row('TLS', node.tlsSecurity),
              _row('SNI', node.sni),
              _row('地区', node.regionCode),
              _row('分组', node.groupId == customGroupId ? '自定义' : node.groupId),
              _row(
                '高级字段',
                node.rawFields.isEmpty ? '' : node.rawFields.keys.join('、'),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: widget.isDemo ? null : _copyShareLink,
                    icon: const Icon(Icons.ios_share_outlined, size: 18),
                    label: const Text('复制分享链接'),
                  ),
                  if (!widget.isDemo && node.groupId != customGroupId)
                    OutlinedButton.icon(
                      onPressed: () {
                        widget.appState?.importCustomNodes([node]);
                        _snack('已复制到自定义节点，不随订阅更新消失');
                      },
                      icon: const Icon(Icons.copy_outlined, size: 18),
                      label: const Text('复制到自定义节点'),
                    ),
                  if (!widget.isDemo)
                    OutlinedButton.icon(
                      onPressed: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (context) => AlertDialog(
                            title: const Text('删除节点？'),
                            content: Text('删除「${node.name}」后，引用它的链路会报成员失效。'),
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
                          widget.appState?.deleteNode(node.id);
                          Navigator.pop(context);
                        }
                      },
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('删除节点'),
                    ),
                ],
              ),
            ] else ...[
              _field('名称', _name),
              _field('地址', _address),
              _field('端口', _port, keyboard: TextInputType.number),
              _field('凭据（UUID/密码）', _credential, obscure: true),
              _field('用户名', _username),
              _field('SNI', _sni),
              _field('地区代码（如 HK/US）', _region),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<TransportType>(
                      initialValue: _transport,
                      decoration: const InputDecoration(labelText: '传输'),
                      items: [
                        for (final t in TransportType.values)
                          DropdownMenuItem(
                            value: t,
                            child: Text(t.label.isEmpty ? '未定' : t.label),
                          ),
                      ],
                      onChanged: (v) => setState(() => _transport = v!),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<TlsSecurity>(
                      initialValue: _tls,
                      decoration: const InputDecoration(labelText: 'TLS'),
                      items: [
                        for (final t in TlsSecurity.values)
                          DropdownMenuItem(
                            value: t,
                            child: Text(t.label.isEmpty ? '未定' : t.label),
                          ),
                      ],
                      onChanged: (v) => setState(() => _tls = v!),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '高级字段（rawFields）原样保留不丢；逐协议高级字段编辑待截图口径。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  FilledButton(onPressed: _save, child: const Text('保存')),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () => setState(() => _editing = false),
                    child: const Text('取消'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
