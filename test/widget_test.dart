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
    expect(find.text('添加订阅'), findsOneWidget);
    expect(find.text('导入节点'), findsOneWidget);

    await tester.tap(find.text('设置').first);
    await tester.pump();
    // 设置二级分类：点分类进二级页看真实内容。
    // 设置按 Android 6 分类重组。
    for (final title in [
      '外观与主题',
      '规则与核心',
      '防泄露与探测',
      '日志与备份',
      '系统与自启',
      '关于与更新',
    ]) {
      expect(find.text(title), findsOneWidget);
    }
    await tester.tap(find.text('外观与主题'));
    await tester.pumpAndSettle();
    expect(find.text('主题色（只换强调色系）'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('规则与核心'));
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
    expect(find.text('链路已断，点电源按钮重试连接'), findsOneWidget);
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
    await tester.tap(find.text('外观与主题'));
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
    expect(find.widgetWithText(FilledButton, '更新'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, '编辑'), findsOneWidget);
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
    await tester.tap(find.text('日志与备份'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看日志'));
    await tester.pumpAndSettle();
    expect(find.text('Logcat'), findsOneWidget);
    expect(find.text('导出脱敏日志'), findsOneWidget);
    expect(find.text('导出文件夹'), findsOneWidget);
  });
}
