// 统一设计系统 — 配色 / 渐变 / 表面 / 阴影 / 圆角 / 间距
// 目标：鲜明庄重的「革命红 + 鎏金」气质，配柔和呼吸光晕与过渡。
// 说明：品牌主色改为革命红（党旗红 C8161D），深绛用于头图；金色作点缀高光；
//      绿/琥珀保留为学情语义色（掌握达标 / 复习到期），不与品牌混用。
//
// 日/夜模式（D290）：全站颜色统一走 AppColors 的动态取色（getter），
// 由 AppThemeMode.instance.isDark 决定取日间还是夜间一套。任何页面在切换时
// 只要 rebuild（AppThemeMode.watch(context) 或 MaterialApp 层的 ListenableBuilder），
// 所有显式/隐式颜色就一起变——这不是「只给某个页面加夜间色」，而是全站主题。
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../offline/local_store_keys.dart';

/// 全局日/夜模式状态。
///
/// 为什么是全局 ChangeNotifier 而不是跟着某页的 State：
/// 用户要求「所有页面都要跟着变」。页面各自持有 `_night` 会让返回首页后
/// 颜色不一致，而每个页面都去读 SharedPreferences 又太散。
class AppThemeMode extends ChangeNotifier {
  AppThemeMode._();
  static final AppThemeMode instance = AppThemeMode._();

  bool _dark = false;
  bool _loaded = false;

  /// 是否处于夜间模式。
  bool get isDark => _dark;
  bool get isLight => !_dark;

  /// 是否已经尝试从本机读过偏好（避免重复触发 IO）。
  bool get loaded => _loaded;

  /// 订阅模式变化并返回当前是否夜间。
  ///
  /// 放在页面 build 顶部：InheritedNotifier 会把依赖者标脏，页面重建后
  /// `AppColors.*` 的 getter 会取到新一套颜色。没有 [ThemeModeScope] 的
  /// 独立页面（测试直接 pump 单页）仍能读到当前值，不会抛异常。
  static bool watch(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<ThemeModeScope>();
    return scope?.notifier?.isDark ?? instance._dark;
  }

  /// 启动时从本机读一次偏好（幂等）。
  ///
  /// 兼容旧版只有阅读器 `reader_night` 的偏好：新键 `off_ui_mode` 不存在时
  /// 退回读旧键，让老用户升级后直接延续他之前的夜间阅读选择。
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final sp = await SharedPreferences.getInstance();
      final stored = sp.getBool(LocalStoreKeys.uiMode);
      final legacy = sp.getBool(LocalStoreKeys.readerNight);
      final next = stored ?? legacy ?? false;
      if (next != _dark) {
        _dark = next;
        notifyListeners();
      }
    } catch (_) {
      // 读偏好失败不阻断启动：默认日间。
    }
  }

  /// 设置模式；[persist] 为 false 用于测试/由调用方自己写盘（如阅读器要
  /// 同步写旧键 `reader_night` 做兼容）。
  void setDark(bool value, {bool persist = true}) {
    if (_dark == value) {
      if (persist) unawaited(_persist(value));
      return;
    }
    _dark = value;
    notifyListeners();
    if (persist) unawaited(_persist(value));
  }

  void toggle() => setDark(!_dark);

  Future<void> _persist(bool value) async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setBool(LocalStoreKeys.uiMode, value);
    } catch (_) {
      // 写偏好失败不影响本次会话的显示。
    }
  }

  /// 仅供测试：重置为指定模式（不写盘）。
  @visibleForTesting
  void resetForTest({bool dark = false}) {
    _loaded = false;
    _dark = dark;
    notifyListeners();
  }
}

/// 把 [AppThemeMode] 插到 MaterialApp 上方，让所有页面能建立依赖。
class ThemeModeScope extends InheritedNotifier<AppThemeMode> {
  const ThemeModeScope({
    super.key,
    required AppThemeMode mode,
    required super.child,
  }) : super(notifier: mode);
}

class AppColors {
  static bool get _dark => AppThemeMode.instance.isDark;

  /// 对外只读：当前是否夜间模式。
  static bool get isDark => _dark;

