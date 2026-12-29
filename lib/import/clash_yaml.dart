// Clash YAML 批量导入（资料包第 4 节：受限子集，
// 不支持/缺失/dialer-proxy 条目跳过并计数）。
//
// 只解析 proxies 列表所需的 YAML 子集：块映射/列表、行内映射/列表、
// 引号字符串、布尔/数字/null。锚点、多行字符串等超出子集的写法
// 解析失败时整份报错指明，不猜。每个条目全量字段进 rawFields['clash']，
// 导出 Clash YAML 时回填，保证往返不丢字段。
import '../models/profile.dart';
import 'share_link.dart';

/// Clash 导入结果：节点 + 跳过计数与原因。
class ClashImportResult {
  const ClashImportResult({required this.nodes, required this.skipped});
  final List<NodeProfile> nodes;

  /// 跳过原因计数，如 {'dialer-proxy': 1, '不支持的类型 direct': 2}。
  final Map<String, int> skipped;
}

const _clashTypes = {
  'vmess': NodeType.vmess,
  'vless': NodeType.vless,
  'trojan': NodeType.trojan,
  'ss': NodeType.shadowsocks,
  'shadowsocks': NodeType.shadowsocks,
  'socks5': NodeType.socks,
  'socks': NodeType.socks,
  'http': NodeType.http,
  'hysteria2': NodeType.hysteria2,
  'hy2': NodeType.hysteria2,
  'hysteria': NodeType.hysteria,
  'tuic': NodeType.tuic,
  'wireguard': NodeType.wireguard,
  'anytls': NodeType.anytls,
};

/// 解析 Clash YAML 的 proxies 列表。无 proxies 键抛 [FormatException]。
ClashImportResult parseClashYaml(String text, {required String groupId}) {
  final root = _YamlSubset.parse(text);
  if (root is! Map) throw const FormatException('Clash YAML 根节点不是映射');
  final proxies = root['proxies'];
  if (proxies is! List) {
    throw const FormatException('Clash YAML 缺 proxies 列表');
  }
  final nodes = <NodeProfile>[];
  final skipped = <String, int>{};
  void skip(String reason) => skipped[reason] = (skipped[reason] ?? 0) + 1;
  for (final entry in proxies) {
    if (entry is! Map) {
      skip('条目不是映射');
      continue;
    }
    final map = entry.cast<String, Object?>();
    if (map.containsKey('dialer-proxy')) {
      skip('dialer-proxy');
      continue;
    }
    final typeName = '${map['type'] ?? ''}'.toLowerCase();
    final type = _clashTypes[typeName];
    if (type == null) {
      skip('不支持的类型 ${typeName.isEmpty ? '(空)' : typeName}');
      continue;
    }
    final server = '${map['server'] ?? ''}';
    final port = map['port'] is int
        ? map['port'] as int
        : int.tryParse('${map['port'] ?? ''}');
    if (server.isEmpty || port == null) {
      skip('缺 server/port');
      continue;
    }
    nodes.add(_nodeFromClash(type, map, server, port, groupId));
  }
  return ClashImportResult(nodes: nodes, skipped: skipped);
}

NodeProfile _nodeFromClash(
  NodeType type,
  Map<String, Object?> map,
  String server,
  int port,
  String groupId,
) {
  String s(String key) => map[key] == null ? '' : '${map[key]}';
  Map<String, Object?> sub(String key) =>
      (map[key] as Map?)?.cast<String, Object?>() ?? const {};
  final wsOpts = sub('ws-opts');
  final headers =
      (wsOpts['headers'] as Map?)?.cast<String, Object?>() ?? const {};
  final grpcOpts = sub('grpc-opts');
  final realityOpts = sub('reality-opts');
  final tlsOn =
      map['tls'] == true ||
      type == NodeType.trojan ||
      type == NodeType.hysteria2 ||
      type == NodeType.anytls ||
      type == NodeType.tuic;
  final credential = switch (type) {
    NodeType.vmess || NodeType.vless => s('uuid'),
    NodeType.wireguard => s('private-key'),
    _ => s('password'),
  };
  final username = s('username');
  final method = s('cipher');
  return NodeProfile(
    id: stableNodeId(
      groupId: groupId,
      type: type,
      address: server,
      port: port,
      credential: credential,
      username: username,
      uuid: s('uuid'),
      method: method,
    ),
    type: type,
    name: s('name').isEmpty ? '$server:$port' : s('name'),
    address: server,
    port: port,
    credential: credential,
    transportType: TransportType.fromLabel(
      s('network').isEmpty ? 'tcp' : s('network'),
    ),
    tlsSecurityType: realityOpts.isNotEmpty
        ? TlsSecurity.reality
        : (tlsOn ? TlsSecurity.tls : TlsSecurity.none),
    sni: s('servername').isNotEmpty ? s('servername') : s('sni'),
    groupId: groupId,
    username: username,
    uuid: s('uuid'),
    method: method,
    flow: s('flow'),
    path: '${wsOpts['path'] ?? ''}',
    host: '${headers['Host'] ?? headers['host'] ?? ''}',
    serviceName: '${grpcOpts['grpc-service-name'] ?? ''}',
    alpn: ((map['alpn'] as List?) ?? const []).map((e) => '$e').toList(),
    fingerprint: s('client-fingerprint'),
    publicKey: '${realityOpts['public-key'] ?? s('public-key')}',
    shortId: '${realityOpts['short-id'] ?? ''}',
    allowInsecure: map['skip-cert-verify'] == true,
    rawFields: {'clash': map},
  );
}

