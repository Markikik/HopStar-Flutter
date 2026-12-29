// 探测引擎（资料包探测口径）：
// - 列表节点延迟 = 到节点服务器实测（TCP 连接计时）；
// - 首页出口延迟 = 完整出口路径实测（经本地 SOCKS 入站 CONNECT 计时）；
// - IP 质量 12 源并行一次出结果，连通时检测走代理出口，
//   失败显示未知，不回退直连；13 服务真实出口同理。
// 资料包只给数量（12 源 / 13 服务），未列源与服务清单【未核实】，
// 故清单不写死在本文件：由调用方注入，清单未到前界面明示待补，
// 不编造源名与端点。测不到一律未知，不推定。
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

/// 节点服务器延迟：TCP 连接计时（完整握手）。
/// 域名解析走系统解析器【节点域名五端点 DoH 竞速未接入，未核实】。
Future<LatencyResult> measureNodeLatency(
  NodeProfile node, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final watch = Stopwatch()..start();
  try {
    final socket = await Socket.connect(node.address, node.port,
        timeout: timeout);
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
}) async {
  final results = await Future.wait([
    for (final node in nodes) measureNodeLatency(node, timeout: timeout),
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
      0x05, 0x01, 0x00, 0x03, hostBytes.length, ...hostBytes,
      (port >> 8) & 0xff, port & 0xff,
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

/// 出口路径延迟：经本地 SOCKS 入站完整 CONNECT 到目标计时。
/// 目标端点由调用方给（资料包未列【未核实】），无目标时不测、显示未知。
Future<LatencyResult> measureExitLatency(
  String host,
  int port, {
  int socksPort = LocalPorts.socks,
  Duration timeout = const Duration(seconds: 8),
}) async {
  final watch = Stopwatch()..start();
  try {
    final conn = await socks5Connect(host, port,
        socksPort: socksPort, timeout: timeout);
    watch.stop();
    conn.destroy();
    return LatencyResult(ms: watch.elapsedMilliseconds);
  } on SocketException catch (e) {
    return LatencyResult(unreachable: true, error: e.message);
  } on TimeoutException {
    return const LatencyResult(unreachable: true, error: '出口探测超时');
  }
}

/// IP 质量源定义：名称 + 经出口请求的 URL + 响应字段提取。
/// 清单以 Lucika 口径为准注入，本文件不写死【未核实】。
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
  const ServiceCheck({required this.name, required this.host, this.port = 443});
  final String name;
  final String host;
  final int port;
}

class ServiceResult {
  const ServiceResult({required this.name, this.reachable, this.ms});
  final String name;

  /// null 表示测不到（未知），不推定。
  final bool? reachable;
  final int? ms;
}

/// IP 质量并行探测：全部经本地 SOCKS 出口请求，失败未知、不回退直连。
Future<List<IpQualityResult>> probeIpQuality(
  List<IpQualitySource> sources, {
  int socksPort = LocalPorts.socks,
  Duration timeout = const Duration(seconds: 10),
}) {
  return Future.wait([
    for (final source in sources)
      _probeOneSource(source, socksPort: socksPort, timeout: timeout),
  ]);
}

Future<IpQualityResult> _probeOneSource(
  IpQualitySource source, {
  required int socksPort,
  required Duration timeout,
}) async {
  try {
    final body = await _httpGetViaSocks(source.url,
        socksPort: socksPort, timeout: timeout);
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
        final r = await measureExitLatency(service.host, service.port,
            socksPort: socksPort, timeout: timeout);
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
  final conn = await socks5Connect(url.host, port,
      socksPort: socksPort, timeout: timeout);
  Socket socket = conn.socket;
  Stream<List<int>> stream = conn.stream;
  if (url.scheme == 'https') {
    conn.detachForTls();
    socket = await SecureSocket.secure(socket, host: url.host)
        .timeout(timeout);
    stream = socket;
  }
  final path = url.path.isEmpty ? '/' : url.path;
  final query = url.hasQuery ? '?${url.query}' : '';
  socket.write('GET $path$query HTTP/1.1\r\n'
      'Host: ${url.host}\r\n'
      'User-Agent: HopStar/0.1.0\r\n'
      'Accept: application/json, text/plain\r\n'
      'Connection: close\r\n\r\n');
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
