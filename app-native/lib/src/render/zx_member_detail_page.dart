/// 原生「会员表单」页面（对齐 H5 `pages-sub/marketing/member/member-detail.vue`）
///
/// 支持查看 / 编辑已有会员，以及 `new=1` 新增会员：
/// 概览、基本信息、会员等级、标签与备注、状态设置、历史单据；
/// 查看态底部「充值 / 调整积分 / 修改」，编辑态「取消 / 保存」，
/// 充值 / 调整积分弹窗与历史单据底部详情浮层。

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/zx_api_client.dart';
import '../api/zx_auth_service.dart';
import '../api/zx_master_api.dart';
import '../hybrid/platform_capabilities.dart';
import '../sync/sync_service.dart';
import 'zx_form_field.dart' show ZxBoundTextField;
import 'zx_form_primitives.dart';
import 'zx_form_sheets.dart';
import 'zx_theme.dart';

class ZxMemberLevel {
  final String name;
  final int minPoints;
  final bool active;

  const ZxMemberLevel(this.name, this.minPoints, {this.active = true});
}

class ZxMemberOrder {
  final String billNo;
  final double receivableAmount;
  final double receivedAmount;
  final String collectionStatus;
  final String businessStatus;
  final String createdAt;

  const ZxMemberOrder({
    required this.billNo,
    required this.receivableAmount,
    this.receivedAmount = 0,
    this.collectionStatus = '',
    this.businessStatus = '',
    required this.createdAt,
  });

  ZxMemberOrder copy() => ZxMemberOrder(
        billNo: billNo,
        receivableAmount: receivableAmount,
        receivedAmount: receivedAmount,
        collectionStatus: collectionStatus,
        businessStatus: businessStatus,
        createdAt: createdAt,
      );
}

class ZxMember {
  int id;
  String name;
  String mobile;
  String customerType; // RETAIL | WHOLESALE
  String levelName;
  int status; // 1 正常 / 0 已冻结
  int availablePoints;
  int totalPoints;
  double balance;
  double totalSpent;
  String? lastConsumeAt;
  String? createdAt;
  String cardNo;
  String contact;
  String gender; // 男 / 女 / 未填写
  String birthday;
  String province;
  String city;
  String district;
  String address;
  String tags;
  String remark;
  List<ZxMemberOrder> orders;

  ZxMember({
    required this.id,
    required this.name,
    required this.mobile,
    this.customerType = 'RETAIL',
    this.levelName = '',
    this.status = 1,
    this.availablePoints = 0,
    this.totalPoints = 0,
    this.balance = 0,
    this.totalSpent = 0,
    this.lastConsumeAt,
    this.createdAt,
    this.cardNo = '',
    this.contact = '',
    this.gender = '未填写',
    this.birthday = '',
    this.province = '',
    this.city = '',
    this.district = '',
    this.address = '',
    this.tags = '',
    this.remark = '',
    List<ZxMemberOrder>? orders,
  }) : orders = orders ?? <ZxMemberOrder>[];

  ZxMember copy() => ZxMember(
        id: id,
        name: name,
        mobile: mobile,
        customerType: customerType,
        levelName: levelName,
        status: status,
        availablePoints: availablePoints,
        totalPoints: totalPoints,
        balance: balance,
        totalSpent: totalSpent,
        lastConsumeAt: lastConsumeAt,
        createdAt: createdAt,
        cardNo: cardNo,
        contact: contact,
        gender: gender,
        birthday: birthday,
        province: province,
        city: city,
        district: district,
        address: address,
        tags: tags,
        remark: remark,
        orders: orders.map((o) => o.copy()).toList(),
      );
}

List<ZxMember> _zxInitialMembers() => [
      ZxMember(
        id: 1,
        name: '默认零售客户',
        mobile: '13900000000',
        customerType: 'RETAIL',
        levelName: '普通会员',
        status: 1,
        availablePoints: 120,
        totalPoints: 120,
        balance: 0,
        totalSpent: 0,
        gender: '未填写',
      ),
      ZxMember(
        id: 2,
        name: '默认批发客户',
        mobile: '13900000001',
        customerType: 'WHOLESALE',
        levelName: '批发客户',
        status: 1,
        availablePoints: 0,
        totalPoints: 0,
        balance: 0,
        totalSpent: 0,
        gender: '未填写',
      ),
      ZxMember(
        id: 3,
        name: '张先生',
        mobile: '13700137003',
        customerType: 'RETAIL',
        levelName: '银牌会员',
        status: 1,
        availablePoints: 260,
        totalPoints: 320,
        balance: 150.5,
        totalSpent: 1280,
        lastConsumeAt: '2026-12-20 16:45:00',
        createdAt: '2025-06-18 10:20:00',
        cardNo: '8801 2345 6789',
        contact: '张伟',
        gender: '男',
        birthday: '1990-01-01',
        province: '广东省',
        city: '广州市',
        district: '白云区',
        address: '机场路 88 号',
        tags: '重点客户,高频复购,月结客户',
        remark: '送货前电话联系，优先上午配送',
        orders: const [
          ZxMemberOrder(
            billNo: 'XS202612200011',
            receivableAmount: 780,
            receivedAmount: 780,
            collectionStatus: 'PAID',
            businessStatus: 'COMPLETED',
            createdAt: '2026-12-20 16:45:00',
          ),
          ZxMemberOrder(
            billNo: 'XS202612180014',
            receivableAmount: 500,
            receivedAmount: 200,
            collectionStatus: 'PARTIAL',
            businessStatus: 'COMPLETED',
            createdAt: '2026-12-18 10:15:00',
          ),
        ],
      ),
    ];

final List<ZxMember> zxMemberStore = _zxInitialMembers();

/// 测试 / 演示数据复位（示例主数据）。
void zxResetMemberDemoData() {
  zxMemberStore
    ..clear()
    ..addAll(_zxInitialMembers());
}

class ZxMemberDetailPage extends StatefulWidget {
  final int memberId;
  final bool isNew;
  final VoidCallback? onBack;
  final ZxMasterApi? api;
  final ZxAuthService? authService;
  final VoidCallback? onSessionExpired;

  const ZxMemberDetailPage({
    Key? key,
    this.memberId = 0,
    this.isNew = false,
    this.onBack,
    this.api,
    this.authService,
    this.onSessionExpired,
  }) : super(key: key);

  @override
  State<ZxMemberDetailPage> createState() => _ZxMemberDetailPageState();
}

