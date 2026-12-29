// 分享链接导入导出（资料包第 4 节：往返不丢字段）。
//
// 格式口径：资料包只给字段类别与 16 种协议全集，未给逐格式映射
// 【未核实 Android 逐格式细节】。本版按各协议通行分享链接格式实现
// （VMess base64 JSON、VLESS/Trojan/TUIC/AnyTLS/Hysteria2 URI、
// Shadowsocks SIP002 与旧版 base64、SOCKS/HTTP URI、WireGuard URI），
// 全部 query 参数原样进 rawFields['query']，导出时回填，保证往返不丢。
// Lucika 2026-12-29 口径：Android scheme 共 vmess/vless/trojan/ss/
// socks（含 socks4/5）/http/wireguard/tuic/hysteria/hysteria2/masque/
// anytls，逐协议标准参数往返。Custom/PolicyGroup/ProxyChain/
// CustomOutbound 无通行分享链接，Windows 侧 JSON 可留但标明非标准，
// 并能导入 Android 配置 JSON（明文 JSON 对象）。
import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../models/profile.dart';

/// 稳定节点 id：同组同内容更新后 id 不变，链路成员按 id 重绑
/// （订阅更新保链路的落库基础）。名称不进 id，改名不失效。
String stableNodeId({
  required String groupId,
  required NodeType type,
  required String address,
  required int port,
  required String credential,
  String username = '',
  String uuid = '',
  String method = '',
}) {
  final seed =
      '$groupId|${type.label}|$address|$port|$credential|$username|$uuid|$method';
  return 'n-${sha256.convert(utf8.encode(seed)).toString().substring(0, 16)}';
}

String _b64Decode(String s) {
  var t = s.trim().replaceAll('-', '+').replaceAll('_', '/');
  while (t.length % 4 != 0) {
    t += '=';
  }
  return utf8.decode(base64.decode(t));
}

String _b64UrlEncode(String s) =>
    base64Url.encode(utf8.encode(s)).replaceAll('=', '');

/// 安全百分号解码：原始中文片段（未编码）原样返回，不抛错。
String _decode(String s) {
  try {
    return Uri.decodeComponent(s);
  } catch (_) {
    return s;
  }
}

bool _truthy(String? v) => v == '1' || v?.toLowerCase() == 'true';

NodeProfile _build({
  required NodeType type,
  required String name,
  required String address,
  required int port,
  required String credential,
  required String groupId,
  String username = '',
  String uuid = '',
  String method = '',
  Map<String, String> query = const {},
  Map<String, Object?> extraRaw = const {},
}) {
  String q(String key) => query[key] ?? '';
  final alpnRaw = q('alpn');
  return NodeProfile(
    id: stableNodeId(
      groupId: groupId,
      type: type,
      address: address,
      port: port,
      credential: credential,
      username: username,
      uuid: uuid,
      method: method,
    ),
    type: type,
    name: name.isEmpty ? '$address:$port' : name,
    address: address,
    port: port,
    credential: credential,
    transportType: TransportType.fromLabel(
      q('type').isNotEmpty
          ? q('type')
          : (q('network').isNotEmpty ? q('network') : 'tcp'),
    ),
    tlsSecurityType: TlsSecurity.fromLabel(
      q('security').isNotEmpty
          ? q('security')
          : (type == NodeType.trojan ||
                    type == NodeType.hysteria2 ||
                    type == NodeType.anytls ||
                    type == NodeType.masque ||
                    type == NodeType.tuic
                ? 'tls'
                : ''),
    ),
    sni: q('sni').isNotEmpty ? q('sni') : q('peer'),
    groupId: groupId,
    username: username,
    uuid: uuid,
    method: method,
    flow: q('flow'),
    path: q('path'),
    host: q('host'),
    serviceName: q('serviceName'),
    alpn: alpnRaw.isEmpty ? const [] : alpnRaw.split(','),
    fingerprint: q('fp'),
    publicKey: q('pbk').isNotEmpty ? q('pbk') : q('publickey'),
    shortId: q('sid'),
    allowInsecure:
        _truthy(query['allowInsecure']) || _truthy(query['insecure']),
    rawFields: {
      if (query.isNotEmpty) 'query': Map<String, Object?>.of(query),
      ...extraRaw,
    },
  );
}

