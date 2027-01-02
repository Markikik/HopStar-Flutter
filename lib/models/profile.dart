// 数据口径（资料包第 4 节）：节点字段以 Android ProfileItem 为准，
// 类型/名称/地址/端口/凭据与传输/TLS/高级字段全量保留，
// 分享链接导入导出往返不丢字段。
//
// Lucika 第一轮审计口径：ProfileItem 字段已补，不要再标未给。
// 本版按资料包字段类别强类型化（类型/名称/地址/端口/凭据/传输/TLS/
// 高级字段）；逐协议高级字段以强类型字段 + [rawFields] 全量保留兜底，
// 往返不丢字段。分享链接逐格式字段映射待同状态截图与基线对照。

/// 协议类型（资料包第 3 节全集）。
enum NodeType {
  vmess('VMess'),
  custom('Custom'),
  shadowsocks('Shadowsocks'),
  socks('SOCKS'),
  vless('VLESS'),
  trojan('Trojan'),
  wireguard('WireGuard'),
  tuic('TUIC'),
  hysteria2('Hysteria2'),
  hysteria('Hysteria'),
  http('HTTP'),
  masque('MASQUE'),
  anytls('AnyTLS'),
  policyGroup('PolicyGroup'),
  proxyChain('ProxyChain'),
  customOutbound('CustomOutbound');

  const NodeType(this.label);
  final String label;

  /// TUIC/AnyTLS/Hysteria 系走 sing-box（Xray 无此协议），其余以 Xray 为准。
  bool get usesSingBox =>
      this == NodeType.tuic ||
      this == NodeType.anytls ||
      this == NodeType.hysteria2 ||
      this == NodeType.hysteria;

  /// 两核心都生成不了的类型（界面标注不支持，不假装可连）。
  bool get isUnsupported =>
      this == NodeType.masque ||
      this == NodeType.custom ||
      this == NodeType.policyGroup ||
      this == NodeType.proxyChain ||
      this == NodeType.customOutbound;

  static NodeType fromLabel(String label) {
    for (final t in values) {
      if (t.label.toLowerCase() == label.toLowerCase()) return t;
    }
    throw ArgumentError('未知节点类型：$label');
  }
}

/// 传输方式强类型（资料包：传输字段全量保留）。
enum TransportType {
  tcp('tcp'),
  ws('ws'),
  grpc('grpc'),
  xhttp('xhttp'),
  httpupgrade('httpupgrade'),
  kcp('kcp'),
  quic('quic'),
  unknown('');

  const TransportType(this.label);
  final String label;
  static TransportType fromLabel(String? v) => values.firstWhere(
    (e) => e.label == (v ?? '').toLowerCase(),
    orElse: () => TransportType.unknown,
  );
}

/// TLS 安全类型强类型。
enum TlsSecurity {
  none('none'),
  tls('tls'),
  reality('reality'),
  unknown('');

  const TlsSecurity(this.label);
  final String label;
  static TlsSecurity fromLabel(String? v) => values.firstWhere(
    (e) => e.label == (v ?? '').toLowerCase(),
    orElse: () => TlsSecurity.unknown,
  );
}

/// 节点（ProfileItem 的 Windows 侧模型）。
class NodeProfile {
  const NodeProfile({
    required this.id,
    required this.type,
    required this.name,
    required this.address,
    required this.port,
    this.credential = '',
    this.transportType = TransportType.tcp,
    this.tlsSecurityType = TlsSecurity.unknown,
    this.sni = '',
    this.groupId = '',
    this.username = '',
    this.uuid = '',
    this.method = '',
    this.flow = '',
    this.path = '',
    this.host = '',
    this.serviceName = '',
    this.alpn = const [],
    this.fingerprint = '',
    this.publicKey = '',
    this.shortId = '',
    this.allowInsecure = false,
    this.regionCode = '',
    this.rawFields = const {},
  });

  final String id;
  final NodeType type;
  final String name;
  final String address;
  final int port;

  /// 凭据：UUID / 密码 / PSK 等，按类型解释。
  final String credential;

  final TransportType transportType;

  /// Trojan 为 none 时生成配置须拦截报错。
  final TlsSecurity tlsSecurityType;
  final String sni;

  // 高级字段强类型（逐协议取用，未覆盖的仍在 rawFields 全量保留）。
  final String username;
  final String uuid;
  final String method;
  final String flow;
  final String path;
  final String host;
  final String serviceName;
  final List<String> alpn;
  final String fingerprint;
  final String publicKey;
  final String shortId;
  final bool allowInsecure;

