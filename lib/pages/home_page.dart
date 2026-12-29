import 'dart:async';

import 'package:flutter/material.dart';

import '../config/config_generator.dart';
import '../core/connection_controller.dart';
import '../core/core_stats.dart';
import '../core/core_types.dart';
import '../core/tun_elevation.dart';
import '../probe/probe.dart';
import '../state/app_state.dart';
import '../theme/hop_theme.dart';
import '../widgets/badges.dart';
import '../widgets/status_dot.dart';
import 'chain_editor_page.dart';

/// 首页连接开关动作（首页按钮与托盘共用同一判读）。
/// 选中链路时按链成员连接（失效指明哪一跳）；未选链路且无
/// 真实节点时明确报演示数据不能真实连接，不假装连通。
Future<void> toggleHomeConnection(
  ConnectionController controller, {
  AppState? appState,
}) async {
  switch (controller.state) {
    case HopConnectionState.connected:
    case HopConnectionState.connecting:
      await controller.disconnect();
    case HopConnectionState.disconnected:
    case HopConnectionState.broken:
      final chain = appState?.selectedChain;
      if (appState != null && chain != null) {
        try {
          final members = appState.resolveSelectedChainMembers();
          await controller.connect(members);
        } on FormatException catch (e) {
          await controller.connect(const [], isDemoData: false);
          // 上行 connect 空成员会报主出站为空；链路失效原因优先展示：
          controller.reportError(e.message);
        }
      } else {
        await controller.connect(const [], isDemoData: true);
      }
  }
}

