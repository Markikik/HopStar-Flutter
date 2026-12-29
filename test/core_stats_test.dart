import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hopstar/config/config_generator.dart';
import 'package:hopstar/core/core_stats.dart';
import 'package:hopstar/models/profile.dart';
import 'package:hopstar/probe/probe.dart';

NodeProfile node(String id, NodeType type) => NodeProfile(
  id: id,
  type: type,
  name: '节点$id',
  address: 'example.com',
  port: 443,
  credential: 'secret-$id',
  tlsSecurityType: TlsSecurity.tls,
);

void main() {
  test('Xray 配置注入 stats/StatsService/api 入站与路由', () {
    final config = generateXrayConfig(
      members: [node('a', NodeType.vless), node('b', NodeType.socks)],
      mode: RouteMode.global,
    );
    expect(config['stats'], isA<Map>());
    expect((config['api']! as Map)['services'], ['StatsService']);
    final system = ((config['policy']! as Map)['system']! as Map);
    expect(system['statsOutboundUplink'], isTrue);
    expect(system['statsOutboundDownlink'], isTrue);
    final inbounds = (config['inbounds']! as List).cast<Map>();
    final apiIn = inbounds.firstWhere((i) => i['tag'] == 'api-in');
    expect(apiIn['port'], LocalPorts.statsApi);
    expect(apiIn['listen'], '127.0.0.1');
    final rules = ((config['routing']! as Map)['rules']! as List).cast<Map>();
    expect(rules.first['outboundTag'], 'api');
  });

  test('sing-box 配置注入 clash_api 统计端口', () {
    final config = generateSingBoxConfig(
      members: [node('a', NodeType.anytls)],
      mode: RouteMode.global,
    );
    final clashApi = ((config['experimental']! as Map)['clash_api']! as Map);
    expect(clashApi['external_controller'], '127.0.0.1:${LocalPorts.statsApi}');
  });

  test('Xray statsquery 解析：只取主出站、零值省略按 0、缺项未知', () {
    const output = '''
{"stat":[
 {"name":"outbound>>>proxy-0>>>traffic>>>uplink","value":999},
 {"name":"outbound>>>proxy-1>>>traffic>>>uplink","value":68},
 {"name":"outbound>>>proxy-1>>>traffic>>>downlink"}
]}''';
    final counter = parseXrayStatsQuery(output, 'proxy-1');
    expect(counter!.uplink, 68);
    expect(counter.downlink, 0);
    expect(parseXrayStatsQuery(output, 'proxy-9'), isNull);
    expect(parseXrayStatsQuery('不是 JSON', 'proxy-1'), isNull);
  });

  test('sing-box /connections 解析全局总量、缺字段未知', () {
    final counter = parseSingBoxConnections(
      '{"connections":[],"downloadTotal":1069,"uploadTotal":68}',
    );
    expect(counter!.total, 1137);
    expect(parseSingBoxConnections('{"connections":[]}'), isNull);
  });

  test('流量差分：基线/速率/会话、回退重置、读不到未知', () {
    final sampler = TrafficSampler();
    final t0 = DateTime(2026, 12, 29, 10);
    final first = sampler.add(
      const TrafficCounter(uplink: 100, downlink: 200),
      t0,
    );
    expect(first!.sessionTotalBytes, 0);
    expect(first.uplinkRateBps, isNull);
    final second = sampler.add(
      const TrafficCounter(uplink: 1124, downlink: 2248),
      t0.add(const Duration(seconds: 2)),
    );
    expect(second!.uplinkRateBps, 512);
    expect(second.downlinkRateBps, 1024);
    expect(second.sessionTotalBytes, 3072);
    expect(sampler.add(null, t0), isNull);
    final reset = sampler.add(
      const TrafficCounter(uplink: 10, downlink: 20),
      t0.add(const Duration(seconds: 3)),
    );
    expect(reset!.sessionTotalBytes, 0);
    expect(formatRate(1536), '1.5 KB/s');
  });

  test('13 服务串行归因：含糊重试一次、仍含糊出口未知', () async {
    // 本地假 SOCKS：接受 CONNECT 后回固定 HTTP 401。
    final socks = await FakeSocksHttp.start(status: 401);
    addTearDown(socks.close);
    final check = ServiceCheck(
      name: 'ChatGPT',
      host: 'api.example.test',
      url: Uri.parse('http://api.example.test/v1/models'),
    );

    // 计数恒定：两次探测都含糊，出口未知（重试确有发生）。
    var reads = 0;
    final ambiguous = await probeServices(
      [check],
      socksPort: socks.port,
      outboundCounter: () async {
        reads++;
        return 100;
      },
    );
    expect(ambiguous.single.reachable, isTrue);
    expect(ambiguous.single.exitAttributed, isFalse);
    expect(ambiguous.single.note, contains('出口未知'));
    expect(reads, 4); // 两轮 × 前后各读一次
    expect(socks.requests, 2);

    // 首轮无增长、重试轮增长：归因成功。
    final values = [100, 100, 100, 250];
    var index = 0;
    final retried = await probeServices(
      [check],
      socksPort: socks.port,
      outboundCounter: () async => values[index++],
    );
    expect(retried.single.exitAttributed, isTrue);
    expect(retried.single.note, contains('出口已归因'));
  });
}

/// 本地假 SOCKS：CONNECT 后读 HTTP 请求头，回固定状态码。
class FakeSocksHttp {
  FakeSocksHttp(this._server, this.status);
  final ServerSocket _server;
  final int status;
  int requests = 0;
  int get port => _server.port;

  static Future<FakeSocksHttp> start({required int status}) async {
    final server = await ServerSocket.bind('127.0.0.1', 0);
    final fake = FakeSocksHttp(server, status);
    server.listen(fake._handle);
    return fake;
  }

  void _handle(Socket client) {
    final buffer = <int>[];
    var stage = 0;
    client.listen(
      (chunk) {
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
          client.add([0x05, 0x00, 0x00, 0x01, 127, 0, 0, 1, 0, 80]);
        } else if (stage == 2) {
          final text = String.fromCharCodes(buffer);
          if (!text.contains('\r\n\r\n')) return;
          buffer.clear();
          requests++;
          client.write(
            'HTTP/1.1 $status Unauthorized\r\nContent-Length: 0\r\n'
            'Connection: close\r\n\r\n',
          );
          client.flush().then((_) => client.destroy());
        }
      },
      onDone: client.destroy,
      onError: (_) => client.destroy(),
    );
  }

  Future<void> close() => _server.close();
}