/// 解析一条分享链接。失败抛 [FormatException] 指明原因，
/// 调用方计入跳过清单，不静默丢弃。
NodeProfile parseShareLink(String link, {required String groupId}) {
  final trimmed = link.trim();
  // Android 配置 JSON（明文对象）：4 类无通行链接与其它类型均可导入。
  if (trimmed.startsWith('{')) return _parseAndroidConfigJson(trimmed, groupId);
  final schemeEnd = trimmed.indexOf('://');
  if (schemeEnd <= 0) throw const FormatException('不是分享链接（缺 scheme）');
  final scheme = trimmed.substring(0, schemeEnd).toLowerCase();
  switch (scheme) {
    case 'vmess':
      return _parseVmess(trimmed, groupId);
    case 'ss':
      return _parseShadowsocks(trimmed, groupId);
    case 'custom':
    case 'policygroup':
    case 'proxychain':
    case 'customoutbound':
      return _parseGenericJson(trimmed, scheme, groupId);
    default:
      return _parseUriLink(trimmed, scheme, groupId);
  }
}

NodeProfile _parseVmess(String link, String groupId) {
  final body = link.substring('vmess://'.length).split('#').first;
  // URI 形式 vmess://uuid@host:port?... 交给通用 URI 解析。
  if (body.contains('@')) return _parseUriLink(link, 'vmess', groupId);
  final Map<String, Object?> json;
  try {
    json = (jsonDecode(_b64Decode(body)) as Map).cast<String, Object?>();
  } catch (_) {
    throw const FormatException('VMess 链接 base64 JSON 解析失败');
  }
  String s(String k) => '${json[k] ?? ''}';
  final port = int.tryParse(s('port'));
  if (s('add').isEmpty || port == null) {
    throw const FormatException('VMess 链接缺地址或端口');
  }
  return _build(
    type: NodeType.vmess,
    name: s('ps'),
    address: s('add'),
    port: port,
    credential: s('id'),
    groupId: groupId,
    uuid: s('id'),
    query: {
      'type': s('net').isEmpty ? 'tcp' : s('net'),
      'security': s('tls'),
      'sni': s('sni'),
      'path': s('path'),
      'host': s('host'),
      'serviceName': s('path'),
      'alpn': s('alpn'),
      'fp': s('fp'),
    },
    extraRaw: {'vmess': json},
  );
}

NodeProfile _parseShadowsocks(String link, String groupId) {
  var rest = link.substring('ss://'.length);
  var name = '';
  final hash = rest.indexOf('#');
  if (hash >= 0) {
    name = _decode(rest.substring(hash + 1));
    rest = rest.substring(0, hash);
  }
  var query = <String, String>{};
  final qMark = rest.indexOf('?');
  if (qMark >= 0) {
    query = Uri.splitQueryString(rest.substring(qMark + 1));
    rest = rest.substring(0, qMark);
  }
  rest = rest.replaceAll(RegExp(r'/$'), '');
  String method, password, hostPort;
  if (rest.contains('@')) {
    // SIP002：base64url(method:password)@host:port，或明文 method:password@。
    final at = rest.lastIndexOf('@');
    var userinfo = rest.substring(0, at);
    hostPort = rest.substring(at + 1);
    if (!userinfo.contains(':')) {
      try {
        userinfo = _b64Decode(_decode(userinfo));
      } catch (_) {
        throw const FormatException('Shadowsocks 链接凭据解码失败');
      }
    }
    final colon = userinfo.indexOf(':');
    if (colon < 0) throw const FormatException('Shadowsocks 链接缺加密方式');
    method = _decode(userinfo.substring(0, colon));
    password = _decode(userinfo.substring(colon + 1));
  } else {
    // 旧版：base64(method:password@host:port)。
    final decoded = _b64Decode(rest);
    final at = decoded.lastIndexOf('@');
    if (at < 0) throw const FormatException('Shadowsocks 旧版链接格式不对');
    final userinfo = decoded.substring(0, at);
    hostPort = decoded.substring(at + 1);
    final colon = userinfo.indexOf(':');
    method = userinfo.substring(0, colon);
    password = userinfo.substring(colon + 1);
  }
  final (host, port) = _splitHostPort(hostPort);
  return _build(
    type: NodeType.shadowsocks,
    name: name,
    address: host,
    port: port,
    credential: password,
    groupId: groupId,
    method: method,
    query: query,
  );
}

(String, int) _splitHostPort(String hostPort) {
  final t = hostPort.trim();
  if (t.startsWith('[')) {
    final close = t.indexOf(']');
    final port = int.tryParse(t.substring(close + 2));
    if (close < 0 || port == null) throw const FormatException('地址端口格式不对');
    return (t.substring(1, close), port);
  }
  final colon = t.lastIndexOf(':');
  final port = colon < 0 ? null : int.tryParse(t.substring(colon + 1));
  if (colon < 0 || port == null) throw const FormatException('地址端口格式不对');
  return (t.substring(0, colon), port);
}