/// 首页（并排审第一轮偏差回改）：品牌头、电源圆钮、当前服务器卡、
/// 逐跳链路跟踪、模式分段、速率曲线、服务芯片、流量三卡、入口行；
/// 桌面只改列数不改层级。出口/IP 质量经入口行打开。
/// 连接状态来自核心编排控制器；出口与延迟测不到只显示「未知」，
/// 不做推定展示；宽屏两列、窄屏单列。细节待同状态截图并排对。
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.controller, this.appState});

  final ConnectionController controller;
  final AppState? appState;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Timer? _clock;

  // 探测结果（实测，测不到未知）：出口延迟/IP 质量 12 源/13 服务。
  // 名单为 Lucika 注入；12 源并行一次出结果不渐进。
  List<IpQualityResult> _ipQuality = const [];
  List<ServiceResult> _services = const [];
  LatencyResult? _exitLatency;
  bool _probing = false;

  // 速率曲线历史：只记核心计数采样到的真实速率（与流量三卡同源），
  // 无采样时明示空态，不编造曲线。
  final List<double> _upHistory = [];
  final List<double> _downHistory = [];

  Future<void> _runProbes() async {
    if (_controller.routeMode == RouteMode.direct) {
      // 直连模式不测出口延迟，显示未测；不回退直连探测。
      setState(() => _exitLatency = const LatencyResult(error: '直连模式未测'));
      _showMessage('直连模式不测出口延迟');
      return;
    }
    if (_state != HopConnectionState.connected) {
      _showMessage('未连接：探测走代理出口，连通后再测，不回退直连');
      return;
    }
    setState(() => _probing = true);
    // 串行探测：13 服务归因靠核心出站计数差分，并行流量会
    // 污染差分；三组仍同帧落界面，一次出结果不渐进。
    final exitLatency = await measureExitLatency204(
      url: widget.appState?.exitLatencyUrl ?? defaultExitLatencyUrl,
    );
    final ipQuality = await probeIpQuality(ipQualitySources);
    final services = await probeServices(
      serviceChecks,
      outboundCounter: _controller.outboundTrafficTotal,
    );
    if (!mounted) return;
    setState(() {
      _exitLatency = exitLatency;
      _ipQuality = ipQuality;
      _services = services;
      _probing = false;
    });
  }

  ConnectionController get _controller => widget.controller;
  HopConnectionState get _state => _controller.state;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _clock?.cancel();
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final traffic = _controller.traffic;
    if (_state == HopConnectionState.connected &&
        traffic?.uplinkRateBps != null &&
        traffic?.downlinkRateBps != null) {
      _upHistory.add(traffic!.uplinkRateBps!);
      _downHistory.add(traffic.downlinkRateBps!);
      if (_upHistory.length > 60) {
        _upHistory.removeAt(0);
        _downHistory.removeAt(0);
      }
    }
    if (_state == HopConnectionState.disconnected) {
      _upHistory.clear();
      _downHistory.clear();
    }
    _clock?.cancel();
    if (_state == HopConnectionState.connected) {
      _clock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
    setState(() {});
  }

  String get _elapsedText {
    final elapsed = _controller.elapsed;
    final m = elapsed.inMinutes.toString().padLeft(2, '0');
    final s = (elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _onProxyModeSelected(ProxyMode mode) async {
    if (mode == ProxyMode.systemProxy) {
      _controller.setProxyMode(mode);
      return;
    }
    // TUN：只在开 TUN 时提权；未提权明确提示，不留假开关。
    const checker = WindowsElevationChecker();
    final elevated = await checker.isElevated();
    if (!mounted) return;
    final entry = tunEntryState(
      isWindows: Theme.of(context).platform == TargetPlatform.windows,
      elevated: elevated,
    );
    switch (entry) {
      case TunEntryState.ready:
        _controller.setProxyMode(mode);
      case TunEntryState.unsupported:
        _showMessage('TUN 是 Windows 版功能，当前平台不支持');
      case TunEntryState.needsElevation:
        final relaunch = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('TUN 需要管理员权限'),
            content: const Text(
              'TUN 按管理员权限边界设计，不走常驻服务。'
              '以管理员身份重启 HopStar 后才能开 TUN；'
              '不提权时系统代理模式可完整使用。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('以管理员重启'),
              ),
            ],
          ),
        );
        if (relaunch == true) {
          final ok = await checker.relaunchElevated();
          if (!ok && mounted) _showMessage('提权已取消，仍为系统代理模式');
        }
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    // 层级按并排审第一轮偏差清单：品牌头、电源圆钮、当前服务器卡、
    // 逐跳链路跟踪、模式分段、速率曲线、服务芯片、流量三卡、入口行。
    // 桌面宽屏只改列数（两列），不改层级顺序。
    final sections = <Widget>[
      _brandHeader(context),
      const SizedBox(height: 20),
      _powerSection(context),
      const SizedBox(height: HopLayout.cardGap),
      _currentServerCard(context),
      const SizedBox(height: HopLayout.cardGap),
      _chainCard(context),
      const SizedBox(height: HopLayout.cardGap),
      _modeCard(context),
      const SizedBox(height: HopLayout.cardGap),
      _rateCard(context),
      const SizedBox(height: HopLayout.cardGap),
      _servicesChips(context),
      const SizedBox(height: HopLayout.cardGap),
      _trafficThree(context),
      const SizedBox(height: HopLayout.cardGap),
      _entryRows(context),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 860;
        if (!wide) {
          return ListView(
            padding: const EdgeInsets.all(HopLayout.pagePadding),
            children: sections,
          );
        }
        // 两列：左列品牌头到模式分段，右列速率曲线到入口行，
        // 阅读顺序与单列一致，只改列数。
        final split = 9; // sections 中 _modeCard 之后切分
        return ListView(
          padding: const EdgeInsets.all(HopLayout.pagePadding),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: sections.sublist(0, split),
                  ),
                ),
                const SizedBox(width: HopLayout.cardGap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: sections.sublist(split + 1),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _brandHeader(BuildContext context) {
    final hasReal = (widget.appState?.nodes.isNotEmpty ?? false);
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: HopColors.accent.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(HopLayout.radiusIconBlock),
          ),
          child: const Icon(
            Icons.shield_outlined,
            color: HopColors.accent,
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
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              Text(
                '${_state.label} · ${_controller.routeMode.label} · '
                '${_controller.proxyMode.label}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ],
          ),
        ),
        if (!hasReal) const Chip(label: Text('演示数据')),
      ],
    );
  }

  Widget _powerSection(BuildContext context) {
    final connected = _state == HopConnectionState.connected;
    final color = _state.color;
    return Column(
      children: [
        Semantics(
          button: true,
          label: switch (_state) {
            HopConnectionState.disconnected => '连接',
            HopConnectionState.connecting => '取消连接',
            HopConnectionState.connected => '断开',
            HopConnectionState.broken => '重试连接',
          },
          child: Material(
            color: color.withValues(alpha: connected ? 0.22 : 0.12),
            shape: CircleBorder(side: BorderSide(color: color, width: 2)),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () =>
                  toggleHomeConnection(_controller, appState: widget.appState),
              child: SizedBox(
                width: 132,
                height: 132,
                child: Icon(Icons.power_settings_new, size: 56, color: color),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          connected ? '已连接 $_elapsedText' : _state.label,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        Text(switch (_state) {
          HopConnectionState.disconnected => '点电源按钮连接',
          HopConnectionState.connecting => '正在连接，点电源按钮取消',
          HopConnectionState.connected => '点电源按钮断开',
          HopConnectionState.broken => '链路已断，点电源按钮重试连接',
        }, style: Theme.of(context).textTheme.bodySmall),
        if (_controller.error != null) ...[
          const SizedBox(height: 6),
          Text(
            _controller.error!,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: HopColors.red),
          ),
        ],
        if (_controller.startupNotice != null) ...[
          const SizedBox(height: 6),
          Text(
            _controller.startupNotice!,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: HopColors.amber),
          ),
        ],
      ],
    );
  }

  Widget _currentServerCard(BuildContext context) {
    final appState = widget.appState;
    final chain = appState?.selectedChain;
    final byId = {for (final n in appState?.nodes ?? const []) n.id: n};
    final members = chain == null
        ? const []
        : [for (final id in chain.memberIds) byId[id]];
    final name =
        _controller.plan?.displayName ??
        chain?.name ??
        '尚未选择服务器（演示数据，导入真实节点后可连接）';
    return GlassCard(
      child: Row(
        children: [
          StatusDot(state: _state, size: 14),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('当前服务器', style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 2),
                Text(name, style: Theme.of(context).textTheme.bodyLarge),
                const SizedBox(height: 6),
                Wrap(
                  spacing: HopLayout.tagGap,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (members.isEmpty)
                      const ProtocolBadge(protocol: 'VLESS')
                    else
                      for (final m in members)
                        ProtocolBadge(protocol: m?.type.label ?? '成员失效'),
                    LatencyLabel(ms: _exitLatency?.ms),
                    Text(
                      _controller.routeMode == RouteMode.direct
                          ? '出口延迟未测（直连）'
                          : '出口延迟（generate_204 中位数）',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 路由模式与代理模式（功能行，细节待同状态截图并排对）。
  Widget _modeCard(BuildContext context) {
    return GlassCard(
      radius: HopLayout.radiusStatCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('路由模式', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: HopLayout.groupTitleBottom),
          SegmentedButton<RouteMode>(
            segments: [
              for (final mode in RouteMode.values)
                ButtonSegment(value: mode, label: Text(mode.label)),
            ],
            selected: {_controller.routeMode},
            onSelectionChanged: (selection) =>
                _controller.setRouteMode(selection.first),
          ),
          const SizedBox(height: HopLayout.cardGap),
          Text('代理模式', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: HopLayout.groupTitleBottom),
          SegmentedButton<ProxyMode>(
            segments: [
              for (final mode in ProxyMode.values)
                ButtonSegment(value: mode, label: Text(mode.label)),
            ],
            selected: {_controller.proxyMode},
            onSelectionChanged: (selection) =>
                _onProxyModeSelected(selection.first),
          ),
          if (_controller.proxyMode == ProxyMode.tun) ...[
            const SizedBox(height: 8),
            Text(
              'TUN 数据面已接入（须管理员权限、无常驻服务），Windows 真机未验证；不提权时系统代理模式可完整使用。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }

  Widget _exitCard(BuildContext context) {
    String fromSource(String name) {
      for (final r in _ipQuality) {
        if (r.name == name && r.value != null) return r.value!;
      }
      return '未知';
    }

    final rows = [
      ('出口 IP', fromSource('ident.me')),
      ('ASN', '未知'),
      ('住宅 / 机房', '未知'),
      ('原生 / 广播', '未知'),
      ('IP 纯净度', '未知'),
    ];
    return GlassCard(
      radius: HopLayout.radiusStatCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('真实出口', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: HopLayout.groupTitleBottom),
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(label, style: Theme.of(context).textTheme.bodySmall),
                  Text(value, style: Theme.of(context).textTheme.bodyMedium),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _rateCard(BuildContext context) {
    final traffic = _controller.traffic;
    String rate(double? v) => v == null ? '未知' : formatRate(v);
    return GlassCard(
      radius: HopLayout.radiusStatCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '实时速率',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              Text(
                '上行 ${rate(traffic?.uplinkRateBps)}',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: HopColors.blue),
              ),
              const SizedBox(width: 12),
              Text(
                '下行 ${rate(traffic?.downlinkRateBps)}',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: HopColors.accent),
              ),
            ],
          ),
          const SizedBox(height: HopLayout.groupTitleBottom),
          SizedBox(
            height: 96,
            child: _upHistory.length < 2
                ? Center(
                    child: Text(
                      '暂无速率数据（连接后由核心出站计数每秒采样）',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  )
                : CustomPaint(
                    size: Size.infinite,
                    painter: _RateCurvePainter(
                      up: _upHistory,
                      down: _downHistory,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _trafficThree(BuildContext context) {
    // 流量三卡与速率曲线、13 服务归因同一计数源；测不到未知。
    final traffic = _controller.traffic;
    final cards = [
      (
        '实时上行',
        traffic?.uplinkRateBps == null
            ? '未知'
            : formatRate(traffic!.uplinkRateBps!),
      ),
      (
        '实时下行',
        traffic?.downlinkRateBps == null
            ? '未知'
            : formatRate(traffic!.downlinkRateBps!),
      ),
      (
        '会话流量',
        traffic?.sessionTotalBytes == null
            ? '未知'
            : formatBytes(traffic!.sessionTotalBytes!),
      ),
    ];
    return Row(
      children: [
        for (var i = 0; i < cards.length; i++) ...[
          if (i > 0) const SizedBox(width: HopLayout.cardGap),
          Expanded(
            child: GlassCard(
              radius: HopLayout.radiusStatCard,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    cards[i].$1,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    cards[i].$2,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _chainCard(BuildContext context) {
    final appState = widget.appState;
    final chain = appState?.selectedChain;
    final byId = {for (final n in appState?.nodes ?? const []) n.id: n};
    final hops = chain == null
        ? const ['本机', '演示节点 01（演示）', '互联网']
        : [
            '本机',
            for (var i = 0; i < chain.memberIds.length; i++)
              byId[chain.memberIds[i]]?.name ?? '第 ${i + 1} 跳失效',
            '互联网',
          ];
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            chain == null ? '链路跟踪' : '链路跟踪（${chain.name}）',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: HopLayout.groupTitleBottom),
          for (var i = 0; i < hops.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Icon(
                    i == hops.length - 1 ? Icons.public : Icons.circle_outlined,
                    size: 16,
                    color: HopColors.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Text(hops[i], style: Theme.of(context).textTheme.bodyMedium),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _servicesChips(BuildContext context) {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '服务检测（13 项）',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              TextButton(
                onPressed: _probing ? null : _runProbes,
                child: Text(_probing ? '探测中…' : '探测'),
              ),
            ],
          ),
          const SizedBox(height: HopLayout.groupTitleBottom),
          Wrap(
            spacing: HopLayout.tagGap,
            runSpacing: HopLayout.tagGap,
            children: [
              for (final check in serviceChecks)
                Builder(
                  builder: (context) {
                    ServiceResult? r;
                    for (final e in _services) {
                      if (e.name == check.name) r = e;
                    }
                    final (dot, suffix) = check.directOnly
                        ? (HopColors.textMuted, '只直连或未知')
                        : r == null
                        ? (HopColors.textMuted, '未测')
                        : r.reachable == true
                        ? (
                            HopColors.accent,
                            '${r.ms} ms${r.exitAttributed ? '' : ' · 出口未知'}',
                          )
                        : (HopColors.red, '未知');
                    return Chip(
                      avatar: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: dot,
                          shape: BoxShape.circle,
                        ),
                      ),
                      label: Text('${check.name} · $suffix'),
                    );
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _entryRows(BuildContext context) {
    final appState = widget.appState;
    final rows = <(IconData, String, String, VoidCallback?)>[
      (
        Icons.public,
        '真实出口与 IP 质量',
        '出口 IP、12 源质量详情（实测，未测未知）',
        () => _showExitSheet(context),
      ),
      (
        Icons.radar_outlined,
        '出口探测',
        '出口延迟、13 服务、IP 质量串行实测',
        _probing ? null : _runProbes,
      ),
      (
        Icons.link,
        '链式组合',
        appState?.selectedChain == null
            ? '尚未选择链路'
            : '当前：${appState!.selectedChain!.name}',
        appState == null
            ? null
            : () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => ChainEditorPage(appState: appState),
                ),
              ),
      ),
    ];
    return GlassCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            Material(
              type: MaterialType.transparency,
              child: ListTile(
                leading: Icon(rows[i].$1, color: HopColors.accent),
                title: Text(rows[i].$2),
                subtitle: Text(rows[i].$3),
                trailing: const Icon(Icons.chevron_right),
                onTap: rows[i].$4,
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _showExitSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        builder: (context, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.all(HopLayout.pagePadding),
          children: [
            _exitCard(context),
            const SizedBox(height: HopLayout.cardGap),
            _ipQualityCard(context),
          ],
        ),
      ),
    );
  }

  Widget _ipQualityCard(BuildContext context) {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('IP 质量详情（12 源）', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: HopLayout.groupTitleBottom),
          Text(
            _ipQuality.isEmpty
                ? '12 源并行一次出结果，失败未知、不回退直连；'
                      '原生/广播另经 RIPEstat 与 ARIN RDAP 核对。'
                : '有响应 ${ipQualityRespondedCount(_ipQuality)}/12 源'
                      '（分母只算有响应源），失败未知、不回退直连。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          for (final source in ipQualitySources)
            Builder(
              builder: (context) {
                IpQualityResult? r;
                for (final e in _ipQuality) {
                  if (e.name == source.name) r = e;
                }
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        source.name,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Text(
                          r == null ? '未测' : (r.value ?? '未知'),
                          textAlign: TextAlign.right,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// 速率曲线：上行蓝、下行绿，只画真实采样点。
class _RateCurvePainter extends CustomPainter {
  const _RateCurvePainter({required this.up, required this.down});

  final List<double> up;
  final List<double> down;

  @override
  void paint(Canvas canvas, Size size) {
    final maxValue = [...up, ...down].fold<double>(1, (a, b) => b > a ? b : a);
    void line(List<double> values, Color color) {
      if (values.length < 2) return;
      final path = Path();
      for (var i = 0; i < values.length; i++) {
        final x = size.width * i / (values.length - 1);
        final y = size.height - (values[i] / maxValue) * (size.height - 8) - 4;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }

    line(down, HopColors.accent);
    line(up, HopColors.blue);
  }

  @override
  bool shouldRepaint(_RateCurvePainter old) =>
      old.up.length != up.length || old.down.length != down.length;
}
