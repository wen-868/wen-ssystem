/// ZXForm Engine — 主题中心令牌（对齐 H5 主题中心 src/theme/index.ts + src/uni.scss）
///
/// 所有视觉值走令牌，端侧只换令牌不改组件；字号七档：
/// micro 11 / caption 13 / body 15 / subtitle 17 / title 19 / headline 22 / display 26
/// Dart 2.17 兼容。

import 'package:material_ui/material_ui.dart';

class ZxColors {
  // ── 主色（H5 $uni-color-primary / hover / active / soft）
  static const primary = Color(0xFF2563EB);
  static const primaryHover = Color(0xFF3B76F0);
  static const primaryActive = Color(0xFF1D4ED8);
  static const primarySoft = Color(0x1F2563EB); // rgba(37,99,235,.12)
  static const primaryLight = Color(0xFFE8F0FE);

  // ── 语义色（H5 $uni-color-success / warning / error）
  static const success = Color(0xFF3A9D5C);
  static const successSoft = Color(0x1F3A9D5C); // rgba(58,157,92,.12)
  static const warning = Color(0xFFC8803A);
  static const warningSoft = Color(0x1FC8803A); // rgba(200,128,58,.12)
  static const danger = Color(0xFFC45050);
  static const dangerSoft = Color(0x1FC45050); // rgba(196,80,80,.12)
  static const draftOrange = Color(0xFFEA580C); // H5 $zx-badge-draft-strong
  static const green600 = Color(0xFF16A34A); // H5 $zx-green-600（开关开启态）
  static const primary250 = Color(0x402563EB); // rgba(37,99,235,.25)（chip 选中描边）
  static const primary600 = Color(0x992563EB); // rgba(37,99,235,.60)

  // ── 文字（H5 $uni-text-color 系列）
  static const textPrimary = Color(0xFF171717);
  static const textSecondary = Color(0xFF525252);
  static const textHint = Color(0xFFA3A3A3);

  // ── 边框 / 背景（H5 灰阶）
  static const border = Color(0xFFE5E5E5);
  static const borderLight = Color(0xFFF0F0F0);
  static const background = Color(0xFFF5F5F7);
  static const surface = Colors.white;

  /// H5 全局 `uni-page-body` 底布 `--zx-page-backdrop` 叠在白底上的等效实色。
  /// 全站页面根底布统一消费该令牌；如需换肤只在主题中心改这一处。
  static const pageBackground = Colors.white;
  static const headerBackground = Colors.white;
  static const headerBorder = Color(0x0F000000); // rgba(0,0,0,.06)
  static const headerTitle = Color(0xFF1A1A1A);

  // ── 语义底（H5 $uni-color-purple-soft / $zx-success-chip-bg）
  static const aiTint = Color(0x1F722ED1); // rgba(114,46,209,.12)
  static const humanTint = Color(0x143A9D5C); // rgba(58,157,92,.08)

  // ── 11 级灰阶（H5 $uni-gray-0..900）
  static const gray0 = Color(0xFFFFFFFF);
  static const gray50 = Color(0xFFF8F8F8);
  static const gray100 = Color(0xFFF0F0F0);
  static const gray200 = Color(0xFFE5E5E5);
  static const gray300 = Color(0xFFD4D4D4);
  static const gray400 = Color(0xFFA3A3A3);
  static const gray500 = Color(0xFF737373);
  static const gray600 = Color(0xFF525252);
  static const gray700 = Color(0xFF404040);
  static const gray800 = Color(0xFF262626);
  static const gray900 = Color(0xFF171717);

  // ── 卡片描边（H5 $zx-black-30 / $zx-card-border）
  static const cardBorder = Color(0x08000000); // rgba(0,0,0,.03)
  static const black04 = Color(0x0A000000); // rgba(0,0,0,.04)
  static const black06 = Color(0x0F000000); // rgba(0,0,0,.06)
  static const black45 = Color(0x73000000); // rgba(0,0,0,.45) 弹层遮罩
}

class ZxSpacing {
  /// rpx→px（750 设计稿 / 375 基准）：8rpx=4px
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 10;
  static const double base = 12;
  static const double lg = 16;
  static const double xl = 24;
}

class ZxRadius {
  static const double xs = 8; // 16rpx
  static const double sm = 12; // 24rpx
  static const double md = 16; // 32rpx
  static const double lg = 20; // 40rpx
  static const double xl = 24; // 48rpx
  static const double card = 15; // 30rpx（H5 $zx-card-radius）
  static const double button = 22; // 44rpx（H5 $zx-button-radius）
  static const double input = 20; // 40rpx（H5 $zx-input-radius）
  static const double fieldInput = 12; // 24rpx（H5 .fr-inp 圆角）
}

class ZxText {
  static const TextStyle display = TextStyle(
    fontSize: 26,
    fontWeight: FontWeight.w600,
    color: ZxColors.textPrimary,
  );
  static const TextStyle headline = TextStyle(
    fontSize: 22,
    fontWeight: FontWeight.w700,
    color: ZxColors.textPrimary,
  );
  static const TextStyle title = TextStyle(
    fontSize: 19,
    fontWeight: FontWeight.w600,
    color: ZxColors.textPrimary,
  );
  static const TextStyle subtitle = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w600,
    color: ZxColors.textPrimary,
  );
  static const TextStyle section = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w600,
    color: ZxColors.textPrimary,
  );
  static const TextStyle body = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w400,
    color: ZxColors.textPrimary,
  );
  static const TextStyle label = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w400,
    color: ZxColors.textSecondary,
  );
  static const TextStyle caption = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w400,
    color: ZxColors.textHint,
  );
  static const TextStyle micro = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w400,
    color: ZxColors.textHint,
  );
  static const TextStyle amount = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w600,
    color: ZxColors.textPrimary,
  );

  /// 全站通栏页头标题（H5 page-header：17px / 600 / #1A1A1A / 1.25）
  static const TextStyle headerTitle = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w600,
    color: ZxColors.headerTitle,
    height: 1.25,
    letterSpacing: 0,
  );

  /// 标准卡片标题（H5 卡片标题档位）
  static const TextStyle cardTitle = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w600,
    color: ZxColors.textPrimary,
    letterSpacing: -0.2,
  );
  static const TextStyle cardValue = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w600,
    color: ZxColors.textPrimary,
  );
}

