// 本机渲染截图生成器（不是 Windows 真机截图【未真机验证】）。
// 运行：flutter test tool/screenshots_test.dart --update-goldens
// 产物落 docs/screenshots/，文件名与图内角标均标明本机渲染。
// 假数据脱敏（演示节点），已连接/断链为状态注入，不代表真实连通。
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hopstar/core/connection_controller.dart';
import 'package:hopstar/core/core_process.dart';
import 'package:hopstar/core/process_runner.dart';
import 'package:hopstar/main.dart';
import 'package:hopstar/theme/hop_theme.dart';

class _FakeController extends ConnectionController {
  _FakeController(this.fakeState, {this.fakeError})
    : super(
        coreManager: CoreProcessManager(
          starter: const IoProcessStarter(),
          resolver: CoreBinaryResolver(candidateDirs: const []),
          configDir: Directory.systemTemp.path,
        ),
        proxyGuard: null,
      );

  final HopConnectionState fakeState;
  final String? fakeError;

  @override
  HopConnectionState get state => fakeState;

  @override
  String? get error => fakeError;

  @override
  Duration get elapsed =>
      fakeState == HopConnectionState.connected
          ? const Duration(minutes: 12, seconds: 34)
          : Duration.zero;
}

Future<void> _loadFonts() async {
  // 本机无 Segoe UI/微软雅黑，载入 Noto Sans SC 顶替同名字体族，
  // 保证中文不豆腐；Windows 真机字体渲染以真机为准【未真机验证】。
  for (final family in ['Segoe UI', 'Roboto', 'Microsoft YaHei UI', 'Ubuntu', 'sans-serif']) {
    final loader = FontLoader(family);
    for (final weight in ['Regular', 'Bold']) {
      final file = File('/tmp/hopfonts/NotoSansSC-$weight.otf');
      if (file.existsSync()) {
        loader.addFont(
          Future.value(ByteData.sublistView(file.readAsBytesSync())),
        );
      }
    }
    await loader.load();
  }
  final icons = File(
    '${Platform.environment['HOME']}/sdk/flutter/bin/cache/artifacts/'
    'material_fonts/MaterialIcons-Regular.otf',
  );
  if (icons.existsSync()) {
    final loader = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
    await loader.load();
  }
}

Widget _framed(ConnectionController controller, String key) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Stack(
    children: [
      HopStarApp(key: ValueKey(key), controller: controller),
      const Positioned(
        right: 10,
        bottom: 8,
        child: DecoratedBox(
          decoration: BoxDecoration(color: Color(0xCC000000)),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Text(
              '本机渲染 · 非 Windows 真机截图',
              style: TextStyle(color: Colors.white, fontSize: 12, fontFamily: 'Segoe UI'),
            ),
          ),
        ),
      ),
    ],
    ),
  );
}

void main() {
  setUpAll(_loadFonts);

  Future<void> shoot(
    WidgetTester tester,
    String name,
    ConnectionController controller, {
    Future<void> Function(WidgetTester)? act,
  }) async {
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_framed(controller, name));
    await tester.pump(const Duration(milliseconds: 300));
    if (act != null) {
      await act(tester);
      await tester.pump(const Duration(milliseconds: 300));
    }
    await expectLater(
      find.byType(Stack).first,
      matchesGoldenFile('../docs/screenshots/$name-本机渲染.png'),
    );
  }

  testWidgets('每页本机渲染：首页三状态、服务器、筛选、订阅、设置与二级页、日志、节点详情', (tester) async {
    await shoot(
      tester,
      '首页-未连接',
      _FakeController(HopConnectionState.disconnected),
    );
    await shoot(
      tester,
      '首页-已连接',
      _FakeController(HopConnectionState.connected),
    );
    await shoot(
      tester,
      '首页-断链',
      _FakeController(
        HopConnectionState.broken,
        fakeError: 'Xray 异常退出（退出码 1），系统代理保持指向失效端口防止直连泄露；点断开恢复原值，或重试连接。',
      ),
    );
    await shoot(
      tester,
      '服务器页',
      _FakeController(HopConnectionState.disconnected),
      act: (t) async => t.tap(find.text('服务器').first),
    );
    await shoot(
      tester,
      '服务器页-分组筛选状态',
      _FakeController(HopConnectionState.disconnected),
      act: (t) async {
        await t.tap(find.text('服务器').first);
        await t.pump(const Duration(milliseconds: 200));
        await t.tap(find.text('演示分组甲').first);
      },
    );
    await shoot(
      tester,
      '服务器页-筛选面板',
      _FakeController(HopConnectionState.disconnected),
      act: (t) async {
        await t.tap(find.text('服务器').first);
        await t.pump(const Duration(milliseconds: 200));
        await t.tap(find.text('筛选'));
        await t.pumpAndSettle();
      },
    );
    await shoot(
      tester,
      '节点详情页',
      _FakeController(HopConnectionState.disconnected),
      act: (t) async {
        await t.tap(find.text('服务器').first);
        await t.pump(const Duration(milliseconds: 200));
        await t.tap(find.byTooltip('节点详情').first);
        await t.pumpAndSettle();
      },
    );
    await shoot(
      tester,
      '链路编辑页',
      _FakeController(HopConnectionState.disconnected),
      act: (t) async {
        await t.tap(find.text('服务器').first);
        await t.pump(const Duration(milliseconds: 200));
        await t.tap(find.text('链式组合'));
        await t.pumpAndSettle();
      },
    );
    await shoot(
      tester,
      '订阅页',
      _FakeController(HopConnectionState.disconnected),
      act: (t) async => t.tap(find.text('订阅').first),
    );
    await shoot(
      tester,
      '设置页',
      _FakeController(HopConnectionState.disconnected),
      act: (t) async => t.tap(find.text('设置').first),
    );
    await shoot(
      tester,
      '设置-探测二级页',
      _FakeController(HopConnectionState.disconnected),
      act: (t) async {
        await t.tap(find.text('设置').first);
        await t.pump(const Duration(milliseconds: 200));
        await t.tap(find.text('探测'));
        await t.pumpAndSettle();
      },
    );
    await shoot(
      tester,
      '日志查看页',
      _FakeController(HopConnectionState.disconnected),
      act: (t) async {
        await t.tap(find.text('设置').first);
        await t.pump(const Duration(milliseconds: 200));
        await t.tap(find.text('日志'));
        await t.pumpAndSettle();
        await t.tap(find.text('查看日志'));
        await t.pumpAndSettle();
      },
    );
  });
}
