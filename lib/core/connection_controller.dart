import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../config/config_generator.dart';
import '../models/profile.dart';
import '../theme/hop_theme.dart';
import 'core_process.dart';
import 'core_stats.dart';
import 'core_types.dart';
import 'system_proxy.dart';
import 'tun_elevation.dart';

/// 连接编排：核心启停 + 系统代理 + 状态上报的最小闭环。
///
/// 防泄露顺序（资料包口径）：
/// - 连接：先启核心并确认本地入站端口可连，再写系统代理；
/// - 断开：先停核心（代理指向失效端口，断网），再恢复系统代理原值；
/// - 核心异常退出：进入断链，系统代理保持指向失效端口不恢复
///   （断网可接受、直连泄露不可接受），用户断开或重试时才处理。
///
/// 无真实核心二进制或只有演示数据时明确报错，不假装连通。
class ConnectionController extends ChangeNotifier {
  ConnectionController({
    required this.coreManager,
    required this.proxyGuard,
    this.portProbe,
    this.portConflictProbe,
    this.statsReaderOverride,
    this.topology = CoreTopology.dualCore,
    this.ruleSets = const RuleSetSourceConfig(),
    this.ruleSetFileExists,
    this.elevationProbe,
    this.isWindowsOverride,
  }) {
    coreManager.onCrash = _handleCrash;
  }

  final CoreProcessManager coreManager;

  /// 非 Windows 或后端不可用时为 null：系统代理模式明确提示不支持。
  final SystemProxyGuard? proxyGuard;

  /// 本地入站端口探测注入（测试用）；默认真实 Socket 连接。
  final Future<bool> Function(int port)? portProbe;

  /// 端口冲突检查注入（测试用）；默认真实 bind 试占。
  /// 返回被占用端口清单，空表示无冲突。
  final Future<List<int>> Function(List<int> ports)? portConflictProbe;

  /// 核心出站计数读取注入（测试用）；默认按计划选
  /// Xray stats / sing-box clash_api（见 core_stats.dart 口径）。
  final TrafficCounterReader? Function(CorePlan plan)? statsReaderOverride;

  /// 核心形态【未定，实测对照后定】。
  CoreTopology topology;

  /// sing-box 规则集来源（可注入；来源待定，默认本地文件）。
  RuleSetSourceConfig ruleSets;

  /// 规则集文件存在检查注入（测试用）；默认查真实文件系统。
  final bool Function(String path)? ruleSetFileExists;

  /// TUN 提权检查注入（测试用）；默认 Windows 管理员组判读。
  final Future<bool> Function()? elevationProbe;

  /// 平台判读注入（测试用）；默认真实平台。
  final bool? isWindowsOverride;

  bool get _isWindows => isWindowsOverride ?? Platform.isWindows;

  HopConnectionState _state = HopConnectionState.disconnected;
  HopConnectionState get state => _state;

  RouteMode routeMode = RouteMode.bypass;
  ProxyMode proxyMode = ProxyMode.systemProxy;

  /// 防泄露开关（设置页，默认开）：关则生成配置不注入 STUN/QUIC 拦截。
  bool antiLeakEnabled = true;

  /// 高级设置（mux/DNS/自定义规则/本地端口），设置页同步。
  ConfigOptions configOptions = const ConfigOptions();

  /// 规则模式变更回调（持久化到 AppState）。
  void Function(RouteMode mode)? onRouteModeChanged;

  /// 流量增量回调（日累计持久化，AppState 累加）。
  void Function(int uplinkDelta, int downlinkDelta)? onTrafficDelta;
  TrafficCounter? _lastCounter;

  String? _error;
  String? get error => _error;

  DateTime? _connectedAt;
  DateTime? get connectedAt => _connectedAt;

  CorePlan? _plan;
  CorePlan? get plan => _plan;

  /// 首页流量卡快照（与 13 服务归因同一计数源）。
  /// null 表示测不到，界面显示未知，不推定。
  TrafficSnapshot? _traffic;
  TrafficSnapshot? get traffic => _traffic;

  final TrafficSampler _sampler = TrafficSampler();
  Timer? _trafficTimer;
  TrafficCounterReader? _statsReader;

  /// 核心出站计数总量（13 服务串行探测归因用）。
  /// 未连接或读不到返回 null，归因判未知。
  Future<int?> outboundTrafficTotal() async {
    final reader = _statsReader;
    if (reader == null || _state != HopConnectionState.connected) {
      return null;
    }
    final counter = await reader();
    return counter?.total;
  }

