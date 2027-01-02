import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hopstar/main.dart';
import 'package:hopstar/models/profile.dart';
import 'package:hopstar/state/app_state.dart';

void main() {
  testWidgets('四页导航可切换', (tester) async {
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      HopStarApp(controller: createConnectionController()),
    );

    expect(find.text('HopStar'), findsWidgets);
    expect(find.text('未连接'), findsWidgets);
    await tester.tap(find.text('服务器').first);
    await tester.pump();
    expect(find.text('演示节点 01'), findsOneWidget);

    await tester.tap(find.text('订阅').first);
    await tester.pump();
    expect(find.byTooltip('添加订阅'), findsOneWidget);
    expect(find.byTooltip('粘贴导入节点'), findsOneWidget);
    expect(find.byTooltip('从文件导入节点'), findsOneWidget);

    await tester.tap(find.text('设置').first);
    await tester.pump();
    // 设置二级分类：点分类进二级页看真实内容。
    // 设置分类名对齐 Android 六类。
    expect(find.text('选一个分类，日常不用改'), findsOneWidget);
    expect(find.text('设置'), findsWidgets);
    for (final title in ['路由规则', '连接与分应用', 'DNS 防泄露', '界面', '高级与订阅备份', '关于']) {
      expect(find.text(title), findsOneWidget);
    }
    await tester.tap(find.text('界面'));
    await tester.pumpAndSettle();
    expect(find.text('主题色（只换强调色系）'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('高级与订阅备份'));
    await tester.pumpAndSettle();
    expect(find.text('核心二进制'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('下载并校验核心'), 200);
    expect(find.text('下载并校验核心'), findsOneWidget);
  });

  testWidgets('首页连接开关接编排：演示数据明确拒绝不假装连通', (tester) async {
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      HopStarApp(controller: createConnectionController()),
    );

    expect(find.text('当前服务器'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.power_settings_new));
    await tester.pump();
    // 演示数据，不能真实连接：断链 + 明示原因，出口仍未知。
    expect(find.text('断链'), findsWidgets);
    expect(find.textContaining('演示数据，不能真实连接'), findsOneWidget);
    expect(find.text('未知'), findsWidgets);
    expect(find.textContaining('链路已断，点按重试连接'), findsOneWidget);
  });

  testWidgets('服务器页搜索与分组筛选', (tester) async {
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      HopStarApp(controller: createConnectionController()),
    );

    await tester.tap(find.text('服务器').first);
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'TUIC');
    await tester.pump();
    expect(find.text('演示节点 03'), findsOneWidget);
    expect(find.text('演示节点 01'), findsNothing);
  });

  testWidgets('筛选面板：协议多选真实过滤', (tester) async {
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      HopStarApp(controller: createConnectionController()),
    );
    await tester.tap(find.text('服务器').first);
    await tester.pump();
    await tester.tap(find.text('筛选'));
    await tester.pumpAndSettle();
    expect(find.text('协议（多选）'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilterChip, 'TUIC'));
    await tester.pump();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.text('演示节点 03'), findsOneWidget);
    expect(find.text('演示节点 01'), findsNothing);
    expect(find.text('筛选（1）'), findsOneWidget);
  });

  testWidgets('设置页主题切换真实生效', (tester) async {
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      HopStarApp(controller: createConnectionController()),
    );
    await tester.tap(find.text('设置').first);
    await tester.pump();
    await tester.tap(find.text('界面'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('浅色'));
    await tester.pump();
    final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(materialApp.theme!.brightness, Brightness.light);
  });

  testWidgets('并排审回改：服务器副标题计数、两卡、分组计数、选中勾', (tester) async {
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      HopStarApp(controller: createConnectionController()),
    );
    await tester.tap(find.text('服务器').first);
    await tester.pump();
    expect(find.textContaining('共 4 个节点'), findsOneWidget);
    expect(find.text('新建链式组合'), findsOneWidget);
    expect(find.text('添加落地节点'), findsOneWidget);
    expect(find.text('全部（4）'), findsOneWidget);
    expect(find.text('演示分组甲（2）'), findsOneWidget);
    await tester.tap(find.text('演示节点 01'));
    await tester.pump();
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
  });

  testWidgets('并排审回改：订阅卡首字块、用量进度、双按钮', (tester) async {
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final appState = AppState()
      ..subscriptions = [
        Subscription(
          id: 'sub-demo',
          name: '演示订阅甲',
          url: 'https://example.com/sub',
          uploadBytes: 512 * 1024 * 1024,
          downloadBytes: 3 * 1024 * 1024 * 1024,
          totalBytes: 100 * 1024 * 1024 * 1024,
        ),
      ];
    await tester.pumpWidget(
      HopStarApp(controller: createConnectionController(), appState: appState),
    );
    await tester.tap(find.text('订阅').first);
    await tester.pump();
    expect(find.text('演'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.textContaining('3.5%'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '更新订阅'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, '查看节点'), findsOneWidget);
    expect(find.byTooltip('编辑订阅'), findsOneWidget);
  });

  testWidgets('并排审回改：日志页 Logcat 与绿色导出大按钮', (tester) async {
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      HopStarApp(controller: createConnectionController()),
    );
    await tester.tap(find.text('设置').first);
    await tester.pump();
    await tester.tap(find.text('高级与订阅备份'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看日志'));
    await tester.pumpAndSettle();
    expect(find.text('Logcat'), findsOneWidget);
    expect(find.text('导出日志到下载文件夹'), findsOneWidget);
    expect(find.byTooltip('搜索日志'), findsOneWidget);
    expect(find.byTooltip('复制日志'), findsOneWidget);
    expect(find.byTooltip('清空日志'), findsOneWidget);
    expect(find.byTooltip('刷新日志'), findsOneWidget);
    expect(find.text('导出文件夹'), findsOneWidget);
  });

  testWidgets('第二轮回改：首页副标题、计时、服务器卡与链路累计', (tester) async {
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final appState = AppState()
      ..nodes = const [
        NodeProfile(
          id: 'n1',
          type: NodeType.vless,
          name: '香港演示节点',
          address: 'hk.example.com',
          port: 443,
          groupId: 'sub-demo',
          regionCode: 'HK',
        ),
        NodeProfile(
          id: 'n2',
          type: NodeType.socks,
          name: '落地演示节点',
          address: 'landing.example.com',
          port: 1080,
          groupId: customGroupId,
          regionCode: 'US',
        ),
      ]
      ..chains = const [
        ProxyChain(id: 'c1', name: '演示链路', memberIds: ['n1', 'n2']),
      ]
      ..selectedChainId = 'c1'
      ..nodeLatencyMs = {'n1': 86};
    await tester.pumpWidget(
      HopStarApp(controller: createConnectionController(), appState: appState),
    );
    expect(find.text('Xray 核心·链式代理'), findsOneWidget);
    expect(find.text('--:--:--'), findsOneWidget);
    expect(find.text('链式'), findsOneWidget);
    expect(find.textContaining('检测时间'), findsOneWidget);
    expect(find.textContaining('出口 IP'), findsWidgets);
    expect(find.text('住宅 未测'), findsOneWidget);
    expect(find.text('原生 未测'), findsOneWidget);
    expect(find.text('纯净度 未测'), findsOneWidget);
    expect(find.text('质量详情'), findsOneWidget);
    expect(find.text('累计 86 ms'), findsOneWidget);
    expect(find.text('累计延迟未知'), findsOneWidget);
    expect(find.textContaining('最终出口：未知'), findsOneWidget);
    expect(find.text('下载 / 上传'), findsOneWidget);
    expect(find.text('服务状态（13 项）'), findsOneWidget);
    expect(find.text('今日流量'), findsOneWidget);
    expect(find.text('分组测速'), findsOneWidget);
    expect(find.text('链式代理'), findsOneWidget);
    expect(find.text('IP 质量'), findsOneWidget);
  });

  testWidgets('第二轮回改：服务器顺序、显示行、链式卡与底部按钮', (tester) async {
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final appState = AppState()
      ..subscriptions = const [
        Subscription(
          id: 'sub-demo',
          name: '演示订阅甲',
          url: 'https://example.com/sub?query=demo',
        ),
      ]
      ..nodes = const [
        NodeProfile(
          id: 'n1',
          type: NodeType.vless,
          name: '香港演示节点',
          address: 'hk.example.com',
          port: 443,
          groupId: 'sub-demo',
          regionCode: 'HK',
        ),
      ]
      ..chains = const [
        ProxyChain(id: 'c1', name: '演示链路', memberIds: ['n1']),
      ]
      ..selectedChainId = 'c1';
    await tester.pumpWidget(
      HopStarApp(controller: createConnectionController(), appState: appState),
    );
    await tester.tap(find.text('服务器').first);
    await tester.pump();
    expect(find.text('显示 1/1'), findsOneWidget);
    expect(find.text('排序：默认'), findsOneWidget);
    expect(find.byTooltip('编辑链条'), findsOneWidget);
    expect(find.byTooltip('复制链条'), findsOneWidget);
    expect(find.byTooltip('删除链条'), findsOneWidget);
    expect(find.text('导入'), findsOneWidget);
    expect(find.text('节点延迟 TCP'), findsOneWidget);
    final searchY = tester.getTopLeft(find.byType(TextField)).dy;
    final newChainY = tester.getTopLeft(find.text('新建链式组合')).dy;
    expect(searchY, lessThan(newChainY));
    // 第三轮：新建两卡在分组芯片上方，副标题补点选即切换。
    final chipY = tester.getTopLeft(find.textContaining('全部（')).dy;
    expect(newChainY, lessThan(chipY));
    expect(find.textContaining('点选即切换'), findsOneWidget);
    await tester.tap(find.text('订阅').first);
    await tester.pump();
    expect(find.text('节点按订阅分组，更新后自动同步到服务器列表'), findsOneWidget);
    expect(find.text('https://example.com/***'), findsOneWidget);
    expect(find.text('节点 1 个'), findsOneWidget);
    expect(find.textContaining('上次更新 未更新'), findsOneWidget);
    await tester.tap(find.text('查看节点'));
    await tester.pump();
    expect(find.text('显示 1/1'), findsOneWidget);
  });
}
