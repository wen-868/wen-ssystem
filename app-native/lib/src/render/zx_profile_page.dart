import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/zx_auth_service.dart';
import '../api/zx_api_client.dart';
import '../api/zx_shell_api.dart';
import '../sync/sync_service.dart';
import 'zx_form_primitives.dart';
import 'zx_theme.dart';

/// 与 H5 profile.vue 同源：营业时间只有在服务端成功返回后才展示，
/// 未读取时显示“状态未知”，避免把未知状态硬编码成“营业中”。
String zxBusinessStatusLabel({
  required bool known,
  required bool loading,
  required String hours,
  DateTime? now,
}) {
  if (!known) return loading ? '加载中' : '状态未知';
  final raw = hours.trim();
  if (raw.isEmpty) return '休息中';
  final match = RegExp(
    r'(\d{1,2})\s*[:：]\s*(\d{2})\s*[-~—至到]\s*(\d{1,2})\s*[:：]\s*(\d{2})',
  ).firstMatch(raw);
  if (match == null) return '休息中';
  final start = int.parse(match.group(1)!) * 60 + int.parse(match.group(2)!);
  final end = int.parse(match.group(3)!) * 60 + int.parse(match.group(4)!);
  final current = now ?? DateTime.now();
  final minute = current.hour * 60 + current.minute;
  final open = end > start
      ? minute >= start && minute < end
      : minute >= start || minute < end;
  return open ? '营业中' : '休息中';
}

const List<BoxShadow> _profileCardShadow = <BoxShadow>[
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
];

const BoxDecoration _profileCardDecoration = BoxDecoration(
  color: Colors.white,
  border: Border.fromBorderSide(
      BorderSide(color: ZxColors.cardBorder, width: 0.52)),
  boxShadow: _profileCardShadow,
);

class ZxProfilePage extends StatefulWidget {
  final void Function(String path) onNavigate;
  final ZxShellApi? api;
  final ZxAuthService? authService;
  final VoidCallback? onLoggedOut;
  final VoidCallback? onSessionExpired;

  const ZxProfilePage({
    Key? key,
    required this.onNavigate,
    this.api,
    this.authService,
    this.onLoggedOut,
    this.onSessionExpired,
  }) : super(key: key);

  @override
  State<ZxProfilePage> createState() => _ZxProfilePageState();
}

class _ZxProfilePageState extends State<ZxProfilePage> {
  late final ZxShellApi _api =
      widget.api ?? ZxShellApi(client: ZxSyncBootstrap.runtime.apiClient);
  late final ZxAuthService _auth = widget.authService ?? ZxSyncBootstrap.auth;

  bool _loading = true;
  String? _error;
  ZxShellProfile? _profile;

  bool _extrasLoading = true;
  String? _extrasNotice;
  String _companyName = '';
  bool _businessHoursKnown = false;
  String _businessHours = '';

  bool _loggingOut = false;
  String? _logoutError;
  bool _logoutConfirmVisible = false;

  static const Map<String, String> _menuRoutes = <String, String>{
    '企业信息': '/pages-sub/admin/stores/stores',
    '员工管理': '/pages-sub/admin/admin/employees',
    '岗位管理': '/pages-sub/admin/roles/roles',
    '营业时间': '/pages-sub/admin/stores/business-hours',
    '系统设置': '/pages-sub/admin/settings/settings',
    '消息推送': '/pages/notifications/notifications',
    '客服帮助': '/pages/ai-chat/ai-chat?scene=service',
    'AI 设置': '/pages/ai-chat/ai-chat',
    '关于': '/pages-sub/settings/about',
  };

  static const Map<String, List<String>> _menuPermissions =
      <String, List<String>>{
    '员工管理': <String>['system:user:create', 'system:user:edit'],
    '岗位管理': <String>['system:role:create', 'system:role:edit'],
  };

  static const Map<String, List<String>> _shortcutPermissions =
      <String, List<String>>{
    '库存预警': <String>['inventory:adjust'],
    '对账': <String>['report:finance'],
  };