/// 全局动效令牌（对齐 H5 src/motion/tokens.ts）
class ZxMotion {
  static const int micro = 120;
  static const int tiny = 160;
  static const int blink = 80;
  static const int fast = 150;
  static const int base = 200;
  static const int fade = 180;
  static const int enter = 280;
  static const int leave = 180;
  static const int slow = 320;
  static const int dismiss = 250;
  static const int stagger = 30;
  static const int switchDuration = 280;
  static const int drawer = 400;
  static const int number = 600;
  static const int hold = 600;
  static const int saveHold = 700;
  static const int sweep = 700;
  static const int guide = 1500;
  static const int snackbar = 1600;
  static const int flash = 2200;
  static const int orbit = 3000;
  static const int shimmer = 1200;
  static const int autoPop = 1200;
  static const int splashTotal = 5424;
  static const int brandBreath = 4000;
  static const int brandShine = 2400;
  static const int loginEntry = 900;
  static const int loginMorph = 860;
  static const int loginReveal = 640;
  static const int loginSuccessHold = 500;
  static const int pageRoute = 280;
  static const int scroll = 220;
  static const int panel = 260;
  static const int modal = 240;
  static const int toast = 1800;
  static const int typing = 1200;
  static const int spinner = 800;
  static const int skeletonSettle = 180;
  static const int searchDebounce = 300;
  static const int aiRing = 2600;
  static const int chartPulse = 2500;
  static const int progress = 800;

  static const Cubic easeOut = Cubic(0.215, 0.61, 0.355, 1.0);
  static const Cubic easeIn = Cubic(0.55, 0.06, 0.68, 0.19);
  static const Cubic easeEnter = Cubic(0.22, 0.61, 0.36, 1.0);
  static const Cubic easeStroke = Cubic(0.45, 0.05, 0.55, 0.95);
  static const Cubic easeInOut = Cubic(0.645, 0.045, 0.355, 1.0);
  static const Cubic easeCss = Cubic(0.25, 0.10, 0.25, 1.0);
  static const Cubic easePage = Cubic(0.32, 0.72, 0.0, 1.0);
  static const Cubic easeSpring = Cubic(0.34, 1.56, 0.64, 1.0);
  static const Cubic easeSpringSoft = Cubic(0.22, 1.0, 0.36, 1.0);
  static const Cubic easeExpo = Cubic(0.16, 1.0, 0.30, 1.0);

  // 按钮 / 导航 / 卡片 / chip 按压缩放统一令牌
  static const double pressButton = 0.97;
  static const double pressNav = 0.88;
  static const double pressCard = 0.985;
  static const double pressChip = 0.96;
  static const double pressIcon = 0.90;
  static const double pressListItem = 0.99;
  static const double pressIconStrong = 0.92;
  static const double pressCompact = 0.94;
  static const double pressSubtle = 0.95;
  static const double pressSoft = 0.98;
}

/// 页头 + 页面底布令牌（全站页面统一消费；可经 [ZxThemeCenter] 运行时替换）。
@immutable
class ZxPageChromeTheme {
  final Color pageBackground;
  final Color headerBackground;
  final Color headerBorderColor;
  final double headerBorderWidth;
  final double headerHeight;
  final double headerHorizontalPadding;
  final double headerLeadingInset;
  final double headerTrailingInset;
  final double backHitSize;
  final double backIconSize;
  final double titleWidthFactor;
  final Color navigationBackground;
  final Color navigationBorderColor;
  final double navigationBorderWidth;
  final double navigationMarginHorizontal;
  final double navigationMarginBottom;
  final double navigationPaddingVertical;
  final double navigationContentHeight;
  final double navigationRadius;
  final List<BoxShadow> navigationShadow;

  const ZxPageChromeTheme({
    required this.pageBackground,
    required this.headerBackground,
    required this.headerBorderColor,
    required this.headerBorderWidth,
    required this.headerHeight,
    required this.headerHorizontalPadding,
    required this.headerLeadingInset,
    required this.headerTrailingInset,
    required this.backHitSize,
    required this.backIconSize,
    required this.titleWidthFactor,
    required this.navigationBackground,
    required this.navigationBorderColor,
    required this.navigationBorderWidth,
    required this.navigationMarginHorizontal,
    required this.navigationMarginBottom,
    required this.navigationPaddingVertical,
    required this.navigationContentHeight,
    required this.navigationRadius,
    required this.navigationShadow,
  });

  static const light = ZxPageChromeTheme(
    pageBackground: ZxColors.pageBackground,
    headerBackground: ZxColors.headerBackground,
    headerBorderColor: ZxColors.headerBorder,
    headerBorderWidth: 0.52, // 1rpx @390
    headerHeight: 45.76, // 88rpx @390
    headerHorizontalPadding: 16.64, // 32rpx @390
    headerLeadingInset: 2.08, // 返回键 -28rpx 后视觉起点
    headerTrailingInset: 16.64, // H5 page-header 右侧 32rpx 内边距
    backHitSize: 45.76,
    backIconSize: 18.72, // 36rpx @390
    titleWidthFactor: 0.5, // H5 标题恒占整栏一半、绝对居中
    // 悬浮底栏：不透明胶囊；不使用透明/毛玻璃，避免滚动时透出内容。
    navigationBackground: ZxColors.surface,
    navigationBorderColor: Color(0x0D000000),
    navigationBorderWidth: 1.04,
    navigationMarginHorizontal: 12.48,
    navigationMarginBottom: 10.4,
    navigationPaddingVertical: 3.12,
    navigationContentHeight: 58.24,
    navigationRadius: 24.96,
    navigationShadow: <BoxShadow>[
      BoxShadow(
        color: Color(0x24000000),
        blurRadius: 12.48,
        offset: Offset(0, 4.16),
      ),
    ],
  );

