import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../config/config_generator.dart';
import '../core/connection_controller.dart';
import '../core/core_download.dart';
import '../state/app_state.dart';
import '../theme/hop_theme.dart';

/// 设置页二级分类（资料包口径）：外观/规则模式/防泄露/探测/核心/
/// 日志/备份恢复/关于更新。逐项真实入口：能真实做的做真实
/// （开关接配置生成、本地端口探测、日志脱敏导出到数据目录、
/// 备份导出恢复、GitHub 更新检查），依赖真机或未定的明示未接入，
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

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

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
            '关闭后配置不再拦截 STUN/QUIC，真实出口可能经 WebRTC/QUIC '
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

  /// 本地入站端口探测（真实 Socket 连接）。双延迟探测引擎已接
  /// （节点服务器延迟在服务器页测速、出口路径经 SOCKS CONNECT），
  /// 12 源/13 服务清单未核实待补，见差异清单。
  Future<void> _probeLocalPorts() async {
    final results = <String>[];
    for (final port in [
      LocalPorts.socks,
      LocalPorts.localDns,
      LocalPorts.singBoxSidecar,
    ]) {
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
      widget.controller.antiLeakEnabled = widget.appState.antiLeakEnabled;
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
        request.headers.set(HttpHeaders.userAgentHeader, 'HopStar/0.1.0');
        final response = await request.close();
        final body = await response.transform(utf8.decoder).join();
        if (response.statusCode == 404) {
          _snack('尚未发布正式版（当前 0.1.0 开发版）');
        } else if (response.statusCode == 200) {
          final tag = (jsonDecode(body) as Map)['tag_name'];
          _snack('最新正式版 $tag，当前 0.1.0');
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

  Widget _section(String title, List<Widget> children) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            top: HopLayout.groupTitleTop,
            bottom: HopLayout.groupTitleBottom,
          ),
          child: Text(title, style: Theme.of(context).textTheme.labelLarge),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(HopLayout.cardPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = widget.appState;
    final installed = installedCoreNames(widget.coresDir);
    return ListenableBuilder(
      listenable: Listenable.merge([appState, widget.controller]),
      builder: (context, _) => SingleChildScrollView(
        padding: const EdgeInsets.all(HopLayout.pagePadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('设置', style: Theme.of(context).textTheme.headlineMedium),
            _section('外观', [
              Row(
                children: [
                  const Expanded(child: Text('深色 / 浅色')),
                  SegmentedButton<Brightness>(
                    segments: const [
                      ButtonSegment(value: Brightness.dark, label: Text('深色')),
                      ButtonSegment(value: Brightness.light, label: Text('浅色')),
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
            ]),
            _section('规则模式', [
              SegmentedButton<RouteMode>(
                segments: [
                  for (final mode in RouteMode.values)
                    ButtonSegment(value: mode, label: Text(mode.label)),
                ],
                selected: {widget.controller.routeMode},
                onSelectionChanged: (s) =>
                    widget.controller.setRouteMode(s.first),
              ),
              const SizedBox(height: 8),
              Text(
                '绕过大陆：国内直连、境外走出口；全局：全部走出口；'
                '直连：全部直连。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ]),
            _section('核心二进制', [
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
            _section('防泄露', [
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
                '默认开。Fake-IP、境外域名经出口加密 DNS、本地 DNS '
                '劫持始终生效；关闭只撤 STUN/QUIC 拦截，真实出口'
                '可能泄露，关闭须确认。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ]),
            _section('探测', [
              Text(
                '本地入站端口：SOCKS ${LocalPorts.socks}、本地 DNS '
                '${LocalPorts.localDns}、sing-box 侧车 '
                '${LocalPorts.singBoxSidecar}（只监听本机）。'
                '出口延迟与节点延迟双探测排在订阅解析之后，尚未接入。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              if (_probeResult != null) Text(_probeResult!),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _probeLocalPorts,
                icon: const Icon(Icons.radar_outlined, size: 18),
                label: const Text('探测本地端口'),
              ),
            ]),
            _section('日志', [
              Text(
                '日志保留最近 500 条，导出前脱敏（凭据/订阅参数/UUID '
                '抹掉），导出到数据目录 logs 文件夹。日志查看页待截图口径。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _exportLog,
                icon: const Icon(Icons.description_outlined, size: 18),
                label: const Text('导出脱敏日志'),
              ),
            ]),
            _section('备份恢复', [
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
                    label: const Text('恢复备份'),
                  ),
                ],
              ),
            ]),
            _section('尚未接入（明示，不留假开关）', [
              Text(
                'TUN 数据面（阻断项，单独推进）、WinINet 系统代理刷新、'
                '开机自启尚未接入；IP 质量 12 源与 13 服务探测引擎已备、'
                '清单未核实待补。单应用代理 Windows 做不到同等能力，'
                '列差异不做占位。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ]),
            _section('关于与更新', [
              Text(
                'HopStar Windows 版 0.1.0，Flutter 全新写，按 Android '
                '现版 1:1 对齐中。当前状态：骨架加切片加编排原型，'
                '未审计过 1:1、未真机验证。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _checkingUpdate ? null : _checkUpdate,
                icon: const Icon(Icons.system_update_outlined, size: 18),
                label: Text(_checkingUpdate ? '检查中…' : '检查更新'),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
