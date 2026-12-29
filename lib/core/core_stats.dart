import 'dart:convert';
import 'dart:io';

import '../config/config_generator.dart';
import 'core_types.dart';

/// 核心出站计数口径（第十步，Lucika 口径二选一写明）：
///
/// - 纯 Xray 链：Xray stats。配置注入 stats + api StatsService +
///   policy.system 出站上下行统计 + api-in 入站（127.0.0.1:10812），
///   查询走官方二进制 `xray api statsquery`，只取主出站
///   （链尾 proxy-(n-1)）uplink/downlink。链式 detour 下流量
///   最终经链尾出站，主出站计数即真实出口计数；前置跳计数不
///   重复计入，避免同一流量多跳重复。
/// - sing-box 链（含 AnyTLS/TUIC 整链或单核心形态）：
///   sing-box 官方包带 with_clash_api、不带 with_v2ray_api
///   （v1.14.10 官方 Linux 包 version 实查，2026-12-29），
///   故不用 v2ray_api，改 clash_api external_controller
///   （127.0.0.1:10812）GET /connections 的
///   uploadTotal/downloadTotal 全局计数。全局计数含直连出站，
///   归因判读靠串行探测前后差分 + 含糊重试（见 probe.dart），
///   差分含糊一律标出口未知，不报假出口。
/// - 两核心共用本地统计端口 10812（同一时刻只跑一个核心计划），
///   只监听 127.0.0.1，连接前冲突检查同其它本地端口，
///   被占明确报错不静默换端口。端口为 Windows 侧新增，
///   待 Lucika 确认口径。
///
/// 语法与计数增长已用官方 Xray v26.12.22 / sing-box v1.14.10
/// Linux 二进制实测（run -test / check + 经 SOCKS 实发流量后
/// 计数增长，2026-12-29 本机）；Windows 真机行为【未真机验证】。

/// 一次核心出站计数读数（字节，核心启动起累计）。
class TrafficCounter {
  const TrafficCounter({required this.uplink, required this.downlink});
  final int uplink;
  final int downlink;
  int get total => uplink + downlink;
}

/// 首页流量卡快照：速率与会话流量同源于 [TrafficCounter] 差分。
/// 字段为 null 表示测不到，界面显示未知，不推定。
class TrafficSnapshot {
  const TrafficSnapshot({
    this.uplinkRateBps,
    this.downlinkRateBps,
    this.sessionUplinkBytes,
    this.sessionDownlinkBytes,
  });
  final double? uplinkRateBps;
  final double? downlinkRateBps;
  final int? sessionUplinkBytes;
  final int? sessionDownlinkBytes;
  int? get sessionTotalBytes =>
      sessionUplinkBytes == null || sessionDownlinkBytes == null
      ? null
      : sessionUplinkBytes! + sessionDownlinkBytes!;
}

/// 计数读取函数：读不到返回 null（未知），不抛错给界面。
typedef TrafficCounterReader = Future<TrafficCounter?> Function();

/// 按计划选计数读取器。[xrayBinaryPath] 为已解析的 xray 二进制
/// 路径（statsquery 须调官方二进制）；缺失时 Xray 计数未知。
TrafficCounterReader trafficReaderForPlan(
  CorePlan plan, {
  String? xrayBinaryPath,
  int statsPort = LocalPorts.statsApi,
  Duration timeout = const Duration(seconds: 3),
}) {
  return switch (plan.kind) {
    CoreKind.xray => () => readXrayOutboundCounter(
      binaryPath: xrayBinaryPath,
      outboundTag: plan.mainOutboundTag,
      statsPort: statsPort,
      timeout: timeout,
    ),
    CoreKind.singBox => () => readSingBoxCounter(
      statsPort: statsPort,
      timeout: timeout,
    ),
  };
}

/// Xray statsquery 输出解析：取主出站 uplink/downlink。
/// value 缺失按 0（官方输出零值省略，实测确认）；主出站两项
/// 都不在输出里视为读不到返回 null，不拿 0 冒充。
TrafficCounter? parseXrayStatsQuery(String output, String outboundTag) {
  Object? decoded;
  try {
    decoded = jsonDecode(output);
  } catch (_) {
    return null;
  }
  if (decoded is! Map) return null;
  final stats = decoded['stat'];
  if (stats is! List) return null;
  int? uplink;
  int? downlink;
  for (final entry in stats) {
    if (entry is! Map) continue;
    final name = entry['name'];
    final value = entry['value'];
    final parsed = value is num ? value.toInt() : 0;
    if (name == 'outbound>>>$outboundTag>>>traffic>>>uplink') {
      uplink = parsed;
    } else if (name == 'outbound>>>$outboundTag>>>traffic>>>downlink') {
      downlink = parsed;
    }
  }
  if (uplink == null || downlink == null) return null;
  return TrafficCounter(uplink: uplink, downlink: downlink);
}