  bool _canEntry(List<String>? codes) {
    if (codes == null || codes.isEmpty) return true;
    final held = _auth.state.user?.permissions;
    if (held == null) return false;
    bool matches(String required) {
      if (held.contains('*')) return true;
      final colon = required.indexOf(':');
      if (colon > 0 && held.contains('${required.substring(0, colon)}:*')) {
        return true;
      }
      final start = required.lastIndexOf(':') + 1;
      if (start > 0 && held.contains('*:${required.substring(start)}')) {
        return true;
      }
      return held.contains(required);
    }

    return codes.every(matches);
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
      _extrasLoading = true;
      _extrasNotice = null;
      _businessHoursKnown = false;
      _businessHours = '';
      _companyName = '';
    });
    try {
      final profile = await _api.fetchProfile();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _profile = profile;
      });
      unawaited(_loadExtras());
    } on ZxApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        await _auth.expireSession();
        if (!mounted) return;
      }
      setState(() {
        _loading = false;
        _error = e.userMessage;
      });
      if (e.isUnauthorized) widget.onSessionExpired?.call();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '网络异常，请稍后重试';
      });
    }
  }

  Future<void> _loadExtras() async {
    if (!mounted) return;
    setState(() {
      _extrasLoading = true;
      _extrasNotice = null;
    });
    try {
      final extras = await _api.fetchProfileExtras();
      if (!mounted) return;
      setState(() {
        _extrasLoading = false;
        _companyName = extras.companyName;
        _businessHoursKnown = extras.businessHours.known;
        _businessHours = extras.businessHours.hours;
        _extrasNotice = extras.notice;
      });
    } on ZxApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        await _auth.expireSession();
        if (!mounted) return;
        widget.onSessionExpired?.call();
        return;
      }
      setState(() {
        _extrasLoading = false;
        _businessHoursKnown = false;
        _businessHours = '';
        _extrasNotice = retailShopConfigNotice(e.userMessage);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _extrasLoading = false;
        _businessHoursKnown = false;
        _businessHours = '';
        _extrasNotice = retailShopConfigNotice('');
      });
    }
  }

  Future<void> _logout() async {
    if (_loggingOut) return;
    setState(() {
      _loggingOut = true;
      _logoutError = null;
    });
    try {
      await _auth.logout();
      if (!mounted) return;
      setState(() => _loggingOut = false);
      widget.onLoggedOut?.call();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loggingOut = false;
        _logoutError = '退出失败，请稍后重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return _ProfilePageIn(
      child: SafeArea(
        bottom: false,
        child: ColoredBox(
          key: const ValueKey('profile-page'),
          color: Colors.white,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(),
              Expanded(
                child: SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  padding: const EdgeInsets.only(bottom: 70.72),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_extrasNotice != null) _configNotice(_extrasNotice!),
                      if (_loading)
                        _statePanel(label: '加载中…')
                      else if (_error != null)
                        _accountErrorPanel()
                      else ...[
                        _accountCard(_profile!),
                        _shortcuts(),
                        _menuSection(
                          '门店管理',
                          const <String>['企业信息', '员工管理', '岗位管理', '营业时间'],
                          animationDelay: 120,
                        ),
                        _menuSection(
                          '系统',
                          const <String>['系统设置', '消息推送', '客服帮助', 'AI 设置', '关于'],
                          animationDelay: 150,
                        ),
                        _logoutButton(),
                        const SizedBox(height: 20.8),
                      ],
                      if (_error != null) _logoutButton(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Container(
      key: const ValueKey('profile-header'),
      height: 45.76,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: Color(0x0F000000), width: 0.52),
        ),
      ),
      child: const Text(
        '我的',
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: ZxColors.gray900,
          height: 1.25,
        ),
      ),
    );
  }

  Widget _configNotice(String notice) {
    return Container(
      key: const ValueKey('profile-config-notice'),
      margin: const EdgeInsets.fromLTRB(12.48, 0, 12.48, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12.48, vertical: 8.32),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16.64),
        border: Border.all(color: ZxColors.cardBorder, width: 0.52),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(
              notice,
              style: const TextStyle(
                fontSize: 13,
                color: ZxColors.gray500,
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            key: const ValueKey('profile-config-retry'),
            behavior: HitTestBehavior.opaque,
            onTap: _extrasLoading ? null : _loadExtras,
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Text(
                '重试',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: ZxColors.primary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statePanel({required String label}) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12.48, 0, 12.48, 8.32),
      padding: const EdgeInsets.symmetric(horizontal: 12.48, vertical: 12.48),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16.64),
        border: Border.all(color: ZxColors.cardBorder, width: 0.52),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 13, color: ZxColors.gray500),
      ),
    );
  }

  Widget _accountErrorPanel() {
    return Container(
      key: const ValueKey('profile-account-error'),
      margin: const EdgeInsets.fromLTRB(12.48, 0, 12.48, 8.32),
      padding: const EdgeInsets.symmetric(horizontal: 12.48, vertical: 8.32),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16.64),
        border: Border.all(color: ZxColors.cardBorder, width: 0.52),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  '账号信息加载失败',
                  style: TextStyle(
                    fontSize: 13,
                    color: ZxColors.gray500,
                    height: 1.4,
                  ),
                ),
              ),
              GestureDetector(
                key: const ValueKey('profile-account-retry'),
                behavior: HitTestBehavior.opaque,
                onTap: _load,
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    '重试',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: ZxColors.primary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if ((_error ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                _error!,
                style: const TextStyle(
                  fontSize: 13,
                  color: ZxColors.gray500,
                  height: 1.4,
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _roleText(ZxShellProfile profile) {
    const labels = <String, String>{
      'SUPER_ADMIN': '超级管理员',
      'ADMIN': '管理员',
      'STORE_MANAGER': '店长',
      'STAFF': '员工',
    };
    final raw = profile.role.trim();
    if (raw.isEmpty) return '';
    return labels[raw.toUpperCase()] ?? raw;
  }

  String _userName(ZxShellProfile profile) {
    final raw = profile.realName.trim();
    return raw.isEmpty ? '未登录' : raw;
  }

  String _initialChar(String userName) {
    final trimmed = userName.trim();
    if (trimmed.isEmpty || trimmed == '未登录') return 'U';
    return trimmed.characters.first;
  }

  Widget _accountCard(ZxShellProfile profile) {
    final roleText = _roleText(profile);
    final userName = _userName(profile);
    final isSuperAdmin = roleText == '超级管理员';
    final lineName =
        isSuperAdmin ? userName : (roleText.isNotEmpty ? roleText : userName);
    final storeName = profile.storeName.trim();
    final companyName = _companyName.trim();
    final lineSub = isSuperAdmin
        ? (companyName.isNotEmpty ? companyName : storeName)
        : userName;
    final statusText = zxBusinessStatusLabel(
      known: _businessHoursKnown,
      loading: _extrasLoading,
      hours: _businessHours,
    );
    final isOpen = statusText == '营业中';
    final avatarChar = _initialChar(userName);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12.48, 12.48, 12.48, 0),
      child: _ProfileEnterIn(
        key: const ValueKey('profile-enter-card'),
        delayMillis: 60,
        child: ZxPressable(
          key: const ValueKey('profile-account-card'),
          pressedScale: 0.985,
          onTap: () => widget.onNavigate('/pages/profile/edit'),
          child: Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 18.72, vertical: 16.64),
            decoration: _profileCardDecoration.copyWith(
              borderRadius: BorderRadius.circular(24.96),
            ),
            child: Row(
              children: [
                Container(
                  key: const ValueKey('profile-avatar'),
                  width: 56.16,
                  height: 56.16,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[Color(0xFF60A5FA), Color(0xFFE0E7FF)],
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: Color(0x332563EB),
                        blurRadius: 12.48,
                        offset: Offset(0, 4.16),
                      ),
                    ],
                  ),
                  child: Text(
                    avatarChar,
                    style: const TextStyle(
                      color: ZxColors.primary,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 16.64),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        lineName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          color: ZxColors.textPrimary,
                          letterSpacing: -0.2,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 2.08),
                      Text(
                        lineSub,
                        style: const TextStyle(
                          fontSize: 13,
                          color: ZxColors.gray500,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  key: const ValueKey('profile-business-status'),
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12.48, vertical: 4.16),
                  decoration: BoxDecoration(
                    color:
                        isOpen ? const Color(0xFFECFDF5) : ZxColors.background,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color:
                          isOpen ? const Color(0x1A059669) : ZxColors.gray300,
                      width: 0.52,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _ProfilePulseDot(
                        key: const ValueKey('profile-status-dot'),
                        color:
                            isOpen ? const Color(0xFF047857) : ZxColors.gray500,
                      ),
                      const SizedBox(width: 5.2),
                      Text(
                        statusText,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: isOpen
                              ? const Color(0xFF047857)
                              : ZxColors.gray500,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _shortcuts() {
    final allItems = <_ProfileShortcut>[
      const _ProfileShortcut(
        label: '工作记录',
        icon: 'prf-work',
        iconColor: ZxColors.primary,
        route: '/pages/todos/todos',
      ),
      const _ProfileShortcut(
        label: '库存预警',
        icon: 'prf-todo',
        iconColor: ZxColors.primary,
        route: '/pages-sub/product/stock-warning/stock-warning',
      ),
      const _ProfileShortcut(
        label: '对账',
        icon: 'prf-recon',
        iconColor: Color(0xFFC8803A),
        route: '/pages-sub/finance/reconciliation/reconciliation',
      ),
      const _ProfileShortcut(
        label: '打印设置',
        icon: 'prf-print',
        iconColor: ZxColors.gray500,
        route: '/pages-sub/admin/print/print-settings',
      ),
    ];
    final items = allItems
        .where((item) => _canEntry(_shortcutPermissions[item.label]))
        .toList(growable: false);

    final slots = List<Widget>.generate(4, (index) {
      if (index >= items.length) return const SizedBox.shrink();
      final item = items[index];
      return Expanded(
        child: ZxPressable(
          key: ValueKey('profile-shortcut-${item.label}'),
          pressedScale: 0.94,
          onTap: () => widget.onNavigate(item.route),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 39.52,
                height: 39.52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(12.48),
                ),
                child: _ProfileSvgIcon(
                  name: item.icon,
                  size: 20.8,
                  color: item.iconColor,
                ),
              ),
              const SizedBox(height: 8.32),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: ZxColors.gray600,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      );
    });

    return Padding(
      padding: const EdgeInsets.fromLTRB(12.48, 12.48, 12.48, 0),
      child: Container(
        key: const ValueKey('profile-shortcuts'),
        padding: const EdgeInsets.symmetric(horizontal: 8.32, vertical: 18.72),
        decoration: _profileCardDecoration.copyWith(
          borderRadius: BorderRadius.circular(20.8),
        ),
        child: Row(children: slots),
      ),
    );
  }

  Widget _menuSection(
    String title,
    List<String> items, {
    required int animationDelay,
  }) {
    final visibleItems = items
        .where((item) => _canEntry(_menuPermissions[item]))
        .toList(growable: false);
    if (visibleItems.isEmpty) return const SizedBox.shrink();
    final rows = <Widget>[];
    for (var index = 0; index < visibleItems.length; index++) {
      final label = visibleItems[index];
      rows.add(
        _ProfilePressRow(
          key: ValueKey('profile-menu-$label'),
          showDivider: index != visibleItems.length - 1,
          onTap: () {
            final route = _menuRoutes[label];
            if (route != null) {
              widget.onNavigate(route);
            } else {
              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                const SnackBar(content: Text('该功能暂不可用')),
              );
            }
          },
          child: Row(
            children: [
              _menuIcon(label),
              const SizedBox(width: 10.4),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: ZxColors.textPrimary,
                  ),
                ),
              ),
              const Text(
                '›',
                style: TextStyle(
                  fontSize: 17,
                  height: 1,
                  color: ZxColors.gray300,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12.48, 18.72, 12.48, 0),
      child: _ProfileEnterIn(
        key: ValueKey('profile-enter-section-$title'),
        delayMillis: animationDelay,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4.16, 0, 0, 10.4),
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: ZxColors.gray500,
                  letterSpacing: 0.52,
                ),
              ),
            ),
            Container(
              key: ValueKey('profile-section-$title'),
              decoration: _profileCardDecoration.copyWith(
                borderRadius: BorderRadius.circular(20.8),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(children: rows),
            ),
          ],
        ),
      ),
    );
  }

  Widget _menuIcon(String label) {
    if (label == 'AI 设置') {
      return Container(
        width: 37.44,
        height: 37.44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12.48),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[ZxColors.primary, ZxColors.primaryActive],
          ),
        ),
        child: const Text(
          'AI',
          style: TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w700,
            height: 1,
          ),
        ),
      );
    }

    late String icon;
    late Color iconColor;
    late Color background;
    switch (label) {
      case '企业信息':
        icon = 'prf-store';
        iconColor = ZxColors.primary;
        background = ZxColors.background;
        break;
      case '员工管理':
      case '岗位管理':
        icon = 'prf-staff';
        iconColor = ZxColors.primary;
        background = ZxColors.background;
        break;
      case '营业时间':
        icon = 'prf-clock';
        iconColor = ZxColors.gray500;
        background = ZxColors.background;
        break;
      case '系统设置':
        icon = 'prf-setting';
        iconColor = ZxColors.primary;
        background = ZxColors.primarySoft;
        break;
      case '消息推送':
        icon = 'prf-consume';
        iconColor = ZxColors.primary;
        background = ZxColors.background;
        break;
      case '客服帮助':
        icon = 'prf-service';
        iconColor = ZxColors.primary;
        background = ZxColors.primarySoft;
        break;
      case '关于':
        icon = 'prf-close';
        iconColor = ZxColors.primary;
        background = ZxColors.background;
        break;
      default:
        icon = 'prf-capital';
        iconColor = ZxColors.gray500;
        background = ZxColors.background;
    }
    return Container(
      width: 37.44,
      height: 37.44,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12.48),
      ),
      child: _ProfileSvgIcon(name: icon, size: 20.8, color: iconColor),
    );
  }

  Widget _logoutButton() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12.48, 20.8, 12.48, 0),
      child: Column(
        children: [
          _ProfileLogoutButton(
            key: const ValueKey('profile-logout-button'),
            label: _logoutConfirmVisible ? '确认退出' : '退出登录',
            enabled: !_loggingOut,
            onTap: () {
              if (!_logoutConfirmVisible) {
                setState(() => _logoutConfirmVisible = true);
                return;
              }
              setState(() => _logoutConfirmVisible = false);
              unawaited(_logout());
            },
          ),
          if (_logoutConfirmVisible)
            Container(
              key: const ValueKey('profile-logout-confirm'),
              width: double.infinity,
              margin: const EdgeInsets.only(top: 8.32),
              padding:
                  const EdgeInsets.symmetric(horizontal: 12.48, vertical: 10.4),
              decoration: BoxDecoration(
                color: ZxColors.dangerSoft,
                borderRadius: BorderRadius.circular(10.4),
              ),
              child: const Text(
                '将同时清除本机记住的账号密码，下次需重新输入。再点一次确认退出。',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: ZxColors.danger,
                ),
              ),
            ),
          if (_logoutError != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _logoutError!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  color: ZxColors.danger,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ProfileShortcut {
  const _ProfileShortcut({
    required this.label,
    required this.icon,
    required this.iconColor,
    required this.route,
  });

  final String label;
  final String icon;
  final Color iconColor;
  final String route;
}

/// 逐路径复刻 H5 `/static/icons/prf-*.svg`，避免不同平台的 Material 图标字形漂移。
class _ProfileSvgIcon extends StatelessWidget {
  const _ProfileSvgIcon({
    required this.name,
    required this.color,
    this.size = 20.8,
  });

  final String name;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      key: ValueKey('profile-svg-$name'),
      size: Size.square(size),
      painter: _ProfileSvgIconPainter(name: name, color: color),
    );
  }
}