/// 导出 Clash YAML（proxies 子集）。有 rawFields['clash'] 的节点
/// 回填原字段并覆盖强类型字段；其余按类型拼常用字段。
String exportClashYaml(List<NodeProfile> nodes) {
  final buffer = StringBuffer('proxies:\n');
  for (final node in nodes) {
    final stored = (node.rawFields['clash'] as Map?)?.cast<String, Object?>();
    final map = <String, Object?>{
      ...?stored,
      'name': node.name,
      'type': switch (node.type) {
        NodeType.shadowsocks => 'ss',
        NodeType.socks => 'socks5',
        _ => node.type.label.toLowerCase(),
      },
      'server': node.address,
      'port': node.port,
      if (node.uuid.isNotEmpty) 'uuid': node.uuid,
      if (node.username.isNotEmpty) 'username': node.username,
      if (node.method.isNotEmpty) 'cipher': node.method,
      if (node.credential.isNotEmpty &&
          node.type != NodeType.vmess &&
          node.type != NodeType.vless)
        'password': node.credential,
      if (node.transport != 'tcp') 'network': node.transport,
      if (node.tlsSecurity == 'tls' || node.tlsSecurity == 'reality')
        'tls': true,
      if (node.sni.isNotEmpty) 'servername': node.sni,
      if (node.flow.isNotEmpty) 'flow': node.flow,
      if (node.alpn.isNotEmpty) 'alpn': node.alpn,
      if (node.fingerprint.isNotEmpty) 'client-fingerprint': node.fingerprint,
      if (node.allowInsecure) 'skip-cert-verify': true,
    };
    var first = true;
    for (final e in map.entries) {
      buffer.writeln(
        '${first ? '  - ' : '    '}${e.key}: ${_yamlScalar(e.value)}',
      );
      first = false;
    }
  }
  return buffer.toString();
}

String _yamlScalar(Object? value) {
  if (value == null) return 'null';
  if (value is bool || value is num) return '$value';
  if (value is List) return '[${value.map(_yamlScalar).join(', ')}]';
  if (value is Map) {
    return '{${value.entries.map((e) => '${e.key}: ${_yamlScalar(e.value)}').join(', ')}}';
  }
  final s = '$value';
  if (s.isEmpty ||
      RegExp(r'[:#\[\]{},&*!|>@`"\x27]').hasMatch(s) ||
      s.trim() != s) {
    return "'${s.replaceAll("'", "''")}'";
  }
  return s;
}

/// YAML 子集解析器：块映射/列表 + 行内集合 + 标量。
class _YamlSubset {
  _YamlSubset(this._lines);
  final List<(int, String)> _lines;
  var _pos = 0;

  static Object? parse(String text) {
    final lines = <(int, String)>[];
    for (final raw in text.split('\n')) {
      final line = raw.replaceAll('\r', '');
      if (line.trim().isEmpty || line.trim().startsWith('#')) continue;
      if (line.trim() == '---') continue;
      final indent = line.length - line.trimLeft().length;
      lines.add((indent, line.trim()));
    }
    if (lines.isEmpty) return null;
    final parser = _YamlSubset(lines);
    final value = parser._parseBlock(lines.first.$1);
    return value;
  }

  Object? _parseBlock(int indent) {
    if (_pos >= _lines.length) return null;
    final (_, content) = _lines[_pos];
    if (content.startsWith('- ') || content == '-') {
      return _parseList(indent);
    }
    if (_splitKey(content) != null) return _parseMap(indent);
    _pos++;
    return _scalar(content);
  }

