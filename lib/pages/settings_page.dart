import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../config/config_generator.dart';
import '../core/autostart.dart';
import '../core/connection_controller.dart';
import '../core/core_download.dart';
import '../probe/probe.dart';
import '../state/app_state.dart';
import 'log_page.dart';
import '../theme/hop_theme.dart';

/// 设置页分类名对齐 Android 六类：路由规则、连接与分应用、
/// DNS 防泄露、界面、高级与订阅备份、关于；Windows 特有项归入
/// 对应分类，不改类名。逐项真实入口：能真实做的做真实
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

  /// 本地入站端口探测（真实 Socket 连接）。出口延迟为
  /// generate_204 预热加三次中位数，节点延迟经五端点 DoH 竞速。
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
            '默认开。Fake-IP、境外域名经出口加密 DNS、本地 DNS '
            '劫持始终生效；关闭只撤 STUN/QUIC 拦截，真实出口'
            '可能泄露，关闭须确认。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ]),
      ),
      (
        '探测',
        '',
        _sectionContent([
          Text(
            '本地入站端口：SOCKS ${LocalPorts.socks}、本地 DNS '
            '${LocalPorts.localDns}、sing-box 侧车 '
            '${LocalPorts.singBoxSidecar}（只监听本机）。'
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
            '日志保留最近 500 条，查看与导出均脱敏（凭据/订阅参数/'
            'UUID 抹掉），可导出到明确文件夹。',
            style: Theme.of(context).textTheme.bodySmall,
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
                label: const Text('查看日志'),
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
                label: const Text('恢复备份'),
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
        '尚未接入（明示，不留假开关）',
        '',
        _sectionContent([
          Text(
            'TUN 数据面、WinINet 刷新与开机自启已接入待真机验证。'
            '单应用代理 Windows 做不到同等能力，'
            '列差异不做占位。UI 二级页细节待同状态截图并排审，'
            '未落地前不算 UI 全部做完。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ]),
      ),
      (
        '关于与更新',
        '',
        _sectionContent([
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
      ),
    ];
    // 分类名逐字对齐 Android 六类；Windows 特有项归类：
    // 核心二进制/探测/日志/备份归高级与订阅备份，
    // 开机自启与单应用差异归连接与分应用。
    final categories = <(String, String, IconData, List<int>)>[
      ('路由规则', '规则模式、绕过大陆与全局', Icons.route_outlined, [1]),
      ('连接与分应用', '开机自启、单应用代理差异明示', Icons.cable_outlined, [7, 8]),
      ('DNS 防泄露', '防泄露开关、本地 DNS 与出口端点', Icons.shield_outlined, [3, 4]),
      ('界面', '深浅模式、主题色', Icons.palette_outlined, [0]),
      ('高级与订阅备份', '核心二进制、日志、备份恢复', Icons.tune_outlined, [2, 5, 6]),
      ('关于', '版本、检查更新', Icons.info_outline, [9]),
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
          Text('设置', style: Theme.of(context).textTheme.headlineMedium),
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