class _ProfileSvgIconPainter extends CustomPainter {
  const _ProfileSvgIconPainter({required this.name, required this.color});

  final String name;
  final Color color;

  static const String _printerPath =
      'M6 18H4a2 2 0 01-2-2v-5a2 2 0 012-2h16a2 2 0 012 2v5a2 2 0 01-2 2h-2';
  static const String _homePath =
      'M3 9.5L12 3l9 6.5V20a2 2 0 01-2 2H5a2 2 0 01-2-2V9.5z';
  static const String _storePath = 'M17 21v-2a4 4 0 00-4-4H5a4 4 0 00-4 4v2';
  static const String _staffPath =
      'M10.29 3.86L1.82 18a2 2 0 001.71 3h16.94a2 2 0 001.71-3'
      'L13.71 3.86a2 2 0 00-3.42 0z';
  static const String _settingPath =
      'M19.4 15a1.65 1.65 0 00.33 1.82l.06.06a2 2 0 010 2.83 2 2 0 01'
      '-2.83 0l-.06-.06a1.65 1.65 0 00-1.82-.33 1.65 1.65 0 00-1 1.51'
      'V21a2 2 0 01-2 2 2 2 0 01-2-2v-.09A1.65 1.65 0 009 19.4a1.65 '
      '1.65 0 00-1.82.33l-.06.06a2 2 0 01-2.83 0 2 2 0 010-2.83l.06-.06'
      'A1.65 1.65 0 004.68 15a1.65 1.65 0 00-1.51-1H3a2 2 0 01-2-2 '
      '2 2 0 012-2h.09A1.65 1.65 0 004.6 9a1.65 1.65 0 00-.33-1.82l-.06'
      '-.06a2 2 0 012.83-2.83l.06.06A1.65 1.65 0 009 4.68a1.65 1.65 0 '
      '001-1.51V3a2 2 0 014 0v.09a1.65 1.65 0 001 1.51 1.65 1.65 0 001.82'
      '-.33l.06-.06a2 2 0 012.83 2.83l-.06.06A1.65 1.65 0 0019.4 9a1.65 '
      '1.65 0 001.51 1H21a2 2 0 012 2 2 2 0 01-2 2h-.09a1.65 1.65 0 00'
      '-1.51 1z';
  static const String _servicePath = 'M9.09 9a3 3 0 015.83 1c0 2-3 3-3 3';
  static const String _bellPath = 'M18 8A6 6 0 006 8c0 7-3 9-3 9h18s-3-2-3-9';
  static const String _clapperPath = 'M13.73 21a2 2 0 01-3.46 0';

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 24;
    canvas.save();
    canvas.scale(scale, scale);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (name) {
      case 'prf-work':
      case 'prf-member':
      case 'prf-clock':
        _circle(canvas, 12, 12, 10, paint);
        _polyline(canvas, paint, const <Offset>[
          Offset(12, 6),
          Offset(12, 12),
          Offset(16, 14),
        ]);
        break;
      case 'prf-recon':
      case 'prf-capital':
        _roundedRect(canvas, const Rect.fromLTWH(2, 3, 20, 14), 2, paint);
        _line(canvas, 8, 21, 16, 21, paint);
        _line(canvas, 12, 17, 12, 21, paint);
        break;
      case 'prf-print':
      case 'prf-consume':
        _polyline(canvas, paint, const <Offset>[
          Offset(6, 9),
          Offset(6, 2),
          Offset(18, 2),
          Offset(18, 9),
        ]);
        _path(canvas, _printerPath, paint);
        _rect(canvas, const Rect.fromLTWH(6, 14, 12, 8), paint);
        break;
      case 'prf-todo':
        _path(canvas, _homePath, paint);
        break;
      case 'prf-store':
        _path(canvas, _storePath, paint);
        _circle(canvas, 9, 7, 4, paint);
        break;
      case 'prf-staff':
        _path(canvas, _staffPath, paint);
        _line(canvas, 12, 9, 12, 13, paint);
        _line(canvas, 12, 17, 12.01, 17, paint);
        break;
      case 'prf-setting':
        _circle(canvas, 12, 12, 3, paint);
        _path(canvas, _settingPath, paint);
        break;
      case 'prf-service':
        _circle(canvas, 12, 12, 10, paint);
        _path(canvas, _servicePath, paint);
        _line(canvas, 12, 17, 12.01, 17, paint);
        break;
      case 'prf-close':
        _path(canvas, _bellPath, paint);
        _path(canvas, _clapperPath, paint);
        break;
    }

