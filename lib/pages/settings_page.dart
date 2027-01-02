import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../config/config_generator.dart';
import '../core/autostart.dart';
import '../core/connection_controller.dart';
import '../core/core_download.dart';
import '../core/file_import.dart';
import '../models/profile.dart';
import '../l10n/app_strings.dart';
import '../probe/probe.dart';
import '../state/app_state.dart';
import 'log_page.dart';
import '../theme/hop_theme.dart';

/// 设置页分类名对齐 Android 六类：路由规则、连接与分应用、
/// DNS 防泄露、界面、高级与订阅备份、关于；Windows 特有项归入
/// 对应分类，不改类名。逐项真实入口：能真实做的做真实
/// （开关接配置生成、本地端口探测、日志脱敏导出到数据目录、
/// 备份导出恢复、GitHub 更新检查），平台差异明示不留假开关，
/// 不留假开关。二级分类细节待同状态截图并排对。
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.appState,
    required this.controller,
    required this.coresDir,
  });

  final AppState appState;
  final ConnectionController controller;

  /// 数据目录 cores/（下载安装目标，与编排查找路径一致）。
  final String coresDir;

  /// 数据目录（日志/备份导出目标，明确文件夹）。
  String get dataDir => File(coresDir).parent.path;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _downloading = false;
  bool _checkingUpdate = false;
  String? _probeResult;
  final _autoStart = AutoStartService();
  AutoStartState? _autoStartState;

  @override
  void initState() {
    super.initState();
    // 开关读系统实际状态（注册表 Run 键），不读本地偏好。
    _autoStartState = _autoStart.readState();
  }

  void _toggleAutoStart(bool value) {
    try {
      final state = value ? _autoStart.enable() : _autoStart.disable();
      setState(() => _autoStartState = state);
      _snack(value ? '开机自启已开启（注册表 Run 键）' : '开机自启已关闭');
    } catch (e) {
      setState(() => _autoStartState = _autoStart.readState());
      _snack('开机自启操作失败：$e');
    }
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  void _syncOptions() {
    widget.controller.configOptions = widget.appState.configOptions;
    widget.controller.antiLeakEnabled = widget.appState.antiLeakEnabled;
    widget.controller.routeMode = widget.appState.routeMode;
  }

  Future<void> _editCustomRule([CustomRule? existing]) async {
    var type = existing?.type ?? CustomRuleType.domainSuffix;
    var action = existing?.action ?? CustomRuleAction.proxy;
    final ctl = TextEditingController(text: existing?.value ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(existing == null ? '新增自定义规则' : '编辑自定义规则'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<CustomRuleType>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: '类型'),
                  items: [
                    for (final t in CustomRuleType.values)
                      DropdownMenuItem(value: t, child: Text(t.label)),
                  ],
                  onChanged: (v) => setLocal(() => type = v ?? type),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ctl,
                  decoration: const InputDecoration(
                    labelText: '内容（域名或 IPv4 CIDR）',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<CustomRuleAction>(
                  initialValue: action,
                  decoration: const InputDecoration(labelText: '动作'),
                  items: [
                    for (final a in CustomRuleAction.values)
                      DropdownMenuItem(value: a, child: Text(a.label)),
                  ],
                  onChanged: (v) => setLocal(() => action = v ?? action),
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
      ),
    );
    if (ok != true) return;
    try {
      widget.appState.upsertCustomRule(
        CustomRule(
          id: existing?.id ?? 'rule-${DateTime.now().microsecondsSinceEpoch}',
          type: type,
          value: ctl.text,
          action: action,
          enabled: existing?.enabled ?? true,
        ),
      );
      _syncOptions();
      _snack('自定义规则已保存，下次连接生效');
    } catch (e) {
      _snack('规则未保存：$e');
    }
  }

  Future<void> _restoreBackupFromFile() async {
    try {
      final picked = await pickTextFile(
        dialogTitle: '选择 HopStar 备份文件',
        extensions: const ['json'],
      );
      if (picked == null) return;
      widget.appState.restoreBackupJson(picked.text);
      _syncOptions();
      _snack('备份已从文件恢复：${picked.name}');
    } catch (e) {
      _snack('恢复失败，未改动现状：$e');
    }
  }

  Future<void> _downloadCores() async {
    setState(() => _downloading = true);
    try {
      for (final pinned in pinnedCores) {
        _snack('下载 ${pinned.kind.label} ${pinned.version}（官方包校验中）…');
        await downloadAndInstallCore(pinned, coresDir: widget.coresDir);
      }
      _snack('核心已下载并通过 SHA-256 校验，安装到数据目录 cores');
    } catch (e) {
      _snack('核心下载失败：$e');
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _toggleAntiLeak(bool value) async {
    if (!value) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('关闭防泄露？'),
          content: const Text(
            '关闭后配置不再拦截 STUN/QUIC/私有 IPv6，TUN 下真实出口可能经 WebRTC/QUIC '
            '泄露；本地 DNS 劫持仍保留。确定关闭吗？',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('保持开启'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('确定关闭'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    widget.appState.setAntiLeak(value);
    widget.controller.antiLeakEnabled = value;
    _snack('防泄露已${value ? '开启' : '关闭'}，下次连接生效');
  }

  /// 本地入站端口探测（真实 Socket 连接）。出口延迟为
  /// generate_204 预热加三次中位数，节点延迟经五端点 DoH 竞速。
  Future<void> _probeLocalPorts() async {
    final results = <String>[];
    final ports = widget.appState.ports;
    for (final port in [ports.socks, ports.localDns, ports.singBoxSidecar]) {
      var open = false;
      try {
        final socket = await Socket.connect(
          LocalPorts.listenAddress,
          port,
          timeout: const Duration(milliseconds: 300),
        );
        socket.destroy();
        open = true;
      } on SocketException {
        open = false;
      }
      results.add('$port ${open ? '监听中' : '未监听'}');
    }
    if (!mounted) return;
    setState(() => _probeResult = results.join(' · '));
    widget.appState.addLog('本地端口探测：${results.join('、')}');
  }

  Future<void> _exportLog() async {
    try {
      final dir = Directory('${widget.dataDir}${Platform.pathSeparator}logs')
        ..createSync(recursive: true);
      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '')
          .split('.')
          .first;
      final file = File(
        '${dir.path}${Platform.pathSeparator}hopstar-log-$stamp.txt',
      );
      file.writeAsStringSync(widget.appState.exportLogText());
      _snack('脱敏日志已导出：${file.path}');
    } catch (e) {
      _snack('日志导出失败：$e');
    }
  }

  Future<void> _exportBackup() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('导出备份？'),
        content: const Text('备份含订阅地址与节点凭据，属敏感文件，请妥善保管，不要外发。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('导出'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final dir = Directory(widget.dataDir)..createSync(recursive: true);
      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '')
          .split('.')
          .first;
      final file = File(
        '${dir.path}${Platform.pathSeparator}hopstar-backup-$stamp.json',
      );
      file.writeAsStringSync(widget.appState.exportBackupJson());
      _snack('备份已导出：${file.path}');
    } catch (e) {
      _snack('备份导出失败：$e');
    }
  }

  Future<void> _restoreBackup() async {
    final ctl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('恢复备份'),
        content: SizedBox(
          width: 520,
          child: TextField(
            controller: ctl,
            maxLines: 8,
            decoration: const InputDecoration(
              labelText: '粘贴备份 JSON（将整份替换订阅/节点/链路）',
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
            child: const Text('恢复'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      widget.appState.restoreBackupJson(ctl.text);
      _syncOptions();
      _snack('备份已恢复');
    } catch (e) {
      _snack('恢复失败，未改动现状：$e');
    }
  }

  /// 更新检查：查公开库最新 Release；无正式版明示，不假装有更新。
  Future<void> _checkUpdate() async {
    setState(() => _checkingUpdate = true);
    try {
      final client = HttpClient();
      try {
        final request = await client.getUrl(
          Uri.parse(
            'https://api.github.com/repos/Markikik/HopStar-Flutter/releases/latest',
          ),
        );
        request.headers.set(HttpHeaders.userAgentHeader, 'HopStar/0.2.0');
        final response = await request.close();
        final body = await response.transform(utf8.decoder).join();
        if (response.statusCode == 404) {
          _snack('尚未发布正式版（当前 0.2.0）');
        } else if (response.statusCode == 200) {
          final tag = (jsonDecode(body) as Map)['tag_name'];
          _snack('最新正式版 $tag，当前 0.2.0');
        } else {
          _snack('更新检查失败：HTTP ${response.statusCode}');
        }
      } finally {
        client.close(force: true);
      }
    } catch (e) {
      _snack('更新检查失败：$e');
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  Widget _sectionContent(List<Widget> children) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(HopLayout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = widget.appState;
    final installed = installedCoreNames(widget.coresDir);
    final sections = <(String, String, Widget)>[
      (
        '外观',
        '',
        _sectionContent([
          Row(
            children: [
              Expanded(
                child: Text('${appState.tr('dark')} / ${appState.tr('light')}'),
              ),
              SegmentedButton<Brightness>(
                segments: [
                  ButtonSegment(
                    value: Brightness.dark,
                    label: Text(appState.tr('dark')),
                  ),
                  ButtonSegment(
                    value: Brightness.light,
                    label: Text(appState.tr('light')),
                  ),
                ],
                selected: {appState.brightness},
                onSelectionChanged: (s) => appState.setBrightness(s.first),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text('主题色（只换强调色系）'),
          const SizedBox(height: 8),
          Wrap(
            spacing: HopLayout.tagGap,
            children: [
              for (final entry in HopColors.themeAccents.entries)
                ChoiceChip(
                  label: Text(entry.key),
                  selected: appState.accentName == entry.key,
                  avatar: CircleAvatar(backgroundColor: entry.value),
                  onSelected: (_) => appState.setAccent(entry.key),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: Text(appState.tr('language'))),
              DropdownButton<String>(
                value: appState.languageCode,
                items: [
                  for (final lang in appLanguages)
                    DropdownMenuItem(
                      value: lang.code,
                      child: Text(lang.nativeName),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) appState.setLanguage(v);
                },
              ),
            ],
          ),
          Text(
            '14 语言核心界面文案已译；长说明文案回退简体中文，'
            '安卓译文原件待同步后逐键替换。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ]),
      ),
      (
        '规则模式',
        '',
        _sectionContent([
          SegmentedButton<RouteMode>(
            segments: [
              for (final mode in RouteMode.values)
                ButtonSegment(value: mode, label: Text(mode.label)),
            ],
            selected: {widget.controller.routeMode},
            onSelectionChanged: (s) => widget.controller.setRouteMode(s.first),
          ),
          const SizedBox(height: 8),
          Text(
            '绕过大陆：国内直连、境外走出口；全局：全部走出口；'
            '直连：全部直连。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ]),
      ),
      (
        '自定义规则',
        '',
        _sectionContent([
          Text(
            '按顺序优先于内置规则集（防泄露拦截仍最优先）。'
            '域名/域名后缀/IP 网段，走代理、直连或拦截，下次连接生效。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          if (appState.customRules.isEmpty)
            Text('暂无自定义规则。', style: Theme.of(context).textTheme.bodySmall),
          for (final rule in appState.customRules)
            ListTile(
              dense: true,
              title: Text(rule.value),
              subtitle: Text('${rule.type.label} · ${rule.action.label}'),
              leading: Switch(
                value: rule.enabled,
                onChanged: (v) {
                  appState.setCustomRuleEnabled(rule.id, v);
                  _syncOptions();
                },
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: '编辑规则',
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    onPressed: () => _editCustomRule(rule),
                  ),
                  IconButton(
                    tooltip: '删除规则',
                    icon: const Icon(Icons.delete_outline, size: 18),
                    onPressed: () {
                      appState.deleteCustomRule(rule.id);
                      _syncOptions();
                    },
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: () => _editCustomRule(),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('新增规则'),
          ),
        ]),
      ),
      (
        '连接高级',
        '',
        _sectionContent([
          Row(
            children: [
              const Expanded(child: Text('mux 多路复用（手动总开关）')),
              Switch(
                value: appState.muxEnabled,
                onChanged: (v) {
                  appState.setMuxEnabled(v);
                  _syncOptions();
                  _snack('mux 已${v ? '开启' : '关闭'}，下次连接生效');
                },
              ),
            ],
          ),
          Text(
            '只覆盖 VMess/VLESS；WS、HTTPUpgrade、XHTTP 与 SOCKS5 落地自动排除，'
            '手动关闭则全部不注入。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          _PortsEditor(appState: appState, onSaved: _syncOptions),
        ]),
      ),
      (
        '核心二进制',
        '',
        _sectionContent([
          Text(
            '固定版本：Xray v26.12.22、sing-box v1.14.10'
            '（官方发布版，SHA-256 校验，不符拒绝安装）。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Text(
            installed.isEmpty
                ? '数据目录 cores 暂无核心；安装包随包核心在安装目录 cores。'
                : '数据目录 cores 已有：${installed.join('、')}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _downloading ? null : _downloadCores,
            icon: const Icon(Icons.download_outlined, size: 18),
            label: Text(_downloading ? '下载校验中…' : '下载并校验核心'),
          ),
        ]),
      ),
      (
        '防泄露',
        '',
        _sectionContent([
          Row(
            children: [
              const Expanded(child: Text('防泄露拦截（STUN/QUIC/私有 IPv6）')),
              Switch(
                value: appState.antiLeakEnabled,
                onChanged: _toggleAntiLeak,
              ),
            ],
          ),
          Text(
            '默认开。TUN 模式全量入站，WebRTC/STUN/QUIC/私有 IPv6 '
            '在核心内拦截；系统代理模式浏览器 UDP 不进核心，'
            'WebRTC 防泄露以 TUN 为准。关闭须确认。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const Divider(height: 24),
          Row(
            children: [
              const Expanded(child: Text('Fake-IP')),
              Switch(
                value: appState.fakeIpEnabled,
                onChanged: (v) {
                  appState.setFakeIpEnabled(v);
                  _syncOptions();
                },
              ),
            ],
          ),
          Row(
            children: [
              const Expanded(child: Text('加密 DNS（DoH）')),
              Switch(
                value: appState.dohEnabled,
                onChanged: (v) {
                  appState.setDohEnabled(v);
                  _syncOptions();
                  if (!v) _snack('已关 DoH：DNS 改明文，境外经出口、国内直连');
                },
              ),
            ],
          ),
          Row(
            children: [
              const Expanded(child: Text('IPv6 解析')),
              Switch(
                value: appState.ipv6Enabled,
                onChanged: (v) {
                  appState.setIpv6Enabled(v);
                  _syncOptions();
                },
              ),
            ],
          ),
          Text(
            '关 DoH 后 DNS 明文传输，可能被运营商或出口侧看到查询域名。'
            'IPv6 默认关防泄露，开启后解析返回 IPv6 结果。均下次连接生效。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ]),
      ),
      (
        '探测',
        '',
        _sectionContent([
          Text(
            '本地入站端口：SOCKS ${appState.ports.socks}、本地 DNS '
            '${appState.ports.localDns}、sing-box 侧车 '
            '${appState.ports.singBoxSidecar}、统计 '
            '${appState.ports.statsApi}（只监听本机，连接高级里可改）。'
            '出口延迟经本地 SOCKS 的 HTTPS 全程 generate_204：'
            '一次预热丢弃、三次串行复用连接取中位数，'
            '直连模式不测；节点延迟到节点服务器，域名五端点 '
            'DoH 竞速解析。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          _ExitLatencyUrlField(appState: widget.appState),
          const SizedBox(height: 8),
          if (_probeResult != null) Text(_probeResult!),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _probeLocalPorts,
            icon: const Icon(Icons.radar_outlined, size: 18),
            label: const Text('探测本地端口'),
          ),
        ]),
      ),
      (
        '日志',
        '',
        _sectionContent([
          Text(
            '日志保留最近 7 天，查看与导出均脱敏（凭据/订阅参数/'
            'UUID 抹掉），可导出到明确文件夹。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Row(
            children: [
              Expanded(child: Text(appState.tr('diagnosticLog'))),
              Switch(
                value: appState.diagnosticLogEnabled,
                onChanged: appState.setDiagnosticLogEnabled,
              ),
            ],
          ),
          Row(
            children: [
              Expanded(child: Text(appState.tr('autoProbe'))),
              Switch(
                value: appState.autoProbeEnabled,
                onChanged: appState.setAutoProbeEnabled,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => LogPage(
                      appState: widget.appState,
                      dataDir: widget.dataDir,
                    ),
                  ),
                ),
                icon: const Icon(Icons.article_outlined, size: 18),
                label: Text(appState.tr('viewLog')),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _exportLog,
                icon: const Icon(Icons.description_outlined, size: 18),
                label: const Text('导出脱敏日志'),
              ),
            ],
          ),
        ]),
      ),
      (
        '备份恢复',
        '',
        _sectionContent([
          Text(
            '备份含订阅、节点、链路与设置；含凭据属敏感文件。'
            '恢复整份替换，校验失败不动现状。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: _exportBackup,
                icon: const Icon(Icons.backup_outlined, size: 18),
                label: const Text('导出备份'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _restoreBackup,
                icon: const Icon(Icons.restore_outlined, size: 18),
                label: const Text('粘贴恢复'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _restoreBackupFromFile,
                icon: const Icon(Icons.folder_open_outlined, size: 18),
                label: const Text('从文件恢复'),
              ),
            ],
          ),
        ]),
      ),
      (
        '开机自启',
        '',
        _sectionContent([
          if (_autoStartState?.status == AutoStartStatus.unsupported)
            Text(
              '当前平台不支持开机自启（仅 Windows 注册表 Run 键）。',
              style: Theme.of(context).textTheme.bodySmall,
            )
          else ...[
            Row(
              children: [
                const Expanded(child: Text('开机自启（登录后自动启动）')),
                Switch(
                  value: _autoStartState?.status == AutoStartStatus.enabled,
                  onChanged: _toggleAutoStart,
                ),
              ],
            ),
            Text(
              _autoStartState?.status == AutoStartStatus.stalePath
                  ? '登记路径与当前程序不一致：'
                        '${_autoStartState?.registeredPath}。'
                        '打开开关将改指当前程序位置。'
                  : '状态读自注册表 Run 键实际值，与系统一致；'
                        '关闭即删除登记。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ]),
      ),
      (
        '平台差异（明示，不留假开关）',
        '',
        _sectionContent([
          Text(
            'TUN 数据面、WinINet 刷新与开机自启已接入。'
            '单应用代理 Windows 无同等系统能力，列差异不做假开关；'
            '其余设置均为真接线，改后下次连接生效。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ]),
      ),
      (
        '关于与更新',
        '',
        _sectionContent([
          Text(
            'HopStar Windows 版 0.2.0，Flutter 全新写，按 Android '
            '现版对齐：四页导航、链式代理、TUN 防泄露、'
            '13 服务与 IP 质量探测。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _checkingUpdate ? null : _checkUpdate,
            icon: const Icon(Icons.system_update_outlined, size: 18),
            label: Text(_checkingUpdate ? '检查中…' : '检查更新'),
          ),
        ]),
      ),
    ];
    // 分类名逐字对齐 Android 六类；Windows 特有项归类：
    // 核心二进制/探测/日志/备份归高级与订阅备份，
    // 开机自启与单应用差异归连接与分应用。
    final categories = <(String, String, IconData, List<int>)>[
      (appState.tr('routing'), '规则模式、自定义规则', Icons.route_outlined, [1, 2]),
      (
        appState.tr('connection'),
        'mux、本地端口、开机自启',
        Icons.cable_outlined,
        [3, 9, 10],
      ),
      (
        appState.tr('dns'),
        '防泄露、Fake-IP、DoH、IPv6',
        Icons.shield_outlined,
        [5, 6],
      ),
      (appState.tr('interface'), '深浅模式、主题色', Icons.palette_outlined, [0]),
      (
        appState.tr('advanced'),
        '核心二进制、日志、备份恢复',
        Icons.tune_outlined,
        [4, 7, 8],
      ),
      (appState.tr('about'), '版本、检查更新', Icons.info_outline, [11]),
    ];
    return ListenableBuilder(
      listenable: Listenable.merge([appState, widget.controller]),
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(HopLayout.pagePadding),
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary
                      .withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(
                    HopLayout.radiusIconBlock,
                  ),
                ),
                child: Icon(
                  Icons.shield_outlined,
                  color: Theme.of(context).colorScheme.primary,
                  size: 26,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'HopStar',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            appState.tr('settings'),
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          Text('选一个分类，日常不用改', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 16),
          for (final (title, subtitle, icon, indexes) in categories)
            Card(
              child: ListTile(
                leading: Container(
                  width: HopLayout.flagBlock,
                  height: HopLayout.flagBlock,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(HopLayout.flagRadius),
                  ),
                  child: Icon(
                    icon,
                    color: Theme.of(context).colorScheme.primary,
                    size: 20,
                  ),
                ),
                title: Text(title),
                subtitle: Text(subtitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: Text(title)),
                      body: SingleChildScrollView(
                        padding: const EdgeInsets.all(HopLayout.pagePadding),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final i in indexes) ...[
                              Text(
                                sections[i].$1,
                                style: Theme.of(context).textTheme.labelLarge,
                              ),
                              const SizedBox(
                                height: HopLayout.groupTitleBottom,
                              ),
                              sections[i].$3,
                              const SizedBox(height: HopLayout.cardGap),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 出口延迟端点配置：默认 gstatic generate_204，备用 google，
/// 用户改主端点后持久化；清空恢复默认。
class _ExitLatencyUrlField extends StatefulWidget {
  const _ExitLatencyUrlField({required this.appState});
  final AppState appState;

  @override
  State<_ExitLatencyUrlField> createState() => _ExitLatencyUrlFieldState();
}

class _ExitLatencyUrlFieldState extends State<_ExitLatencyUrlField> {
  late final _ctl = TextEditingController(text: widget.appState.exitLatencyUrl);

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _ctl,
            decoration: const InputDecoration(
              labelText: '出口延迟端点（generate_204）',
              helperText:
                  '默认 $defaultExitLatencyUrl，备用 $fallbackExitLatencyUrl',
            ),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: () {
            widget.appState.setExitLatencyUrl(_ctl.text);
            _ctl.text = widget.appState.exitLatencyUrl;
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('出口延迟端点已保存')));
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

/// 本地端口编辑：四端口校验后保存，下次连接生效。
class _PortsEditor extends StatefulWidget {
  const _PortsEditor({required this.appState, required this.onSaved});
  final AppState appState;
  final VoidCallback onSaved;

  @override
  State<_PortsEditor> createState() => _PortsEditorState();
}

class _PortsEditorState extends State<_PortsEditor> {
  late final _socks = TextEditingController(
    text: '${widget.appState.ports.socks}',
  );
  late final _dns = TextEditingController(
    text: '${widget.appState.ports.localDns}',
  );
  late final _sidecar = TextEditingController(
    text: '${widget.appState.ports.singBoxSidecar}',
  );
  late final _stats = TextEditingController(
    text: '${widget.appState.ports.statsApi}',
  );

  @override
  void dispose() {
    _socks.dispose();
    _dns.dispose();
    _sidecar.dispose();
    _stats.dispose();
    super.dispose();
  }

  Widget _field(String label, TextEditingController ctl) => Expanded(
    child: TextField(
      controller: ctl,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(labelText: label),
    ),
  );

  void _save() {
    int? parse(TextEditingController ctl) => int.tryParse(ctl.text.trim());
    final socks = parse(_socks);
    final dns = parse(_dns);
    final sidecar = parse(_sidecar);
    final stats = parse(_stats);
    if (socks == null || dns == null || sidecar == null || stats == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('端口须为数字，未保存')));
      return;
    }
    try {
      widget.appState.setPorts(
        LocalPortConfig(
          socks: socks,
          localDns: dns,
          singBoxSidecar: sidecar,
          statsApi: stats,
        ),
      );
      widget.onSaved();
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('本地端口已保存，下次连接生效')));
    } catch (e) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('端口未保存：$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('本地端口（1024–65535，互不相同）'),
        const SizedBox(height: 8),
        Row(
          children: [
            _field('SOCKS', _socks),
            const SizedBox(width: 8),
            _field('本地 DNS', _dns),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _field('sing-box 侧车', _sidecar),
            const SizedBox(width: 8),
            _field('统计接口', _stats),
          ],
        ),
        const SizedBox(height: 8),
        FilledButton(onPressed: _save, child: const Text('保存端口')),
      ],
    );
  }
}
