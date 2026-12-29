// 本机渲染截图生成器（不是 Windows 真机截图【未真机验证】）。
// 运行：flutter test tool/screenshots_test.dart --update-goldens
// 产物落 docs/screenshots/，统一 1180×760，文件名与图内角标
// 均标明页面名、状态与本机渲染。全部假数据脱敏（example.com
// 演示地址、演示订阅、无真实节点/订阅链接/密钥）；已连接/连接中/
// 断链为状态注入，不代表真实连通；IP 质量/13 服务为未测空态，
// 不编造探测结果。供与 Android 同状态截图逐页并排审。
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hopstar/core/connection_controller.dart';
import 'package:hopstar/core/core_process.dart';
import 'package:hopstar/core/process_runner.dart';
import 'package:hopstar/main.dart';
import 'package:hopstar/models/profile.dart';
import 'package:hopstar/state/app_state.dart';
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
  Duration get elapsed => fakeState == HopConnectionState.connected
      ? const Duration(minutes: 12, seconds: 34)
      : Duration.zero;
}

/// 假数据种子：演示订阅/节点/链路/日志，地址全 example.com，
/// 凭据为演示占位（详情页打码展示）。无真实数据。
AppState _seeded({
  Brightness brightness = Brightness.dark,
  String accent = '祖母绿',
}) {
  final state = AppState()
    ..brightness = brightness
    ..accentName = accent
    ..subscriptions = [
      Subscription(
        id: 'sub-demo',
        name: '演示订阅甲',
        url: 'https://example.com/subscription-demo',
        updateIntervalHours: 12,
        uploadBytes: 1024 * 1024 * 512,
        downloadBytes: 1024 * 1024 * 1024 * 3,
        totalBytes: 1024 * 1024 * 1024 * 100,
        expireAt: DateTime(2027, 1, 31),
        lastUpdatedAt: DateTime(2026, 12, 29),
      ),
    ]
    ..nodes = const [
      NodeProfile(
        id: 'node-demo-hk',
        type: NodeType.vless,
        name: '香港演示节点',
        address: 'hk.example.com',
        port: 443,
        credential: 'demo-credential-not-real',
        sni: 'hk.example.com',
        groupId: 'sub-demo',
        regionCode: 'HK',
      ),
      NodeProfile(
        id: 'node-demo-jp',
        type: NodeType.trojan,
        name: '日本演示节点',
        address: 'jp.example.com',
        port: 443,
        credential: 'demo-credential-not-real',
        sni: 'jp.example.com',
        groupId: 'sub-demo',
        regionCode: 'JP',
      ),
      NodeProfile(
        id: 'node-demo-landing',
        type: NodeType.socks,
        name: '落地演示节点',
        address: 'landing.example.com',
        port: 1080,
        username: 'demo-user',
        credential: 'demo-credential-not-real',
        groupId: customGroupId,
        regionCode: 'US',
      ),
    ]
    ..chains = const [
      ProxyChain(
        id: 'chain-demo',
        name: '演示链路（出口到落地）',
        memberIds: ['node-demo-hk', 'node-demo-landing'],
      ),
    ]
    ..selectedChainId = 'chain-demo'
    ..nodeLatencyMs = {'node-demo-hk': 86, 'node-demo-jp': 132}
    ..logLines = const [
      '2026-12-29T10:00:00 演示日志：应用启动（假数据）',
      '2026-12-29T10:00:05 演示日志：订阅演示订阅甲更新完成（假数据）',
      '2026-12-29T10:01:00 演示日志：核心配置生成完成（假数据）',
    ];
  return state;
}

