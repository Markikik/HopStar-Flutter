import 'dart:io';

/// TUN 提权边界（资料包口径：按管理员权限边界设计，不走常驻服务）。
///
/// 设计：主程序普通权限启动，系统代理模式完整可用；只在用户开 TUN
/// 时才请求提权（UAC），不提权时 TUN 入口明确提示需要管理员，
/// 不留假开关。TUN 数据面（核心 TUN 入站 + 路由/DNS）尚未接入，
/// 提权成功后也明确提示未接入，不假装可用【未真机验证】。
abstract interface class ElevationChecker {
  /// 当前进程是否已管理员权限。非 Windows 返回 false。
  Future<bool> isElevated();

  /// 以管理员权限重启自身（UAC 弹窗）。用户取消返回 false。
  Future<bool> relaunchElevated();
}

class WindowsElevationChecker implements ElevationChecker {
  const WindowsElevationChecker();

  @override
  Future<bool> isElevated() async {
    if (!Platform.isWindows) return false;
    // 管理员组 SID S-1-5-32-544 出现在 whoami /groups 且未被 deny-only
    // 标记时视为已提权【未真机验证】。
    final result = await Process.run('whoami', ['/groups']);
    if (result.exitCode != 0) return false;
    final out = result.stdout as String;
    return out.contains('S-1-5-32-544') &&
        !out.contains('Deny only') &&
        !out.contains('仅拒绝');
  }

  @override
  Future<bool> relaunchElevated() async {
    if (!Platform.isWindows) return false;
    final exe = Platform.resolvedExecutable;
    final result = await Process.run('powershell', [
      '-NoProfile',
      '-Command',
      "Start-Process -FilePath '$exe' -Verb RunAs",
    ]);
    return result.exitCode == 0;
  }
}

/// TUN 入口状态判读（纯逻辑，可测）。
enum TunEntryState {
  /// 已提权：可进入 TUN 接入流程（数据面未接入时仍须明示）。
  ready,

  /// 未提权：入口提示需要管理员权限，点开走提权确认。
  needsElevation,

  /// 非 Windows：不支持。
  unsupported,
}

TunEntryState tunEntryState({required bool isWindows, required bool elevated}) {
  if (!isWindows) return TunEntryState.unsupported;
  return elevated ? TunEntryState.ready : TunEntryState.needsElevation;
}
