import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/app_state.dart';
import '../theme/hop_theme.dart';

/// 日志查看页（Logcat）：右上搜索/复制/清空图标组、刷新浮钮、
/// 条目分隔线；绿色「导出日志到下载文件夹」大按钮为主视觉，
/// 导出路径折叠不占主视觉。展示与导出均脱敏。
class LogPage extends StatefulWidget {
  const LogPage({super.key, required this.appState, required this.dataDir});

  final AppState appState;

  /// 数据目录，默认导出到其 logs 子文件夹。
  final String dataDir;

  @override
  State<LogPage> createState() => _LogPageState();
}

class _LogPageState extends State<LogPage> {
  late final _folder = TextEditingController(text: _downloadsDir());
  final _searchFocus = FocusNode();
  String _query = '';
  bool _searchOpen = false;

  String _downloadsDir() {
    final sep = Platform.pathSeparator;
    if (Platform.isWindows) {
      final profile = Platform.environment['USERPROFILE'];
      if (profile != null && profile.isNotEmpty) {
        return '$profile${sep}Downloads';
      }
    } else {
      final home = Platform.environment['HOME'];
      if (home != null && home.isNotEmpty) return '$home${sep}Downloads';
    }
    return '${widget.dataDir}${sep}logs';
  }

  @override
  void dispose() {
    _folder.dispose();
    _searchFocus.dispose();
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

  Future<void> _copy(List<String> lines) async {
    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (mounted) _snack('已复制 ${lines.length} 条脱敏日志');
  }

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空日志？'),
        content: const Text('将清空应用内保留的全部日志，导出文件不受影响。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      widget.appState.clearLogs();
      setState(() => _query = '');
      _snack('日志已清空');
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
      appBar: AppBar(
        title: const Text('Logcat'),
        actions: [
          IconButton(
            tooltip: '搜索日志',
            icon: const Icon(Icons.search),
            onPressed: () {
              setState(() => _searchOpen = !_searchOpen);
              if (_searchOpen) _searchFocus.requestFocus();
            },
          ),
          IconButton(
            tooltip: '复制日志',
            icon: const Icon(Icons.copy_outlined),
            onPressed: lines.isEmpty ? null : () => _copy(lines),
          ),
          IconButton(
            tooltip: '清空日志',
            icon: const Icon(Icons.delete_outline),
            onPressed: widget.appState.logLines.isEmpty ? null : _clear,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: '刷新日志',
        onPressed: () {
          setState(() {});
          _snack('日志已刷新，共 ${widget.appState.logLines.length} 条');
        },
        child: const Icon(Icons.refresh),
      ),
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
            if (_searchOpen) ...[
              const SizedBox(height: 12),
              TextField(
                focusNode: _searchFocus,
                decoration: const InputDecoration(
                  hintText: '搜索日志',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (v) => setState(() => _query = v.trim()),
              ),
            ],
            const SizedBox(height: 12),
            // 绿色导出大按钮为主视觉；导出路径收进折叠区，
            // 不占主视觉（并排审第一轮偏差回改）。
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  foregroundColor: HopColors.onAccent,
                ),
                onPressed: _export,
                icon: const Icon(Icons.download_outlined, size: 20),
                label: const Text('导出日志到下载文件夹'),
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
                  : ListView.separated(
                      itemCount: lines.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, i) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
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
