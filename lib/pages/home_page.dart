import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/hop_theme.dart';
import '../widgets/badges.dart';
import '../widgets/status_dot.dart';

/// 首页切片（资料包对齐清单）：连接开关与计时、当前节点/链路卡、
/// 出口信息、协议与出口延迟、流量、链路跟踪逐跳、13 服务、IP 质量。
/// 核心编排接入前出口与延迟只显示「未知」，不做推定展示；
/// 宽屏两列、窄屏单列。细节待同状态截图并排对。
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  HopConnectionState _state = HopConnectionState.disconnected;
  Timer? _timer;
  Timer? _clock;
  Duration _elapsed = Duration.zero;

  @override
  void dispose() {
    _timer?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  void _toggle() {
    _timer?.cancel();
    switch (_state) {
      case HopConnectionState.disconnected:
      case HopConnectionState.broken:
        setState(() => _state = HopConnectionState.connecting);
        _timer = Timer(const Duration(milliseconds: 900), () {
          if (!mounted) return;
          setState(() {
            _state = HopConnectionState.connected;
            _elapsed = Duration.zero;
          });
          _clock?.cancel();
          _clock = Timer.periodic(const Duration(seconds: 1), (_) {
            if (mounted) {
              setState(() => _elapsed += const Duration(seconds: 1));
            }
          });
        });
      case HopConnectionState.connecting:
      case HopConnectionState.connected:
        _clock?.cancel();
        setState(() {
          _state = HopConnectionState.disconnected;
          _elapsed = Duration.zero;
        });
    }
  }

  String get _elapsedText {
    final m = _elapsed.inMinutes.toString().padLeft(2, '0');
    final s = (_elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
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
                  Expanded(child: Column(children: left)),
                  const SizedBox(width: HopLayout.cardGap),
                  Expanded(child: Column(children: right)),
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
                  connected ? '当前节点：演示节点 01（演示）' : '尚未连接，核心编排接入后显示真实状态',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                const Row(
                  children: [
                    ProtocolBadge(protocol: 'VLESS'),
                    SizedBox(width: HopLayout.tagGap),
                    LatencyLabel(ms: null),
                  ],
                ),
              ],
            ),
          ),
          FilledButton(
            onPressed: _toggle,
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

  Widget _exitCard(BuildContext context) {
    const rows = [
      ('出口 IP', '未知'),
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
    const rows = [('实时上行', '未知'), ('实时下行', '未知'), ('会话流量', '未知')];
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
    const hops = ['本机', '演示节点 01（演示）', '互联网'];
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('链路跟踪', style: Theme.of(context).textTheme.labelLarge),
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
          Text('服务检测（13 项）', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: HopLayout.groupTitleBottom),
          Text(
            '核心编排与探测口径接入前不展示推定结果，接入后按真实出口实测显示，测不到显示未知。',
            style: Theme.of(context).textTheme.bodySmall,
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
            '未知。连通时检测走代理出口，失败显示未知，不回退直连。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
