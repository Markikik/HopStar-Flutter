import '../models/profile.dart';
import 'rule_sets.dart';

export 'rule_sets.dart';

/// 配置生成第一版（资料包第 3 节口径）。
///
/// 双核心现状：Xray 主力，sing-box v1.14.10 侧车负责 AnyTLS/TUIC，
/// 含 AnyTLS/TUIC 整链走 sing-box detour。Windows 双核心外部进程还是
/// sing-box 单核心，第一里程碑实测对照定，本版两种生成都提供。
///
/// 本地入站端口口径已由 Lucika 于 2026-12-29 补齐（见 [LocalPorts]）。
/// 内置 6 规则集与 geo、节点域名五端点 DoH 竞速口径资料包已给
/// （第 3 节），不要再标未给；规则集文件随包来源与竞速实现细节
/// 待真机对照，见 docs/对齐差异清单.md。
/// 核心版本已确认固定：Xray v26.12.22、sing-box v1.14.10。

/// 规则模式：绕过大陆 / 全局 / 直连。
enum RouteMode {
  bypass('绕过大陆'),
  global('全局'),
  direct('直连');

  const RouteMode(this.label);
  final String label;
}

/// 配置生成错误：缺成员、不支持类型/传输等须指明名称，不静默少跳。
class ConfigException implements Exception {
  ConfigException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 本地入站端口（Lucika 2026-12-29 口径）：只监听 127.0.0.1，
/// 端口被占用时连接前明确报错指明端口，不静默换端口。
abstract final class LocalPorts {
  static const listenAddress = '127.0.0.1';

  /// SOCKS 入站（系统代理亦指向此端口，WinINet socks= 形式）。
  static const socks = 10808;

  /// 本地 DNS 监听。
  static const localDns = 10853;

  /// sing-box 侧车入站（双核心形态下侧车监听；单核心形态主入站
  /// 仍为 [socks]，本端口不启用）。
  static const singBoxSidecar = 10811;

  /// 核心出站统计接口（第十步新增，待 Lucika 确认口径）：
  /// Xray api StatsService 与 sing-box clash_api 共用此端口，
  /// 同一时刻只跑一个核心计划；只监听 127.0.0.1。
  static const statsApi = 10812;

  /// 系统代理写入值。
  static const systemProxyServer = 'socks=$listenAddress:$socks';
}

/// 用户可改本地端口（设置页）。四端口互不相同、1024–65535，
/// 校验失败明确报错，不静默换端口。
class LocalPortConfig {
  const LocalPortConfig({
    this.socks = LocalPorts.socks,
    this.localDns = LocalPorts.localDns,
    this.singBoxSidecar = LocalPorts.singBoxSidecar,
    this.statsApi = LocalPorts.statsApi,
  });

  final int socks;
  final int localDns;
  final int singBoxSidecar;
  final int statsApi;

  String get systemProxyServer => 'socks=${LocalPorts.listenAddress}:$socks';
  List<int> get all => [socks, localDns, singBoxSidecar, statsApi];

  void validate() {
    for (final port in all) {
      if (port < 1024 || port > 65535) {
        throw ConfigException('本地端口 $port 不合法，须在 1024–65535');
      }
    }
    if (all.toSet().length != all.length) {
      throw ConfigException('本地端口不能重复：${all.join('、')}');
    }
  }

  Map<String, Object?> toJson() => {
    'socks': socks,
    'localDns': localDns,
    'singBoxSidecar': singBoxSidecar,
    'statsApi': statsApi,
  };

  factory LocalPortConfig.fromJson(Map<String, Object?>? json) {
    if (json == null) return const LocalPortConfig();
    int pick(String key, int fallback) =>
        (json[key] as num?)?.toInt() ?? fallback;
    return LocalPortConfig(
      socks: pick('socks', LocalPorts.socks),
      localDns: pick('localDns', LocalPorts.localDns),
      singBoxSidecar: pick('singBoxSidecar', LocalPorts.singBoxSidecar),
      statsApi: pick('statsApi', LocalPorts.statsApi),
    );
  }
}

/// 设置页高级选项，配置生成统一注入。
class ConfigOptions {
  const ConfigOptions({
    this.muxEnabled = true,
    this.fakeIpEnabled = true,
    this.dohEnabled = true,
    this.ipv6Enabled = false,
    this.customRules = const [],
    this.ports = const LocalPortConfig(),
  });

  /// mux 手动总开关；关则任何节点不注入，自动排除规则仍叠加。
  final bool muxEnabled;
  final bool fakeIpEnabled;

