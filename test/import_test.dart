// 脱敏样例往返测试：全部假凭据/假域名。
// 分享链接解析→导出→再解析字段不丢；Clash YAML 同理；
// 订阅内容三形态识别；更新保链路落库；备份恢复与日志脱敏。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hopstar/import/clash_yaml.dart';
import 'package:hopstar/import/share_link.dart';
import 'package:hopstar/import/subscription_content.dart';
import 'package:hopstar/models/profile.dart';
import 'package:hopstar/state/app_state.dart';

const fakeUuid = '11111111-2222-3333-4444-555555555555';

void expectSameNode(NodeProfile a, NodeProfile b) {
  expect(b.type, a.type);
  expect(b.name, a.name);
  expect(b.address, a.address);
  expect(b.port, a.port);
  expect(b.credential, a.credential);
  expect(b.username, a.username);
  expect(b.uuid, a.uuid);
  expect(b.method, a.method);
  expect(b.transport, a.transport);
  expect(b.sni, a.sni);
  expect(b.flow, a.flow);
  expect(b.path, a.path);
  expect(b.host, a.host);
  expect(b.alpn, a.alpn);
  expect(b.fingerprint, a.fingerprint);
  expect(b.publicKey, a.publicKey);
  expect(b.shortId, a.shortId);
  expect(b.allowInsecure, a.allowInsecure);
}