  ZxPageChromeTheme copyWith({
    Color? pageBackground,
    Color? headerBackground,
    Color? headerBorderColor,
    double? headerBorderWidth,
    double? headerHeight,
    double? headerHorizontalPadding,
    double? headerLeadingInset,
    double? headerTrailingInset,
    double? backHitSize,
    double? backIconSize,
    double? titleWidthFactor,
    Color? navigationBackground,
    Color? navigationBorderColor,
    double? navigationBorderWidth,
    double? navigationMarginHorizontal,
    double? navigationMarginBottom,
    double? navigationPaddingVertical,
    double? navigationContentHeight,
    double? navigationRadius,
    List<BoxShadow>? navigationShadow,
  }) {
    return ZxPageChromeTheme(
      pageBackground: pageBackground ?? this.pageBackground,
      headerBackground: headerBackground ?? this.headerBackground,
      headerBorderColor: headerBorderColor ?? this.headerBorderColor,
      headerBorderWidth: headerBorderWidth ?? this.headerBorderWidth,
      headerHeight: headerHeight ?? this.headerHeight,
      headerHorizontalPadding:
          headerHorizontalPadding ?? this.headerHorizontalPadding,
      headerLeadingInset: headerLeadingInset ?? this.headerLeadingInset,
      headerTrailingInset: headerTrailingInset ?? this.headerTrailingInset,
      backHitSize: backHitSize ?? this.backHitSize,
      backIconSize: backIconSize ?? this.backIconSize,
      titleWidthFactor: titleWidthFactor ?? this.titleWidthFactor,
      navigationBackground: navigationBackground ?? this.navigationBackground,
      navigationBorderColor:
          navigationBorderColor ?? this.navigationBorderColor,
      navigationBorderWidth:
          navigationBorderWidth ?? this.navigationBorderWidth,
      navigationMarginHorizontal:
          navigationMarginHorizontal ?? this.navigationMarginHorizontal,
      navigationMarginBottom:
          navigationMarginBottom ?? this.navigationMarginBottom,
      navigationPaddingVertical:
          navigationPaddingVertical ?? this.navigationPaddingVertical,
      navigationContentHeight:
          navigationContentHeight ?? this.navigationContentHeight,
      navigationRadius: navigationRadius ?? this.navigationRadius,
      navigationShadow: navigationShadow ?? this.navigationShadow,
    );
  }
}

/// 标准卡片令牌：背景 / 描边 / 圆角 / 内边距 / 阴影（页面不再各写一套）。
@immutable
class ZxCardThemeTokens {
  final Color background;
  final Color borderColor;
  final double borderWidth;
  final double radius;
  final double compactRadius;
  final double tightRadius;
  final double featureRadius;
  final double formRadius;
  final double heroRadius;
  final double padding;
  final double sectionGap;
  final double pageGutter;
  final List<BoxShadow> shadow;
  final List<BoxShadow> raisedShadow;
  final List<BoxShadow> compactShadow;
  final List<BoxShadow> homeShadow;
  final List<BoxShadow> homeDataShadow;
  final Color homeDataBackground;
  final Color homeDataBorderColor;
  final Color homeSectionBorderColor;
  final double homeRadius;
  final double homePadding;

  const ZxCardThemeTokens({
    required this.background,
    required this.borderColor,
    required this.borderWidth,
    required this.radius,
    required this.compactRadius,
    required this.tightRadius,
    required this.featureRadius,
    required this.formRadius,
    required this.heroRadius,
    required this.padding,
    required this.sectionGap,
    required this.pageGutter,
    required this.shadow,
    required this.raisedShadow,
    required this.compactShadow,
    required this.homeShadow,
    required this.homeDataShadow,
    required this.homeDataBackground,
    required this.homeDataBorderColor,
    required this.homeSectionBorderColor,
    required this.homeRadius,
    required this.homePadding,
  });

  static const light = ZxCardThemeTokens(
    background: ZxColors.surface,
    borderColor: ZxColors.cardBorder,
    borderWidth: 0.57,
    radius: 16.64,
    compactRadius: 12.48,
    tightRadius: 8.32,
    featureRadius: 20.8,
    formRadius: 16,
    heroRadius: 24.96,
    padding: 16.64,
    sectionGap: 12.48,
    pageGutter: 14.56,
    shadow: <BoxShadow>[
      BoxShadow(
        color: Color(0x12000000),
        blurRadius: 8.32,
        offset: Offset(0, 2.08),
      ),
      BoxShadow(
        color: Color(0x0D000000),
        blurRadius: 4.16,
        offset: Offset(0, 1.04),
      ),
    ],
    raisedShadow: <BoxShadow>[
      BoxShadow(
        color: Color(0x0A000000),
        blurRadius: 12.48,
        offset: Offset(0, 4.16),
      ),
      BoxShadow(
        color: Color(0x08000000),
        blurRadius: 3.12,
        offset: Offset(0, 1.04),
      ),
    ],
    compactShadow: <BoxShadow>[
      BoxShadow(
        color: Color(0x08000000),
        blurRadius: 5.2,
        offset: Offset(0, 1.04),
      ),
    ],
    homeShadow: <BoxShadow>[
      BoxShadow(
        color: Color(0x0D0F172A),
        blurRadius: 10.4,
        offset: Offset(0, 3.12),
      ),
      BoxShadow(
        color: Color(0x060F172A),
        blurRadius: 2.08,
        offset: Offset(0, 0.52),
      ),
    ],
    homeDataShadow: <BoxShadow>[
      BoxShadow(
        color: Color(0x0F2563EB),
        blurRadius: 16.64,
        offset: Offset(0, 4.16),
      ),
      BoxShadow(
        color: Color(0x0A000000),
        blurRadius: 3.12,
        offset: Offset(0, 1.04),
      ),
    ],
    homeDataBackground: Color(0xFFF0F5FF),
    homeDataBorderColor: Color(0x142563EB),
    homeSectionBorderColor: Color(0x090F172A),
    homeRadius: 15,
    homePadding: 16,
  );

