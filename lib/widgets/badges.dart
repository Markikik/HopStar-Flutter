import 'package:flutter/material.dart';

import '../theme/hop_theme.dart';

/// 协议徽标：胶囊内边距 3/9、11 ExtraBold，底为语义色 16–18%。
class ProtocolBadge extends StatelessWidget {
  const ProtocolBadge({super.key, required this.protocol});
  final String protocol;

  @override
  Widget build(BuildContext context) {
    final color = HopColors.protocolColor(
      protocol,
      accentColor: Theme.of(context).colorScheme.primary,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.17),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        protocol,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// 延迟标签：最小宽 58，内边距 8/4，12 ExtraBold；
/// 未测显示「未知」，测试中显示省略号。
class LatencyLabel extends StatelessWidget {
  const LatencyLabel({super.key, required this.ms, this.testing = false});
  final int? ms;
  final bool testing;

  @override
  Widget build(BuildContext context) {
    final text = testing ? '…' : (ms == null ? '未知' : '$ms ms');
    return Container(
      constraints: const BoxConstraints(minWidth: 58),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: HopColors.latencyBackground(
          testing ? null : ms,
          accentColor: Theme.of(context).colorScheme.primary,
        ),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: HopColors.latencyForeground(
            testing ? null : ms,
            accentColor: Theme.of(context).colorScheme.primary,
          ),
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// 玻璃卡容器，顶部内缩 18 高光线 1px。
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.radius = HopLayout.radiusLargeCard,
    this.padding = const EdgeInsets.all(HopLayout.cardPadding),
  });

  final Widget child;
  final double radius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: glassCardDecoration(context, radius: radius),
      child: Stack(
        children: [
          Positioned(
            top: 0,
            left: 18,
            right: 18,
            child: Container(
              height: 1,
              color: Colors.white.withValues(alpha: 0.20),
            ),
          ),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

/// 页面背景径向微光：右上强调 14%、左侧强调 5%。
class HopBackground extends StatelessWidget {
  const HopBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: dark ? HopColors.background : HopColors.lightBackground,
        gradient: RadialGradient(
          center: const Alignment(0.85, -1.2),
          radius: 1.1,
          colors: [
            Theme.of(context).colorScheme.primary
                .withValues(alpha: dark ? 0.14 : 0.08),
            Colors.transparent,
          ],
        ),
      ),
      child: child,
    );
  }
}

/// 地区徽标块：地球图标加地区代码的徽标形态，不只显示字母块。
/// 地区来自节点标注；无标注明示未知，不编造国旗或出口地区。
class RegionBadge extends StatelessWidget {
  const RegionBadge({super.key, required this.region, this.selected = false});

  final String region;
  final bool selected;

  static String codeFor(String region) {
    final value = region.trim();
    const names = {
      '香港': 'HK',
      '日本': 'JP',
      '新加坡': 'SG',
      '美国': 'US',
      '台湾': 'TW',
      '韩国': 'KR',
      '英国': 'GB',
      '德国': 'DE',
      '法国': 'FR',
      '加拿大': 'CA',
      '澳大利亚': 'AU',
    };
    if (names.containsKey(value)) return names[value]!;
    if (value.length == 2 && RegExp(r'^[A-Za-z]{2}$').hasMatch(value)) {
      return value.toUpperCase();
    }
    return '未知';
  }

  @override
  Widget build(BuildContext context) {
    final code = codeFor(region);
    final color = selected
        ? Theme.of(context).colorScheme.primary
        : HopColors.textSecondary;
    return Semantics(
      label: code == '未知' ? '节点地区未知' : '节点地区 $code',
      child: Container(
        width: HopLayout.flagBlock,
        height: HopLayout.flagBlock,
        decoration: BoxDecoration(
          color: selected
              ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.22)
              : HopColors.surface3,
          borderRadius: BorderRadius.circular(HopLayout.flagRadius),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.public, size: 15, color: color),
            Text(
              code,
              style: TextStyle(
                color: color,
                fontSize: code == '未知' ? 9 : 10,
                fontWeight: FontWeight.w800,
                height: 1.05,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
