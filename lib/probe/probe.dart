// 探测引擎（Lucika 2026-12-29 纠正口径）：
// - 列表节点延迟 = 到节点服务器实测（TCP 连接计时），节点域名
//   五端点 IP 直连 DoH 竞速解析（无明文回退，旧缓存兜底）；
// - 首页出口延迟 = 经本地 SOCKS 的 HTTPS 全程 generate_204：
//   默认 gstatic、备用 google、用户可配置；一次预热丢弃，
//   三次串行复用连接取中位数；直连模式不测显示未测；
// - IP 质量 12 源并行一次出结果不渐进，连通时检测走代理出口，
//   失败显示未知，不回退直连；13 服务真实出口同理，
//   Bilibili 只直连或未知，不报假出口。
// 12 源与 13 服务名单为 Lucika 注入（连接聊天 2026-12-29）；
// 各源查询路径为 Windows 侧实现，待逐页审计核对【未核实路径】。
// 测不到一律未知，不推定。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../config/config_generator.dart';
import '../models/profile.dart';

/// 一次延迟实测结果。ms 为 null 表示测不到（未知），
/// unreachable 为 true 表示明确连接失败/超时（与未测区分）。
class LatencyResult {
  const LatencyResult({this.ms, this.unreachable = false, this.error});
  final int? ms;
  final bool unreachable;
  final String? error;
  bool get measured => ms != null;
}

/// 节点域名旧缓存兜底：五端点竞速全失败时用上次成功结果，
/// 不回退明文 DNS。由 AppState 持久化注入。
class DohCache {
  DohCache([Map<String, String>? initial]) : entries = {...?initial};
  final Map<String, String> entries;
}

/// 节点域名五端点 DoH 竞速：IP 直连端点（资料包第 3 节：
/// Ali 223.5.5.5/223.6.6.6、DNSPod 120.53.53.53、
/// Cloudflare 1.1.1.1、Google 8.8.8.8），无明文回退；
/// 首个成功响应胜出并写缓存，全失败用旧缓存兜底，
/// 无缓存明确报错不静默直连解析。
Future<String> resolveNodeDomain(
  String host, {
  List<String> endpoints = nodeDomainDohEndpoints,
  DohCache? cache,
  Duration timeout = const Duration(seconds: 4),
}) async {
  if (InternetAddress.tryParse(host) != null) return host;
  final completer = Completer<String>();
  var failures = 0;
  for (final endpoint in endpoints) {
    () async {
      try {
        final ip = await _dohQuery(endpoint, host, timeout: timeout);
        // 只有竞速胜出者写缓存，慢端点后到不覆盖。
        if (!completer.isCompleted) {
          cache?.entries[host] = ip;
          completer.complete(ip);
        }
      } catch (_) {
        failures++;
        if (failures == endpoints.length && !completer.isCompleted) {
          final cached = cache?.entries[host];
          if (cached != null) {
            completer.complete(cached);
          } else {
            completer.completeError(
              SocketException('节点域名 $host 五端点 DoH 竞速全失败，无旧缓存'),
            );
          }
        }
      }
    }();
  }
  return completer.future.timeout(
    timeout + const Duration(seconds: 1),
    onTimeout: () {
      final cached = cache?.entries[host];
      if (cached != null) return cached;
      throw SocketException('节点域名 $host DoH 竞速超时，无旧缓存');
    },
  );
}

Future<String> _dohQuery(
  String endpoint,
  String host, {
  required Duration timeout,
}) async {
  final base = Uri.parse(endpoint);
  final url = base.replace(queryParameters: {'name': host, 'type': 'A'});
  final body = await _httpsGetDirect(url, timeout: timeout);
  final decoded = jsonDecode(body);
  if (decoded is Map && decoded['Answer'] is List) {
    for (final answer in decoded['Answer'] as List) {
      if (answer is Map && answer['type'] == 1 && answer['data'] is String) {
        return answer['data'] as String;
      }
    }
  }
  throw SocketException('DoH 端点 $endpoint 无 A 记录');
}

