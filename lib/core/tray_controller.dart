import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../config/config_generator.dart';
import '../theme/hop_theme.dart';
import 'connection_controller.dart';

/// 托盘菜单项规格（纯数据，可测；与平台插件解耦）。
class TrayMenuSpec {
  const TrayMenuSpec({
    required this.key,
    required this.label,
    this.checked,
    this.children = const [],
  });

  final String key;
  final String label;
  final bool? checked;
  final List<TrayMenuSpec> children;
}

/// 按连接状态与路由模式生成托盘菜单：
/// 显示窗口 / 连接开关 / 模式切换（绕过大陆·全局·直连）/ 退出。
List<TrayMenuSpec> buildTrayMenuSpecs({
  required HopConnectionState state,
  required RouteMode routeMode,
}) {
  final toggleLabel = switch (state) {
    HopConnectionState.connected => '断开连接',
    HopConnectionState.connecting => '取消连接',
    HopConnectionState.broken => '重试连接',
    HopConnectionState.disconnected => '连接',
  };
  return [
    const TrayMenuSpec(key: 'show', label: '显示窗口'),
    TrayMenuSpec(key: 'toggle', label: toggleLabel),
    TrayMenuSpec(
      key: 'mode',
      label: '模式切换',
      children: [
        for (final mode in RouteMode.values)
          TrayMenuSpec(
            key: 'mode:${mode.name}',
            label: mode.label,
            checked: mode == routeMode,
          ),
      ],
    ),
    const TrayMenuSpec(key: 'exit', label: '退出'),
  ];
}

/// 托盘与窗口最小闭环（Windows）【未真机验证】。
///
/// - 托盘图标与 exe/桌面/开始菜单/卸载同源（app_icon.ico）；
/// - Explorer 重启恢复：tray_manager 插件监听 TaskbarCreated
///   消息重建图标（插件源码已核），真机验见验证清单第 6 项；
/// - 关闭窗口最小化到托盘，托盘「退出」才真正退出并断开连接、
///   恢复系统代理，避免残留。
class TrayController with TrayListener, WindowListener {
  TrayController({required this.controller, required this.onToggleConnect});

  final ConnectionController controller;

  /// 托盘连接开关回调（首页同源逻辑，含演示数据拒绝等判读）。
  final Future<void> Function() onToggleConnect;

  bool _initialized = false;

  Future<void> init() async {
    if (!Platform.isWindows || _initialized) return;
    _initialized = true;
    await windowManager.ensureInitialized();
    await windowManager.setSize(const Size(1180, 760));
    await windowManager.setMinimumSize(const Size(960, 640));
    await windowManager.setPreventClose(true);
    windowManager.addListener(this);
    trayManager.addListener(this);
    await trayManager.setIcon('assets/icon/hopstar-icon.png');
    await _refresh();
    controller.addListener(_refresh);
  }

  Future<void> _refresh() async {
    if (!Platform.isWindows) return;
    await trayManager.setToolTip('HopStar - ${controller.state.label}');
    await trayManager.setContextMenu(
      Menu(
        items: [
          for (final spec in buildTrayMenuSpecs(
            state: controller.state,
            routeMode: controller.routeMode,
          ))
            _toMenuItem(spec),
        ],
      ),
    );
  }

  MenuItem _toMenuItem(TrayMenuSpec spec) {
    return MenuItem(
      key: spec.key,
      label: spec.label,
      type: spec.checked != null ? 'checkbox' : 'normal',
      checked: spec.checked,
      submenu: spec.children.isEmpty
          ? null
          : Menu(items: [for (final c in spec.children) _toMenuItem(c)]),
    );
  }

  @override
  void onTrayIconMouseDown() {
    windowManager.show();
    windowManager.focus();
  }

  @override
  void onTrayIconRightMouseDown() {
    trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    final key = menuItem.key ?? '';
    if (key == 'show') {
      windowManager.show();
      windowManager.focus();
    } else if (key == 'toggle') {
      onToggleConnect();
    } else if (key.startsWith('mode:')) {
      final name = key.substring(5);
      controller.setRouteMode(
        RouteMode.values.firstWhere((m) => m.name == name),
      );
    } else if (key == 'exit') {
      _exit();
    }
  }

  @override
  void onWindowClose() {
    // 关闭窗口最小化到托盘，不退出、不残留半开状态。
    windowManager.hide();
  }

  Future<void> _exit() async {
    await controller.disconnect();
    await trayManager.destroy();
    await windowManager.setPreventClose(false);
    await windowManager.close();
  }
}
