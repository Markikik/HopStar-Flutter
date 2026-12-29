import 'package:flutter/material.dart';

import 'pages/home_page.dart';
import 'pages/pending_page.dart';
import 'pages/servers_page.dart';
import 'theme/hop_theme.dart';

void main() {
  runApp(const HopStarApp());
}

class HopStarApp extends StatelessWidget {
  const HopStarApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'HopStar',
      debugShowCheckedModeBanner: false,
      theme: buildHopTheme(),
      home: const AppShell(),
    );
  }
}

class _Destination {
  const _Destination(this.label, this.icon, this.page);
  final String label;
  final IconData icon;
  final Widget page;
}

/// 四页导航壳：左导航 220、窄时 72，内容最大 1120。
/// 四页名称暂定首页/服务器/订阅/设置，待 Lucika 截图口径确认后对齐。
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  static const _destinations = [
    _Destination('首页', Icons.home_outlined, HomePage()),
    _Destination('服务器', Icons.dns_outlined, ServersPage()),
    _Destination(
      '订阅',
      Icons.rss_feed_outlined,
      PendingPage(
        title: '订阅',
        note:
            '订阅页待 Lucika 的同状态截图与数据口径到位后按 Android 1:1 实现，'
            '在此之前不放假入口。',
      ),
    ),
    _Destination(
      '设置',
      Icons.settings_outlined,
      PendingPage(
        title: '设置',
        note:
            '设置页（含二级设置）待 Lucika 的同状态截图与口径到位后按 Android 1:1 实现，'
            '在此之前不放假入口。',
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < HopLayout.navNarrowBreakpoint;
        return Scaffold(
          body: Row(
            children: [
              _NavRail(
                narrow: narrow,
                index: _index,
                destinations: _destinations,
                onSelect: (i) => setState(() => _index = i),
              ),
              const VerticalDivider(width: 1, color: HopColors.border),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: HopLayout.contentMaxWidth,
                    ),
                    child: IndexedStack(
                      index: _index,
                      children: [for (final d in _destinations) d.page],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _NavRail extends StatelessWidget {
  const _NavRail({
    required this.narrow,
    required this.index,
    required this.destinations,
    required this.onSelect,
  });

  final bool narrow;
  final int index;
  final List<_Destination> destinations;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: narrow ? HopLayout.navWidthNarrow : HopLayout.navWidth,
      color: HopColors.surface,
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: narrow
                ? const Icon(Icons.star, color: HopColors.accent, size: 28)
                : const Row(
                    children: [
                      Icon(Icons.star, color: HopColors.accent, size: 26),
                      SizedBox(width: 10),
                      Text(
                        'HopStar',
                        style: TextStyle(
                          color: HopColors.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
          ),
          for (var i = 0; i < destinations.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _NavItem(
                destination: destinations[i],
                narrow: narrow,
                selected: i == index,
                onTap: () => onSelect(i),
              ),
            ),
          const Spacer(),
          if (!narrow)
            const Text(
              '版本 0.1.0\nWindows 版未真机验证',
              style: TextStyle(color: HopColors.textMuted, fontSize: 12),
            ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.destination,
    required this.narrow,
    required this.selected,
    required this.onTap,
  });

  final _Destination destination;
  final bool narrow;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? HopColors.accent : HopColors.textMuted;
    return Material(
      color: selected
          ? HopColors.accent.withValues(alpha: 0.14)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        hoverColor: HopColors.cardHover,
        focusColor: HopColors.accent.withValues(alpha: 0.18),
        onTap: onTap,
        child: Tooltip(
          message: narrow ? destination.label : '',
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
            child: narrow
                ? Icon(destination.icon, color: color)
                : Row(
                    children: [
                      Icon(destination.icon, color: color),
                      const SizedBox(width: 12),
                      Text(
                        destination.label,
                        style: TextStyle(
                          color: selected
                              ? HopColors.textPrimary
                              : HopColors.textMuted,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