    canvas.restore();
  }

  void _path(Canvas canvas, String data, Paint paint) {
    canvas.drawPath(_SvgPathParser(data).parse(), paint);
  }

  void _line(
    Canvas canvas,
    double x1,
    double y1,
    double x2,
    double y2,
    Paint paint,
  ) {
    canvas.drawLine(Offset(x1, y1), Offset(x2, y2), paint);
  }

  void _circle(
      Canvas canvas, double cx, double cy, double radius, Paint paint) {
    canvas.drawCircle(Offset(cx, cy), radius, paint);
  }

  void _rect(Canvas canvas, Rect rect, Paint paint) {
    canvas.drawRect(rect, paint);
  }

  void _roundedRect(Canvas canvas, Rect rect, double radius, Paint paint) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      paint,
    );
  }

  void _polyline(Canvas canvas, Paint paint, List<Offset> points) {
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _ProfileSvgIconPainter oldDelegate) {
    return oldDelegate.name != name || oldDelegate.color != color;
  }
}

/// 只解析 H5 profile 图标所需的 SVG path 子集（含紧凑 0/1 弧标志）。
class _SvgPathParser {
  _SvgPathParser(this.source);

  final String source;
  int _index = 0;

  Path parse() {
    final path = Path();
    var current = Offset.zero;
    var subpath = Offset.zero;
    Offset? lastCubicControl;
    var previousWasCubic = false;
    String? command;

    while (true) {
      _skipSeparators();
      if (_index >= source.length) break;
      final char = source[_index];
      if (_isCommand(char)) {
        command = char;
        _index++;
      } else if (command == null) {
        throw FormatException('SVG path missing command', source, _index);
      }

      final relative = command == command.toLowerCase();
      switch (command.toUpperCase()) {
        case 'M':
          var point = _point(relative ? current : Offset.zero);
          path.moveTo(point.dx, point.dy);
          current = point;
          subpath = point;
          command = relative ? 'l' : 'L';
          previousWasCubic = false;
          lastCubicControl = null;
        case 'L':
          current = _point(relative ? current : Offset.zero);
          path.lineTo(current.dx, current.dy);
          previousWasCubic = false;
          lastCubicControl = null;
        case 'H':
          final x = _number() + (relative ? current.dx : 0);
          current = Offset(x, current.dy);
          path.lineTo(current.dx, current.dy);
          previousWasCubic = false;
          lastCubicControl = null;
        case 'V':
          final y = _number() + (relative ? current.dy : 0);
          current = Offset(current.dx, y);
          path.lineTo(current.dx, current.dy);
          previousWasCubic = false;
          lastCubicControl = null;
        case 'C':
          final base = relative ? current : Offset.zero;
          final control1 = _point(base);
          final control2 = _point(base);
          final end = _point(base);
          path.cubicTo(
            control1.dx,
            control1.dy,
            control2.dx,
            control2.dy,
            end.dx,
            end.dy,
          );
          current = end;
          lastCubicControl = control2;
          previousWasCubic = true;
        case 'S':
          final base = relative ? current : Offset.zero;
          final control1 = previousWasCubic && lastCubicControl != null
              ? current * 2 - lastCubicControl
              : current;
          final control2 = _point(base);
          final end = _point(base);
          path.cubicTo(
            control1.dx,
            control1.dy,
            control2.dx,
            control2.dy,
            end.dx,
            end.dy,
          );
          current = end;
          lastCubicControl = control2;
          previousWasCubic = true;
        case 'A':
          final rx = _number().abs();
          final ry = _number().abs();
          _number();
          final largeArc = _flag() == 1;
          final clockwise = _flag() == 1;
          final end = _point(relative ? current : Offset.zero);
          if (rx == 0 || ry == 0) {
            path.lineTo(end.dx, end.dy);
          } else if ((rx - ry).abs() < 0.0001) {
            path.arcToPoint(
              end,
              radius: Radius.circular(rx),
              largeArc: largeArc,
              clockwise: clockwise,
            );
          } else {
            path.lineTo(end.dx, end.dy);
          }
          current = end;
          previousWasCubic = false;
          lastCubicControl = null;
        case 'Z':
          path.close();
          current = subpath;
          command = null;
          previousWasCubic = false;
          lastCubicControl = null;
        default:
          throw FormatException(
              'Unsupported SVG command $command', source, _index);
      }
    }
    return path;
  }