  /// 地区代码（筛选面板地区多选用，如 HK/US；空表示未知）。
  final String regionCode;

  /// 兼容字符串口径（配置生成与旧数据）。
  String get transport => transportType == TransportType.unknown
      ? ((rawFields['transport'] as String?) ?? 'tcp')
      : transportType.label;
  String get tlsSecurity => tlsSecurityType == TlsSecurity.unknown
      ? ((rawFields['tlsSecurity'] as String?) ?? '')
      : tlsSecurityType.label;

  /// 所属分组（订阅或固定自定义分组）。
  final String groupId;

  /// 未强类型化的高级字段原样保留，保证往返不丢字段。
  final Map<String, Object?> rawFields;

  bool get isSocksLanding => type == NodeType.socks;

  NodeProfile copyWith({
    String? id,
    String? name,
    String? groupId,
    String? address,
    int? port,
    String? credential,
    TransportType? transportType,
    TlsSecurity? tlsSecurityType,
    String? sni,
    String? username,
    String? regionCode,
  }) {
    return NodeProfile(
      id: id ?? this.id,
      type: type,
      name: name ?? this.name,
      address: address ?? this.address,
      port: port ?? this.port,
      credential: credential ?? this.credential,
      transportType: transportType ?? this.transportType,
      tlsSecurityType: tlsSecurityType ?? this.tlsSecurityType,
      sni: sni ?? this.sni,
      username: username ?? this.username,
      uuid: uuid,
      method: method,
      flow: flow,
      path: path,
      host: host,
      serviceName: serviceName,
      alpn: alpn,
      fingerprint: fingerprint,
      publicKey: publicKey,
      shortId: shortId,
      allowInsecure: allowInsecure,
      regionCode: regionCode ?? this.regionCode,
      groupId: groupId ?? this.groupId,
      rawFields: rawFields,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'type': type.label,
    'name': name,
    'address': address,
    'port': port,
    'credential': credential,
    'transport': transport,
    'tlsSecurity': tlsSecurity,
    'sni': sni,
    'username': username,
    'uuid': uuid,
    'method': method,
    'flow': flow,
    'path': path,
    'host': host,
    'serviceName': serviceName,
    'alpn': alpn,
    'fingerprint': fingerprint,
    'publicKey': publicKey,
    'shortId': shortId,
    'allowInsecure': allowInsecure,
    'regionCode': regionCode,
    'groupId': groupId,
    'rawFields': rawFields,
  };

  factory NodeProfile.fromJson(Map<String, Object?> json) {
    final raw =
        (json['rawFields'] as Map?)?.cast<String, Object?>() ?? const {};
    String pick(String key) =>
        (json[key] as String?) ?? (raw[key] as String?) ?? '';
    return NodeProfile(
      id: json['id']! as String,
      type: NodeType.fromLabel(json['type']! as String),
      name: json['name']! as String,
      address: json['address']! as String,
      port: json['port']! as int,
      credential: (json['credential'] as String?) ?? '',
      transportType: TransportType.fromLabel(
        (json['transport'] as String?) ?? 'tcp',
      ),
      tlsSecurityType: TlsSecurity.fromLabel(json['tlsSecurity'] as String?),
      sni: (json['sni'] as String?) ?? '',
      groupId: (json['groupId'] as String?) ?? '',
      username: pick('username'),
      uuid: pick('uuid'),
      method: pick('method'),
      flow: pick('flow'),
      path: pick('path'),
      host: pick('host'),
      serviceName: pick('serviceName'),
      alpn: ((json['alpn'] as List?) ?? (raw['alpn'] as List?) ?? const [])
          .cast<String>(),
      fingerprint: pick('fingerprint'),
      publicKey: pick('publicKey'),
      shortId: pick('shortId'),
      allowInsecure:
          (json['allowInsecure'] as bool?) ??
          (raw['allowInsecure'] as bool?) ??
          false,
      regionCode: pick('regionCode'),
      rawFields: raw,
    );
  }
}

/// 固定自定义分组 id：订阅管理不能删改该组，
/// 复制订阅节点到自定义后不随订阅更新消失。
const customGroupId = 'custom';

/// 链式组合：名称、成员有序列表（顺序即跳序）、克隆删除。
class ProxyChain {
  const ProxyChain({
    required this.id,
    required this.name,
    required this.memberIds,
  });

