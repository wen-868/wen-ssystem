/// 原生「供应商表单」页面（对齐 H5 `pages-sub/product/suppliers/detail.vue`）
///
/// 支持查看 / 编辑已有供应商，以及 `id=new` 新增供应商：
/// 概览、基本信息、结算信息（含结算银行卡）、备注、状态设置、历史单据；
/// 查看态底部「修改」，编辑态「取消 / 保存」，历史单据明细浮层。

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/zx_api_client.dart';
import '../api/zx_auth_service.dart';
import '../api/zx_master_api.dart';
import '../sync/sync_service.dart';
import 'zx_form_field.dart' show ZxBoundTextField;
import 'zx_form_primitives.dart';
import 'zx_form_sheets.dart';
import 'zx_theme.dart';

const MethodChannel _zxSupplierPhoneChannel =
    MethodChannel('com.zhixiang.zxform_engine/phone');

const List<String> _supplyCats = [
  '食品饮料',
  '日用百货',
  '生鲜果蔬',
  '粮油调味',
  '酒水饮品',
  '包装物料',
];

class ZxSupplierDoc {
  final String no;
  final String date;
  final double amount;
  final String status;
  final String statusType; // success | warning | danger | info | default
  final String sub;

  const ZxSupplierDoc({
    required this.no,
    required this.date,
    required this.amount,
    required this.status,
    this.statusType = 'default',
    required this.sub,
  });

  ZxSupplierDoc copy() => ZxSupplierDoc(
        no: no,
        date: date,
        amount: amount,
        status: status,
        statusType: statusType,
        sub: sub,
      );
}

class ZxSupplier {
  int id;
  String supplierCode;
  String name;
  String shortName;
  String supplyType;
  String contactPerson;
  String contactMobile;
  String phone;
  String wechat;
  String email;
  String settlementType;
  int? settlementDay;
  double taxRate;
  String bankName;
  String bankAccount;
  String bankAccountName;
  String province;
  String city;
  String district;
  String address;
  String remark;
  int status; // 1 合作中 / 0 已停用
  double payable;
  List<ZxSupplierDoc> docs;

  ZxSupplier({
    required this.id,
    this.supplierCode = '',
    required this.name,
    this.shortName = '',
    this.supplyType = '',
    this.contactPerson = '',
    this.contactMobile = '',
    this.phone = '',
    this.wechat = '',
    this.email = '',
    this.settlementType = 'CASH',
    this.settlementDay,
    this.taxRate = 0,
    this.bankName = '',
    this.bankAccount = '',
    this.bankAccountName = '',
    this.province = '',
    this.city = '',
    this.district = '',
    this.address = '',
    this.remark = '',
    this.status = 1,
    this.payable = 0,
    List<ZxSupplierDoc>? docs,
  }) : docs = docs ?? <ZxSupplierDoc>[];

  ZxSupplier copy() => ZxSupplier(
        id: id,
        supplierCode: supplierCode,
        name: name,
        shortName: shortName,
        supplyType: supplyType,
        contactPerson: contactPerson,
        contactMobile: contactMobile,
        phone: phone,
        wechat: wechat,
        email: email,
        settlementType: settlementType,
        settlementDay: settlementDay,
        taxRate: taxRate,
        bankName: bankName,
        bankAccount: bankAccount,
        bankAccountName: bankAccountName,
        province: province,
        city: city,
        district: district,
        address: address,
        remark: remark,
        status: status,
        payable: payable,
        docs: docs.map((d) => d.copy()).toList(),
      );
}

