import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'core_types.dart';
import 'process_runner.dart';

/// 核心二进制查找：安装目录 cores/、数据目录 cores/、PATH。
/// 找不到抛 [CoreBinaryMissing]，上层明确提示未接入。
class CoreBinaryResolver {
  CoreBinaryResolver({required this.candidateDirs});

  /// 候选目录（不含 PATH，PATH 交给系统解析时以基础名尝试）。
  final List<String> candidateDirs;

  String get _suffix => Platform.isWindows ? '.exe' : '';

  /// 返回可执行路径；找不到返回 null 并把查过的位置写入 [searched]。
  String? resolve(CoreKind kind, {List<String>? searched}) {
    for (final dir in candidateDirs) {
      final path =
          '$dir${Platform.pathSeparator}${kind.binaryBaseName}$_suffix';
      searched?.add(path);
      if (File(path).existsSync()) return path;
    }
    return null;
  }
}

/// 核心进程生命周期：启动、停止、异常退出检测与状态上报。
///
/// 异常退出（非主动停止）通过 [onCrash] 上报退出码与最近输出，
/// 上层据此进入断链状态并保留系统代理指向失效端口（断网可接受、
/// 泄露不可接受，见资料包口径）。
class CoreProcessManager {
  CoreProcessManager({
    required this.starter,
    required this.resolver,
    required this.configDir,
  });

  final ProcessStarter starter;
  final CoreBinaryResolver resolver;

  /// 配置文件写入目录（数据目录下，不与安装目录混）。
  final String configDir;

  RunningProcess? _process;
  CoreKind? _kind;
  String? _binaryPath;
  bool _stopping = false;

  /// 停核/崩溃后保留的最近输出与退出码（诊断不丢失：
  /// 旧版 stop 后 recentOutput 恒为空，报错无核心日志）。
  List<String> _lastOutput = const [];
  int? _lastExitCode;
  List<String> get lastOutput => _lastOutput;
  int? get lastExitCode => _lastExitCode;

  /// 当前运行核心的二进制路径（Xray statsquery 查询用）。
  String? get binaryPath => _binaryPath;

  /// 异常退出回调：退出码 + 最近输出。
  void Function(CoreKind kind, int exitCode, List<String> output)? onCrash;

  bool get isRunning => _process != null;
  CoreKind? get runningKind => _kind;
  List<String> get recentOutput => _process?.recentOutput ?? _lastOutput;

  /// 启动计划：写配置、拉进程、挂异常退出检测。
  /// 二进制缺失抛 [CoreBinaryMissing]；进程秒退由 [onCrash] 上报。
  Future<void> start(CorePlan plan) async {
    if (_process != null) {
      throw StateError('核心已在运行，先停止再启动');
    }
    final searched = <String>[];
    final binary = resolver.resolve(plan.kind, searched: searched);
    if (binary == null) {
      throw CoreBinaryMissing(plan.kind, searched);
    }
    final dir = Directory(configDir);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final configFile = File(
      '$configDir${Platform.pathSeparator}${plan.kind.binaryBaseName}-config.json',
    );
    configFile.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(plan.config),
    );
    final args = switch (plan.kind) {
      CoreKind.xray => ['run', '-config', configFile.path],
      CoreKind.singBox => ['run', '-c', configFile.path],
    };
    _stopping = false;
    _lastOutput = const [];
    _lastExitCode = null;
    // geo dat 与二进制同目录（安装 cores）；工作目录是数据
    // config，须指明资产目录并把 dat 拷到工作目录兜底，
    // 否则绕过大陆配置因缺 geosite/geoip 启动失败。
    final binaryDir = File(binary).parent.path;
    if (plan.kind == CoreKind.xray) {
      for (final name in ['geosite.dat', 'geoip.dat']) {
        final src = File('$binaryDir${Platform.pathSeparator}$name');
        final dst = File('$configDir${Platform.pathSeparator}$name');
        try {
          if (src.existsSync() &&
              (!dst.existsSync() || src.lengthSync() != dst.lengthSync())) {
            src.copySync(dst.path);
          }
        } catch (_) {
          // 拷失败靠 XRAY_LOCATION_ASSET 兜底，启动报错会带日志。
        }
      }
    }
    final process = await starter.start(
      binary,
      args,
      workingDirectory: configDir,
      environment: {'XRAY_LOCATION_ASSET': binaryDir},
    );
    _process = process;
    _kind = plan.kind;
    _binaryPath = binary;
    unawaited(
      process.exitCode.then((code) {
        final wasStopping = _stopping;
        final output = process.recentOutput;
        _lastOutput = output;
        _lastExitCode = code;
        if (identical(_process, process)) {
          _process = null;
          _kind = null;
          _binaryPath = null;
        }
        if (!wasStopping) {
          onCrash?.call(plan.kind, code, output);
        }
      }),
    );
  }

  /// 停止核心：先温和终止，超时强制。主动停止不触发 [onCrash]。
  Future<void> stop({Duration timeout = const Duration(seconds: 3)}) async {
    final process = _process;
    if (process == null) return;
    // 停核前先留输出，停后 recentOutput 仍可读。
    _lastOutput = process.recentOutput;
    _stopping = true;
    process.kill();
    try {
      await process.exitCode.timeout(timeout);
    } on TimeoutException {
      process.kill(force: true);
      await process.exitCode;
    }
    if (identical(_process, process)) {
      _process = null;
      _kind = null;
      _binaryPath = null;
    }
  }
}
