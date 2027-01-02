/// ZXForm Engine — 原生启动页（1:1 复刻原 HTML）
///
/// 动画时序取自原文件 JS：
///   .stroke-path  pathLength=1 / stroke-dasharray=1 / dashoffset 1→0
///     4 条路径按长度比例错峰（delay 累加 .82*dur+gap），cubic-bezier(.45,.05,.55,.95)
///   fill-opacity 0→1 错峰（gap 110ms），cubic-bezier(.16,1,.3,1)
///   flow-svg     描边完成后启动，stroke-width=860 + blur(13px) + dash .52/.48 循环
///   titleInkFlow 2.4s linear 无限循环高光带 + 逐字 95ms 入场
///   logoBreath/logoFloat 呼吸浮动
///   转场：logo + 标题共享元素飞行到登录页（对应原 FLIP morph）
/// 时间轴对齐 H5 原文件（逐路径描边/填充/流光 + 标题 3084ms 起，总跳转 5424ms）。

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../render/zx_theme.dart';
import 'zx_auth_theme.dart';
import 'zx_background.dart';
import 'zx_logo_painter.dart';
import 'zx_ink_text.dart';

/// logo 跨页共享元素 tag（启动页 ↔ 登录页必须一致）
const String kLogoHeroTag = 'zxql-logo-hero';

/// 标题跨页共享元素 tag（原 morph 是 logo+标题一起飞）
const String kTitleHeroTag = 'zxql-title-hero';

class SplashPage extends StatefulWidget {
  const SplashPage({Key? key, required this.onNavigate}) : super(key: key);

  final VoidCallback onNavigate;

  @override
  _SplashPageState createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> with TickerProviderStateMixin {
  /// H5 启动时间线（ms，自页面开始计）：
  /// - 描边 220ms 起：逐路径 434/542/1050/469ms，延迟 0/464/1016/1985 → 2454 结束
  /// - hold 260ms → 填充 2714/2902/3090/3278（各 260ms）→ 3538 完成
  /// - 标题 3084ms 起（逐字 95ms，opacity 450ms / transform 720ms）
  /// - 流光 3618ms 起（2200ms 循环）
  /// - 跳转 = 3084 + 360 + 1260 + 720 = 5424ms
  static const int _logoStartMs = 220;
  static const int _titleAtMs = 3084;
  int get _totalMs => ZxThemeCenter.tokens.motion.splashTotal.inMilliseconds;
  Curve get _easeOut => ZxThemeCenter.tokens.motion.easeExpo;

  late AnimationController _timeline; // 0 → _totalMs 主时间线
  late AnimationController _breathCtrl; // logo 呼吸浮动（4s 循环）
  late AnimationController _shineCtrl; // 标题墨水流动（2.4s 循环）

  @override
  void initState() {
    super.initState();

    // 启动页全屏：隐藏系统状态栏/导航栏，背景铺满整屏
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
    ));

