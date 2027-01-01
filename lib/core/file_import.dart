import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';

/// 文件导入选择器：原生对话框选文件并读文本。
/// 取消返回 null；读失败抛错由调用方提示，不静默。
Future<({String name, String text})?> pickTextFile({
  required String dialogTitle,
  List<String> extensions = const ['txt', 'json', 'yaml', 'yml'],
}) async {
  final picked = await FilePicker.pickFile(
    dialogTitle: dialogTitle,
    type: FileType.custom,
    allowedExtensions: extensions,
  );
  if (picked == null) return null;
  final path = picked.path;
  if (path == null) {
    throw const FormatException('所选文件无本地路径，无法读取');
  }
  final bytes = await File(path).readAsBytes();
  return (name: picked.name, text: utf8.decode(bytes));
}
