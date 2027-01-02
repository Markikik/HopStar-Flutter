import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../config/config_generator.dart';
import '../core/connection_controller.dart';
import '../core/core_stats.dart';
import '../core/core_types.dart';
import '../core/tun_elevation.dart';
import '../models/profile.dart';
import '../probe/probe.dart';
import '../state/app_state.dart';
import '../theme/hop_theme.dart';
import '../widgets/badges.dart';
import '../widgets/status_dot.dart';
import 'chain_editor_page.dart';

/// 首页连接开关动作（首页按钮与托盘共用同一判读）。
/// 选中链路时按链成员连接（失效指明哪一跳）；未选链路且无
/// 真实节点时明确报演示数据不能真实连接，不假装连通。
Future<void> toggleHomeConnection(
  ConnectionController controller, {
  AppState? appState,
}) async {
  switch (controller.state) {
    case HopConnectionState.connected:
    case HopConnectionState.connecting:
      await controller.disconnect();
    case HopConnectionState.disconnected:
    case HopConnectionState.broken:
      final chain = appState?.selectedChain;
      if (appState != null && chain != null) {
        try {
          final members = appState.resolveSelectedChainMembers();
          await controller.connect(members);
        } on FormatException catch (e) {
          await controller.connect(const [], isDemoData: false);
          // 上行 connect 空成员会报主出站为空；链路失效原因优先展示：
          controller.reportError(e.message);
        }
      } else if (appState?.selectedNode != null) {
        await controller.connect([appState!.selectedNode!]);
      } else {
        await controller.connect(const [], isDemoData: true);
      }
  }
}