void main() {
  test('分享链接往返：VLESS Reality/WS、Trojan、TUIC、AnyTLS、HY2', () {
    final links = [
      'vless://$fakeUuid@node.example.com:443?type=tcp&security=reality&sni=www.example.com&fp=chrome&pbk=FAKEPUBLICKEY&sid=ab12&flow=xtls-rprx-vision#假VLESS',
      'vless://$fakeUuid@ws.example.com:8443?type=ws&security=tls&sni=ws.example.com&path=%2Fws&host=cdn.example.com&alpn=h2,http%2F1.1#假WS',
      'trojan://fake-password@tj.example.com:443?security=tls&sni=tj.example.com&allowInsecure=1#假Trojan',
      'tuic://$fakeUuid:fake-pass@tuic.example.com:443?sni=tuic.example.com&alpn=h3&congestion_control=bbr#假TUIC',
      'anytls://fake-pass@any.example.com:443?sni=any.example.com&insecure=1#假AnyTLS',
      'hysteria2://fake-auth@hy2.example.com:443?sni=hy2.example.com&obfs=salamander&obfs-password=fake#假HY2',
      'hysteria://hy.example.com:443?auth=fake&peer=hy.example.com&upmbps=50&downmbps=100#假HY',
      'socks://fake-user:fake-pass@socks.example.com:1080#假SOCKS',
      'http://fake-user:fake-pass@http.example.com:8080#假HTTP',
      'wireguard://FAKEPRIVATEKEY%3D@wg.example.com:51820?publickey=FAKEPUBLIC%3D&address=10.0.0.2%2F32&mtu=1280#假WG',
    ];
    for (final link in links) {
      final node = parseShareLink(link, groupId: 'sub-a');
      final again = parseShareLink(exportShareLink(node), groupId: 'sub-a');
      expectSameNode(node, again);
      expect(again.id, node.id, reason: link);
      // query 全量保留：自定义参数不丢。
      final q1 = (node.rawFields['query'] as Map?) ?? const {};
      final q2 = (again.rawFields['query'] as Map?) ?? const {};
      for (final e in q1.entries) {
        expect(q2[e.key], e.value, reason: '$link 参数 ${e.key}');
      }
    }
  });

  test('分享链接往返：VMess base64 JSON、SS SIP002 与旧版', () {
    final vmessJson = jsonEncode({
      'v': '2',
      'ps': '假VMess',
      'add': 'vm.example.com',
      'port': '443',
      'id': fakeUuid,
      'aid': '0',
      'net': 'ws',
      'type': 'none',
      'host': 'cdn.example.com',
      'path': '/vm',
      'tls': 'tls',
      'sni': 'vm.example.com',
    });
    final vmess = parseShareLink(
      'vmess://${base64.encode(utf8.encode(vmessJson))}',
      groupId: 'sub-a',
    );
    expect(vmess.type, NodeType.vmess);
    expect(vmess.transport, 'ws');
    final vmessAgain = parseShareLink(exportShareLink(vmess), groupId: 'sub-a');
    expectSameNode(vmess, vmessAgain);
    expect((vmessAgain.rawFields['vmess'] as Map)['aid'], '0');

    final ssUser = base64Url
        .encode(utf8.encode('aes-256-gcm:fake-ss-pass'))
        .replaceAll('=', '');
    final ss = parseShareLink(
      'ss://$ssUser@ss.example.com:8388/?plugin=obfs-local%3Bobfs%3Dhttp#假SS',
      groupId: 'sub-a',
    );
    expect(ss.method, 'aes-256-gcm');
    final ssAgain = parseShareLink(exportShareLink(ss), groupId: 'sub-a');
    expectSameNode(ss, ssAgain);
    expect((ssAgain.rawFields['query'] as Map)['plugin'], contains('obfs'));

    final legacy = base64.encode(
      utf8.encode('chacha20-ietf-poly1305:fake@old.example.com:8389'),
    );
    final old = parseShareLink('ss://$legacy#假旧SS', groupId: 'sub-a');
    expect(old.method, 'chacha20-ietf-poly1305');
    expect(old.port, 8389);
  });

  test('MASQUE 标准 scheme 往返 + socks4（Lucika 口径）', () {
    const link =
        'masque://fake-token@mq.example.com:443?sni=mq.example.com&alpn=h3&custom=1#假MASQUE';
    final node = parseShareLink(link, groupId: 'sub-a');
    expect(node.type, NodeType.masque);
    expect(isStandardShareType(NodeType.masque), isTrue);
    final exported = exportShareLink(node);
    expect(exported.startsWith('masque://'), isTrue);
    final again = parseShareLink(exported, groupId: 'sub-a');
    expectSameNode(node, again);
    expect((again.rawFields['query'] as Map)['custom'], '1');
    final socks4 = parseShareLink(
      'socks4://fake-user@s4.example.com:1080#假SOCKS4',
      groupId: 'sub-a',
    );
    expect(socks4.type, NodeType.socks);
    expect(socks4.username, 'fake-user');
  });

  test('无通行格式 4 类非标准 JSON 往返 + Android 配置 JSON 导入', () {
    for (final type in [
      NodeType.custom,
      NodeType.policyGroup,
      NodeType.proxyChain,
      NodeType.customOutbound,
    ]) {
      final node = NodeProfile(
        id: 'x',
        type: type,
        name: '假${type.label}',
        address: 'c.example.com',
        port: 443,
        credential: 'fake',
        rawFields: const {
          'members': ['a', 'b'],
        },
      );
      expect(isStandardShareType(type), isFalse);
      final again = parseShareLink(exportShareLink(node), groupId: 'custom');
      expect(again.type, type);
      expect(again.name, node.name);
      expect((again.rawFields['members'] as List), ['a', 'b']);
    }
    // Android 配置 JSON 明文导入，未知字段不丢。
    final fromJson = parseShareLink(
      jsonEncode({
        'type': 'ProxyChain',
        'name': '假链JSON',
        'address': '',
        'port': 0,
        'members': ['a', 'b'],
        'androidOnlyField': 'keep-me',
      }),
      groupId: 'custom',
    );
    expect(fromJson.type, NodeType.proxyChain);
    expect((fromJson.rawFields['members'] as List), ['a', 'b']);
    expect(fromJson.rawFields['androidOnlyField'], 'keep-me');
    expect(
      () => parseShareLink('{"type":"Nope"}', groupId: 'custom'),
      throwsFormatException,
    );
  });

  test('Clash YAML 受限子集：跳过 dialer-proxy/不支持/缺失并计数', () {
    const yaml = '''
proxies:
  - name: 假VLESS
    type: vless
    server: node.example.com
    port: 443
    uuid: 11111111-2222-3333-4444-555555555555
    network: ws
    tls: true
    servername: node.example.com
    flow: xtls-rprx-vision
    alpn: [h2, http/1.1]
    ws-opts:
      path: /ws
      headers:
        Host: cdn.example.com
    reality-opts:
      public-key: FAKEPUBLICKEY
      short-id: ab12
    udp: true
  - name: 假SS
    type: ss
    server: ss.example.com
    port: 8388
    cipher: aes-256-gcm
    password: fake-ss-pass
    plugin: obfs
    plugin-opts:
      mode: http
      host: cdn.example.com
  - name: 带拨号
    type: trojan
    server: tj.example.com
    port: 443
    password: fake
    dialer-proxy: 假VLESS
  - name: 直连
    type: direct
    server: x.example.com
    port: 443
  - name: 缺端口
    type: trojan
    server: tj.example.com
    password: fake
''';
    final result = parseClashYaml(yaml, groupId: 'sub-a');
    expect(result.nodes.length, 2);
    expect(result.skipped['dialer-proxy'], 1);
    expect(result.skipped['不支持的类型 direct'], 1);
    expect(result.skipped['缺 server/port'], 1);
    final vless = result.nodes.first;
    expect(vless.path, '/ws');
    expect(vless.host, 'cdn.example.com');
    expect(vless.publicKey, 'FAKEPUBLICKEY');
    expect(vless.alpn, ['h2', 'http/1.1']);
    expect((vless.rawFields['clash'] as Map)['udp'], true);

    // 导出再导入往返不丢。
    final again = parseClashYaml(
      exportClashYaml(result.nodes),
      groupId: 'sub-a',
    );
    expect(again.nodes.length, 2);
    expectSameNode(result.nodes[0], again.nodes[0]);
    expectSameNode(result.nodes[1], again.nodes[1]);
    expect(
      ((again.nodes[1].rawFields['clash'] as Map)['plugin-opts']
          as Map)['mode'],
      'http',
    );
  });

  test('订阅内容三形态识别与跳过计数', () {
    const link =
        'vless://11111111-2222-3333-4444-555555555555@node.example.com:443?security=tls#假节点';
    final plain = parseSubscriptionContent(
      '$link\n不是链接\ntrojan://fake@tj.example.com:443#假TJ',
      groupId: 'sub-a',
    );
    expect(plain.format, 'plain-links');
    expect(plain.nodes.length, 2);
    expect(plain.skippedTotal, 1);

    final b64 = parseSubscriptionContent(
      base64.encode(utf8.encode(link)),
      groupId: 'sub-a',
    );
    expect(b64.format, 'base64-links');
    expect(b64.nodes.single.id, plain.nodes.first.id);

    final clash = parseSubscriptionContent(
      'proxies:\n  - {name: 假, type: trojan, server: tj.example.com, port: 443, password: fake}',
      groupId: 'sub-a',
    );
    expect(clash.format, 'clash-yaml');
    expect(clash.nodes.single.type, NodeType.trojan);

    expect(
      () => parseSubscriptionContent('hello world', groupId: 'sub-a'),
      throwsFormatException,
    );
  });

  test('订阅更新保链路落库：稳定 id 重绑、失效提示、自定义保留', () async {
    final dir = await Directory.systemTemp.createTemp('hopstar-test');
    addTearDown(() => dir.delete(recursive: true));
    final store = '${dir.path}/app-state.json';
    final state = AppState(storePath: store);
    const linkA =
        'vless://11111111-2222-3333-4444-555555555555@a.example.com:443?security=tls#节点A';
    const linkB = 'socks://u:fake@b.example.com:1080#落地B';
    final first = parseSubscriptionContent('$linkA\n$linkB', groupId: 'sub-a');
    state.applySubscriptionNodes('sub-a', first.nodes);
    state.importCustomNodes([
      parseShareLink('trojan://fake@c.example.com:443#自定义C', groupId: 'x'),
    ]);
    state.chains = [
      ProxyChain(
        id: 'chain-1',
        name: '演示链',
        memberIds: [first.nodes[0].id, first.nodes[1].id],
      ),
    ];

    // 更新：A 改名保留（同内容 id 不变）、B 消失。
    final second = parseSubscriptionContent(
      linkA.replaceAll('节点A', '节点A改名'),
      groupId: 'sub-a',
    );
    final missing = state.applySubscriptionNodes('sub-a', second.nodes);
    expect(missing, ['落地B']);
    expect(state.chains.single.memberIds.length, 2);
    expect(state.nodes.where((n) => n.groupId == customGroupId).length, 1);
    expect(
      state.nodes.any((n) => n.id == first.nodes[0].id && n.name == '节点A改名'),
      isTrue,
    );

    // 落库重读。
    final reloaded = AppState(storePath: store)..load();
    expect(reloaded.nodes.length, state.nodes.length);
    expect(reloaded.chains.single.name, '演示链');
  });

  test('备份恢复往返与日志脱敏', () {
    final state = AppState();
    state.addSubscription(
      const Subscription(
        id: 'sub-a',
        name: '假订阅',
        url: 'https://example.com/sub?token=fake',
      ),
    );
    state.importCustomNodes([
      parseShareLink('trojan://fake@c.example.com:443#自定义C', groupId: 'x'),
    ]);
    state.setAntiLeak(false);
    final backup = state.exportBackupJson();

    final restored = AppState()..restoreBackupJson(backup);
    expect(restored.subscriptions.single.name, '假订阅');
    expect(restored.nodes.single.name, '自定义C');
    expect(restored.antiLeakEnabled, isFalse);
    expect(
      () => AppState().restoreBackupJson('{"app":"别的"}'),
      throwsFormatException,
    );

    final line = desensitizeLogLine(
      '更新 https://example.com/sub?token=fake 节点 vless://$fakeUuid@a.example.com:443',
    );
    expect(line.contains('token=fake'), isFalse);
    expect(line.contains(fakeUuid), isFalse);
  });
}
