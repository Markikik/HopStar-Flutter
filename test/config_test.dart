import 'package:flutter_test/flutter_test.dart';
import 'package:hopstar/config/config_generator.dart';
import 'package:hopstar/models/profile.dart';

NodeProfile node(
  String id,
  NodeType type, {
  String transport = 'tcp',
  String tls = '',
  Map<String, Object?> raw = const {},
}) {
  return NodeProfile(
    id: id,
    type: type,
    name: '节点$id',
    address: 'example.com',
    port: 443,
    credential: 'secret-$id',
    transport: transport,
    tlsSecurity: tls,
    rawFields: raw,
  );
}

void main() {
  test('单节点 VLESS 生成 Xray 配置，绕过大陆规则', () {
    final config = generateXrayConfig(
      members: [node('a', NodeType.vless, tls: 'tls')],
      mode: RouteMode.bypass,
    );
    final outbounds = config['outbounds']! as List;
    expect((outbounds.first as Map)['protocol'], 'vless');
    final rules = (config['routing']! as Map)['rules'] as List;
    expect(rules.any((r) => (r as Map)['outboundTag'] == 'direct'), isTrue);
    expect(config['dns'], isNotNull);
  });

  test('链式 SOCKS5 落地：detour 串跳且落地关 mux', () {
    final front = node('a', NodeType.vless, tls: 'tls');
    final landing = node('b', NodeType.socks, raw: {'username': 'u'});
    final config = generateXrayConfig(
      members: [front, landing],
      mode: RouteMode.global,
    );
    final outbounds = (config['outbounds']! as List).cast<Map>();
    expect(outbounds[1]['proxySettings'], {'tag': 'proxy-0'});
    expect(outbounds[1].containsKey('mux'), isFalse);
    expect(muxEnabledFor(landing, isLanding: true), isFalse);
    expect(
      muxEnabledFor(
        node('c', NodeType.vless, transport: 'xhttp'),
        isLanding: false,
      ),
      isFalse,
    );
  });

  test('缺成员报错指明，Trojan security=none 拦截', () {
    const chain = ProxyChain(id: 'c1', name: '演示链', memberIds: ['x']);
    expect(
      () => resolveChainMembers(chain, const {}),
      throwsA(isA<ConfigException>()),
    );
    expect(
      () => generateXrayConfig(
        members: [node('t', NodeType.trojan, tls: 'none')],
        mode: RouteMode.global,
      ),
      throwsA(isA<ConfigException>()),
    );
  });

  test('AnyTLS 进链走 sing-box detour，Xray 生成拒绝', () {
    final front = node('a', NodeType.vless, tls: 'tls');
    final anytls = node('b', NodeType.anytls, tls: 'tls');
    expect(
      () =>
          generateXrayConfig(members: [front, anytls], mode: RouteMode.global),
      throwsA(isA<ConfigException>()),
    );
    final config = generateSingBoxConfig(
      members: [front, anytls],
      mode: RouteMode.bypass,
    );
    final outbounds = (config['outbounds']! as List).cast<Map>();
    expect(outbounds[1]['type'], 'anytls');
    expect(outbounds[1]['detour'], 'proxy-0');
    final dns = config['dns']! as Map;
    expect(dns['strategy'], 'ipv4_only');
  });

  test('订阅更新不删链式与自定义节点，失效成员提示', () {
    final custom = node(
      'custom-1',
      NodeType.vless,
    ).copyWith(groupId: customGroupId);
    final oldSub = node('sub-1', NodeType.vless).copyWith(groupId: 'sub');
    const chain = ProxyChain(
      id: 'c1',
      name: '演示链',
      memberIds: ['custom-1', 'sub-1'],
    );
    final result = applySubscriptionUpdate(
      subscriptionId: 'sub',
      currentNodes: [custom, oldSub],
      fetchedNodes: [node('sub-2', NodeType.trojan, tls: 'tls')],
      chains: [chain],
    );
    expect(result.chains, [chain]);
    expect(result.nodes.map((n) => n.id), contains('custom-1'));
    expect(result.missingMemberNames, ['节点sub-1']);
  });

  test('节点 JSON 往返不丢 rawFields，订阅用量解析', () {
    final original = node(
      'a',
      NodeType.tuic,
      tls: 'tls',
      raw: {'uuid': 'u-1', 'congestion': 'bbr'},
    );
    final restored = NodeProfile.fromJson(original.toJson());
    expect(restored.rawFields['congestion'], 'bbr');
    expect(restored.type, NodeType.tuic);

    final sub = Subscription.fromUserinfo(
      id: 's1',
      name: '演示订阅',
      url: 'https://example.com/sub',
      userinfo: 'upload=100; download=200; total=1000; expire=1893456000',
    );
    expect(sub.totalBytes, 1000);
    expect(sub.expireAt, isNotNull);
  });

  test('自定义配置防泄露注入带警告', () {
    final config = generateSingBoxConfig(
      members: [node('a', NodeType.anytls, tls: 'tls')],
      mode: RouteMode.global,
    );
    final warnings = injectAntiLeakProtection(config);
    expect(warnings.single, contains('不保证'));
    final rules = ((config['route']! as Map)['rules'] as List).cast<Map>();
    expect(rules.first['protocol'], 'stun');
  });
}
