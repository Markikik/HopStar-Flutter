import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/autostart.dart';
import 'core/connection_controller.dart';
import 'core/core_process.dart';
import 'core/probe_scheduler.dart';
import 'core/process_runner.dart';
import 'core/subscription_updater.dart';
import 'core/system_proxy.dart';
import 'core/system_proxy_windows.dart';
import 'core/tray_controller.dart';
import 'pages/home_page.dart';
import 'pages/servers_page.dart';
import 'pages/settings_page.dart';
import 'pages/subscriptions_page.dart';
import 'state/app_state.dart';
import 'theme/hop_theme.dart';
import 'widgets/badges.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = createConnectionController();
  final appState = AppState(
    storePath: '${hopStarDataDir()}${Platform.pathSeparator}app-state.json',
  )..load();
  controller.antiLeakEnabled = appState.antiLeakEnabled;
  controller.routeMode = appState.routeMode;
  controller.configOptions = appState.configOptions;
  controller.onRouteModeChanged = appState.setRouteMode;
  controller.onTrafficDelta = appState.addDailyTraffic;
  // 启动先清理上次异常退出的系统代理残留，恢复后在首页提示。
  controller.recoverOnStartup();
  // 开机自启登记路径失效则自愈改指当前 exe 并提示【未真机验证】。
  final healNotice = AutoStartService().healOnStartup();
  if (healNotice != null) {
    controller.startupNotice = [
      controller.startupNotice,
      healNotice,
    ].whereType<String>().join('；');
  }
  // 订阅定时更新真执行：启动查逾期，之后每分钟查到期。
  SubscriptionScheduler(
    appState: appState,
    updater: SubscriptionUpdater(appState: appState),
  ).start();
  // 30 分钟定时探测（安卓 v0.2.3 同步，设置可关）。
  ProbeScheduler(appState: appState).start();
  runApp(HopStarApp(controller: controller, appState: appState));
  // 托盘与窗口闭环仅 Windows 生效【未真机验证】。
  TrayController(
    controller: controller,
    onToggleConnect: () => toggleHomeConnection(controller, appState: appState),
  ).init();
}

/// 数据目录：与安装目录分离，升级不丢数据。
/// Windows %APPDATA%\\HopStar，其余平台 ~/.hopstar（开发用）。
String hopStarDataDir() {
  if (Platform.isWindows) {
    final appData = Platform.environment['APPDATA'];
    if (appData != null && appData.isNotEmpty) {
      return '$appData\\HopStar';
    }
  }
  final home = Platform.environment['HOME'] ?? '.';
  return '$home/.hopstar';
}

ConnectionController createConnectionController() {
  final dataDir = hopStarDataDir();
  final exeDir = File(Platform.resolvedExecutable).parent.path;
  final sep = Platform.pathSeparator;
  return ConnectionController(
    coreManager: CoreProcessManager(
      starter: const IoProcessStarter(),
      resolver: CoreBinaryResolver(
        candidateDirs: ['$exeDir${sep}cores', '$dataDir${sep}cores'],
      ),
      configDir: '$dataDir${sep}config',
    ),
    proxyGuard: Platform.isWindows
        ? SystemProxyGuard(
            backend: WindowsRegistryProxyBackend(),
            store: FileProxyStateStore(
              '$dataDir${sep}system-proxy-backup.json',
            ),
          )
        : null,
  );
}

class HopStarApp extends StatelessWidget {
  HopStarApp({super.key, required this.controller, AppState? appState})
    : appState = appState ?? AppState();

  final ConnectionController controller;
  final AppState appState;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) => MaterialApp(
        title: 'HopStar',
        locale: Locale(appState.languageCode.split('-').first),
        debugShowCheckedModeBanner: false,
        theme: buildHopTheme(
          brightness: appState.brightness,
          accent: appState.accent,
        ),
        home: AppShell(controller: controller, appState: appState),
      ),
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
/// 四页结构首页/服务器/订阅/设置（资料包确认），细节待同状态截图并排对。
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.controller, required this.appState});

  final ConnectionController controller;
  final AppState appState;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  final _searchFocus = FocusNode();
  final _serverGroupRequest = ValueNotifier<String?>(null);

  @override
  void dispose() {
    _searchFocus.dispose();
    _serverGroupRequest.dispose();
    super.dispose();
  }

  List<_Destination> get _destinations => [
    _Destination(
      widget.appState.tr('home'),
      Icons.home_outlined,
      HomePage(controller: widget.controller, appState: widget.appState),
    ),
    _Destination(
      widget.appState.tr('servers'),
      Icons.dns_outlined,
      ServersPage(
        searchFocusNode: _searchFocus,
        appState: widget.appState,
        groupRequest: _serverGroupRequest,
      ),
    ),
    _Destination(
      widget.appState.tr('subscriptions'),
      Icons.rss_feed_outlined,
      SubscriptionsPage(
        appState: widget.appState,
        onViewNodes: (sub) {
          _serverGroupRequest.value = sub.name;
          setState(() => _index = 1);
        },
      ),
    ),
    _Destination(
      widget.appState.tr('settings'),
      Icons.settings_outlined,
      SettingsPage(
        appState: widget.appState,
        controller: widget.controller,
        coresDir: '${hopStarDataDir()}${Platform.pathSeparator}cores',
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < HopLayout.navNarrowBreakpoint;
        return CallbackShortcuts(
          bindings: {
            for (var i = 0; i < 4; i++)
              SingleActivator(
                [
                  LogicalKeyboardKey.digit1,
                  LogicalKeyboardKey.digit2,
                  LogicalKeyboardKey.digit3,
                  LogicalKeyboardKey.digit4,
                ][i],
                control: true,
              ): () =>
                  setState(() => _index = i),
            const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
              setState(() => _index = 1);
              _searchFocus.requestFocus();
            },
          },
          child: Focus(
            autofocus: true,
            child: Scaffold(
              body: HopBackground(
                child: Row(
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
              ),
            ),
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
      color: HopColors.bottom,
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: narrow
                ? Image.asset(
                    'assets/icon/hopstar-icon.png',
                    width: 32,
                    height: 32,
                  )
                : Row(
                    children: [
                      Icon(
                        Icons.star,
                        color: Theme.of(context).colorScheme.primary,
                        size: 26,
                      ),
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
              '版本 0.2.0\nWindows 版',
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
    final color = selected
        ? Theme.of(context).colorScheme.primary
        : HopColors.textMuted;
    return Material(
      color: selected
          ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.14)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        hoverColor: HopColors.surface2,
        focusColor: Theme.of(context).colorScheme.primary
            .withValues(alpha: 0.18),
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
