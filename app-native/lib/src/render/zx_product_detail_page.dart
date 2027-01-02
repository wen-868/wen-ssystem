/// 商品详情页（逐块对齐 H5 `pages/products/product-detail.vue` 预览真源）
///
/// 七张卡片顺序与内容：
/// 基本信息（左主图 + 右商品名称/商品品牌/商品分类；规格/净含量、主单位、
/// 商品条码、产地、酒精度、状态）/ 单位信息 / 价格信息 / 库存信息 /
/// 销售渠道 / 扩展信息 / 标签与标记；底栏为悬浮白色圆角卡。
/// 交互：行内下拉 + 自定义输入、主图行内操作、单位链行内编辑（添加辅单位直接追加
/// 一行，不再弹内容弹窗）、价格矩阵双向换算、开关 / 标签 / 渠道、编辑锁与三态徽标。

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'dart:async';
import '../form/form_controller.dart';
import '../form/product_archive_template.dart';
import '../api/zx_api_client.dart';
import '../api/zx_auth_service.dart';
import '../api/zx_master_api.dart';
import '../hybrid/platform_capabilities.dart';
import '../sync/sync_service.dart';
import 'zx_form_field.dart' show ZxBoundTextField, ZxScanIcon;
import 'zx_form_primitives.dart';
import 'zx_camera_scan.dart';
import 'zx_page_header.dart';
import 'zx_theme.dart';