/// 直连 HTTPS GET（DoH 端点为 IP 直连，不经代理、不走系统 DNS）。
/// http 仅供本机测试假端点。
Future<String> _httpsGetDirect(Uri url, {required Duration timeout}) async {
  final port = url.hasPort ? url.port : (url.scheme == 'https' ? 443 : 80);
  Socket socket = await Socket.connect(url.host, port, timeout: timeout);
  try {
    Stream<List<int>> stream = socket;
    if (url.scheme == 'https') {
      socket = await SecureSocket.secure(
        socket,
        host: url.host,
      ).timeout(timeout);
      stream = socket;
    }
    final path = url.path.isEmpty ? '/' : url.path;
    final query = url.hasQuery ? '?${url.query}' : '';
    socket.write(
      'GET $path$query HTTP/1.1\r\n'
      'Host: ${url.host}\r\n'
      'Accept: application/dns-json\r\n'
      'User-Agent: HopStar/0.1.0\r\n'
      'Connection: close\r\n\r\n',
    );
    final bytes = <int>[];
    await for (final chunk in stream.timeout(timeout)) {
      bytes.addAll(chunk);
      if (bytes.length > 256 * 1024) break;
    }
    final text = utf8.decode(bytes, allowMalformed: true);
    final split = text.indexOf('\r\n\r\n');
    if (split < 0) throw const SocketException('DoH 响应不是 HTTP');
    final head = text.substring(0, split);
    final status = int.tryParse(head.split(' ')[1]) ?? 0;
    if (status < 200 || status >= 300) {
      throw SocketException('DoH 响应 HTTP $status');
    }
    var body = text.substring(split + 4);
    if (head.toLowerCase().contains('transfer-encoding: chunked')) {
      body = _decodeChunked(body);
    }
    return body;
  } finally {
    socket.destroy();
  }
}

/// 节点服务器延迟：TCP 连接计时（完整握手）。
/// 域名先经五端点 DoH 竞速解析为 IP 再连，不走系统解析器。
Future<LatencyResult> measureNodeLatency(
  NodeProfile node, {
  Duration timeout = const Duration(seconds: 5),
  DohCache? dohCache,
  List<String> dohEndpoints = nodeDomainDohEndpoints,
}) async {
  final watch = Stopwatch()..start();
  try {
    final ip = await resolveNodeDomain(
      node.address,
      endpoints: dohEndpoints,
      cache: dohCache,
    );
    final socket = await Socket.connect(ip, node.port, timeout: timeout);
    watch.stop();
    socket.destroy();
    return LatencyResult(ms: watch.elapsedMilliseconds);
  } on SocketException catch (e) {
    return LatencyResult(unreachable: true, error: e.message);
  } on TimeoutException {
    return const LatencyResult(unreachable: true, error: '连接超时');
  }
}

/// 并行测一批节点（可见/勾选范围测速）。
Future<Map<String, LatencyResult>> measureNodeLatencies(
  List<NodeProfile> nodes, {
  Duration timeout = const Duration(seconds: 5),
  DohCache? dohCache,
}) async {
  final results = await Future.wait([
    for (final node in nodes)
      measureNodeLatency(node, timeout: timeout, dohCache: dohCache),
  ]);
  return {for (var i = 0; i < nodes.length; i++) nodes[i].id: results[i]};
}

/// 经 SOCKS 出口的连接：Socket 单订阅流，握手已占用订阅，
/// 后续数据经 [stream] 读；TLS 升级前调 [detachForTls]。
class SocksConnection {
  SocksConnection(this.socket, this._reader);
  final Socket socket;
  final _SocketReader _reader;
  Stream<List<int>> get stream => _reader.stream;
  void detachForTls() => _reader.detach();
  void destroy() => socket.destroy();
}