  ZxCardThemeTokens copyWith({
    Color? background,
    Color? borderColor,
    double? borderWidth,
    double? radius,
    double? compactRadius,
    double? tightRadius,
    double? featureRadius,
    double? formRadius,
    double? heroRadius,
    double? padding,
    double? sectionGap,
    double? pageGutter,
    List<BoxShadow>? shadow,
    List<BoxShadow>? raisedShadow,
    List<BoxShadow>? compactShadow,
    List<BoxShadow>? homeShadow,
    List<BoxShadow>? homeDataShadow,
    Color? homeDataBackground,
    Color? homeDataBorderColor,
    Color? homeSectionBorderColor,
    double? homeRadius,
    double? homePadding,
  }) {
    return ZxCardThemeTokens(
      background: background ?? this.background,
      borderColor: borderColor ?? this.borderColor,
      borderWidth: borderWidth ?? this.borderWidth,
      radius: radius ?? this.radius,
      compactRadius: compactRadius ?? this.compactRadius,
      tightRadius: tightRadius ?? this.tightRadius,
      featureRadius: featureRadius ?? this.featureRadius,
      formRadius: formRadius ?? this.formRadius,
      heroRadius: heroRadius ?? this.heroRadius,
      padding: padding ?? this.padding,
      sectionGap: sectionGap ?? this.sectionGap,
      pageGutter: pageGutter ?? this.pageGutter,
      shadow: shadow ?? this.shadow,
      raisedShadow: raisedShadow ?? this.raisedShadow,
      compactShadow: compactShadow ?? this.compactShadow,
      homeShadow: homeShadow ?? this.homeShadow,
      homeDataShadow: homeDataShadow ?? this.homeDataShadow,
      homeDataBackground: homeDataBackground ?? this.homeDataBackground,
      homeDataBorderColor: homeDataBorderColor ?? this.homeDataBorderColor,
      homeSectionBorderColor:
          homeSectionBorderColor ?? this.homeSectionBorderColor,
      homeRadius: homeRadius ?? this.homeRadius,
      homePadding: homePadding ?? this.homePadding,
    );
  }
}

/// 字号与字重令牌（7 档 + 页头/卡片语义样式）。
@immutable
class ZxTypographyTokens {
  /// 全局文字缩放系数：主题中心一处调整，全部页面正文/标题同步缩放。
  final double textScale;
  final TextStyle display;
  final TextStyle headline;
  final TextStyle title;
  final TextStyle subtitle;
  final TextStyle section;
  final TextStyle body;
  final TextStyle label;
  final TextStyle caption;
  final TextStyle micro;
  final TextStyle amount;
  final TextStyle headerTitle;
  final TextStyle cardTitle;
  final TextStyle cardValue;

  const ZxTypographyTokens({
    this.textScale = 1.0,
    required this.display,
    required this.headline,
    required this.title,
    required this.subtitle,
    required this.section,
    required this.body,
    required this.label,
    required this.caption,
    required this.micro,
    required this.amount,
    required this.headerTitle,
    required this.cardTitle,
    required this.cardValue,
  });

  static const light = ZxTypographyTokens(
    textScale: 1.0,
    display: ZxText.display,
    headline: ZxText.headline,
    title: ZxText.title,
    subtitle: ZxText.subtitle,
    section: ZxText.section,
    body: ZxText.body,
    label: ZxText.label,
    caption: ZxText.caption,
    micro: ZxText.micro,
    amount: ZxText.amount,
    headerTitle: ZxText.headerTitle,
    cardTitle: ZxText.cardTitle,
    cardValue: ZxText.cardValue,
  );

  ZxTypographyTokens copyWith({
    double? textScale,
    TextStyle? display,
    TextStyle? headline,
    TextStyle? title,
    TextStyle? subtitle,
    TextStyle? section,
    TextStyle? body,
    TextStyle? label,
    TextStyle? caption,
    TextStyle? micro,
    TextStyle? amount,
    TextStyle? headerTitle,
    TextStyle? cardTitle,
    TextStyle? cardValue,
  }) {
    return ZxTypographyTokens(
      textScale: textScale ?? this.textScale,
      display: display ?? this.display,
      headline: headline ?? this.headline,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      section: section ?? this.section,
      body: body ?? this.body,
      label: label ?? this.label,
      caption: caption ?? this.caption,
      micro: micro ?? this.micro,
      amount: amount ?? this.amount,
      headerTitle: headerTitle ?? this.headerTitle,
      cardTitle: cardTitle ?? this.cardTitle,
      cardValue: cardValue ?? this.cardValue,
    );
  }
}

/// 间距 / 圆角令牌。
@immutable
class ZxSpacingTokens {
  final double xs;
  final double sm;
  final double md;
  final double base;
  final double lg;
  final double xl;
  final double pageGutter;
  final double cardGap;
  final double sectionGap;
  final double controlGap;
  final double inputRadius;
  final double panelRadius;
  final double sheetRadius;
  final double menuRadius;
  final double compactControlRadius;
  final double buttonRadius;
  final double pillRadius;
  final double chipHorizontalPadding;
  final double chipVerticalPadding;
  final double chipHeight;
  final double chipFontSize;