  final String id;
  final String name;

  /// 成员节点 id 有序列表，第一跳在前、落地在最后。
  final List<String> memberIds;

  ProxyChain clone({required String newId, String? newName}) {
    return ProxyChain(
      id: newId,
      name: newName ?? '$name 副本',
      memberIds: List.of(memberIds),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'memberIds': memberIds,
  };

  factory ProxyChain.fromJson(Map<String, Object?> json) {
    return ProxyChain(
      id: json['id']! as String,
      name: json['name']! as String,
      memberIds: (json['memberIds']! as List).cast<String>(),
    );
  }
}

/// 订阅：名称、地址、启用、用量/到期（Subscription-Userinfo）、更新间隔。
class Subscription {
  const Subscription({
    required this.id,
    required this.name,
    required this.url,
    this.enabled = true,
    this.updateIntervalHours = 0,
    this.uploadBytes,
    this.downloadBytes,
    this.totalBytes,
    this.expireAt,
    this.lastUpdatedAt,
  });

  final String id;
  final String name;
  final String url;
  final bool enabled;

  /// 更新间隔（小时），0 表示不定时更新。【未核实】单位待口径确认。
  final int updateIntervalHours;
  final int? uploadBytes;
  final int? downloadBytes;
  final int? totalBytes;
  final DateTime? expireAt;

  /// 最近一次成功更新订阅内容的时间；从未成功更新为 null，
  /// 界面显示「上次更新 未更新」，不拿添加时间冒充。
  final DateTime? lastUpdatedAt;

  Subscription copyWith({
    String? name,
    String? url,
    bool? enabled,
    int? updateIntervalHours,
    int? uploadBytes,
    int? downloadBytes,
    int? totalBytes,
    DateTime? expireAt,
    DateTime? lastUpdatedAt,
  }) => Subscription(
    id: id,
    name: name ?? this.name,
    url: url ?? this.url,
    enabled: enabled ?? this.enabled,
    updateIntervalHours: updateIntervalHours ?? this.updateIntervalHours,
    uploadBytes: uploadBytes ?? this.uploadBytes,
    downloadBytes: downloadBytes ?? this.downloadBytes,
    totalBytes: totalBytes ?? this.totalBytes,
    expireAt: expireAt ?? this.expireAt,
    lastUpdatedAt: lastUpdatedAt ?? this.lastUpdatedAt,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'enabled': enabled,
    'updateIntervalHours': updateIntervalHours,
    'uploadBytes': uploadBytes,
    'downloadBytes': downloadBytes,
    'totalBytes': totalBytes,
    'expireAt': expireAt?.toIso8601String(),
    'lastUpdatedAt': lastUpdatedAt?.toIso8601String(),
  };

  factory Subscription.fromJson(Map<String, Object?> json) => Subscription(
    id: json['id']! as String,
    name: json['name']! as String,
    url: json['url']! as String,
    enabled: (json['enabled'] as bool?) ?? true,
    updateIntervalHours: (json['updateIntervalHours'] as int?) ?? 0,
    uploadBytes: json['uploadBytes'] as int?,
    downloadBytes: json['downloadBytes'] as int?,
    totalBytes: json['totalBytes'] as int?,
    expireAt: json['expireAt'] == null
        ? null
        : DateTime.parse(json['expireAt']! as String),
    lastUpdatedAt: json['lastUpdatedAt'] == null
        ? null
        : DateTime.parse(json['lastUpdatedAt']! as String),
  );

  /// 解析 Subscription-Userinfo 头：upload=; download=; total=; expire=。
  factory Subscription.fromUserinfo({
    required String id,
    required String name,
    required String url,
    required String userinfo,
    bool enabled = true,
    int updateIntervalHours = 0,
    DateTime? lastUpdatedAt,
  }) {
    final fields = <String, int>{};
    for (final part in userinfo.split(';')) {
      final kv = part.trim().split('=');
      if (kv.length == 2) {
        final value = int.tryParse(kv[1].trim());
        if (value != null) fields[kv[0].trim()] = value;
      }
    }
    final expire = fields['expire'];
    return Subscription(
      id: id,
      name: name,
      url: url,
      enabled: enabled,
      updateIntervalHours: updateIntervalHours,
      uploadBytes: fields['upload'],
      downloadBytes: fields['download'],
      totalBytes: fields['total'],
      expireAt: expire == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(expire * 1000),
      lastUpdatedAt: lastUpdatedAt,
    );
  }
}

/// 订阅更新结果：更新绝不自动删除链式组合和自定义节点，
/// 成员重绑或失效提示。
class SubscriptionUpdateResult {
  const SubscriptionUpdateResult({
    required this.nodes,
    required this.chains,
    required this.missingMemberNames,
  });