/// 经本地 SOCKS5 入站建连到目标。
/// 目标域名交给核心解析（SOCKS 域名形式），不本地解析、不回退直连。
Future<SocksConnection> socks5Connect(
  String host,
  int port, {
  String socksHost = LocalPorts.listenAddress,
  int socksPort = LocalPorts.socks,
  Duration timeout = const Duration(seconds: 8),
}) async {
  final socket = await Socket.connect(socksHost, socksPort, timeout: timeout);
  try {
    final reader = _SocketReader(socket);
    socket.add([0x05, 0x01, 0x00]);
    final greeting = await reader.read(2).timeout(timeout);
    if (greeting[0] != 0x05 || greeting[1] != 0x00) {
      throw const SocketException('SOCKS 入站拒绝无认证连接');
    }
    final hostBytes = utf8.encode(host);
    socket.add([
      0x05,
      0x01,
      0x00,
      0x03,
      hostBytes.length,
      ...hostBytes,
      (port >> 8) & 0xff,
      port & 0xff,
    ]);
    final head = await reader.read(4).timeout(timeout);
    if (head[1] != 0x00) {
      throw SocketException('经出口连接 $host:$port 失败（SOCKS 回复 ${head[1]}）');
    }
    final addrLen = switch (head[3]) {
      0x01 => 4,
      0x04 => 16,
      0x03 => (await reader.read(1).timeout(timeout))[0],
      _ => throw const SocketException('SOCKS 回复地址类型未知'),
    };
    await reader.read(addrLen + 2).timeout(timeout);
    reader.startForwarding();
    return SocksConnection(socket, reader);
  } catch (_) {
    socket.destroy();
    rethrow;
  }
}

/// 出口延迟默认端点（Lucika 口径）：gstatic 为主、google 备用，
/// 用户可在设置探测页改主端点。
const defaultExitLatencyUrl = 'https://www.gstatic.com/generate_204';
const fallbackExitLatencyUrl = 'https://www.google.com/generate_204';

/// 出口延迟：经本地 SOCKS 的 HTTPS 全程 generate_204。
/// 一次预热丢弃，再三次串行复用同一连接取中位数；
/// 主端点失败自动试备用端点；直连模式不测（返回未测）。
Future<LatencyResult> measureExitLatency204({
  String url = defaultExitLatencyUrl,
  String fallbackUrl = fallbackExitLatencyUrl,
  bool directMode = false,
  int socksPort = LocalPorts.socks,
  Duration timeout = const Duration(seconds: 8),
}) async {
  if (directMode) return const LatencyResult(error: '直连模式未测');
  Object? lastError;
  for (final candidate in [url, if (fallbackUrl != url) fallbackUrl]) {
    try {
      final ms = await _generate204Median(
        Uri.parse(candidate),
        socksPort: socksPort,
        timeout: timeout,
      );
      return LatencyResult(ms: ms);
    } catch (e) {
      lastError = e;
    }
  }
  return LatencyResult(unreachable: true, error: '出口延迟探测失败：$lastError');
}

Future<int> _generate204Median(
  Uri url, {
  required int socksPort,
  required Duration timeout,
}) async {
  final port = url.hasPort ? url.port : (url.scheme == 'https' ? 443 : 80);
  final conn = await socks5Connect(
    url.host,
    port,
    socksPort: socksPort,
    timeout: timeout,
  );
  Socket socket = conn.socket;
  Stream<List<int>> stream = conn.stream;
  if (url.scheme == 'https') {
    conn.detachForTls();
    socket = await SecureSocket.secure(socket, host: url.host).timeout(timeout);
    stream = socket;
  }
  final reader = _BufferedReader(stream);
  try {
    final samples = <int>[];
    // 第 0 次预热丢弃，之后三次串行复用连接。
    for (var i = 0; i < 4; i++) {
      final watch = Stopwatch()..start();
      final path = url.path.isEmpty ? '/' : url.path;
      final query = url.hasQuery ? '?${url.query}' : '';
      socket.write(
        'GET $path$query HTTP/1.1\r\n'
        'Host: ${url.host}\r\n'
        'User-Agent: HopStar/0.1.0\r\n'
        'Connection: keep-alive\r\n\r\n',
      );
      final status = await reader.readHttpResponseHead(timeout);
      watch.stop();
      if (status != 204 && status != 200) {
        throw SocketException('generate_204 返回 HTTP $status');
      }
      if (i > 0) samples.add(watch.elapsedMilliseconds);
    }
    samples.sort();
    return samples[1];
  } finally {
    socket.destroy();
  }
}

