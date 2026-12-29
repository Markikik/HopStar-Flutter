import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../models/profile.dart';
import '../theme/hop_theme.dart';

/// 应用级状态：主题（深浅 + 5 主题色）与订阅清单，JSON 持久化到数据目录。
/// 订阅更新不删链式/自定义的口径在模型层（applySubscriptionUpdate）；
/// 节点内容解析（分享链接/Clash YAML）尚未接入，更新只拉用量并明示。
class AppState extends ChangeNotifier {
  AppState({this.storePath});

  /// 持久化文件路径，null 时只内存（测试）。
  final String? storePath;

  Brightness brightness = Brightness.dark;
  String accentName = '祖母绿';
  List<Subscription> subscriptions = [];

  Color get accent => HopColors.themeAccents[accentName] ?? HopColors.accent;

  void setBrightness(Brightness value) {
    brightness = value;
    _save();
    notifyListeners();
  }

  void setAccent(String name) {
    if (!HopColors.themeAccents.containsKey(name)) return;
    accentName = name;
    _save();
    notifyListeners();
  }

  void addSubscription(Subscription sub) {
    subscriptions = [...subscriptions, sub];
    _save();
    notifyListeners();
  }

  void updateSubscription(Subscription sub) {
    subscriptions = [
      for (final s in subscriptions)
        if (s.id == sub.id) sub else s,
    ];
    _save();
    notifyListeners();
  }

  void removeSubscription(String id) {
    subscriptions = subscriptions.where((s) => s.id != id).toList();
    _save();
    notifyListeners();
  }

  void load() {
    final path = storePath;
    if (path == null) return;
    try {
      final file = File(path);
      if (!file.existsSync()) return;
      final json = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
      brightness = json['brightness'] == 'light'
          ? Brightness.light
          : Brightness.dark;
      final name = json['accentName'] as String?;
      if (name != null && HopColors.themeAccents.containsKey(name)) {
        accentName = name;
      }
      subscriptions = ((json['subscriptions'] as List?) ?? const [])
          .map((e) => Subscription.fromJson((e as Map).cast<String, Object?>()))
          .toList();
    } catch (_) {
      // 状态文件损坏不阻断启动，用默认值；不静默删文件。
    }
  }

  void _save() {
    final path = storePath;
    if (path == null) return;
    try {
      final file = File(path);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        jsonEncode({
          'brightness': brightness == Brightness.light ? 'light' : 'dark',
          'accentName': accentName,
          'subscriptions': [for (final s in subscriptions) s.toJson()],
        }),
      );
    } catch (_) {
      // 写失败不崩界面；下次变更再试。
    }
  }
}
