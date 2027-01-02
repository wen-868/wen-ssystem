/// ZXForm Engine — 启动/登录页配色与排版令牌
///
/// 1:1 复刻自《智享全链_启动登录页_移动端.html》：
/// 颜色、字号、字重、字距、渐变、圆角、动画时长全部取自原文件 CSS 变量。
/// Dart 2.17 兼容。

import 'package:material_ui/material_ui.dart';

class AuthColors {
  // ===== 原文件 CSS 变量 -----
  static const brand50 = Color(0xFFEEF2FF);
  static const brand400 = Color(0xFF818CF8);
  static const brand500 = Color(0xFF6366F1);
  static const brand600 = Color(0xFF4F46E5);
  static const brand700 = Color(0xFF4338CA);
  static const brand800 = Color(0xFF3730A3);
  static const violet500 = Color(0xFF8B5CF6);
  static const gray200 = Color(0xFFE5E5E5);
  static const gray300 = Color(0xFFD4D4D4);
  static const gray400 = Color(0xFFA3A3A3);
  static const gray700 = Color(0xFF404040);
  static const gray800 = Color(0xFF262626);
  static const gray900 = Color(0xFF171717);
  static const red400 = Color(0xFFF87171);
  static const red500 = Color(0xFFEF4444);
  static const green500 = Color(0xFF22C55E);
  static const successDeep = Color(0xFF16A34A);

  // logo 专属色（来自原 SVG：fill #22289a / stroke #6366f1）
  static const logoFill = Color(0xFF22289A);
  static const logoStroke = Color(0xFF6366F1);

  // 背景渐变节点（原 --bg-grad-0..4，168deg）
  static const bg0 = Color(0xFFFBFBFE);
  static const bg1 = Color(0xFFF5F4FF);
  static const bg2 = Color(0xFFF0EFFF);
  static const bg3 = Color(0xFFF6F4FF);
  static const bg4 = Color(0xFFFCFCFE);
  static const bgBase = Color(0xFFF2F1FF);

  // 背景光晕（原 rgba 值）
  static const glowWhite92 = Color(0xEBFFFFFF); // rgba(255,255,255,.92)
  static const glowLavender75 = Color(0xBFEFFCFF); // rgba(239,236,255,.75)
  static const glowIndigo10 = Color(0x1A4F46E5); // rgba(79,70,229,.10)
  static const glowIndigo05 = Color(0x0D4F46E5);
  static const glowIndigo02 = Color(0x054F46E5);
  static const glowViolet07 = Color(0x128B5CF6); // rgba(139,92,246,.07)
  static const glowViolet04 = Color(0x0A8B5CF6);
  static const glowViolet02 = Color(0x058B5CF6);
  static const glowLavenderLight05 = Color(0x0DC4B5FD); // rgba(196,181,253,.05)
  static const glowLavenderLight02 = Color(0x05C4B5FD);
  static const glowIndigo60006 = Color(0x0F6366F1); // rgba(99,102,241,.06)
  static const glowIndigo60003 = Color(0x086366F1);
  static const glowCore = Color(0x1A818CF8); // rgba(129,140,248,.10)

  // 输入框（rgba(255,255,255,.70)）
  static const inputFill = Color(0xB3FFFFFF);
  static const toastFill = Color(0xD1FFFFFF); // rgba(255,255,255,.82)

  /// 背景线性渐变：原 linear-gradient(168deg, 0%→24%→46%→66%→100%)
  static const backgroundGradient = LinearGradient(
    begin: Alignment(0.0, 0.0),
    end: Alignment(0.21, 1.0), // 168deg ≈ 向下略偏左
    colors: [bg0, bg1, bg2, bg3, bg4],
    stops: [0.0, 0.24, 0.46, 0.66, 1.0],
  );