class _ZxMemberDetailPageState extends State<ZxMemberDetailPage>
    with SingleTickerProviderStateMixin {
  static const List<String> _suggestedTagPool = [
    '重点客户',
    '高频复购',
    '价格敏感',
    '需配送',
    '月结客户',
    '新客户',
  ];

  late final AnimationController _enterCtrl;
  late final Animation<double> _enterAnim;
  final TextEditingController _tagCtrl = TextEditingController();

  ZxMember? _member;
  bool _isNew = false;
  bool _editMode = false;
  bool _editDirty = false;
  String? _invalidField;

  String _efCustomerType = 'RETAIL';
  String _efCardNo = '';
  String _efName = '';
  String _efContact = '';
  String _efMobile = '';
  String _efGender = '未填写';
  String _efBirthday = '';
  String _efProvince = '';
  String _efCity = '';
  String _efDistrict = '';
  String _efAddress = '';
  String _efRemark = '';
  String _efTags = '';

  String _dialogType = ''; // recharge | points
  String _dlgInput = '';
  bool _docSheetVisible = false;
  String? _error;
  /// 真实会员等级配置（GET /api/admin/members/levels/config）；不再使用示例等级表。
  List<ZxMemberLevel> _levels = const <ZxMemberLevel>[];

  late final ZxMasterApi _api =
      widget.api ?? ZxMasterApi(client: ZxSyncBootstrap.runtime.apiClient);
  late final ZxAuthService _auth = widget.authService ?? ZxSyncBootstrap.auth;

  @override
  void initState() {
    super.initState();
    _enterCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _enterAnim = CurvedAnimation(
      parent: _enterCtrl,
      curve: const Cubic(0.22, 0.61, 0.36, 1.0),
    );
    _enterCtrl.forward();
    _initMember();
  }

  @override
  void didUpdateWidget(covariant ZxMemberDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.memberId != widget.memberId ||
        oldWidget.isNew != widget.isNew) {
      _initMember();
    }
  }

  void _initMember() {
    _isNew = widget.isNew;
    _editDirty = false;
    _invalidField = null;
    _dialogType = '';
    _dlgInput = '';
    _docSheetVisible = false;
    _error = null;
    _levels = const <ZxMemberLevel>[];
    _tagCtrl.clear();
    unawaited(_fetchLevels());
    if (_isNew) {
      final blank = ZxMember(
        id: 0,
        name: '',
        mobile: '',
        customerType: 'RETAIL',
        levelName: '普通会员',
        status: 1,
        gender: '未填写',
      );
      _member = blank;
      _editMode = true;
      _fillEditForm(blank);
    } else {
      _member = null;
      _editMode = false;
      unawaited(_fetchMember());
    }
  }

  Future<void> _fetchMember() async {
    try {
      final data = await _api.fetchMember(widget.memberId);
      if (!mounted) return;
      setState(() {
        _member = _mapMember(data);
        _fillEditForm(_member!);
        _error = null;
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
        _member = null;
        // 404 为「会员不存在」空态，不属于加载失败错误态
        _error = (e.httpStatus == 404 || e.code == '404') ? null : e.userMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _member = null;
        _error = '加载失败，请稍后重试';
      });
    }
  }

  /// 读取真实会员等级配置；401 走统一 expireSession 收口，其他失败保持空配置
  /// 并由会员自身 levelName 兜底（不再回退示例等级表）。
  Future<void> _fetchLevels() async {
    try {
      final rows = await _api.fetchMemberLevels();
      if (!mounted) return;
      setState(() {
        _levels = rows
            .map((l) =>
                ZxMemberLevel(l.levelName, l.minPoints, active: l.active))
            .toList();
      });
    } on ZxApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        await _auth.expireSession();
        if (!mounted) return;
        widget.onSessionExpired?.call();
      }
    } catch (_) {
      // 等级配置失败不阻断会员详情；保留 levelName 兜底。
    }
  }

  ZxMember _mapMember(ZxMasterMemberData d) {
    return ZxMember(
      id: d.id,
      name: d.name,
      mobile: d.mobile,
      customerType: d.customerType,
      levelName: d.levelName,
      status: d.status,
      availablePoints: d.availablePoints,
      totalPoints: d.totalPoints,
      balance: d.balance,
      totalSpent: d.totalSpent,
      lastConsumeAt: d.lastConsumeAt,
      createdAt: d.createdAt,
      cardNo: d.cardNo,
      contact: d.contact,
      gender: d.gender,
      birthday: d.birthday,
      province: d.province,
      city: d.city,
      district: d.district,
      address: d.address,
      tags: d.tags,
      remark: d.remark,
      orders: d.orders
          .map((o) => ZxMemberOrder(
                billNo: o.billNo,
                receivableAmount: o.receivableAmount,
                receivedAmount: o.receivedAmount,
                collectionStatus: o.collectionStatus,
                businessStatus: o.businessStatus,
                createdAt: o.createdAt,
              ))
          .toList(),
    );
  }

  @override
  void dispose() {
    _enterCtrl.dispose();
    _tagCtrl.dispose();
    super.dispose();
  }

  void _fillEditForm(ZxMember m) {
    _efCustomerType =
        m.customerType.toUpperCase() == 'WHOLESALE' ? 'WHOLESALE' : 'RETAIL';
    _efCardNo = m.cardNo;
    _efName = m.name;
    _efContact = m.contact;
    _efMobile = m.mobile;
    _efGender = _normalizeGender(m.gender);
    _efBirthday = m.birthday;
    _efProvince = m.province;
    _efCity = m.city;
    _efDistrict = m.district;
    _efAddress = m.address;
    _efRemark = m.remark;
    _efTags = m.tags;
    _tagCtrl.clear();
  }

  String _normalizeGender(String v) {
    final s = v.trim();
    final upper = s.toUpperCase();
    // 后端 t_member.gender 为 tinyint(4)：请求/回读值是 1/2；H5 展示是 男/女。
    if (s == '男' || s == '1' || upper == 'M' || upper == 'MALE') return '男';
    if (s == '女' || s == '2' || upper == 'F' || upper == 'FEMALE') return '女';
    return '未填写';
  }

  void _markDirty() {
    _editDirty = true;
    _invalidField = null;
  }

  // ===== 数据派生 =====
  String get _effectiveCustomerType =>
      _editMode ? _efCustomerType : (_member?.customerType ?? 'RETAIL');
  bool get _isWholesale => _effectiveCustomerType.toUpperCase() == 'WHOLESALE';
  List<ZxMemberLevel> get _sortedLevels =>
      _levels.where((l) => l.active).toList()
        ..sort((a, b) => a.minPoints.compareTo(b.minPoints));
  int get _availablePoints => _member?.availablePoints ?? 0;
  int get _pointBase => _member?.totalPoints ?? 0;

  ZxMemberLevel? get _currentLevel {
    if (_isWholesale) return null;
    ZxMemberLevel? cur;
    for (final l in _sortedLevels) {
      if (_pointBase >= l.minPoints) {
        cur = l;
      } else {
        break;
      }
    }
    return cur;
  }

  ZxMemberLevel? get _nextLevel {
    if (_isWholesale) return null;
    for (final l in _sortedLevels) {
      if (_pointBase < l.minPoints) return l;
    }
    return null;
  }

  String get _currentLevelName {
    if (_isWholesale) return '批发客户';
    final cur = _currentLevel;
    if (cur != null) return cur.name;
    final name = _member?.levelName ?? '';
    return name.isEmpty ? '普通会员' : name;
  }

  int get _levelPercent {
    if (_isWholesale) return 100;
    final cur = _currentLevel;
    final next = _nextLevel;
    if (cur == null || next == null) return 100;
    final span = next.minPoints - cur.minPoints;
    if (span <= 0) return 0;
    final p = ((_pointBase - cur.minPoints) / span * 100).round();
    return p.clamp(0, 100).toInt();
  }

  int get _levelRemain {
    final next = _nextLevel;
    if (next == null) return 0;
    final v = next.minPoints - _pointBase;
    return v < 0 ? 0 : v;
  }

  String get _ruleText =>
      _sortedLevels.map((l) => '${l.name} ${l.minPoints}+').join('　');

  String get _avatarText {
    final name = _member?.name ?? '';
    return name.isEmpty ? '会' : name.substring(0, 1);
  }

  String get _typeLabel => _isWholesale ? '批发客户' : '零售客户';

  String get _editStatusText {
    if (!_editMode) return '已保存';
    if (_isNew) return '未保存';
    return _editDirty ? '未保存' : '编辑中';
  }

  List<String> _splitTags(String raw) =>
      raw.split(',').map((t) => t.trim()).where((t) => t.isNotEmpty).toList();

  List<String> get _tagList =>
      _splitTags(_editMode ? _efTags : (_member?.tags ?? ''));

  List<String> get _suggestedTags {
    final current = _tagList;
    return _suggestedTagPool
        .where((t) => !current.contains(t))
        .take(4)
        .toList();
  }

  String get _fullAddress {
    final m = _member;
    if (m == null) return '';
    return [m.province, m.city, m.district, m.address]
        .where((s) => s.isNotEmpty)
        .join();
  }

  String _fmtMoney(num n) {
    final v = n.isFinite ? n : 0;
    final neg = v < 0;
    final raw = v.abs().toStringAsFixed(2);
    final parts = raw.split('.');
    final intPart = parts.first;
    final buf = StringBuffer();
    for (var i = 0; i < intPart.length; i++) {
      if (i > 0 && (intPart.length - i) % 3 == 0) buf.write(',');
      buf.write(intPart[i]);
    }
    return '${neg ? '-' : ''}$buf.${parts.last}';
  }

  String _formatDate(String? d) {
    if (d == null || d.isEmpty) return '';
    final s = d.replaceFirst('T', ' ');
    return s.length > 16 ? s.substring(0, 16) : s;
  }

  double get _avgOrder {
    final m = _member;
    if (m == null || m.orders.isEmpty) return 0;
    return (m.totalSpent / m.orders.length * 100).round() / 100;
  }

  String _orderStatusLabel(ZxMemberOrder o) {
    final s = o.businessStatus.toUpperCase();
    if (s == 'VOIDED') return '已作废';
    if (s == 'DRAFT') return '暂存';
    final c = o.collectionStatus.toUpperCase();
    if (c == 'PAID') return '已收款';
    if (c == 'PARTIAL') return '部分收款';
    return '待收款';
  }

  String _orderStatusType(ZxMemberOrder o) {
    final c = o.collectionStatus.toUpperCase();
    if (c == 'PAID') return 'success';
    if (c == 'PARTIAL') return 'warning';
    return 'default';
  }

  List<_MemberDocRow> get _docRows {
    final m = _member;
    if (m == null) return const [];
    return m.orders
        .map((o) => _MemberDocRow(
              no: o.billNo,
              date: _formatDate(o.createdAt),
              amount: o.receivableAmount,
              status: _orderStatusLabel(o),
              statusType: _orderStatusType(o),
              sub: '销售单',
            ))
        .toList();
  }

  // ===== 交互 =====
  void _goBack() {
    if (widget.onBack != null) {
      widget.onBack!();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _callPhone(String raw) async {
    final number = raw.trim();
    if (number.isEmpty) return;
    final result = await zxPlatformCapabilities.invoke(
      'phone.dial',
      <String, dynamic>{'phoneNumber': number},
    );
    if (!mounted || result['available'] == true) return;
    _toast(zxDialFailureMessage(result));
  }

  void _startEdit() {
    final m = _member;
    if (m == null) return;
    setState(() {
      _fillEditForm(m);
      _editMode = true;
      _editDirty = false;
      _invalidField = null;
    });
  }

  void _cancelEdit() {
    if (_isNew) {
      Future<void>.delayed(const Duration(milliseconds: 120), () {
        if (!mounted) return;
        _goBack();
      });
      return;
    }
    final m = _member;
    if (m == null) return;
    setState(() {
      _fillEditForm(m);
      _editMode = false;
      _editDirty = false;
      _invalidField = null;
    });
  }

  Future<void> _saveEdit() async {
    final m = _member;
    if (m == null) return;
    if (_efName.trim().isEmpty) {
      setState(() => _invalidField = 'name');
      return;
    }
    if (_efMobile.trim().isEmpty) {
      setState(() => _invalidField = 'mobile');
      return;
    }
    final tags = _splitTags(_efTags).join(',');
    final body = zxBuildMemberMutationBody(
      name: _efName,
      mobile: _efMobile,
      customerType: _efCustomerType,
      cardNo: _efCardNo,
      contact: _efContact,
      gender: _efGender,
      birthday: _efBirthday,
      province: _efProvince,
      city: _efCity,
      district: _efDistrict,
      address: _efAddress,
      tags: tags,
      remark: _efRemark,
    );
    try {
      final ZxMasterMemberData saved;
      if (_isNew) {
        final res = await _api.createMember(body);
        saved = res;
      } else {
        saved = await _api.updateMember(widget.memberId, body);
      }
      if (!mounted) return;
      setState(() {
        _member = _mapMember(saved);
        if (!_isNew) _fillEditForm(_member!);
        _editMode = _isNew ? true : false;
        _editDirty = false;
        _invalidField = null;
        _error = null;
      });
      if (_isNew) {
        // 对齐 H5 saveEdit(new)：成功后面板仍保持新增编辑态，600ms 后返回；
        // 无上一页（无可返回路由）时保持新增编辑态不回退为详情。
        Future<void>.delayed(const Duration(milliseconds: 600), () {
          if (!mounted) return;
          _goBack();
        });
      }
    } on ZxApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        await _auth.expireSession();
        if (!mounted) return;
        widget.onSessionExpired?.call();
        return;
      }
      _toast(e.userMessage);
    } catch (_) {
      if (!mounted) return;
      _toast('保存失败，请稍后重试');
    }
  }

  Future<void> _toggleStatus() async {
    final m = _member;
    if (m == null || !_editMode) return;
    final next = m.status == 1 ? 0 : 1;
    if (!_isNew) {
      try {
        final saved = await _api.updateMember(
          widget.memberId,
          <String, dynamic>{'status': next},
        );
        if (!mounted) return;
        setState(() {
          _member = _mapMember(saved);
          _editDirty = false;
        });
      } on ZxApiException catch (e) {
        if (!mounted) return;
        if (e.isUnauthorized) {
          await _auth.expireSession();
          if (!mounted) return;
          widget.onSessionExpired?.call();
          return;
        }
        _toast(e.userMessage);
        return;
      } catch (_) {
        if (!mounted) return;
        _toast('状态更新失败，请稍后重试');
        return;
      }
    } else {
      setState(() => m.status = next);
    }
    _toast(next == 1 ? '账户已恢复正常' : '账户已冻结');
  }

  void _addTag() {
    final v = _tagCtrl.text.trim();
    if (v.isEmpty) return;
    final list = _tagList;
    if (list.contains(v)) {
      _toast('标签已存在');
      return;
    }
    setState(() {
      _efTags = [...list, v].join(',');
      _tagCtrl.clear();
      _markDirty();
    });
  }

  void _addPresetTag(String tag) {
    final list = _tagList;
    if (list.contains(tag)) return;
    setState(() {
      _efTags = [...list, tag].join(',');
      _markDirty();
    });
  }

  void _removeTag(int index) {
    final list = _tagList;
    if (index < 0 || index >= list.length) return;
    setState(() {
      list.removeAt(index);
      _efTags = list.join(',');
      _markDirty();
    });
  }

  Future<void> _pickGender() async {
    final picked = await showZxPickerSheet<String>(
      context: context,
      title: '选择性别',
      options: const [
        ZxSheetOption<String>(title: '男', value: '男'),
        ZxSheetOption<String>(title: '女', value: '女'),
        ZxSheetOption<String>(title: '未填写', value: '未填写'),
      ],
      maxHeightFactor: 0.45,
    );
    if (picked != null) {
      setState(() {
        _efGender = picked;
        _markDirty();
      });
    }
  }

  void _openDialog(String type) {
    setState(() {
      _dialogType = type;
      _dlgInput = '';
    });
  }

  void _closeDialog() {
    setState(() {
      _dialogType = '';
      _dlgInput = '';
    });
  }

  Future<void> _confirmDialog() async {
    final m = _member;
    if (m == null) return;
    final raw = _dlgInput.trim();
    final v = double.tryParse(raw);
    if (raw.isEmpty || v == null || !v.isFinite) {
      _toast('请输入有效数值');
      return;
    }
    if (_dialogType == 'recharge') {
      if (v <= 0) {
        _toast('充值金额需大于 0');
        return;
      }
      try {
        final saved = await _api.rechargeMember(
          customerId: m.id,
          customerName: m.name,
          amount: v,
        );
        if (!mounted) return;
        setState(() {
          _member = _mapMember(saved);
          _fillEditForm(_member!);
          _dialogType = '';
          _dlgInput = '';
        });
      } on ZxApiException catch (e) {
        if (!mounted) return;
        if (e.isUnauthorized) {
          await _auth.expireSession();
          if (!mounted) return;
          widget.onSessionExpired?.call();
          return;
        }
        _toast(e.userMessage);
      } catch (_) {
        if (!mounted) return;
        _toast('充值失败，请稍后重试');
      }
      return;
    }
    final delta = v.round();
    if (_availablePoints + delta < 0) {
      _toast('积分不能为负数');
      return;
    }
    try {
      await _api.adjustMemberPoints(
        m.id,
        points: delta,
        type: 'ADJUST',
        remark: '会员管理手工调整',
      );
      final saved = await _api.fetchMember(m.id);
      if (!mounted) return;
      setState(() {
        _member = _mapMember(saved);
        _fillEditForm(_member!);
        _dialogType = '';
        _dlgInput = '';
      });
    } on ZxApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        await _auth.expireSession();
        if (!mounted) return;
        widget.onSessionExpired?.call();
        return;
      }
      _toast(e.userMessage);
    } catch (_) {
      if (!mounted) return;
      _toast('积分调整失败，请稍后重试');
    }
  }

  void _toast(String message, {bool success = false}) {
    if (!mounted) return;
    showZxToast(context, message, success: success);
  }

  // ===== 构建 =====
  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    return Scaffold(
      backgroundColor: ZxColors.background,
      body: Stack(
        children: [
          Column(
            children: [
              _buildHeader(),
              Expanded(
                child: _member == null
                    ? _buildMemberNotFound()
                    : AnimatedBuilder(
                        animation: _enterAnim,
                        builder: (_, child) => Opacity(
                          opacity: 0.35 + 0.65 * _enterAnim.value,
                          child: Transform.translate(
                            offset: Offset(0, 8 * (1 - _enterAnim.value)),
                            child: child,
                          ),
                        ),
                        child: SingleChildScrollView(
                          padding: EdgeInsets.only(bottom: 92 + bottom),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildOverview(),
                              _buildBasicInfo(),
                              _buildLevelCard(),
                              _buildTagsCard(),
                              _buildStatusCard(),
                              _buildHistoryCard(),
                              const SizedBox(height: 12.48),
                            ],
                          ),
                        ),
                      ),
              ),
            ],
          ),
          if (_member != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _buildActionBar(bottom),
            ),
          if (_dialogType.isNotEmpty) _buildDialog(),
          if (_docSheetVisible) _buildDocSheet(bottom),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    final title = _isNew ? '新增客户' : '客户详情';
    return Container(
      decoration: const BoxDecoration(
        color: ZxColors.surface,
        border: Border(
          bottom: BorderSide(color: Color(0x0F000000), width: 0.57),
        ),
      ),
      child: SafeArea(
        top: true,
        bottom: false,
        child: SizedBox(
          height: 45.76,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 2.08),
                  child: ZxPressable(
                    key: const ValueKey('member-back'),
                    pressedScale: 0.88,
                    onTap: _goBack,
                    child: const SizedBox(
                      width: 45,
                      height: 45,
                      child: Center(
                        child: Icon(Icons.arrow_back_ios_new,
                            size: 18, color: ZxColors.gray700),
                      ),
                    ),
                  ),
                ),
              ),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF1A1A1A),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMemberNotFound() {
    final error = _error;
    if (error != null && error.isNotEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20.8, vertical: 60),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, size: 36, color: ZxColors.gray300),
              const SizedBox(height: 10),
              Text(
                '会员信息加载失败',
                style: const TextStyle(
                    fontSize: 15, color: ZxColors.textPrimary),
              ),
              const SizedBox(height: 6),
              Text(
                error,
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 13, color: ZxColors.gray500),
              ),
              const SizedBox(height: 14),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => unawaited(_fetchMember()),
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: ZxColors.primary,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: const Text(
                    '重试',
                    style: TextStyle(fontSize: 14, color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return const Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 20.8, vertical: 80),
        child: Text(
          '会员不存在或已失效',
          style: TextStyle(fontSize: 15, color: ZxColors.gray400),
        ),
      ),
    );
  }

  Widget _group({
    required String title,
    String? suffix,
    required Widget child,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16.64, 12.48, 16.64, 0),
      child: Container(
        key: ValueKey('member-group-${title.isEmpty ? 'overview' : title}'),
        decoration: BoxDecoration(
          color: ZxColors.surface,
          borderRadius: BorderRadius.circular(16.64),
          boxShadow: const [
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
        ),
        clipBehavior: Clip.hardEdge,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16.64, 12.48, 16.64, 8.32),
                child: Row(
                  children: [
                    Container(
                      width: 3.12,
                      height: 12.48,
                      decoration: BoxDecoration(
                        color: ZxColors.primary,
                        borderRadius: BorderRadius.circular(2.08),
                      ),
                    ),
                    const SizedBox(width: 7.28),
                    Expanded(
                      child: Text(
                        '$title${suffix ?? ''}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: ZxColors.gray600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            child,
          ],
        ),
      ),
    );
  }

  Widget _badge(
    String text,
    Color bg,
    Color fg, {
    double fontSize = 11,
    double hPad = 8.32,
    double vPad = 2.08,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          color: fg,
          height: 1.1,
        ),
      ),
    );
  }

  Widget _buildOverview() {
    final m = _member!;
    final avatar = _avatarText;
    final name = m.name.isEmpty ? '会员' : m.name;
    final statusOn = m.status == 1;
    final editSaved = _editStatusText == '已保存';
    final levelName = _currentLevelName;
    return _group(
      title: '',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16.64, 14.56, 16.64, 14.56),
            child: Row(
              children: [
                Container(
                  width: 56.16,
                  height: 56.16,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: ZxColors.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    avatar,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 12.48),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w700,
                                color: ZxColors.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6.24),
                          _badge(levelName, ZxColors.primary, Colors.white),
                        ],
                      ),
                      const SizedBox(height: 4.16),
                      Wrap(
                        spacing: 6.24,
                        runSpacing: 4.16,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _badge(
                            _typeLabel,
                            _isWholesale
                                ? ZxColors.primarySoft
                                : ZxColors.warningSoft,
                            _isWholesale ? ZxColors.primary : ZxColors.warning,
                          ),
                          if (m.cardNo.isNotEmpty)
                            Text(
                              m.cardNo,
                              style: const TextStyle(
                                fontSize: 13,
                                fontFamily: 'monospace',
                                color: ZxColors.gray400,
                              ),
                            ),
                          _badge(
                            statusOn ? '正常' : '已冻结',
                            statusOn
                                ? const Color(0xFFECFDF5)
                                : const Color(0xFFFEF2F2),
                            statusOn
                                ? const Color(0xFF059669)
                                : const Color(0xFFDC2626),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _badge(
                  _editStatusText,
                  editSaved ? const Color(0xFFECFDF5) : ZxColors.warningSoft,
                  editSaved ? const Color(0xFF059669) : ZxColors.warning,
                  fontSize: 13,
                ),
              ],
            ),
          ),
          Container(
            decoration: const BoxDecoration(
              color: Color(0xFFF0F0F0),
              border: Border(
                top: BorderSide(color: ZxColors.borderLight, width: 0.57),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _statItem(
                      '可用积分', '$_availablePoints', const Color(0xFFD97706)),
                ),
                Expanded(
                  child: _statItem(
                      '储值余额', '¥${_fmtMoney(m.balance)}', ZxColors.primary,
                      leftBorder: true),
                ),
                Expanded(
                  child: _statItem('累计消费', '¥${_fmtMoney(m.totalSpent)}',
                      ZxColors.textPrimary,
                      leftBorder: true),
                ),
              ],
            ),
          ),
          Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 16.64, vertical: 8.32),
            decoration: const BoxDecoration(
              color: ZxColors.surface,
              border: Border(
                top: BorderSide(color: ZxColors.borderLight, width: 0.57),
              ),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _footItem(
                          '注册：${_formatDate(m.createdAt).isEmpty ? '—' : _formatDate(m.createdAt)}'),
                    ),
                    Expanded(
                      child: _footItem(
                          '最近消费：${_formatDate(m.lastConsumeAt).isEmpty ? '暂无' : _formatDate(m.lastConsumeAt)}'),
                    ),
                  ],
                ),
                const SizedBox(height: 4.16),
                Row(
                  children: [
                    Expanded(child: _footItem('消费次数：${m.orders.length} 次')),
                    Expanded(child: _footItem('客单价：¥${_fmtMoney(_avgOrder)}')),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statItem(String label, String value, Color valueColor,
      {bool leftBorder = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6.24, vertical: 10.4),
      decoration: leftBorder
          ? const BoxDecoration(
              border: Border(
                left: BorderSide(color: ZxColors.borderLight, width: 0.57),
              ),
            )
          : null,
      child: Column(
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 13, color: ZxColors.gray500),
          ),
          const SizedBox(height: 2.08),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              fontFamily: 'monospace',
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _footItem(String text) {
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 11, color: ZxColors.gray500),
    );
  }

  Widget _buildBasicInfo() {
    final m = _member!;
    final isEdit = _editMode;
    final rows = <Widget>[];
    if (isEdit) {
      rows.add(_buildTypeChipsRow());
      rows.add(_editRow(
          '会员卡号',
          'cardNo',
          _efCardNo,
          '如 8801 2345 6789',
          (v) => setState(() {
                _efCardNo = v;
                _markDirty();
              })));
      rows.add(_editRow(
        '客户名称',
        'name',
        _efName,
        _efCustomerType == 'WHOLESALE' ? '商号名称，如 红星商行' : '请输入姓名',
        (v) => setState(() {
          _efName = v;
          _markDirty();
        }),
        invalid: _invalidField == 'name',
      ));
      rows.add(_editRow(
          '联系人',
          'contact',
          _efContact,
          '对接人姓名',
          (v) => setState(() {
                _efContact = v;
                _markDirty();
              })));
      rows.add(_editRow(
        '手机号',
        'mobile',
        _efMobile,
        '11 位手机号',
        (v) => setState(() {
          _efMobile = v;
          _markDirty();
        }),
        keyboardType: TextInputType.phone,
        invalid: _invalidField == 'mobile',
      ));
      rows.add(_buildSplitRow());
      rows.add(_editRow(
          '省份',
          'province',
          _efProvince,
          '如 广东省',
          (v) => setState(() {
                _efProvince = v;
                _markDirty();
              })));
      rows.add(_editRow(
          '城市',
          'city',
          _efCity,
          '如 广州市',
          (v) => setState(() {
                _efCity = v;
                _markDirty();
              })));
      rows.add(_editRow(
          '区/县',
          'district',
          _efDistrict,
          '如 白云区',
          (v) => setState(() {
                _efDistrict = v;
                _markDirty();
              })));
      rows.add(_editRow(
          '详细地址',
          'address',
          _efAddress,
          '街道、门牌号等',
          (v) => setState(() {
                _efAddress = v;
                _markDirty();
              }),
          last: true));
    } else {
      rows.add(_viewRow(
        '会员卡号',
        m.cardNo.isEmpty ? '如 8801 2345 6789' : m.cardNo,
        placeholder: m.cardNo.isEmpty,
      ));
      rows.add(_viewRow('客户名称', m.name.isEmpty ? '—' : m.name));
      rows.add(_viewRow('联系人', m.contact.isEmpty ? '对接人姓名' : m.contact,
          placeholder: m.contact.isEmpty));
      rows.add(_viewRow(
        '手机号',
        m.mobile.isEmpty ? '—' : m.mobile,
        valueColor: m.mobile.isEmpty ? null : ZxColors.primary,
        onTap: m.mobile.isEmpty ? null : () => _callPhone(m.mobile),
      ));
      rows.add(_buildSplitRow());
      rows.add(_viewRow(
        '地址',
        _fullAddress.isEmpty ? '未填写地址' : _fullAddress,
        placeholder: _fullAddress.isEmpty,
        last: true,
      ));
    }
    return _group(
      title: '基本信息',
      child: Column(children: rows),
    );
  }

  Widget _buildTypeChipsRow() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16.64, 5.2, 16.64, 8.32),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const SizedBox(
            width: 91.52,
            child: Text('客户类型',
                style: TextStyle(fontSize: 13, color: ZxColors.gray500)),
          ),
          _typeChip('WHOLESALE', '批发客户'),
          const SizedBox(width: 7.28),
          _typeChip('RETAIL', '零售客户'),
        ],
      ),
    );
  }

  Widget _typeChip(String value, String label) {
    final active = _efCustomerType == value;
    return ZxPressable(
      key: ValueKey('member-type-${value.toLowerCase()}'),
      pressedScale: 0.96,
      onTap: () => setState(() {
        _efCustomerType = value;
        _markDirty();
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9.36, vertical: 4.16),
        decoration: BoxDecoration(
          color: active ? ZxColors.primary : const Color(0xFFF0F0F0),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            height: 1.2,
            fontWeight: FontWeight.w600,
            color: active ? Colors.white : ZxColors.gray500,
          ),
        ),
      ),
    );
  }

  Widget _viewRow(
    String label,
    String value, {
    bool placeholder = false,
    Color? valueColor,
    bool last = false,
    VoidCallback? onTap,
  }) {
    final row = Container(
      padding: const EdgeInsets.symmetric(horizontal: 16.64, vertical: 11.44),
      decoration: last
          ? null
          : const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: ZxColors.borderLight, width: 0.57),
              ),
            ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 85.28,
            child: Padding(
              padding: const EdgeInsets.only(top: 0.52),
              child: Text(label,
                  style:
                      const TextStyle(fontSize: 13, color: ZxColors.gray500)),
            ),
          ),
          const SizedBox(width: 10.4),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 15,
                height: 1.4,
                color: valueColor ??
                    (placeholder ? ZxColors.gray400 : ZxColors.textPrimary),
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return row;
    return GestureDetector(
        behavior: HitTestBehavior.opaque, onTap: onTap, child: row);
  }

  Widget _editRow(
    String label,
    String field,
    String value,
    String hint,
    ValueChanged<String> onChanged, {
    TextInputType? keyboardType,
    bool invalid = false,
    bool last = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16.64, vertical: 11.44),
      decoration: last
          ? null
          : const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: ZxColors.borderLight, width: 0.57),
              ),
            ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 85.28,
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(label,
                  style:
                      const TextStyle(fontSize: 13, color: ZxColors.gray500)),
            ),
          ),
          const SizedBox(width: 10.4),
          Expanded(
            child: Container(
              key: ValueKey('member-$field-box'),
              height: 31.2,
              padding: const EdgeInsets.symmetric(horizontal: 10.4),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFF5F5F7),
                borderRadius: BorderRadius.circular(12.48),
                border: invalid
                    ? Border.all(color: const Color(0xFFDC2626), width: 1.4)
                    : null,
              ),
              child: ZxBoundTextField(
                key: ValueKey('member-$field-input'),
                value: value,
                keyboardType: keyboardType,
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontSize: 15,
                  color: ZxColors.textPrimary,
                ),
                onChanged: onChanged,
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: hint,
                  hintStyle:
                      const TextStyle(fontSize: 15, color: ZxColors.gray400),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSplitRow() {
    final m = _member!;
    final isEdit = _editMode;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16.64, vertical: 11.44),
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: ZxColors.borderLight, width: 0.57),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                const Text('性别',
                    style: TextStyle(fontSize: 13, color: ZxColors.gray500)),
                const SizedBox(width: 8),
                Expanded(
                  child: isEdit
                      ? GestureDetector(
                          key: const ValueKey('member-gender-picker'),
                          behavior: HitTestBehavior.opaque,
                          onTap: _pickGender,
                          child: Container(
                            height: 31.2,
                            padding:
                                const EdgeInsets.symmetric(horizontal: 10.4),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF5F5F7),
                              borderRadius: BorderRadius.circular(12.48),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _efGender,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.right,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      color: ZxColors.textPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 3.12),
                                const Text('▾',
                                    style: TextStyle(
                                        fontSize: 13, color: ZxColors.gray400)),
                              ],
                            ),
                          ),
                        )
                      : Text(
                          _normalizeGender(m.gender),
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 15,
                            color: _normalizeGender(m.gender) == '未填写'
                                ? ZxColors.gray400
                                : ZxColors.textPrimary,
                          ),
                        ),
                ),
              ],
            ),
          ),
          Container(
            width: 0.57,
            height: 22.88,
            margin: const EdgeInsets.symmetric(horizontal: 10.4),
            color: ZxColors.borderLight,
          ),
          Expanded(
            child: Row(
              children: [
                const Text('生日',
                    style: TextStyle(fontSize: 13, color: ZxColors.gray500)),
                const SizedBox(width: 8),
                Expanded(
                  child: isEdit
                      ? Container(
                          height: 31.2,
                          padding: const EdgeInsets.symmetric(horizontal: 10.4),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: const Color(0xFFF5F5F7),
                            borderRadius: BorderRadius.circular(12.48),
                          ),
                          child: ZxBoundTextField(
                            key: const ValueKey('member-birthday-input'),
                            value: _efBirthday,
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 15,
                              color: ZxColors.textPrimary,
                            ),
                            onChanged: (v) => setState(() {
                              _efBirthday = v;
                              _markDirty();
                            }),
                            decoration: const InputDecoration(
                              isDense: true,
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: EdgeInsets.zero,
                              hintText: '如 1990-01-01',
                              hintStyle: TextStyle(
                                  fontSize: 15, color: ZxColors.gray400),
                            ),
                          ),
                        )
                      : Text(
                          m.birthday.isEmpty ? '未填写' : m.birthday,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 15,
                            color: m.birthday.isEmpty
                                ? ZxColors.gray400
                                : ZxColors.textPrimary,
                          ),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLevelCard() {
    final next = _nextLevel;
    final children = <Widget>[
      Row(
        children: [
          Expanded(
            child: Text(
              _currentLevelName,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: ZxColors.textPrimary,
              ),
            ),
          ),
          _badge(
            _isWholesale ? '不分级' : '积分自动提升',
            ZxColors.primarySoft,
            ZxColors.primary,
            fontSize: 13,
          ),
        ],
      ),
      const SizedBox(height: 10.4),
    ];
    if (_isWholesale) {
      children.add(const Text(
        '批发客户统一为「批发客户」，不区分金/银/铜牌；价格与账期在「客户类型」中体现。',
        style: TextStyle(fontSize: 13, color: ZxColors.gray500, height: 1.5),
      ));
    } else {
      children.add(Container(
        height: 6.24,
        decoration: BoxDecoration(
          color: const Color(0xFFF0F0F0),
          borderRadius: BorderRadius.circular(999),
        ),
        clipBehavior: Clip.hardEdge,
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: _levelPercent / 100,
          child: Container(
            decoration: BoxDecoration(
              color: ZxColors.primary,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ),
      ));
      children.add(const SizedBox(height: 8.32));
      if (next != null) {
        children.add(RichText(
          text: TextSpan(
            style: const TextStyle(
                fontSize: 13, color: ZxColors.gray500, height: 1.5),
            children: [
              const TextSpan(text: '累计积分 '),
              TextSpan(
                text: '$_pointBase',
                style: const TextStyle(
                    color: Color(0xFFD97706), fontWeight: FontWeight.w700),
              ),
              TextSpan(text: '，距「${next.name}」还需 '),
              TextSpan(
                text: '$_levelRemain',
                style: const TextStyle(
                    color: Color(0xFFD97706), fontWeight: FontWeight.w700),
              ),
              TextSpan(text: ' 积分（${next.minPoints} 起）'),
            ],
          ),
        ));
      } else {
        children.add(RichText(
          text: TextSpan(
            style: const TextStyle(
                fontSize: 13, color: ZxColors.gray500, height: 1.5),
            children: [
              const TextSpan(text: '累计积分已达 '),
              TextSpan(
                text: '$_pointBase',
                style: const TextStyle(
                    color: Color(0xFFD97706), fontWeight: FontWeight.w700),
              ),
              TextSpan(text: '，当前为最高等级「$_currentLevelName」'),
            ],
          ),
        ));
      }
      children.add(Container(
        margin: const EdgeInsets.only(top: 8.32),
        padding: const EdgeInsets.only(top: 8.32),
        decoration: const BoxDecoration(
          border: Border(
            top: BorderSide(color: ZxColors.borderLight, width: 0.57),
          ),
        ),
        child: Text(
          '升级规则（累计积分）：$_ruleText',
          style: const TextStyle(
              fontSize: 13, color: ZxColors.gray400, height: 1.6),
        ),
      ));
    }
    return _group(
      title: '会员等级',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16.64, 12.48, 16.64, 12.48),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }

  Widget _buildTagsCard() {
    final m = _member!;
    final tags = _tagList;
    final isEdit = _editMode;
    final suggestion = _suggestedTags;
    final tagChildren = <Widget>[];
    if (tags.isNotEmpty) {
      tagChildren.add(Wrap(
        spacing: 5.2,
        runSpacing: 5.2,
        children: [
          for (var i = 0; i < tags.length; i++)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: isEdit ? () => _removeTag(i) : null,
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 8.32, vertical: 3.12),
                decoration: BoxDecoration(
                  color: ZxColors.primarySoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tags[i],
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: ZxColors.primary,
                      ),
                    ),
                    if (isEdit) ...[
                      const SizedBox(width: 4.16),
                      Text('×',
                          key: ValueKey('member-tag-remove-$i'),
                          style: const TextStyle(
                              fontSize: 13,
                              height: 1,
                              color: ZxColors.primary)),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ));
    } else if (!isEdit) {
      tagChildren.add(const Text(
        '暂未添加标签',
        style: TextStyle(fontSize: 13, color: ZxColors.gray300),
      ));
    }
    if (isEdit) {
      if (tags.isNotEmpty) tagChildren.add(const SizedBox(height: 7.28));
      tagChildren.add(Container(
        height: 33.28,
        padding: const EdgeInsets.only(left: 10.4, right: 4.16),
        decoration: BoxDecoration(
          color: const Color(0xFFF5F5F7),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: ZxColors.border, width: 0.57),
        ),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('member-tag-input'),
                controller: _tagCtrl,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _addTag(),
                style: const TextStyle(
                  fontSize: 13,
                  color: ZxColors.textPrimary,
                ),
                decoration: const InputDecoration(
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: '输入标签，回车添加',
                  hintStyle: TextStyle(fontSize: 13, color: ZxColors.gray400),
                ),
              ),
            ),
            GestureDetector(
              key: const ValueKey('member-tag-add'),
              behavior: HitTestBehavior.opaque,
              onTap: _addTag,
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 10.4, vertical: 4.16),
                decoration: BoxDecoration(
                  color: ZxColors.primary,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  '添加',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ));
      if (suggestion.isNotEmpty) {
        tagChildren.add(Padding(
          padding: const EdgeInsets.only(top: 6.24),
          child: Wrap(
            spacing: 5.2,
            runSpacing: 5.2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('常用',
                  style: TextStyle(fontSize: 13, color: ZxColors.gray400)),
              for (final tag in suggestion)
                GestureDetector(
                  key: ValueKey('member-tag-suggest-$tag'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _addPresetTag(tag),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6.24, vertical: 2.08),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: ZxColors.gray200, width: 0.57),
                    ),
                    child: Text(
                      '+ $tag',
                      style: const TextStyle(
                          fontSize: 13, color: ZxColors.gray500),
                    ),
                  ),
                ),
            ],
          ),
        ));
      }
    }
    return _group(
      title: '标签与备注',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 16.64, vertical: 11.44),
            decoration: const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: ZxColors.borderLight, width: 0.57),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(
                  width: 85.28,
                  child: Padding(
                    padding: EdgeInsets.only(top: 2.08),
                    child: Text('标签',
                        style:
                            TextStyle(fontSize: 13, color: ZxColors.gray500)),
                  ),
                ),
                const SizedBox(width: 10.4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: tagChildren,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: 16.64, vertical: 11.44),
            child: isEdit
                ? Container(
                    constraints: const BoxConstraints(minHeight: 62.4),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 9.36, vertical: 7.28),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5F5F7),
                      borderRadius: BorderRadius.circular(16.64),
                      border: Border.all(color: ZxColors.border, width: 0.57),
                    ),
                    child: ZxBoundTextField(
                      key: const ValueKey('member-remark-input'),
                      value: _efRemark,
                      maxLines: 4,
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: ZxColors.textPrimary,
                      ),
                      onChanged: (v) {
                        if (v.length > 200) return;
                        setState(() {
                          _efRemark = v;
                          _markDirty();
                        });
                      },
                      decoration: const InputDecoration(
                        isDense: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                        hintText: '消费偏好、配送要求等',
                        hintStyle:
                            TextStyle(fontSize: 13, color: ZxColors.gray400),
                      ),
                    ),
                  )
                : Text(
                    m.remark.isEmpty ? '暂未填写备注' : m.remark,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.6,
                      color: m.remark.isEmpty
                          ? ZxColors.gray400
                          : ZxColors.textSecondary,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusCard() {
    final m = _member!;
    final on = m.status == 1;
    return _group(
      title: '状态设置',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16.64, vertical: 11.44),
        child: Row(
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('账户正常',
                      style: TextStyle(fontSize: 13, color: ZxColors.gray500)),
                  SizedBox(height: 2.08),
                  Text(
                    '关闭后该客户无法享受积分与储值消费',
                    style: TextStyle(
                        fontSize: 13, color: ZxColors.gray500, height: 1.4),
                  ),
                ],
              ),
            ),
            if (_editMode)
              GestureDetector(
                key: const ValueKey('member-status-switch'),
                behavior: HitTestBehavior.opaque,
                onTap: _toggleStatus,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 45.76,
                  height: 27.04,
                  padding: const EdgeInsets.all(3.12),
                  decoration: BoxDecoration(
                    color: on ? ZxColors.success : ZxColors.gray200,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: AnimatedAlign(
                    duration: const Duration(milliseconds: 200),
                    alignment:
                        on ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      width: 20.8,
                      height: 20.8,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Color(0x26000000),
                            blurRadius: 3.12,
                            offset: Offset(0, 1.04),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            else
              _badge(
                on ? '正常' : '已冻结',
                on ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2),
                on ? const Color(0xFF059669) : const Color(0xFFDC2626),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryCard() {
    final docs = _docRows;
    return _group(
      title: '历史单据',
      suffix: docs.isEmpty ? '' : '（${docs.length}）',
      child: docs.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20.8, vertical: 24.96),
              child: Center(
                child: Text(
                  '暂无历史单据',
                  style: TextStyle(fontSize: 15, color: ZxColors.gray400),
                ),
              ),
            )
          : Column(
              children: [
                for (var i = 0; i < docs.length; i++)
                  _buildDocRow(docs[i], last: i == docs.length - 1),
              ],
            ),
    );
  }

  Widget _buildDocRow(_MemberDocRow d, {required bool last}) {
    final success = d.statusType == 'success';
    return Container(
      decoration: last
          ? null
          : const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: ZxColors.borderLight, width: 0.57),
              ),
            ),
      child: GestureDetector(
        key: ValueKey('member-history-${d.no}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _docSheetVisible = true),
        child: Padding(
          padding:
              const EdgeInsets.symmetric(horizontal: 16.64, vertical: 12.48),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.no,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: ZxColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3.12),
                    Row(
                      children: [
                        _badge(
                          d.sub,
                          success ? ZxColors.primarySoft : ZxColors.warningSoft,
                          success ? ZxColors.primary : ZxColors.warning,
                          fontSize: 13,
                          hPad: 7.28,
                        ),
                        if (d.date.isNotEmpty) ...[
                          const SizedBox(width: 8.32),
                          Expanded(
                            child: Text(
                              d.date,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 13, color: ZxColors.gray500),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10.4),
              Text(
                '¥${_fmtMoney(d.amount)}',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'monospace',
                  color: ZxColors.textPrimary,
                ),
              ),
              const SizedBox(width: 10.4),
              const Text('›',
                  style: TextStyle(
                      fontSize: 17, height: 1, color: ZxColors.gray300)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActionBar(double bottom) {
    final buttons = _editMode
        ? [
            _ActionSpec(
              key: 'member-action-cancel',
              label: '取消',
              kind: _MemberActionKind.ghost,
              onTap: _cancelEdit,
            ),
            _ActionSpec(
              key: 'member-action-save',
              label: '保存',
              kind: _MemberActionKind.primary,
              onTap: _saveEdit,
            ),
          ]
        : [
            _ActionSpec(
              key: 'member-action-recharge',
              label: '充值',
              kind: _MemberActionKind.ghost,
              onTap: () => _openDialog('recharge'),
            ),
            _ActionSpec(
              key: 'member-action-points',
              label: '调整积分',
              kind: _MemberActionKind.warn,
              onTap: () => _openDialog('points'),
            ),
            _ActionSpec(
              key: 'member-action-edit',
              label: '修改',
              kind: _MemberActionKind.primary,
              onTap: _startEdit,
            ),
          ];
    return Container(
      decoration: const BoxDecoration(
        color: ZxColors.surface,
        border: Border(
          top: BorderSide(color: ZxColors.border, width: 0.57),
        ),
      ),
      padding: EdgeInsets.fromLTRB(16.64, 8.32, 16.64, 8.32 + bottom),
      child: Row(
        children: [
          for (var i = 0; i < buttons.length; i++) ...[
            if (i > 0) const SizedBox(width: 9.36),
            Expanded(child: _actionButton(buttons[i])),
          ],
        ],
      ),
    );
  }

  Widget _actionButton(_ActionSpec spec) {
    Color bg;
    Color fg;
    Border? border;
    switch (spec.kind) {
      case _MemberActionKind.primary:
        bg = ZxColors.primary;
        fg = Colors.white;
        border = null;
        break;
      case _MemberActionKind.warn:
        bg = ZxColors.warningSoft;
        fg = ZxColors.warning;
        border = null;
        break;
      case _MemberActionKind.ghost:
        bg = ZxColors.surface;
        fg = ZxColors.gray600;
        border = Border.all(color: ZxColors.border, width: 0.57);
        break;
    }
    return ZxPressable(
      key: ValueKey(spec.key),
      pressedScale: 0.97,
      onTap: spec.onTap,
      child: Container(
        height: 45.76,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12.48),
          border: border,
        ),
        child: Text(
          spec.label,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: fg,
          ),
        ),
      ),
    );
  }

  Widget _buildDialog() {
    final m = _member!;
    final isRecharge = _dialogType == 'recharge';
    final tip = isRecharge ? '输入充值金额，保存后余额实时更新' : '正数增加积分，负数扣减积分';
    final desc = isRecharge
        ? '${m.name.isEmpty ? '会员' : m.name} · 当前余额 ¥${_fmtMoney(m.balance)}'
        : '${m.name.isEmpty ? '会员' : m.name} · 当前可用积分 $_availablePoints';
    final okLabel = isRecharge ? '确认充值' : '确认调整';
    return Positioned.fill(
      child: GestureDetector(
        key: const ValueKey('member-dialog-mask'),
        behavior: HitTestBehavior.opaque,
        onTap: _closeDialog,
        child: Container(
          color: const Color(0x2E0F172A),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 31.2),
          child: GestureDetector(
            onTap: () {},
            behavior: HitTestBehavior.opaque,
            child: Container(
              key: const ValueKey('member-dialog'),
              width: double.infinity,
              padding: const EdgeInsets.all(16.64),
              decoration: BoxDecoration(
                color: ZxColors.surface,
                borderRadius: BorderRadius.circular(20.8),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isRecharge ? '客户充值' : '调整积分',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: ZxColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6.24),
                  Text(
                    desc,
                    textAlign: TextAlign.center,
                    style:
                        const TextStyle(fontSize: 13, color: ZxColors.gray500),
                  ),
                  const SizedBox(height: 12.48),
                  Container(
                    height: 41.6,
                    padding: const EdgeInsets.symmetric(horizontal: 12.48),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0F0F0),
                      borderRadius: BorderRadius.circular(12.48),
                    ),
                    child: ZxBoundTextField(
                      key: const ValueKey('member-dialog-input'),
                      value: _dlgInput,
                      keyboardType: TextInputType.numberWithOptions(
                          decimal: isRecharge, signed: !isRecharge),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 17,
                        color: ZxColors.textPrimary,
                      ),
                      onChanged: (v) => setState(() => _dlgInput = v),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                        hintText: isRecharge ? '0.00' : '0',
                        hintStyle: const TextStyle(
                            fontSize: 17, color: ZxColors.gray300),
                      ),
                    ),
                  ),
                  const SizedBox(height: 7.28),
                  Text(
                    tip,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 13, color: ZxColors.gray400, height: 1.5),
                  ),
                  const SizedBox(height: 14.56),
                  Row(
                    children: [
                      Expanded(
                        child: _dialogButton(
                          key: 'member-dialog-cancel',
                          label: '取消',
                          bg: const Color(0xFFF0F0F0),
                          fg: ZxColors.gray600,
                          onTap: _closeDialog,
                        ),
                      ),
                      const SizedBox(width: 10.4),
                      Expanded(
                        child: _dialogButton(
                          key: 'member-dialog-confirm',
                          label: okLabel,
                          bg: ZxColors.primary,
                          fg: Colors.white,
                          onTap: _confirmDialog,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _dialogButton({
    required String key,
    required String label,
    required Color bg,
    required Color fg,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      key: ValueKey(key),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 41.6,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12.48),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: fg,
          ),
        ),
      ),
    );
  }

  Widget _buildDocSheet(double bottom) {
    final docs = _docRows;
    final total = docs.fold<double>(0, (s, d) => s + d.amount);
    return Positioned.fill(
      child: GestureDetector(
        key: const ValueKey('member-doc-mask'),
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _docSheetVisible = false),
        child: Container(
          color: const Color(0x2E0F172A),
          alignment: Alignment.bottomCenter,
          child: GestureDetector(
            onTap: () {},
            behavior: HitTestBehavior.opaque,
            child: Container(
              key: const ValueKey('member-doc-sheet'),
              height: MediaQuery.of(context).size.height * 0.86,
              decoration: const BoxDecoration(
                color: ZxColors.surface,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20.8)),
              ),
              padding: EdgeInsets.only(bottom: bottom),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        margin: const EdgeInsets.fromLTRB(
                            16.64, 14.56, 16.64, 10.4),
                        padding: const EdgeInsets.only(top: 6.24),
                        decoration: const BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                                color: ZxColors.gray100, width: 0.57),
                          ),
                        ),
                        child: Column(
                          children: [
                            Container(
                              width: 37.44,
                              height: 4.16,
                              decoration: BoxDecoration(
                                color: ZxColors.gray200,
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                            const SizedBox(height: 8.32),
                            const Text(
                              '单据明细',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: ZxColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 10.4),
                          ],
                        ),
                      ),
                      Positioned(
                        right: 16.64,
                        top: 22,
                        child: GestureDetector(
                          key: const ValueKey('member-doc-close'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setState(() => _docSheetVisible = false),
                          child: Container(
                            width: 29.12,
                            height: 29.12,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(
                              color: Color(0xFFF0F0F0),
                              shape: BoxShape.circle,
                            ),
                            child: const Text(
                              '✕',
                              style: TextStyle(
                                fontSize: 17,
                                height: 1,
                                color: ZxColors.gray400,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Container(
                    color: ZxColors.primarySoft,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16.64, vertical: 12.48),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${docs.length} 笔',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: ZxColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 2.08),
                              const Text(
                                '合计金额',
                                style: TextStyle(
                                    fontSize: 13, color: ZxColors.gray500),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '¥${_fmtMoney(total)}',
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            fontFamily: 'monospace',
                            color: ZxColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding:
                          const EdgeInsets.fromLTRB(16.64, 4.16, 16.64, 16.64),
                      children: [
                        for (var i = 0; i < docs.length; i++)
                          Container(
                            padding:
                                const EdgeInsets.symmetric(vertical: 12.48),
                            decoration: i == docs.length - 1
                                ? null
                                : const BoxDecoration(
                                    border: Border(
                                      bottom: BorderSide(
                                          color: ZxColors.borderLight,
                                          width: 0.57),
                                    ),
                                  ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        docs[i].no,
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: ZxColors.textPrimary,
                                        ),
                                      ),
                                    ),
                                    _badge(
                                      docs[i].status,
                                      docs[i].statusType == 'success'
                                          ? const Color(0xFFECFDF5)
                                          : docs[i].statusType == 'warning'
                                              ? ZxColors.warningSoft
                                              : const Color(0xFFF0F0F0),
                                      docs[i].statusType == 'success'
                                          ? const Color(0xFF059669)
                                          : docs[i].statusType == 'warning'
                                              ? ZxColors.warning
                                              : ZxColors.textSecondary,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4.16),
                                Row(
                                  children: [
                                    Text(
                                      docs[i].date,
                                      style: const TextStyle(
                                          fontSize: 13,
                                          color: ZxColors.gray500),
                                    ),
                                    const SizedBox(width: 8.32),
                                    Text(
                                      docs[i].sub,
                                      style: const TextStyle(
                                          fontSize: 13,
                                          color: ZxColors.gray500),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6.24),
                                Text(
                                  '¥${_fmtMoney(docs[i].amount)}',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    fontFamily: 'monospace',
                                    color: ZxColors.textPrimary,
                                  ),
                                ),
                              ],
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
      ),
    );
  }
}

class _MemberDocRow {
  final String no;
  final String date;
  final double amount;
  final String status;
  final String statusType;
  final String sub;

  const _MemberDocRow({
    required this.no,
    required this.date,
    required this.amount,
    required this.status,
    required this.statusType,
    required this.sub,
  });
}

enum _MemberActionKind { ghost, warn, primary }

class _ActionSpec {
  final String key;
  final String label;
  final _MemberActionKind kind;
  final VoidCallback onTap;

  const _ActionSpec({
    required this.key,
    required this.label,
    required this.kind,
    required this.onTap,
  });
}
