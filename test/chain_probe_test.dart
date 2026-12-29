// 脱敏样例：链路编辑器落库/克隆/失效指明、按链生成配置、
// 探测引擎（本地假 SOCKS + 本地 HTTP，不出网）。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hopstar/config/config_generator.dart';
import 'package:hopstar/import/share_link.dart';
import 'package:hopstar/models/profile.dart';
import 'package:hopstar/probe/probe.dart';
import 'package:hopstar/state/app_state.dart';

NodeProfile fakeNode(String link) => parseShareLink(link, groupId: 'custom');

void main() {
  test('链路增删改克隆落库、失效指明哪一跳、选中解析', () async {
    final dir = await Directory.systemTemp.createTemp('hopstar-chain');
    addTearDown(() => dir.delete(recursive: true));
    final store = '${dir.path}/app-state.json';
    final state = AppState(storePath: store);
    final a = fakeNode(
      'vless://11111111-2222-3333-4444-555555555555@a.example.com:443?security=tls#出口A',
    );
    final b = fakeNode('socks://u:fake@b.example.com:1080#落地B');
    state.importCustomNodes([a, b]);

    expect(
      () => state.upsertChain(
        const ProxyChain(id: 'x', name: '空链', memberIds: []),
      ),
      throwsFormatException,
    );
    state.upsertChain(
      ProxyChain(id: 'c1', name: '演示链', memberIds: [a.id, b.id]),
    );
    // 编辑排序：交换跳序。
    state.upsertChain(
      ProxyChain(id: 'c1', name: '演示链', memberIds: [b.id, a.id]),
    );
    expect(state.chains.single.memberIds, [b.id, a.id]);
    state.upsertChain(
      ProxyChain(id: 'c1', name: '演示链', memberIds: [a.id, b.id]),
    );

    final copy = state.cloneChain('c1');
    expect(copy.name, '演示链 副本');
    expect(copy.memberIds, [a.id, b.id]);
    state.deleteChain(copy.id);
    expect(state.chains.length, 1);

    state.selectChain('c1');
    expect(state.resolveSelectedChainMembers().map((n) => n.name), [
      '出口A',
      '落地B',
    ]);

    // 成员失效：指明第几跳，不静默少跳。
    state.upsertChain(
      ProxyChain(id: 'c1', name: '演示链', memberIds: [a.id, 'gone-id']),
    );
    expect(state.chainErrors(state.chains.single).single, contains('第 2 跳'));
    expect(
      () => state.resolveSelectedChainMembers(),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('第 2 跳'),
        ),
      ),
    );

    // 落库重读：链路与选中保留。
    state.upsertChain(
      ProxyChain(id: 'c1', name: '演示链', memberIds: [a.id, b.id]),
    );
    final reloaded = AppState(storePath: store)..load();
    expect(reloaded.chains.single.name, '演示链');
    expect(reloaded.selectedChainId, 'c1');
    expect(reloaded.resolveSelectedChainMembers().length, 2);
  });

  test('按链生成：SOCKS5 落地 detour 关 mux、AnyTLS 整链 sing-box', () {
    final exit = fakeNode(
      'vless://11111111-2222-3333-4444-555555555555@a.example.com:443?security=tls#出口A',
    );
    final landing = fakeNode('socks://u:fake@b.example.com:1080#落地B');
    final xray = generateXrayConfig(
      members: [exit, landing],
      mode: RouteMode.bypass,
    );
    final outbounds = (xray['outbounds'] as List).cast<Map>();
    expect(outbounds[1]['proxySettings'], {'tag': 'proxy-0'});
    expect(outbounds[1].containsKey('mux'), isFalse);

    final anytls = fakeNode('anytls://fake@any.example.com:443#AnyTLS跳');
    final singBox = generateSingBoxConfig(
      members: [exit, anytls, landing],
      mode: RouteMode.global,
    );
    final sbOut = (singBox['outbounds'] as List).cast<Map>();
    expect(sbOut[1]['detour'], 'proxy-0');
    expect(sbOut[2]['detour'], 'proxy-1');
    expect(
      () => generateXrayConfig(members: [anytls], mode: RouteMode.global),
      throwsA(isA<ConfigException>()),
    );
  });

  test('探测：节点延迟本地实测、不可达区分未知', () async {
    final server = await ServerSocket.bind('127.0.0.1', 0);
    addTearDown(server.close);
    server.listen((socket) => socket.destroy());
    final node = NodeProfile(
      id: 'n1',
      type: NodeType.socks,
      name: '本地假节点',
      address: '127.0.0.1',
      port: server.port,
    );
    final ok = await measureNodeLatency(node);
    expect(ok.measured, isTrue);
    expect(ok.ms, greaterThanOrEqualTo(0));

    final dead = NodeProfile(
      id: 'n2',
      type: NodeType.socks,
      name: '死节点',
      address: '127.0.0.1',
      port: 1,
    );
    final bad = await measureNodeLatency(
      dead,
      timeout: const Duration(seconds: 2),
    );
    expect(bad.measured, isFalse);
    expect(bad.unreachable, isTrue);
  });

  test('探测：经假 SOCKS 出口 IP 质量与服务、出口延迟', () async {
    // 本地 HTTP 目标（假 IP 质量源）。
    final http = await HttpServer.bind('127.0.0.1', 0);
    addTearDown(() => http.close(force: true));
    var requestCount = 0;
    http.listen((request) {
      requestCount++;
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'ip': '203.0.113.7', 'score': 88}))
        ..close();
    });
    // 假 SOCKS5：无认证，CONNECT 一律转发到本地 HTTP。
    final socks = await ServerSocket.bind('127.0.0.1', 0);
    addTearDown(socks.close);
    socks.listen((client) async {
      final buffer = <int>[];
      var stage = 0;
      Socket? upstream;
      client.listen((chunk) async {
        if (stage == 2) {
          upstream?.add(chunk);
          return;
        }
        buffer.addAll(chunk);
        if (stage == 0 && buffer.length >= 3) {
          buffer.clear();
          stage = 1;
          client.add([0x05, 0x00]);
        } else if (stage == 1 && buffer.length >= 5) {
          final hostLen = buffer[4];
          if (buffer.length < 5 + hostLen + 2) return;
          buffer.clear();
          stage = 2;
          upstream = await Socket.connect('127.0.0.1', http.port);
          client.add([0x05, 0x00, 0x00, 0x01, 127, 0, 0, 1, 0, 80]);
          upstream!.listen(client.add, onDone: client.destroy);
        }
      }, onDone: () => upstream?.destroy());
    });

    final quality = await probeIpQuality([
      IpQualitySource(
        name: '假源',
        url: Uri.parse('http://quality.example.test/ip'),
        jsonField: 'ip',
      ),
      IpQualitySource(
        name: '缺字段源',
        url: Uri.parse('http://quality.example.test/ip'),
        jsonField: 'nope',
      ),
    ], socksPort: socks.port);
    expect(quality[0].value, '203.0.113.7', reason: quality[0].error ?? '');
    expect(quality[1].value, isNull);

    final services = await probeServices([
      const ServiceCheck(name: '假服务', host: 'svc.example.test'),
    ], socksPort: socks.port);
    expect(services.single.reachable, isTrue);
    expect(services.single.ms, isNotNull);

    // 出口延迟新口径：generate_204 预热 1 次丢弃 + 三次串行中位数，
    // 共 4 次请求复用同一连接。
    final before = requestCount;
    final exit = await measureExitLatency204(
      url: 'http://svc.example.test/generate_204',
      fallbackUrl: 'http://svc.example.test/generate_204',
      socksPort: socks.port,
    );
    expect(exit.measured, isTrue, reason: exit.error ?? '');
    expect(requestCount - before, 4);

    // 直连模式不测出口延迟。
    final direct = await measureExitLatency204(directMode: true);
    expect(direct.measured, isFalse);
    expect(direct.error, contains('未测'));

    // 出口不通（无 SOCKS 监听）：未知不推定、不回退直连。
    final down = await probeServices(
      [const ServiceCheck(name: '假服务', host: 'svc.example.test')],
      socksPort: 1,
      timeout: const Duration(seconds: 2),
    );
    expect(down.single.reachable, isNull);
  });

  test('清单：12 源、13 服务、Bilibili 只直连或未知', () async {
    expect(ipQualitySources.length, 12);
    expect(serviceChecks.length, 13);
    expect(nativeBroadcastSources.length, 2);
    final bili = await probeServices(
      serviceChecks.where((c) => c.directOnly).toList(),
      socksPort: 1,
    );
    expect(bili.single.reachable, isNull);
    expect(bili.single.note, '只直连或未知');
  });

  test('DoH 竞速：快端点胜出、全失败旧缓存兜底、无缓存报错', () async {
    Future<HttpServer> dohServer(String ip, Duration delay) async {
      final server = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        await Future<void>.delayed(delay);
        request.response
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'Answer': [
                {'type': 1, 'data': ip},
              ],
            }),
          )
          ..close();
      });
      return server;
    }

    final slow = await dohServer(
      '192.0.2.1',
      const Duration(milliseconds: 400),
    );
    final fast = await dohServer('192.0.2.2', Duration.zero);
    final cache = DohCache();
    final ip = await resolveNodeDomain(
      'node.example.test',
      endpoints: [
        'http://127.0.0.1:${slow.port}/dns-query',
        'http://127.0.0.1:${fast.port}/dns-query',
      ],
      cache: cache,
    );
    expect(ip, '192.0.2.2');
    expect(cache.entries['node.example.test'], '192.0.2.2');

    // 全失败（端口 1 无监听）：旧缓存兜底。
    final cached = await resolveNodeDomain(
      'node.example.test',
      endpoints: const ['http://127.0.0.1:1/dns-query'],
      cache: cache,
      timeout: const Duration(seconds: 1),
    );
    expect(cached, '192.0.2.2');

    // 无缓存明确报错，不回退明文。
    expect(
      () => resolveNodeDomain(
        'other.example.test',
        endpoints: const ['http://127.0.0.1:1/dns-query'],
        cache: DohCache(),
        timeout: const Duration(seconds: 1),
      ),
      throwsA(isA<SocketException>()),
    );
    // IP 字面量直通。
    expect(await resolveNodeDomain('203.0.113.9'), '203.0.113.9');
  });
}
