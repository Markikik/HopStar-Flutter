import 'package:flutter_test/flutter_test.dart';
import 'package:hopstar/config/config_generator.dart';
import 'package:hopstar/core/probe_scheduler.dart';
import 'package:hopstar/l10n/app_strings.dart';
import 'package:hopstar/models/profile.dart';
import 'package:hopstar/probe/probe.dart';
import 'package:hopstar/state/app_state.dart';

NodeProfile wsNode(NodeType type) => NodeProfile(
  id: 'ws1',
  type: type,
  name: 'WS节点',
  address: 'example.com',
  port: 443,
  credential: 'uuid',
  transportType: TransportType.fromLabel('ws'),
  tlsSecurityType: TlsSecurity.tls,
  path: '/hop',
  host: 'cdn.example.com',
);

void main() {
  test('安卓原件 13 语种齐全，核心键各语言有译文，未知回退中文', () {
    expect(appLanguages.length, 13);
    expect(
      appLanguages.map((l) => l.code),
      containsAll(['az', 'bn', 'bqi', 'ps', 'vi', 'pt-BR', 'pt-PT']),
    );
    expect(isSupportedLanguage('ja'), isFalse);
    for (final lang in appLanguages) {
      expect(tr(lang.code, 'settings'), isNotEmpty);
      expect(tr(lang.code, 'home'), isNotEmpty);
    }
    expect(tr('en', 'settings'), 'Settings');
    expect(tr('vi', 'home'), 'Trang chủ');
    expect(tr('pt-PT', 'settings'), 'Definições');
    expect(tr('az', 'servers'), 'Serverlər');
    expect(tr('xx', 'settings'), '设置');
    expect(tr('en', 'unknownKey'), 'unknownKey');
  });

  test('语言/诊断/定时探测设置持久化进备份', () {
    final state = AppState()
      ..setLanguage('vi')
      ..setDiagnosticLogEnabled(true)
      ..setAutoProbeEnabled(false);
    final restored = AppState()..restoreBackupJson(state.exportBackupJson());
    expect(restored.languageCode, 'vi');
    expect(restored.diagnosticLogEnabled, isTrue);
    expect(restored.autoProbeEnabled, isFalse);
    state.setLanguage('xx');
    expect(state.languageCode, 'vi');
  });

  test('诊断日志开关关不记、开才记', () {
    final state = AppState();
    state.addDiagnosticLog('不应出现');
    expect(state.logLines.any((l) => l.contains('不应出现')), isFalse);
    state.setDiagnosticLogEnabled(true);
    state.addDiagnosticLog('诊断明细');
    expect(state.logLines.any((l) => l.contains('[诊断] 诊断明细')), isTrue);
  });

  test('定时探测：开测全部节点记延迟，关跳过', () async {
    final state = AppState()..nodes = [wsNode(NodeType.vless)];
    final scheduler = ProbeScheduler(
      appState: state,
      measurer: (nodes) async => {
        for (final n in nodes) n.id: const LatencyResult(ms: 42),
      },
    );
    expect(scheduler.interval, const Duration(minutes: 30));
    expect(await scheduler.runOnce(), isTrue);
    expect(state.nodeLatencyMs['ws1'], 42);
    state.setAutoProbeEnabled(false);
    expect(await scheduler.runOnce(), isFalse);
  });

  test('wsSettings：Xray 写 path/host，sing-box 写 transport', () {
    final xray = generateXrayConfig(
      members: [wsNode(NodeType.vless)],
      mode: RouteMode.global,
    );
    final out = (xray['outbounds'] as List).first as Map;
    final ws = (out['streamSettings'] as Map)['wsSettings'] as Map;
    expect(ws['path'], '/hop');
    expect((ws['headers'] as Map)['Host'], 'cdn.example.com');

    for (final type in [NodeType.vless, NodeType.vmess, NodeType.trojan]) {
      final sing = generateSingBoxConfig(
        members: [wsNode(type)],
        mode: RouteMode.global,
      );
      final outs = (sing['outbounds'] as List).cast<Map>();
      final proxy = outs.firstWhere((o) => o['tag'] == 'proxy-0');
      final transport = proxy['transport'] as Map;
      expect(transport['type'], 'ws');
      expect(transport['path'], '/hop');
      expect((transport['headers'] as Map)['Host'], 'cdn.example.com');
    }
  });

  test('WS 无 path/host 写默认 wsSettings（Host 回退地址）', () {
    final plain = NodeProfile(
      id: 'p',
      type: NodeType.vless,
      name: 'plain',
      address: 'example.com',
      port: 443,
      credential: 'uuid',
      transportType: TransportType.fromLabel('ws'),
      tlsSecurityType: TlsSecurity.tls,
    );
    final xray = generateXrayConfig(members: [plain], mode: RouteMode.global);
    final out = (xray['outbounds'] as List).first as Map;
    final ws = (out['streamSettings'] as Map)['wsSettings'] as Map;
    expect(ws['path'], '/');
    expect((ws['headers'] as Map)['Host'], 'example.com');
  });
}
