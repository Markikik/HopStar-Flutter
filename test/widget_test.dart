import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hopstar/main.dart';

void main() {
  testWidgets('四页导航可切换', (tester) async {
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      HopStarApp(controller: createConnectionController()),
    );

    expect(find.text('未连接'), findsOneWidget);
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
    expect(find.text('外观'), findsOneWidget);
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();
    expect(find.text('主题色（只换强调色系）'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('核心二进制'));
    await tester.pumpAndSettle();
    expect(find.text('下载并校验核心'), findsOneWidget);
  });

  testWidgets('首页连接开关接编排：演示数据明确拒绝不假装连通', (tester) async {
    tester.view.physicalSize = const Size(1180, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      HopStarApp(controller: createConnectionController()),
    );

    expect(find.text('未连接'), findsOneWidget);
    await tester.tap(find.text('连接'));
    await tester.pump();
    // 演示数据，不能真实连接：断链 + 明示原因，出口仍未知。
    expect(find.text('断链'), findsOneWidget);
    expect(find.textContaining('演示数据，不能真实连接'), findsOneWidget);
    expect(find.text('未知'), findsWidgets);
    expect(find.text('重试连接'), findsOneWidget);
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
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('浅色'));
    await tester.pump();
    final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(materialApp.theme!.brightness, Brightness.light);
  });
}