  // 主色：革命红（党旗红）
  static Color get brand =>
      _dark ? const Color(0xFFE5484D) : const Color(0xFFC8161D);
  static Color get brandDeep =>
      _dark ? const Color(0xFFF08A86) : const Color(0xFF7A0E13);
  static Color get brandSoft =>
      _dark ? const Color(0xFF3A1E20) : const Color(0xFFFCE6E7);
  // 次强调：鎏金（点缀/高光/等级）
  static Color get gold =>
      _dark ? const Color(0xFFE3B341) : const Color(0xFFD4A017);
  static Color get goldSoft =>
      _dark ? const Color(0xFF3A2E18) : const Color(0xFFFBF1DA);
  // 学情语义色
  static Color get success =>
      _dark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A);
  static Color get warning =>
      _dark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
  static Color get danger =>
      _dark ? const Color(0xFFF87171) : const Color(0xFF991B1B);
  static Color get info =>
      _dark ? const Color(0xFFF87171) : const Color(0xFFB91C1C);
  // 图表/分类辅助色（暗色下提亮，保证深底可读）
  static Color get blue =>
      _dark ? const Color(0xFF60A5FA) : const Color(0xFF1D4ED8);
  static Color get purple =>
      _dark ? const Color(0xFFC084FC) : const Color(0xFF9333EA);
  static Color get orange =>
      _dark ? const Color(0xFFFB923C) : const Color(0xFFEA580C);
  // 深红强调（进度点缀，保留旧名 ink 以兼容既有引用）
  static Color get ink =>
      _dark ? const Color(0xFFE58E88) : const Color(0xFF7A0E13);
  // 中性
  static Color get ink900 =>
      _dark ? const Color(0xFFEFE7E3) : const Color(0xFF1C1412);
  static Color get ink700 =>
      _dark ? const Color(0xFFD5CAC5) : const Color(0xFF3D2F2C);
  static Color get ink500 =>
      _dark ? const Color(0xFFB0A39E) : const Color(0xFF6B5D59);
  static Color get ink400 =>
      _dark ? const Color(0xFF8B7E79) : const Color(0xFF9C8F8B);
  static Color get line =>
      _dark ? const Color(0xFF3A2F2C) : const Color(0xFFEADCD7);
  static Color get surface =>
      _dark ? const Color(0xFF14100F) : const Color(0xFFFBF7F5);

  /// 卡片/输入框/弹层表面（日间纯白，夜间略亮于页面底）。
  static Color get card =>
      _dark ? const Color(0xFF1F1917) : const Color(0xFFFFFFFF);

  /// 次级卡片表面。
  static Color get cardAlt =>
      _dark ? const Color(0xFF241D1B) : const Color(0xFFFBFBFA);

  // 语义浅底 / 描边（提示条、结果条、状态 chip）
  static Color get dangerSoft =>
      _dark ? const Color(0xFF3A1C1C) : const Color(0xFFFEF2F2);
  static Color get dangerLine =>
      _dark ? const Color(0xFF6B2A2A) : const Color(0xFFFECACA);
  static Color get warningSoft =>
      _dark ? const Color(0xFF3A2C16) : const Color(0xFFFFFBEB);
  static Color get warningLine =>
      _dark ? const Color(0xFF5C4A22) : const Color(0xFFFDE68A);
  static Color get successSoft =>
      _dark ? const Color(0xFF173322) : const Color(0xFFF0FDF4);
  static Color get infoSoft =>
      _dark ? const Color(0xFF172B3B) : const Color(0xFFE0F2FE);
  static Color get infoInk =>
      _dark ? const Color(0xFF7DD3FC) : const Color(0xFF0369A1);
  static Color get warmSoft =>
      _dark ? const Color(0xFF2B1D1B) : const Color(0xFFFDF1EF);
  static Color get emptyCell =>
      _dark ? const Color(0xFF2A2220) : const Color(0xFFF1EAE7);
  static Color get hintBg =>
      _dark ? const Color(0xFF2A2220) : const Color(0xFFF1F5F9);

  /// 原文阅读器正文色（日间偏暖黑、夜间暖白；与夜底 #14100F 对比度足够）。
  static Color get readerText =>
      _dark ? const Color(0xFFE6DCD6) : const Color(0xFF241C1A);

  // 品牌线性渐变（主）
  static LinearGradient get brandGradient => LinearGradient(
        colors: _dark
            ? const [Color(0xFFA91C22), Color(0xFF6E1016)]
            : const [Color(0xFFC8161D), Color(0xFF9E1520)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );
  // 头图渐变（党旗红→深绛→暗金微光）
  static LinearGradient get heroGradient => LinearGradient(
        colors: _dark
            ? const [Color(0xFF2A0A0C), Color(0xFF7A0E13), Color(0xFF3F2410)]
            : const [Color(0xFF7A0E13), Color(0xFFC8161D), Color(0xFF9A2B12)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );
  // 柔和背景渐变（暖白→淡粉）
  static LinearGradient get pageGradient => LinearGradient(
        colors: _dark
            ? const [Color(0xFF14100F), Color(0xFF1E1715)]
            : const [Color(0xFFFBF7F5), Color(0xFFF7EDEA)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      );
}

class AppRadius {
  static const card = 16.0;
  static const chip = 10.0;
  static const hero = 22.0;
}

class AppShadows {
  static List<BoxShadow> get soft => [
        BoxShadow(
          color: (AppColors.isDark
                  ? const Color(0xFF000000)
                  : const Color(0xFF0F172A))
              .withValues(alpha: AppColors.isDark ? 0.35 : 0.06),
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
      ];
  static List<BoxShadow> get lift => [
        BoxShadow(
          color: const Color(0xFFC8161D)
              .withValues(alpha: AppColors.isDark ? 0.35 : 0.20),
          blurRadius: 24,
          offset: const Offset(0, 10),
        ),
      ];
}

class AppTheme {
  static ThemeData build() {
    final dark = AppColors.isDark;
    final brightness = dark ? Brightness.dark : Brightness.light;
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.brand,
      brightness: brightness,
      primary: AppColors.brand,
      surface: AppColors.card,
      onSurface: AppColors.ink900,
    );

    // 全局字体：使用随应用打包的 Deng（等线，GB2312 全集）。
    // 不设置则 Flutter Web 会去 fonts.gstatic.com 拉 Roboto/Noto，
    // 国内被墙会导致中文乱码。同时作为 fontFamilyFallback 兜底图标字形。
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: 'Deng',
      fontFamilyFallback: const ['Deng', 'Roboto', 'WarnSym'],
      // 轻量页面切换：用 FadeUpwards 替代默认的 Zoom（后者在 CanvasKit 下对
      // 整页做缩放+淡入合成，开销更大、切换感更重）。统一 220ms，切换更利落。
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: FadeUpwardsPageTransitionsBuilder(),
        },
      ),
    );
    final textTheme = base.textTheme.apply(
      bodyColor: AppColors.ink900,
      displayColor: AppColors.ink900,
    );

    return base.copyWith(
      scaffoldBackgroundColor: AppColors.surface,
      canvasColor: AppColors.surface,
      dialogTheme: DialogThemeData(backgroundColor: AppColors.card),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: AppColors.card,
        modalBackgroundColor: AppColors.card,
      ),
      textTheme: textTheme.copyWith(
        titleLarge: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2),
        titleMedium: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        bodyMedium: textTheme.bodyMedium?.copyWith(height: 1.5),
      ),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        backgroundColor: AppColors.card,
        foregroundColor: AppColors.ink900,
        titleTextStyle: TextStyle(
          color: AppColors.ink900,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          // AppBar 用 titleTextStyle 直接作为标题的 DefaultTextStyle（不与
          // 主题 body 的 Deng 合并），若不显式指定字族，中文标题会回退到
          // Roboto（无 CJK 字形）→ CanvasKit 渲染成「方框 + X」豆腐块。
          fontFamily: 'Deng',
          fontFamilyFallback: const ['Deng', 'Roboto', 'WarnSym'],
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: AppColors.card,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: BorderSide(color: AppColors.line),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.chip)),
        side: BorderSide.none,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          // ButtonStyle.textStyle 会“替换”标签文本样式（不与 labelLarge/Deng 合并），
          // 若不显式带字族，中文标签会回退 Roboto → 豆腐块。
          textStyle: const TextStyle(
              fontWeight: FontWeight.w600,
              fontFamily: 'Deng',
              fontFamilyFallback: ['Deng', 'Roboto', 'WarnSym']),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          side: BorderSide(color: AppColors.line),
          foregroundColor: AppColors.ink700,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: AppColors.brand),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: AppColors.brand),
      dividerTheme: DividerThemeData(color: AppColors.line, thickness: 1, space: 1),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
