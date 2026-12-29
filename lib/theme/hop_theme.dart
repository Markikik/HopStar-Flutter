import 'package:flutter/material.dart';

/// HopStar 设计系统第一版（深色绿主题）。
///
/// 数值来源：桌面适配方向（1180×760 默认、960×640 最小、左导航 220、
/// 窄时 72、内容最大 1120、边距 28）。主题色、间距、圆角、字号的
/// 设计口径文件待 Lucika 补，补齐后逐项对齐替换本文件常量。
abstract final class HopColors {
  static const background = Color(0xFF0B120E);
  static const surface = Color(0xFF111A14);
  static const card = Color(0xFF16211A);
  static const cardHover = Color(0xFF1C2A21);
  static const border = Color(0xFF223129);
  static const accent = Color(0xFF2ECC71);
  static const accentDim = Color(0xFF1E8A4C);
  static const textPrimary = Color(0xFFE6F2EA);
  static const textMuted = Color(0xFF93A89A);
  static const warning = Color(0xFFE8B93E);
  static const danger = Color(0xFFE5534B);
}

abstract final class HopLayout {
  static const windowDefault = Size(1180, 760);
  static const windowMinimum = Size(960, 640);
  static const navWidth = 220.0;
  static const navWidthNarrow = 72.0;
  static const navNarrowBreakpoint = 900.0;
  static const contentMaxWidth = 1120.0;
  static const pagePadding = 28.0;
  static const cardRadius = 14.0;
}

ThemeData buildHopTheme() {
  const scheme = ColorScheme.dark(
    primary: HopColors.accent,
    onPrimary: Color(0xFF06230F),
    surface: HopColors.surface,
    onSurface: HopColors.textPrimary,
    error: HopColors.danger,
    outline: HopColors.border,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: HopColors.background,
    hoverColor: HopColors.cardHover,
    focusColor: HopColors.accent.withValues(alpha: 0.18),
    splashColor: HopColors.accent.withValues(alpha: 0.12),
    cardTheme: CardThemeData(
      color: HopColors.card,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(HopLayout.cardRadius),
        side: const BorderSide(color: HopColors.border),
      ),
      margin: EdgeInsets.zero,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: HopColors.surface,
      hintStyle: const TextStyle(color: HopColors.textMuted),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: HopColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: HopColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: HopColors.accent, width: 1.6),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: HopColors.surface,
      selectedColor: HopColors.accentDim,
      side: const BorderSide(color: HopColors.border),
      labelStyle: const TextStyle(color: HopColors.textPrimary),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: WidgetStateProperty.all(6),
      radius: const Radius.circular(3),
      thumbColor: WidgetStateProperty.all(
        HopColors.textMuted.withValues(alpha: 0.45),
      ),
    ),
    textTheme: const TextTheme(
      headlineSmall: TextStyle(
        color: HopColors.textPrimary,
        fontWeight: FontWeight.w600,
      ),
      titleMedium: TextStyle(
        color: HopColors.textPrimary,
        fontWeight: FontWeight.w600,
      ),
      bodyMedium: TextStyle(color: HopColors.textPrimary),
      bodySmall: TextStyle(color: HopColors.textMuted),
    ),
  );
}

/// 连接四状态：未连接 / 连接中 / 已连接 / 断链报错。
enum HopConnectionState {
  disconnected('未连接', HopColors.textMuted),
  connecting('连接中', HopColors.warning),
  connected('已连接', HopColors.accent),
  broken('断链报错', HopColors.danger);

  const HopConnectionState(this.label, this.color);
  final String label;
  final Color color;
}