const _schemeTypes = {
  'vless': NodeType.vless,
  'trojan': NodeType.trojan,
  'socks': NodeType.socks,
  'socks4': NodeType.socks,
  'socks5': NodeType.socks,
  'masque': NodeType.masque,
  'http': NodeType.http,
  'https': NodeType.http,
  'hysteria2': NodeType.hysteria2,
  'hy2': NodeType.hysteria2,
  'hysteria': NodeType.hysteria,
  'tuic': NodeType.tuic,
  'anytls': NodeType.anytls,
  'wireguard': NodeType.wireguard,
  'vmess': NodeType.vmess,
};

NodeProfile _parseUriLink(String link, String scheme, String groupId) {
  final type = _schemeTypes[scheme];
  if (type == null) throw FormatException('不支持的分享链接协议：$scheme');
  final uri = Uri.tryParse(link);
  if (uri == null || uri.host.isEmpty || uri.port == 0) {
    throw FormatException('$scheme 链接缺地址或端口');
  }
  final userinfo = uri.userInfo;
  var username = '';
  var credential = '';
  var uuid = '';
  if (userinfo.contains(':')) {
    final colon = userinfo.indexOf(':');
    username = _decode(userinfo.substring(0, colon));
    credential = _decode(userinfo.substring(colon + 1));
  } else if (userinfo.isNotEmpty) {
    credential = _decode(userinfo);
  }
  switch (type) {
    case NodeType.vless || NodeType.vmess:
      uuid = credential;
    case NodeType.tuic:
      uuid = username;
      username = '';
    case NodeType.socks || NodeType.http:
      // username/password 已分开；无冒号时整段是用户名。
      if (!userinfo.contains(':') && userinfo.isNotEmpty) {
        username = credential;
        credential = '';
      }
    default:
      break;
  }
  final query = Map<String, String>.of(uri.queryParameters);
  if (scheme == 'https') query['security'] = 'tls';
  return _build(
    type: type,
    name: uri.fragment.isEmpty ? '' : _decode(uri.fragment),
    address: uri.host,
    port: uri.port,
    credential: credential,
    groupId: groupId,
    username: username,
    uuid: uuid,
    query: query,
    extraRaw: {'scheme': scheme},
  );
}

/// 无通行分享链接的 4 类（Lucika 口径）：导出为 Windows 侧
/// 非标准 JSON 格式，界面与文档须标明非标准。
const nonStandardShareTypes = {
  NodeType.custom,
  NodeType.policyGroup,
  NodeType.proxyChain,
  NodeType.customOutbound,
};

bool isStandardShareType(NodeType type) =>
    !nonStandardShareTypes.contains(type);

const _genericSchemes = {
  'custom': NodeType.custom,
  'policygroup': NodeType.policyGroup,
  'proxychain': NodeType.proxyChain,
  'customoutbound': NodeType.customOutbound,
};

/// 无通行分享格式的 4 类：Windows 侧非标准 JSON 格式（标明非标准）。
NodeProfile _parseGenericJson(String link, String scheme, String groupId) {
  final type = _genericSchemes[scheme]!;
  var body = link.substring(scheme.length + 3);
  var name = '';
  final hash = body.indexOf('#');
  if (hash >= 0) {
    name = _decode(body.substring(hash + 1));
    body = body.substring(0, hash);
  }
  final Map<String, Object?> json;
  try {
    json = (jsonDecode(_b64Decode(body)) as Map).cast<String, Object?>();
  } catch (_) {
    throw FormatException('${type.label} 链接解析失败（暂定 JSON 格式，未核实）');
  }
  final node = NodeProfile.fromJson({
    ...json,
    'id': json['id'] ?? 'tmp',
    'type': type.label,
    'name': name.isNotEmpty ? name : (json['name'] ?? type.label),
    'address': json['address'] ?? '',
    'port': json['port'] ?? 0,
    'groupId': groupId,
  });
  return node.copyWith(
    id: stableNodeId(
      groupId: groupId,
      type: type,
      address: node.address,
      port: node.port,
      credential: node.credential,
      username: node.username,
      uuid: node.uuid,
      method: node.method,
    ),
  );
}