  const ZxSpacingTokens({
    required this.xs,
    required this.sm,
    required this.md,
    required this.base,
    required this.lg,
    required this.xl,
    required this.pageGutter,
    required this.cardGap,
    required this.sectionGap,
    required this.controlGap,
    required this.inputRadius,
    required this.panelRadius,
    required this.sheetRadius,
    required this.menuRadius,
    required this.compactControlRadius,
    required this.buttonRadius,
    required this.pillRadius,
    required this.chipHorizontalPadding,
    required this.chipVerticalPadding,
    required this.chipHeight,
    required this.chipFontSize,
  });

  static const light = ZxSpacingTokens(
    xs: ZxSpacing.xs,
    sm: ZxSpacing.sm,
    md: ZxSpacing.md,
    base: ZxSpacing.base,
    lg: ZxSpacing.lg,
    xl: ZxSpacing.xl,
    pageGutter: 16.64,
    cardGap: 12.48,
    sectionGap: 8.32,
    controlGap: 6.24,
    inputRadius: 12.48,
    panelRadius: 16.64,
    sheetRadius: 20.8,
    menuRadius: 10.4,
    compactControlRadius: 8.32,
    buttonRadius: 22,
    pillRadius: 999,
    chipHorizontalPadding: 9.36,
    chipVerticalPadding: 4.16,
    chipHeight: 33.28,
    chipFontSize: 13.52,
  );

  ZxSpacingTokens copyWith({
    double? xs,
    double? sm,
    double? md,
    double? base,
    double? lg,
    double? xl,
    double? pageGutter,
    double? cardGap,
    double? sectionGap,
    double? controlGap,
    double? inputRadius,
    double? panelRadius,
    double? sheetRadius,
    double? menuRadius,
    double? compactControlRadius,
    double? buttonRadius,
    double? pillRadius,
    double? chipHorizontalPadding,
    double? chipVerticalPadding,
    double? chipHeight,
    double? chipFontSize,
  }) {
    return ZxSpacingTokens(
      xs: xs ?? this.xs,
      sm: sm ?? this.sm,
      md: md ?? this.md,
      base: base ?? this.base,
      lg: lg ?? this.lg,
      xl: xl ?? this.xl,
      pageGutter: pageGutter ?? this.pageGutter,
      cardGap: cardGap ?? this.cardGap,
      sectionGap: sectionGap ?? this.sectionGap,
      controlGap: controlGap ?? this.controlGap,
      inputRadius: inputRadius ?? this.inputRadius,
      panelRadius: panelRadius ?? this.panelRadius,
      sheetRadius: sheetRadius ?? this.sheetRadius,
      menuRadius: menuRadius ?? this.menuRadius,
      compactControlRadius: compactControlRadius ?? this.compactControlRadius,
      buttonRadius: buttonRadius ?? this.buttonRadius,
      pillRadius: pillRadius ?? this.pillRadius,
      chipHorizontalPadding:
          chipHorizontalPadding ?? this.chipHorizontalPadding,
      chipVerticalPadding: chipVerticalPadding ?? this.chipVerticalPadding,
      chipHeight: chipHeight ?? this.chipHeight,
      chipFontSize: chipFontSize ?? this.chipFontSize,
    );
  }
}

/// 语义表面令牌：卡片之外的弹层、底栏、输入/控件底、开关与遮罩。
///
/// 页面不得再直接用 [Colors.white] / [ZxColors.surface] 表示“表面”；
/// 白字、白图标等前景色不在此列。
@immutable
class ZxSurfaceThemeTokens {
  final Color sheetBackground;
  final Color popoverBackground;
  final Color barBackground;
  final Color floatingBarBackground;
  final Color controlBackground;
  final Color fieldBackground;
  final Color fieldMutedBackground;
  final Color fieldStrongBackground;
  final Color knobBackground;
  final Color trackBackground;
  final Color scrim;
  final Color scrimStrong;
  final List<BoxShadow> popoverShadow;
  final List<BoxShadow> controlShadow;

  const ZxSurfaceThemeTokens({
    required this.sheetBackground,
    required this.popoverBackground,
    required this.barBackground,
    required this.floatingBarBackground,
    required this.controlBackground,
    required this.fieldBackground,
    required this.fieldMutedBackground,
    required this.fieldStrongBackground,
    required this.knobBackground,
    required this.trackBackground,
    required this.scrim,
    required this.scrimStrong,
    required this.popoverShadow,
    required this.controlShadow,
  });

  static const light = ZxSurfaceThemeTokens(
    sheetBackground: ZxColors.surface,
    popoverBackground: ZxColors.surface,
    barBackground: ZxColors.surface,
    floatingBarBackground: Color(0xEBFFFFFF),
    controlBackground: ZxColors.surface,
    fieldBackground: ZxColors.background,
    fieldMutedBackground: ZxColors.gray50,
    fieldStrongBackground: ZxColors.gray100,
    knobBackground: ZxColors.surface,
    trackBackground: ZxColors.gray100,
    scrim: ZxColors.black45,
    scrimStrong: Color(0x2E0F172A),
    popoverShadow: <BoxShadow>[
      BoxShadow(
        color: Color(0x26000000),
        blurRadius: 16.64,
        offset: Offset(0, 6.24),
      ),
    ],
    controlShadow: <BoxShadow>[
      BoxShadow(
        color: Color(0x26000000),
        blurRadius: 3.12,
        offset: Offset(0, 1.04),
      ),
    ],
  );