double _num(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

int _int(dynamic value) {
  if (value is num) return value.round();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

class ZxProductDetailPage extends StatefulWidget {
  final String? productId;
  final VoidCallback? onBack;
  final ZxMasterApi? api;
  final ZxAuthService? authService;
  final VoidCallback? onSessionExpired;

  const ZxProductDetailPage({
    Key? key,
    this.productId,
    this.onBack,
    this.api,
    this.authService,
    this.onSessionExpired,
  }) : super(key: key);

  @override
  State<ZxProductDetailPage> createState() => _ZxProductDetailPageState();
}

class _ZxProductDetailPageState extends State<ZxProductDetailPage>
    with TickerProviderStateMixin {
  static const List<String> _trackedKeys = [
    'mainImage',
    'spuName',
    'brandName',
    'categoryName',
    'specs',
    'mainUnit',
    'barcode',
    'origin',
    'alcoholContent',
    'status',
    'units',
    'retailPrice',
    'wholesalePrice',
    'costPrice',
    'miniappPrice',
    'storePrice',
    'warningThreshold',
    'availableQty',
    'saleChannels',
    'enabled',
    'traceEnabled',
    'shelfLifeOn',
    'batchOn',
    'onSale',
    'marketingTags',
    'isNew',
    'isRecommend',
  ];

  static const List<String> _brandOptions = ['示例品牌', '飞天茅台', '可口可乐', '农夫山泉'];
  static const List<String> _specOptions = [
    '500ml×6瓶/箱',
    '330ml×24罐/箱',
    '550ml×24瓶/箱',
    '104g×12桶/箱',
    '标准规格',
  ];
  static const List<String> _unitOptions = ['瓶', '箱', '桶', '袋', '个'];
  static const List<String> _originOptions = ['中国', '法国', '意大利', '日本'];
  static const List<String> _categoryOptions = ['酒水饮料', '休闲食品', '日用百货', '粮油调味'];
  static const List<(String, String)> _channels = [
    ('门店零售', 'STORE_RETAIL'),
    ('门店批发', 'STORE_WHOLESALE'),
    ('小程序零售', 'MINIAPP_RETAIL'),
    ('小程序批发', 'MINIAPP_WHOLESALE'),
    ('京东秒送', 'jd'),
    ('美团', 'mt'),
    ('饿了么', 'ele'),
  ];
  late final AnimationController _enterCtrl;
  late final Animation<double> _enterAnim;
  late final AnimationController _pulseCtrl;
  late ZxFormModel _model;
  bool _loaded = false;
  bool _loading = true;
  bool _listenerAttached = false;
  String? _loadError;
  bool _editable = false;
  bool _dirty = false;
  Map<String, String> _baseline = {};
  Map<String, dynamic>? _editSnapshot;
  List<List<String>?>? _editPairOrder;
  String? _dropOpen;
  bool _imagePanelOpen = false;
  bool _imageLinkOpen = false;
  String? _guideTarget;
  final TextEditingController _customCtrl = TextEditingController();
  final TextEditingController _imageLinkCtrl = TextEditingController();
  final TextEditingController _tagCtrl = TextEditingController();
  final FocusNode _barcodeFocus = FocusNode();
  final FocusNode _imageLinkFocus = FocusNode();
  final GlobalKey _spuNameGuideKey = GlobalKey();
  final GlobalKey _unitGuideKey = GlobalKey();
  final GlobalKey _retailGuideKey = GlobalKey();
  final GlobalKey _imageLinkGuideKey = GlobalKey();
  final Map<ZxUnit, FocusNode> _unitBarcodeFocus = <ZxUnit, FocusNode>{};
  final Map<ZxUnit, FocusNode> _newUnitNameFocus = <ZxUnit, FocusNode>{};
  final Set<ZxUnit> _newUnitRefs = <ZxUnit>{};

  /// 当前服务端读取的商品快照（供保存后刷新与价格计算使用）。
  ZxProductDetailData? productDetailData;

  /// 单位换算行内正在编辑的 a/b 原始输入（a 上一级 = b 本级），避免换算因子归一化把方向翻转。
  final Map<ZxUnit, List<String>> _unitPairs = <ZxUnit, List<String>>{};

  late final ZxMasterApi _api =
      widget.api ?? ZxMasterApi(client: ZxSyncBootstrap.runtime.apiClient);
  late final ZxAuthService _auth = widget.authService ?? ZxSyncBootstrap.auth;

  static const TextStyle _labelStyle = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w400,
    color: ZxColors.gray500,
  );

  @override
  void initState() {
    super.initState();
    _enterCtrl = AnimationController(
      vsync: this,
      duration: ZxThemeCenter.tokens.motion.slow,
    );
    _enterAnim = CurvedAnimation(
      parent: _enterCtrl,
      curve: ZxThemeCenter.tokens.motion.easeEnter,
    );
    _enterCtrl.forward();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: ZxThemeCenter.tokens.motion.guide,
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && _guideTarget != null) {
          setState(() => _guideTarget = null);
        }
      });
    unawaited(_initModel());
  }

  @override
  void didUpdateWidget(covariant ZxProductDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.productId != widget.productId) {
      unawaited(_initModel());
    }
  }

  @override
  void dispose() {
    if (_listenerAttached) _model.removeListener(_onModelChanged);
    _enterCtrl.dispose();
    _pulseCtrl.dispose();
    _customCtrl.dispose();
    _imageLinkCtrl.dispose();
    _tagCtrl.dispose();
    _barcodeFocus.dispose();
    _imageLinkFocus.dispose();
    _disposeUnitFocusNodes();
    super.dispose();
  }

  /// 操作引导：在需要用户操作的位置闪红色边框（不依赖阅读提示文案）。
  void _guide(String target) {
    setState(() => _guideTarget = target);
    _pulseCtrl.forward(from: 0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = switch (target) {
        'spuName' => _spuNameGuideKey.currentContext,
        'unitName' => _unitGuideKey.currentContext,
        'retailPrice' => _retailGuideKey.currentContext,
        'imageLink' => _imageLinkGuideKey.currentContext,
        _ => null,
      };
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: ZxTheme.of(context).motion.scroll,
          curve: ZxTheme.of(context).motion.easeOut,
          alignment: 0.35,
        );
      }
      if (target == 'imageLink') {
        _imageLinkFocus.requestFocus();
      } else if (target == 'unitName' && _newUnitNameFocus.isNotEmpty) {
        _newUnitNameFocus.values.last.requestFocus();
      }
    });
  }

  Widget _guideWrap(
    String target,
    Widget child, {
    BorderRadius? radius,
  }) {
    return AnimatedBuilder(
      animation: _pulseCtrl,
      builder: (_, inner) {
        final active = _guideTarget == target && _pulseCtrl.value < 1.0;
        final t = _pulseCtrl.value;
        final opacity =
            active ? 0.35 + 0.65 * math.sin(t * math.pi * 6).abs() : 0.0;
        return DecoratedBox(
          key: ValueKey('zx-guide-$target'),
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: radius ?? BorderRadius.circular(8),
            border: active
                ? Border.all(
                    color: ZxColors.danger.withValues(alpha: opacity),
                    width: 2,
                  )
                : null,
          ),
          child: inner,
        );
      },
      child: child,
    );
  }

  void _disposeUnitFocusNodes() {
    for (final node in _unitBarcodeFocus.values) {
      node.dispose();
    }
    _unitBarcodeFocus.clear();
    for (final node in _newUnitNameFocus.values) {
      node.dispose();
    }
    _newUnitNameFocus.clear();
    _newUnitRefs.clear();
  }

  /// 保存后仅新增单位行的名称输入框转为文本，释放其 FocusNode；条码输入框继续沿用原节点。
  void _releaseNewUnitFocusNodesAfterBuild() {
    final oldNodes = _newUnitNameFocus.values.toList();
    _newUnitNameFocus.clear();
    _newUnitRefs.clear();
    if (oldNodes.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final node in oldNodes) {
        node.dispose();
      }
    });
  }

  /// 模型重置后，旧单位行的 FocusNode 等重建完成后再释放，避免输入框仍挂载时被销毁。
  void _releaseUnitFocusNodesAfterBuild() {
    final oldNodes = <FocusNode>[
      ..._unitBarcodeFocus.values,
      ..._newUnitNameFocus.values,
    ];
    _unitBarcodeFocus.clear();
    _newUnitNameFocus.clear();
    _newUnitRefs.clear();
    if (oldNodes.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final node in oldNodes) {
        node.dispose();
      }
    });
  }

  Future<void> _initModel() async {
    if (!mounted) return;
    _loading = true;
    _loadError = null;
    if (_loaded) {
      setState(() {
        _loaded = false;
      });
    }

    final rawId = widget.productId ?? '';
    final id = int.tryParse(rawId);
    if (rawId.isEmpty || id == null) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loaded = false;
        _loadError = null;
      });
      return;
    }

    final ZxProductDetailData product;
    try {
      product = await _api.fetchProductDetail(id);
      productDetailData = product;
    } on ZxApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        await _auth.expireSession();
        if (!mounted) return;
        setState(() {
          _loading = false;
          _loaded = false;
          _loadError = null;
        });
        widget.onSessionExpired?.call();
        return;
      }
      setState(() {
        _loading = false;
        _loaded = false;
        _loadError =
            (e.httpStatus == 404 || e.code == '404') ? null : e.userMessage;
      });
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loaded = false;
        _loadError = '加载失败，请稍后重试';
      });
      return;
    }
    if (!mounted) return;

    final units = product.unitChain;
    final mainUnit = units.isNotEmpty
        ? units.firstWhere((u) => u.isMain).name
        : product.unit;
    final values = <String, dynamic>{
      'spuId': product.spuId,
      'skuId': product.primarySku.id,
      'spuName': product.name,
      'brandName': product.brandName,
      'categoryName': product.categoryName,
      'specs': product.specs,
      'mainUnit': mainUnit,
      'barcode': product.primarySku.barcode,
      'origin': product.origin,
      'alcoholContent': product.alcoholContent,
      'status': product.status,
      'mainImage': product.mainImage,
      'units': units,
      'retailPrice': product.primarySku.retailPrice,
      'wholesalePrice': product.primarySku.wholesalePrice,
      'costPrice': product.primarySku.costPrice,
      'miniappPrice': product.primarySku.miniappPrice,
      'storePrice': product.primarySku.storePrice,
      'availableQty': product.primarySku.availableQty,
      'warningThreshold': product.primarySku.warningThreshold,
      'saleChannels': product.saleChannels,
      'enabled': product.enabled,
      'traceEnabled': product.primarySku.traceEnabled,
      'shelfLifeOn': product.shelfLifeOn,
      'batchOn': product.batchOn,
      'onSale': product.status == 'ON_SALE',
      'createdAt': product.createdAt,
      'updatedAt': product.updatedAt,
      'marketingTags': product.marketingTags,
      'isNew': product.isNew,
      'isRecommend': product.isRecommend,
    };
    final model = ZxFormModel(
      definition: productArchiveDefinition,
      tenantId: 'T001',
      values: values,
    );
    if (_listenerAttached) {
      _model.removeListener(_onModelChanged);
    }
    _model = model;
    _listenerAttached = true;
    _model.addListener(_onModelChanged);
    _editable = false;
    _dirty = false;
    _editSnapshot = null;
    _editPairOrder = null;
    _baseline = _snapshotOf(values);
    _dropOpen = null;
    _imagePanelOpen = false;
    _imageLinkOpen = false;
    _tagCtrl.clear();
    _unitPairs.clear();
    _releaseUnitFocusNodesAfterBuild();
    setState(() {
      _loading = false;
      _loaded = true;
      _loadError = null;
    });
  }

  static String _signature(dynamic v) {
    if (v == null) return '';
    if (v is List<ZxUnit>) {
      return v
          .map((u) =>
              '${u.name}:${u.baseFactor}:${u.barcode}:${u.isBase}:${u.isMain}')
          .join('|');
    }
    if (v is List) return v.map((e) => e.toString()).join('|');
    if (v is num) return v.toString();
    return v.toString();
  }

  Map<String, String> _snapshotOf(Map<String, dynamic> values) {
    final out = <String, String>{};
    for (final key in _trackedKeys) {
      out[key] = _signature(values[key]);
    }
    return out;
  }

  int get _changedCount {
    var count = 0;
    for (final key in _trackedKeys) {
      if (_signature(_model.value(key)) != (_baseline[key] ?? '')) count++;
    }
    return count;
  }

  void _onModelChanged() {
    if (!mounted) return;
    final changed = _changedCount;
    setState(() => _dirty = _editable && changed > 0);
  }

  String _str(String key) => (_model.value(key) ?? '').toString();

  /// 兼容服务端 List 与本地逗号分隔字符串两类取值（saleChannels 等）。
  List<String> _stringListOf(String key) {
    final v = _model.value(key);
    if (v is List) {
      return v.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
    }
    final s = (v ?? '').toString().trim();
    if (s.isEmpty) return const <String>[];
    return s
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  void _setValue(String key, dynamic value) {
    _model.setValue(key, value);
  }

  void _toast(String message, {bool success = false}) {
    if (!mounted) return;
    showZxToast(context, message, success: success);
  }

  // ───────────────────────── 页头 / 底栏 ─────────────────────────

  String get _statusText {
    if (!_editable) return '已保存';
    return _dirty ? '未保存' : '编辑中';
  }

  Color get _statusBg {
    if (!_editable) return const Color(0xFFECFDF5);
    return _dirty ? const Color(0xFFFFF7ED) : const Color(0xFFFFFBEB);
  }

  Color get _statusFg {
    if (!_editable) return const Color(0xFF059669);
    return _dirty ? const Color(0xFFEA580C) : const Color(0xFFD97706);
  }

  void _handleBack() {
    if (_dirty) _toast('已放弃改动');
    if (widget.onBack != null) {
      widget.onBack!();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  Map<String, dynamic> _captureForRestore() {
    final out = <String, dynamic>{};
    _model.values.forEach((key, value) {
      if (value is List<ZxUnit>) {
        out[key] = value.map((u) => u.copy()).toList();
      } else if (value is List) {
        out[key] = List<dynamic>.from(value);
      } else {
        out[key] = value;
      }
    });
    return out;
  }

  void _enterEdit() {
    _editSnapshot = _captureForRestore();
    final units = _units();
    _editPairOrder = [
      for (var i = 0; i < units.length; i++)
        i == 0 ? null : List<String>.from(_pairFor(units, i)),
    ];
    setState(() => _editable = true);
    _toast('已进入编辑模式');
  }

  /// 输入内容后点空白处：提交当前输入（自定义下拉 / 标签 / 图片链接）并收起键盘。
  void _commitPendingInputs() {
    if (_tagCtrl.text.trim().isNotEmpty) _addTag();
    if (_imageLinkOpen && _imageLinkCtrl.text.trim().isNotEmpty) {
      _applyImageLink();
    }
  }

  void _handleBlankTap() {
    final drop = _dropOpen;
    if (drop != null) {
      if (_customCtrl.text.trim().isNotEmpty) {
        _pickCustom(drop, _customCtrl.text);
      } else {
        setState(() {
          _dropOpen = null;
          _customCtrl.clear();
        });
      }
    }
    _commitPendingInputs();
    FocusScope.of(context).unfocus();
  }

  void _cancelEdit() {
    final snap = _editSnapshot;
    if (snap != null) {
      snap.forEach((key, value) {
        if (value is List<ZxUnit>) {
          _model.setValue(key, value.map((u) => u.copy()).toList());
        } else if (value is List) {
          _model.setValue(key, List<dynamic>.from(value));
        } else {
          _model.setValue(key, value);
        }
      });
    }
    final pairOrder = _editPairOrder;
    final restoredUnits = _units();
    _unitPairs.clear();
    if (pairOrder != null) {
      for (var i = 1; i < restoredUnits.length && i < pairOrder.length; i++) {
        final pair = pairOrder[i];
        if (pair != null)
          _unitPairs[restoredUnits[i]] = List<String>.from(pair);
      }
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _editable = false;
      _dirty = false;
      _editSnapshot = null;
      _editPairOrder = null;
      _dropOpen = null;
      _imagePanelOpen = false;
      _imageLinkOpen = false;
      _customCtrl.clear();
      _tagCtrl.clear();
      _releaseUnitFocusNodesAfterBuild();
    });
    _toast('已还原改动');
  }

  String? _unitError() {
    final seen = <String>{};
    for (final u in _units()) {
      final name = u.name.trim();
      if (name.isEmpty) return '请输入单位名称';
      if (!seen.add(name)) return '单位「$name」已存在';
      if (u.baseFactor <= 0) return '换算比例必须大于 0';
    }
    return null;
  }

  Future<void> _save() async {
    _syncUnitsFromPairs();
    final units = _units();
    for (final u in units) {
      u.name = u.name.trim();
    }
    if (units.isNotEmpty) _updateUnits(units);
    if (_unitError() != null) {
      _guide('unitName');
      return;
    }
    final result = _model.validate();
    if (!result.valid) {
      final target =
          result.errors.keys.isEmpty ? 'spuName' : result.errors.keys.first;
      _guide(target == 'retailPrice' ? 'retailPrice' : 'spuName');
      return;
    }

    final spuId = _int(_model.value('spuId'));
    if (spuId == 0) {
      _toast('商品编号不存在，请刷新后重试');
      return;
    }

    try {
      final retail = _num(_model.value('retailPrice'));
      final wholesale = _num(_model.value('wholesalePrice'));
      final mainUnit = _str('mainUnit').trim();
      final brandName = _str('brandName').trim();
      final categoryName = _str('categoryName').trim();
      final specs = _str('specs').trim();
      final origin = _str('origin').trim();
      final productBody = <String, dynamic>{
        'name': _str('spuName').trim(),
        // 对齐 H5 product-detail.vue 的 SPU 提交：品牌/分类按名称字符串提交。
        'unit': mainUnit.isEmpty ? productDetailData?.unit : mainUnit,
        'alcoholContent': _str('alcoholContent').trim().isEmpty
            ? null
            : _num(_str('alcoholContent')),
        'saleChannels': _stringListOf('saleChannels'),
        'status': _str('status').isEmpty ? 'ON_SALE' : _str('status'),
        'isNew': _model.value('isNew') == true,
        'isRecommend': _model.value('isRecommend') == true,
        'enabled': _str('enabled') != 'false',
        'shelfLifeOn': _str('shelfLifeOn') != 'false',
        'batchOn': _str('batchOn') == 'true',
        'mainImage': _str('mainImage').trim(),
      };
      if (brandName.isNotEmpty) productBody['brand'] = brandName;
      if (categoryName.isNotEmpty) productBody['category'] = categoryName;
      if (specs.isNotEmpty) productBody['specs'] = specs;
      if (origin.isNotEmpty) productBody['origin'] = origin;
      await _api.updateProduct(spuId, productBody);

      final skuId =
          productDetailData?.primarySku.id ?? _int(_model.value('skuId'));
      if (skuId > 0) {
        // 单位链维护：按服务端单位 id 对编辑后的单位行做增/改/删。
        final serverSku = productDetailData?.primarySku;
        final serverUnits = serverSku?.units ?? const <ZxProductUnitData>[];
        final editedNames = units.map((u) => u.name).toSet();
        final serverByName = <String, ZxProductUnitData>{
          for (final u in serverUnits) u.unitName: u,
        };
        for (final u in units) {
          final body = <String, dynamic>{
            'unitName': u.name,
            'ratio': u.baseFactor,
            'barcode': u.barcode,
            'retailPrice': u.price ?? 0,
            'wholesalePrice': u.price ?? 0,
            'storePrice': u.price ?? 0,
            'miniappPrice': u.price ?? 0,
          };
          final existing = serverByName[u.name];
          if (existing == null) {
            await _api.addSkuUnit(skuId, body);
          } else if (existing.ratio != u.baseFactor ||
              existing.barcode != u.barcode ||
              existing.unitName != u.name) {
            await _api.updateSkuUnit(skuId, existing.id, body);
          }
        }
        for (final old in serverUnits) {
          if (!editedNames.contains(old.unitName)) {
            await _api.deleteSkuUnit(skuId, old.id);
          }
        }
        final editedBarcode = _str('barcode').trim();
        if (serverSku != null &&
            editedBarcode.isNotEmpty &&
            editedBarcode != serverSku.barcode) {
          await _api.updateSkuBarcode(skuId, editedBarcode);
        }
      }
      await _api.updateSkuPrice(skuId > 0 ? skuId : spuId, {
        'costPrice': _num(_model.value('costPrice')),
        'retailPrice': retail,
        'wholesalePrice': wholesale,
        'miniappPrice': _num(_model.value('miniappPrice')),
        'storePrice': _num(_model.value('storePrice')),
      });
      // 仅当追溯开关 / 预警阈值 dirty 时最小提交这两个字段：
      // 不发送 skuName / boxUnit / boxRatio，避免清空既有 SKU 箱规格。
      final traceNow = _str('traceEnabled') == 'true';
      final warningNow = _num(_model.value('warningThreshold'));
      final traceDirty =
          _signature(traceNow) != (_baseline['traceEnabled'] ?? '');
      final warningDirty =
          _signature(warningNow) != (_baseline['warningThreshold'] ?? '');
      if (skuId > 0 && (traceDirty || warningDirty)) {
        await _api.updateSku(skuId, <String, dynamic>{
          'traceEnabled': traceNow,
          'warningThreshold': warningNow,
        });
      }
      // 营销标签：仅 dirty 时走独立端点 PUT /api/admin/products/:spuId/marketing-tags
      if (_signature(_model.value('marketingTags')) !=
          (_baseline['marketingTags'] ?? '')) {
        await _api.setMarketingTags(spuId, _tags());
      }
      if (!mounted) return;
      // 重新读取并刷新快照，确保本地与服务端一致
      try {
        final refreshed = await _api.fetchProductDetail(spuId);
        productDetailData = refreshed;
        _applyRefreshedData(refreshed);
      } catch (_) {
        // 刷新失败不阻断保存结果，保留当前模型
      }
      FocusScope.of(context).unfocus();
      setState(() {
        _editable = false;
        _dirty = false;
        _editSnapshot = null;
        _editPairOrder = null;
        _dropOpen = null;
        _imagePanelOpen = false;
        _imageLinkOpen = false;
        _releaseNewUnitFocusNodesAfterBuild();
        _baseline = {
          for (final key in _trackedKeys) key: _signature(_model.value(key)),
        };
      });
      _toast('已保存', success: true);
    } on ZxApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        await _auth.expireSession();
        if (!mounted) return;
        widget.onSessionExpired?.call();
        return;
      }
      setState(() {
        _editable = true;
      });
      _toast(e.userMessage);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _editable = true;
      });
      _toast('保存失败，请稍后重试');
    }
  }

  /// 把从服务端刷新的商品数据回填到模型，保持 UI 与服务端一致。
  void _applyRefreshedData(ZxProductDetailData data) {
    _model.setValue('spuName', data.name);
    _model.setValue('brandName', data.brandName);
    _model.setValue('categoryName', data.categoryName);
    _model.setValue('mainImage', data.mainImage);
    _model.setValue('specs', data.specs);
    _model.setValue(
        'mainUnit',
        data.unitChain.isNotEmpty
            ? data.unitChain.firstWhere((u) => u.isMain).name
            : data.unit);
    _model.setValue('barcode', data.primarySku.barcode);
    _model.setValue('origin', data.origin);
    _model.setValue('alcoholContent', data.alcoholContent);
    _model.setValue('status', data.status);
    _model.setValue('retailPrice', data.primarySku.retailPrice);
    _model.setValue('wholesalePrice', data.primarySku.wholesalePrice);
    _model.setValue('costPrice', data.primarySku.costPrice);
    _model.setValue('miniappPrice', data.primarySku.miniappPrice);
    _model.setValue('storePrice', data.primarySku.storePrice);
    _model.setValue('availableQty', data.primarySku.availableQty);
    _model.setValue('warningThreshold', data.primarySku.warningThreshold);
    _model.setValue('saleChannels', data.saleChannels);
    _model.setValue('enabled', data.enabled);
    _model.setValue('traceEnabled', data.primarySku.traceEnabled);
    _model.setValue('shelfLifeOn', data.shelfLifeOn);
    _model.setValue('batchOn', data.batchOn);
    _model.setValue('marketingTags', data.marketingTags);
    _model.setValue('isNew', data.isNew);
    _model.setValue('isRecommend', data.isRecommend);
    final refreshedUnits = data.unitChain;
    if (refreshedUnits.isNotEmpty) {
      _model.setValue('units', refreshedUnits);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    if (!_loaded) {
      return Scaffold(
        backgroundColor: ZxTheme.of(context).pageChrome.pageBackground,
        body: Column(
          children: [
            _buildHeader(),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _buildUnavailable(),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      backgroundColor: ZxTheme.of(context).pageChrome.pageBackground,
      body: Column(
        children: [
          _buildHeader(),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: _editable ? _handleBlankTap : () => _guide('edit'),
                    child: AnimatedBuilder(
                      animation: _enterAnim,
                      builder: (_, child) {
                        final v = _enterAnim.value;
                        return Opacity(
                          opacity: v,
                          child: Transform.translate(
                            offset: Offset(0, 12 * (1 - v)),
                            child: child,
                          ),
                        );
                      },
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 110),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildBasicCard(),
                            _buildUnitsCard(),
                            _buildPricesCard(),
                            _buildStockCard(),
                            _buildChannelsCard(),
                            _buildExtendedCard(),
                            _buildTagsCard(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(12, 0, 12, 12 + bottom),
                    child: _buildBottomBar(),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUnavailable() {
    final error = _loadError;
    if (error != null && error.isNotEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20.8, vertical: 60),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline,
                  size: 36, color: ZxColors.gray300),
              const SizedBox(height: 10),
              const Text(
                '商品信息加载失败',
                style: TextStyle(fontSize: 15, color: ZxColors.textPrimary),
              ),
              const SizedBox(height: 6),
              Text(
                error,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: ZxColors.gray500),
              ),
              const SizedBox(height: 14),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => unawaited(_initModel()),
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
          '商品不存在或已失效',
          style: TextStyle(fontSize: 15, color: ZxColors.gray400),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final motion = ZxTheme.of(context).motion;
    return ZxPageHeader(
      key: const ValueKey('product-detail-header'),
      title: '商品信息',
      backKey: const ValueKey('product-detail-back'),
      onBack: _handleBack,
      trailing: AnimatedContainer(
        duration: motion.base,
        curve: motion.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: _statusBg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: motion.base,
              curve: motion.easeOut,
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _statusFg,
              ),
            ),
            const SizedBox(width: 5),
            AnimatedDefaultTextStyle(
              duration: motion.base,
              curve: motion.easeOut,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: _statusFg,
              ),
              child: Text(_statusText),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomBar() {
    final qty = zxToNumber(_model.value('availableQty'));
    final stockAmt = _stockAmountText();
    final editable = _editable;
    final canSave = !editable || _dirty;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: ZxTheme.of(context).card.background,
        borderRadius: BorderRadius.circular(
          ZxTheme.of(context).spacing.panelRadius,
        ),
        boxShadow: ZxTheme.of(context).card.raisedShadow,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text.rich(
                  _dirty
                      ? TextSpan(children: [
                          const TextSpan(text: '有 '),
                          TextSpan(
                            text: '$_changedCount',
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w800,
                              color: ZxColors.primary,
                            ),
                          ),
                          const TextSpan(text: ' 项改动未保存'),
                        ])
                      : const TextSpan(text: '内容未变更'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: ZxColors.gray500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  stockAmt,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    fontFamily: 'monospace',
                    letterSpacing: -0.3,
                    color: qty > 0 ? ZxColors.primary : ZxColors.gray300,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          if (editable) ...[
            ZxPressable(
              pressedScale: ZxTheme.of(context).motion.pressChip,
              onTap: _cancelEdit,
              child: Container(
                height: 42,
                constraints: const BoxConstraints(minWidth: 75),
                padding: const EdgeInsets.symmetric(horizontal: 20),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: ZxColors.gray50,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: ZxColors.border),
                ),
                child: const Text(
                  '取消',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                    color: ZxColors.gray500,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          _guideWrap(
            'edit',
            ZxPressable(
              pressedScale: ZxTheme.of(context).motion.pressChip,
              enabled: canSave,
              onTap: editable ? (canSave ? _save : null) : _enterEdit,
              child: Container(
                height: 42,
                constraints: const BoxConstraints(minWidth: 75),
                padding: const EdgeInsets.symmetric(horizontal: 20),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: canSave ? ZxColors.primary : ZxColors.gray300,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: canSave
                      ? const [
                          BoxShadow(
                            color: ZxColors.primary250,
                            blurRadius: 12,
                            offset: Offset(0, 4),
                          ),
                        ]
                      : null,
                ),
                child: Text(
                  editable ? '保存' : '修改',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            radius: BorderRadius.circular(16),
          ),
        ],
      ),
    );
  }

  // ───────────────────────── 通用卡片 / 行 ─────────────────────────

  Widget _group({
    required String title,
    Widget? badge,
    required List<Widget> children,
  }) {
    final card = ZxTheme.of(context).card;
    return Container(
      margin: EdgeInsets.only(bottom: card.sectionGap),
      decoration: zxCardDecoration(
        context,
        radius: card.formRadius,
        bordered: false,
        shadow: card.raisedShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Container(
                  width: 3,
                  height: 12,
                  decoration: BoxDecoration(
                    color: ZxColors.primary,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 7),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: ZxColors.gray500,
                  ),
                ),
                if (badge != null) ...[
                  const Spacer(),
                  badge,
                ],
              ],
            ),
          ),
          ...children,
        ],
      ),
    );
  }

  Widget _flatRow({
    required String label,
    required Widget child,
    bool last = false,
    double labelWidth = 82,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(
                bottom: BorderSide(color: ZxColors.gray100, width: 1)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: labelWidth,
            child: Text(label, style: _labelStyle),
          ),
          const SizedBox(width: 10),
          Expanded(child: child),
        ],
      ),
    );
  }

  Widget _flatInput(
    String key, {
    String? placeholder,
    bool mono = false,
    TextAlign align = TextAlign.right,
    ValueChanged<String>? onChanged,
    FocusNode? focusNode,
  }) {
    final enabled = _editable;
    final raw = _model.value(key) ?? '';
    return ZxBoundTextField(
      value: raw,
      enabled: enabled,
      focusNode: focusNode,
      textAlign: align,
      keyboardType: key == 'warningThreshold'
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      style: TextStyle(
        fontSize: 15,
        fontWeight: mono ? FontWeight.w600 : FontWeight.w500,
        fontFamily: mono ? 'monospace' : null,
        color: enabled ? ZxColors.textPrimary : ZxColors.gray600,
      ),
      onChanged: onChanged ??
          (v) {
            if (key == 'warningThreshold') {
              final parsed = num.tryParse(v.trim());
              _setValue(key, parsed ?? 0);
            } else {
              _setValue(key, v);
            }
          },
      decoration: InputDecoration(
        isDense: true,
        filled: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        contentPadding: EdgeInsets.zero,
        hintText: placeholder ?? '',
        hintStyle: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w400,
          color: ZxColors.gray300,
        ),
      ),
    );
  }

  Widget _selectRow(
    String dropKey,
    String label,
    String value, {
    bool compact = false,
  }) {
    final active = _dropOpen == dropKey;
    final labelWidget = Text(label, style: _labelStyle);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: !_editable ? null : () => _toggleDrop(dropKey),
      child: AnimatedContainer(
        duration: ZxTheme.of(context).motion.fast,
        curve: ZxTheme.of(context).motion.easeOut,
        padding: compact
            ? const EdgeInsets.symmetric(vertical: 6)
            : const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: active ? ZxColors.gray50 : Colors.transparent,
          border: compact
              ? null
              : const Border(
                  bottom: BorderSide(color: ZxColors.gray100, width: 1)),
        ),
        child: Row(
          children: [
            if (compact)
              labelWidget
            else
              SizedBox(width: 82, child: labelWidget),
            SizedBox(width: compact ? 6 : 10),
            Expanded(
              child: AnimatedDefaultTextStyle(
                duration: ZxTheme.of(context).motion.fast,
                curve: ZxTheme.of(context).motion.easeOut,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: value.isEmpty ? FontWeight.w400 : FontWeight.w500,
                  color: value.isEmpty
                      ? ZxColors.gray300
                      : (active && _editable
                          ? ZxColors.primary
                          : ZxColors.textPrimary),
                ),
                child: Text(
                  value.isEmpty ? '请选择' : value,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            if (_editable) ...[
              const SizedBox(width: 6),
              ZxChevron(
                  open: active,
                  color: active ? ZxColors.primary : ZxColors.gray300),
            ],
          ],
        ),
      ),
    );
  }

  void _toggleDrop(String dropKey) {
    setState(() {
      _dropOpen = _dropOpen == dropKey ? null : dropKey;
      _customCtrl.clear();
    });
  }

  String _dropValue(String dropKey) {
    switch (dropKey) {
      case 'brand':
        return _str('brandName');
      case 'spec':
        return _str('specs');
      case 'unit':
        return _str('mainUnit');
      case 'origin':
        return _str('origin');
      case 'category':
        return _str('categoryName');
    }
    return '';
  }

  /// 主单位候选：关联商品全部基础单位 + 辅单位；仅单单位/无单位时补充单位库并可自定义。
  List<String> _mainUnitChoices() {
    final units = _units();
    final names = <String>[];
    for (final u in units) {
      final n = u.name.trim();
      if (n.isNotEmpty && !names.contains(n)) names.add(n);
    }
    if (units.length <= 1) {
      for (final n in _unitOptions) {
        if (!names.contains(n)) names.add(n);
      }
    }
    return names;
  }

  void _pickOption(String dropKey, String value) {
    if (dropKey == 'unit') {
      final units = _units();
      if (units.length > 1 && !units.any((u) => u.name == value)) {
        return;
      }
      if (units.length == 1 && units.first.name != value) {
        final updated = _units();
        updated.first.name = value;
        updated.first.isBase = true;
        updated.first.isMain = true;
        _updateUnits(updated);
      }
    }
    final key = switch (dropKey) {
      'brand' => 'brandName',
      'spec' => 'specs',
      'unit' => 'mainUnit',
      'origin' => 'origin',
      'category' => 'categoryName',
      _ => dropKey,
    };
    _setValue(key, value);
    setState(() {
      _dropOpen = null;
      _customCtrl.clear();
    });
  }

  Widget _dropPanel(
    String dropKey,
    String label,
    List<String> options, {
    bool allowCustom = true,
  }) {
    final current = _dropValue(dropKey);
    return _ExpandFade(
      child: Container(
        decoration: BoxDecoration(
          color: ZxTheme.of(context).surface.controlBackground,
          border: const Border(
            top: BorderSide(color: ZxColors.gray100, width: 1),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (options.isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 236),
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (final opt in options)
                        _Pressable(
                          pressedColor: ZxColors.gray100,
                          onTap: () => _pickOption(dropKey, opt),
                          child: Container(
                            key: ValueKey('zx-drop-$dropKey-$opt'),
                            height: 40,
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            decoration: const BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                    color: ZxColors.gray50, width: 1),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    opt,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: opt == current
                                          ? FontWeight.w700
                                          : FontWeight.w400,
                                      color: opt == current
                                          ? ZxColors.primary
                                          : ZxColors.textPrimary,
                                    ),
                                  ),
                                ),
                                if (opt == current)
                                  const Icon(Icons.check,
                                      size: 16, color: ZxColors.primary),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                child: Text(
                  '暂无库数据，可直接输入自定义$label',
                  style: const TextStyle(fontSize: 13, color: ZxColors.gray400),
                ),
              ),
            if (allowCustom)
              Container(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                color: ZxColors.gray50,
                child: Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 36,
                        child: TextField(
                          controller: _customCtrl,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (v) => _pickCustom(dropKey, v),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: ZxColors.textPrimary,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            filled: true,
                            fillColor:
                                ZxTheme.of(context).surface.fieldBackground,
                            hintText: '自定义$label',
                            hintStyle: const TextStyle(
                                fontSize: 15, color: ZxColors.gray300),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide.none,
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide.none,
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: const BorderSide(
                                  color: ZxColors.primary, width: 1.5),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _Pressable(
                      pressedOpacity: 0.85,
                      onTap: () => _pickCustom(dropKey, _customCtrl.text),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 15, vertical: 7),
                        decoration: BoxDecoration(
                          color: ZxColors.primary,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          '确定',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _pickCustom(String dropKey, String raw) {
    final v = raw.trim();
    if (v.isEmpty) return;
    if (dropKey == 'unit' && _units().length > 1) return;
    _pickOption(dropKey, v);
  }

  // ───────────────────────── 基本信息卡 ─────────────────────────

  Widget _buildBasicCard() {
    final brand = _str('brandName');
    final category = _str('categoryName');
    final specs = _str('specs');
    final mainUnit = _str('mainUnit');
    final origin = _str('origin');
    return _group(
      title: '基本信息',
      children: [
        _guideWrap(
          'spuName',
          Padding(
            key: _spuNameGuideKey,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Row(
              children: [
                const Text('商品名称', style: _labelStyle),
                const SizedBox(width: 8),
                Expanded(
                  child: _flatInput('spuName', placeholder: '请输入商品名称'),
                ),
              ],
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          decoration: const BoxDecoration(
            border:
                Border(bottom: BorderSide(color: ZxColors.gray100, width: 1)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildThumb(),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _selectRow('brand', '商品品牌', brand, compact: true),
                    if (_dropOpen == 'brand' && _editable)
                      _dropPanel('brand', '商品品牌', _brandOptions),
                    _selectRow('category', '商品分类', category, compact: true),
                    if (_dropOpen == 'category' && _editable)
                      _dropPanel('category', '商品分类', _categoryOptions),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (_editable && _imagePanelOpen)
          _ExpandFade(child: _buildImageActions()),
        if (_editable && _imageLinkOpen)
          _ExpandFade(child: _buildImageLinkRow()),
        _selectRow('spec', '规格/净含量', specs),
        if (_dropOpen == 'spec' && _editable)
          _dropPanel('spec', '规格/净含量', _specOptions),
        _selectRow('unit', '主单位', mainUnit),
        if (_dropOpen == 'unit' && _editable)
          _dropPanel(
            'unit',
            '主单位',
            _mainUnitChoices(),
            allowCustom: _units().length <= 1,
          ),
        _buildBarcodeRow(),
        _selectRow('origin', '产地', origin),
        if (_dropOpen == 'origin' && _editable)
          _dropPanel('origin', '产地', _originOptions),
        _buildAlcoholRow(),
        _buildStatusRow(),
      ],
    );
  }

  Widget _buildThumb() {
    final name = _str('spuName');
    final letter = name.isEmpty ? '商' : name.substring(0, 1);
    final idx = name.isEmpty ? 0 : name.codeUnitAt(0) % _tints.length;
    return _Pressable(
      pressedScale: ZxTheme.of(context).motion.pressChip,
      onTap: _editable
          ? () => setState(() => _imagePanelOpen = !_imagePanelOpen)
          : null,
      child: Container(
        width: 68,
        height: 68,
        decoration: BoxDecoration(
          color: _tints[idx],
          borderRadius: BorderRadius.circular(10),
          boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 2)],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Text(
              letter,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: _tintFg[idx],
              ),
            ),
            if (_editable)
              const Positioned(
                right: 3,
                bottom: 2,
                child: Icon(Icons.add, size: 14, color: ZxColors.gray300),
              ),
          ],
        ),
      ),
    );
  }

  static const List<Color> _tints = [
    Color(0xFFEEF2FF),
    Color(0xFFE0F2FE),
    Color(0xFFECFDF5),
    Color(0xFFFFF7ED),
    Color(0xFFFDF2F8),
    Color(0xFFF5F3FF),
  ];
  static const List<Color> _tintFg = [
    Color(0xFF4F46E5),
    Color(0xFF0369A1),
    Color(0xFF059669),
    Color(0xFFC2410C),
    Color(0xFFBE185D),
    Color(0xFF7C3AED),
  ];

  Widget _buildImageActions() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          _imageAction('拍照', () => unawaited(_pickMainImage('camera.capture'))),
          _imageAction(
              '从相册选择', () => unawaited(_pickMainImage('filePicker.pick'))),
          _imageAction('输入图片链接', () {
            _imageLinkCtrl.text = _str('mainImage');
            setState(() => _imageLinkOpen = true);
          }),
          if (_str('mainImage').isNotEmpty)
            _imageAction(
              '删除主图',
              () {
                _setValue('mainImage', '');
                setState(() => _imagePanelOpen = false);
              },
              danger: true,
            ),
        ],
      ),
    );
  }

  /// 第一版平台能力：真实相机/文件选择 → 真实上传（goods:create）→ 写入主图 URL。
  /// 取消不报错；无权限/失败展示平台或服务端真实原因；401 走统一原生登录收口。
  Future<void> _pickMainImage(String capability) async {
    final args = capability == 'filePicker.pick'
        ? <String, dynamic>{'accept': 'image/*'}
        : <String, dynamic>{'format': 'jpeg'};
    final result = await zxPlatformCapabilities.invoke(capability, args);
    if (!mounted) return;
    if (result['available'] != true) {
      if ((result['code']?.toString() ?? '') == 'CANCELLED') return;
      final message = (result['message']?.toString() ?? '').trim();
      _toast(message.isNotEmpty ? message : '无法获取图片');
      return;
    }
    final path = (result['path']?.toString() ?? '').trim();
    if (path.isEmpty) {
      _toast('未获取到图片文件');
      return;
    }
    _toast('正在上传图片…');
    try {
      final url = await _api.uploadProductImage(path);
      if (!mounted) return;
      _setValue('mainImage', url);
      setState(() => _imagePanelOpen = false);
      _toast('主图已上传', success: true);
    } on ZxApiException catch (e) {
      if (!mounted) return;
      if (e.isUnauthorized) {
        await _auth.expireSession();
        if (!mounted) return;
        widget.onSessionExpired?.call();
        return;
      }
      _toast(e.userMessage.isNotEmpty ? e.userMessage : '图片上传失败，请稍后重试');
    } catch (_) {
      if (mounted) _toast('图片上传失败，请稍后重试');
    }
  }

  Widget _imageAction(String label, VoidCallback onTap, {bool danger = false}) {
    return _Pressable(
      pressedScale: ZxTheme.of(context).motion.pressCompact,
      onTap: onTap,
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: danger
              ? ZxColors.dangerSoft
              : ZxTheme.of(context).surface.fieldBackground,
          borderRadius: BorderRadius.circular(15),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: danger ? ZxColors.danger : ZxColors.gray600,
          ),
        ),
      ),
    );
  }

  Widget _buildImageLinkRow() {
    return _guideWrap(
      'imageLink',
      KeyedSubtree(
        key: _imageLinkGuideKey,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 34,
                  child: TextField(
                    controller: _imageLinkCtrl,
                    focusNode: _imageLinkFocus,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _applyImageLink(),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: ZxColors.textPrimary,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor:
                          ZxTheme.of(context).surface.fieldMutedBackground,
                      hintText: '请输入图片链接',
                      hintStyle: const TextStyle(
                          fontSize: 15, color: ZxColors.gray300),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _Pressable(
                pressedOpacity: 0.85,
                onTap: _applyImageLink,
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: ZxColors.primary,
                    borderRadius: BorderRadius.circular(17),
                  ),
                  child: const Text(
                    '确定',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.white),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _Pressable(
                pressedScale: ZxTheme.of(context).motion.pressChip,
                onTap: () => setState(() => _imageLinkOpen = false),
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: ZxTheme.of(context).surface.fieldBackground,
                    borderRadius: BorderRadius.circular(17),
                  ),
                  child: const Text('取消',
                      style: TextStyle(fontSize: 13, color: ZxColors.gray500)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _applyImageLink() {
    final v = _imageLinkCtrl.text.trim();
    if (v.isEmpty) {
      _guide('imageLink');
      return;
    }
    _setValue('mainImage', v);
    setState(() {
      _imageLinkOpen = false;
      _imagePanelOpen = false;
    });
  }

  Widget _buildBarcodeRow() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: ZxColors.gray100, width: 1)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 82, child: Text('商品条码', style: _labelStyle)),
          const SizedBox(width: 10),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    height: 28,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    alignment: Alignment.centerLeft,
                    decoration: zxScanInputDecoration(context, radius: 6),
                    child: ZxBoundTextField(
                      value: _model.value('barcode') ?? '',
                      enabled: _editable,
                      focusNode: _barcodeFocus,
                      textAlign: TextAlign.left,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.2,
                        fontWeight: FontWeight.w600,
                        fontFamily: 'monospace',
                        color: _editable ? ZxColors.gray700 : ZxColors.gray400,
                      ),
                      onChanged: (v) => _setValue('barcode', v),
                      decoration: const InputDecoration(
                        isCollapsed: true,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                        hintText: '录入或扫描条码',
                        hintStyle: TextStyle(
                          fontSize: 12,
                          height: 1.2,
                          fontWeight: FontWeight.w400,
                          color: ZxColors.gray300,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                  ),
                ),
                if (_editable)
                  _Pressable(
                    pressedScale: ZxTheme.of(context).motion.pressIconStrong,
                    pressedColor: ZxColors.primarySoft,
                    borderRadius: BorderRadius.circular(8),
                    onTap: _scanBaseBarcode,
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: ZxScanIcon(size: 16),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 商品主条码：直接打开相机预览单次识别，自动回填条码字段；失败如实提示，不伪造。
  Future<void> _scanBaseBarcode() async {
    if (!_editable) return;
    final scan = await zxCameraScan(hint: '商品基础条码扫码', continuous: false);
    if (!mounted) return;
    if (!scan.hasCodes) {
      if (!scan.cancelled && scan.message.isNotEmpty) _toast(scan.message);
      return;
    }
    _setValue('barcode', scan.codes.first);
  }

  Widget _buildAlcoholRow() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: ZxColors.gray100, width: 1)),
      ),
      child: Row(
        children: [
          const SizedBox(width: 82, child: Text('酒精度', style: _labelStyle)),
          const SizedBox(width: 10),
          Expanded(
            child: _flatInput(
              'alcoholContent',
              placeholder: '%vol，非酒类可不填',
              mono: true,
            ),
          ),
          const SizedBox(width: 4),
          const Text('%vol',
              style: TextStyle(fontSize: 13, color: ZxColors.gray400)),
        ],
      ),
    );
  }

  Widget _buildStatusRow() {
    final status = _str('status');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Padding(
            padding: EdgeInsets.only(right: 4),
            child: Text('状态',
                style: TextStyle(fontSize: 13, color: ZxColors.gray400)),
          ),
          _chip('上架', status == 'ON_SALE',
              _editable ? () => _setValue('status', 'ON_SALE') : null),
          _chip('下架', status == 'OFF_SALE',
              _editable ? () => _setValue('status', 'OFF_SALE') : null),
        ],
      ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback? onTap) {
    return ZxPressable(
      pressedScale: ZxTheme.of(context).motion.pressCompact,
      enabled: onTap != null,
      onTap: onTap,
      child: AnimatedContainer(
        duration: ZxTheme.of(context).motion.fast,
        curve: ZxTheme.of(context).motion.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? ZxColors.primarySoft : ZxColors.gray50,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? ZxColors.primary250 : ZxColors.gray100,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? ZxColors.primary : ZxColors.gray500,
          ),
        ),
      ),
    );
  }

  // ───────────────────────── 单位信息卡 ─────────────────────────

  List<ZxUnit> _units() {
    final raw = _model.value('units');
    return raw is List ? raw.whereType<ZxUnit>().toList() : <ZxUnit>[];
  }

  String _mainUnitName() {
    final units = _units();
    final main = _str('mainUnit');
    if (main.isNotEmpty) return main;
    if (units.isEmpty) return '瓶';
    for (final u in units) {
      if (u.isMain) return u.name;
    }
    return units.first.name;
  }

  static double _gcd(double a, double b) {
    var x = a.abs();
    var y = b.abs();
    if (x == 0 || y == 0) return 1;
    while (y > 1e-9) {
      final t = x % y;
      x = y;
      y = t;
    }
    return x < 1e-9 ? 1 : x;
  }

  static String _fmtFactor(double v) => zxFormatAdaptive(v);

  List<String> _pairFor(List<ZxUnit> units, int i) {
    final cur = units[i];
    return _unitPairs.putIfAbsent(cur, () {
      final prev = units[i - 1];
      final g = _gcd(cur.baseFactor, prev.baseFactor);
      return [
        _fmtFactor(cur.baseFactor / g),
        _fmtFactor(prev.baseFactor / g),
      ];
    });
  }

  void _onUnitPairChanged(
    List<ZxUnit> units,
    int i,
    int side,
    String raw,
  ) {
    final pair = _pairFor(units, i);
    pair[side] = raw;
    final prev = units[i - 1];
    final cur = units[i];
    final a = double.tryParse(pair[0].trim());
    final b = double.tryParse(pair[1].trim());
    if (a == null || b == null || a <= 0 || b <= 0) {
      setState(() {});
      return;
    }
    // 行内等式 a 上一级 = b 本级 → 1 本级 = (a/b) 个上一级基准量
    cur.baseFactor = prev.baseFactor * a / b;
    _updateUnits(units);
  }

  void _syncUnitsFromPairs() {
    final units = _units();
    if (units.isEmpty) return;
    for (var i = 1; i < units.length; i++) {
      final pair = _unitPairs[units[i]];
      if (pair == null) continue;
      final a = double.tryParse(pair[0].trim());
      final b = double.tryParse(pair[1].trim());
      if (a == null || b == null || a <= 0 || b <= 0) {
        _unitPairs.remove(units[i]);
        continue;
      }
      units[i].baseFactor = units[i - 1].baseFactor * a / b;
    }
    _updateUnits(units);
  }

  String _unitChainText(List<ZxUnit> units) {
    final parts = <String>[];
    for (var i = 1; i < units.length; i++) {
      final pair = _pairFor(units, i);
      parts.add(
        '${pair[0]} ${units[i - 1].name} = ${pair[1]} ${units[i].name}',
      );
    }
    return parts.join('，');
  }

  Widget _buildUnitsCard() {
    final units = _units();
    final card = _group(
      title: '单位信息',
      children: [
        if (units.length <= 1)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            color: ZxColors.gray50,
            child: const Text(
              '当前只有基础单位，无需换算。添加辅单位后可逐级设置换算。',
              style:
                  TextStyle(fontSize: 13, color: ZxColors.gray400, height: 1.7),
            ),
          )
        else ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 5),
            decoration: const BoxDecoration(
              color: ZxColors.gray50,
              border:
                  Border(top: BorderSide(color: ZxColors.gray100, width: 1)),
            ),
            child: const Text(
              '辅单位换算（逐级折算，主单位在前）',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: ZxColors.gray400,
              ),
            ),
          ),
          for (var i = 1; i < units.length; i++)
            KeyedSubtree(key: ObjectKey(units[i]), child: _unitRow(units, i)),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            decoration: const BoxDecoration(
              color: ZxColors.gray50,
              border:
                  Border(top: BorderSide(color: ZxColors.gray100, width: 1)),
            ),
            child: Text(
              _unitChainText(units),
              style: const TextStyle(
                fontSize: 15,
                color: ZxColors.gray400,
                height: 1.6,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ],
        if (_editable)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            child: _Pressable(
              pressedColor: ZxColors.gray50,
              borderRadius: BorderRadius.circular(12),
              onTap: _addUnitRow,
              child: CustomPaint(
                foregroundPainter: const _DashedRRectPainter(
                  radius: 12,
                  color: ZxColors.border,
                  strokeWidth: 1.5,
                ),
                child: Container(
                  height: 42,
                  alignment: Alignment.center,
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add, size: 16, color: ZxColors.gray600),
                      SizedBox(width: 6),
                      Text(
                        '添加辅单位',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: ZxColors.gray600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    return _guideWrap(
      'unitName',
      KeyedSubtree(key: _unitGuideKey, child: card),
      radius: BorderRadius.circular(16),
    );
  }

  void _updateUnits(List<ZxUnit> units) {
    _setValue('units', units);
  }

  Widget _unitRow(List<ZxUnit> units, int i) {
    final prev = units[i - 1];
    final cur = units[i];
    final pair = _pairFor(units, i);
    final isNew = _newUnitRefs.contains(cur);
    final barcodeFocus = _unitBarcodeFocus.putIfAbsent(cur, FocusNode.new);
    final row = Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: ZxColors.gray100, width: 1)),
      ),
      child: Row(
        children: [
          if (isNew)
            _unitNameInput(cur)
          else
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 26),
              child: Text(
                cur.name,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: ZxColors.textPrimary,
                ),
              ),
            ),
          const SizedBox(width: 6),
          _factorInput(
            value: pair[0],
            onChanged: (raw) => _onUnitPairChanged(units, i, 0, raw),
          ),
          const SizedBox(width: 3),
          _unitName(prev.name),
          const SizedBox(width: 3),
          const Text(
            '=',
            style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: ZxColors.gray500),
          ),
          const SizedBox(width: 3),
          _factorInput(
            value: pair[1],
            onChanged: (raw) => _onUnitPairChanged(units, i, 1, raw),
          ),
          const SizedBox(width: 3),
          _unitName(cur.name),
          const SizedBox(width: 6),
          Expanded(
            child: Container(
              height: 36,
              decoration: BoxDecoration(
                color: ZxColors.gray50,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  if (_editable)
                    _Pressable(
                      pressedScale: ZxTheme.of(context).motion.pressIconStrong,
                      pressedColor: ZxColors.primarySoft,
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _scanUnitBarcode(cur, units),
                      child: const Padding(
                        padding: EdgeInsets.only(left: 7, right: 2),
                        child: ZxScanIcon(size: 14, color: ZxColors.gray400),
                      ),
                    ),
                  Expanded(
                    child: ZxBoundTextField(
                      value: cur.barcode,
                      enabled: _editable,
                      focusNode: barcodeFocus,
                      style: TextStyle(
                        fontSize: 13,
                        fontFamily: 'monospace',
                        color:
                            _editable ? ZxColors.textPrimary : ZxColors.gray400,
                      ),
                      onChanged: (v) {
                        cur.barcode = v;
                        _updateUnits(units);
                      },
                      decoration: InputDecoration(
                        isDense: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        hintText: '条码',
                        hintStyle: const TextStyle(
                            fontSize: 13, color: ZxColors.gray300),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: _editable ? 2 : 9,
                          vertical: 6,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_editable) ...[
            const SizedBox(width: 3),
            _Pressable(
              pressedScale: ZxTheme.of(context).motion.pressIconStrong,
              pressedColor: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(999),
              onTap: () => _removeUnitRow(i),
              child: Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: ZxColors.gray100,
                  shape: BoxShape.circle,
                ),
                child:
                    const Icon(Icons.close, size: 13, color: ZxColors.gray500),
              ),
            ),
          ],
        ],
      ),
    );
    return isNew ? _ExpandFade(child: row) : row;
  }

  Widget _unitNameInput(ZxUnit unit) {
    final node = _newUnitNameFocus.putIfAbsent(unit, FocusNode.new);
    return SizedBox(
      width: 46,
      height: 28,
      child: ZxBoundTextField(
        value: unit.name,
        enabled: _editable,
        focusNode: node,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: _editable ? ZxColors.textPrimary : ZxColors.gray400,
        ),
        onChanged: (v) {
          unit.name = v;
          _updateUnits(_units());
        },
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: ZxTheme.of(context).surface.fieldBackground,
          hintText: '单位',
          hintStyle: const TextStyle(fontSize: 13, color: ZxColors.gray300),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: ZxColors.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: ZxColors.border),
          ),
          disabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: ZxColors.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: ZxColors.primary, width: 1.2),
          ),
        ),
      ),
    );
  }

  void _addUnitRow() {
    if (!_editable) return;
    final units = _units();
    if (units.isEmpty) {
      units.add(
        ZxUnit(
          name: _mainUnitName(),
          baseFactor: 1,
          isBase: true,
          isMain: true,
        ),
      );
    }
    final prev = units.last;
    final unit = ZxUnit(
      name: '',
      baseFactor: prev.baseFactor > 0 ? prev.baseFactor : 1,
      barcode: '',
    );
    _newUnitRefs.add(unit);
    _newUnitNameFocus[unit] = FocusNode();
    _unitPairs[unit] = ['1', '1'];
    units.add(unit);
    _updateUnits(units);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final node = _newUnitNameFocus[unit];
      if (node != null && _newUnitRefs.contains(unit)) node.requestFocus();
    });
  }

  void _removeUnitRow(int index) {
    if (!_editable) return;
    final units = _units();
    if (units.length <= 1 || index <= 0 || index >= units.length) return;
    final removed = units.removeAt(index);
    _unitPairs.remove(removed);
    for (var k = index; k < units.length; k++) {
      _unitPairs.remove(units[k]);
    }
    _updateUnits(units);
    if (_str('mainUnit') == removed.name && units.isNotEmpty) {
      final fallback = units.firstWhere(
        (u) => u.isBase,
        orElse: () => units.first,
      );
      _setValue('mainUnit', fallback.name);
    }
    final nameNode = _newUnitNameFocus.remove(removed);
    final codeNode = _unitBarcodeFocus.remove(removed);
    _newUnitRefs.remove(removed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      nameNode?.dispose();
      codeNode?.dispose();
    });
  }

  /// 单位条码：直接打开相机预览单次识别，自动回填该单位条码；仍可在输入框内手工修改。
  Future<void> _scanUnitBarcode(ZxUnit unit, List<ZxUnit> units) async {
    if (!_editable) return;
    final scan =
        await zxCameraScan(hint: '「${unit.name}」条码扫码', continuous: false);
    if (!mounted) return;
    if (!scan.hasCodes) {
      if (!scan.cancelled && scan.message.isNotEmpty) _toast(scan.message);
      return;
    }
    unit.barcode = scan.codes.first;
    _updateUnits(units);
    setState(() {});
  }

  Widget _factorInput({
    required String value,
    required ValueChanged<String> onChanged,
  }) {
    return SizedBox(
      width: 40,
      height: 28,
      child: ZxBoundTextField(
        value: value,
        enabled: _editable,
        textAlign: TextAlign.center,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          fontFamily: 'monospace',
          color: _editable ? ZxColors.textPrimary : ZxColors.gray400,
        ),
        onChanged: onChanged,
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: ZxTheme.of(context).surface.fieldBackground,
          hintText: '1',
          hintStyle: const TextStyle(fontSize: 13, color: ZxColors.gray300),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: ZxColors.border),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: ZxColors.border),
          ),
          disabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: ZxColors.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: ZxColors.primary, width: 1.2),
          ),
        ),
      ),
    );
  }

  Widget _unitName(String name) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 32),
      child: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 13, color: ZxColors.gray500),
      ),
    );
  }

  // ───────────────────────── 价格信息卡 ─────────────────────────

  static const List<List<String>> _priceRows = [
    ['成本价', 'costPrice'],
    ['批发价', 'wholesalePrice'],
    ['零售价', 'retailPrice'],
    ['门店价', 'storePrice'],
    ['小程序价', 'miniappPrice'],
  ];

  String _marginText() {
    final retail = zxToNumber(_model.value('retailPrice'));
    final cost = zxToNumber(_model.value('costPrice'));
    if (cost <= 0 || retail <= 0) return '—';
    final profit = retail - cost;
    final rate = (profit / retail * 100).toStringAsFixed(1);
    return '¥${zxFormatMoney(profit)} · $rate%';
  }

  String _priceText(double shown) => zxFormatAdaptive(shown);

  Widget _buildPricesCard() {
    final units = _units();
    final priceUnits = units.isNotEmpty
        ? units
        : [
            ZxUnit(
                name: _mainUnitName(),
                baseFactor: 1,
                isBase: true,
                isMain: true),
          ];
    final baseFactor =
        priceUnits.first.baseFactor <= 0 ? 1.0 : priceUnits.first.baseFactor;
    return _group(
      title: '价格信息',
      children: [
        LayoutBuilder(
          builder: (_, constraints) {
            final width = constraints.maxWidth;
            final totalFlex = 1.2 + priceUnits.length;
            final labelW = width * 1.2 / totalFlex;
            final colW = width / totalFlex;
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: math.max(width, 1.2 * 75 + priceUnits.length * 75),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      decoration: const BoxDecoration(
                        border: Border(
                            top: BorderSide(color: ZxColors.gray100, width: 1)),
                      ),
                      child: Row(
                        children: [
                          _priceLabelCell('', width: labelW, header: true),
                          for (var i = 0; i < priceUnits.length; i++)
                            _priceHeaderCell(
                              priceUnits[i],
                              isBase: i == 0,
                              width: colW,
                            ),
                        ],
                      ),
                    ),
                    for (var r = 0; r < _priceRows.length; r++)
                      Container(
                        decoration: BoxDecoration(
                          border: Border(
                            top: const BorderSide(
                                color: ZxColors.gray100, width: 1),
                            bottom: r == _priceRows.length - 1
                                ? const BorderSide(
                                    color: ZxColors.gray100, width: 1)
                                : BorderSide.none,
                          ),
                        ),
                        child: Row(
                          children: [
                            _priceLabelCell(_priceRows[r][0], width: labelW),
                            for (var i = 0; i < priceUnits.length; i++)
                              _priceCell(
                                _priceRows[r][1],
                                priceUnits[i].baseFactor / baseFactor,
                                colW,
                                firstColumn: i == 0,
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 9, 16, 8),
          child: Text(
            '主辅单位价格双向自动换算填充：修改任一单位价格，其余单位价格按换算率联动重算',
            style:
                TextStyle(fontSize: 15, color: ZxColors.gray400, height: 1.6),
          ),
        ),
        _derivedRow(
          '零售毛利 / 毛利率',
          _marginText(),
          blue: true,
          muted: _marginText() == '—',
          last: true,
        ),
      ],
    );
  }

  Widget _priceLabelCell(String text,
      {required double width, bool header = false}) {
    return Container(
      width: width,
      height: header ? 48 : 46,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.only(left: 16, right: 6),
      decoration: const BoxDecoration(color: ZxColors.gray50),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 13,
          fontWeight: header ? FontWeight.w600 : FontWeight.w500,
          color: ZxColors.gray500,
        ),
      ),
    );
  }

  Widget _priceHeaderCell(ZxUnit unit,
      {required bool isBase, required double width}) {
    return Container(
      width: width,
      height: 48,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: ZxColors.gray50,
        border: Border(left: BorderSide(color: ZxColors.gray100, width: 1)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            isBase ? '基础单位' : '辅单位',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: isBase ? ZxColors.primary : ZxColors.gray500,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            unit.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: ZxColors.gray400,
            ),
          ),
        ],
      ),
    );
  }

  Widget _priceCell(
    String key,
    double ratio,
    double width, {
    bool firstColumn = false,
  }) {
    final baseValue = zxToNumber(_model.value(key));
    final shown = baseValue * ratio;
    final cell = Container(
      width: width,
      height: 46,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
      decoration: const BoxDecoration(
        border: Border(left: BorderSide(color: ZxColors.gray100, width: 1)),
      ),
      child: _editable
          ? SizedBox(
              height: 28,
              child: ZxBoundTextField(
                value: _priceText(shown),
                enabled: true,
                textAlign: TextAlign.center,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'monospace',
                  color: ZxColors.textPrimary,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: ZxTheme.of(context).surface.fieldBackground,
                  hintText: '0.00',
                  hintStyle:
                      const TextStyle(fontSize: 13, color: ZxColors.gray300),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide:
                        const BorderSide(color: ZxColors.primary, width: 1.2),
                  ),
                ),
                onChanged: (raw) {
                  final parsed = double.tryParse(raw.trim());
                  if (parsed == null) return;
                  final nextBase = ratio <= 0 ? parsed : parsed / ratio;
                  _setValue(key, nextBase);
                },
              ),
            )
          : Text(
              _priceText(shown),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                fontFamily: 'monospace',
                color: ZxColors.textPrimary,
              ),
            ),
    );
    if (key == 'retailPrice' && firstColumn) {
      return _guideWrap(
        'retailPrice',
        KeyedSubtree(key: _retailGuideKey, child: cell),
        radius: BorderRadius.zero,
      );
    }
    return cell;
  }

  Widget _derivedRow(
    String label,
    String value, {
    bool blue = false,
    bool muted = false,
    bool last = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      decoration: BoxDecoration(
        color: ZxColors.gray50,
        border: last
            ? null
            : const Border(
                bottom: BorderSide(color: ZxColors.gray100, width: 1)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, color: ZxColors.gray400),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            maxLines: 1,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              fontFamily: 'monospace',
              color: muted
                  ? ZxColors.gray300
                  : (blue ? ZxColors.primary : ZxColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }

  // ───────────────────────── 库存信息卡 ─────────────────────────

  String _stockAmountText() {
    final qty = zxToNumber(_model.value('availableQty'));
    final cost = zxToNumber(_model.value('costPrice'));
    if (cost <= 0) return '¥—';
    return '¥${zxFormatMoney(qty * cost)}';
  }

  String _stockBreakdown() {
    final stock = zxToNumber(_model.value('availableQty'));
    final units = _units();
    if (units.isEmpty) return '${zxFormatQty(stock)}${_mainUnitName()}';
    final mainName = _mainUnitName();
    ZxUnit? main;
    for (final u in units) {
      if (u.name == mainName) {
        main = u;
        break;
      }
    }
    main ??= units.firstWhere((u) => u.isMain, orElse: () => units.first);
    final maxFactor = main.baseFactor <= 0 ? 1.0 : main.baseFactor;
    final chain = units
        .where((u) => u.baseFactor > 0 && u.baseFactor <= maxFactor + 1e-9)
        .toList()
      ..sort((a, b) => b.baseFactor.compareTo(a.baseFactor));
    var remainder = stock;
    final parts = <String>[];
    for (final u in chain) {
      final count = (remainder / u.baseFactor + 1e-9).floor();
      if (count > 0) {
        parts.add('${zxFormatQty(count)}${u.name}');
        remainder -= count * u.baseFactor;
      }
    }
    if (parts.isEmpty) return '0${main.name}';
    return parts.join();
  }

  Widget _stockBadge() {
    final qty = zxToNumber(_model.value('availableQty'));
    final warning = zxToNumber(_model.value('warningThreshold'));
    if (qty <= 0)
      return _badge('已缺货', const Color(0xFFFEF2F2), const Color(0xFFDC2626));
    if (warning > 0 && qty <= warning) {
      return _badge('库存预警', const Color(0xFFFFFBEB), const Color(0xFFD97706));
    }
    return _badge('库存充足', const Color(0xFFECFDF5), const Color(0xFF059669));
  }

  Widget _badge(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration:
          BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: fg),
      ),
    );
  }

  Widget _buildStockCard() {
    final unitName = _mainUnitName();
    final warningRaw = _model.value('warningThreshold');
    final warningText = warningRaw is num
        ? zxFormatEditable(warningRaw)
        : (warningRaw ?? '').toString();
    final stockAmt = _stockAmountText();
    return _group(
      title: '库存信息',
      badge: _stockBadge(),
      children: [
        _flatRow(
          label: '当前库存',
          child: Text(
            _stockBreakdown(),
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              fontFamily: 'monospace',
              color: ZxColors.textPrimary,
            ),
          ),
        ),
        _flatRow(
          label: '预警阈值',
          child: Row(
            children: [
              Expanded(
                child: _editable
                    ? _flatInput('warningThreshold', mono: true)
                    : Text(
                        warningText,
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          fontFamily: 'monospace',
                          color: ZxColors.textPrimary,
                        ),
                      ),
              ),
              const SizedBox(width: 4),
              Text(unitName,
                  style:
                      const TextStyle(fontSize: 13, color: ZxColors.gray400)),
            ],
          ),
        ),
        _derivedRow(
          '按成本价计算的库存金额',
          stockAmt,
          muted: stockAmt == '¥—',
          last: true,
        ),
      ],
    );
  }

  // ───────────────────────── 销售渠道 / 扩展信息 / 标签与标记 ─────────────────────────

  Widget _buildChannelsCard() {
    final raw = _model.value('saleChannels');
    final selected =
        raw is List ? raw.map((e) => e.toString()).toList() : <String>[];
    return _group(
      title: '销售渠道',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final opt in _channels)
                _chip(
                  opt.$1,
                  selected.contains(opt.$2),
                  _editable
                      ? () {
                          final next = List<String>.from(selected);
                          if (next.contains(opt.$2)) {
                            next.remove(opt.$2);
                          } else {
                            next.add(opt.$2);
                          }
                          _setValue('saleChannels', next);
                        }
                      : null,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildExtendedCard() {
    final onSale = _str('status') == 'ON_SALE';
    return _group(
      title: '扩展信息',
      children: [
        _switchRow(
          '商品启用',
          '停用后开单/采购选不到该商品，历史单据不受影响',
          _model.value('enabled') == true,
          (v) => _setValue('enabled', v),
        ),
        _switchRow(
          '启用追溯码',
          '开单时需扫码录入追溯信息',
          _model.value('traceEnabled') == true,
          (v) => _setValue('traceEnabled', v),
        ),
        _switchRow(
          '保质期',
          '开单时需录入生产日期与保质期',
          _model.value('shelfLifeOn') == true,
          (v) => _setValue('shelfLifeOn', v),
        ),
        _switchRow(
          '批次',
          '开单时需选择商品批次',
          _model.value('batchOn') == true,
          (v) => _setValue('batchOn', v),
        ),
        _switchRow(
          '上架销售',
          '关闭后开单时不再显示',
          onSale,
          (v) => _setValue('status', v ? 'ON_SALE' : 'OFF_SALE'),
        ),
        _derivedRow('创建时间', _str('createdAt')),
        _derivedRow('更新时间', _str('updatedAt'), last: true),
      ],
    );
  }

  Widget _switchRow(
    String label,
    String hint,
    bool value,
    ValueChanged<bool> onChanged,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: ZxColors.gray100, width: 1)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 82,
            child: Text(label, style: _labelStyle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              hint,
              textAlign: TextAlign.right,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 13, color: ZxColors.gray400, height: 1.35),
            ),
          ),
          const SizedBox(width: 8),
          _H5Switch(
            value: value,
            onChanged: _editable ? onChanged : null,
          ),
        ],
      ),
    );
  }

  List<String> _tags() {
    final v = _model.value('marketingTags');
    if (v is List) return v.map((e) => e.toString()).toList();
    return const [];
  }

  void _addTag() {
    if (!_editable) return;
    final v = _tagCtrl.text.trim();
    if (v.isEmpty) return;
    final next = _tags();
    if (!next.contains(v)) next.add(v);
    _setValue('marketingTags', next);
    _tagCtrl.clear();
  }

  Widget _buildTagsCard() {
    final tags = _tags();
    final showNew = _model.value('isNew') == true;
    final showRec = _model.value('isRecommend') == true;
    return _group(
      title: '标签与标记',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 5, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (tags.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < tags.length; i++)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _editable
                              ? () {
                                  final next = List<String>.from(tags)
                                    ..removeAt(i);
                                  _setValue('marketingTags', next);
                                }
                              : null,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 5),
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
                                    fontWeight: FontWeight.w600,
                                    color: ZxColors.primary,
                                  ),
                                ),
                                if (_editable)
                                  const Padding(
                                    padding: EdgeInsets.only(left: 4),
                                    child: Icon(Icons.close,
                                        size: 13, color: ZxColors.primary600),
                                  ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              SizedBox(
                height: 34,
                child: TextField(
                  controller: _tagCtrl,
                  enabled: _editable,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _addTag(),
                  style: const TextStyle(
                      fontSize: 15, color: ZxColors.textPrimary),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: ZxTheme.of(context).surface.fieldMutedBackground,
                    hintText: '输入标签，回车添加',
                    hintStyle:
                        const TextStyle(fontSize: 15, color: ZxColors.gray300),
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: BorderSide.none,
                    ),
                    disabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide:
                          const BorderSide(color: ZxColors.primary, width: 1.5),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Padding(
                padding: EdgeInsets.only(right: 4),
                child: Text('商品标记',
                    style: TextStyle(fontSize: 13, color: ZxColors.gray400)),
              ),
              _chip('新品', showNew,
                  _editable ? () => _setValue('isNew', !showNew) : null),
              _chip('推荐', showRec,
                  _editable ? () => _setValue('isRecommend', !showRec) : null),
            ],
          ),
        ),
      ],
    );
  }
}

