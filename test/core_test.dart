import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hopstar/config/config_generator.dart';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:hopstar/core/connection_controller.dart';
import 'package:hopstar/core/core_download.dart';
import 'package:hopstar/core/core_process.dart';
import 'package:hopstar/core/core_types.dart';
import 'package:hopstar/core/process_runner.dart';
import 'package:hopstar/core/system_proxy.dart';
import 'package:hopstar/core/system_proxy_windows.dart';
import 'package:hopstar/core/tray_controller.dart';
import 'package:hopstar/core/tun_elevation.dart';
import 'package:hopstar/models/profile.dart';
import 'package:hopstar/theme/hop_theme.dart';

class FakeProcess implements RunningProcess {
  final _exit = Completer<int>();
  bool killed = false;

  @override
  int get pid => 4242;

  @override
  Future<int> get exitCode => _exit.future;

  @override
  List<String> get recentOutput => const ['fake core log'];

  @override
  bool kill({bool force = false}) {
    killed = true;
    if (!_exit.isCompleted) _exit.complete(0);
    return true;
  }

  void crash(int code) {
    if (!_exit.isCompleted) _exit.complete(code);
  }
}

class FakeStarter implements ProcessStarter {
  FakeProcess? last;
  String? lastExecutable;

  @override
  Future<RunningProcess> start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) async {
    lastExecutable = executable;
    return last = FakeProcess();
  }
}

class FakeProxyBackend implements SystemProxyBackend {
  FakeProxyBackend(this.current);
  SystemProxySettings current;

  @override
  SystemProxySettings read() => current;

  @override
  void write(SystemProxySettings settings) => current = settings;
}

class MemoryStore implements ProxyStateStore {
  Map<String, Object?>? state;

  @override
  Map<String, Object?>? read() => state;

  @override
  void write(Map<String, Object?> value) => state = value;

  @override
  void clear() => state = null;
}