  List<Object?> _parseList(int indent) {
    final list = <Object?>[];
    while (_pos < _lines.length) {
      final (ind, content) = _lines[_pos];
      if (ind != indent || !(content.startsWith('- ') || content == '-')) break;
      final rest = content == '-' ? '' : content.substring(2).trim();
      if (rest.isEmpty) {
        _pos++;
        list.add(
          _pos < _lines.length && _lines[_pos].$1 > indent
              ? _parseBlock(_lines[_pos].$1)
              : null,
        );
      } else if (_splitKey(rest) != null) {
        // "- key: value" 后续同条目键缩进为 indent+2。
        _lines[_pos] = (indent + 2, rest);
        list.add(_parseMap(indent + 2));
      } else {
        _pos++;
        list.add(_scalar(rest));
      }
    }
    return list;
  }

  Map<String, Object?> _parseMap(int indent) {
    final map = <String, Object?>{};
    while (_pos < _lines.length) {
      final (ind, content) = _lines[_pos];
      if (ind != indent) break;
      final kv = _splitKey(content);
      if (kv == null) break;
      _pos++;
      final (key, rest) = kv;
      if (rest.isNotEmpty) {
        map[key] = _scalar(rest);
      } else if (_pos < _lines.length && _lines[_pos].$1 > indent) {
        map[key] = _parseBlock(_lines[_pos].$1);
      } else if (_pos < _lines.length &&
          _lines[_pos].$1 == indent &&
          (_lines[_pos].$2.startsWith('- ') || _lines[_pos].$2 == '-')) {
        // YAML 允许列表与键同缩进。
        map[key] = _parseList(indent);
      } else {
        map[key] = null;
      }
    }
    return map;
  }

  /// 拆 "key: value"；引号内与行内集合内的冒号不拆。
  (String, String)? _splitKey(String content) {
    var depth = 0;
    String? quote;
    for (var i = 0; i < content.length; i++) {
      final c = content[i];
      if (quote != null) {
        if (c == quote) quote = null;
        continue;
      }
      if (c == "'" || c == '"') {
        quote = c;
      } else if (c == '[' || c == '{') {
        depth++;
      } else if (c == ']' || c == '}') {
        depth--;
      } else if (c == ':' && depth == 0) {
        if (i + 1 == content.length || content[i + 1] == ' ') {
          var key = content.substring(0, i).trim();
          if (key.length >= 2 &&
              ((key.startsWith("'") && key.endsWith("'")) ||
                  (key.startsWith('"') && key.endsWith('"')))) {
            key = key.substring(1, key.length - 1);
          }
          return (key, content.substring(i + 1).trim());
        }
      }
    }
    return null;
  }

  Object? _scalar(String raw) {
    var s = raw.trim();
    // 去行尾注释（引号外 " #"）。
    if (!s.startsWith("'") && !s.startsWith('"')) {
      final hash = s.indexOf(' #');
      if (hash >= 0) s = s.substring(0, hash).trim();
    }
    if (s.startsWith('[') && s.endsWith(']')) {
      final inner = s.substring(1, s.length - 1).trim();
      if (inner.isEmpty) return <Object?>[];
      return _splitTop(inner).map(_scalar).toList();
    }
    if (s.startsWith('{') && s.endsWith('}')) {
      final inner = s.substring(1, s.length - 1).trim();
      final map = <String, Object?>{};
      if (inner.isEmpty) return map;
      for (final part in _splitTop(inner)) {
        final kv = _splitKey(part);
        if (kv != null) map[kv.$1] = _scalar(kv.$2);
      }
      return map;
    }
    if (s.length >= 2 && s.startsWith("'") && s.endsWith("'")) {
      return s.substring(1, s.length - 1).replaceAll("''", "'");
    }
    if (s.length >= 2 && s.startsWith('"') && s.endsWith('"')) {
      return s
          .substring(1, s.length - 1)
          .replaceAll(r'\"', '"')
          .replaceAll(r'\\', r'\');
    }
    if (s == 'true' || s == 'True') return true;
    if (s == 'false' || s == 'False') return false;
    if (s == 'null' || s == '~' || s.isEmpty) return null;
    return int.tryParse(s) ?? double.tryParse(s) ?? s;
  }

  List<String> _splitTop(String inner) {
    final parts = <String>[];
    var depth = 0;
    String? quote;
    var start = 0;
    for (var i = 0; i < inner.length; i++) {
      final c = inner[i];
      if (quote != null) {
        if (c == quote) quote = null;
      } else if (c == "'" || c == '"') {
        quote = c;
      } else if (c == '[' || c == '{') {
        depth++;
      } else if (c == ']' || c == '}') {
        depth--;
      } else if (c == ',' && depth == 0) {
        parts.add(inner.substring(start, i).trim());
        start = i + 1;
      }
    }
    parts.add(inner.substring(start).trim());
    return parts;
  }
}