  Offset _point(Offset base) {
    return base + Offset(_number(), _number());
  }

  double _number() {
    _skipSeparators();
    final match = _numberPattern.matchAsPrefix(source, _index);
    if (match == null) {
      throw FormatException('Expected SVG number', source, _index);
    }
    _index = match.end;
    return double.parse(match.group(0)!);
  }

  int _flag() {
    _skipSeparators();
    if (_index >= source.length) {
      throw FormatException('Expected SVG arc flag', source, _index);
    }
    final char = source[_index++];
    if (char != '0' && char != '1') {
      throw FormatException('Invalid SVG arc flag', source, _index - 1);
    }
    return char == '1' ? 1 : 0;
  }

  void _skipSeparators() {
    while (_index < source.length) {
      final code = source.codeUnitAt(_index);
      if (code == 0x20 ||
          code == 0x09 ||
          code == 0x0A ||
          code == 0x0D ||
          code == 0x2C) {
        _index++;
      } else {
        break;
      }
    }
  }

  static bool _isCommand(String char) {
    final code = char.codeUnitAt(0);
    return (code >= 0x41 && code <= 0x5A) || (code >= 0x61 && code <= 0x7A);
  }

  static final RegExp _numberPattern = RegExp(
    r'[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?',
  );
}

class _ProfilePageIn extends StatefulWidget {
  final Widget child;

