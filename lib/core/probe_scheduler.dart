import 'dart:async';

import '../models/profile.dart';
import '../probe/probe.dart';
import '../state/app_state.dart';

typedef NodeMeasurer = Future<Map<String, LatencyResult>> Function(
  List<NodeProfile> nodes,
);

/// 30 分钟定时探测（安卓 v0.2.3 同步）：周期性测全部真实节点
/// 延迟并记入 AppState；开关关则不测。启动不立即测（避免与
/// 手动测速撞车），首测在 30 分钟后；失败记诊断日志不静默。
class ProbeScheduler {
  ProbeScheduler({
    required this.appState,
    this.interval = const Duration(minutes: 30),
    NodeMeasurer? measurer,
  }) : measurer = measurer ??
            ((nodes) => measureNodeLatencies(
                  nodes,
                  dohCache: appState.dohCache,
                ));

  final AppState appState;
  final Duration interval;
  final NodeMeasurer measurer;
  Timer? _timer;
  bool _running = false;

  void start() {
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) => unawaited(runOnce()));
  }

  void stop() => _timer?.cancel();

  /// 执行一轮探测；开关关、无节点、上一轮未完均跳过并返回 false。
  Future<bool> runOnce() async {
    if (!appState.autoProbeEnabled || appState.nodes.isEmpty || _running) {
      return false;
    }
    _running = true;
    try {
      final results = await measurer(appState.nodes);
      appState.saveDohCache();
      appState.recordNodeLatencies({
        for (final e in results.entries) e.key: e.value.ms,
      });
      final ok = results.values.where((r) => r.measured).length;
      appState.addDiagnosticLog(
        '定时探测完成：$ok/${results.length} 可达',
      );
      return true;
    } catch (e) {
      appState.addDiagnosticLog('定时探测失败：$e');
      return false;
    } finally {
      _running = false;
    }
  }
}