/// H5 风格按压反馈：底色 / 透明度 / 缩放，时长 120ms（ZxMotion.micro）。
class _Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final Color? pressedColor;
  final BorderRadius? borderRadius;
  final double pressedScale;
  final double pressedOpacity;

  const _Pressable({
    required this.child,
    this.onTap,
    this.pressedColor,
    this.borderRadius,
    this.pressedScale = 1.0,
    this.pressedOpacity = 1.0,
  });

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _down = false;

  void _setDown(bool value) {
    if (!mounted || _down == value) return;
    setState(() => _down = value);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    var child = widget.child;
    if (widget.pressedColor != null) {
      child = AnimatedContainer(
        duration: ZxTheme.of(context).motion.micro,
        curve: ZxTheme.of(context).motion.easeOut,
        decoration: BoxDecoration(
          color: _down ? widget.pressedColor : Colors.transparent,
          borderRadius: widget.borderRadius,
        ),
        child: child,
      );
    }
    if (widget.pressedOpacity != 1.0) {
      child = AnimatedOpacity(
        duration: ZxTheme.of(context).motion.micro,
        curve: ZxTheme.of(context).motion.easeOut,
        opacity: _down ? widget.pressedOpacity : 1.0,
        child: child,
      );
    }
    if (widget.pressedScale != 1.0) {
      child = AnimatedScale(
        duration: ZxTheme.of(context).motion.micro,
        curve: ZxTheme.of(context).motion.easeOut,
        scale: _down ? widget.pressedScale : 1.0,
        child: child,
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? widget.onTap : null,
      onTapDown: enabled ? (_) => _setDown(true) : null,
      onTapUp: enabled ? (_) => _setDown(false) : null,
      onTapCancel: enabled ? () => _setDown(false) : null,
      child: child,
    );
  }
}

