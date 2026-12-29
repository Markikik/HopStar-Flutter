import 'dart:io';

/// sing-box 规则集定义（第十一步：修规则集未定义阻断）。
///
/// 资料包第 3 节口径：6 内置集（广告 / CN 直连 / 境外代理 /
/// 流媒体 / AI / 社交）加自定义规则与 geo 更新。当前路由实际
/// 引用的三集先补齐定义：广告 geosite-category-ads-all、
/// CN 直连 geosite-cn + geoip-cn。其余三集（境外代理 / 流媒体 /
/// AI / 社交）的 tag 与路由落点资料包未给【待 Lucika 补】，
/// 不编造 tag，补齐后往 [requiredRuleSetTags] 注入即可。
///
/// 规则集文件来源资料包未定【待定】：不编造下载地址。来源做成
/// 可注入配置 [RuleSetSourceConfig]，三种形态：
/// - 本地文件（默认）：数据目录 rulesets/ 下的 .srs 文件，
///   随包分发时把文件放进安装目录 rulesets/ 并注入该目录；
/// - 远程下载：注入 https 地址后生成 type=remote 定义，
///   经主出站下载、按间隔更新；
/// - 缺失：连接前检查本地文件，缺哪几个明确报错指明，
///   不静默降级为全代理或全直连（降级等于规则失效还不自知）。

/// 当前路由引用的规则集 tag（DNS 规则 + 绕过大陆路由规则）。
const requiredRuleSetTags = <String>[
  'geosite-category-ads-all',
  'geosite-cn',
  'geoip-cn',
];

/// 规则集来源配置（可注入；默认本地文件）。
class RuleSetSourceConfig {
  const RuleSetSourceConfig({
    this.localDirectory = 'rulesets',
    this.remoteUrls = const {},
    this.updateInterval = '24h',
  });

  /// 本地 .srs 文件目录（相对路径以核心工作目录为基准，
  /// 随包分发注入安装目录下 rulesets 的绝对路径）。
  final String localDirectory;

  /// tag → https 下载地址。给了地址的集走远程定义，
  /// 没给的走本地文件。地址来源待定，不内置任何下载地址。
  final Map<String, String> remoteUrls;

  /// 远程规则集更新间隔（sing-box duration 格式）。
  final String updateInterval;

  String localPathFor(String tag) => '$localDirectory/$tag.srs';
  bool isRemote(String tag) => remoteUrls.containsKey(tag);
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
  final url = source.remoteUrls[tag]!;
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
