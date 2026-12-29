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

/// 首页切片（资料包对齐清单）：连接开关与计时、当前节点/链路卡、
/// 出口信息、协议与出口延迟、流量、链路跟踪逐跳、13 服务、IP 质量。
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
    final connected = _state == HopConnectionState.connected;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 860;
        final left = <Widget>[
          _connectionCard(context, connected),
          const SizedBox(height: HopLayout.cardGap),
          _modeCard(context),
          const SizedBox(height: HopLayout.cardGap),
          _exitCard(context),
          const SizedBox(height: HopLayout.cardGap),
          _trafficCard(context),
        ];
        final right = <Widget>[
          _chainCard(context),
          const SizedBox(height: HopLayout.cardGap),
          _servicesCard(context),
          const SizedBox(height: HopLayout.cardGap),
          _ipQualityCard(context),
        ];
        return ListView(
          padding: const EdgeInsets.all(HopLayout.pagePadding),
          children: [
            Row(
              children: [
                Text('首页', style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(width: 12),
                const Chip(label: Text('演示数据')),
              ],
            ),
            const SizedBox(height: 20),
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: left,
                    ),
                  ),
                  const SizedBox(width: HopLayout.cardGap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: right,
                    ),
                  ),
                ],
              )
            else
              Column(
                children: [
                  ...left,
                  const SizedBox(height: HopLayout.cardGap),
                  ...right,
                ],
              ),
          ],
        );
      },
    );
  }

  Widget _connectionCard(BuildContext context, bool connected) {
    return GlassCard(
      child: Row(
        children: [
          StatusDot(state: _state, size: 18),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  connected ? '已连接 $_elapsedText' : _state.label,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  connected
                      ? '当前链路：${_controller.plan?.displayName ?? '未知'}'
                      : '尚未连接（当前为演示数据，导入真实节点后可连接）',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (_controller.error != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _controller.error!,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: HopColors.red),
                  ),
                ],
                if (_controller.startupNotice != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _controller.startupNotice!,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: HopColors.amber),
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: HopLayout.tagGap,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const ProtocolBadge(protocol: 'VLESS'),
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
          FilledButton(
            onPressed: () =>
                toggleHomeConnection(_controller, appState: widget.appState),
            child: Text(switch (_state) {
              HopConnectionState.disconnected => '连接',
              HopConnectionState.connecting => '取消',
              HopConnectionState.connected => '断开',
              HopConnectionState.broken => '重试连接',
            }),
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

  Widget _trafficCard(BuildContext context) {
    // 与 13 服务归因同一计数源（核心出站统计差分）；
    // 测不到显示未知，不推定。
    final traffic = _controller.traffic;
    final rows = [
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
    return GlassCard(
      radius: HopLayout.radiusStatCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('流量', style: Theme.of(context).textTheme.labelLarge),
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

  Widget _servicesCard(BuildContext context) {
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
          for (final check in serviceChecks)
            Builder(
              builder: (context) {
                ServiceResult? r;
                for (final e in _services) {
                  if (e.name == check.name) r = e;
                }
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        check.name,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Text(
                        check.directOnly
                            ? '只直连或未知'
                            : r == null
                            ? '未测'
                            : r.reachable == true
                            ? '${r.ms} ms${r.exitAttributed ? '' : ' · 出口未知'}'
                            : '未知',
                        style: Theme.of(context).textTheme.bodyMedium,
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
