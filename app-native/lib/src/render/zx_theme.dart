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
}

/// 全局动效令牌（对齐 H5 src/motion/tokens.ts）
class ZxMotion {
  static const int micro = 120;
  static const int fast = 150;
  static const int base = 200;
  static const int enter = 280;
  static const int leave = 180;
  static const int slow = 320;
  static const int stagger = 30;

  static const Cubic easeOut = Cubic(0.215, 0.61, 0.355, 1.0);
  static const Cubic easeEnter = Cubic(0.22, 0.61, 0.36, 1.0);
  static const Cubic easeInOut = Cubic(0.645, 0.045, 0.355, 1.0);
  static const Cubic easePage = Cubic(0.32, 0.72, 0.0, 1.0);
  static const Cubic easeSpring = Cubic(0.34, 1.56, 0.64, 1.0);
  static const Cubic easeSpringSoft = Cubic(0.22, 1.0, 0.36, 1.0);
}

class ZxTheme {
  static ThemeData get light => ThemeData(
        primaryColor: ZxColors.primary,
        // H5 页面底布：#ffffff 上叠 rgba(255,255,255,.76) 底布（视觉为近白）
        scaffoldBackgroundColor: Colors.white,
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
          fillColor: ZxColors.background,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: ZxSpacing.md,
            vertical: ZxSpacing.sm,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(ZxRadius.sm),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(ZxRadius.sm),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(ZxRadius.sm),
            borderSide: const BorderSide(color: ZxColors.primary, width: 1.5),
          ),
        ),
      );
}
