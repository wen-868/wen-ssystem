/// ZXForm Engine — 原生登录/注册页（1:1 复刻原 HTML）
///
/// 结构：品牌区（logo + 品牌名 + 渐变分隔线）→ 标题 → 输入框 → 忘记密码 →
/// 按钮（加载/成功态）→ 切换入口 → 底部版权行。严格对齐原文件 DOM/CSS。
/// Hero logo 承接启动页飞行；登录成功回调进入工作台。Dart 2.17 兼容。

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../api/zx_auth_service.dart';
import '../render/zx_theme.dart';
import '../sync/sync_service.dart';
import 'splash_page.dart';
import 'zx_auth_theme.dart';
import 'zx_background.dart';
import 'zx_logo_painter.dart';
import 'zx_ink_text.dart';
import 'zx_legal_document_page.dart';

/// 启动页→登录页 morph-flight 转场路由标记（RouteSettings.arguments）
const String kMorphFlightRouteArg = 'morph-flight';

class LoginPage extends StatefulWidget {
  const LoginPage({
    Key? key,
    required this.onLoginSuccess,
    this.authService,
    this.initialNotice,
  }) : super(key: key);

  /// 登录成功回调，进入工作台
  final VoidCallback onLoginSuccess;

  /// 可注入认证服务（测试用）；为空时使用 [ZxSyncBootstrap.auth]。
  final ZxAuthService? authService;

  /// 启动校验失败但保留会话时的提示。
  final String? initialNotice;