/// 带缓冲的流读取：串行复用连接时逐个读响应头不丢字节。
class _BufferedReader {
  _BufferedReader(Stream<List<int>> stream) {
    stream.listen(
      (chunk) {
        _buffer.addAll(chunk);
        _pump();
      },
      onError: (Object e) {
        _error = e;
        _pump();
      },
      onDone: () {
        _done = true;
        _pump();
      },
    );
  }
  final List<int> _buffer = [];
  final List<Completer<void>> _waiters = [];
  Object? _error;
  bool _done = false;

  void _pump() {
    for (final w in _waiters) {
      if (!w.isCompleted) w.complete();
    }
    _waiters.clear();
  }

  /// chunked 响应总长（含头）；数据未齐返回 null。
  int? _chunkedTotal(int pos) {
    while (true) {
      final text = utf8.decode(_buffer, allowMalformed: true);
      final lineEnd = text.indexOf('\r\n', pos);
      if (lineEnd < 0) return null;
      final size = int.tryParse(text.substring(pos, lineEnd).trim(), radix: 16);
      if (size == null) throw const SocketException('chunked 响应格式错误');
      if (size == 0) {
        // 末块后跟 trailer，以空行结束（常见为直接 \r\n）。
        final end = text.indexOf('\r\n\r\n', lineEnd);
        if (end < 0) {
          return _buffer.length >= lineEnd + 4 ? lineEnd + 4 : null;
        }
        return end + 4;
      }
      pos = lineEnd + 2 + size + 2;
      if (_buffer.length < pos) return null;
    }
  }

  Future<int> readHttpResponseHead(Duration timeout) async {
    final deadline = DateTime.now().add(timeout);
    while (true) {
      final text = utf8.decode(_buffer, allowMalformed: true);
      final split = text.indexOf('\r\n\r\n');
      if (split >= 0) {
        final head = text.substring(0, split);
        final status = int.tryParse(head.split(' ')[1]) ?? 0;
        var bodyLen = 0;
        var chunked = false;
        for (final line in head.split('\r\n').skip(1)) {
          final idx = line.indexOf(':');
          if (idx <= 0) continue;
          final key = line.substring(0, idx).trim().toLowerCase();
          final value = line.substring(idx + 1).trim().toLowerCase();
          if (key == 'content-length') {
            bodyLen = int.tryParse(value) ?? 0;
          }
          if (key == 'transfer-encoding' && value.contains('chunked')) {
            chunked = true;
          }
        }
        final total = chunked ? _chunkedTotal(split + 4) : split + 4 + bodyLen;
        if (total != null && _buffer.length >= total) {
          _buffer.removeRange(0, total);
          return status;
        }
      }
      if (_error != null) throw _error!;
      if (_done) throw const SocketException('出口探测连接提前断开');
      final remain = deadline.difference(DateTime.now());
      if (remain.isNegative) throw TimeoutException('出口探测超时');
      final waiter = Completer<void>();
      _waiters.add(waiter);
      await waiter.future.timeout(remain);
    }
  }
}

/// 经 SOCKS 出口 CONNECT 计时（13 服务连通性用，非出口延迟口径）。
Future<LatencyResult> measureServiceConnect(
  String host,
  int port, {
  int socksPort = LocalPorts.socks,
  Duration timeout = const Duration(seconds: 8),
}) async {
  final watch = Stopwatch()..start();
  try {
    final conn = await socks5Connect(
      host,
      port,
      socksPort: socksPort,
      timeout: timeout,
    );
    watch.stop();
    conn.destroy();
    return LatencyResult(ms: watch.elapsedMilliseconds);
  } on SocketException catch (e) {
    return LatencyResult(unreachable: true, error: e.message);
  } on TimeoutException {
    return const LatencyResult(unreachable: true, error: '服务探测超时');
  }
}

/// IP 质量源定义：名称 + 经出口请求的 URL + 响应字段提取。
/// 名单为 Lucika 注入；URL 中 {ip} 占位在拿到出口 IP 后替换，
/// 查询路径待审计核对【未核实路径】，失败一律未知。
class IpQualitySource {
  const IpQualitySource({
    required this.name,
    required this.url,
    this.jsonField,
  });
  final String name;
  final Uri url;