Future<void> _loadFonts() async {
  // 本机无 Segoe UI/微软雅黑，载入 Noto Sans CJK 顶替同名字体族，
  // 保证中文不豆腐；Windows 真机字体渲染以真机为准【未真机验证】。
  final candidates = [
    '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc',
    '/tmp/hopfonts/NotoSansSC-Regular.otf',
  ];
  final boldCandidates = [
    '/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc',
    '/tmp/hopfonts/NotoSansSC-Bold.otf',
  ];
  for (final family in [
    'Segoe UI',
    'Roboto',
    'Microsoft YaHei UI',
    'Ubuntu',
    'sans-serif',
  ]) {
    final loader = FontLoader(family);
    for (final path in [...candidates, ...boldCandidates]) {
      final file = File(path);
      if (file.existsSync()) {
        loader.addFont(
          Future.value(ByteData.sublistView(file.readAsBytesSync())),
        );
        break;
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

Widget _framed(ConnectionController controller, String key, AppState appState) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Stack(
      children: [
        HopStarApp(
          key: ValueKey(key),
          controller: controller,
          appState: appState,
        ),
        const Positioned(
          right: 10,
          bottom: 8,
          child: DecoratedBox(
            decoration: BoxDecoration(color: Color(0xCC000000)),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(
                '本机渲染 · 非 Windows 真机截图 · 假数据',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontFamily: 'Segoe UI',
                ),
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
    AppState? appState,
    Future<void> Function(WidgetTester)? act,
  }) async {
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_framed(controller, name, appState ?? _seeded()));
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

  Future<void> nav(WidgetTester t, String label) async {
    await t.tap(find.text(label).first);
    await t.pump(const Duration(milliseconds: 300));
  }

  Future<void> settingsSub(WidgetTester t, String title) async {
    await nav(t, '设置');
    await t.tap(find.text(title).first);
    await t.pumpAndSettle();
  }

  testWidgets('全套本机渲染：首页四态/IP质量、服务器/筛选/节点/链路、订阅、设置一级与全部二级、日志、主题切换', (
    tester,
  ) async {
    // 首页三态加断链（状态注入）。
    await shoot(
      tester,
      '首页-未连接',
      _FakeController(HopConnectionState.disconnected),
    );
    await shoot(
      tester,
      '首页-连接中',
      _FakeController(HopConnectionState.connecting),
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
    // IP 质量与 13 服务卡（未测空态，不编造结果）：滚到首页底部。
    await shoot(
      tester,
      '首页-IP质量与13服务未测态',
      _FakeController(HopConnectionState.connected),
      act: (t) async {
        await t.drag(find.byType(ListView).first, const Offset(0, -900));
        await t.pump(const Duration(milliseconds: 600));
        await t.tap(find.text('IP 质量').last);
        // 已连接计时器周期刷新，pumpAndSettle 永不静止，用固定帧。
        await t.pump(const Duration(milliseconds: 600));
      },
    );
    // 主题色切换效果：浅色加蓝强调色首页。
    await shoot(
      tester,
      '首页-浅色蓝主题',
      _FakeController(HopConnectionState.disconnected),
      appState: _seeded(brightness: Brightness.light, accent: '蓝'),
    );

    // 服务器页与筛选。
    await shoot(
      tester,
      '服务器页',
      _FakeController(HopConnectionState.disconnected),
      act: (t) => nav(t, '服务器'),
    );
    await shoot(
      tester,
      '服务器页-分组筛选状态',
      _FakeController(HopConnectionState.disconnected),
      act: (t) async {
        await nav(t, '服务器');
        await t.tap(find.text('演示订阅甲（2）').first);
        await t.pump(const Duration(milliseconds: 300));
      },
    );
    await shoot(
      tester,
      '服务器页-筛选面板',
      _FakeController(HopConnectionState.disconnected),
      act: (t) async {
        await nav(t, '服务器');
        await t.tap(find.text('筛选'));
        await t.pumpAndSettle();
      },
    );
    // 节点详情与编辑（假节点，凭据打码）。
    await shoot(
      tester,
      '节点详情页',
      _FakeController(HopConnectionState.disconnected),
      act: (t) async {
        await nav(t, '服务器');
        await t.tap(find.byTooltip('节点详情').first);
        await t.pumpAndSettle();
      },
    );
    await shoot(
      tester,
      '节点编辑页',
      _FakeController(HopConnectionState.disconnected),
      act: (t) async {
        await nav(t, '服务器');
        await t.tap(find.byTooltip('节点详情').first);
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('编辑').first);
        await t.pumpAndSettle();
      },
    );
    // 链式组合列表与链编辑器弹窗。
    await shoot(
      tester,
      '链式组合页',
      _FakeController(HopConnectionState.disconnected),
      act: (t) async {
        await nav(t, '服务器');
        await t.tap(find.text('新建链式组合'));
        await t.pumpAndSettle();
      },
    );
    await shoot(
      tester,
      '链编辑器页',
      _FakeController(HopConnectionState.disconnected),
      act: (t) async {
        await nav(t, '服务器');
        await t.tap(find.text('新建链式组合'));
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('编辑').first);
        await t.pumpAndSettle();
      },
    );

    // 订阅页与添加订阅弹窗。
    await shoot(
      tester,
      '订阅页',
      _FakeController(HopConnectionState.disconnected),
      act: (t) => nav(t, '订阅'),
    );
    await shoot(
      tester,
      '订阅-添加订阅弹窗',
      _FakeController(HopConnectionState.disconnected),
      act: (t) async {
        await nav(t, '订阅');
        await t.tap(find.byTooltip('添加订阅'));
        await t.pumpAndSettle();
      },
    );

    // 设置一级与全部二级。
    await shoot(
      tester,
      '设置页',
      _FakeController(HopConnectionState.disconnected),
      act: (t) => nav(t, '设置'),
    );
    // 设置分类名对齐 Android 六类后逐分类出图。
    for (final title in ['路由规则', '连接与分应用', 'DNS 防泄露', '界面', '高级与订阅备份', '关于']) {
      await shoot(
        tester,
        '设置-$title二级页',
        _FakeController(HopConnectionState.disconnected),
        act: (t) => settingsSub(t, title),
      );
    }
    // 日志查看页（假日志）。
    await shoot(
      tester,
      '日志查看页',
      _FakeController(HopConnectionState.disconnected),
      act: (t) async {
        await settingsSub(t, '高级与订阅备份');
        await t.tap(find.text('查看日志'));
        await t.pumpAndSettle();
      },
    );
    // 主题色切换入口态：外观页选蓝加浅色。
    await shoot(
      tester,
      '设置-界面主题色切换态',
      _FakeController(HopConnectionState.disconnected),
      act: (t) async {
        await settingsSub(t, '界面');
        await t.ensureVisible(find.text('浅色').first);
        await t.pump(const Duration(milliseconds: 300));
        await t.tap(find.text('浅色').first);
        await t.pump(const Duration(milliseconds: 300));
        await t.ensureVisible(find.text('蓝').first);
        await t.pump(const Duration(milliseconds: 300));
        await t.tap(find.widgetWithText(ChoiceChip, '蓝'));
        await t.pumpAndSettle();
      },
    );
  });
}
