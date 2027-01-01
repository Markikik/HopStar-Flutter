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
    transportType: TransportType.fromLabel(transport),
    tlsSecurityType: TlsSecurity.fromLabel(tls),
    username: (raw['username'] as String?) ?? '',
    uuid: (raw['uuid'] as String?) ?? '',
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
    expect((outbounds[1]['streamSettings'] as Map)['sockopt'], {
      'dialerProxy': 'proxy-0',
    });
    expect((outbounds[1]['settings'] as Map).containsKey('multiplex'), isFalse);
    expect(muxEnabledFor(landing, isLanding: true), isFalse);
    expect(
      muxEnabledFor(
        node('c', NodeType.vless, transport: 'xhttp'),
        isLanding: false,
      ),
      isFalse,
    );
  });

  test('WS 传输排除 mux：VLESS/VMess 生成配置不注入 multiplex', () {
    for (final type in [NodeType.vless, NodeType.vmess]) {
      final wsNode = node('ws', type, transport: 'ws', tls: 'tls');
      expect(muxEnabledFor(wsNode, isLanding: false), isFalse);
      expect(muxEnabledFor(wsNode, isLanding: true), isFalse);
      final config = generateXrayConfig(
        members: [wsNode],
        mode: RouteMode.global,
      );
      final outbounds = (config['outbounds']! as List).cast<Map>();
      expect(
        (outbounds.first['settings'] as Map).containsKey('multiplex'),
        isFalse,
      );
    }
    // 非 WS 的 VLESS 仍注入 mux，排除不扩大。
    final tcpNode = node('tcp', NodeType.vless, tls: 'tls');
    expect(muxEnabledFor(tcpNode, isLanding: false), isTrue);
    final tcpConfig = generateXrayConfig(
      members: [tcpNode],
      mode: RouteMode.global,
    );
    final tcpOutbounds = (tcpConfig['outbounds']! as List).cast<Map>();
    expect(
      (tcpOutbounds.first['settings'] as Map).containsKey('multiplex'),
      isTrue,
    );
  });

  test('HTTPUpgrade 传输排除 mux：VLESS/VMess 生成配置不注入 multiplex', () {
    for (final type in [NodeType.vless, NodeType.vmess]) {
      final huNode = node('hu', type, transport: 'httpupgrade', tls: 'tls');
      expect(muxEnabledFor(huNode, isLanding: false), isFalse);
      expect(muxEnabledFor(huNode, isLanding: true), isFalse);
      final config = generateXrayConfig(
        members: [huNode],
        mode: RouteMode.global,
      );
      final outbounds = (config['outbounds']! as List).cast<Map>();
      expect(
        (outbounds.first['settings'] as Map).containsKey('multiplex'),
        isFalse,
      );
    }
    // 非 HTTPUpgrade 的 VLESS 仍注入 mux，排除不扩大。
    final tcpNode = node('tcp', NodeType.vless, tls: 'tls');
    expect(muxEnabledFor(tcpNode, isLanding: false), isTrue);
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

  test('本地 DNS 入站 10853：Xray dokodemo-door 与 sing-box hijack', () {
    final xray = generateXrayConfig(
      members: [node('a', NodeType.vless, tls: 'tls')],
      mode: RouteMode.bypass,
    );
    final inbounds = (xray['inbounds']! as List).cast<Map>();
    final dnsIn = inbounds.singleWhere((i) => i['tag'] == 'dns-in');
    expect(dnsIn['port'], LocalPorts.localDns);
    expect(dnsIn['protocol'], 'dokodemo-door');
    final rules = ((xray['routing']! as Map)['rules'] as List).cast<Map>();
    final dnsRule = rules.singleWhere(
      (r) => ((r['inboundTag'] as List?) ?? const []).contains('dns-in'),
    );
    expect(dnsRule['outboundTag'], 'dns-out');

    final singBox = generateSingBoxConfig(
      members: [node('b', NodeType.anytls, tls: 'tls')],
      mode: RouteMode.global,
    );
    final sbInbounds = (singBox['inbounds']! as List).cast<Map>();
    expect(
      sbInbounds.any((i) => i['tag'] == 'dns-in' && i['listen_port'] == 10853),
      isTrue,
    );
    final sbRules = ((singBox['route']! as Map)['rules'] as List).cast<Map>();
    expect(sbRules.first['inbound'], 'dns-in');
    expect(sbRules.first['action'], 'hijack-dns');
    expect((singBox['route']! as Map)['default_domain_resolver'], 'local-doh');
  });

  test('模型强类型：枚举与高级字段往返，rawFields 不丢', () {
    final original = NodeProfile(
      id: 'x',
      type: NodeType.vless,
      name: '强类型节点',
      address: 'example.com',
      port: 443,
      credential: 'uuid-1',
      transportType: TransportType.ws,
      tlsSecurityType: TlsSecurity.reality,
      path: '/ws',
      host: 'cdn.example.com',
      publicKey: 'pk',
      shortId: 'ab',
      regionCode: 'HK',
      rawFields: const {'unknownField': 'keep-me'},
    );
    final restored = NodeProfile.fromJson(original.toJson());
    expect(restored.transportType, TransportType.ws);
    expect(restored.tlsSecurityType, TlsSecurity.reality);
    expect(restored.path, '/ws');
    expect(restored.regionCode, 'HK');
    expect(restored.rawFields['unknownField'], 'keep-me');
  });

  test('sing-box 六集定义补齐：默认实查远程来源七文件', () {
    final config = generateSingBoxConfig(
      members: [node('a', NodeType.anytls, tls: 'tls')],
      mode: RouteMode.bypass,
    );
    final route = config['route']! as Map<String, Object?>;
    final defs = route['rule_set']! as List;
    expect(defs.length, 7);
    final tags = [for (final d in defs) (d as Map)['tag']];
    expect(tags, containsAll(requiredRuleSetTags));
    for (final d in defs) {
      final m = d as Map;
      expect(m['type'], 'remote');
      expect(m['format'], 'binary');
      expect(m['url'], verifiedRuleSetRemoteUrls[m['tag']]);
      expect(m['download_detour'], 'proxy-0');
    }
    // 六集路由落点：ads 拦截、四集代理、cn 直连。
    final rules = (route['rules']! as List).cast<Map>();
    expect(
      rules.any(
        (r) => r['rule_set'] == ruleSetAdsTag && r['action'] == 'reject',
      ),
      isTrue,
    );
    final proxyRule = rules.firstWhere((r) => r['outbound'] == 'proxy-0');
    expect(proxyRule['rule_set'], proxyRuleSetTags);
    expect(
      rules.any(
        (r) =>
            r['outbound'] == 'direct' &&
            (r['rule_set'] as List?)?.contains(ruleSetCnTag) == true,
      ),
      isTrue,
    );
  });

  test('规则集本地注入：localOnly 走本地文件', () {
    final defs = buildRuleSetDefinitions(
      const RuleSetSourceConfig(localOnlyTags: {ruleSetCnTag}),
      downloadDetour: 'proxy-0',
    );
    final cn = defs.firstWhere((d) => d['tag'] == ruleSetCnTag);
    expect(cn['type'], 'local');
    expect(cn['path'], 'rulesets/$ruleSetCnTag.srs');
  });

  test('Xray 六集路由与 TUN 入站生成', () {
    final config = generateXrayConfig(
      members: [node('a', NodeType.vless, tls: 'tls')],
      mode: RouteMode.bypass,
      tun: true,
    );
    final inbounds = (config['inbounds']! as List).cast<Map>();
    final tun = inbounds.firstWhere((i) => i['tag'] == 'tun-in');
    expect(tun['protocol'], 'tun');
    final settings = tun['settings'] as Map;
    expect(settings['autoSystemRoutingTable'], ['0.0.0.0/0', '::/0']);
    expect(settings['autoSystemWfpBlockLeak'], ['dns', 'misconfigtun']);
    final rules = ((config['routing']! as Map)['rules'] as List).cast<Map>();
    expect(
      rules.any(
        (r) =>
            (r['inboundTag'] as List?)?.contains('tun-in') == true &&
            r['outboundTag'] == 'dns-out',
      ),
      isTrue,
    );
    final proxyRule = rules.firstWhere(
      (r) =>
          r['outboundTag'] == 'proxy-0' &&
          (r['domain'] as List?)?.contains('geosite:geolocation-!cn') == true,
    );
    expect(
      proxyRule['domain'],
      containsAll([
        'geosite:category-ai-!cn',
        'geosite:category-entertainment',
        'geosite:category-social-media-!cn',
      ]),
    );
  });

  test('sing-box TUN 入站生成：auto_route 与 strict_route', () {
    final config = generateSingBoxConfig(
      members: [node('a', NodeType.anytls, tls: 'tls')],
      mode: RouteMode.bypass,
      tun: true,
    );
    final inbounds = (config['inbounds']! as List).cast<Map>();
    final tun = inbounds.firstWhere((i) => i['tag'] == 'tun-in');
    expect(tun['type'], 'tun');
    expect(tun['auto_route'], isTrue);
    expect(tun['strict_route'], isTrue);
  });

  test('规则集远程注入：https 定义与非 https 报错', () {
    final config = generateSingBoxConfig(
      members: [node('a', NodeType.tuic, tls: 'tls')],
      mode: RouteMode.bypass,
      ruleSets: const RuleSetSourceConfig(
        remoteUrls: {'geosite-cn': 'https://example.com/geosite-cn.srs'},
      ),
    );
    final defs = (config['route']! as Map)['rule_set']! as List;
    final remote = defs.cast<Map>().firstWhere((d) => d['tag'] == 'geosite-cn');
    expect(remote['type'], 'remote');
    expect(remote['download_detour'], 'proxy-0');
    expect(remote['update_interval'], '24h');
    expect(
      () => buildRuleSetDefinitions(
        const RuleSetSourceConfig(
          remoteUrls: {'geosite-cn': 'http://example.com/x.srs'},
        ),
        downloadDetour: 'proxy-0',
      ),
      throwsFormatException,
    );
  });

  test('规则集缺失清单：只报本地缺失，远程不查', () {
    const source = RuleSetSourceConfig(
      localOnlyTags: {ruleSetAdsTag, ruleSetCnTag},
    );
    final missing = missingLocalRuleSetFiles(
      source,
      exists: (path) => path.endsWith('geosite-cn.srs'),
    );
    expect(missing, ['rulesets/geosite-category-ads-all.srs']);
    expect(missingRuleSetMessage(missing), contains('不静默降级'));
    // 关默认远程且未注入：全部走本地，缺失全报。
    const localAll = RuleSetSourceConfig(useVerifiedRemoteDefaults: false);
    expect(
      missingLocalRuleSetFiles(localAll, exists: (_) => false).length,
      requiredRuleSetTags.length,
    );
  });
}