  ZxSurfaceThemeTokens copyWith({
    Color? sheetBackground,
    Color? popoverBackground,
    Color? barBackground,
    Color? floatingBarBackground,
    Color? controlBackground,
    Color? fieldBackground,
    Color? fieldMutedBackground,
    Color? fieldStrongBackground,
    Color? knobBackground,
    Color? trackBackground,
    Color? scrim,
    Color? scrimStrong,
    List<BoxShadow>? popoverShadow,
    List<BoxShadow>? controlShadow,
  }) {
    return ZxSurfaceThemeTokens(
      sheetBackground: sheetBackground ?? this.sheetBackground,
      popoverBackground: popoverBackground ?? this.popoverBackground,
      barBackground: barBackground ?? this.barBackground,
      floatingBarBackground:
          floatingBarBackground ?? this.floatingBarBackground,
      controlBackground: controlBackground ?? this.controlBackground,
      fieldBackground: fieldBackground ?? this.fieldBackground,
      fieldMutedBackground: fieldMutedBackground ?? this.fieldMutedBackground,
      fieldStrongBackground:
          fieldStrongBackground ?? this.fieldStrongBackground,
      knobBackground: knobBackground ?? this.knobBackground,
      trackBackground: trackBackground ?? this.trackBackground,
      scrim: scrim ?? this.scrim,
      scrimStrong: scrimStrong ?? this.scrimStrong,
      popoverShadow: popoverShadow ?? this.popoverShadow,
      controlShadow: controlShadow ?? this.controlShadow,
    );
  }
}

/// 动效 / 交互 / 过渡令牌（时长、曲线、按压比例、骨架屏、页面转场）。
@immutable
class ZxMotionTokens {
  final Duration micro;
  final Duration tiny;
  final Duration blink;
  final Duration fast;
  final Duration fade;
  final Duration base;
  final Duration enter;
  final Duration leave;
  final Duration slow;
  final Duration dismiss;
  final Duration stagger;
  final Duration switchDuration;
  final Duration drawer;
  final Duration number;
  final Duration hold;
  final Duration saveHold;
  final Duration sweep;
  final Duration guide;
  final Duration snackbar;
  final Duration flash;
  final Duration orbit;
  final Duration pageRoute;
  final Duration scroll;
  final Duration panel;
  final Duration modal;
  final Duration toast;
  final Duration shimmer;
  final Duration autoPop;
  final Duration splashTotal;
  final Duration brandBreath;
  final Duration brandShine;
  final Duration loginEntry;
  final Duration loginMorph;
  final Duration loginReveal;
  final Duration loginSuccessHold;
  final Duration typing;
  final Duration spinner;
  final Duration skeletonSettle;
  final Duration searchDebounce;
  final Duration aiRing;
  final Duration chartPulse;
  final Duration progress;
  final Curve easeOut;
  final Curve easeIn;
  final Curve easeEnter;
  final Curve easeStroke;
  final Curve easeInOut;
  final Curve easeCss;
  final Curve easePage;
  final Curve easeSpring;
  final Curve easeSpringSoft;
  final Curve easeExpo;
  final double pressButton;
  final double pressNav;
  final double pressCard;
  final double pressChip;
  final double pressIcon;
  final double pressListItem;
  final double pressIconStrong;
  final double pressCompact;
  final double pressSubtle;
  final double pressSoft;

  const ZxMotionTokens({
    required this.micro,
    required this.tiny,
    required this.blink,
    required this.fast,
    required this.fade,
    required this.base,
    required this.enter,
    required this.leave,
    required this.slow,
    required this.dismiss,
    required this.stagger,
    required this.switchDuration,
    required this.drawer,
    required this.number,
    required this.hold,
    required this.saveHold,
    required this.sweep,
    required this.guide,
    required this.snackbar,
    required this.flash,
    required this.orbit,
    required this.pageRoute,
    required this.scroll,
    required this.panel,
    required this.modal,
    required this.toast,
    required this.shimmer,
    required this.autoPop,
    required this.splashTotal,
    required this.brandBreath,
    required this.brandShine,
    required this.loginEntry,
    required this.loginMorph,
    required this.loginReveal,
    required this.loginSuccessHold,
    required this.typing,
    required this.spinner,
    required this.skeletonSettle,
    required this.searchDebounce,
    required this.aiRing,
    required this.chartPulse,
    required this.progress,
    required this.easeOut,
    required this.easeIn,
    required this.easeEnter,
    required this.easeStroke,
    required this.easeInOut,
    required this.easeCss,
    required this.easePage,
    required this.easeSpring,
    required this.easeSpringSoft,
    required this.easeExpo,
    required this.pressButton,
    required this.pressNav,
    required this.pressCard,
    required this.pressChip,
    required this.pressIcon,
    required this.pressListItem,
    required this.pressIconStrong,
    required this.pressCompact,
    required this.pressSubtle,
    required this.pressSoft,
  });