  const _ProfilePageIn({Key? key, required this.child}) : super(key: key);

  @override
  State<_ProfilePageIn> createState() => _ProfilePageInState();
}

class _ProfilePageInState extends State<_ProfilePageIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: ZxMotion.enter),
  )..forward();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final opacity = Tween<double>(begin: 0.35, end: 1).animate(
      CurvedAnimation(parent: _ctrl, curve: ZxMotion.easeEnter),
    );
    return FadeTransition(opacity: opacity, child: widget.child);
  }
}

class _ProfileEnterIn extends StatefulWidget {
  final Widget child;
  final int delayMillis;

  const _ProfileEnterIn({
    Key? key,
    required this.child,
    this.delayMillis = 0,
  }) : super(key: key);

  @override
  State<_ProfileEnterIn> createState() => _ProfileEnterInState();
}

class _ProfileEnterInState extends State<_ProfileEnterIn>
    with SingleTickerProviderStateMixin {
  late final int _totalMillis = ZxMotion.enter + widget.delayMillis;
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _totalMillis),
  );
  late final Animation<double> _animation = CurvedAnimation(
    parent: _controller,
    curve: Interval(
      widget.delayMillis / _totalMillis,
      1,
      curve: ZxMotion.easeEnter,
    ),
  );

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, child) {
        final value = _animation.value;
        return Opacity(
          opacity: 0.35 + (1 - 0.35) * value,
          child: Transform.translate(
            offset: Offset(0, 8 * (1 - value)),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

class _ProfilePulseDot extends StatefulWidget {
  final Color color;

  const _ProfilePulseDot({
    Key? key,
    required this.color,
  }) : super(key: key);

  @override
  State<_ProfilePulseDot> createState() => _ProfilePulseDotState();
}

class _ProfilePulseDotState extends State<_ProfilePulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final phase =
            (1 - (2 * _controller.value - 1).abs()).clamp(0.0, 1.0).toDouble();
        return Opacity(
          opacity: 0.3 + 0.7 * phase,
          child: child,
        );
      },
      child: Container(
        width: 6.24,
        height: 6.24,
        decoration: BoxDecoration(
          color: widget.color,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

class _ProfilePressRow extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final bool showDivider;

  const _ProfilePressRow({
    Key? key,
    required this.child,
    required this.onTap,
    required this.showDivider,
  }) : super(key: key);

  @override
  State<_ProfilePressRow> createState() => _ProfilePressRowState();
}

class _ProfilePressRowState extends State<_ProfilePressRow> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onTapDown: (_) => _setPressed(true),
      onTapUp: (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? 0.985 : 1,
        duration: const Duration(milliseconds: ZxMotion.micro),
        curve: ZxMotion.easeOut,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: ZxMotion.fast),
          curve: ZxMotion.easeOut,
          padding: const EdgeInsets.all(12.48),
          decoration: BoxDecoration(
            color: _pressed ? ZxColors.background : Colors.transparent,
            border: widget.showDivider
                ? const Border(
                    bottom: BorderSide(color: ZxColors.black04, width: 0.52),
                  )
                : null,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

class _ProfileLogoutButton extends StatefulWidget {
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  const _ProfileLogoutButton({
    Key? key,
    required this.label,
    required this.enabled,
    required this.onTap,
  }) : super(key: key);

  @override
  State<_ProfileLogoutButton> createState() => _ProfileLogoutButtonState();
}

class _ProfileLogoutButtonState extends State<_ProfileLogoutButton> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.enabled ? widget.onTap : null,
      onTapDown: widget.enabled ? (_) => _setPressed(true) : null,
      onTapUp: widget.enabled ? (_) => _setPressed(false) : null,
      onTapCancel: widget.enabled ? () => _setPressed(false) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: ZxMotion.micro),
        curve: ZxMotion.easeOut,
        height: 45.76,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _pressed ? ZxColors.dangerSoft : Colors.white,
          borderRadius: BorderRadius.circular(22.88),
          border: Border.all(color: ZxColors.dangerSoft, width: 1.04),
          boxShadow: _profileCardShadow,
        ),
        child: Text(
          widget.label,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w500,
            color: ZxColors.danger,
          ),
        ),
      ),
    );
  }
}
