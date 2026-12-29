import 'package:flutter/material.dart';

import '../config/config_generator.dart';
import '../core/connection_controller.dart';
import '../core/core_download.dart';
import '../state/app_state.dart';
import '../theme/hop_theme.dart';

/// 设置页（资料包口径）：主题、规则模式、防泄露说明、核心二进制、
/// 关于。真实入口：深浅/主题色立即生效并持久化，规则模式接编排状态，
/// 核心下载走官方包 SHA-256 校验。未接入项明示，不留假开关。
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

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _downloading = false;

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
                '直连：全部直连。防泄露（Fake-IP、境外加密 DNS、'
                'STUN/QUIC/私有 IPv6 拦截）默认开，不提供关闭开关。',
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
            _section('尚未接入（明示，不留假开关）', [
              Text(
                'TUN 数据面（阻断项，单独推进）、备份恢复、日志查看导出、'
                '更新检查、开机自启：尚未接入。单应用代理 Windows '
                '做不到同等能力，列差异不做占位。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ]),
            _section('关于', [
              Text(
                'HopStar Windows 版 0.1.0，Flutter 全新写，按 Android '
                '现版 1:1 对齐中。当前状态：骨架加切片加编排原型，'
                '未审计过 1:1、未真机验证。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