/// 首页（并排审第二轮偏差回改）：品牌头、状态点计时与电源圆钮、
/// 当前服务器卡、逐跳链路跟踪、模式分段、下载/上传速率曲线、
/// 服务状态、今日/会话流量三卡、分组测速/链式代理/IP 质量入口。
/// 桌面只改列数，信息顺序按 Android。
/// 连接状态来自核心编排控制器；出口与延迟测不到只显示「未知」，
/// 不做推定展示；宽屏两列、窄屏单列。细节待同状态截图并排对。
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.controller, this.appState});

  final ConnectionController controller;
  final AppState? appState;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Timer? _clock;

  // 探测结果（实测，测不到未知）：出口延迟/IP 质量 12 源/13 服务。
  // 名单为 Lucika 注入；12 源并行一次出结果不渐进。
  List<IpQualityResult> _ipQuality = const [];
  List<IpQualityResult> _nativeQuality = const [];
  List<ServiceResult> _services = const [];
  LatencyResult? _exitLatency;
  bool _probing = false;
  DateTime? _probeAt;

  // 速率曲线历史：只记核心计数采样到的真实速率（与流量三卡同源），
  // 无采样时明示空态，不编造曲线。
  final List<double> _upHistory = [];
  final List<double> _downHistory = [];

  Future<void> _runProbes() async {
    if (_controller.routeMode == RouteMode.direct) {
      // 直连模式不测出口延迟，显示未测；不回退直连探测。
      setState(() => _exitLatency = const LatencyResult(error: '直连模式未测'));
      _showMessage('直连模式不测出口延迟');
      return;
    }
    if (_state != HopConnectionState.connected) {
      _showMessage('未连接：探测走代理出口，连通后再测，不回退直连');
      return;
    }
    setState(() => _probing = true);
    // 串行探测：13 服务归因靠核心出站计数差分，并行流量会
    // 污染差分；三组仍同帧落界面，一次出结果不渐进。
    final socksPort = widget.appState?.ports.socks ?? LocalPorts.socks;
    final exitLatency = await measureExitLatency204(
      url: widget.appState?.exitLatencyUrl ?? defaultExitLatencyUrl,
      socksPort: socksPort,
    );
    final ipQuality = await probeIpQuality(
      ipQualitySources,
      socksPort: socksPort,
    );
    final nativeQuality = await probeIpQuality(
      nativeBroadcastSources,
      socksPort: socksPort,
      expectedExitIp: () {
        for (final r in ipQuality) {
          if (r.name == 'ident.me') return r.value;
        }
        return null;
      }(),
    );
    final services = await probeServices(
      serviceChecks,
      outboundCounter: _controller.outboundTrafficTotal,
      socksPort: socksPort,
    );
    if (!mounted) return;
    setState(() {
      _exitLatency = exitLatency;
      _ipQuality = ipQuality;
      _nativeQuality = nativeQuality;
      _services = services;
      _probeAt = DateTime.now();
      _probing = false;
    });
  }

  ConnectionController get _controller => widget.controller;
  HopConnectionState get _state => _controller.state;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _clock?.cancel();
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final traffic = _controller.traffic;
    if (_state == HopConnectionState.connected &&
        traffic?.uplinkRateBps != null &&
        traffic?.downlinkRateBps != null) {
      _upHistory.add(traffic!.uplinkRateBps!);
      _downHistory.add(traffic.downlinkRateBps!);
      if (_upHistory.length > 60) {
        _upHistory.removeAt(0);
        _downHistory.removeAt(0);
      }
    }
    if (_state == HopConnectionState.disconnected) {
      _upHistory.clear();
      _downHistory.clear();
    }
    _clock?.cancel();
    if (_state == HopConnectionState.connected) {
      _clock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
    setState(() {});
  }

  String get _elapsedText {
    if (_state != HopConnectionState.connected) return '--:--:--';
    final elapsed = _controller.elapsed;
    final h = elapsed.inHours.toString().padLeft(2, '0');
    final m = (elapsed.inMinutes % 60).toString().padLeft(2, '0');
    final s = (elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  String get _currentName {
    final appState = widget.appState;
    return _controller.plan?.displayName ??
        appState?.selectedChain?.name ??
        appState?.selectedNode?.name ??
        '尚未选择服务器';
  }

  Future<void> _onProxyModeSelected(ProxyMode mode) async {
    if (mode == ProxyMode.systemProxy) {
      _controller.setProxyMode(mode);
      return;
    }
    // TUN：只在开 TUN 时提权；未提权明确提示，不留假开关。
    const checker = WindowsElevationChecker();
    final elevated = await checker.isElevated();
    if (!mounted) return;
    final entry = tunEntryState(
      isWindows: Theme.of(context).platform == TargetPlatform.windows,
      elevated: elevated,
    );
    switch (entry) {
      case TunEntryState.ready:
        _controller.setProxyMode(mode);
      case TunEntryState.unsupported:
        _showMessage('TUN 是 Windows 版功能，当前平台不支持');
      case TunEntryState.needsElevation:
        final relaunch = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('TUN 需要管理员权限'),
            content: const Text(
              'TUN 按管理员权限边界设计，不走常驻服务。'
              '以管理员身份重启 HopStar 后才能开 TUN；'
              '不提权时系统代理模式可完整使用。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('以管理员重启'),
              ),
            ],
          ),
        );
        if (relaunch == true) {
          final ok = await checker.relaunchElevated();
          if (!ok && mounted) _showMessage('提权已取消，仍为系统代理模式');
        }
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    // 信息顺序按 Android：品牌头、状态计时与电源、当前服务器、
    // 链路跟踪、模式分段、下载/上传、服务状态、流量三卡、入口卡。
    // 桌面宽屏只改列数，左列读完再读右列，不改信息顺序。
    final sections = <Widget>[
      _brandHeader(context),
      const SizedBox(height: 20),
      _powerSection(context),
      const SizedBox(height: HopLayout.cardGap),
      _currentServerCard(context),
      const SizedBox(height: HopLayout.cardGap),
      _chainCard(context),
      const SizedBox(height: HopLayout.cardGap),
      _modeCard(context),
      const SizedBox(height: HopLayout.cardGap),
      _rateCard(context),
      const SizedBox(height: HopLayout.cardGap),
      _servicesChips(context),
      const SizedBox(height: HopLayout.cardGap),
      _trafficThree(context),
      const SizedBox(height: HopLayout.cardGap),
      _entryRows(context),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 860;
        if (!wide) {
          return ListView(
            padding: const EdgeInsets.all(HopLayout.pagePadding),
            children: sections,
          );
        }
        // 两列：左列品牌头到链路跟踪，右列模式分段到入口卡，
        // 阅读顺序与单列一致，只改列数。
        final split = 7; // sections 中 _chainCard 之后切分
        return ListView(
          padding: const EdgeInsets.all(HopLayout.pagePadding),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: sections.sublist(0, split),
                  ),
                ),
                const SizedBox(width: HopLayout.cardGap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: sections.sublist(split + 1),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _brandHeader(BuildContext context) {
    final hasReal = (widget.appState?.nodes.isNotEmpty ?? false);
    return Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary
                .withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(HopLayout.radiusIconBlock),
          ),
          child: Icon(
            Icons.shield_outlined,
            color: Theme.of(context).colorScheme.primary,
            size: 26,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'HopStar',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              Text(
                'Xray 核心·链式代理',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ],
          ),
        ),
        if (!hasReal) const Chip(label: Text('演示数据')),
      ],
    );
  }

  Widget _powerSection(BuildContext context) {
    final connected = _state == HopConnectionState.connected;
    final color = _state == HopConnectionState.connected
        ? Theme.of(context).colorScheme.primary
        : _state.color;
    final action = switch (_state) {
      HopConnectionState.disconnected => '点按连接',
      HopConnectionState.connecting => '正在连接，点按取消',
      HopConnectionState.connected => '点按断开',
      HopConnectionState.broken => '链路已断，点按重试连接',
    };
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            StatusDot(state: _state, size: 10),
            const SizedBox(width: 8),
            Text(_state.label, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(width: 10),
            Text(
              _elapsedText,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Semantics(
          button: true,
          label: switch (_state) {
            HopConnectionState.disconnected => '连接',
            HopConnectionState.connecting => '取消连接',
            HopConnectionState.connected => '断开',
            HopConnectionState.broken => '重试连接',
          },
          child: Material(
            color: color.withValues(alpha: connected ? 0.22 : 0.12),
            shape: CircleBorder(side: BorderSide(color: color, width: 2)),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () =>
                  toggleHomeConnection(_controller, appState: widget.appState),
              child: SizedBox(
                width: 132,
                height: 132,
                child: Icon(Icons.power_settings_new, size: 56, color: color),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '$action · $_currentName',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        if (_controller.error != null) ...[
          const SizedBox(height: 6),
          Text(
            _controller.error!,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: HopColors.red),
          ),
        ],
        if (_controller.startupNotice != null) ...[
          const SizedBox(height: 6),
          Text(
            _controller.startupNotice!,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: HopColors.amber),
          ),
        ],
      ],
    );
  }

  Widget _currentServerCard(BuildContext context) {
    final appState = widget.appState;
    final chain = appState?.selectedChain;
    final byId = {for (final n in appState?.nodes ?? const []) n.id: n};
    final members = chain == null
        ? <NodeProfile?>[
            if (appState?.selectedNode != null) appState!.selectedNode,
          ]
        : [for (final id in chain.memberIds) byId[id]];
    final last = members.isEmpty ? null : members.last;
    final region = last?.regionCode ?? '';
    final exitIp = _qualityValue('ident.me');
    final marks = _qualityMarks();
    final probeText = _probeAt == null
        ? '未测'
        : '${_probeAt!.hour.toString().padLeft(2, '0')}:'
              '${_probeAt!.minute.toString().padLeft(2, '0')}:'
              '${_probeAt!.second.toString().padLeft(2, '0')}';
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RegionBadge(region: region, selected: connectedForBadge),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('当前服务器', style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 2),
                    Text(
                      _currentName,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: HopLayout.tagGap,
                      runSpacing: HopLayout.tagGap,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (chain != null) const _InfoBadge('链式'),
                        if (members.isEmpty)
                          const _InfoBadge('未选择')
                        else
                          for (final m in members)
                            ProtocolBadge(protocol: m?.type.label ?? '成员失效'),
                        LatencyLabel(ms: _exitLatency?.ms),
                        Text(
                          _controller.routeMode == RouteMode.direct
                              ? '出口延迟未测（直连）'
                              : '出口延迟',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _infoRow(context, '检测时间', probeText),
          _infoRow(
            context,
            '地区',
            region.isEmpty
                ? '未知（节点未标注，出口地区未测）'
                : '${RegionBadge.codeFor(region)}（节点标注，出口地区未知）',
          ),
          _infoRow(context, '出口 IP', exitIp ?? '未知（未测）'),
          const SizedBox(height: 8),
          Wrap(
            spacing: HopLayout.tagGap,
            runSpacing: HopLayout.tagGap,
            children: [
              _InfoBadge(assessResidential(_ipQuality) ?? '住宅 未测'),
              _InfoBadge(
                assessNativeBroadcast(_ipQuality, _nativeQuality) ?? '原生 未测',
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  assessPurity(_ipQuality) == null
                      ? '纯净度 未测'
                      : '纯净度 ${assessPurity(_ipQuality)!.score} · '
                            '${assessPurity(_ipQuality)!.grade}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              Text(
                assessPurity(_ipQuality) == null
                    ? '探测后按标记扣分口径评分'
                    : assessPurity(_ipQuality)!.reasons.isEmpty
                    ? '无扣分标记'
                    : assessPurity(_ipQuality)!.reasons.join('、'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: (assessPurity(_ipQuality)?.score ?? 0) / 100,
              minHeight: 8,
              backgroundColor: HopColors.surface3,
              valueColor: AlwaysStoppedAnimation(
                Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: HopLayout.tagGap,
            runSpacing: HopLayout.tagGap,
            children: [for (final mark in marks) _InfoBadge(mark)],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => _showExitSheet(context),
              icon: const Icon(Icons.fact_check_outlined, size: 18),
              label: const Text('质量详情'),
            ),
          ),
        ],
      ),
    );
  }

  bool get connectedForBadge => _state == HopConnectionState.connected;

  String? _qualityValue(String name) {
    for (final result in _ipQuality) {
      if (result.name == name && result.value != null) return result.value;
    }
    return null;
  }

  List<String> _qualityMarks() {
    if (_ipQuality.isEmpty) {
      return const ['代理标记 未测', '机房标记 未测', '黑名单 未测'];
    }
    bool? proxy;
    bool? hosting;
    final raw = _qualityValue('ip-api.com');
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          if (decoded['proxy'] is bool) proxy = decoded['proxy'] as bool;
          if (decoded['hosting'] is bool) hosting = decoded['hosting'] as bool;
        }
      } catch (_) {
        // 原始响应无法结构化判读时保持未知，不推定标记。
      }
    }
    final spamcop = _qualityValue('spamcop.net');
    return [
      proxy == null ? '代理标记 未知' : (proxy ? '代理标记 有' : '代理标记 无'),
      hosting == null ? '机房标记 未知' : (hosting ? '机房标记 有' : '机房标记 无'),
      spamcop == null ? '黑名单 未知' : '黑名单 $spamcop',
    ];
  }

  Widget _infoRow(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
          Expanded(
            child: Text(value, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }

  /// 路由模式与代理模式（功能行，细节待同状态截图并排对）。
  Widget _modeCard(BuildContext context) {
    return GlassCard(
      radius: HopLayout.radiusStatCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('路由模式', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: HopLayout.groupTitleBottom),
          SegmentedButton<RouteMode>(
            segments: [
              for (final mode in RouteMode.values)
                ButtonSegment(value: mode, label: Text(mode.label)),
            ],
            selected: {_controller.routeMode},
            onSelectionChanged: (selection) =>
                _controller.setRouteMode(selection.first),
          ),
          const SizedBox(height: HopLayout.cardGap),
          Text('代理模式', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: HopLayout.groupTitleBottom),
          SegmentedButton<ProxyMode>(
            segments: [
              for (final mode in ProxyMode.values)
                ButtonSegment(value: mode, label: Text(mode.label)),
            ],
            selected: {_controller.proxyMode},
            onSelectionChanged: (selection) =>
                _onProxyModeSelected(selection.first),
          ),
          if (_controller.proxyMode == ProxyMode.tun) ...[
            const SizedBox(height: 8),
            Text(
              'TUN 全量入站：WebRTC/STUN/QUIC/私有 IPv6 在核心内拦截防泄露（须管理员权限）。系统代理模式浏览器 UDP 不进核心，WebRTC 防泄露以 TUN 为准。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }

  Widget _exitCard(BuildContext context) {
    String fromSource(String name) {
      for (final r in _ipQuality) {
        if (r.name == name && r.value != null) return r.value!;
      }
      return '未知';
    }

    var asn = '未知';
    final raw = fromSource('ip-api.com');
    if (raw != '未知') {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final parts = [
            decoded['as'],
            decoded['isp'],
            decoded['org'],
          ].whereType<String>().where((e) => e.isNotEmpty).toSet();
          if (parts.isNotEmpty) asn = parts.join(' · ');
        }
      } catch (_) {
        // 无法结构化判读时保持未知。
      }
    }
    final rows = [
      ('出口 IP', fromSource('ident.me')),
      ('ASN', asn),
      ('住宅 / 机房', assessResidential(_ipQuality) ?? '未知（未测）'),
      (
        '原生 / 广播',
        assessNativeBroadcast(_ipQuality, _nativeQuality) ?? '未知（未测）',
      ),
      (
        'IP 纯净度',
        assessPurity(_ipQuality) == null
            ? '未知（信号不足）'
            : '${assessPurity(_ipQuality)!.score} · '
                  '${assessPurity(_ipQuality)!.grade}'
                  '（${assessPurity(_ipQuality)!.signalCount} 信号）',
      ),
    ];
    return GlassCard(
      radius: HopLayout.radiusStatCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('真实出口', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: HopLayout.groupTitleBottom),
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(label, style: Theme.of(context).textTheme.bodySmall),
                  Text(value, style: Theme.of(context).textTheme.bodyMedium),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _rateCard(BuildContext context) {
    final traffic = _controller.traffic;
    String rate(double? v) =>
        v == null ? '未知 Mbps' : '${(v * 8 / 1000000).toStringAsFixed(2)} Mbps';
    return GlassCard(
      radius: HopLayout.radiusStatCard,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '下载 / 上传',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              Text(
                '上传 ${rate(traffic?.uplinkRateBps)}',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: HopColors.blue),
              ),
              const SizedBox(width: 12),
              Text(
                '下载 ${rate(traffic?.downlinkRateBps)}',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: Theme.of(context).colorScheme.primary),
              ),
            ],
          ),
          const SizedBox(height: HopLayout.groupTitleBottom),
          SizedBox(
            height: 96,
            child: _upHistory.length < 2
                ? Center(
                    child: Text(
                      '暂无速率数据（连接后由核心出站计数每秒采样）',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  )
                : CustomPaint(
                    size: Size.infinite,
                    painter: _RateCurvePainter(
                      accent: Theme.of(context).colorScheme.primary,
                      up: _upHistory,
                      down: _downHistory,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _trafficThree(BuildContext context) {
    // 今日流量为持久化日累计（跨会话，日期变更清零）；
    // 会话上下行与速率曲线、13 服务归因同一计数源。
    final traffic = _controller.traffic;
    final today = widget.appState?.todayTrafficBytes;
    final cards = [
      ('今日流量', today == null ? '未知' : formatBytes(today)),
      (
        '会话上行',
        traffic?.sessionUplinkBytes == null
            ? '未知'
            : formatBytes(traffic!.sessionUplinkBytes!),
      ),
      (
        '会话下行',
        traffic?.sessionDownlinkBytes == null
            ? '未知'
            : formatBytes(traffic!.sessionDownlinkBytes!),
      ),
    ];
    return Row(
      children: [
        for (var i = 0; i < cards.length; i++) ...[
          if (i > 0) const SizedBox(width: HopLayout.cardGap),
          Expanded(
            child: GlassCard(
              radius: HopLayout.radiusStatCard,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    cards[i].$1,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    cards[i].$2,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  if (i == 0)
                    Text('跨会话累计', style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _chainCard(BuildContext context) {
    final appState = widget.appState;
    final chain = appState?.selectedChain;
    final byId = {for (final n in appState?.nodes ?? const []) n.id: n};
    final members = chain == null
        ? <NodeProfile?>[
            if (appState?.selectedNode != null) appState!.selectedNode,
          ]
        : [for (final id in chain.memberIds) byId[id]];
    var cumulative = 0;
    var cumulativeKnown = true;
    final hopRows = <(String, String)>[('本机', '累计 0 ms')];
    if (members.isEmpty) {
      hopRows.add(('尚未选择节点', '累计延迟未知'));
      cumulativeKnown = false;
    } else {
      for (var i = 0; i < members.length; i++) {
        final member = members[i];
        final latency = member == null
            ? null
            : appState?.nodeLatencyMs[member.id];
        if (latency == null) {
          cumulativeKnown = false;
        } else if (cumulativeKnown) {
          cumulative += latency;
        }
        hopRows.add((
          member?.name ?? '第 ${i + 1} 跳失效',
          cumulativeKnown ? '累计 $cumulative ms' : '累计延迟未知',
        ));
      }
    }
    final configLine = chain == null
        ? (members.isEmpty
              ? '配置：尚未选择链路或单节点'
              : '配置：单节点 · ${members.first?.type.label ?? '未知'} · '
                    '${_controller.routeMode.label} · ${_controller.proxyMode.label}')
        : '配置：${chain.name} · ${members.length} 跳 · '
              '${members.map((m) => m?.type.label ?? '失效').join(' → ')} · '
              '${_controller.routeMode.label} · ${_controller.proxyMode.label}';
    final exitIp = _qualityValue('ident.me');
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            chain == null ? '链路跟踪' : '链路跟踪（${chain.name}）',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: HopLayout.groupTitleBottom),
          for (var i = 0; i < hopRows.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Icon(
                    i == 0 ? Icons.computer_outlined : Icons.circle_outlined,
                    size: 16,
                    color: HopColors.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      hopRows[i].$1,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  Text(
                    hopRows[i].$2,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          const Divider(height: 20),
          Text(configLine, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(
                Icons.public,
                size: 16,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '最终出口：${exitIp ?? '未知（未测）'}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              Text(
                _exitLatency?.ms == null
                    ? '出口延迟未知'
                    : '出口延迟 ${_exitLatency!.ms} ms',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '逐跳累计延迟为各跳到节点服务器 TCP 实测之和；任一跳未测，'
            '该跳起累计显示未知。最终出口以出口探测为准，不按节点地区推定。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _servicesChips(BuildContext context) {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '服务状态（13 项）',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              TextButton(
                onPressed: _probing ? null : _runProbes,
                child: Text(_probing ? '探测中…' : '探测'),
              ),
            ],
          ),
          const SizedBox(height: HopLayout.groupTitleBottom),
          Wrap(
            spacing: HopLayout.tagGap,
            runSpacing: HopLayout.tagGap,
            children: [
              for (final check in serviceChecks)
                Builder(
                  builder: (context) {
                    ServiceResult? r;
                    for (final e in _services) {
                      if (e.name == check.name) r = e;
                    }
                    final (dot, suffix) = check.directOnly
                        ? (HopColors.textMuted, '只直连或未知')
                        : r == null
                        ? (HopColors.textMuted, '未测')
                        : r.reachable == true
                        ? (
                            Theme.of(context).colorScheme.primary,
                            '${r.ms} ms${r.exitAttributed ? '' : ' · 出口未知'}',
                          )
                        : (HopColors.red, '未知');
                    return Chip(
                      avatar: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: dot,
                          shape: BoxShape.circle,
                        ),
                      ),
                      label: Text('${check.name} · $suffix'),
                    );
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _measureGroups() async {
    final appState = widget.appState;
    if (appState == null || appState.nodes.isEmpty) {
      _showMessage('分组测速：尚无真实节点，演示数据不测');
      return;
    }
    _showMessage('正在分组测速 ${appState.nodes.length} 个节点…');
    final results = await measureNodeLatencies(
      appState.nodes,
      dohCache: appState.dohCache,
    );
    appState.saveDohCache();
    appState.recordNodeLatencies({
      for (final e in results.entries) e.key: e.value.ms,
    });
    if (!mounted) return;
    final ok = results.values.where((r) => r.measured).length;
    _showMessage('分组测速完成：$ok/${results.length} 可达，其余不可达或未知');
  }

  Widget _entryRows(BuildContext context) {
    final appState = widget.appState;
    final rows = <(IconData, String, String, VoidCallback?)>[
      (
        Icons.speed,
        '分组测速',
        appState == null || appState.nodes.isEmpty
            ? '尚无真实节点，演示数据不测'
            : '测 ${appState.nodes.length} 个节点到服务器的 TCP 延迟',
        _measureGroups,
      ),
      (
        Icons.link,
        '链式代理',
        appState?.selectedChain == null
            ? '尚未选择链路'
            : '当前：${appState!.selectedChain!.name}',
        appState == null
            ? null
            : () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => ChainEditorPage(appState: appState),
                ),
              ),
      ),
      (
        Icons.fact_check_outlined,
        'IP 质量',
        _probeAt == null ? '出口 IP 与 12 源质量未测' : '查看 12 源质量详情',
        () => _showExitSheet(context),
      ),
    ];
    return GlassCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            Material(
              type: MaterialType.transparency,
              child: ListTile(
                leading: Icon(
                  rows[i].$1,
                  color: Theme.of(context).colorScheme.primary,
                ),
                title: Text(rows[i].$2),
                subtitle: Text(rows[i].$3),
                trailing: const Icon(Icons.chevron_right),
                onTap: rows[i].$4,
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _showExitSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        builder: (context, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.all(HopLayout.pagePadding),
          children: [
            _exitCard(context),
            const SizedBox(height: HopLayout.cardGap),
            _ipQualityCard(context),
          ],
        ),
      ),
    );
  }

  Widget _ipQualityCard(BuildContext context) {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('IP 质量详情（12 源）', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: HopLayout.groupTitleBottom),
          Text(
            _ipQuality.isEmpty
                ? '12 源并行一次出结果，失败未知、不回退直连；'
                      '原生/广播另经 RIPEstat 与 ARIN RDAP 核对。'
                : '有响应 ${ipQualityRespondedCount(_ipQuality)}/12 源'
                      '（分母只算有响应源），失败未知、不回退直连。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          for (final source in ipQualitySources)
            Builder(
              builder: (context) {
                IpQualityResult? r;
                for (final e in _ipQuality) {
                  if (e.name == source.name) r = e;
                }
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        source.name,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Text(
                          r == null ? '未测' : (r.value ?? '未知'),
                          textAlign: TextAlign.right,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _InfoBadge extends StatelessWidget {
  const _InfoBadge(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: HopColors.surface3,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: HopColors.divider),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: HopColors.textSecondary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// 速率曲线：上行蓝、下行绿，只画真实采样点。
class _RateCurvePainter extends CustomPainter {
  const _RateCurvePainter({
    required this.up,
    required this.down,
    required this.accent,
  });
  final Color accent;

  final List<double> up;
  final List<double> down;

  @override
  void paint(Canvas canvas, Size size) {
    final maxValue = [...up, ...down].fold<double>(1, (a, b) => b > a ? b : a);
    void line(List<double> values, Color color) {
      if (values.length < 2) return;
      final path = Path();
      for (var i = 0; i < values.length; i++) {
        final x = size.width * i / (values.length - 1);
        final y = size.height - (values[i] / maxValue) * (size.height - 8) - 4;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }

    line(down, accent);
    line(up, HopColors.blue);
  }

  @override
  bool shouldRepaint(_RateCurvePainter old) =>
      old.up.length != up.length ||
      old.down.length != down.length ||
      old.accent != accent;
}