  static const light = ZxMotionTokens(
    micro: Duration(milliseconds: ZxMotion.micro),
    tiny: Duration(milliseconds: ZxMotion.tiny),
    blink: Duration(milliseconds: ZxMotion.blink),
    fast: Duration(milliseconds: ZxMotion.fast),
    fade: Duration(milliseconds: ZxMotion.fade),
    base: Duration(milliseconds: ZxMotion.base),
    enter: Duration(milliseconds: ZxMotion.enter),
    leave: Duration(milliseconds: ZxMotion.leave),
    slow: Duration(milliseconds: ZxMotion.slow),
    dismiss: Duration(milliseconds: ZxMotion.dismiss),
    stagger: Duration(milliseconds: ZxMotion.stagger),
    switchDuration: Duration(milliseconds: ZxMotion.switchDuration),
    drawer: Duration(milliseconds: ZxMotion.drawer),
    number: Duration(milliseconds: ZxMotion.number),
    hold: Duration(milliseconds: ZxMotion.hold),
    saveHold: Duration(milliseconds: ZxMotion.saveHold),
    sweep: Duration(milliseconds: ZxMotion.sweep),
    guide: Duration(milliseconds: ZxMotion.guide),
    snackbar: Duration(milliseconds: ZxMotion.snackbar),
    flash: Duration(milliseconds: ZxMotion.flash),
    orbit: Duration(milliseconds: ZxMotion.orbit),
    pageRoute: Duration(milliseconds: ZxMotion.pageRoute),
    scroll: Duration(milliseconds: ZxMotion.scroll),
    panel: Duration(milliseconds: ZxMotion.panel),
    modal: Duration(milliseconds: ZxMotion.modal),
    toast: Duration(milliseconds: ZxMotion.toast),
    shimmer: Duration(milliseconds: ZxMotion.shimmer),
    autoPop: Duration(milliseconds: ZxMotion.autoPop),
    splashTotal: Duration(milliseconds: ZxMotion.splashTotal),
    brandBreath: Duration(milliseconds: ZxMotion.brandBreath),
    brandShine: Duration(milliseconds: ZxMotion.brandShine),
    loginEntry: Duration(milliseconds: ZxMotion.loginEntry),
    loginMorph: Duration(milliseconds: ZxMotion.loginMorph),
    loginReveal: Duration(milliseconds: ZxMotion.loginReveal),
    loginSuccessHold: Duration(milliseconds: ZxMotion.loginSuccessHold),
    typing: Duration(milliseconds: ZxMotion.typing),
    spinner: Duration(milliseconds: ZxMotion.spinner),
    skeletonSettle: Duration(milliseconds: ZxMotion.skeletonSettle),
    searchDebounce: Duration(milliseconds: ZxMotion.searchDebounce),
    aiRing: Duration(milliseconds: ZxMotion.aiRing),
    chartPulse: Duration(milliseconds: ZxMotion.chartPulse),
    progress: Duration(milliseconds: ZxMotion.progress),
    easeOut: ZxMotion.easeOut,
    easeIn: ZxMotion.easeIn,
    easeEnter: ZxMotion.easeEnter,
    easeStroke: ZxMotion.easeStroke,
    easeInOut: ZxMotion.easeInOut,
    easeCss: ZxMotion.easeCss,
    easePage: ZxMotion.easePage,
    easeSpring: ZxMotion.easeSpring,
    easeSpringSoft: ZxMotion.easeSpringSoft,
    easeExpo: ZxMotion.easeExpo,
    pressButton: ZxMotion.pressButton,
    pressNav: ZxMotion.pressNav,
    pressCard: ZxMotion.pressCard,
    pressChip: ZxMotion.pressChip,
    pressIcon: ZxMotion.pressIcon,
    pressListItem: ZxMotion.pressListItem,
    pressIconStrong: ZxMotion.pressIconStrong,
    pressCompact: ZxMotion.pressCompact,
    pressSubtle: ZxMotion.pressSubtle,
    pressSoft: ZxMotion.pressSoft,
  );

  ZxMotionTokens copyWith({
    Duration? micro,
    Duration? tiny,
    Duration? blink,
    Duration? fast,
    Duration? fade,
    Duration? base,
    Duration? enter,
    Duration? leave,
    Duration? slow,
    Duration? dismiss,
    Duration? stagger,
    Duration? switchDuration,
    Duration? drawer,
    Duration? number,
    Duration? hold,
    Duration? saveHold,
    Duration? sweep,
    Duration? guide,
    Duration? snackbar,
    Duration? flash,
    Duration? orbit,
    Duration? pageRoute,
    Duration? scroll,
    Duration? panel,
    Duration? modal,
    Duration? toast,
    Duration? shimmer,
    Duration? autoPop,
    Duration? splashTotal,
    Duration? brandBreath,
    Duration? brandShine,
    Duration? loginEntry,
    Duration? loginMorph,
    Duration? loginReveal,
    Duration? loginSuccessHold,
    Duration? typing,
    Duration? spinner,
    Duration? skeletonSettle,
    Duration? searchDebounce,
    Duration? aiRing,
    Duration? chartPulse,
    Duration? progress,
    Curve? easeOut,
    Curve? easeIn,
    Curve? easeEnter,
    Curve? easeStroke,
    Curve? easeInOut,
    Curve? easeCss,
    Curve? easePage,
    Curve? easeSpring,
    Curve? easeSpringSoft,
    Curve? easeExpo,
    double? pressButton,
    double? pressNav,
    double? pressCard,
    double? pressChip,
    double? pressIcon,
    double? pressListItem,
    double? pressIconStrong,
    double? pressCompact,
    double? pressSubtle,
    double? pressSoft,
  }) {
    return ZxMotionTokens(
      micro: micro ?? this.micro,
      tiny: tiny ?? this.tiny,
      blink: blink ?? this.blink,
      fast: fast ?? this.fast,
      fade: fade ?? this.fade,
      base: base ?? this.base,
      enter: enter ?? this.enter,
      leave: leave ?? this.leave,
      slow: slow ?? this.slow,
      dismiss: dismiss ?? this.dismiss,
      stagger: stagger ?? this.stagger,
      switchDuration: switchDuration ?? this.switchDuration,
      drawer: drawer ?? this.drawer,
      number: number ?? this.number,
      hold: hold ?? this.hold,
      saveHold: saveHold ?? this.saveHold,
      sweep: sweep ?? this.sweep,
      guide: guide ?? this.guide,
      snackbar: snackbar ?? this.snackbar,
      flash: flash ?? this.flash,
      orbit: orbit ?? this.orbit,
      pageRoute: pageRoute ?? this.pageRoute,
      scroll: scroll ?? this.scroll,
      panel: panel ?? this.panel,
      modal: modal ?? this.modal,
      toast: toast ?? this.toast,
      shimmer: shimmer ?? this.shimmer,
      autoPop: autoPop ?? this.autoPop,
      splashTotal: splashTotal ?? this.splashTotal,
      brandBreath: brandBreath ?? this.brandBreath,
      brandShine: brandShine ?? this.brandShine,
      loginEntry: loginEntry ?? this.loginEntry,
      loginMorph: loginMorph ?? this.loginMorph,
      loginReveal: loginReveal ?? this.loginReveal,
      loginSuccessHold: loginSuccessHold ?? this.loginSuccessHold,
      typing: typing ?? this.typing,
      spinner: spinner ?? this.spinner,
      skeletonSettle: skeletonSettle ?? this.skeletonSettle,
      searchDebounce: searchDebounce ?? this.searchDebounce,
      aiRing: aiRing ?? this.aiRing,
      chartPulse: chartPulse ?? this.chartPulse,
      progress: progress ?? this.progress,
      easeOut: easeOut ?? this.easeOut,
      easeIn: easeIn ?? this.easeIn,
      easeEnter: easeEnter ?? this.easeEnter,
      easeStroke: easeStroke ?? this.easeStroke,
      easeInOut: easeInOut ?? this.easeInOut,
      easeCss: easeCss ?? this.easeCss,
      easePage: easePage ?? this.easePage,
      easeSpring: easeSpring ?? this.easeSpring,
      easeSpringSoft: easeSpringSoft ?? this.easeSpringSoft,
      easeExpo: easeExpo ?? this.easeExpo,
      pressButton: pressButton ?? this.pressButton,
      pressNav: pressNav ?? this.pressNav,
      pressCard: pressCard ?? this.pressCard,
      pressChip: pressChip ?? this.pressChip,
      pressIcon: pressIcon ?? this.pressIcon,
      pressListItem: pressListItem ?? this.pressListItem,
      pressIconStrong: pressIconStrong ?? this.pressIconStrong,
      pressCompact: pressCompact ?? this.pressCompact,
      pressSubtle: pressSubtle ?? this.pressSubtle,
      pressSoft: pressSoft ?? this.pressSoft,
    );
  }
}

