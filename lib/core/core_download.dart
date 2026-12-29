import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

import 'core_types.dart';

/// 核心二进制固定版本（Lucika 2026-12-29 已确认）：
/// Xray v26.12.22、sing-box v1.14.10 不跟 v1.14.12。
/// 下载官方发布包后先校验 SHA-256，不符即失败、不静默换源，
/// 与 CI（.github/workflows/build-windows.yml）同一口径。
class PinnedCore {
  const PinnedCore({
    required this.kind,
    required this.version,
    required this.assetName,
    required this.sha256,
  });

  final CoreKind kind;
  final String version;
  final String assetName;
  final String sha256;

  String get downloadUrl => switch (kind) {
    CoreKind.xray =>
      'https://github.com/XTLS/Xray-core/releases/download/$version/$assetName',
    CoreKind.singBox =>
      'https://github.com/SagerNet/sing-box/releases/download/v$version/$assetName',
  };
}

const pinnedCores = [
  PinnedCore(
    kind: CoreKind.xray,
    version: 'v26.12.22',
    assetName: 'Xray-windows-64.zip',
    sha256: '911102b2e68f91e38c44a54081657c25c586a1f4119a809b68e24c2e382a369d',
  ),
  PinnedCore(
    kind: CoreKind.singBox,
    version: '1.14.10',
    assetName: 'sing-box-1.14.10-windows-amd64.zip',
    sha256: 'd7511909646e200c4e37ca518755d9c111d890eb41db7314e88c92c5f8005a77',
  ),
];

/// 校验字节 SHA-256 是否与固定值一致（小写十六进制）。
bool verifySha256(List<int> bytes, String expected) =>
    sha256.convert(bytes).toString() == expected.toLowerCase();

/// 下载并安装一个核心到 [coresDir]：下载 → 校验 → 解压取 exe。
/// 任一步失败抛 [CoreDownloadException] 指明原因，不留半成品 exe。
/// [fetcher] 注入便于测试；默认真实 HTTPS 下载。
Future<File> downloadAndInstallCore(
  PinnedCore pinned, {
  required String coresDir,
  Future<List<int>> Function(Uri url)? fetcher,
}) async {
  final bytes = await (fetcher ?? _fetch)(Uri.parse(pinned.downloadUrl));
  if (!verifySha256(bytes, pinned.sha256)) {
    throw CoreDownloadException(
      '${pinned.kind.label} ${pinned.version} 官方包 SHA-256 校验不符，'
      '已拒绝安装（不静默换源）',
    );
  }
  final archive = ZipDecoder().decodeBytes(bytes);
  final exeName = '${pinned.kind.binaryBaseName}.exe';
  ArchiveFile? exe;
  for (final file in archive.files) {
    if (file.isFile && file.name.split('/').last == exeName) {
      exe = file;
      break;
    }
  }
  if (exe == null) {
    throw CoreDownloadException('${pinned.kind.label} 官方包内未找到 $exeName，未安装');
  }
  final dir = Directory(coresDir)..createSync(recursive: true);
  final target = File('${dir.path}${Platform.pathSeparator}$exeName');
  final tmp = File('${target.path}.tmp');
  tmp.writeAsBytesSync(exe.content as List<int>, flush: true);
  tmp.renameSync(target.path);
  return target;
}

Future<List<int>> _fetch(Uri url) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(url);
    final response = await request.close();
    if (response.statusCode != 200) {
      throw CoreDownloadException('下载失败：HTTP ${response.statusCode} $url');
    }
    final chunks = <int>[];
    await for (final chunk in response) {
      chunks.addAll(chunk);
    }
    return chunks;
  } finally {
    client.close(force: true);
  }
}

class CoreDownloadException implements Exception {
  CoreDownloadException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 已安装核心清单（数据目录 cores/），供设置页展示真实状态。
List<String> installedCoreNames(String coresDir) {
  final dir = Directory(coresDir);
  if (!dir.existsSync()) return const [];
  return dir
      .listSync()
      .whereType<File>()
      .map((f) => f.path.split(Platform.pathSeparator).last)
      .where((n) => n.endsWith('.exe'))
      .toList()
    ..sort();
}

// 保持 json 导入被使用（版本清单导出预留）。
String pinnedCoresJson() => jsonEncode([
  for (final c in pinnedCores)
    {'kind': c.kind.label, 'version': c.version, 'sha256': c.sha256},
]);
