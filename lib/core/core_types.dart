import '../config/config_generator.dart';
import '../models/profile.dart';

/// 核心编排类型（第一里程碑第三步）。
///
/// 双核心（Xray 主力 + sing-box 侧车）还是 sing-box 单核心，
/// 第一里程碑实测对照定【未定】；代码结构两条都留得下：
/// [CoreTopology] 决定计划生成，编排层只认 [CorePlan]。

/// 核心种类。
enum CoreKind {
  xray('Xray', 'xray'),
  singBox('sing-box', 'sing-box');

  const CoreKind(this.label, this.binaryBaseName);
  final String label;

  /// 二进制基础名（Windows 下加 .exe）。
  final String binaryBaseName;
}

/// 核心形态【未定，实测对照后定】。
enum CoreTopology {
  /// 双核心：纯 Xray 链跑 Xray，含 AnyTLS/TUIC 整链跑 sing-box。
  dualCore('双核心'),

  /// sing-box 单核心：所有链都跑 sing-box。
  singBoxSingle('sing-box 单核心');

  const CoreTopology(this.label);
  final String label;
}

/// 代理模式：系统代理 / TUN。
enum ProxyMode {
  systemProxy('系统代理'),
  tun('TUN');

  const ProxyMode(this.label);
  final String label;
}

/// 一次连接要启动的核心计划：跑哪个核心、用哪份配置。
class CorePlan {
  const CorePlan({
    required this.kind,
    required this.config,
    required this.members,
    required this.routeMode,
    this.proxyMode = ProxyMode.systemProxy,
  });

  final CoreKind kind;
  final Map<String, Object?> config;
  final List<NodeProfile> members;
  final RouteMode routeMode;

  /// 系统代理 / TUN。TUN 时配置含 tun 入站，不写系统代理。
  final ProxyMode proxyMode;

  String get displayName => members.map((m) => m.name).join(' → ');

  /// 主出站 tag（链尾）：核心出站计数只取此出站，
  /// 前置跳不重复计入同一流量。
  String get mainOutboundTag => 'proxy-${members.length - 1}';
}

/// 按形态与链路成员生成计划。生成失败抛 [ConfigException] 指明原因，
/// 不静默少跳。
CorePlan buildCorePlan({
  required List<NodeProfile> members,
  required RouteMode routeMode,
  required CoreTopology topology,
  bool antiLeak = true,
  ProxyMode proxyMode = ProxyMode.systemProxy,
  RuleSetSourceConfig ruleSets = const RuleSetSourceConfig(),
  ConfigOptions options = const ConfigOptions(),
}) {
  if (members.isEmpty) {
    throw ConfigException('尚无选中节点，无法连接');
  }
  for (final m in members) {
    if (m.type.isUnsupported) {
      throw ConfigException(
        '节点「${m.name}」类型 ${m.type.label} 两核心均不支持生成，'
        '请换节点（MASQUE/Custom/分组类暂无核心实现）',
      );
    }
  }
  final needsSingBox = members.any((m) => m.type.usesSingBox);
  // Xray 独有：WireGuard 出站、XHTTP 传输（sing-box 无）。
  final needsXray = members.any(
    (m) => m.type == NodeType.wireguard || m.transport.toLowerCase() == 'xhttp',
  );
  if (needsSingBox && needsXray) {
    throw ConfigException(
      '链路混有 sing-box 独有协议（TUIC/AnyTLS/Hysteria）与 '
      'Xray 独有项（WireGuard/XHTTP），单核心无法生成，请拆链',
    );
  }
  final useSingBox =
      needsSingBox || (topology == CoreTopology.singBoxSingle && !needsXray);
  if (useSingBox) {
    return CorePlan(
      kind: CoreKind.singBox,
      config: generateSingBoxConfig(
        members: members,
        mode: routeMode,
        antiLeak: antiLeak,
        tun: proxyMode == ProxyMode.tun,
        ruleSets: ruleSets,
        options: options,
      ),
      members: members,
      routeMode: routeMode,
      proxyMode: proxyMode,
    );
  }
  return CorePlan(
    kind: CoreKind.xray,
    config: generateXrayConfig(
      members: members,
      mode: routeMode,
      antiLeak: antiLeak,
      tun: proxyMode == ProxyMode.tun,
      options: options,
    ),
    members: members,
    routeMode: routeMode,
    proxyMode: proxyMode,
  );
}

/// 核心二进制未找到：明确提示未接入，不假装连通。
class CoreBinaryMissing implements Exception {
  CoreBinaryMissing(this.kind, this.searchedPaths);
  final CoreKind kind;
  final List<String> searchedPaths;
  @override
  String toString() =>
      '核心未接入：未找到 ${kind.label} 二进制（已查 ${searchedPaths.join('、')}），'
      '放入 cores 目录后重试';
}