/// 展开动效：H5 `zxFadeUp` / 下拉展开的轻量高度 + 透明度过渡（180ms easeOut）。
class _ExpandFade extends StatefulWidget {
  final Widget child;

  const _ExpandFade({required this.child});

  @override
  State<_ExpandFade> createState() => _ExpandFadeState();
}

class _ExpandFadeState extends State<_ExpandFade>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _curve;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: ZxThemeCenter.tokens.motion.fade,
    );
    _curve = CurvedAnimation(
      parent: _ctrl,
      curve: ZxThemeCenter.tokens.motion.easeOut,
    );
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizeTransition(
      sizeFactor: _curve,
      alignment: Alignment.topCenter,
      child: FadeTransition(opacity: _curve, child: widget.child),
    );
  }
}

class _H5Switch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;

  const _H5Switch({required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? () => onChanged!(!value) : null,
      child: AnimatedContainer(
        duration: ZxTheme.of(context).motion.base,
        curve: ZxTheme.of(context).motion.easeOut,
        width: 44,
        height: 26,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: value ? const Color(0xFF16A34A) : ZxColors.gray200,
          borderRadius: BorderRadius.circular(999),
        ),
        child: AnimatedAlign(
          duration: ZxTheme.of(context).motion.base,
          curve: ZxTheme.of(context).motion.easeOut,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: ZxTheme.of(context).surface.knobBackground,
              shape: BoxShape.circle,
              boxShadow: ZxTheme.of(context).surface.controlShadow,
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  final double radius;
  final Color color;
  final double strokeWidth;
  static const double dashLength = 5;
  static const double gapLength = 4;

  const _DashedRRectPainter({
    required this.radius,
    required this.color,
    this.strokeWidth = 1.5,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
          RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        final end = math.min(d + dashLength, metric.length);
        canvas.drawPath(metric.extractPath(d, end), paint);
        d += dashLength + gapLength;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) => false;
}