  /// 登录按钮渐变：原 linear-gradient(135deg, brand600, brand700)
  static const buttonGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [brand600, brand700],
  );

  /// 按钮成功态渐变：原 linear-gradient(135deg, green500, #16a34a)
  static const buttonSuccessGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [green500, successDeep],
  );

  /// 标题文字渐变：原 linear-gradient(180deg,#6366f1 0%,#4f46e5 52%,#3730a3 100%)
  static const titleGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [brand500, brand600, brand800],
    stops: [0.0, 0.52, 1.0],
  );

  /// 品牌分隔线渐变：原 linear-gradient(90deg,transparent,brand400 30%,brand600 50%,brand400 70%,transparent)
  static const brandLineGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [
      Color(0x00818CF8),
      brand400,
      brand600,
      brand400,
      Color(0x00818CF8),
    ],
    stops: [0.0, 0.30, 0.50, 0.70, 1.0],
  );

  /// 标题墨水流动渐变（横向高光带）
  static const inkShineGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [
      Color(0x00000000),
      Color(0x9E8B5CF6),
      Color(0xD9C4B5FD),
      Color(0x9E8B5CF6),
      Color(0x00000000),
    ],
    stops: [0.20, 0.40, 0.50, 0.60, 0.80],
  );
}

/// 动画时长（原文件 CSS 变量，毫秒）
class AuthDuration {
  static const enter = 280;
  static const fade = 180;
  static const switchView = 280;
  static const micro = 120;
  static const fast = 80;
  static const slow = 450;
  static const bg = 400;
  static const shake = 150;
  static const inputSd = 175;
  static const tDraw = 620;
  static const tDrawFill = 260;
  static const tDrawHold = 260;
}

/// 排版令牌（1:1 对齐原文件字号/字重/字距）
class AuthText {
  /// 启动页品牌名：原 .brand-title 实测 29.25px(w700, letterSpacing 1.17px)
  static const brandTitle = TextStyle(
    fontSize: 29.25,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.17,
    height: 1.33,
  );

  /// 登录页品牌名：原 .login-brand-name 实测 19.5px(w800, letterSpacing 3.12px)
  static const loginBrandName = TextStyle(
    fontSize: 19.5,
    fontWeight: FontWeight.w800,
    letterSpacing: 3.12,
    height: 1.33,
  );

  /// 登录/注册标题：原 .login-title 实测 22px(w700, .02em, #171717)
  static const welcome = TextStyle(
    fontSize: 22,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.44,
    color: AuthColors.gray900,
    height: 1.35,
  );

  /// 注册副标题：原 .register-subtitle 13px(w400, #a3a3a3)
  static const registerSubtitle = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w400,
    color: AuthColors.gray400,
    height: 1.4,
    letterSpacing: 0.13,
  );

  /// 输入框文字：原 16px(w400, #262626)
  static const input = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w400,
    color: AuthColors.gray800,
  );

  /// 占位符：原 #a3a3a3
  static const placeholder = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w400,
    color: AuthColors.gray400,
  );

  /// 忘记密码：原 12px(w500, brand600)
  static const forgot = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    color: AuthColors.brand600,
  );

  /// 按钮文字：原 15px(w600, white, .03em)
  static const button = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w600,
    color: Colors.white,
    letterSpacing: 0.45,
  );

  /// 切换链接：原 13px(w500, brand600)
  static const switchLink = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    color: AuthColors.brand600,
  );

  /// 切换说明：原 13px(#a3a3a3)
  static const switchText = TextStyle(
    fontSize: 13,
    color: AuthColors.gray400,
  );

  /// 错误提示：原 12px(#ef4444)
  static const error = TextStyle(
    fontSize: 12,
    color: AuthColors.red500,
  );

  /// toast：原 13px(w500, #404040)
  static const toast = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    color: AuthColors.gray700,
  );

  /// 底部页脚：原 11px(w400, #d4d4d4, .04em)
  static const footer = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w400,
    color: AuthColors.gray300,
    letterSpacing: 0.44,
    height: 1.4,
  );

  /// 注册合规同意文案：12px，与输入帮助文字同一阅读尺度。
  static const agreement = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w400,
    color: AuthColors.gray400,
    height: 1.5,
  );

  static const agreementLink = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    color: AuthColors.brand600,
    height: 1.5,
  );
}
