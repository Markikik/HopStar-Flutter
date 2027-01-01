import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../import/subscription_content.dart';
import '../models/profile.dart';
import '../state/app_state.dart';

/// 一次订阅拉取结果（内容 + Subscription-Userinfo 头）。
typedef SubscriptionFetchResult = ({String body, String? userinfo});
typedef SubscriptionFetcher = Future<SubscriptionFetchResult> Function(
  Subscription sub,
);

class SubscriptionRefreshOutcome {
  const SubscriptionRefreshOutcome({
    required this.nodeCount,
    required this.skipped,
    required this.missingMemberNames,
  });
  final int nodeCount;
  final Map<String, int> skipped;
  final List<String> missingMemberNames;
  int get skippedTotal => skipped.values.fold(0, (a, b) => a + b);
}

/// 订阅更新执行器：手动与定时共用同一条真实拉取解析落库链路。
class SubscriptionUpdater {
  SubscriptionUpdater({required this.appState, SubscriptionFetcher? fetcher})
    : fetcher = fetcher ?? _httpFetch;

  final AppState appState;
  final SubscriptionFetcher fetcher;
  final Set<String> _running = {};

  static Future<SubscriptionFetchResult> _httpFetch(Subscription sub) async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(Uri.parse(sub.url));
      request.headers.set(HttpHeaders.userAgentHeader, 'HopStar/0.1.0');
      final response = await request.close();
      final userinfo = response.headers.value('subscription-userinfo');
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != 200) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      return (body: body, userinfo: userinfo);
    } finally {
      client.close(force: true);
    }
  }

  bool isRunning(String subscriptionId) => _running.contains(subscriptionId);

  Future<SubscriptionRefreshOutcome> refresh(Subscription sub) async {
    if (!_running.add(sub.id)) {
      throw StateError('订阅「${sub.name}」正在更新');
    }
    try {
      final fetched = await fetcher(sub);
      if (fetched.userinfo != null) {
        appState.updateSubscription(
          Subscription.fromUserinfo(
            id: sub.id,
            name: sub.name,
            url: sub.url,
            userinfo: fetched.userinfo!,
            enabled: sub.enabled,
            updateIntervalHours: sub.updateIntervalHours,
            lastUpdatedAt: sub.lastUpdatedAt,
          ),
        );
      }
      final parsed = parseSubscriptionContent(fetched.body, groupId: sub.id);
      final missing = appState.applySubscriptionNodes(sub.id, parsed.nodes);
      final current = appState.subscriptions.firstWhere(
        (e) => e.id == sub.id,
        orElse: () => sub,
      );
      appState.updateSubscription(
        current.copyWith(lastUpdatedAt: DateTime.now()),
      );
      appState.addLog('订阅「${sub.name}」更新 ${parsed.nodes.length} 个节点');
      return SubscriptionRefreshOutcome(
        nodeCount: parsed.nodes.length,
        skipped: parsed.skipped,
        missingMemberNames: missing,
      );
    } finally {
      _running.remove(sub.id);
    }
  }
}

/// 定时更新调度：每分钟检查到期订阅，启动先查一次逾期。
/// 间隔 0 或停用不更新；失败记日志，下个周期重试，不静默。
class SubscriptionScheduler {
  SubscriptionScheduler({
    required this.appState,
    required this.updater,
    this.checkInterval = const Duration(minutes: 1),
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;

  final AppState appState;
  final SubscriptionUpdater updater;
  final Duration checkInterval;
  final DateTime Function() now;
  Timer? _timer;

  static bool isDue(Subscription sub, DateTime at) {
    if (!sub.enabled || sub.updateIntervalHours <= 0) return false;
    final last = sub.lastUpdatedAt;
    if (last == null) return true;
    return !at.isBefore(last.add(Duration(hours: sub.updateIntervalHours)));
  }

  void start() {
    _timer?.cancel();
    unawaited(checkDue());
    _timer = Timer.periodic(checkInterval, (_) => unawaited(checkDue()));
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> checkDue() async {
    final at = now();
    for (final sub in appState.subscriptions.where((s) => isDue(s, at))) {
      if (updater.isRunning(sub.id)) continue;
      try {
        await updater.refresh(sub);
      } catch (e) {
        appState.addLog('订阅「${sub.name}」定时更新失败：$e');
      }
    }
  }
}