/// 导出分享链接。query 原样回填，强类型字段覆盖同名参数。
String exportShareLink(NodeProfile node) {
  final query = <String, String>{
    for (final e in ((node.rawFields['query'] as Map?) ?? const {}).entries)
      '${e.key}': '${e.value}',
  };
  void put(String key, String value) {
    if (value.isNotEmpty) query[key] = value;
  }

  switch (node.type) {
    case NodeType.vmess:
      final stored = (node.rawFields['vmess'] as Map?)?.cast<String, Object?>();
      final json = <String, Object?>{
        ...?stored,
        'v': stored?['v'] ?? '2',
        'ps': node.name,
        'add': node.address,
        'port': '${node.port}',
        'id': node.credential,
        'net': node.transport,
        'tls': node.tlsSecurity == 'tls' ? 'tls' : (stored?['tls'] ?? ''),
        'sni': node.sni,
        'path': node.path,
        'host': node.host,
        'alpn': node.alpn.join(','),
        'fp': node.fingerprint,
      };
      return 'vmess://${_b64UrlEncode(jsonEncode(json))}';
    case NodeType.shadowsocks:
      final userinfo = _b64UrlEncode('${node.method}:${node.credential}');
      final qs = query.isEmpty ? '' : '?${Uri(queryParameters: query).query}';
      return 'ss://$userinfo@${_hostPort(node)}$qs#${Uri.encodeComponent(node.name)}';
    case NodeType.custom ||
        NodeType.policyGroup ||
        NodeType.proxyChain ||
        NodeType.customOutbound:
      final scheme = node.type.label.toLowerCase();
      final json = node.toJson()..remove('groupId');
      return '$scheme://${_b64UrlEncode(jsonEncode(json))}#${Uri.encodeComponent(node.name)}';
    default:
      put(
        'type',
        node.transport == 'tcp' ? (query['type'] ?? '') : node.transport,
      );
      if (node.tlsSecurity.isNotEmpty) put('security', node.tlsSecurity);
      put('sni', node.sni);
      put('flow', node.flow);
      put('path', node.path);
      put('host', node.host);
      put('serviceName', node.serviceName);
      put('alpn', node.alpn.join(','));
      put('fp', node.fingerprint);
      put('pbk', node.publicKey);
      put('sid', node.shortId);
      if (node.allowInsecure) query['allowInsecure'] = '1';
      final scheme = switch (node.type) {
        NodeType.socks => 'socks',
        NodeType.hysteria2 => 'hysteria2',
        _ => node.type.label.toLowerCase(),
      };
      final userinfo = switch (node.type) {
        NodeType.tuic =>
          '${Uri.encodeComponent(node.uuid)}:${Uri.encodeComponent(node.credential)}',
        NodeType.socks || NodeType.http when node.username.isNotEmpty =>
          '${Uri.encodeComponent(node.username)}:${Uri.encodeComponent(node.credential)}',
        _ => Uri.encodeComponent(node.credential),
      };
      final qs = query.isEmpty ? '' : '?${Uri(queryParameters: query).query}';
      final auth = userinfo.isEmpty ? '' : '$userinfo@';
      return '$scheme://$auth${_hostPort(node)}$qs#${Uri.encodeComponent(node.name)}';
  }
}

String _hostPort(NodeProfile node) {
  final host = node.address.contains(':') && !node.address.startsWith('[')
      ? '[${node.address}]'
      : node.address;
  return '$host:${node.port}';
}

/// 导入 Android 配置 JSON：字段名与 NodeProfile.toJson 对齐，
/// 未知字段全量进 rawFields 不丢；type 缺失或未知明确报错。
NodeProfile _parseAndroidConfigJson(String text, String groupId) {
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } catch (_) {
    throw const FormatException('配置 JSON 解析失败');
  }
  if (decoded is! Map) throw const FormatException('配置 JSON 不是对象');
  final json = decoded.cast<String, Object?>();
  final typeLabel = '${json['type'] ?? ''}';
  final NodeType type;
  try {
    type = NodeType.fromLabel(typeLabel);
  } catch (_) {
    throw FormatException('配置 JSON 未知节点类型：$typeLabel');
  }
  final known = NodeProfile(
    id: 'tmp',
    type: type,
    name: 'tmp',
    address: '',
    port: 0,
  ).toJson().keys.toSet();
  final extra = <String, Object?>{
    for (final e in json.entries)
      if (!known.contains(e.key)) e.key: e.value,
  };
  final raw = <String, Object?>{
    ...((json['rawFields'] as Map?)?.cast<String, Object?>() ?? const {}),
    ...extra,
  };
  final node = NodeProfile.fromJson({
    ...json,
    'id': json['id'] ?? 'tmp',
    'type': type.label,
    'name': json['name'] ?? type.label,
    'address': json['address'] ?? '',
    'port': json['port'] ?? 0,
    'groupId': groupId,
    'rawFields': raw,
  });
  return node.copyWith(
    id: stableNodeId(
      groupId: groupId,
      type: type,
      address: node.address,
      port: node.port,
      credential: node.credential,
      username: node.username,
      uuid: node.uuid,
      method: node.method,
    ),
  );
}
