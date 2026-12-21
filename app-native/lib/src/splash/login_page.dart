/// ZXForm Engine — 原生登录/注册页（1:1 复刻原 HTML）
///
/// 结构：品牌区（logo + 品牌名 + 渐变分隔线）→ 标题 → 输入框 → 忘记密码 →
/// 按钮（加载/成功态）→ 切换入口 → 底部版权行。严格对齐原文件 DOM/CSS。
/// Hero logo 承接启动页飞行；登录成功回调进入工作台。Dart 2.17 兼容。

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'splash_page.dart';
import 'zx_auth_theme.dart';
import 'zx_background.dart';
import 'zx_logo_painter.dart';
import 'zx_ink_text.dart';

/// 启动页→登录页 morph-flight 转场路由标记（RouteSettings.arguments）
const String kMorphFlightRouteArg = 'morph-flight';

class LoginPage extends StatefulWidget {
  const LoginPage({Key? key, required this.onLoginSuccess}) : super(key: key);

  /// 登录成功回调，进入工作台
  final VoidCallback onLoginSuccess;

  @override
  _LoginPageState createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage>
    with TickerProviderStateMixin {
  /// H5 morph-flight：转场总时长 860ms，flight 期间隐藏 .auth-view/表单/品牌分隔线；
  /// 揭示时点 = 860 - 220（lead）= 640ms，然后 stageRows 逐行入场。
  static const int _morphMs = 860;
  static const int _revealAtMs = 640;

  late AnimationController _entryCtrl;
  late AnimationController _logoBreathCtrl; // logo 呼吸（原 loginLogoBreath）
  late AnimationController _shineCtrl;      // 品牌名墨水流动（原 titleInkFlow）

  final TextEditingController _accountCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();
  final TextEditingController _regAccountCtrl = TextEditingController();
  final TextEditingController _regPwdCtrl = TextEditingController();
  final TextEditingController _regPwd2Ctrl = TextEditingController();

  bool _obscure = true;
  bool _regObscure1 = true;
  bool _regObscure2 = true;
  bool _isRegister = false;
  bool _loading = false;
  bool _success = false;

  String? _accountErr;
  String? _passwordErr;
  String? _regAccountErr;
  String? _regPwdErr;
  String? _regPwd2Err;

  /// 当前路由转场进度动画（启动页→登录页；独立打开时为 null）
  Animation<double>? _routeAnim;
  /// 是否已到揭示时点（H5 reveal）：揭示前登录表单不可见、不可点
  bool _revealed = false;
  /// 是否已观察到 route 转场动画进入 forward/reverse
  bool _routeTransitionDetected = false;
  /// 是否已做过首帧后的转场确认
  bool _postFrameChecked = false;

  @override
  void initState() {
    super.initState();
    // 登录页保持全屏（透明状态栏，内容铺满到状态栏下方）
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    // 不立即 forward：等路由转场到揭示时点（640ms）才启动逐行入场
    _entryCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    // 原 loginLogoBreath：4s ease-in-out infinite alternate（translateY 0→-2px）
    _logoBreathCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4000),
    )..repeat(reverse: true);
    // 原 titleInkFlow：2.4s linear 无限循环高光带
    _shineCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    final anim = route?.animation;
    // 只有「启动页 → 登录页」的 morph-flight 转场才隐藏表单到揭示时点；
    // 独立打开（测试 / 直达路由）直接揭示。
    final morph = route?.settings.arguments == kMorphFlightRouteArg;
    if (!identical(anim, _routeAnim)) {
      _routeAnim?.removeListener(_onRouteAnimTick);
      _routeAnim = anim;
      _routeAnim?.addListener(_onRouteAnimTick);
      _postFrameChecked = false;
    }
    if (!morph) {
      if (!_revealed) {
        _revealed = true;
        _entryCtrl.forward();
      }
      return;
    }
    // 转场进入：首帧 route.animation 可能仍为 completed/1.0（controller 尚未归零），
    // 放到帧后再确认是否已进入转场（forward）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _postFrameChecked = true;
      final a = _routeAnim;
      if (a == null) {
        _revealNow();
        return;
      }
      if (a.status == AnimationStatus.forward ||
          a.status == AnimationStatus.reverse) {
        _routeTransitionDetected = true;
      }
      _syncReveal();
    });
  }

  void _onRouteAnimTick() {
    final anim = _routeAnim;
    if (anim == null) return;
    if (anim.status == AnimationStatus.forward ||
        anim.status == AnimationStatus.reverse) {
      _routeTransitionDetected = true;
    }
    if (!_postFrameChecked) return;
    _syncReveal();
  }

  /// 到揭示时点（640ms）时揭示表单并启动逐行入场动画
  void _syncReveal() {
    if (_revealed) return;
    final anim = _routeAnim;
    if (anim == null) {
      _revealNow();
      return;
    }
    if (!_routeTransitionDetected) return;
    if (anim.value * _morphMs < _revealAtMs) return;
    _revealNow();
  }

  void _revealNow() {
    if (_revealed) return;
    _revealed = true;
    _entryCtrl.forward();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _routeAnim?.removeListener(_onRouteAnimTick);
    _entryCtrl.dispose();
    _logoBreathCtrl.dispose();
    _shineCtrl.dispose();
    _accountCtrl.dispose();
    _passwordCtrl.dispose();
    _regAccountCtrl.dispose();
    _regPwdCtrl.dispose();
    _regPwd2Ctrl.dispose();
    super.dispose();
  }

  /// 逐行入场动画：原 .st-el 每个 delay 175ms（--input-sd）
  Animation<double> _rowAnim(int i) => CurvedAnimation(
        parent: _entryCtrl,
        curve: Interval(
          (i * 0.09).clamp(0.0, 1.0).toDouble(),
          (0.4 + i * 0.09).clamp(0.0, 1.0).toDouble(),
          curve: Curves.easeOut,
        ),
      );

  @override
  Widget build(BuildContext context) {
    // 键盘弹起时：内容区仍随 Scaffold 收缩，但底部版权行需贴屏幕底（被键盘遮住），
    // 不能被键盘顶上来。outer MediaQuery 的 viewInsets 即键盘高度。
    final media = MediaQuery.of(context);
    final keyboardBottom = media.viewInsets.bottom;
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 背景（与原启动页同款）
          Positioned.fill(
            child: CustomPaint(
              painter: ZxLoginBackgroundPainter(),
              child: const SizedBox.expand(),
            ),
          ),
          // 内容列：H5 `.login-card` 宽 342（两侧 24）内边距 24 → 内容宽 294（两侧 48），
          // 顶部按 H5 --card-top 公式定位（card-top = max(24, round((H-544)/2))，card margin-top -44，padding-top 12）
          SingleChildScrollView(
            padding: EdgeInsets.only(
              left: 48,
              right: 48,
              top: _contentTop(context),
              bottom: 24,
            ),
            child: IgnorePointer(
              ignoring: !_revealed,
              child: _isRegister ? _buildRegister() : _buildLogin(),
            ),
          ),
          // 底部版权行（原 zxqlFooter：bottom calc(12px + safe-area)，11px #d4d4d4）
          Positioned(
            left: 0,
            right: 0,
            // body 因键盘收缩了 keyboardBottom，这里用负偏移抵消，使版权行仍贴屏幕底（被键盘遮住）
            bottom: 12 + media.padding.bottom - keyboardBottom,
            child: Center(
              child: Text('智享全链 · AI 数字员工平台', style: AuthText.footer),
            ),
          ),
        ],
      ),
    );
  }

  /// H5 移动端定位公式：--card-top = max(24, round((H-544)/2))，.login-card margin-top -44、padding-top 12
  double _contentTop(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    final cardTop = math.max(24.0, ((h - 544) / 2).roundToDouble());
    return cardTop - 44 + 12;
  }

  // ============ 登录视图 ============
  /// 垂直节奏对齐 H5 移动端：
  /// 品牌区 mb 26 → 标题 mb 22 → 表单 gap 16 → 按钮（gap 16 + margin-top 8）→ footer mt 24
  Widget _buildLogin() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildBrand(),
        const SizedBox(height: 26),
        _staged(1, _buildTitle('欢迎回来')),
        const SizedBox(height: 22),
        _staged(2, _buildAccountField()),
        const SizedBox(height: 16),
        _staged(3, _buildPasswordField()),
        const SizedBox(height: 24),
        _staged(4, _buildLoginButton()),
        const SizedBox(height: 24),
        _staged(5, _buildSwitchRow()),
      ],
    );
  }

  // ============ 注册视图 ============
  Widget _buildRegister() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildBrand(),
        const SizedBox(height: 26),
        _staged(1, _buildTitle('创建账号')),
        const SizedBox(height: 6),
        _staged(1, _buildSubtitle('开通你的智享全链工作台')),
        const SizedBox(height: 20),
        _staged(2, _buildRegAccountField()),
        const SizedBox(height: 13),
        _staged(3, _buildRegPwdField()),
        const SizedBox(height: 13),
        _staged(4, _buildRegPwd2Field()),
        const SizedBox(height: 26),
        _staged(5, _buildRegisterButton()),
        const SizedBox(height: 18),
        _staged(6, _buildSwitchRow()),
      ],
    );
  }

  // ============ 品牌区 ============
  Widget _buildBrand() {
    return Column(
      children: [
        // logo：呼吸浮动（原 loginLogoBreath translateY 0→-2px）
        AnimatedBuilder(
          animation: _logoBreathCtrl,
          builder: (context, _) {
            final dy = -2 * _logoBreathCtrl.value;
            return Transform.translate(
              offset: Offset(0, dy),
              child: Hero(
                tag: kLogoHeroTag,
                child: FittedBox(
                  // 转场飞行盒插值（132.8×93.6 → 84×58），等比缩放防溢出
                  fit: BoxFit.contain,
                  child: SizedBox(
                    // 原文件 .login-logo-slot 实测 84×58
                    width: 84,
                    height: 58,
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
              ),
            );
          },
        ),
        // H5 .login-brand gap:14px
        const SizedBox(height: 14),
        // 品牌名：H5 clamp(17px, 5.6vw, 23px) / w800 / letter-spacing .16em / left .11em 居中补偿
        AnimatedBuilder(
          animation: Listenable.merge([_entryCtrl, _shineCtrl]),
          builder: (context, _) {
            const chars = <String>['智', '享', '全', '链'];
            final w = MediaQuery.of(context).size.width;
            final fs = (5.6 * w / 100).clamp(17.0, 23.0).toDouble();
            return Hero(
              tag: kTitleHeroTag,
              child: Padding(
                padding: EdgeInsets.only(left: fs * 0.11),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: List<Widget>.generate(chars.length, (i) {
                    // 品牌名在 morph-flight 中由 Hero 飞行承载，始终不透明（与 H5 飞行元素一致）
                    return ZxInkChar(
                      char: chars[i],
                      phase: i,
                      shine: _shineCtrl.value,
                      style: AuthText.loginBrandName.copyWith(
                        fontSize: fs,
                        letterSpacing: fs * 0.16,
                      ),
                    );
                  }),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 14),
        _staged(1, _buildBrandLine()),
      ],
    );
  }

  /// 品牌分隔线（H5 .login-brand-line：72×2 圆角，两端透明主色渐变，opacity .9）
  Widget _buildBrandLine() {
    return Opacity(
      opacity: 0.9,
      child: Container(
        width: 72,
        height: 2,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(2),
          gradient: AuthColors.brandLineGradient,
        ),
      ),
    );
  }

  Widget _buildTitle(String text) {
    return Text(text, style: AuthText.welcome, textAlign: TextAlign.center);
  }

  Widget _buildSubtitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6),
      child: Text(text, style: AuthText.registerSubtitle, textAlign: TextAlign.center),
    );
  }

  // ============ 输入框 ============
  Widget _errorLine(String? err) {
    if (err == null || err.isEmpty) return const SizedBox.shrink();
    return Text(err, style: AuthText.error, textAlign: TextAlign.left);
  }

  Widget _eyeButton(bool obscured, VoidCallback onTap) {
    // H5 .eye-toggle：38×38 靠右，19px 图标；去掉 IconButton 默认 48px 约束
    return IconButton(
      icon: Icon(
        obscured ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        size: 19,
        color: AuthColors.gray400,
      ),
      onPressed: onTap,
      padding: const EdgeInsets.only(left: 8, right: 6),
      constraints: const BoxConstraints(minWidth: 0, minHeight: 0),
    );
  }

  Widget _buildAccountField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildInput(
          controller: _accountCtrl,
          hint: '请输入账号',
          icon: Icons.person_outline,
          hasError: _accountErr != null,
          onChanged: (_) => setState(() => _accountErr = null),
        ),
        const SizedBox(height: 6),
        _errorLine(_accountErr),
      ],
    );
  }

  Widget _buildPasswordField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildInput(
          controller: _passwordCtrl,
          hint: '请输入密码',
          icon: Icons.lock_outline,
          obscure: _obscure,
          hasError: _passwordErr != null,
          onChanged: (_) => setState(() => _passwordErr = null),
          suffix: _eyeButton(_obscure, () => setState(() => _obscure = !_obscure)),
        ),
        const SizedBox(height: 6),
        // H5 .input-meta：min-height 18，左错误、右忘记密码
        SizedBox(
          height: 18,
          child: Row(
            children: [
              Expanded(child: _errorLine(_passwordErr)),
              TextButton(
                onPressed: () => _toast('找回密码功能待接入'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('忘记密码？', style: AuthText.forgot),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRegAccountField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildInput(
          controller: _regAccountCtrl,
          hint: '商户名 / 手机号',
          icon: Icons.person_outline,
          hasError: _regAccountErr != null,
          onChanged: (_) => setState(() => _regAccountErr = null),
        ),
        const SizedBox(height: 6),
        _errorLine(_regAccountErr),
      ],
    );
  }

  Widget _buildRegPwdField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildInput(
          controller: _regPwdCtrl,
          hint: '请输入密码',
          icon: Icons.lock_outline,
          obscure: _regObscure1,
          hasError: _regPwdErr != null,
          onChanged: (_) => setState(() => _regPwdErr = null),
          suffix: _eyeButton(_regObscure1, () => setState(() => _regObscure1 = !_regObscure1)),
        ),
        const SizedBox(height: 6),
        _errorLine(_regPwdErr),
      ],
    );
  }

  Widget _buildRegPwd2Field() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildInput(
          controller: _regPwd2Ctrl,
          hint: '请再次输入密码',
          icon: Icons.lock_outline,
          obscure: _regObscure2,
          hasError: _regPwd2Err != null,
          onChanged: (_) => setState(() => _regPwd2Err = null),
          suffix: _eyeButton(_regObscure2, () => setState(() => _regObscure2 = !_regObscure2)),
        ),
        const SizedBox(height: 6),
        _errorLine(_regPwd2Err),
      ],
    );
  }

  Widget _buildInput({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    bool obscure = false,
    bool hasError = false,
    Widget? suffix,
    ValueChanged<String>? onChanged,
  }) {
    // 原版 .input-field：高 44px、圆角 12、图标 left14/18px、文字左缘 44px
    final borderColor = hasError ? AuthColors.red400 : AuthColors.gray200;
    final focusColor = hasError ? AuthColors.red500 : AuthColors.brand600;
    return SizedBox(
      height: 44,
      child: TextField(
        controller: controller,
        obscureText: obscure,
        onChanged: onChanged,
        style: AuthText.input,
        decoration: InputDecoration(
          // 非 dense：minContainerHeight 取 48，被外层 44 高约束裁到 44，
          // 有无 suffix 图标（密码框）都保持同一 44 高度（dense 时无 suffix 会缩成行高）
          isDense: false,
          hintText: hint,
          hintStyle: AuthText.placeholder,
          filled: true,
          fillColor: AuthColors.inputFill,
          prefixIcon: Padding(
            padding: const EdgeInsets.only(left: 14, right: 12),
            child: Icon(icon, size: 18, color: AuthColors.gray400),
          ),
          // 默认 48px 最小约束会把 44px 输入框撑爆（真实字体下 4.4px 溢出根源）
          prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
          suffixIcon: suffix,
          suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
          contentPadding:
              const EdgeInsets.only(left: 0, right: 14, top: 0, bottom: 0),
          border: _inputBorder(borderColor, 1),
          enabledBorder: _inputBorder(borderColor, 1),
          focusedBorder: _inputBorder(focusColor, 1),
        ),
      ),
    );
  }

  OutlineInputBorder _inputBorder(Color color, double width) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: color, width: width),
    );
  }

  // ============ 按钮 ============
  Widget _buildLoginButton() {
    return _buildButton(
      label: '进入工作台',
      loading: _loading,
      success: _success,
      onPressed: _doLogin,
    );
  }

  Widget _buildRegisterButton() {
    return _buildButton(
      label: '注册并进入',
      loading: _loading,
      success: _success,
      onPressed: _doRegister,
    );
  }

  Widget _buildButton({
    required String label,
    required bool loading,
    required bool success,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      height: 48,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: success
              ? AuthColors.buttonSuccessGradient
              : AuthColors.buttonGradient,
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: (success ? AuthColors.green500 : AuthColors.brand600)
                  .withValues(alpha: 0.25),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
            BoxShadow(
              color: (success ? AuthColors.green500 : AuthColors.brand600)
                  .withValues(alpha: 0.08),
              blurRadius: 32,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ElevatedButton(
          onPressed: loading || success ? null : onPressed,
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.transparent,
            shadowColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: loading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                )
              : success
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: const [
                        Icon(Icons.check, color: Colors.white, size: 20),
                      ],
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(label, style: AuthText.button),
                        const SizedBox(width: 8),
                        // 原 .btn-arrow：三角形箭头
                        CustomPaint(
                          size: const Size(6, 8),
                          painter: _ArrowPainter(),
                        ),
                      ],
                    ),
        ),
      ),
    );
  }

  Widget _buildSwitchRow() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          _isRegister ? '已有账号？' : '还没有账号？',
          style: AuthText.switchText,
        ),
        TextButton(
          onPressed: () => setState(() {
            _isRegister = !_isRegister;
            _success = false;
            _regAccountErr = null;
            _regPwdErr = null;
            _regPwd2Err = null;
          }),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Text(_isRegister ? '返回登录' : '立即注册', style: AuthText.switchLink),
        ),
      ],
    );
  }

  // ============ 交互逻辑 ============
  void _doLogin() {
    final account = _accountCtrl.text.trim();
    final password = _passwordCtrl.text;
    setState(() {
      _accountErr = account.isEmpty ? '请输入账号' : null;
      _passwordErr = password.isEmpty ? '请输入密码' : null;
    });
    if (_accountErr != null || _passwordErr != null) return;

    setState(() => _loading = true);
    Future<void>.delayed(const Duration(milliseconds: 700), () {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _success = true;
      });
      Future<void>.delayed(const Duration(milliseconds: 500), () {
        if (mounted) widget.onLoginSuccess();
      });
    });
  }

  void _doRegister() {
    final account = _regAccountCtrl.text.trim();
    final pwd = _regPwdCtrl.text;
    final pwd2 = _regPwd2Ctrl.text;
    setState(() {
      _regAccountErr = account.isEmpty ? '请输入账号' : null;
      _regPwdErr = pwd.isEmpty ? '请输入密码' : null;
      _regPwd2Err = (pwd.isNotEmpty && pwd != pwd2) ? '两次密码不一致' : null;
    });
    if (_regAccountErr != null || _regPwdErr != null || _regPwd2Err != null) {
      return;
    }

    setState(() => _loading = true);
    Future<void>.delayed(const Duration(milliseconds: 700), () {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _isRegister = false;
      });
      _toast('注册成功，请登录');
    });
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: AuthText.toast),
        backgroundColor: AuthColors.toastFill,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 1600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  /// 逐行入场包装（对应 .st-el 的 opacity + translateY）
  Widget _staged(int i, Widget child) {
    final anim = _rowAnim(i);
    return AnimatedBuilder(
      animation: anim,
      builder: (context, _) {
        final v = anim.value;
        return Opacity(
          opacity: v,
          child: Transform.translate(
            offset: Offset(0, (1 - v) * 14),
            child: child,
          ),
        );
      },
    );
  }
}

/// 按钮三角箭头（原 .btn-arrow）
class _ArrowPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xBFFFFFFF)
      ..style = PaintingStyle.fill;
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, size.height / 2)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _ArrowPainter old) => false;
}


/// 登录页静态背景（复用启动页背景器，无动画）