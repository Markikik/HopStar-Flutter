import 'package:flutter_test/flutter_test.dart';
import 'package:hopstar/config/config_generator.dart';
import 'package:hopstar/models/profile.dart';
import 'package:hopstar/state/app_state.dart';

NodeProfile node({NodeType type = NodeType.vless, String transport = 'tcp'}) =>
    NodeProfile(
      id: 'n1',
      type: type,
      name: '节点',
      address: 'example.com',
      port: 443,
      credential: 'uuid',
      transportType: TransportType.fromLabel(transport),
      tlsSecurityType: TlsSecurity.tls,
    );

void main() {
  test('mux 手动开关关则不注入，WS 自动排除仍生效', () {
    final off = generateXrayConfig(
      members: [node()],
      mode: RouteMode.global,
      options: const ConfigOptions(muxEnabled: false),
    );
    final out = (off['outbounds'] as List).first as Map;
    expect((out['settings'] as Map).containsKey('multiplex'), isFalse);
    expect(muxEnabledFor(node(transport: 'ws'), isLanding: false), isFalse);
  });

  test('DNS 细项：Fake-IP/DoH/IPv6 进 Xray 与 sing-box 配置', () {
    const options = ConfigOptions(
      fakeIpEnabled: false,
      dohEnabled: false,
      ipv6Enabled: true,
    );
    final xray = generateXrayConfig(
      members: [node()],
      mode: RouteMode.bypass,
      options: options,
    );
    final xdns = xray['dns'] as Map;
    expect(xdns.containsKey('fakedns'), isFalse);
    expect(xdns['queryStrategy'], 'UseIP');
    expect(((xdns['servers'] as List).first as Map)['address'], '1.1.1.1');
    final sing = generateSingBoxConfig(
      members: [node(type: NodeType.anytls)],
      mode: RouteMode.bypass,
      options: options,
    );
    final sdns = sing['dns'] as Map;
    expect(sdns['strategy'], 'prefer_ipv4');
    expect(
      (sdns['servers'] as List).any((e) => (e as Map)['type'] == 'fakeip'),
      isFalse,
    );
    expect(((sdns['servers'] as List).first as Map)['type'], 'udp');
  });

  test('自定义规则注入两核心且停用不注入', () {
    const options = ConfigOptions(
      customRules: [
        CustomRule(
          id: 'r1',
          type: CustomRuleType.domainSuffix,
          value: 'example.com',
          action: CustomRuleAction.direct,
        ),
        CustomRule(
          id: 'r2',
          type: CustomRuleType.ipCidr,
          value: '10.0.0.0/8',
          action: CustomRuleAction.block,
          enabled: false,
        ),
      ],
    );
    final xray = generateXrayConfig(
      members: [node()],
      mode: RouteMode.global,
      options: options,
    );
    final xrules = (xray['routing'] as Map)['rules'] as List;
    expect(
      xrules.any(
        (r) =>
            (r as Map)['domain']?.toString().contains('domain:example.com') ==
                true &&
            r['outboundTag'] == 'direct',
      ),
      isTrue,
    );
    expect(xrules.toString().contains('10.0.0.0/8'), isFalse);
    final sing = generateSingBoxConfig(
      members: [node(type: NodeType.anytls)],
      mode: RouteMode.global,
      options: options,
    );
    final srules = (sing['route'] as Map)['rules'] as List;
    expect(srules.any((r) => (r as Map)['domain_suffix'] != null), isTrue);
  });

  test('本地端口可改并校验重复与范围', () {
    const ports = LocalPortConfig(
      socks: 20808,
      localDns: 20853,
      singBoxSidecar: 20811,
      statsApi: 20812,
    );
    final xray = generateXrayConfig(
      members: [node()],
      mode: RouteMode.global,
      options: const ConfigOptions(ports: ports),
    );
    final inbounds = xray['inbounds'] as List;
    expect(
      inbounds.map((e) => (e as Map)['port']),
      containsAll([20808, 20853, 20812]),
    );
    expect(ports.systemProxyServer, 'socks=127.0.0.1:20808');
    expect(
      () => const LocalPortConfig(socks: 10808, localDns: 10808).validate(),
      throwsA(isA<ConfigException>()),
    );
    expect(
      () => const LocalPortConfig(socks: 80).validate(),
      throwsA(isA<ConfigException>()),
    );
  });

  test('规则模式与高级设置备份恢复往返', () {
    final state = AppState()
      ..setRouteMode(RouteMode.global)
      ..setMuxEnabled(false)
      ..setIpv6Enabled(true)
      ..upsertCustomRule(
        const CustomRule(
          id: 'r1',
          type: CustomRuleType.domain,
          value: 'Example.COM',
          action: CustomRuleAction.proxy,
        ),
      );
    final restored = AppState()..restoreBackupJson(state.exportBackupJson());
    expect(restored.routeMode, RouteMode.global);
    expect(restored.muxEnabled, isFalse);
    expect(restored.ipv6Enabled, isTrue);
    expect(restored.customRules.single.value, 'example.com');
  });

  test('日志保留 7 天', () {
    final now = DateTime(2027, 1, 8, 12);
    final lines = [
      '${now.subtract(const Duration(days: 8)).toIso8601String()} 旧',
      '${now.subtract(const Duration(days: 6)).toIso8601String()} 新',
      '无时间戳旧行',
    ];
    expect(AppState.pruneLogs(lines, now), hasLength(2));
  });

  test('自定义规则校验拒绝坏域名与坏网段', () {
    expect(
      () => CustomRule.validateValue(CustomRuleType.domain, 'not a domain'),
      throwsFormatException,
    );
    expect(
      () => CustomRule.validateValue(CustomRuleType.ipCidr, '999.0.0.0/8'),
      throwsFormatException,
    );
  });
}