  /// JSON 响应里取值的字段名；null 表示整段文本截断展示。
  final String? jsonField;
}

class IpQualityResult {
  const IpQualityResult({required this.name, this.value, this.error});
  final String name;

  /// null 表示测不到，界面显示未知。
  final String? value;
  final String? error;
}

/// 13 服务项定义：名称 + 经出口连通性目标。
class ServiceCheck {
  const ServiceCheck({
    required this.name,
    required this.host,
    this.port = 443,
    this.directOnly = false,
  });
  final String name;
  final String host;
  final int port;

  /// Bilibili 只直连或未知，不经出口报假结果。
  final bool directOnly;
}

/// Lucika 注入的 IP 质量 12 源（2026-12-29）。
final ipQualitySources = <IpQualitySource>[
  IpQualitySource(name: 'ident.me', url: Uri.parse('https://ident.me/')),
  IpQualitySource(
    name: 'ip-api.com',
    url: Uri.parse('http://ip-api.com/json/'),
  ),
  IpQualitySource(
    name: 'ipquery.io',
    url: Uri.parse('https://api.ipquery.io/'),
  ),
  IpQualitySource(
    name: 'iplocate.io',
    url: Uri.parse('https://www.iplocate.io/api/lookup/'),
  ),
  IpQualitySource(
    name: 'proxycheck.io',
    url: Uri.parse('https://proxycheck.io/v2/{ip}?vpn=1&asn=1'),
  ),
  IpQualitySource(
    name: 'ipapi.is',
    url: Uri.parse('https://api.ipapi.is/?q={ip}'),
  ),
  IpQualitySource(
    name: 'ipregistry.co',
    url: Uri.parse('https://api.ipregistry.co/'),
  ),
  IpQualitySource(
    name: 'ip2location.io',
    url: Uri.parse('https://api.ip2location.io/'),
  ),
  IpQualitySource(
    name: 'onionoo.torproject.org',
    url: Uri.parse('https://onionoo.torproject.org/details?search={ip}'),
  ),
  IpQualitySource(
    name: 'stopforumspam.org',
    url: Uri.parse('https://api.stopforumspam.org/api?ip={ip}&json'),
  ),
  IpQualitySource(
    name: 'greynoise.io',
    url: Uri.parse('https://api.greynoise.io/v3/community/{ip}'),
  ),
  IpQualitySource(
    name: 'spamcop.net',
    url: Uri.parse('https://www.spamcop.net/bl.shtml?{ip}'),
  ),
];

/// 原生/广播与注册地核对（Lucika 口径，另于 12 源）。
final nativeBroadcastSources = <IpQualitySource>[
  IpQualitySource(
    name: 'RIPEstat',
    url: Uri.parse(
      'https://stat.ripe.net/data/network-info/data.json?resource={ip}',
    ),
  ),
  IpQualitySource(
    name: 'ARIN RDAP',
    url: Uri.parse('https://rdap.arin.net/registry/ip/{ip}'),
  ),
];

/// Lucika 注入的 13 服务（2026-12-29）；连通目标主机为
/// Windows 侧实现，待审计核对。
const serviceChecks = <ServiceCheck>[
  ServiceCheck(name: 'Google', host: 'www.google.com'),
  ServiceCheck(name: 'GitHub', host: 'github.com'),
  ServiceCheck(name: 'YouTube', host: 'www.youtube.com'),
  ServiceCheck(name: 'ChatGPT', host: 'chatgpt.com'),
  ServiceCheck(name: 'Claude', host: 'claude.ai'),
  ServiceCheck(name: 'Gemini', host: 'gemini.google.com'),
  ServiceCheck(name: 'Netflix', host: 'www.netflix.com'),
  ServiceCheck(name: 'Disney+', host: 'www.disneyplus.com'),
  ServiceCheck(name: 'Prime Video', host: 'www.primevideo.com'),
  ServiceCheck(name: 'Spotify', host: 'open.spotify.com'),
  ServiceCheck(name: 'TikTok', host: 'www.tiktok.com'),
  ServiceCheck(name: 'Bilibili', host: 'www.bilibili.com', directOnly: true),
  ServiceCheck(name: 'Apple 中国', host: 'www.apple.com.cn'),
];