List<ZxSupplier> _zxInitialSuppliers() => [
      ZxSupplier(
        id: 1,
        supplierCode: 'GYS2026090363210',
        name: '贵州茅台酒厂集团电商平台',
        shortName: '茅台电商',
        supplyType: '酒类批发',
        province: '贵州省',
        city: '贵阳市',
        district: '观山湖区',
        address: '贵州省贵阳市观山湖区金融城T1座',
        settlementType: 'MONTHLY',
        settlementDay: 5,
        taxRate: 0.13,
        bankName: '工商银行贵阳分行',
        bankAccount: '6222020200112233445',
        bankAccountName: '贵州茅台酒厂集团电商平台',
        status: 1,
        remark: '战略合作伙伴，月结45天',
        payable: 83332.98,
        docs: const [
          ZxSupplierDoc(
            no: 'CGDD2026090343798',
            date: '2026-09-02 23:34',
            amount: 60979.32,
            status: '暂存',
            statusType: 'default',
            sub: '采购单',
          ),
          ZxSupplierDoc(
            no: 'CGDD2026090375698',
            date: '2026-09-02 23:34',
            amount: 22353.66,
            status: '暂存',
            statusType: 'default',
            sub: '采购单',
          ),
        ],
      ),
      ZxSupplier(
        id: 2,
        supplierCode: 'GYS2026090300002',
        name: '杭州华商供应链有限公司',
        shortName: '杭州华商',
        supplyType: '食品饮料',
        contactPerson: '王经理',
        contactMobile: '13800138021',
        phone: '0571-88886666',
        wechat: 'hzhuashang',
        email: 'sales@huashang.example',
        province: '浙江省',
        city: '杭州市',
        district: '余杭区',
        address: '仓前街道 1 号',
        settlementType: 'CASH',
        taxRate: 0.06,
        bankName: '招商银行杭州分行',
        bankAccount: '6225880112233445',
        bankAccountName: '杭州华商供应链有限公司',
        status: 1,
        remark: '现结客户，月对账',
        payable: 4500,
        docs: const [
          ZxSupplierDoc(
            no: 'CG202612230001',
            date: '2026-12-23 10:45',
            amount: 180,
            status: '已完成',
            statusType: 'success',
            sub: '采购单',
          ),
          ZxSupplierDoc(
            no: 'RK202612220001',
            date: '2026-12-22 16:20',
            amount: 150,
            status: '已完成',
            statusType: 'success',
            sub: '采购入库',
          ),
          ZxSupplierDoc(
            no: 'CT202612210001',
            date: '2026-12-21 11:10',
            amount: 12,
            status: '已退货',
            statusType: 'info',
            sub: '退货单',
          ),
        ],
      ),
      ZxSupplier(
        id: 3,
        supplierCode: 'GYS2026090300003',
        name: '义乌百汇商贸有限公司',
        shortName: '义乌百汇',
        supplyType: '日用百货',
        province: '浙江省',
        city: '金华市',
        district: '义乌市',
        address: '稠城街道 8 号',
        settlementType: 'QUARTERLY',
        settlementDay: 90,
        status: 0,
        payable: 0,
        remark: '',
        docs: const [],
      ),
    ];

final List<ZxSupplier> zxSupplierStore = _zxInitialSuppliers();

void zxResetSupplierDemoData() {
  zxSupplierStore
    ..clear()
    ..addAll(_zxInitialSuppliers());
}

class ZxSupplierDetailPage extends StatefulWidget {
  final int supplierId;
  final bool isNew;
  final VoidCallback? onBack;
  final ZxMasterApi? api;
  final ZxAuthService? authService;
  final VoidCallback? onSessionExpired;

  const ZxSupplierDetailPage({
    Key? key,
    this.supplierId = 0,
    this.isNew = false,
    this.onBack,
    this.api,
    this.authService,
    this.onSessionExpired,
  }) : super(key: key);

  @override
  State<ZxSupplierDetailPage> createState() => _ZxSupplierDetailPageState();
}