Future<TrafficCounter?> readXrayOutboundCounter({
  required String? binaryPath,
  required String outboundTag,
  int statsPort = LocalPorts.statsApi,
  Duration timeout = const Duration(seconds: 3),
}) async {
  if (binaryPath == null) return null;
  try {
    final result = await Process.run(binaryPath, [
      'api',
      'statsquery',
      '--server=${LocalPorts.listenAddress}:$statsPort',
      '-pattern',
      'outbound>>>$outboundTag>>>traffic',
    ]).timeout(timeout);
    if (result.exitCode != 0) return null;
    return parseXrayStatsQuery('${result.stdout}', outboundTag);
  } catch (_) {
    return null;
  }
}

/// sing-box clash_api /connections 输出解析：全局上下行总量。
TrafficCounter? parseSingBoxConnections(String body) {
  Object? decoded;
  try {
    decoded = jsonDecode(body);
  } catch (_) {
    return null;
  }
  if (decoded is! Map) return null;
  final up = decoded['uploadTotal'];
  final down = decoded['downloadTotal'];
  if (up is! num || down is! num) return null;
  return TrafficCounter(uplink: up.toInt(), downlink: down.toInt());
}

Future<TrafficCounter?> readSingBoxCounter({
  int statsPort = LocalPorts.statsApi,
  Duration timeout = const Duration(seconds: 3),
}) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client
        .getUrl(
          Uri.parse(
            'http://${LocalPorts.listenAddress}:$statsPort/connections',
          ),
        )
        .timeout(timeout);
    final response = await request.close().timeout(timeout);
    if (response.statusCode != 200) return null;
    final body = await response.transform(utf8.decoder).join().timeout(timeout);
    return parseSingBoxConnections(body);
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

/// 流量差分器：会话基线为连接后首次成功读数，速率按相邻两次
/// 成功读数差分。计数回退（核心重启）时重置基线与速率，
/// 不报负速率；读不到时快照为 null（未知）。
class TrafficSampler {
  TrafficCounter? _baseline;
  TrafficCounter? _last;
  DateTime? _lastAt;

  void reset() {
    _baseline = null;
    _last = null;
    _lastAt = null;
  }

  TrafficSnapshot? add(TrafficCounter? counter, DateTime now) {
    if (counter == null) return null;
    final baseline = _baseline;
    final last = _last;
    if (baseline == null ||
        counter.uplink < baseline.uplink ||
        counter.downlink < baseline.downlink) {
      _baseline = counter;
      _last = counter;
      _lastAt = now;
      return const TrafficSnapshot(
        sessionUplinkBytes: 0,
        sessionDownlinkBytes: 0,
      );
    }
    double? upRate;
    double? downRate;
    final lastAt = _lastAt;
    if (last != null && lastAt != null) {
      final seconds = now.difference(lastAt).inMilliseconds / 1000;
      if (seconds > 0 &&
          counter.uplink >= last.uplink &&
          counter.downlink >= last.downlink) {
        upRate = (counter.uplink - last.uplink) / seconds;
        downRate = (counter.downlink - last.downlink) / seconds;
      }
    }
    _last = counter;
    _lastAt = now;
    return TrafficSnapshot(
      uplinkRateBps: upRate,
      downlinkRateBps: downRate,
      sessionUplinkBytes: counter.uplink - baseline.uplink,
      sessionDownlinkBytes: counter.downlink - baseline.downlink,
    );
  }
}

/// 字节数展示：未知由调用方处理，这里只格式化已知值。
String formatBytes(num bytes) {
  if (bytes < 1024) return '${bytes.toStringAsFixed(0)} B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / 1024 / 1024).toStringAsFixed(2)} MB';
  }
  return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
}

String formatRate(double bytesPerSecond) => '${formatBytes(bytesPerSecond)}/s';