    _timeline = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: _totalMs),
    )..forward();

    // 呼吸浮动：4s 无限（logoBreath 4s + logoFloat 7s 组合近似）
    _breathCtrl = AnimationController(
      vsync: this,
      duration: ZxThemeCenter.tokens.motion.brandBreath,
    )..repeat(reverse: true);

    // 标题墨水流动：2.4s 无限循环
    _shineCtrl = AnimationController(
      vsync: this,
      duration: ZxThemeCenter.tokens.motion.brandShine,
    )..repeat();

    // 总时长后跳转（与 H5 C() 时机一致）
    Future<void>.delayed(Duration(milliseconds: _totalMs), () {
      if (mounted) widget.onNavigate();
    });
  }

  @override
  void dispose() {
    // 离开启动页恢复系统栏（透明状态栏 + 内容延伸）
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _timeline.dispose();
    _breathCtrl.dispose();
    _shineCtrl.dispose();
    super.dispose();
  }

  /// 当前时间线毫秒
  int _elapsed() => (_timeline.value * _totalMs).round();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AnimatedBuilder(
        animation: Listenable.merge([_timeline, _breathCtrl, _shineCtrl]),
        builder: (context, _) {
          final e = _elapsed();
          return Stack(
            fit: StackFit.expand,
            children: [
              // 1) 背景层（与登录页同一实现，H5 .splash-bg opacity --t-bg 400ms 淡入）
              CustomPaint(
                painter: ZxBackgroundPainter(
                  time: 0.0,
                  reveal: (e / 400.0).clamp(0.0, 1.0).toDouble(),
                ),
                child: const SizedBox.expand(),
              ),
              // 2) logo + 标题：H5 .splash-container 全屏 flex 居中，
              //    .anim-phase translateY(-40px)，.brand-logo-wrap margin-bottom:22px
              Center(
                child: Transform.translate(
                  offset: const Offset(0, -40),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildLogo(e),
                      const SizedBox(height: 22),
                      _buildTitle(e),
                    ],
                  ),
                ),
              ),
              // 3) 底部页脚（H5 #zxqlFooter：bottom calc(12px + env(safe-area-inset-bottom))）
              const Positioned(
                left: 0,
                right: 0,
                bottom: 12,
                child: Center(
                  child: Text(
                    '智享全链 · AI 数字员工平台',
                    style: AuthText.footer,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildLogo(int e) {
    // 呼吸浮动：translateY ±3px, translateX ±2px
    final breathY = 3 - 6 * _breathCtrl.value;
    final floatX = 2 * (0.5 - 0.5 * math.cos(_breathCtrl.value * math.pi * 2));

    // H5 移动端：.brand-logo-wrap --logo-h: clamp(82px,24vw,96px)；width = h * 556 / 392
    final screenW = MediaQuery.of(context).size.width;
    final logoH = (24.0 * screenW / 100).clamp(82.0, 96.0).toDouble();
    final logoW = logoH * 556 / 392;

    // 逐路径时间线（H5 原 JS 时间表）：elapsedMs 自描边起点计
    final elapsedMs =
        (e - _logoStartMs).toDouble().clamp(0.0, double.infinity).toDouble();

    return Transform.translate(
      offset: Offset(floatX, breathY),
      child: Hero(
        tag: kLogoHeroTag,
        flightShuttleBuilder:
            (flightContext, animation, direction, fromContext, toContext) {
          // 飞行途中保持描边完成态
          return Material(
            color: Colors.transparent,
            child: FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                // H5 移动端 clamp(82px,24vw,96px) 动态尺寸
                width: logoW,
                height: logoH,
                child: CustomPaint(
                  painter: ZxLogoPainter(
                    strokeProgress: 1.0,
                    fillProgress: 1.0,
                    strokeOpacity: 0.0,
                    strokeColor: AuthColors.logoStroke,
                    fillColor: AuthColors.logoFill,
                  ),
                ),
              ),
            ),
          );
        },
        child: FittedBox(
          // 转场飞行盒会插值缩小（132.8×93.6 → 84×58），FittedBox 保证 shuttle
          // 在任意飞行尺寸下等比缩放，杜绝 RenderFlex overflow
          fit: BoxFit.contain,
          child: SizedBox(
            // H5 移动端 clamp(82px,24vw,96px) 动态尺寸
            width: logoW,
            height: logoH,
            child: CustomPaint(
              painter: ZxLogoPainter(
                strokeProgress: 0.0,
                fillProgress: 0.0,
                strokeColor: AuthColors.logoStroke,
                fillColor: AuthColors.logoFill,
                elapsedMs: elapsedMs,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTitle(int e) {
    const chars = <String>['智', '享', '全', '链'];
    // H5 移动端：.brand-title font-size: clamp(22px,7.5vw,30px)，letter-spacing:.04em
    final screenW = MediaQuery.of(context).size.width;
    final fs = (7.5 * screenW / 100).clamp(22.0, 30.0).toDouble();
    final titleStyle = AuthText.brandTitle.copyWith(
      fontSize: fs,
      letterSpacing: fs * 0.04,
    );
    return Hero(
      tag: kTitleHeroTag,
      flightShuttleBuilder:
          (flightContext, animation, direction, fromContext, toContext) {
        // 飞行途中使用「目标品牌名」字号样式（H5 FLIP 飞行元素即 login-brand-name），
        // 这样飞行终点尺寸/字距与登录页完全一致，结束时不会压缩/跳变。
        final w = MediaQuery.of(flightContext).size.width;
        final dfs = (5.6 * w / 100).clamp(17.0, 23.0).toDouble();
        final destStyle = AuthText.loginBrandName.copyWith(
          fontSize: dfs,
          letterSpacing: dfs * 0.16,
        );
        return Material(
          color: Colors.transparent,
          child: FittedBox(
            fit: BoxFit.contain,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: chars
                  .map((c) => _ZxBrandGradientChar(c, style: destStyle))
                  .toList(),
            ),
          ),
        );
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List<Widget>.generate(chars.length, (i) {
          // 逐字入场（H5 .t-ch）：延迟 95ms*i，opacity 450ms / transform 720ms，ease-out(.16,1,.3,1)
          final start = _titleAtMs + 95.0 * i;
          final opRaw = ((e - start) / 450.0).clamp(0.0, 1.0).toDouble();
          final tfRaw = ((e - start) / 720.0).clamp(0.0, 1.0).toDouble();
          final opEased = _easeOut.transform(opRaw).toDouble();
          final tfEased = _easeOut.transform(tfRaw).toDouble();
          return Opacity(
            opacity: opEased,
            child: Transform.translate(
              offset: Offset(0, (1 - tfEased) * 14),
              child: Transform.scale(
                scale: 0.94 + 0.06 * tfEased,
                child: ZxInkChar(
                  char: chars[i],
                  phase: i,
                  shine: _shineCtrl.value,
                  style: titleStyle,
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

/// 转场飞行中的品牌字：与 H5 一致的蓝紫渐变（linear-gradient(180deg,#6366f1 0%,#4f46e5 52%,#3730a3 100%)），
/// 不使用白色文字，保证 logo+标题飞行时视觉连贯。
class _ZxBrandGradientChar extends StatelessWidget {
  const _ZxBrandGradientChar(this.char, {this.style = AuthText.brandTitle});

  final String char;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (Rect bounds) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF6366F1), Color(0xFF4F46E5), Color(0xFF3730A3)],
        stops: [0.0, 0.52, 1.0],
      ).createShader(bounds),
      blendMode: BlendMode.srcIn,
      child: Text(
        char,
        style: style.copyWith(color: Colors.white),
      ),
    );
  }
}