class ServiceResult {
  const ServiceResult({required this.name, this.reachable, this.ms, this.note});
  final String name;

  /// null 表示测不到（未知），不推定。
  final bool? reachable;
  final int? ms;
  final String? note;
}

/// IP 质量并行探测：全部经本地 SOCKS 出口请求，失败未知、
/// 不回退直连；12 源一次出结果不渐进。带 {ip} 占位的源
/// 先用首个无占位源拿出口 IP 再并行查，拿不到则该源未知。
Future<List<IpQualityResult>> probeIpQuality(
  List<IpQualitySource> sources, {
  int socksPort = LocalPorts.socks,
  Duration timeout = const Duration(seconds: 10),
}) async {
  String? exitIp;
  final plain = sources.where((s) => !s.url.toString().contains('{ip}'));
  if (plain.isNotEmpty &&
      sources.any((s) => s.url.toString().contains('{ip}'))) {
    final first = await _probeOneSource(
      plain.first,
      socksPort: socksPort,
      timeout: timeout,
    );
    final match = RegExp(r'\d+\.\d+\.\d+\.\d+').firstMatch(first.value ?? '');
    exitIp = match?.group(0);
  }
  return Future.wait([
    for (final source in sources)
      if (source.url.toString().contains('{ip}') && exitIp == null)
        Future.value(IpQualityResult(name: source.name, error: '未拿到出口 IP'))
      else
        _probeOneSource(
          IpQualitySource(
            name: source.name,
            url: Uri.parse(
              source.url.toString().replaceAll('{ip}', exitIp ?? ''),
            ),
            jsonField: source.jsonField,
          ),
          socksPort: socksPort,
          timeout: timeout,
        ),
  ]);
}

Future<IpQualityResult> _probeOneSource(
  IpQualitySource source, {
  required int socksPort,
  required Duration timeout,
}) async {
  try {
    final body = await _httpGetViaSocks(
      source.url,
      socksPort: socksPort,
      timeout: timeout,
    );
    var value = body.trim();
    final field = source.jsonField;
    if (field != null) {
      final decoded = jsonDecode(value);
      if (decoded is Map && decoded[field] != null) {
        value = '${decoded[field]}';
      } else {
        return IpQualityResult(name: source.name, error: '响应缺字段 $field');
      }
    }
    if (value.length > 120) value = '${value.substring(0, 120)}…';
    return IpQualityResult(name: source.name, value: value);
  } catch (e) {
    return IpQualityResult(name: source.name, error: '$e');
  }
}

/// 13 服务真实出口连通性：经 SOCKS 出口逐项 CONNECT，失败未知。
Future<List<ServiceResult>> probeServices(
  List<ServiceCheck> services, {
  int socksPort = LocalPorts.socks,
  Duration timeout = const Duration(seconds: 8),
}) {
  return Future.wait([
    for (final service in services)
      () async {
        if (service.directOnly) {
          return ServiceResult(name: service.name, note: '只直连或未知');
        }
        final r = await measureServiceConnect(
          service.host,
          service.port,
          socksPort: socksPort,
          timeout: timeout,
        );
        return ServiceResult(
          name: service.name,
          reachable: r.measured ? true : null,
          ms: r.ms,
        );
      }(),
  ]);
}

