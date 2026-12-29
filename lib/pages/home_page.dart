import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/hop_theme.dart';
import '../widgets/status_dot.dart';

/// 首页切片：四状态样式 + 连接开关（演示状态机，非真实核心）。
/// 真实出口、流量、服务检测在核心编排接入前一律显示「未知」，
/// 不做推定展示。
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  HopConnectionState _state = HopConnectionState.disconnected;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _toggle() {
    _timer?.cancel();
    switch (_state) {
      case HopConnectionState.disconnected:
      case HopConnectionState.broken:
        setState(() => _state = HopConnectionState.connecting);
        _timer = Timer(const Duration(milliseconds: 900), () {
          if (mounted) {
            setState(() => _state = HopConnectionState.connected);
          }
        });
      case HopConnectionState.connecting:
      case HopConnectionState.connected:
        setState(() => _state = HopConnectionState.disconnected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final connected = _state == HopConnectionState.connected;
    return ListView(
      padding: const EdgeInsets.all(HopLayout.pagePadding),
      children: [
        Row(
          children: [
            Text('首页', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(width: 12),
            const Chip(label: Text('演示数据')),
          ],
        ),
        const SizedBox(height: 20),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Row(
              children: [
                StatusDot(state: _state, size: 18),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _state.label,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        connected ? '当前节点：演示节点 01（演示）' : '尚未连接，核心编排接入后显示真实状态',
                        style: Theme.of(context).textTheme.bodySmall,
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
          ),
        ),
        const SizedBox(height: 16),
        const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _InfoCard(title: '真实出口', value: '未知'),
            ),
            SizedBox(width: 16),
            Expanded(
              child: _InfoCard(title: '出口延迟', value: '未知'),
            ),
            SizedBox(width: 16),
            Expanded(
              child: _InfoCard(title: '流量', value: '未知'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('服务检测', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Text(
                  '核心编排与探测口径接入前不展示推定结果，接入后按实测显示，测不到显示未知。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.title, required this.value});

  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 6),
            Text(value, style: Theme.of(context).textTheme.titleMedium),
          ],
        ),
      ),
    );
  }
}
