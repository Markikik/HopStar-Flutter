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
    expect(find.textContaining('不放假入口'), findsOneWidget);

    await tester.tap(find.text('设置').first);
    await tester.pump();
    expect(find.textContaining('二级分类设置'), findsOneWidget);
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
}