/// 原生主题中心聚合扩展：页面通过 `ZxTheme.of(context)` 消费，支持整套替换。
@immutable
class ZxAppTheme extends ThemeExtension<ZxAppTheme> {
  final ZxPageChromeTheme pageChrome;
  final ZxCardThemeTokens card;
  final ZxSurfaceThemeTokens surface;
  final ZxTypographyTokens typography;
  final ZxSpacingTokens spacing;
  final ZxMotionTokens motion;

  const ZxAppTheme({
    required this.pageChrome,
    required this.card,
    required this.surface,
    required this.typography,
    required this.spacing,
    required this.motion,
  });

  static const light = ZxAppTheme(
    pageChrome: ZxPageChromeTheme.light,
    card: ZxCardThemeTokens.light,
    surface: ZxSurfaceThemeTokens.light,
    typography: ZxTypographyTokens.light,
    spacing: ZxSpacingTokens.light,
    motion: ZxMotionTokens.light,
  );

  @override
  ZxAppTheme copyWith({
    ZxPageChromeTheme? pageChrome,
    ZxCardThemeTokens? card,
    ZxSurfaceThemeTokens? surface,
    ZxTypographyTokens? typography,
    ZxSpacingTokens? spacing,
    ZxMotionTokens? motion,
  }) {
    return ZxAppTheme(
      pageChrome: pageChrome ?? this.pageChrome,
      card: card ?? this.card,
      surface: surface ?? this.surface,
      typography: typography ?? this.typography,
      spacing: spacing ?? this.spacing,
      motion: motion ?? this.motion,
    );
  }

  @override
  ZxAppTheme lerp(covariant ThemeExtension<ZxAppTheme>? other, double t) {
    if (other is! ZxAppTheme) return this;
    return t < 0.5 ? this : other;
  }
}

/// 原生主题中心：全局单例切换入口；修改后 MaterialApp 统一重建。
class ZxThemeCenter {
  ZxThemeCenter._();

  static final ValueNotifier<ZxAppTheme> notifier =
      ValueNotifier<ZxAppTheme>(ZxAppTheme.light);

  static ZxAppTheme get tokens => notifier.value;

  static void apply(ZxAppTheme next) {
    notifier.value = next;
  }

  static void update({
    ZxPageChromeTheme? pageChrome,
    ZxCardThemeTokens? card,
    ZxSurfaceThemeTokens? surface,
    ZxTypographyTokens? typography,
    ZxSpacingTokens? spacing,
    ZxMotionTokens? motion,
  }) {
    notifier.value = notifier.value.copyWith(
      pageChrome: pageChrome,
      card: card,
      surface: surface,
      typography: typography,
      spacing: spacing,
      motion: motion,
    );
  }

  static void reset() {
    notifier.value = ZxAppTheme.light;
  }
}

class ZxTheme {
  static ThemeData get light => build(ZxThemeCenter.tokens);

  static ThemeData build(ZxAppTheme tokens) => ThemeData(
        primaryColor: ZxColors.primary,
        // 全站底布统一由主题中心 pageChrome.pageBackground 控制
        scaffoldBackgroundColor: tokens.pageChrome.pageBackground,
        extensions: <ThemeExtension<dynamic>>[tokens],
        // 字体与 H5 真源一致：使用系统字体栈（HTML font-family: -apple-system,...,"PingFang SC","Microsoft YaHei",sans-serif），
        // 不再指定仅有 Regular(400) 的内置子集字体（Flutter 不做合成加粗，w700/w800 会变细）。
        colorScheme: const ColorScheme.light(
          primary: ZxColors.primary,
          secondary: ZxColors.success,
          error: ZxColors.danger,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          // H5 表单输入框：浅灰底、无边框（.fr-inp）
          fillColor: tokens.surface.fieldBackground,
          contentPadding: EdgeInsets.symmetric(
            horizontal: tokens.spacing.md,
            vertical: tokens.spacing.sm,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(tokens.spacing.inputRadius),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(tokens.spacing.inputRadius),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(tokens.spacing.inputRadius),
            borderSide: const BorderSide(color: ZxColors.primary, width: 1.5),
          ),
        ),
      );

  /// 页面统一读取主题中心扩展；无 Theme 的测试环境回退到默认令牌。
  static ZxAppTheme of(BuildContext context) =>
      Theme.of(context).extension<ZxAppTheme>() ?? ZxAppTheme.light;
}
