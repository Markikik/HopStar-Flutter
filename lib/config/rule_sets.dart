import 'dart:io';

/// sing-box 规则集定义（第十一步补三集，第十二步补齐六集）。
///
/// Lucika 2026-12-29 口径：6 内置集（广告 / CN 直连 / 境外代理 /
/// 流媒体 / AI / 社交），AI、流媒体、社交三集类目与 Xray 六类
/// 一一对应、路由落点都是代理出站；ads 拦截、cn/geoip-cn 直连、
/// 国外代理 geolocation-!cn 兜底不漏。类目名已实查 Loyalsoldier
/// geosite.dat（2026-12-29 本机下载 strings 核对含
/// CATEGORY-AI-!CN / CATEGORY-ENTERTAINMENT /
/// CATEGORY-SOCIAL-MEDIA-!CN / GEOLOCATION-!CN）。
///
/// 来源（2026-12-29 实查 HTTP 200 后写入，不凭印象）：
/// - Xray dat：Loyalsoldier geosite.dat / geoip.dat
///   （CI 下载入 cores，见 .github/workflows/build-windows.yml）；
/// - sing-box srs：SagerNet sing-geosite / sing-geoip 的
///   rule-set 分支同名 .srs，默认远程定义经主出站下载、
///   24h 更新；来源可注入覆盖，[RuleSetSourceConfig.localOnlyTags]
///   指定走本地文件的集，本地缺失连接前指明缺哪几个，
///   不静默降级为全代理或全直连。

/// 六集 tag（CN 直连含 geosite + geoip 两文件，共 7 个文件）。
const ruleSetAdsTag = 'geosite-category-ads-all';
const ruleSetCnTag = 'geosite-cn';
const ruleSetGeoipCnTag = 'geoip-cn';
const ruleSetOverseasTag = 'geosite-geolocation-!cn';
const ruleSetAiTag = 'geosite-category-ai-!cn';
const ruleSetStreamingTag = 'geosite-category-entertainment';
const ruleSetSocialTag = 'geosite-category-social-media-!cn';

const requiredRuleSetTags = <String>[
  ruleSetAdsTag,
  ruleSetCnTag,
  ruleSetGeoipCnTag,
  ruleSetOverseasTag,
  ruleSetAiTag,
  ruleSetStreamingTag,
  ruleSetSocialTag,
];

/// 路由落点为代理出站的四集（境外兜底 + AI/流媒体/社交）。
const proxyRuleSetTags = <String>[
  ruleSetAiTag,
  ruleSetStreamingTag,
  ruleSetSocialTag,
  ruleSetOverseasTag,
];

/// 默认远程来源（2026-12-29 实查 200，SagerNet 官方仓库
/// rule-set 分支）。可注入覆盖，不写死为唯一来源。
const verifiedRuleSetRemoteUrls = <String, String>{
  ruleSetAdsTag: 'https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/geosite-category-ads-all.srs',
  ruleSetCnTag: 'https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/geosite-cn.srs',
  ruleSetGeoipCnTag: 'https://raw.githubusercontent.com/SagerNet/sing-geoip/rule-set/geoip-cn.srs',
  ruleSetOverseasTag: 'https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/geosite-geolocation-!cn.srs',
  ruleSetAiTag: 'https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/geosite-category-ai-!cn.srs',
  ruleSetStreamingTag: 'https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/geosite-category-entertainment.srs',
  ruleSetSocialTag: 'https://raw.githubusercontent.com/SagerNet/sing-geosite/rule-set/geosite-category-social-media-!cn.srs',
};

/// 规则集来源配置（可注入；默认本地文件）。
class RuleSetSourceConfig {
  const RuleSetSourceConfig({
    this.localDirectory = 'rulesets',
    this.remoteUrls = const {},
    this.localOnlyTags = const {},
    this.useVerifiedRemoteDefaults = true,
    this.updateInterval = '24h',
  });

  /// 本地 .srs 文件目录（相对路径以核心工作目录为基准，
  /// 随包分发注入安装目录下 rulesets 的绝对路径）。
  final String localDirectory;

  /// tag → https 下载地址注入覆盖。没注入且
  /// [useVerifiedRemoteDefaults] 开时用实查的 SagerNet 默认地址。
  final Map<String, String> remoteUrls;

  /// 强制走本地文件的集（随包分发/离线场景注入）。
  final Set<String> localOnlyTags;

  /// 是否用实查默认远程地址。关掉则未注入地址的集走本地文件，
  /// 缺失连接前明确报错。
  final bool useVerifiedRemoteDefaults;

  /// 远程规则集更新间隔（sing-box duration 格式）。
  final String updateInterval;

  String localPathFor(String tag) => '$localDirectory/$tag.srs';

  String? remoteUrlFor(String tag) {
    if (localOnlyTags.contains(tag)) return null;
    return remoteUrls[tag] ??
        (useVerifiedRemoteDefaults ? verifiedRuleSetRemoteUrls[tag] : null);
  }

  bool isRemote(String tag) => remoteUrlFor(tag) != null;
}

/// 生成 sing-box route.rule_set 定义段。
/// [downloadDetour] 为远程下载走的主出站 tag。
/// 远程地址非 https 直接报错，不静默改走本地。
List<Map<String, Object?>> buildRuleSetDefinitions(
  RuleSetSourceConfig source, {
  required String downloadDetour,
  List<String> tags = requiredRuleSetTags,
}) {
  return [
    for (final tag in tags)
      if (source.isRemote(tag))
        _remoteDefinition(tag, source, downloadDetour)
      else
        {
          'type': 'local',
          'tag': tag,
          'format': 'binary',
          'path': source.localPathFor(tag),
        },
  ];
}

Map<String, Object?> _remoteDefinition(
  String tag,
  RuleSetSourceConfig source,
  String downloadDetour,
) {
  final url = source.remoteUrlFor(tag)!;
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
    throw FormatException('规则集「$tag」远程地址须为 https：$url');
  }
  return {
    'type': 'remote',
    'tag': tag,
    'format': 'binary',
    'url': url,
    'download_detour': downloadDetour,
    'update_interval': source.updateInterval,
  };
}

/// 连接前检查：本地形态的规则集文件缺哪几个。
/// 远程形态不查本地文件（核心启动时下载，下载失败核心报错）。
/// [exists] 可注入便于测试；默认查真实文件系统。
List<String> missingLocalRuleSetFiles(
  RuleSetSourceConfig source, {
  bool Function(String path)? exists,
  List<String> tags = requiredRuleSetTags,
}) {
  final check = exists ?? (path) => File(path).existsSync();
  return [
    for (final tag in tags)
      if (!source.isRemote(tag) && !check(source.localPathFor(tag)))
        source.localPathFor(tag),
  ];
}

/// 缺失报错文案：指明缺哪几个文件、放哪，不静默降级。
String missingRuleSetMessage(List<String> missing) =>
    '规则集文件缺失：${missing.join('、')}。请把规则集文件放入'
    '对应目录（或在设置注入远程下载地址）后重试；'
    '未启动核心、未写系统代理，不静默降级为全代理/全直连';
