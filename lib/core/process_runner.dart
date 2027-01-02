import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 进程启动抽象：真实实现走 dart:io，测试用假实现注入。
abstract interface class ProcessStarter {
  Future<RunningProcess> start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  });
}

abstract interface class RunningProcess {
  int get pid;

  /// 进程退出码；异常退出检测靠它。
  Future<int> get exitCode;

  /// 最近输出行（有界，日志导出与断点判读用）。
  List<String> get recentOutput;

  /// 请求退出（SIGTERM 等价）；Windows 上 Process.kill 默认终止进程。
  bool kill({bool force = false});
}

class IoProcessStarter implements ProcessStarter {
  const IoProcessStarter();

  @override
  Future<RunningProcess> start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) async {
    final process = await Process.start(
      executable,
      arguments,
      workingDirectory: workingDirectory,
      environment: environment,
      includeParentEnvironment: true,
    );
    return _IoRunningProcess(process);
  }
}

class _IoRunningProcess implements RunningProcess {
  _IoRunningProcess(this._process) {
    void collect(Stream<List<int>> stream) {
      stream.transform(utf8.decoder).transform(const LineSplitter()).listen((
        line,
      ) {
        _output.add(line);
        if (_output.length > 200) _output.removeAt(0);
      }, onError: (_) {});
    }

    collect(_process.stdout);
    collect(_process.stderr);
  }

  final Process _process;
  final List<String> _output = [];

  @override
  int get pid => _process.pid;

  @override
  Future<int> get exitCode => _process.exitCode;

  @override
  List<String> get recentOutput => List.unmodifiable(_output);

  @override
  bool kill({bool force = false}) =>
      _process.kill(force ? ProcessSignal.sigkill : ProcessSignal.sigterm);
}