const demoMember = NodeProfile(
  id: 'n1',
  type: NodeType.vless,
  name: '测试节点',
  address: 'example.com',
  port: 443,
  credential: 'uuid',
);

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('hopstar-core-test');
  });

  tearDown(() {
    tempDir.deleteSync(recursive: true);
  });

  ConnectionController buildController({
    required FakeStarter starter,
    required FakeProxyBackend backend,
    required MemoryStore store,
    bool withBinary = true,
    bool portReady = true,
    List<int> portConflicts = const [],
    bool elevated = false,
  }) {
    final coresDir = Directory('${tempDir.path}/cores')
      ..createSync(recursive: true);
    if (withBinary) {
      File('${coresDir.path}/xray').writeAsStringSync('fake');
      File('${coresDir.path}/xray.exe').writeAsStringSync('fake');
    }
    return ConnectionController(
      coreManager: CoreProcessManager(
        starter: starter,
        resolver: CoreBinaryResolver(candidateDirs: [coresDir.path]),
        configDir: '${tempDir.path}/config',
      ),
      proxyGuard: SystemProxyGuard(backend: backend, store: store),
      portProbe: (_) async => portReady,
      portConflictProbe: (_) async => portConflicts,
      elevationProbe: () async => elevated,
      isWindowsOverride: true,
    );
  }

  test('系统代理守卫：备份原值、关闭恢复、残留清理', () {
    final backend = FakeProxyBackend(
      const SystemProxySettings(
        enabled: true,
        server: '10.0.0.1:8080',
        bypassList: '<local>',
      ),
    );
    final store = MemoryStore();
    final guard = SystemProxyGuard(backend: backend, store: store);

    guard.enable(server: LocalPorts.systemProxyServer);
    expect(backend.current.server, 'socks=127.0.0.1:10808');
    guard.disable();
    expect(backend.current.server, '10.0.0.1:8080');
    expect(store.state, isNull);

    // 异常退出残留：开启后不关闭，下次启动清理恢复原值。
    guard.enable(server: LocalPorts.systemProxyServer);
    expect(guard.recoverOnStartup(), ProxyRecovery.restored);
    expect(backend.current.server, '10.0.0.1:8080');

    // 残留期间用户改动：不覆盖。
    guard.enable(server: LocalPorts.systemProxyServer);
    backend.current = const SystemProxySettings(
      enabled: true,
      server: '192.168.1.1:3128',
      bypassList: '',
    );
    expect(guard.recoverOnStartup(), ProxyRecovery.userChanged);
    expect(backend.current.server, '192.168.1.1:3128');
  });

  test('连接成功：启核心后写系统代理，断开先停核心再恢复原值', () async {
    final starter = FakeStarter();
    final backend = FakeProxyBackend(
      const SystemProxySettings(enabled: false, server: '', bypassList: ''),
    );
    final controller = buildController(
      starter: starter,
      backend: backend,
      store: MemoryStore(),
    );

    await controller.connect([demoMember]);
    expect(controller.state, HopConnectionState.connected);
    expect(backend.current.enabled, isTrue);
    expect(backend.current.server, LocalPorts.systemProxyServer);

    await controller.disconnect();
    expect(controller.state, HopConnectionState.disconnected);
    expect(starter.last!.killed, isTrue);
    expect(backend.current.enabled, isFalse);
  });

  test('无核心二进制：明确报未接入，不假装连通', () async {
    final backend = FakeProxyBackend(
      const SystemProxySettings(enabled: false, server: '', bypassList: ''),
    );
    final controller = buildController(
      starter: FakeStarter(),
      backend: backend,
      store: MemoryStore(),
      withBinary: false,
    );

    await controller.connect([demoMember]);
    expect(controller.state, HopConnectionState.broken);
    expect(controller.error, contains('核心未接入'));
    expect(backend.current.enabled, isFalse);
  });

  test('演示数据拒绝真实连接', () async {
    final controller = buildController(
      starter: FakeStarter(),
      backend: FakeProxyBackend(
        const SystemProxySettings(enabled: false, server: '', bypassList: ''),
      ),
      store: MemoryStore(),
    );
    await controller.connect(const [], isDemoData: true);
    expect(controller.state, HopConnectionState.broken);
    expect(controller.error, contains('演示数据'));
  });

  test('核心异常退出：断链且系统代理保持指向失效端口防泄露', () async {
    final starter = FakeStarter();
    final backend = FakeProxyBackend(
      const SystemProxySettings(enabled: false, server: '', bypassList: ''),
    );
    final controller = buildController(
      starter: starter,
      backend: backend,
      store: MemoryStore(),
    );

    await controller.connect([demoMember]);
    expect(controller.state, HopConnectionState.connected);

    starter.last!.crash(1);
    await Future<void>.delayed(Duration.zero);
    expect(controller.state, HopConnectionState.broken);
    expect(controller.error, contains('异常退出'));
    // 不恢复原值：恢复直连即泄露。
    expect(backend.current.enabled, isTrue);
    expect(backend.current.server, LocalPorts.systemProxyServer);

    await controller.disconnect();
    expect(backend.current.enabled, isFalse);
  });

  test('端口未监听：停核心报错，不写系统代理', () async {
    final starter = FakeStarter();
    final backend = FakeProxyBackend(
      const SystemProxySettings(enabled: false, server: '', bypassList: ''),
    );
    final controller = buildController(
      starter: starter,
      backend: backend,
      store: MemoryStore(),
      portReady: false,
    );

    await controller.connect([demoMember]);
    expect(controller.state, HopConnectionState.broken);
    expect(controller.error, contains('未监听'));
    expect(backend.current.enabled, isFalse);
  });

  test('双/单核心计划：AnyTLS 整链 sing-box，单核心全 sing-box', () {
    const anyTls = NodeProfile(
      id: 'n2',
      type: NodeType.anytls,
      name: 'AnyTLS 节点',
      address: 'example.com',
      port: 443,
      credential: 'pw',
    );
    expect(
      buildCorePlan(
        members: [demoMember],
        routeMode: RouteMode.bypass,
        topology: CoreTopology.dualCore,
      ).kind,
      CoreKind.xray,
    );
    expect(
      buildCorePlan(
        members: [anyTls],
        routeMode: RouteMode.bypass,
        topology: CoreTopology.dualCore,
      ).kind,
      CoreKind.singBox,
    );
    expect(
      buildCorePlan(
        members: [demoMember],
        routeMode: RouteMode.bypass,
        topology: CoreTopology.singBoxSingle,
      ).kind,
      CoreKind.singBox,
    );
  });

  test('托盘菜单：显示/开关/模式勾选/退出随状态变化', () {
    final specs = buildTrayMenuSpecs(
      state: HopConnectionState.connected,
      routeMode: RouteMode.global,
    );
    expect(specs.map((s) => s.key), ['show', 'toggle', 'mode', 'exit']);
    expect(specs[1].label, '断开连接');
    final modeChildren = specs[2].children;
    expect(modeChildren.map((s) => s.label), ['绕过大陆', '全局', '直连']);
    expect(modeChildren[1].checked, isTrue);
    expect(modeChildren[0].checked, isFalse);
  });

  test('TUN 入口判读：未提权提示、已提权就绪、非 Windows 不支持', () {
    expect(
      tunEntryState(isWindows: true, elevated: false),
      TunEntryState.needsElevation,
    );
    expect(tunEntryState(isWindows: true, elevated: true), TunEntryState.ready);
    expect(
      tunEntryState(isWindows: false, elevated: true),
      TunEntryState.unsupported,
    );
  });

  test('端口冲突：明确报错指明端口，不启核心不写系统代理', () async {
    final starter = FakeStarter();
    final backend = FakeProxyBackend(
      const SystemProxySettings(enabled: false, server: '', bypassList: ''),
    );
    final controller = buildController(
      starter: starter,
      backend: backend,
      store: MemoryStore(),
      portConflicts: const [LocalPorts.localDns],
    );
    await controller.connect([demoMember]);
    expect(controller.state, HopConnectionState.broken);
    expect(controller.error, contains('本地端口被占用'));
    expect(controller.error, contains('10853'));
    expect(starter.last, isNull);
    expect(backend.current.enabled, isFalse);
  });

  test('本地端口口径：SOCKS 10808、本地 DNS 10853、侧车 10811', () {
    expect(LocalPorts.socks, 10808);
    expect(LocalPorts.localDns, 10853);
    expect(LocalPorts.singBoxSidecar, 10811);
    expect(LocalPorts.listenAddress, '127.0.0.1');
    expect(LocalPorts.systemProxyServer, 'socks=127.0.0.1:10808');
  });

  test('reg query 输出解析', () {
    const output = '''
HKEY_CURRENT_USER\\Software\\Microsoft\\Windows\\CurrentVersion\\Internet Settings
    ProxyEnable    REG_DWORD    0x1
    ProxyServer    REG_SZ    socks=127.0.0.1:10808
''';
    expect(parseRegQueryValue(output, 'ProxyEnable'), '1');
    expect(parseRegQueryValue(output, 'ProxyServer'), 'socks=127.0.0.1:10808');
    expect(parseRegQueryValue(output, 'ProxyOverride'), isNull);
  });

  test('核心下载：SHA-256 不符拒绝，符合则解压安装', () async {
    final archive = Archive()..addFile(ArchiveFile('xray.exe', 3, [1, 2, 3]));
    final zipBytes = ZipEncoder().encode(archive);
    final goodHash = crypto.sha256.convert(zipBytes).toString();
    final dir = await Directory.systemTemp.createTemp('hopstar-cores-');
    addTearDown(() => dir.delete(recursive: true));

    final bad = PinnedCore(
      kind: CoreKind.xray,
      version: 'v26.12.22',
      assetName: 'Xray-windows-64.zip',
      sha256: '0' * 64,
    );
    await expectLater(
      downloadAndInstallCore(
        bad,
        coresDir: dir.path,
        fetcher: (_) async => zipBytes,
      ),
      throwsA(isA<CoreDownloadException>()),
    );
    expect(installedCoreNames(dir.path), isEmpty);

    final good = PinnedCore(
      kind: CoreKind.xray,
      version: 'v26.12.22',
      assetName: 'Xray-windows-64.zip',
      sha256: goodHash,
    );
    final installed = await downloadAndInstallCore(
      good,
      coresDir: dir.path,
      fetcher: (_) async => zipBytes,
    );
    expect(installed.existsSync(), isTrue);
    expect(installedCoreNames(dir.path), ['xray.exe']);
    expect(verifySha256(zipBytes, goodHash), isTrue);
    expect(pinnedCores.map((c) => c.version), ['v26.12.22', '1.14.10']);
  });

  test('TUN 未提权：明确报错不启核心不写系统代理', () async {
    final starter = FakeStarter();
    final backend = FakeProxyBackend(
      const SystemProxySettings(enabled: false, server: '', bypassList: ''),
    );
    final controller = buildController(
      starter: starter,
      backend: backend,
      store: MemoryStore(),
      elevated: false,
    );
    controller.setProxyMode(ProxyMode.tun);
    await controller.connect([demoMember]);
    expect(controller.state, HopConnectionState.broken);
    expect(controller.error, contains('管理员权限'));
    expect(starter.last, isNull);
    expect(backend.current.enabled, isFalse);
  });

  test('TUN 已提权：启核心不写系统代理，崩溃写失效代理防泄露', () async {
    final starter = FakeStarter();
    final backend = FakeProxyBackend(
      const SystemProxySettings(
        enabled: true,
        server: '10.0.0.1:8080',
        bypassList: '',
      ),
    );
    final controller = buildController(
      starter: starter,
      backend: backend,
      store: MemoryStore(),
      elevated: true,
    );
    controller.setProxyMode(ProxyMode.tun);
    await controller.connect([demoMember]);
    expect(controller.state, HopConnectionState.connected);
    expect(controller.plan!.proxyMode, ProxyMode.tun);
    // TUN 模式不写系统代理，原值不动。
    expect(backend.current.server, '10.0.0.1:8080');

    starter.last!.crash(1);
    await Future<void>.delayed(Duration.zero);
    expect(controller.state, HopConnectionState.broken);
    expect(controller.error, contains('TUN 已断'));
    // 部分 kill-switch：系统代理指向失效端口。
    expect(backend.current.server, LocalPorts.systemProxyServer);

    await controller.disconnect();
    expect(backend.current.server, '10.0.0.1:8080');
  });

  test('WinINet 刷新：注册表写入后触发刷新，失败记结果不抛', () async {
    var refreshes = 0;
    SystemProxySettings? written;
    final backend = WindowsRegistryProxyBackend(
      refresher: () async {
        refreshes++;
        return true;
      },
      registryWriter: (settings) => written = settings,
    );
    backend.write(
      const SystemProxySettings(
        enabled: true,
        server: 'socks=127.0.0.1:10808',
        bypassList: '',
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(written?.server, 'socks=127.0.0.1:10808');
    expect(refreshes, 1);
    expect(backend.lastRefreshOk, isTrue);

    final failing = WindowsRegistryProxyBackend(
      refresher: () async => throw StateError('channel missing'),
      registryWriter: (_) {},
    );
    failing.write(
      const SystemProxySettings(enabled: false, server: '', bypassList: ''),
    );
    await Future<void>.delayed(Duration.zero);
    expect(failing.lastRefreshOk, isFalse);
    expect(failing.lastRefreshError, isNotNull);
  });
}