  @override
  _LoginPageState createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> with TickerProviderStateMixin {
  /// H5 morph-flight：转场总时长 860ms，flight 期间隐藏 .auth-view/表单/品牌分隔线；
  /// 揭示时点 = 860 - 220（lead）= 640ms，然后 stageRows 逐行入场。
  int get _morphMs => ZxThemeCenter.tokens.motion.loginMorph.inMilliseconds;
  int get _revealAtMs => ZxThemeCenter.tokens.motion.loginReveal.inMilliseconds;

  late AnimationController _entryCtrl;
  late AnimationController _logoBreathCtrl; // logo 呼吸（原 loginLogoBreath）
  late AnimationController _shineCtrl; // 品牌名墨水流动（原 titleInkFlow）

  final TextEditingController _accountCtrl = TextEditingController();
  final TextEditingController _pwdCtrl = TextEditingController();
  final TextEditingController _regPwdCtrl = TextEditingController();
  final TextEditingController _regPwd2Ctrl = TextEditingController();

  bool _obscure = true;
  bool _regObscure1 = true;
  bool _regObscure2 = true;
  bool _isRegister = false;
  bool _loading = false;
  bool _success = false;

  String? _accountErr;
  String? _pwdErr;
  String? _regPwdErr;
  String? _regPwd2Err;

  // 真实注册所需字段（与后端 /api/tenant/register 字段对齐）。
  final TextEditingController _regCompanyCtrl = TextEditingController();
  final TextEditingController _regMobileCtrl = TextEditingController();
  final TextEditingController _regSmsCtrl = TextEditingController();
  final TextEditingController _mfaCtrl = TextEditingController();

  String? _regCompanyErr;
  String? _regMobileErr;
  String? _regSmsErr;
  String? _regAgreementErr;
  bool _regAgreed = false;
  bool _regSmsEnabled = false;
  bool _regConfigLoading = false;
  bool _regConfigReady = false;
  bool _sendingSms = false;
  String? _submitError;

  /// MFA 挑战令牌：非空时登录页进入动态码步骤。
  String? _mfaToken;
  String? _mfaErr;

  ZxAuthService get _auth => widget.authService ?? ZxSyncBootstrap.auth;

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
    _submitError = widget.initialNotice;
    unawaited(_loadRememberedAccount());
    // 登录页保持全屏（透明状态栏，内容铺满到状态栏下方）
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    // 不立即 forward：等路由转场到揭示时点（640ms）才启动逐行入场
    _entryCtrl = AnimationController(
      vsync: this,
      duration: ZxThemeCenter.tokens.motion.loginEntry,
    );
    // 原 loginLogoBreath：4s ease-in-out infinite alternate（translateY 0→-2px）
    _logoBreathCtrl = AnimationController(
      vsync: this,
      duration: ZxThemeCenter.tokens.motion.brandBreath,
    )..repeat(reverse: true);
    // 原 titleInkFlow：2.4s linear 无限循环高光带
    _shineCtrl = AnimationController(
      vsync: this,
      duration: ZxThemeCenter.tokens.motion.brandShine,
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
    _pwdCtrl.dispose();
    _regPwdCtrl.dispose();
    _regPwd2Ctrl.dispose();
    _regCompanyCtrl.dispose();
    _regMobileCtrl.dispose();
    _regSmsCtrl.dispose();
    _mfaCtrl.dispose();
    super.dispose();
  }

  /// 逐行入场动画：原 .st-el 每个 delay 175ms（--input-sd）
  Animation<double> _rowAnim(int i) => CurvedAnimation(
        parent: _entryCtrl,
        curve: Interval(
          (i * 0.09).clamp(0.0, 1.0).toDouble(),
          (0.4 + i * 0.09).clamp(0.0, 1.0).toDouble(),
          curve: ZxThemeCenter.tokens.motion.easeOut,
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
    final mfa = _mfaToken != null;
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
        if (mfa) ...[
          const SizedBox(height: 14),
          _staged(4, _buildMfaTip()),
          const SizedBox(height: 10),
          _staged(4, _buildMfaField()),
          const SizedBox(height: 6),
          _errorLine(_mfaErr),
          const SizedBox(height: 18),
          _staged(5, _buildMfaVerifyButton()),
          if (_submitError != null) ...[
            const SizedBox(height: 8),
            _staged(5, _buildFormError()),
          ],
          const SizedBox(height: 10),
          _staged(6, _buildMfaBackRow()),
        ] else ...[
          const SizedBox(height: 24),
          _staged(4, _buildLoginButton()),
          if (_submitError != null) ...[
            const SizedBox(height: 8),
            _staged(4, _buildFormError()),
          ],
          const SizedBox(height: 24),
          _staged(5, _buildSwitchRow()),
        ],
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
        _staged(2, _buildRegCompanyField()),
        const SizedBox(height: 13),
        _staged(3, _buildRegMobileField()),
        const SizedBox(height: 13),
        _staged(3, _buildRegPwdField()),
        const SizedBox(height: 13),
        _staged(4, _buildRegPwd2Field()),
        if (_regSmsEnabled) ...[
          const SizedBox(height: 13),
          _staged(5, _buildRegSmsField()),
        ],
        const SizedBox(height: 16),
        _staged(5, _buildRegAgreement()),
        const SizedBox(height: 16),
        _staged(5, _buildRegisterButton()),
        if (_submitError != null) ...[
          const SizedBox(height: 8),
          _staged(5, _buildFormError()),
        ],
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
      child: Text(text,
          style: AuthText.registerSubtitle, textAlign: TextAlign.center),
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
          controller: _pwdCtrl,
          hint: '请输入密码',
          icon: Icons.lock_outline,
          obscure: _obscure,
          hasError: _pwdErr != null,
          onChanged: (_) => setState(() => _pwdErr = null),
          suffix:
              _eyeButton(_obscure, () => setState(() => _obscure = !_obscure)),
        ),
        const SizedBox(height: 6),
        // H5 .input-meta：min-height 18，左错误、右忘记密码
        SizedBox(
          height: 18,
          child: Row(
            children: [
              Expanded(child: _errorLine(_pwdErr)),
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

  Widget _buildRegCompanyField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildInput(
          controller: _regCompanyCtrl,
          hint: '请输入商户名称',
          icon: Icons.storefront_outlined,
          hasError: _regCompanyErr != null,
          onChanged: (_) => setState(() => _regCompanyErr = null),
        ),
        const SizedBox(height: 6),
        _errorLine(_regCompanyErr),
      ],
    );
  }

  Widget _buildRegMobileField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildInput(
          controller: _regMobileCtrl,
          hint: '请输入手机号',
          icon: Icons.phone_iphone,
          keyboardType: TextInputType.phone,
          hasError: _regMobileErr != null,
          onChanged: (_) => setState(() => _regMobileErr = null),
        ),
        const SizedBox(height: 6),
        _errorLine(_regMobileErr),
      ],
    );
  }

  Widget _buildRegSmsField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _buildInput(
                controller: _regSmsCtrl,
                hint: '请输入验证码',
                icon: Icons.sms_outlined,
                keyboardType: TextInputType.number,
                hasError: _regSmsErr != null,
                onChanged: (_) => setState(() => _regSmsErr = null),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 44,
              child: TextButton(
                onPressed: _sendingSms ? null : _sendSmsCode,
                style: TextButton.styleFrom(
                  backgroundColor: AuthColors.inputFill,
                  foregroundColor: AuthColors.brand600,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  _sendingSms ? '发送中' : '获取验证码',
                  style: AuthText.switchLink.copyWith(fontSize: 13),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        _errorLine(_regSmsErr),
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
          suffix: _eyeButton(
              _regObscure1, () => setState(() => _regObscure1 = !_regObscure1)),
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
          suffix: _eyeButton(
              _regObscure2, () => setState(() => _regObscure2 = !_regObscure2)),
        ),
        const SizedBox(height: 6),
        _errorLine(_regPwd2Err),
      ],
    );
  }

  Widget _buildRegAgreement() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 32,
              height: 32,
              child: Semantics(
                key: const ValueKey('reg-agreement-semantics'),
                label: '我已阅读并同意《用户协议》和《隐私政策》',
                checked: _regAgreed,
                onTap: _toggleAgreement,
                child: ExcludeSemantics(
                  child: Checkbox(
                    key: const ValueKey('reg-agreement-checkbox'),
                    value: _regAgreed,
                    onChanged: (_) => _toggleAgreement(),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    activeColor: AuthColors.brand600,
                    side:
                        const BorderSide(color: AuthColors.gray300, width: 1.2),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('我已阅读并同意', style: AuthText.agreement),
                  _agreementLink('《用户协议》', ZxLegalDocumentType.terms),
                  Text('和', style: AuthText.agreement),
                  _agreementLink('《隐私政策》', ZxLegalDocumentType.privacy),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        _errorLine(_regAgreementErr),
      ],
    );
  }

  Widget _agreementLink(String label, ZxLegalDocumentType document) {
    return GestureDetector(
      key: ValueKey('reg-agreement-link-${document.name}'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        FocusManager.instance.primaryFocus?.unfocus();
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ZxLegalDocumentPage(document: document),
          ),
        );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Text(label, style: AuthText.agreementLink),
      ),
    );
  }

  void _toggleAgreement() {
    setState(() {
      _regAgreed = !_regAgreed;
      _regAgreementErr = null;
    });
  }

  Widget _buildInput({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    bool obscure = false,
    bool hasError = false,
    Widget? suffix,
    ValueChanged<String>? onChanged,
    TextInputType? keyboardType,
  }) {
    // 原版 .input-field：高 44px、圆角 12、图标 left14/18px、文字左缘 44px
    final borderColor = hasError ? AuthColors.red400 : AuthColors.gray200;
    final focusColor = hasError ? AuthColors.red500 : AuthColors.brand600;
    return SizedBox(
      height: 44,
      child: TextField(
        controller: controller,
        obscureText: obscure,
        keyboardType: keyboardType,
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
          prefixIconConstraints:
              const BoxConstraints(minWidth: 0, minHeight: 0),
          suffixIcon: suffix,
          suffixIconConstraints:
              const BoxConstraints(minWidth: 0, minHeight: 0),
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
      label: '提交注册申请',
      loading: _loading,
      success: _success,
      onPressed: _doRegister,
    );
  }

  Widget _buildMfaTip() {
    return Text(
      '该账号已开启双因素认证，请输入动态验证码',
      style: AuthText.switchText,
      textAlign: TextAlign.center,
    );
  }

  Widget _buildMfaField() {
    return _buildInput(
      controller: _mfaCtrl,
      hint: '请输入 6 位动态验证码',
      icon: Icons.verified_user_outlined,
      keyboardType: TextInputType.number,
      hasError: _mfaErr != null,
      onChanged: (_) => setState(() => _mfaErr = null),
    );
  }

  Widget _buildMfaVerifyButton() {
    return _buildButton(
      label: '验证并进入',
      loading: _loading,
      success: _success,
      onPressed: _doVerifyMfa,
    );
  }

  Widget _buildMfaBackRow() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text('更换账号重新登录？', style: AuthText.switchText),
        TextButton(
          onPressed: _loading ? null : _backToPassword,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Text('返回登录', style: AuthText.switchLink),
        ),
      ],
    );
  }

  Widget _buildFormError() {
    final msg = _submitError;
    if (msg == null || msg.isEmpty) return const SizedBox.shrink();
    return Text(msg, style: AuthText.error, textAlign: TextAlign.center);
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
          onPressed: _toggleMode,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child:
              Text(_isRegister ? '返回登录' : '立即注册', style: AuthText.switchLink),
        ),
      ],
    );
  }

  // ============ 交互逻辑 ============
  Future<void> _doLogin() async {
    if (_loading) return;
    final account = _accountCtrl.text.trim();
    final pwd = _pwdCtrl.text;
    setState(() {
      _accountErr = account.isEmpty ? '请输入账号' : null;
      _pwdErr = pwd.isEmpty ? '请输入密码' : null;
      _submitError = null;
    });
    if (_accountErr != null || _pwdErr != null) return;

    setState(() {
      _loading = true;
      _success = false;
    });
    final outcome = await _auth.login(username: account, pwd: pwd);
    if (!mounted) return;
    if (outcome.isSuccess) {
      _onAuthSuccess();
    } else if (outcome.isMfaRequired) {
      setState(() {
        _loading = false;
        _mfaToken = outcome.mfaToken;
        _mfaErr = null;
        _mfaCtrl.clear();
        _submitError = null;
      });
    } else {
      setState(() {
        _loading = false;
        _submitError = outcome.errorMessage ?? '登录失败，请稍后重试';
      });
    }
  }

  Future<void> _doVerifyMfa() async {
    if (_loading) return;
    final code = _mfaCtrl.text.trim();
    final token = _mfaToken;
    if (token == null) return;
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _mfaErr = '请输入 6 位动态验证码');
      return;
    }
    setState(() {
      _loading = true;
      _success = false;
      _mfaErr = null;
      _submitError = null;
    });
    final outcome = await _auth.verifyMfa(mfaToken: token, code: code);
    if (!mounted) return;
    if (outcome.isSuccess) {
      _onAuthSuccess();
    } else {
      setState(() {
        _loading = false;
        if (outcome.unauthorized) {
          _mfaToken = null;
          _submitError = outcome.errorMessage ?? '登录已失效，请重新登录';
        } else {
          _mfaErr = outcome.errorMessage ?? '验证失败，请稍后重试';
        }
      });
    }
  }

  void _backToPassword() {
    setState(() {
      _mfaToken = null;
      _mfaErr = null;
      _mfaCtrl.clear();
      _submitError = null;
    });
  }

  void _onAuthSuccess() {
    setState(() {
      _loading = false;
      _success = true;
      _submitError = null;
      _mfaToken = null;
    });
    // 成功态停留 500ms 仅作成功反馈动画，不承担任何认证判定。
    Future<void>.delayed(ZxThemeCenter.tokens.motion.loginSuccessHold, () {
      if (mounted) widget.onLoginSuccess();
    });
  }

  void _toggleMode() {
    setState(() {
      _isRegister = !_isRegister;
      _success = false;
      _loading = false;
      _submitError = null;
      _regConfigReady = false;
      _regCompanyErr = null;
      _regMobileErr = null;
      _regPwdErr = null;
      _regPwd2Err = null;
      _regSmsErr = null;
      _regAgreementErr = null;
      _regAgreed = false;
    });
    if (_isRegister) {
      unawaited(_loadRegisterConfig());
    }
  }

  Future<void> _loadRegisterConfig() async {
    if (_regConfigLoading) return;
    setState(() {
      _regConfigLoading = true;
      _regConfigReady = false;
      _submitError = null;
    });
    final result = await _auth.fetchRegisterConfig();
    if (!mounted) return;
    setState(() {
      _regConfigLoading = false;
      if (result.success) {
        _regConfigReady = true;
        _regSmsEnabled = result.smsVerifyEnabled;
      } else {
        _regConfigReady = false;
        _regSmsEnabled = false;
        _submitError = result.errorMessage ?? '暂时无法获取注册配置，请稍后重试';
      }
    });
  }

  Future<void> _sendSmsCode() async {
    if (_sendingSms) return;
    final mobile = _regMobileCtrl.text.trim();
    setState(() {
      _regMobileErr = mobile.isEmpty ? '请输入手机号' : null;
      _submitError = null;
    });
    if (_regMobileErr != null) return;
    setState(() => _sendingSms = true);
    final result = await _auth.sendRegisterSmsCode(mobile);
    if (!mounted) return;
    setState(() => _sendingSms = false);
    if (result.success) {
      _toast(result.message ?? '验证码已发送');
    } else {
      setState(() => _submitError = result.message ?? '验证码发送失败，请稍后重试');
    }
  }

  Future<void> _doRegister() async {
    if (_loading) return;
    final company = _regCompanyCtrl.text.trim();
    final mobile = _regMobileCtrl.text.trim();
    final pwd = _regPwdCtrl.text;
    final pwd2 = _regPwd2Ctrl.text;
    final sms = _regSmsCtrl.text.trim();
    setState(() {
      _regCompanyErr = company.isEmpty ? '请输入商户名称' : null;
      _regMobileErr = mobile.isEmpty ? '请输入手机号' : null;
      _regPwdErr = pwd.isEmpty ? '请输入密码' : null;
      _regPwd2Err = (pwd.isNotEmpty && pwd != pwd2) ? '两次密码不一致' : null;
      _regSmsErr = (_regSmsEnabled && sms.isEmpty) ? '请输入验证码' : null;
      _regAgreementErr = _regAgreed ? null : '请先阅读并同意《用户协议》和《隐私政策》';
      _submitError = null;
    });
    if (_regCompanyErr != null ||
        _regMobileErr != null ||
        _regPwdErr != null ||
        _regPwd2Err != null ||
        _regSmsErr != null ||
        _regAgreementErr != null) {
      return;
    }
    if (!_regConfigReady) {
      setState(() => _submitError = '暂时无法获取注册配置，请稍后重试');
      return;
    }
    setState(() {
      _loading = true;
      _success = false;
    });
    final outcome = await _auth.register(
      companyName: company,
      // 注册页不再单独收集联系人与管理员账号：手机号即联系人与管理员登录账号。
      contactPerson: mobile,
      contactMobile: mobile,
      adminUsername: mobile,
      adminPassword: pwd,
      smsCode: _regSmsEnabled ? sms : null,
    );
    if (!mounted) return;
    if (outcome.success) {
      setState(() {
        _loading = false;
        _success = false;
        _isRegister = false;
        _regConfigReady = false;
        _regPwdCtrl.clear();
        _regPwd2Ctrl.clear();
        _regSmsCtrl.clear();
        _regAgreed = false;
        _regAgreementErr = null;
        _submitError = null;
      });
      _accountCtrl.text = mobile;
      _toast(outcome.message ?? '申请已提交，请等待审核');
    } else {
      setState(() {
        _loading = false;
        _submitError = outcome.message ?? '提交失败，请稍后重试';
      });
    }
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: AuthText.toast),
        backgroundColor: AuthColors.toastFill,
        behavior: SnackBarBehavior.floating,
        duration: ZxThemeCenter.tokens.motion.snackbar,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Future<void> _loadRememberedAccount() async {
    final remembered = await _auth.readRememberedAccount();
    if (!mounted || remembered == null || remembered.isEmpty) return;
    if (_accountCtrl.text.trim().isNotEmpty) return;
    _accountCtrl.text = remembered;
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
