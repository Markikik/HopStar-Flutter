import 'package:flutter/material.dart';

/// HopStar 设计系统，按 Lucika《HopStar Windows 1比1 资料包》第 2 节口径。
/// 深色为默认；浅色与 5 个主题色已按口径定义，切换入口待设置页实现。
abstract final class HopColors {
  // 深色（默认）
  static const background = Color(0xFF101613);
  static const bottom = Color(0xFF0B0F0D);
  static const surface = Color(0xFF1A211D);
  static const surface2 = Color(0xFF222B26);
  static const surface3 = Color(0xFF2A352F);
  static const textPrimary = Color(0xFFEDF5F0);
  static const textSecondary = Color(0xFF93A69B);
  static const textMuted = Color(0xFF67796E);
  static const divider = Color(0x12FFFFFF); // 白 7%
  static const border = divider;

  static const accent = Color(0xFF2FD68F); // 祖母绿
  static const accentPartner = Color(0xFF1E9F69);
  static const onAccent = Color(0xFF052E1D);
  static const amber = Color(0xFFF2B26B);
  static const red = Color(0xFFFB7D8C);
  static const blue = Color(0xFF6DB3F2);
  static const purple = Color(0xFFB79DF2);
  static const pink = Color(0xFFF28BB4);
  static const warning = amber;
  static const danger = red;

  // 浅色
  static const lightBackground = Color(0xFFF2F6F3);
  static const lightBottom = Color(0xFFDFE7E1);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightSurface2 = Color(0xFFEEF3F0);
  static const lightSurface3 = Color(0xFFE2EAE5);
  static const lightTextPrimary = Color(0xFF16211B);
  static const lightTextSecondary = Color(0xFF5D7065);
  static const lightTextMuted = Color(0xFF8BA096);
  static const lightDivider = Color(0x1414281E); // rgba(20,40,30,.08)
  static const lightAccentText = Color(0xFF0C8A56);

  /// 主题色 5 个，只换强调色系，无动态壁纸取色。
  static const themeAccents = <String, Color>{
    '祖母绿': Color(0xFF2FD68F),
    '蓝': Color(0xFF4AA8F0),
    '紫': Color(0xFFA78BFA),
    '橙': Color(0xFFFB923C),
    '粉': Color(0xFFF472B6),
  };

  /// 协议徽标语义色（底色取 16–18%）。
  static Color protocolColor(String protocol, {Color accentColor = accent}) {
    return switch (protocol.toUpperCase()) {
      'VLESS' || '链式' || 'PROXYCHAIN' => accentColor,
      'VMESS' => purple,
      'TROJAN' => amber,
      'SHADOWSOCKS' || 'SS' => blue,
      'WIREGUARD' => pink,
      'SOCKS' || 'SOCKS5' || 'SOCKS5 落地' => const Color(0xFF5ED1D8),
      'HTTP' => const Color(0xFFA8D65E),
      _ => textSecondary,
    };
  }

  /// 延迟标签底色：<130 强调 15%，130–259 琥珀 16%，≥260/超时红 15%，未测灰底。
  static Color latencyBackground(int? ms, {Color accentColor = accent}) {
    if (ms == null) return textMuted.withValues(alpha: 0.18);
    if (ms < 130) return accentColor.withValues(alpha: 0.15);
    if (ms < 260) return amber.withValues(alpha: 0.16);
    return red.withValues(alpha: 0.15);
  }

  static Color latencyForeground(int? ms, {Color accentColor = accent}) {
    if (ms == null) return textSecondary;
    if (ms < 130) return accentColor;
    if (ms < 260) return amber;
    return red;
  }
}

abstract final class HopLayout {
  static const windowDefault = Size(1180, 760);
  static const windowMinimum = Size(960, 640);
  static const navWidth = 220.0;
  static const navWidthNarrow = 72.0;
  static const navNarrowBreakpoint = 900.0;
  static const contentMaxWidth = 1120.0;
  static const pagePadding = 28.0; // 桌面边距（移动 20）
  static const cardPadding = 16.0;
  static const groupTitleTop = 18.0;
  static const groupTitleBottom = 8.0;
  static const cardGap = 12.0; // 卡间 10–12
  static const tagGap = 8.0;

  // 圆角
  static const radiusIconBlock = 13.0;
  static const radiusInput = 16.0;
  static const radiusStatCard = 22.0;
  static const radiusNodeCard = 24.0;
  static const radiusLargeCard = 28.0; // 大卡行组与弹窗
  static const cardRadius = radiusLargeCard;

  static const flagBlock = 38.0; // 紧凑 32
  static const flagBlockCompact = 32.0;
  static const flagRadius = 12.0;
  static const settingRowMinHeight = 54.0;
  static const settingIconBlock = 32.0;
  static const scrollbarWidth = 8.0;
}