  /// 更新后的全部节点（新订阅节点 + 原自定义/手动节点）。
  final List<NodeProfile> nodes;

  /// 原样保留的链式组合。
  final List<ProxyChain> chains;

  /// 更新后失效的链路成员名称（须明确提示，不静默少跳）。
  final List<String> missingMemberNames;
}

/// 应用一次订阅更新：只替换该订阅分组的节点，
/// 自定义分组节点与链式组合原样保留；链路成员按 id 重绑，
/// 找不到的成员记入失效名单。
SubscriptionUpdateResult applySubscriptionUpdate({
  required String subscriptionId,
  required List<NodeProfile> currentNodes,
  required List<NodeProfile> fetchedNodes,
  required List<ProxyChain> chains,
}) {
  final kept = currentNodes.where((n) => n.groupId != subscriptionId).toList();
  final nodes = [...kept, ...fetchedNodes];
  final byId = {for (final n in nodes) n.id: n};
  final oldById = {for (final n in currentNodes) n.id: n};
  final missing = <String>[];
  for (final chain in chains) {
    for (final memberId in chain.memberIds) {
      if (!byId.containsKey(memberId)) {
        missing.add(oldById[memberId]?.name ?? memberId);
      }
    }
  }
  return SubscriptionUpdateResult(
    nodes: nodes,
    chains: chains,
    missingMemberNames: missing,
  );
}

/// 自定义规则类型与动作（设置页编辑，配置生成注入）。
enum CustomRuleType {
  domain('域名'),
  domainSuffix('域名后缀'),
  ipCidr('IP 网段');

  const CustomRuleType(this.label);
  final String label;
  static CustomRuleType fromName(String? name) => values.firstWhere(
    (e) => e.name == name,
    orElse: () => CustomRuleType.domainSuffix,
  );
}

enum CustomRuleAction {
  proxy('走代理'),
  direct('直连'),
  block('拦截');

  const CustomRuleAction(this.label);
  final String label;
  static CustomRuleAction fromName(String? name) => values.firstWhere(
    (e) => e.name == name,
    orElse: () => CustomRuleAction.proxy,
  );
}

class CustomRule {
  const CustomRule({
    required this.id,
    required this.type,
    required this.value,
    required this.action,
    this.enabled = true,
  });

  final String id;
  final CustomRuleType type;
  final String value;
  final CustomRuleAction action;
  final bool enabled;

  CustomRule copyWith({bool? enabled, String? value}) => CustomRule(
    id: id,
    type: type,
    value: value ?? this.value,
    action: action,
    enabled: enabled ?? this.enabled,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'type': type.name,
    'value': value,
    'action': action.name,
    'enabled': enabled,
  };

  factory CustomRule.fromJson(Map<String, Object?> json) => CustomRule(
    id: json['id']! as String,
    type: CustomRuleType.fromName(json['type'] as String?),
    value: json['value']! as String,
    action: CustomRuleAction.fromName(json['action'] as String?),
    enabled: json['enabled'] != false,
  );

  /// 校验并规范化输入；不合法抛 FormatException 指明原因。
  static String validateValue(CustomRuleType type, String raw) {
    final value = raw.trim().toLowerCase();
    if (value.isEmpty) throw const FormatException('规则内容不能为空');
    if (type == CustomRuleType.ipCidr) {
      final parts = value.split('/');
      if (parts.length != 2) {
        throw const FormatException('IP 网段须为 CIDR 形式，如 192.168.0.0/16');
      }
      final prefix = int.tryParse(parts[1]);
      final octets = parts[0].split('.');
      final validIp =
          octets.length == 4 &&
          octets.every((o) {
            final n = int.tryParse(o);
            return n != null && n >= 0 && n <= 255;
          });
      if (!validIp || prefix == null || prefix < 0 || prefix > 32) {
        throw const FormatException('IP 网段不合法，须为 IPv4 CIDR');
      }
      return value;
    }
    final domain = value.replaceFirst(RegExp(r'^\*\.'), '');
    if (!RegExp(
      r'^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$',
    ).hasMatch(domain)) {
      throw const FormatException('域名不合法，如 example.com');
    }
    return domain;
  }
}
