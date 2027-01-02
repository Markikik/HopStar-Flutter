import 'package:flutter_test/flutter_test.dart';
import 'package:hopstar/config/config_generator.dart';
import 'package:hopstar/core/core_types.dart';
import 'package:hopstar/models/profile.dart';
import 'package:hopstar/probe/probe.dart';
import 'package:hopstar/state/app_state.dart';

NodeProfile node({
  NodeType type = NodeType.vless,
  String transport = 'tcp',
  String security = 'reality',
}) => NodeProfile(
  id: 'n',
  type: type,
  name: '测试',
  address: 'example.com',
  port: 443,
  credential: 'uuid',
  transportType: TransportType.fromLabel(transport),
  tlsSecurityType: TlsSecurity.fromLabel(security),
  sni: 'sni.example.com',
  flow: 'xtls-rprx-vision',
  path: '/p',
  host: 'host.example.com',
  serviceName: 'svc',
  alpn: const ['h2'],
  fingerprint: 'chrome',
  publicKey: 'pbk',
  shortId: 'sid',
);

Map<String, Object?> outbound(Map<String, Object?> c) =>
    ((c['outbounds'] as List).first as Map).cast<String, Object?>();

void main() {
  test('Reality/grpc/xhttp/httpupgrade/flow/fp/alpn 全生成', () {
    final reality = generateXrayConfig(
      members: [node()],
      mode: RouteMode.global,
    );
    final o = outbound(reality);
    expect((o['settings'] as Map)['flow'], 'xtls-rprx-vision');
    final stream = (o['streamSettings'] as Map).cast<String, Object?>();
    expect((stream['realitySettings'] as Map)['publicKey'], 'pbk');
    expect((stream['realitySettings'] as Map)['shortId'], 'sid');

    for (final t in ['grpc', 'xhttp', 'httpupgrade', 'ws']) {
      final c = generateXrayConfig(
        members: [node(transport: t, security: 'tls')],
        mode: RouteMode.global,
      );
      final oo = outbound(c);
      // 升级类传输丢弃 flow，mux 不注入（grpc 除外 mux 可注入）。
      expect((oo['settings'] as Map).containsKey('flow'), isFalse, reason: t);
      final st = (oo['streamSettings'] as Map).cast<String, Object?>();
      expect(st.containsKey('${t}Settings'), isTrue, reason: t);
      final tls = (st['tlsSettings'] as Map).cast<String, Object?>();
      expect(tls['fingerprint'], 'chrome');
      expect(tls['alpn'], ['h2']);
    }
  });

  test('Hysteria2 走 sing-box，WireGuard 走 Xray，混链报错', () {
    final hy2 = node(type: NodeType.hysteria2, security: 'tls');
    expect(
      buildCorePlan(
        members: [hy2],
        routeMode: RouteMode.global,
        topology: CoreTopology.dualCore,
      ).kind,
      CoreKind.singBox,
    );
    final wg = node(type: NodeType.wireguard, security: '');
    final plan = buildCorePlan(
      members: [wg],
      routeMode: RouteMode.global,
      topology: CoreTopology.dualCore,
    );
    expect(plan.kind, CoreKind.xray);
    expect(outbound(plan.config)['protocol'], 'wireguard');
    expect(
      () => buildCorePlan(
        members: [hy2, wg],
        routeMode: RouteMode.global,
        topology: CoreTopology.dualCore,
      ),
      throwsA(isA<ConfigException>()),
    );
    expect(
      () => buildCorePlan(
        members: [node(type: NodeType.masque, security: 'tls')],
        routeMode: RouteMode.global,
        topology: CoreTopology.dualCore,
      ),
      throwsA(isA<ConfigException>()),
    );
  });

  test('Xray 计划透传高级选项与私有 IPv6 拦截', () {
    final plan = buildCorePlan(
      members: [node(security: 'tls')],
      routeMode: RouteMode.global,
      topology: CoreTopology.dualCore,
      options: const ConfigOptions(
        muxEnabled: false,
        ports: LocalPortConfig(socks: 18080),
      ),
    );
    final inbounds = (plan.config['inbounds'] as List)
        .cast<Map<String, Object?>>();
    expect(inbounds.any((i) => i['port'] == 18080), isTrue);
    expect(
      (outbound(plan.config)['settings'] as Map).containsKey('multiplex'),
      isFalse,
    );
    final rules = ((plan.config['routing'] as Map)['rules'] as List)
        .cast<Map<String, Object?>>();
    expect(
      rules.any(
        (r) =>
            r['outboundTag'] == 'block' &&
            (r['ip'] as List?)?.contains('fc00::/7') == true,
      ),
      isTrue,
    );
  });

  test('纯净度/住宅/原生判读', () {
    final quality = [
      const IpQualityResult(
        name: 'ip-api.com',
        value: '{"countryCode":"US","proxy":false,"hosting":false}',
      ),
      const IpQualityResult(
        name: 'ipapi.is',
        value:
            '{"is_proxy":false,"is_vpn":false,"is_tor":false,'
            '"is_datacenter":false,"is_abuser":false}',
      ),
      const IpQualityResult(name: 'spamcop.net', value: '未列入'),
    ];
    expect(assessPurity(quality)?.score, 100);
    expect(assessResidential(quality), '住宅倾向');
    expect(
      assessNativeBroadcast(quality, [
        const IpQualityResult(name: 'ARIN RDAP', value: '{"country":"US"}'),
      ]),
      contains('原生倾向'),
    );
    expect(assessPurity(const []), isNull);
  });

  test('日累计跨会话累加与日期清零', () {
    final state = AppState();
    state.addDailyTraffic(100, 200);
    state.addDailyTraffic(50, 50);
    expect(state.todayTrafficBytes, 400);
    state.dailyTrafficDate = '2000-01-01';
    expect(state.todayTrafficBytes, 0);
    state.addDailyTraffic(10, 0);
    expect(state.todayTrafficBytes, 10);
  });
}