  void _startTrafficSampling() {
    _trafficTimer?.cancel();
    _sampler.reset();
    _traffic = null;
    final plan = _plan;
    _statsReader = plan == null
        ? null
        : statsReaderOverride?.call(plan) ??
              trafficReaderForPlan(
                plan,
                xrayBinaryPath: coreManager.binaryPath,
                statsPort: configOptions.ports.statsApi,
              );
    if (_statsReader == null) return;
    Future<void> sample() async {
      final counter = await _statsReader!();
      if (_state != HopConnectionState.connected) return;
      if (counter != null) {
        final last = _lastCounter;
        if (last != null &&
            counter.uplink >= last.uplink &&
            counter.downlink >= last.downlink) {
          onTrafficDelta?.call(
            counter.uplink - last.uplink,
            counter.downlink - last.downlink,
          );
        }
        _lastCounter = counter;
      }
      _traffic = _sampler.add(counter, DateTime.now());
      notifyListeners();
    }

    unawaited(sample());
    _trafficTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(sample()),
    );
  }

  void _stopTrafficSampling() {
    _trafficTimer?.cancel();
    _trafficTimer = null;
    _statsReader = null;
    _lastCounter = null;
    _sampler.reset();
    _traffic = null;
  }

  /// 启动残留清理提示（恢复原值后须提示用户），UI 展示后清除。
  String? startupNotice;

  Duration get elapsed => _connectedAt == null
      ? Duration.zero
      : DateTime.now().difference(_connectedAt!);

  void _setState(HopConnectionState state, {String? error}) {
    _state = state;
    _error = error;
    notifyListeners();
  }

  /// 外部校验失败（如链路成员失效）直接上报断链错误，指明原因。
  void reportError(String message) {
    _setState(HopConnectionState.broken, error: message);
  }

  void setRouteMode(RouteMode mode) {
    routeMode = mode;
    onRouteModeChanged?.call(mode);
    notifyListeners();
  }

  void setProxyMode(ProxyMode mode) {
    proxyMode = mode;
    notifyListeners();
  }

  /// 启动时清理上次异常退出的系统代理残留。
  void recoverOnStartup() {
    final guard = proxyGuard;
    if (guard == null) return;
    final result = guard.recoverOnStartup();
    if (result == ProxyRecovery.restored) {
      startupNotice = '检测到上次异常退出残留的系统代理，已恢复开启前的原值';
      notifyListeners();
    } else if (result == ProxyRecovery.userChanged) {
      // 残留期间用户已改动：不覆盖原值，但必须提示清理了备份。
      startupNotice = '检测到上次异常退出残留记录，系统代理已被改动，未覆盖当前设置';
      notifyListeners();
    }
  }

  /// 连接。[members] 为选中链路成员（单节点即一个）；
  /// [isDemoData] 为演示数据时拒绝真实连接。
  Future<void> connect(
    List<NodeProfile> members, {
    bool isDemoData = false,
  }) async {
    if (_state == HopConnectionState.connecting ||
        _state == HopConnectionState.connected) {
      return;
    }
    if (isDemoData) {
      _setState(HopConnectionState.broken, error: '当前是演示数据，不能真实连接；导入真实节点后重试');
      return;
    }
    // TUN 数据面（第十二步）：管理员权限、无常驻服务；未提权
    // 明确报错不留假开关，未启动核心、不写系统代理。
    if (proxyMode == ProxyMode.tun) {
      final elevated =
          await (elevationProbe ??
              () => const WindowsElevationChecker().isElevated())();
      final entry = tunEntryState(isWindows: _isWindows, elevated: elevated);
      if (entry != TunEntryState.ready) {
        _setState(
          HopConnectionState.broken,
          error: entry == TunEntryState.unsupported
              ? 'TUN 是 Windows 版功能，当前平台不支持；未启动核心'
              : 'TUN 需要管理员权限：以管理员身份重启 HopStar 后再开 TUN；'
                    '未提权时系统代理模式可完整使用，未启动核心',
        );
        return;
      }
    } else if (proxyGuard == null) {
      _setState(HopConnectionState.broken, error: '当前平台不支持系统代理模式（Windows 版功能）');
      return;
    }
    _setState(HopConnectionState.connecting);
    try {
      final plan = buildCorePlan(
        members: members,
        routeMode: routeMode,
        topology: topology,
        antiLeak: antiLeakEnabled,
        proxyMode: proxyMode,
        ruleSets: ruleSets,
        options: configOptions,
      );
      _plan = plan;
      // 规则集缺失明确报错（第十一步）：sing-box 本地规则集
      // 文件缺哪几个指明哪几个，不静默降级全代理/全直连。
      if (plan.kind == CoreKind.singBox) {
        final missing = missingLocalRuleSetFiles(
          ruleSets,
          exists: ruleSetFileExists,
        );
        if (missing.isNotEmpty) {
          _setState(
            HopConnectionState.broken,
            error: missingRuleSetMessage(missing),
          );
          return;
        }
      }
      // 端口冲突明确报错：启动核心前试占本地端口，被占即指明端口停下，
      // 不静默换端口（换端口会让系统代理与基线口径全部错位）。
      final ports = configOptions.ports;
      final neededPorts = <int>[
        ports.socks,
        ports.localDns,
        ports.statsApi,
        if (plan.kind == CoreKind.singBox && topology == CoreTopology.dualCore)
          ports.singBoxSidecar,
      ];
      final conflicts = await (portConflictProbe ?? _bindProbe)(neededPorts);
      if (conflicts.isNotEmpty) {
        _setState(
          HopConnectionState.broken,
          error:
              '本地端口被占用：${conflicts.join('、')}（监听 '
              '${LocalPorts.listenAddress}），请关闭占用程序后重试；'
              '未启动核心、未写系统代理',
        );
        return;
      }
      await coreManager.start(plan);
      final portReady = await _waitPort(ports.socks);
      if (!portReady) {
        // 先取核心输出再停核（旧版先停后取恒为空，诊断丢失）。
        final output = coreManager.recentOutput;
        final exited = !coreManager.isRunning;
        await coreManager.stop();
        final tail = (output.isNotEmpty ? output : coreManager.lastOutput)
            .reversed
            .take(5)
            .toList()
            .reversed
            .join(' / ');
        _setState(
          HopConnectionState.broken,
          error:
              '${plan.kind.label} ${exited ? '启动后退出' : '已启动但本地入站端口 ${ports.socks} 未监听'}'
              '，已停止核心；最近输出：${tail.isEmpty ? '（核心无输出）' : tail}',
        );
        return;
      }
      // 核心确认可连后才写系统代理，避免代理指向未就绪端口。
      // TUN 模式全量流量走 tun 入站，不写系统代理。
      if (proxyMode == ProxyMode.systemProxy) {
        proxyGuard!.enable(server: ports.systemProxyServer);
      }
      _connectedAt = DateTime.now();
      _setState(HopConnectionState.connected);
      _startTrafficSampling();
    } on CoreBinaryMissing catch (e) {
      _setState(HopConnectionState.broken, error: e.toString());
    } on ConfigException catch (e) {
      _setState(HopConnectionState.broken, error: e.message);
    } catch (e) {
      _setState(HopConnectionState.broken, error: '连接失败：$e');
    }
  }

  /// 断开：先停核心，再恢复系统代理原值。
  Future<void> disconnect() async {
    _stopTrafficSampling();
    await coreManager.stop();
    proxyGuard?.disable();
    _connectedAt = null;
    _plan = null;
    _setState(HopConnectionState.disconnected);
  }

  void _handleCrash(CoreKind kind, int exitCode, List<String> output) {
    _stopTrafficSampling();
    _connectedAt = null;
    final wasTun = _plan?.proxyMode == ProxyMode.tun;
    if (wasTun) {
      // TUN 核心崩溃后路由/WFP 随进程消失，流量可能直连：
      // 立即写系统代理指向失效端口作部分 kill-switch（只覆盖
      // 认系统代理的应用，真机须验残余泄露面，见验证清单）。
      // 备份原值走守卫，点断开恢复。
      try {
        proxyGuard?.enable(server: configOptions.ports.systemProxyServer);
      } catch (_) {
        // 写失败不掩盖崩溃本身，错误文案照常上报。
      }
    }
    // 系统代理保持指向失效端口：断网可接受，恢复直连即泄露。
    _setState(
      HopConnectionState.broken,
      error:
          '${kind.label} 异常退出（退出码 $exitCode），'
          '${wasTun ? 'TUN 已断，已写系统代理指向失效端口防直连泄露（部分覆盖）' : '系统代理保持指向失效端口防止直连泄露'}；'
          '点断开恢复原值，或重试连接。'
          '${output.isEmpty ? '' : '最近输出：${output.take(3).join(' / ')}'}',
    );
  }

  /// 等入站端口：最长约 10 秒（首次启动杀软扫描/慢启动
  /// 不误判）；核心已退出立即返回，不空等。
  Future<bool> _waitPort(int port) async {
    final probe = portProbe ?? _socketProbe;
    for (var i = 0; i < 67; i++) {
      if (await probe(port)) return true;
      if (!coreManager.isRunning && i > 2) return false;
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    return false;
  }

  /// 试占端口判冲突：能 bind 即空闲（随即释放），bind 失败即被占。
  Future<List<int>> _bindProbe(List<int> ports) async {
    final conflicts = <int>[];
    for (final port in ports) {
      try {
        final server = await ServerSocket.bind(LocalPorts.listenAddress, port);
        await server.close();
      } on SocketException {
        conflicts.add(port);
      }
    }
    return conflicts;
  }

  Future<bool> _socketProbe(int port) async {
    try {
      final socket = await Socket.connect(
        '127.0.0.1',
        port,
        timeout: const Duration(milliseconds: 300),
      );
      socket.destroy();
      return true;
    } on SocketException {
      return false;
    }
  }
}