  /// 关则 DNS 改明文（境外经出口、国内直连），设置页明示风险。
  final bool dohEnabled;
  final bool ipv6Enabled;
  final List<CustomRule> customRules;
  final LocalPortConfig ports;
}

/// 节点域名解析五端点（IP 直连 DoH，无明文回退）。
const nodeDomainDohEndpoints = [
  'https://223.5.5.5/dns-query', // Ali
  'https://223.6.6.6/dns-query', // Ali
  'https://120.53.53.53/dns-query', // DNSPod
  'https://1.1.1.1/dns-query', // Cloudflare
  'https://8.8.8.8/dns-query', // Google
];

/// 解析链路成员：缺成员或主出站为空时报错指明名称。
List<NodeProfile> resolveChainMembers(
  ProxyChain chain,
  Map<String, NodeProfile> nodesById,
) {
  if (chain.memberIds.isEmpty) {
    throw ConfigException('链路「${chain.name}」主出站为空，无法生成配置');
  }
  final members = <NodeProfile>[];
  for (final id in chain.memberIds) {
    final node = nodesById[id];
    if (node == null) {
      throw ConfigException('链路「${chain.name}」成员失效：找不到节点 $id');
    }
    members.add(node);
  }
  return members;
}

/// 校验单节点可生成性：Trojan security=none 拦截，HY2 强制 TLS。
void validateNode(NodeProfile node) {
  if (node.type == NodeType.trojan &&
      node.tlsSecurity.toLowerCase() == 'none') {
    throw ConfigException('节点「${node.name}」Trojan security=none，已拦截');
  }
  if (node.type == NodeType.hysteria2 &&
      node.tlsSecurity.toLowerCase() != 'tls') {
    throw ConfigException('节点「${node.name}」Hysteria2 强制 TLS');
  }
  if (node.tlsSecurity.toLowerCase() == 'reality' && node.publicKey.isEmpty) {
    throw ConfigException('节点「${node.name}」Reality 缺公钥 pbk，配置不完整无法连接');
  }
  if (node.type.isUnsupported) {
    throw ConfigException('节点「${node.name}」类型 ${node.type.label} 两核心均不支持生成');
  }
}

/// mux 规则：SOCKS5 落地强制关 mux；mux 只覆盖 VMess/VLESS
/// 非 XHTTP、非 WS、非 HTTPUpgrade 前置跳。WS 与 mux 不兼容
/// （安卓 v0.2.3 真机 TLS+WS 连接失败，关 mux 恢复），安卓
/// v0.2.4 最终规则 mux/fragment 自动排除 WS 和 HTTPUpgrade
/// 两种传输，Windows 同步排除（fragment 无注入逻辑，不涉及）。
bool muxEnabledFor(
  NodeProfile node, {
  required bool isLanding,
  bool manualEnabled = true,
}) {
  if (!manualEnabled) return false;
  if (isLanding && node.isSocksLanding) return false;
  if (node.type != NodeType.vmess && node.type != NodeType.vless) {
    return false;
  }
  final transport = node.transport.toLowerCase();
  if (transport == 'xhttp' || transport == 'ws' || transport == 'httpupgrade') {
    return false;
  }
  return true;
}

/// 生成 Xray 配置：单节点或纯 Xray 链（含 SOCKS5 落地）。
/// 含 AnyTLS/TUIC 的链不走这里，改走 [generateSingBoxConfig]。
Map<String, Object?> generateXrayConfig({
  required List<NodeProfile> members,
  required RouteMode mode,
  bool antiLeak = true,
  bool tun = false,
  ConfigOptions options = const ConfigOptions(),
}) {
  options.ports.validate();
  if (members.isEmpty) {
    throw ConfigException('主出站为空，无法生成配置');
  }
  for (final node in members) {
    validateNode(node);
    if (node.type.usesSingBox) {
      throw ConfigException(
        '节点「${node.name}」为 ${node.type.label}，整链须走 sing-box detour',
      );
    }
  }

  final outbounds = <Map<String, Object?>>[];
  for (var i = 0; i < members.length; i++) {
    final node = members[i];
    final isLanding = i == members.length - 1;
    final outbound = _xrayOutbound(node, tag: 'proxy-$i');
    if (i > 0) {
      // 前一跳经本跳出去：detour 串跳。Xray v26 已移除
      // proxySettings，改 streamSettings.sockopt.dialerProxy
      // （官方 v26.12.22 二进制 run -test 实测，2026-12-29）。
      final stream = outbound['streamSettings']! as Map<String, Object?>;
      stream['sockopt'] = {'dialerProxy': 'proxy-${i - 1}'};
    }
    if (muxEnabledFor(
      node,
      isLanding: isLanding,
      manualEnabled: options.muxEnabled,
    )) {
      // 旧 mux 字段已被 v26 忽略，改 settings.multiplex。
      final settings = outbound['settings']! as Map<String, Object?>;
      settings['multiplex'] = {'enabled': true, 'concurrency': 8};
    }
    outbounds.add(outbound);
  }
  outbounds.add({'tag': 'direct', 'protocol': 'freedom'});
  outbounds.add({'tag': 'block', 'protocol': 'blackhole'});

  return {
    'log': {'loglevel': 'warning'},
    // 核心出站统计（第十步）：stats + StatsService + 出站上下行
    // 计数，查询走 xray api statsquery 只取主出站。语法与计数
    // 增长已用官方 Xray v26.12.22 二进制实测（2026-12-29）。
    'stats': <String, Object?>{},
    'api': {
      'tag': 'api',
      'services': ['StatsService'],
    },
    'policy': {
      'system': {'statsOutboundUplink': true, 'statsOutboundDownlink': true},
    },
    'inbounds': [
      // TUN 数据面（第十二步）：Xray tun 入站，Windows Wintun。
      // autoSystemRoutingTable 全量入 TUN、autoOutboundsInterface
      // 防回环、WFP dns+misconfigtun 防 DNS/无路由版本泄露；
      // dns 指向网关内地址，路由规则转 dns-out（见 _xrayRules）。
      // 语法已用官方 Xray v26.12.22 二进制 run -test 实测；
      // Windows 真机行为【未真机验证】，须管理员权限、无常驻服务。
      if (tun)
        {
          'tag': 'tun-in',
          'protocol': 'tun',
          'settings': {
            'name': 'HopStar',
            'desc': 'Wintun',
            'mtu': 1500,
            'gateway': ['172.19.0.1/30', 'fc00::1/126'],
            'dns': ['172.19.0.2'],
            'autoSystemRoutingTable': ['0.0.0.0/0', '::/0'],
            'autoOutboundsInterface': 'auto',
            'autoSystemWfpBlockLeak': ['dns', 'misconfigtun'],
          },
          'sniffing': {
            'enabled': true,
            'destOverride': ['http', 'tls', 'quic', 'fakedns'],
          },
        },
      {
        'tag': 'api-in',
        'port': options.ports.statsApi,
        'listen': LocalPorts.listenAddress,
        'protocol': 'dokodemo-door',
        'settings': {
          'address': LocalPorts.listenAddress,
          'port': options.ports.statsApi,
          'network': 'tcp',
        },
      },
      {
        'tag': 'socks-in',
        'port': options.ports.socks,
        'listen': '127.0.0.1',
        'protocol': 'socks',
        'settings': {'udp': true},
        'sniffing': {
          'enabled': true,
          'destOverride': ['http', 'tls', 'quic', 'fakedns'],
        },
      },
      // 本地 DNS 入站 10853：dokodemo-door 转 dns 出站。
      // 语法已用官方 Xray v26.12.22 二进制 run -test 实测通过
      // （2026-12-29 本机 Linux 包；Windows 真机行为未验证）。
      {
        'tag': 'dns-in',
        'port': options.ports.localDns,
        'listen': LocalPorts.listenAddress,
        'protocol': 'dokodemo-door',
        'settings': {
          'address': LocalPorts.listenAddress,
          'port': 53,
          'network': 'tcp,udp',
        },
      },
    ],
    'outbounds': [
      ...outbounds,
      {'tag': 'dns-out', 'protocol': 'dns'},
    ],
    'dns': _xrayDns(options),
    'routing': {
      'domainStrategy': 'IPIfNonMatch',
      'rules': _xrayRules(
        mode,
        mainTag: 'proxy-${members.length - 1}',
        antiLeak: antiLeak,
        tun: tun,
        options: options,
      ),
    },
  };
}

String _rawStr(NodeProfile node, String key) {
  final query = node.rawFields['query'];
  if (query is Map && query[key] != null) return '${query[key]}';
  final clash = node.rawFields['clash'];
  if (clash is Map && clash[key] != null) return '${clash[key]}';
  final v = node.rawFields[key];
  return v == null ? '' : '$v';
}

bool _rawBool(NodeProfile node, String key) {
  final v = _rawStr(node, key).toLowerCase();
  return v == '1' || v == 'true';
}

/// VLESS flow 只在 TCP+TLS/Reality 成立；WS/HTTPUpgrade/XHTTP/gRPC
/// 等升级类传输丢弃 flow（安卓 v0.2.4 口径），否则连不上。
String effectiveFlow(NodeProfile node) {
  if (node.type != NodeType.vless || node.flow.isEmpty) return '';
  return node.transport.toLowerCase() == 'tcp' ? node.flow : '';
}

Map<String, Object?> _xrayOutbound(NodeProfile node, {required String tag}) {
  // Xray v26 出站 settings 已扁平化：vnext/servers 旧格式被
  // 移除，address/port/凭据直接放 settings（官方 v26.12.22
  // 二进制 run -test 逐协议实测，2026-12-29）。
  final server = {'address': node.address, 'port': node.port};
  final flow = effectiveFlow(node);
  final settings = switch (node.type) {
    NodeType.vless => {
      ...server,
      'id': node.credential,
      'encryption': 'none',
      if (flow.isNotEmpty) 'flow': flow,
    },
    NodeType.vmess => {
      ...server,
      'id': node.credential,
      'security': _rawStr(node, 'scy').isEmpty ? 'auto' : _rawStr(node, 'scy'),
      if (int.tryParse(_rawStr(node, 'aid')) != null)
        'alterId': int.parse(_rawStr(node, 'aid')),
    },
    NodeType.trojan => {...server, 'password': node.credential},
    NodeType.shadowsocks => {
      ...server,
      'method': node.method.isEmpty ? 'aes-128-gcm' : node.method,
      'password': node.credential,
    },
    NodeType.socks => {
      ...server,
      if (node.username.isNotEmpty) 'user': node.username,
      if (node.credential.isNotEmpty) 'pass': node.credential,
    },
    NodeType.http => {
      ...server,
      if (node.username.isNotEmpty) 'user': node.username,
      if (node.credential.isNotEmpty) 'pass': node.credential,
    },
    NodeType.wireguard => _wireGuardSettings(node),
    _ => throw ConfigException(
      '节点「${node.name}」类型 ${node.type.label} 的 Xray 生成未实现，不丢跳',
    ),
  };

  return {
    'tag': tag,
    'protocol': switch (node.type) {
      NodeType.shadowsocks => 'shadowsocks',
      NodeType.socks => 'socks',
      NodeType.http => 'http',
      NodeType.vless => 'vless',
      NodeType.vmess => 'vmess',
      NodeType.trojan => 'trojan',
      NodeType.wireguard => 'wireguard',
      _ => node.type.label.toLowerCase(),
    },
    'settings': settings,
    // WireGuard 出站无 streamSettings（自带 UDP 隧道）。
    if (node.type != NodeType.wireguard)
      'streamSettings': _streamSettings(node),
  };
}

Map<String, Object?> _wireGuardSettings(NodeProfile node) {
  final localAddress = _rawStr(node, 'address').isNotEmpty
      ? _rawStr(node, 'address')
      : (_rawStr(node, 'ip').isNotEmpty
            ? _rawStr(node, 'ip')
            : '172.16.0.2/32');
  final peerKey = node.publicKey.isNotEmpty
      ? node.publicKey
      : _rawStr(node, 'public-key');
  if (peerKey.isEmpty) {
    throw ConfigException('节点「${node.name}」WireGuard 缺对端公钥');
  }
  final mtu = int.tryParse(_rawStr(node, 'mtu'));
  return {
    'secretKey': node.credential,
    'address': localAddress.split(',').map((e) => e.trim()).toList(),
    if (mtu != null) 'mtu': mtu,
    'peers': [
      {
        'publicKey': peerKey,
        'endpoint': '${node.address}:${node.port}',
        'allowedIPs': const ['0.0.0.0/0', '::/0'],
        if (_rawStr(node, 'pre-shared-key').isNotEmpty)
          'preSharedKey': _rawStr(node, 'pre-shared-key'),
        if (int.tryParse(_rawStr(node, 'persistent-keepalive')) != null)
          'keepAlive': int.parse(_rawStr(node, 'persistent-keepalive')),
      },
    ],
  };
}

Map<String, Object?> _streamSettings(NodeProfile node) {
  final security = node.tlsSecurity.toLowerCase();
  var transport = node.transport.toLowerCase();
  if (transport.isEmpty || transport == 'raw') transport = 'tcp';
  final sni = node.sni.isNotEmpty
      ? node.sni
      : (node.host.isNotEmpty ? node.host : node.address);
  // WS/HTTPUpgrade：Host 回退 SNI、ALPN 强制 http/1.1
  // （安卓 v0.2.4 同批修复口径）。
  final upgradeTransport = transport == 'ws' || transport == 'httpupgrade';
  final host = node.host.isNotEmpty ? node.host : sni;
  final alpn = node.alpn.isNotEmpty
      ? node.alpn
      : (upgradeTransport ? const ['http/1.1'] : const <String>[]);
  final mode = _rawStr(node, 'mode');
  return {
    'network': transport,
    if (security == 'tls' || security == 'reality') 'security': security,
    if (security == 'tls')
      'tlsSettings': {
        'serverName': sni,
        if (node.allowInsecure) 'allowInsecure': true,
        if (node.fingerprint.isNotEmpty) 'fingerprint': node.fingerprint,
        if (alpn.isNotEmpty) 'alpn': alpn,
      },
    if (security == 'reality')
      'realitySettings': {
        'serverName': sni,
        'fingerprint': node.fingerprint.isEmpty ? 'chrome' : node.fingerprint,
        'publicKey': node.publicKey,
        if (node.shortId.isNotEmpty) 'shortId': node.shortId,
        if (_rawStr(node, 'spx').isNotEmpty) 'spiderX': _rawStr(node, 'spx'),
      },
    if (transport == 'ws')
      'wsSettings': {
        'path': node.path.isEmpty ? '/' : node.path,
        'headers': {'Host': host},
      },
    if (transport == 'httpupgrade')
      'httpupgradeSettings': {
        'path': node.path.isEmpty ? '/' : node.path,
        'host': host,
      },
    if (transport == 'grpc')
      'grpcSettings': {
        'serviceName': node.serviceName.isNotEmpty
            ? node.serviceName
            : node.path,
        if (_rawBool(node, 'multiMode')) 'multiMode': true,
      },
    if (transport == 'xhttp')
      'xhttpSettings': {
        'path': node.path.isEmpty ? '/' : node.path,
        'host': host,
        if (mode.isNotEmpty) 'mode': mode,
      },
    if (transport == 'kcp')
      'kcpSettings': {
        if (int.tryParse(_rawStr(node, 'mtu')) != null)
          'mtu': int.parse(_rawStr(node, 'mtu')),
        if (_rawStr(node, 'headerType').isNotEmpty)
          'header': {'type': _rawStr(node, 'headerType')},
        if (_rawStr(node, 'seed').isNotEmpty) 'seed': _rawStr(node, 'seed'),
      },
    if (transport == 'tcp' && _rawStr(node, 'headerType') == 'http')
      'tcpSettings': {
        'header': {
          'type': 'http',
          'request': {
            'path': [node.path.isEmpty ? '/' : node.path],
            'headers': {
              'Host': [host],
            },
          },
        },
      },
  };
}

/// DNS：境外域名经出口 DoH、国内直连解析、Fake-IP 默认开。
/// 节点域名五端点竞速与旧缓存兜底在核心编排层实现【未核实细节】。
Map<String, Object?> _xrayDns(ConfigOptions options) {
  return {
    'servers': [
      {
        'address': options.dohEnabled ? 'https://1.1.1.1/dns-query' : '1.1.1.1',
        'domains': ['geosite:geolocation-!cn'],
        'expectIPs': ['geoip:!cn'],
      },
      {
        'address': options.dohEnabled
            ? 'https://223.5.5.5/dns-query'
            : '223.5.5.5',
        'domains': ['geosite:cn'],
        'expectIPs': ['geoip:cn'],
        'skipFallback': true,
      },
      if (options.fakeIpEnabled) 'fakedns',
    ],
    if (options.fakeIpEnabled)
      'fakedns': [
        {'ipPool': '198.18.0.0/15', 'poolSize': 10000},
      ],
    'queryStrategy': options.ipv6Enabled ? 'UseIP' : 'UseIPv4',
  };
}

List<Map<String, Object?>> _xrayCustomRules(
  ConfigOptions options, {
  required String mainTag,
}) {
  return [
    for (final rule in options.customRules.where((r) => r.enabled))
      {
        'type': 'field',
        if (rule.type == CustomRuleType.ipCidr)
          'ip': [rule.value]
        else
          'domain': [
            rule.type == CustomRuleType.domain
                ? 'full:${rule.value}'
                : 'domain:${rule.value}',
          ],
        'outboundTag': switch (rule.action) {
          CustomRuleAction.proxy => mainTag,
          CustomRuleAction.direct => 'direct',
          CustomRuleAction.block => 'block',
        },
      },
  ];
}

List<Map<String, Object?>> _xrayRules(
  RouteMode mode, {
  required String mainTag,
  bool antiLeak = true,
  bool tun = false,
  ConfigOptions options = const ConfigOptions(),
}) {
  // 防泄露：STUN/QUIC/私有 IPv6 拦截（漏即阻断，默认开）。
  // 用户在设置关闭防泄露时只撤 STUN/QUIC 拦截，本地 DNS 入站
  // 仍进 DNS 模块不直连系统解析。
  final antiLeakRules = <Map<String, Object?>>[
    // 统计 API 入站只进 api 出站，不经代理链。
    {
      'type': 'field',
      'inboundTag': ['api-in'],
      'outboundTag': 'api',
    },
    {
      'type': 'field',
      'inboundTag': ['dns-in'],
      'outboundTag': 'dns-out',
    },
    // TUN 内 DNS 查询（网关 172.19.0.2:53）进 DNS 模块，
    // 不直连系统解析器，防真实 DNS 泄露。
    if (tun)
      {
        'type': 'field',
        'inboundTag': ['tun-in'],
        'port': '53',
        'outboundTag': 'dns-out',
      },
    if (antiLeak) ...[
      {
        'type': 'field',
        'protocol': ['stun'],
        'outboundTag': 'block',
      },
      {
        'type': 'field',
        'network': 'udp',
        'port': '443',
        'outboundTag': 'block',
      },
      // 私有 IPv6 拦截（文案对齐）：ULA/链路本地/回环不直连泄露；
      // TUN 全量入站时 WebRTC 的 STUN/UDP 亦在此被拦（TUN 防泄露）。
      {
        'type': 'field',
        'ip': ['::1/128', 'fc00::/7', 'fe80::/10'],
        'outboundTag': 'block',
      },
    ],
  ];
  return switch (mode) {
    RouteMode.direct => [
      ...antiLeakRules,
      ..._xrayCustomRules(options, mainTag: mainTag),
      {'type': 'field', 'network': 'tcp,udp', 'outboundTag': 'direct'},
    ],
    RouteMode.global => [
      ...antiLeakRules,
      ..._xrayCustomRules(options, mainTag: mainTag),
      {
        'type': 'field',
        'ip': ['geoip:private'],
        'outboundTag': 'direct',
      },
      {'type': 'field', 'network': 'tcp,udp', 'outboundTag': mainTag},
    ],
    RouteMode.bypass => [
      ...antiLeakRules,
      ..._xrayCustomRules(options, mainTag: mainTag),
      {
        'type': 'field',
        'domain': ['geosite:category-ads-all'],
        'outboundTag': 'block',
      },
      // 六集代理落点：AI/流媒体/社交 + 国外代理兜底（Lucika 口径，
      // 类目与 sing-box srs 同名，dat 为 Loyalsoldier）。
      {
        'type': 'field',
        'domain': [
          'geosite:category-ai-!cn',
          'geosite:category-entertainment',
          'geosite:category-social-media-!cn',
          'geosite:geolocation-!cn',
        ],
        'outboundTag': mainTag,
      },
      {
        'type': 'field',
        'domain': ['geosite:cn'],
        'outboundTag': 'direct',
      },
      {
        'type': 'field',
        'ip': ['geoip:cn', 'geoip:private'],
        'outboundTag': 'direct',
      },
      {'type': 'field', 'network': 'tcp,udp', 'outboundTag': mainTag},
    ],
  };
}

/// 生成 sing-box 配置：含 AnyTLS/TUIC 的整链走 detour 串跳。
Map<String, Object?> generateSingBoxConfig({
  required List<NodeProfile> members,
  required RouteMode mode,
  bool antiLeak = true,
  bool tun = false,
  RuleSetSourceConfig ruleSets = const RuleSetSourceConfig(),
  ConfigOptions options = const ConfigOptions(),
}) {
  options.ports.validate();
  if (members.isEmpty) {
    throw ConfigException('主出站为空，无法生成配置');
  }
  for (final node in members) {
    validateNode(node);
  }

  final outbounds = <Map<String, Object?>>[];
  for (var i = 0; i < members.length; i++) {
    final node = members[i];
    final outbound = _singBoxOutbound(node, tag: 'proxy-$i');
    if (i > 0) {
      outbound['detour'] = 'proxy-${i - 1}';
    }
    outbounds.add(outbound);
  }
  outbounds.add({'type': 'direct', 'tag': 'direct'});
  outbounds.add({'type': 'block', 'tag': 'block'});

  return {
    'log': {'level': 'warn'},
    // 核心出站统计（第十步）：官方包带 with_clash_api 不带
    // with_v2ray_api，计数走 clash_api /connections 全局总量。
    // 语法与计数增长已用官方 sing-box v1.14.10 二进制实测。
    'experimental': {
      'clash_api': {
        'external_controller':
            '${LocalPorts.listenAddress}:${options.ports.statsApi}',
      },
    },
    'dns': {
      'servers': [
        {
          'type': options.dohEnabled ? 'https' : 'udp',
          'tag': 'remote-doh',
          'server': '1.1.1.1',
          'detour': 'proxy-${members.length - 1}',
        },
        {
          'type': options.dohEnabled ? 'https' : 'udp',
          'tag': 'local-doh',
          'server': '223.5.5.5',
        },
        if (options.fakeIpEnabled)
          {'type': 'fakeip', 'tag': 'fakeip', 'inet4_range': '198.18.0.0/15'},
      ],
      'rules': [
        {'rule_set': 'geosite-cn', 'server': 'local-doh'},
        if (options.fakeIpEnabled)
          {
            'query_type': ['A', 'AAAA'],
            'server': 'fakeip',
          },
      ],
      'final': 'remote-doh',
      'strategy': options.ipv6Enabled ? 'prefer_ipv4' : 'ipv4_only',
    },
    'inbounds': [
      // TUN 数据面（第十二步）：sing-box tun 入站，Windows Wintun。
      // auto_route 全量入 TUN、strict_route 防绕行泄露；
      // 语法已用官方 sing-box v1.14.10 二进制 check 实测；
      // Windows 真机行为【未真机验证】，须管理员权限、无常驻服务。
      if (tun)
        {
          'type': 'tun',
          'tag': 'tun-in',
          'interface_name': 'HopStar',
          'address': ['172.19.0.1/30', 'fdfe:dcba:9876::1/126'],
          'mtu': 1500,
          'auto_route': true,
          'strict_route': true,
          'stack': 'mixed',
        },
      {
        'type': 'mixed',
        'tag': 'mixed-in',
        'listen': '127.0.0.1',
        'listen_port': options.ports.socks,
      },
      // 本地 DNS 入站 10853：direct 入站 + hijack-dns 路由规则。
      // 语法已用官方 sing-box v1.14.10 二进制 check 实测
      // （2026-12-29 本机 Linux 包；Windows 真机行为未验证）。
      {
        'type': 'direct',
        'tag': 'dns-in',
        'listen': LocalPorts.listenAddress,
        'listen_port': options.ports.localDns,
      },
    ],
    'outbounds': outbounds,
    'route': {
      // 规则集定义（第十一步补齐）：来源可注入，默认本地文件；
      // 缺失由连接层连接前明确报错，不静默降级。
      'rule_set': buildRuleSetDefinitions(
        ruleSets,
        // 直连模式规则集下载也直连，不偷偷经代理。
        downloadDetour: mode == RouteMode.direct
            ? 'direct'
            : 'proxy-${members.length - 1}',
      ),
      'rules': [
        {'inbound': 'dns-in', 'action': 'hijack-dns'},
        {'protocol': 'dns', 'action': 'hijack-dns'},
        // 防泄露：STUN/QUIC/私有 IPv6 拦截（默认开，设置可关）。
        if (antiLeak) ...[
          {'protocol': 'stun', 'action': 'reject'},
          {'network': 'udp', 'port': 443, 'action': 'reject'},
          // 私有 IPv6 拦截（文案对齐）；TUN 全量入站覆盖 WebRTC。
          {'ip_version': 6, 'ip_is_private': true, 'action': 'reject'},
        ],
        for (final rule in options.customRules.where((r) => r.enabled))
          {
            if (rule.type == CustomRuleType.domain) 'domain': [rule.value],
            if (rule.type == CustomRuleType.domainSuffix)
              'domain_suffix': [rule.value],
            if (rule.type == CustomRuleType.ipCidr) 'ip_cidr': [rule.value],
            if (rule.action == CustomRuleAction.block)
              'action': 'reject'
            else
              'outbound': rule.action == CustomRuleAction.proxy
                  ? 'proxy-${members.length - 1}'
                  : 'direct',
          },
        {'ip_is_private': true, 'outbound': 'direct'},
        if (mode == RouteMode.bypass) ...[
          {'rule_set': ruleSetAdsTag, 'action': 'reject'},
          // 六集代理落点：AI/流媒体/社交 + 国外代理兜底。
          {
            'rule_set': proxyRuleSetTags,
            'outbound': 'proxy-${members.length - 1}',
          },
          {
            'rule_set': [ruleSetCnTag, ruleSetGeoipCnTag],
            'outbound': 'direct',
          },
        ],
      ],
      'final': mode == RouteMode.direct
          ? 'direct'
          : 'proxy-${members.length - 1}',
      'auto_detect_interface': true,
      // sing-box 1.14 必填（官方二进制 check 实测，缺失直接 FATAL）。
      'default_domain_resolver': 'local-doh',
    },
  };
}

Map<String, Object?>? _singBoxTransport(NodeProfile node) {
  final transport = node.transport.toLowerCase();
  final host = node.host.isNotEmpty
      ? node.host
      : (node.sni.isNotEmpty ? node.sni : node.address);
  return switch (transport) {
    'ws' => {
      'type': 'ws',
      'path': node.path.isEmpty ? '/' : node.path,
      'headers': {'Host': host},
    },
    'httpupgrade' => {
      'type': 'httpupgrade',
      'path': node.path.isEmpty ? '/' : node.path,
      'host': host,
    },
    'grpc' => {
      'type': 'grpc',
      'service_name': node.serviceName.isNotEmpty
          ? node.serviceName
          : node.path,
    },
    'http' => {
      'type': 'http',
      'path': node.path.isEmpty ? '/' : node.path,
      'host': [host],
    },
    _ => null,
  };
}

Map<String, Object?>? _singBoxTls(NodeProfile node, {bool force = false}) {
  final security = node.tlsSecurity.toLowerCase();
  if (!force && security != 'tls' && security != 'reality') return null;
  final sni = node.sni.isNotEmpty
      ? node.sni
      : (node.host.isNotEmpty ? node.host : node.address);
  final upgrade =
      node.transport.toLowerCase() == 'ws' ||
      node.transport.toLowerCase() == 'httpupgrade';
  final alpn = node.alpn.isNotEmpty
      ? node.alpn
      : (upgrade ? const ['http/1.1'] : const <String>[]);
  return {
    'enabled': true,
    'server_name': sni,
    if (node.allowInsecure) 'insecure': true,
    if (alpn.isNotEmpty) 'alpn': alpn,
    if (node.fingerprint.isNotEmpty)
      'utls': {'enabled': true, 'fingerprint': node.fingerprint},
    if (security == 'reality')
      'reality': {
        'enabled': true,
        'public_key': node.publicKey,
        if (node.shortId.isNotEmpty) 'short_id': node.shortId,
      },
  };
}

Map<String, Object?> _singBoxOutbound(NodeProfile node, {required String tag}) {
  final base = <String, Object?>{
    'tag': tag,
    'server': node.address,
    'server_port': node.port,
  };
  final tls = _singBoxTls(node);
  final transport = _singBoxTransport(node);
  final flow = effectiveFlow(node);
  return switch (node.type) {
    NodeType.anytls => {
      'type': 'anytls',
      ...base,
      'password': node.credential,
      'tls': _singBoxTls(node, force: true),
    },
    NodeType.tuic => {
      'type': 'tuic',
      ...base,
      'uuid': node.uuid.isNotEmpty ? node.uuid : node.credential,
      'password': node.credential,
      if (_rawStr(node, 'congestion_control').isNotEmpty)
        'congestion_control': _rawStr(node, 'congestion_control'),
      if (_rawStr(node, 'udp_relay_mode').isNotEmpty)
        'udp_relay_mode': _rawStr(node, 'udp_relay_mode'),
      'tls': _singBoxTls(node, force: true),
    },
    NodeType.hysteria2 => {
      'type': 'hysteria2',
      ...base,
      'password': node.credential,
      if (_rawStr(node, 'obfs').isNotEmpty)
        'obfs': {
          'type': _rawStr(node, 'obfs'),
          if (_rawStr(node, 'obfs-password').isNotEmpty)
            'password': _rawStr(node, 'obfs-password'),
        },
      if (int.tryParse(_rawStr(node, 'upmbps')) != null)
        'up_mbps': int.parse(_rawStr(node, 'upmbps')),
      if (int.tryParse(_rawStr(node, 'downmbps')) != null)
        'down_mbps': int.parse(_rawStr(node, 'downmbps')),
      'tls': _singBoxTls(node, force: true),
    },
    NodeType.hysteria => {
      'type': 'hysteria',
      ...base,
      if (node.credential.isNotEmpty) 'auth_str': node.credential,
      if (int.tryParse(_rawStr(node, 'upmbps')) != null)
        'up_mbps': int.parse(_rawStr(node, 'upmbps')),
      if (int.tryParse(_rawStr(node, 'downmbps')) != null)
        'down_mbps': int.parse(_rawStr(node, 'downmbps')),
      if (_rawStr(node, 'obfs').isNotEmpty) 'obfs': _rawStr(node, 'obfs'),
      'tls': _singBoxTls(node, force: true),
    },
    NodeType.socks => {
      'type': 'socks',
      ...base,
      'version': '5',
      if (node.username.isNotEmpty) 'username': node.username,
      if (node.credential.isNotEmpty) 'password': node.credential,
    },
    NodeType.http => {
      'type': 'http',
      ...base,
      if (node.username.isNotEmpty) 'username': node.username,
      if (node.credential.isNotEmpty) 'password': node.credential,
      if (tls != null) 'tls': tls,
    },
    NodeType.shadowsocks => {
      'type': 'shadowsocks',
      ...base,
      'method': node.method.isEmpty ? 'aes-128-gcm' : node.method,
      'password': node.credential,
      if (_rawStr(node, 'plugin').isNotEmpty) 'plugin': _rawStr(node, 'plugin'),
      if (_rawStr(node, 'plugin_opts').isNotEmpty)
        'plugin_opts': _rawStr(node, 'plugin_opts'),
    },
    NodeType.vless => {
      'type': 'vless',
      ...base,
      'uuid': node.credential,
      if (flow.isNotEmpty) 'flow': flow,
      if (tls != null) 'tls': tls,
      if (transport != null) 'transport': transport,
    },
    NodeType.vmess => {
      'type': 'vmess',
      ...base,
      'uuid': node.credential,
      'security': _rawStr(node, 'scy').isEmpty ? 'auto' : _rawStr(node, 'scy'),
      if (int.tryParse(_rawStr(node, 'aid')) != null)
        'alter_id': int.parse(_rawStr(node, 'aid')),
      if (tls != null) 'tls': tls,
      if (transport != null) 'transport': transport,
    },
    NodeType.trojan => {
      'type': 'trojan',
      ...base,
      'password': node.credential,
      'tls': _singBoxTls(node, force: true),
      if (transport != null) 'transport': transport,
    },
    _ => throw ConfigException(
      '节点「${node.name}」类型 ${node.type.label} 的 sing-box 生成未实现，不丢跳',
    ),
  };
}

/// 自定义配置防泄露注入：IPv6 关、STUN/QUIC/私有 v6 拦截，
/// 并提示 DNS/Fake-IP/路由不保证。返回警告清单（须明确警告用户）。
List<String> injectAntiLeakProtection(Map<String, Object?> singBoxConfig) {
  final route = (singBoxConfig['route'] as Map?)?.cast<String, Object?>();
  if (route != null) {
    final rules = (route['rules'] as List?) ?? [];
    route['rules'] = [
      {'protocol': 'stun', 'action': 'reject'},
      {'network': 'udp', 'port': 443, 'action': 'reject'},
      {'ip_version': 6, 'action': 'reject'},
      ...rules,
    ];
  }
  final dns = (singBoxConfig['dns'] as Map?)?.cast<String, Object?>();
  if (dns != null) {
    dns['strategy'] = 'ipv4_only';
  }
  return const ['自定义配置已注入 IPv6 关与 STUN/QUIC/私有 IPv6 拦截，DNS/Fake-IP/路由不保证'];
}