class _ZxSupplierDetailPageState extends State<ZxSupplierDetailPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _enterCtrl;
  late final Animation<double> _enterAnim;

  ZxSupplier? _detail;
  bool _isNew = false;
  bool _editMode = false;
  bool _editDirty = false;
  bool _invalidName = false;
  bool _docVisible = false;
  String? _error;

  late final ZxMasterApi _api =
      widget.api ?? ZxMasterApi(client: ZxSyncBootstrap.runtime.apiClient);
  late final ZxAuthService _auth = widget.authService ?? ZxSyncBootstrap.auth;

  String _efName = '';
  String _efShortName = '';
  String _efSupplyType = '';
  String _efContactPerson = '';
  String _efContactMobile = '';
  String _efSettlementType = 'CASH';
  String _efSettlementDay = '';
  String _efRemark = '';
  String _efProvince = '';
  String _efCity = '';
  String _efDistrict = '';
  String _efAddress = '';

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
    _initSupplier();
  }

  @override
  void didUpdateWidget(covariant ZxSupplierDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.supplierId != widget.supplierId ||
        oldWidget.isNew != widget.isNew) {
      _initSupplier();
    }
  }

  void _initSupplier() {
    _isNew = widget.isNew;
    _editDirty = false;
    _invalidName = false;
    _docVisible = false;
    _error = null;
    if (_isNew) {
      final blank = ZxSupplier(
        id: 0,
        name: '',
        status: 1,
        settlementType: '',
      );
      _detail = blank;
      _editMode = true;
      _fillEditForm(blank);
      _efSettlementType = 'MONTHLY';
      return;
    }
    _detail = null;
    _editMode = false;
    unawaited(_fetchSupplier());
  }

  Future<void> _fetchSupplier() async {
    try {
      final data = await _api.fetchSupplier(widget.supplierId);
      if (!mounted) return;
      setState(() {
        _detail = _mapSupplier(data);
        _fillEditForm(_detail!);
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
        _detail = null;
        // 404 为「供应商不存在」空态，不属于加载失败错误态
        _error = (e.httpStatus == 404 || e.code == '404') ? null : e.userMessage;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _detail = null;
        _error = '加载失败，请稍后重试';
      });
    }
  }

  ZxSupplier _mapSupplier(ZxMasterSupplierData d) {
    return ZxSupplier(
      id: d.id,
      supplierCode: d.supplierCode,
      name: d.name,
      shortName: d.shortName,
      supplyType: d.supplyType,
      contactPerson: d.contactPerson,
      contactMobile: d.contactMobile,
      phone: d.phone,
      wechat: d.wechat,
      email: d.email,
      settlementType: d.settlementType,
      settlementDay: d.settlementDay,
      taxRate: d.taxRate,
      bankName: d.bankName,
      bankAccount: d.bankAccount,
      bankAccountName: d.bankAccountName,
      province: d.province,
      city: d.city,
      district: d.district,
      address: d.address,
      remark: d.remark,
      status: d.status,
      payable: d.payable,
      docs: d.docs
          .map((doc) => ZxSupplierDoc(
                no: doc.no,
                date: doc.date,
                amount: doc.amount,
                status: doc.status,
                statusType: doc.statusType,
                sub: doc.sub,
              ))
          .toList(),
    );
  }

  @override
  void dispose() {
    _enterCtrl.dispose();
    super.dispose();
  }

  void _fillEditForm(ZxSupplier s) {
    _efName = s.name;
    _efShortName = s.shortName;
    _efSupplyType = s.supplyType;
    _efContactPerson = s.contactPerson;
    _efContactMobile = s.contactMobile;
    _efSettlementType = s.settlementType.isEmpty ? 'CASH' : s.settlementType;
    _efSettlementDay = s.settlementDay == null ? '' : '${s.settlementDay}';
    _efRemark = s.remark;
    _efProvince = s.province;
    _efCity = s.city;
    _efDistrict = s.district;
    _efAddress = s.address;
  }

  void _markDirty() {
    _editDirty = true;
    _invalidName = false;
  }

  // ===== 数据派生 =====
  bool get _isOn => (_detail?.status ?? 0) == 1;
  String get _pageTitle => _isNew ? '新增供应商' : '供应商详情';
  String get _editStatusText {
    if (!_editMode) return '已保存';
    if (_isNew) return '未保存';
    return _editDirty ? '未保存' : '编辑中';
  }

  String get _supplyTypeView =>
      (_editMode ? _efSupplyType : (_detail?.supplyType ?? '')).trim();

  String get _settlementTypeView =>
      _editMode ? _efSettlementType : (_detail?.settlementType ?? '');

  List<({String label, String value, bool pending})> get _settleOptions {
    final list = <({String label, String value, bool pending})>[
      (label: '月结', value: 'MONTHLY', pending: false),
      (label: '现结', value: 'CASH', pending: false),
      (label: '货到付款', value: 'DELIVERY', pending: true),
      (label: '预付', value: 'PREPAY', pending: true),
    ];
    if (_settlementTypeView == 'QUARTERLY') {
      list.add((label: '季结', value: 'QUARTERLY', pending: false));
    }
    return list;
  }

  String get _settlementLabel {
    for (final o in _settleOptions) {
      if (o.value == _settlementTypeView) return o.label;
    }
    return '未设置';
  }

  double get _purchaseTotal => (_detail?.docs ?? const <ZxSupplierDoc>[])
      .where((d) => d.sub != '退货单')
      .fold<double>(0, (s, d) => s + d.amount);

  double get _payable => _detail?.payable ?? 0;
  String get _payableText => _payable > 0 ? '¥${_fmtMoney(_payable)}' : '—';

  String get _lastBuyText {
    final dates = (_detail?.docs ?? const <ZxSupplierDoc>[])
        .map((d) => d.date)
        .where((d) => d.isNotEmpty)
        .toList()
      ..sort((a, b) => a.compareTo(b));
    return dates.isEmpty ? '—' : dates.last;
  }

  String get _avatarText {
    final n = _detail?.name ?? '';
    return n.isEmpty ? '供' : n.substring(0, 1);
  }

  String get _fullAddressText {
    final d = _detail;
    if (d == null) return '';
    final addr = d.address.trim();
    if (addr.isNotEmpty &&
        ((d.province.isNotEmpty && addr.contains(d.province)) ||
            (d.city.isNotEmpty && addr.contains(d.city)))) {
      return addr;
    }
    return [d.province, d.city, d.district, addr]
        .where((s) => s.isNotEmpty)
        .join();
  }

  bool get _hasBank => (_detail != null &&
      (_detail!.bankName.isNotEmpty || _detail!.bankAccount.isNotEmpty));

  String get _taxRateText {
    final r = _detail?.taxRate ?? 0;
    if (r <= 0) return '';
    final v = (r * 100).toStringAsFixed(1);
    return '${v.replaceFirst(RegExp(r'\.0$'), '')}%';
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

  String _maskNo(String no) {
    final s = no.trim();
    if (s.isEmpty) return '—';
    if (s.length <= 4) return s;
    return '**** **** ${s.substring(s.length - 4)}';
  }

  // ===== 交互 =====
  void _goBack() {
    if (widget.onBack != null) {
      widget.onBack!();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _callPhone() async {
    final number = (_detail?.contactMobile ?? '').trim();
    if (number.isEmpty) return;
    try {
      await _zxSupplierPhoneChannel.invokeMethod<void>('dial', {
        'phoneNumber': number,
      });
    } on PlatformException catch (e) {
      if (mounted) _toast(e.message ?? '无法拨打电话');
    } on MissingPluginException {
      if (mounted) _toast('当前设备不支持拨号');
    }
  }

  void _openEdit() {
    final d = _detail;
    if (d == null) return;
    setState(() {
      _fillEditForm(d);
      _editMode = true;
      _editDirty = false;
      _invalidName = false;
    });
  }

  void _cancelEdit() {
    final d = _detail;
    if (d == null) return;
    setState(() {
      _fillEditForm(d);
      _editMode = false;
      _editDirty = false;
      _invalidName = false;
    });
  }

  Future<void> _submitEdit() async {
    final d = _detail;
    if (d == null) return;
    if (_efName.trim().isEmpty) {
      setState(() => _invalidName = true);
      return;
    }
    final body = <String, dynamic>{
      'name': _efName.trim(),
      'shortName': _efShortName.trim(),
      'supplyType': _efSupplyType.trim(),
      'contactPerson': _efContactPerson.trim(),
      'contactMobile': _efContactMobile.trim(),
      'settlementType': _efSettlementType,
      'settlementDay': int.tryParse(_efSettlementDay.trim()),
      'province': _efProvince.trim(),
      'city': _efCity.trim(),
      'district': _efDistrict.trim(),
      'address': _efAddress.trim(),
      'remark': _efRemark.trim(),
    };
    try {
      final ZxMasterSupplierData saved;
      if (_isNew) {
        saved = await _api.createSupplier(body);
      } else {
        saved = await _api.updateSupplier(widget.supplierId, body);
      }
      if (!mounted) return;
      setState(() {
        _detail = _mapSupplier(saved);
        _fillEditForm(_detail!);
        _editMode = false;
        _editDirty = false;
        _invalidName = false;
        _error = null;
      });
      if (_isNew) {
        // 对齐 H5 submitEdit(new)：成功后退出编辑态，700ms 后返回上一页。
        Future<void>.delayed(const Duration(milliseconds: 700), () {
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
    final d = _detail;
    if (d == null || !_editMode) return;
    final next = d.status == 1 ? 0 : 1;
    if (!_isNew) {
      try {
        final updated = await _api.updateSupplier(
          widget.supplierId,
          <String, dynamic>{'status': next},
        );
        if (!mounted) return;
        setState(() {
          _detail = _mapSupplier(updated);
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
      setState(() => d.status = next);
    }
  }

  Future<void> _pickSupplyType() async {
    final picked = await showZxPickerSheet<String>(
      context: context,
      title: '选择分类',
      options: [
        for (final c in _supplyCats) ZxSheetOption<String>(title: c, value: c),
      ],
      maxHeightFactor: 0.6,
    );
    if (picked != null) {
      setState(() {
        _efSupplyType = picked;
        _markDirty();
      });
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
                child: _detail == null
                    ? _buildNotFound()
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
                              _buildSettlementInfo(),
                              _buildRemarkCard(),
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
          if (_detail != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _buildActionBar(bottom),
            ),
          if (_docVisible) _buildDocSheet(bottom),
        ],
      ),
    );
  }

  Widget _buildHeader() {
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
                    key: const ValueKey('supplier-back'),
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
                _pageTitle,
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

  Widget _buildNotFound() {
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
                '供应商信息加载失败',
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
                onTap: () => unawaited(_fetchSupplier()),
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
          '供应商不存在或已失效',
          style: TextStyle(fontSize: 15, color: ZxColors.gray400),
        ),
      ),
    );
  }

  Widget _group({
    required String title,
    required String groupKey,
    required Widget child,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16.64, 12.48, 16.64, 0),
      child: Container(
        key: ValueKey('supplier-group-$groupKey'),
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
            if (title.isNotEmpty) _gtitle(title),
            child,
          ],
        ),
      ),
    );
  }

  Widget _gtitle(String title, {bool sub = false}) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16.64, sub ? 4.16 : 12.48, 16.64, 8.32),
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
              title,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w400,
                color: ZxColors.textSecondary,
              ),
            ),
          ),
        ],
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
    bool dashed = false,
  }) {
    final child = Container(
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: dashed ? Border.all(color: ZxColors.border, width: 0.57) : null,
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
    return child;
  }

  Widget _buildOverview() {
    final d = _detail!;
    final on = _isOn;
    final saved = _editStatusText == '已保存';
    final editing = _editStatusText == '编辑中';
    final editBg = saved
        ? const Color(0xFFECFDF5)
        : (editing ? ZxColors.primarySoft : ZxColors.warningSoft);
    final editFg = saved
        ? const Color(0xFF059669)
        : (editing ? ZxColors.primary : ZxColors.warning);
    return _group(
      title: '',
      groupKey: 'overview',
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
                  decoration: BoxDecoration(
                    color: on ? ZxColors.primary : ZxColors.gray300,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    _avatarText,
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
                      Text(
                        d.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w400,
                          color: ZxColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4.16),
                      Wrap(
                        spacing: 6.24,
                        runSpacing: 4.16,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (d.supplierCode.isNotEmpty)
                            Text(
                              d.supplierCode,
                              style: const TextStyle(
                                fontSize: 13,
                                fontFamily: 'monospace',
                                color: ZxColors.gray400,
                              ),
                            ),
                          if (d.supplyType.isNotEmpty)
                            _badge(
                              d.supplyType,
                              ZxColors.primarySoft,
                              ZxColors.primary,
                            ),
                          _badge(
                            on ? '合作中' : '已停用',
                            on
                                ? const Color(0xFFECFDF5)
                                : const Color(0xFFFEF2F2),
                            on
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
                  editBg,
                  editFg,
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
                    '累计采购',
                    '¥${_fmtMoney(_purchaseTotal)}',
                    ZxColors.primary,
                    fontSize: 19,
                  ),
                ),
                Expanded(
                  child: _statItem(
                    '应付账款',
                    _payableText,
                    _payable > 0 ? const Color(0xFFD97706) : ZxColors.gray400,
                    fontSize: 19,
                    leftBorder: true,
                  ),
                ),
                Expanded(
                  child: _statItem(
                    '最近采购',
                    _lastBuyText,
                    _lastBuyText == '—'
                        ? ZxColors.gray400
                        : ZxColors.textPrimary,
                    fontSize: 13,
                    leftBorder: true,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statItem(
    String label,
    String value,
    Color valueColor, {
    double fontSize = 19,
    bool leftBorder = false,
  }) {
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
              fontSize: fontSize,
              fontWeight: FontWeight.w400,
              fontFamily: 'monospace',
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBasicInfo() {
    final d = _detail!;
    final edit = _editMode;
    final rows = <Widget>[];
    // 供应商编码始终展示（编辑态也只读）
    rows.add(_viewRow(
      '供应商编码',
      d.supplierCode.isEmpty ? '自动生成' : d.supplierCode,
      placeholder: d.supplierCode.isEmpty,
    ));
    if (edit) {
      rows.add(_editRow(
        '供应商名称',
        'name',
        _efName,
        '请输入供应商名称',
        (v) => setState(() {
          _efName = v;
          _markDirty();
        }),
        invalid: _invalidName,
      ));
      rows.add(_editRow(
          '简称',
          'shortName',
          _efShortName,
          '用于开单快速选择',
          (v) => setState(() {
                _efShortName = v;
                _markDirty();
              })));
      rows.add(_categoryRow());
      rows.add(_editRow(
          '联系人',
          'contactPerson',
          _efContactPerson,
          '姓名',
          (v) => setState(() {
                _efContactPerson = v;
                _markDirty();
              })));
      rows.add(_editRow(
        '手机号',
        'contactMobile',
        _efContactMobile,
        '11 位手机号',
        (v) => setState(() {
          _efContactMobile = v;
          _markDirty();
        }),
        keyboardType: TextInputType.phone,
      ));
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
          '区县',
          'district',
          _efDistrict,
          '如 天河区',
          (v) => setState(() {
                _efDistrict = v;
                _markDirty();
              })));
      rows.add(_editRow(
          '详细地址',
          'address',
          _efAddress,
          '街道、门牌号',
          (v) => setState(() {
                _efAddress = v;
                _markDirty();
              }),
          last: true));
    } else {
      rows.add(_viewRow(
        '供应商名称',
        d.name.isEmpty ? '请输入供应商名称' : d.name,
        placeholder: d.name.isEmpty,
      ));
      rows.add(_viewRow(
        '简称',
        d.shortName.isEmpty ? '用于开单快速选择' : d.shortName,
        placeholder: d.shortName.isEmpty,
      ));
      rows.add(_categoryRow());
      rows.add(_viewRow(
        '联系人',
        d.contactPerson.isEmpty ? '未填写' : d.contactPerson,
        placeholder: d.contactPerson.isEmpty,
      ));
      rows.add(_viewRow(
        '手机号',
        d.contactMobile.isEmpty ? '—' : d.contactMobile,
        valueColor: d.contactMobile.isEmpty ? null : ZxColors.primary,
        onTap: d.contactMobile.isEmpty ? null : _callPhone,
      ));
      if (d.phone.isNotEmpty) rows.add(_viewRow('固定电话', d.phone));
      if (d.wechat.isNotEmpty) rows.add(_viewRow('微信', d.wechat));
      if (d.email.isNotEmpty) rows.add(_viewRow('邮箱', d.email));
      rows.add(_viewRow(
        '地址',
        _fullAddressText.isEmpty ? '未填写地址' : _fullAddressText,
        placeholder: _fullAddressText.isEmpty,
        last: true,
      ));
    }
    return _group(
      title: '基本信息',
      groupKey: 'basic',
      child: Column(children: rows),
    );
  }

  Widget _categoryRow() {
    final value = _supplyTypeView;
    final empty = value.isEmpty;
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 16.64, vertical: 11.44),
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
              padding: EdgeInsets.only(top: 0.52),
              child: Text('分类',
                  style: TextStyle(fontSize: 13, color: ZxColors.gray500)),
            ),
          ),
          const SizedBox(width: 10.4),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Flexible(
                  child: Text(
                    empty ? '未分类' : value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.4,
                      color: empty ? ZxColors.gray400 : ZxColors.textPrimary,
                    ),
                  ),
                ),
                if (_editMode) ...[
                  const SizedBox(width: 3.12),
                  const Text('▾',
                      style: TextStyle(fontSize: 13, color: ZxColors.gray400)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
    if (!_editMode) return content;
    return GestureDetector(
      key: const ValueKey('supplier-category-picker'),
      behavior: HitTestBehavior.opaque,
      onTap: _pickSupplyType,
      child: content,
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
              key: ValueKey('supplier-$field-box'),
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
                key: ValueKey('supplier-$field-input'),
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

  Widget _buildSettlementInfo() {
    final d = _detail!;
    final edit = _editMode;
    final showDay =
        _settlementTypeView != 'CASH' && _settlementTypeView != 'PREPAY';
    final children = <Widget>[];
    if (!edit) {
      children.add(_viewRow('结算方式', _settlementLabel));
    } else {
      children.add(Container(
        padding: const EdgeInsets.symmetric(horizontal: 16.64, vertical: 11.44),
        decoration: const BoxDecoration(
          border: Border(
            bottom: BorderSide(color: ZxColors.borderLight, width: 0.57),
          ),
        ),
        child: Wrap(
          spacing: 7.28,
          runSpacing: 7.28,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const SizedBox(
              width: 91.52,
              child: Text('结算方式',
                  style: TextStyle(fontSize: 13, color: ZxColors.gray500)),
            ),
            for (final opt in _settleOptions)
              _settlementChip(opt.label, opt.value, opt.pending),
          ],
        ),
      ));
    }
    if (showDay) {
      if (edit) {
        children.add(_editRow(
          '账期（天）',
          'settlementDay',
          _efSettlementDay,
          '如 30 表示月结 30 天',
          (v) => setState(() {
            _efSettlementDay = v;
            _markDirty();
          }),
          keyboardType: TextInputType.number,
        ));
      } else {
        final day = d.settlementDay;
        children.add(_viewRow(
          '账期（天）',
          day != null && day > 0 ? '$day 天' : '未设置',
          placeholder: day == null || day <= 0,
        ));
      }
    }
    if (_taxRateText.isNotEmpty) {
      children.add(_viewRow('税率', _taxRateText));
    }
    children.add(_viewRow('付款方式', '暂未填写', placeholder: true));
    children.add(_viewRow('税号', '暂未填写', placeholder: true));
    children.add(_gtitle('结算银行卡', sub: true));
    if (_hasBank) {
      children.add(Container(
        margin: const EdgeInsets.fromLTRB(16.64, 8.32, 16.64, 8.32),
        padding: const EdgeInsets.fromLTRB(16.64, 0, 16.64, 6.24),
        decoration: BoxDecoration(
          color: ZxColors.surface,
          borderRadius: BorderRadius.circular(16.64),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0A000000),
              blurRadius: 6.24,
              offset: Offset(0, 1.04),
            ),
          ],
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10.4),
          decoration: const BoxDecoration(
            border: Border(
              top: BorderSide(color: ZxColors.gray100, width: 0.57),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                d.bankName.isEmpty ? '未命名账户' : d.bankName,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: ZxColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4.16),
              Row(
                children: [
                  Text(
                    _maskNo(d.bankAccount),
                    style: const TextStyle(
                      fontSize: 13,
                      fontFamily: 'monospace',
                      color: ZxColors.gray500,
                    ),
                  ),
                  if (d.bankAccountName.isNotEmpty) ...[
                    const SizedBox(width: 8.32),
                    Expanded(
                      child: Text(
                        d.bankAccountName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: ZxColors.gray400,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ));
    } else {
      children.add(Container(
        margin: const EdgeInsets.fromLTRB(16.64, 8.32, 16.64, 8.32),
        decoration: BoxDecoration(
          color: ZxColors.surface,
          borderRadius: BorderRadius.circular(16.64),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0A000000),
              blurRadius: 6.24,
              offset: Offset(0, 1.04),
            ),
          ],
        ),
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16.64, vertical: 10.4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('暂无银行账户',
                  style: TextStyle(fontSize: 13, color: ZxColors.gray400)),
              SizedBox(height: 4.16),
              Text('（可稍后再补充）',
                  style: TextStyle(fontSize: 11, color: ZxColors.gray300)),
            ],
          ),
        ),
      ));
      children.add(const Padding(
        padding: EdgeInsets.fromLTRB(16.64, 6.24, 16.64, 12.48),
        child: Text(
          '暂未添加结算银行卡',
          style: TextStyle(fontSize: 13, color: ZxColors.gray400, height: 1.5),
        ),
      ));
    }
    return _group(
      title: '结算信息',
      groupKey: 'settlement',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  Widget _settlementChip(String label, String value, bool pending) {
    final active = !pending && _efSettlementType == value;
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 9.36, vertical: 4.16),
      decoration: BoxDecoration(
        color: pending
            ? Colors.transparent
            : (active ? ZxColors.primary : const Color(0xFFF0F0F0)),
        borderRadius: BorderRadius.circular(999),
        border:
            pending ? Border.all(color: ZxColors.border, width: 0.57) : null,
      ),
      child: Text(
        pending ? '$label·暂未开放' : label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          height: 1.2,
          color: pending
              ? ZxColors.gray400
              : (active ? Colors.white : ZxColors.gray500),
        ),
      ),
    );
    if (pending) {
      return KeyedSubtree(
        key: ValueKey('supplier-settle-$value'),
        child: child,
      );
    }
    return ZxPressable(
      key: ValueKey('supplier-settle-$value'),
      pressedScale: 0.96,
      onTap: () => setState(() {
        _efSettlementType = value;
        _markDirty();
      }),
      child: child,
    );
  }

  Widget _buildRemarkCard() {
    final d = _detail!;
    return _group(
      title: '备注',
      groupKey: 'remark',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16.64, vertical: 11.44),
        child: _editMode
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
                  key: const ValueKey('supplier-remark-input'),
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
                    hintText: '合作约定、对账日、配送要求等',
                    hintStyle: TextStyle(fontSize: 13, color: ZxColors.gray400),
                  ),
                ),
              )
            : Text(
                d.remark.isEmpty ? '暂未填写备注' : d.remark,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.6,
                  color: d.remark.isEmpty
                      ? ZxColors.gray400
                      : ZxColors.textSecondary,
                ),
              ),
      ),
    );
  }

  Widget _buildStatusCard() {
    final on = _isOn;
    return _group(
      title: '状态设置',
      groupKey: 'status',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16.64, vertical: 11.44),
        child: Row(
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('合作中',
                      style: TextStyle(fontSize: 13, color: ZxColors.gray500)),
                  SizedBox(height: 2.08),
                  Text(
                    '停用后开单/采购单选不到该供应商，历史单据不受影响',
                    style: TextStyle(
                        fontSize: 13, color: ZxColors.gray500, height: 1.4),
                  ),
                ],
              ),
            ),
            if (_editMode)
              GestureDetector(
                key: const ValueKey('supplier-status-switch'),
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
                on ? '合作中' : '已停用',
                on ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2),
                on ? const Color(0xFF059669) : const Color(0xFFDC2626),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryCard() {
    final docs = _detail?.docs ?? const <ZxSupplierDoc>[];
    return _group(
      title: docs.isEmpty ? '历史单据' : '历史单据（${docs.length}）',
      groupKey: 'history',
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

  _DocStyle _docStyleFor(String statusType) {
    switch (statusType) {
      case 'success':
        return _DocStyle(
          const Color(0xFFECFDF5),
          const Color(0xFF059669),
        );
      case 'warning':
        return _DocStyle(ZxColors.warningSoft, ZxColors.warning);
      case 'danger':
        return _DocStyle(const Color(0xFFFEF2F2), const Color(0xFFDC2626));
      case 'info':
        return _DocStyle(ZxColors.warning, Colors.white);
      default:
        return _DocStyle(const Color(0xFFF0F0F0), ZxColors.gray600);
    }
  }

  Widget _buildDocRow(ZxSupplierDoc d, {required bool last}) {
    final info = d.statusType == 'info';
    final typeStyle = info
        ? _DocStyle(ZxColors.warningSoft, ZxColors.warning)
        : _DocStyle(ZxColors.primarySoft, ZxColors.primary);
    return Container(
      decoration: last
          ? null
          : const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: ZxColors.borderLight, width: 0.57),
              ),
            ),
      child: GestureDetector(
        key: ValueKey('supplier-history-${d.no}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _docVisible = true),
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
                        fontWeight: FontWeight.w400,
                        color: ZxColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3.12),
                    Wrap(
                      spacing: 8.32,
                      runSpacing: 2.08,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _badge(
                          d.sub,
                          typeStyle.bg,
                          typeStyle.fg,
                          fontSize: 13,
                          hPad: 7.28,
                        ),
                        if (d.date.isNotEmpty)
                          Text(
                            d.date,
                            style: const TextStyle(
                                fontSize: 13, color: ZxColors.gray500),
                          ),
                        if (d.status.isNotEmpty)
                          Text(
                            d.status,
                            style: const TextStyle(
                                fontSize: 13, color: ZxColors.gray500),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10.4),
              Text(
                '¥${_fmtMoney(d.amount)}',
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w400,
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
              key: 'supplier-action-cancel',
              label: '取消',
              primary: false,
              onTap: _cancelEdit,
            ),
            _ActionSpec(
              key: 'supplier-action-save',
              label: '保存',
              primary: true,
              onTap: _submitEdit,
            ),
          ]
        : [
            _ActionSpec(
              key: 'supplier-action-edit',
              label: '修改',
              primary: true,
              onTap: _openEdit,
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
    final bg = spec.primary ? ZxColors.primary : ZxColors.surface;
    final fg = spec.primary ? Colors.white : ZxColors.gray600;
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
          border: spec.primary
              ? null
              : Border.all(color: ZxColors.border, width: 0.57),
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

  Widget _buildDocSheet(double bottom) {
    final docs = _detail?.docs ?? const <ZxSupplierDoc>[];
    final total = docs.fold<double>(0, (s, d) => s + d.amount);
    return Positioned.fill(
      child: GestureDetector(
        key: const ValueKey('supplier-doc-mask'),
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _docVisible = false),
        child: Container(
          color: const Color(0x2E0F172A),
          alignment: Alignment.bottomCenter,
          child: GestureDetector(
            onTap: () {},
            behavior: HitTestBehavior.opaque,
            child: Container(
              key: const ValueKey('supplier-doc-sheet'),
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
                          key: const ValueKey('supplier-doc-close'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setState(() => _docVisible = false),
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
                                          color: ZxColors.textPrimary,
                                        ),
                                      ),
                                    ),
                                    _badge(
                                      docs[i].status,
                                      _docStyleFor(docs[i].statusType).bg,
                                      _docStyleFor(docs[i].statusType).fg,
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

class _DocStyle {
  final Color bg;
  final Color fg;
  const _DocStyle(this.bg, this.fg);
}

class _ActionSpec {
  final String key;
  final String label;
  final bool primary;
  final VoidCallback onTap;

  const _ActionSpec({
    required this.key,
    required this.label,
    required this.primary,
    required this.onTap,
  });
}