/// 经 SOCKS 出口发 HTTP/HTTPS GET，返回响应体文本。
Future<String> _httpGetViaSocks(
  Uri url, {
  required int socksPort,
  required Duration timeout,
}) async {
  final port = url.hasPort ? url.port : (url.scheme == 'https' ? 443 : 80);
  final conn = await socks5Connect(
    url.host,
    port,
    socksPort: socksPort,
    timeout: timeout,
  );
  Socket socket = conn.socket;
  Stream<List<int>> stream = conn.stream;
  if (url.scheme == 'https') {
    conn.detachForTls();
    socket = await SecureSocket.secure(socket, host: url.host).timeout(timeout);
    stream = socket;
  }
  final path = url.path.isEmpty ? '/' : url.path;
  final query = url.hasQuery ? '?${url.query}' : '';
  socket.write(
    'GET $path$query HTTP/1.1\r\n'
    'Host: ${url.host}\r\n'
    'User-Agent: HopStar/0.1.0\r\n'
    'Accept: application/json, text/plain\r\n'
    'Connection: close\r\n\r\n',
  );
  final bytes = <int>[];
  await for (final chunk in stream.timeout(timeout)) {
    bytes.addAll(chunk);
    if (bytes.length > 256 * 1024) break;
  }
  socket.destroy();
  final text = utf8.decode(bytes, allowMalformed: true);
  final split = text.indexOf('\r\n\r\n');
  if (split < 0) throw const SocketException('探测响应不是 HTTP');
  final head = text.substring(0, split);
  final status = int.tryParse(head.split(' ')[1]) ?? 0;
  if (status < 200 || status >= 300) {
    throw SocketException('探测响应 HTTP $status');
  }
  var body = text.substring(split + 4);
  if (head.toLowerCase().contains('transfer-encoding: chunked')) {
    body = _decodeChunked(body);
  }
  return body;
}

String _decodeChunked(String body) {
  final out = StringBuffer();
  var rest = body;
  while (true) {
    final lineEnd = rest.indexOf('\r\n');
    if (lineEnd < 0) break;
    final size = int.tryParse(rest.substring(0, lineEnd).trim(), radix: 16);
    if (size == null || size == 0) break;
    final start = lineEnd + 2;
    if (start + size > rest.length) {
      out.write(rest.substring(start));
      break;
    }
    out.write(rest.substring(start, start + size));
    rest = rest.substring(start + size + 2);
  }
  return out.toString();
}

/// 定长读取器：SOCKS 握手阶段用，握手后 detach 交还 Socket。
class _SocketReader {
  _SocketReader(this._socket) {
    _sub = _socket.listen(
      (chunk) {
        if (_forwarding) {
          _forward.add(chunk);
          return;
        }
        _buffer.addAll(chunk);
        _pump();
      },
      onError: (Object e) {
        if (_forwarding) {
          _forward.addError(e);
          return;
        }
        _error = e;
        _pump();
      },
      onDone: () {
        if (_forwarding) {
          _forward.close();
          return;
        }
        _done = true;
        _pump();
      },
    );
  }

  final Socket _socket;
  late final StreamSubscription<List<int>> _sub;
  final StreamController<List<int>> _forward = StreamController();
  bool _forwarding = false;
  Stream<List<int>> get stream => _forward.stream;
  final List<int> _buffer = [];
  final List<(int, Completer<List<int>>)> _waiters = [];
  Object? _error;
  bool _done = false;

  Future<List<int>> read(int count) {
    if (_buffer.length >= count) {
      final out = _buffer.sublist(0, count);
      _buffer.removeRange(0, count);
      return Future.value(out);
    }
    final completer = Completer<List<int>>();
    _waiters.add((count, completer));
    _pump();
    return completer.future;
  }

  void _pump() {
    while (_waiters.isNotEmpty) {
      final (count, completer) = _waiters.first;
      if (_buffer.length >= count) {
        _waiters.removeAt(0);
        final out = _buffer.sublist(0, count);
        _buffer.removeRange(0, count);
        completer.complete(out);
      } else if (_error != null) {
        _waiters.removeAt(0);
        completer.completeError(_error!);
      } else if (_done) {
        _waiters.removeAt(0);
        completer.completeError(const SocketException('SOCKS 入站提前断开'));
      } else {
        break;
      }
    }
  }

  /// 握手完成：后续数据转发到 [stream]（Socket 单订阅，不能重听）。
  /// 握手后缓冲里若已有字节（服务端先发数据）一并转发不丢。
  void startForwarding() {
    _forwarding = true;
    if (_buffer.isNotEmpty) {
      _forward.add(List.of(_buffer));
      _buffer.clear();
    }
  }

  /// TLS 升级前取消订阅（SecureSocket.secure 可接管已取消订阅的
  /// Socket，本机实测）；缓冲字节此时应为空。
  void detach() {
    _sub.cancel();
  }
}
