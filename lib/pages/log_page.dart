import 'dart:io';

import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../theme/hop_theme.dart';

/// 日志查看页（Logcat）：脱敏展示，绿色导出大按钮为主视觉，
/// 导出路径折叠不占主视觉。
class LogPage extends StatefulWidget {
  const LogPage({super.key, required this.appState, required this.dataDir});

  final AppState appState;

  /// 数据目录，默认导出到其 logs 子文件夹。
  final String dataDir;

  @override
  State<LogPage> createState() => _LogPageState();
}

class _LogPageState extends State<LogPage> {
  late final _folder = TextEditingController(
    text: '${widget.dataDir}${Platform.pathSeparator}logs',
  );
  String _query = '';

  @override
  void dispose() {
    _folder.dispose();
    super.dispose();
  }

  void _snack(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _export() async {
    try {
      final dir = Directory(_folder.text.trim());
      if (dir.path.isEmpty) {
        _snack('先填写导出文件夹');
        return;
      }
      dir.createSync(recursive: true);
      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '')
          .split('.')
          .first;
      final file = File(
        '${dir.path}${Platform.pathSeparator}hopstar-log-$stamp.txt',
      );
      file.writeAsStringSync(widget.appState.exportLogText());
      _snack('脱敏日志已导出：${file.path}');
    } catch (e) {
      _snack('日志导出失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.appState.logLines
        .map(desensitizeLogLine)
        .where((l) => _query.isEmpty || l.contains(_query))
        .toList()
        .reversed
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Logcat')),
      body: Padding(
        padding: const EdgeInsets.all(HopLayout.pagePadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '共 ${widget.appState.logLines.length} 条（保留最近 500 条），'
              '展示与导出均脱敏，不记 SSID。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              decoration: const InputDecoration(
                hintText: '搜索日志',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _query = v.trim()),
            ),
            const SizedBox(height: 12),
            // 绿色导出大按钮为主视觉；导出路径收进折叠区，
            // 不占主视觉（并排审第一轮偏差回改）。
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: HopColors.accent,
                  foregroundColor: HopColors.onAccent,
                ),
                onPressed: _export,
                icon: const Icon(Icons.download_outlined, size: 20),
                label: const Text('导出脱敏日志'),
              ),
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('导出文件夹'),
              subtitle: Text(
                _folder.text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              children: [
                TextField(
                  controller: _folder,
                  decoration: const InputDecoration(labelText: '导出到文件夹'),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: lines.isEmpty
                  ? Center(
                      child: Text(
                        '暂无日志',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    )
                  : ListView.builder(
                      itemCount: lines.length,
                      itemBuilder: (context, i) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: SelectableText(
                          lines[i],
                          style: const TextStyle(
                            fontFamily: 'Consolas',
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
