// 数据口径（资料包第 4 节）：节点字段以 Android ProfileItem 为准，
// 类型/名称/地址/端口/凭据与传输/TLS/高级字段全量保留，
// 分享链接导入导出往返不丢字段。
//
// 【未核实】ProfileItem 的完整字段清单资料包未给出，本版用已知字段 +
// [rawFields] 原样保留未知字段，拿到字段清单后逐项强类型化。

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

  /// TUIC/AnyTLS 走 sing-box，其余以 Xray 语义为准。
  bool get usesSingBox => this == NodeType.tuic || this == NodeType.anytls;

  static NodeType fromLabel(String label) {
    for (final t in values) {
      if (t.label.toLowerCase() == label.toLowerCase()) return t;
    }
    throw ArgumentError('未知节点类型：$label');
  }
}

/// 节点（ProfileItem 的 Windows 侧模型第一版）。
class NodeProfile {
  const NodeProfile({
    required this.id,
    required this.type,
    required this.name,
    required this.address,
    required this.port,
    this.credential = '',
    this.transport = 'tcp',
    this.tlsSecurity = '',
    this.sni = '',
    this.groupId = '',
    this.rawFields = const {},
  });

  final String id;
  final NodeType type;
  final String name;
  final String address;
  final int port;

  /// 凭据：UUID / 密码 / PSK 等，按类型解释。
  final String credential;

  /// 传输方式：tcp/ws/grpc/xhttp 等。【未核实】完整枚举待字段清单。
  final String transport;

  /// TLS 安全类型：tls/reality/none/空。Trojan 为 none 时生成配置须拦截报错。
  final String tlsSecurity;
  final String sni;

  /// 所属分组（订阅或固定自定义分组）。
  final String groupId;

  /// 未强类型化的高级字段原样保留，保证往返不丢字段。
  final Map<String, Object?> rawFields;

  bool get isSocksLanding => type == NodeType.socks;

  NodeProfile copyWith({String? id, String? name, String? groupId}) {
    return NodeProfile(
      id: id ?? this.id,
      type: type,
      name: name ?? this.name,
      address: address,
      port: port,
      credential: credential,
      transport: transport,
      tlsSecurity: tlsSecurity,
      sni: sni,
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
    'groupId': groupId,
    'rawFields': rawFields,
  };

  factory NodeProfile.fromJson(Map<String, Object?> json) {
    return NodeProfile(
      id: json['id']! as String,
      type: NodeType.fromLabel(json['type']! as String),
      name: json['name']! as String,
      address: json['address']! as String,
      port: json['port']! as int,
      credential: (json['credential'] as String?) ?? '',
      transport: (json['transport'] as String?) ?? 'tcp',
      tlsSecurity: (json['tlsSecurity'] as String?) ?? '',
      sni: (json['sni'] as String?) ?? '',
      groupId: (json['groupId'] as String?) ?? '',
      rawFields:
          (json['rawFields'] as Map?)?.cast<String, Object?>() ?? const {},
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

  /// 解析 Subscription-Userinfo 头：upload=; download=; total=; expire=。
  factory Subscription.fromUserinfo({
    required String id,
    required String name,
    required String url,
    required String userinfo,
    bool enabled = true,
    int updateIntervalHours = 0,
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