/// 动效时长（资料包口径）。
abstract final class HopMotion {
  static const press = Duration(milliseconds: 150);
  static const color = Duration(milliseconds: 250);
  static const toggle = Duration(milliseconds: 320);
  static const foldArrow = Duration(milliseconds: 350);
  static const expand = Duration(milliseconds: 420);
  static const connectionGlow = Duration(milliseconds: 1100);
}

ThemeData buildHopTheme({
  Brightness brightness = Brightness.dark,
  Color accent = HopColors.accent,
}) {
  final dark = brightness == Brightness.dark;
  final bg = dark ? HopColors.background : HopColors.lightBackground;
  final surface = dark ? HopColors.surface : HopColors.lightSurface;
  final surface2 = dark ? HopColors.surface2 : HopColors.lightSurface2;
  final text = dark ? HopColors.textPrimary : HopColors.lightTextPrimary;
  final secondary = dark
      ? HopColors.textSecondary
      : HopColors.lightTextSecondary;
  final muted = dark ? HopColors.textMuted : HopColors.lightTextMuted;
  final divider = dark ? HopColors.divider : HopColors.lightDivider;

  final scheme = ColorScheme(
    brightness: brightness,
    primary: accent,
    onPrimary: HopColors.onAccent,
    secondary: accent,
    onSecondary: HopColors.onAccent,
    error: HopColors.red,
    onError: HopColors.onAccent,
    surface: surface,
    onSurface: text,
    outline: divider,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: bg,
    // Windows 用 Segoe UI / 微软雅黑 UI 先行（资料包口径）。
    fontFamily: 'Segoe UI',
    fontFamilyFallback: const ['Microsoft YaHei UI', 'Microsoft YaHei'],
    hoverColor: surface2,
    focusColor: accent.withValues(alpha: 0.18),
    splashColor: accent.withValues(alpha: 0.12),
    dividerColor: divider,
    cardTheme: CardThemeData(
      color: surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(HopLayout.radiusLargeCard),
        side: BorderSide(color: divider),
      ),
      margin: EdgeInsets.zero,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      hintStyle: TextStyle(color: muted),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(HopLayout.radiusInput),
        borderSide: BorderSide(color: divider),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(HopLayout.radiusInput),
        borderSide: BorderSide(color: divider),
      ),
      // 焦点强调色 2px 环
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(HopLayout.radiusInput),
        borderSide: BorderSide(color: accent, width: 2),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: surface,
      selectedColor: accent.withValues(alpha: 0.18),
      side: BorderSide(color: divider),
      labelStyle: TextStyle(
        color: text,
        fontFamily: 'Segoe UI',
        fontFamilyFallback: const ['Microsoft YaHei UI', 'Microsoft YaHei'],
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: WidgetStateProperty.all(HopLayout.scrollbarWidth),
      radius: const Radius.circular(4),
      thumbColor: WidgetStateProperty.all(muted.withValues(alpha: 0.45)),
    ),
    textTheme: TextTheme(
      // 大标题 28 ExtraBold，副标题 13 SemiBold，分组标题 13 ExtraBold，
      // 设置行 15 / 副文 11.5。
      headlineMedium: TextStyle(
        color: text,
        fontSize: 28,
        fontWeight: FontWeight.w800,
      ),
      titleSmall: TextStyle(
        color: secondary,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
      labelLarge: TextStyle(
        color: text,
        fontSize: 13,
        fontWeight: FontWeight.w800,
      ),
      bodyLarge: TextStyle(color: text, fontSize: 15),
      bodyMedium: TextStyle(color: text, fontSize: 14),
      bodySmall: TextStyle(color: secondary, fontSize: 11.5),
    ),
  );
}

/// 玻璃卡装饰：纵向渐变 + 边框 + 顶部高光（深色口径，浅色近似）。
BoxDecoration glassCardDecoration(
  BuildContext context, {
  double radius = HopLayout.radiusLargeCard,
}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: dark
          ? [
              Colors.white.withValues(alpha: 0.13),
              HopColors.surface.withValues(alpha: 0.72),
              HopColors.surface2.withValues(alpha: 0.55),
            ]
          : [
              Colors.white.withValues(alpha: 0.9),
              HopColors.lightSurface.withValues(alpha: 0.85),
              HopColors.lightSurface2.withValues(alpha: 0.7),
            ],
    ),
    border: Border.all(
      color: dark
          ? Colors.white.withValues(alpha: 0.16)
          : HopColors.lightDivider,
    ),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.30),
        blurRadius: 10,
        offset: const Offset(0, 4),
      ),
    ],
  );
}

/// 连接四状态：未连接弱文字 / 连接中琥珀 / 已连接强调色 / 断链红。
enum HopConnectionState {
  disconnected('未连接', HopColors.textMuted),
  connecting('连接中', HopColors.amber),
  connected('已连接', HopColors.accent),
  broken('断链', HopColors.red);

  const HopConnectionState(this.label, this.color);
  final String label;
  final Color color;
}
