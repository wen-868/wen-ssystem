/// ZXForm 运行时模型（对齐 H5 `zxform/core/model.ts` + `validator.ts` + `calculator.ts`）
///
/// 负责：字段值、明细行、动态单位换算、规则显隐/必填/错误、汇总计算、
/// 草稿与同步状态、校验。UI 只消费本模型，不复制业务字段逻辑。

import 'package:flutter/foundation.dart';

import '../foundation/business_settings.dart';
import 'form_definition.dart';
import 'form_expr.dart';
import 'form_templates.dart';

class ZxUnit {
  String name;
  double baseFactor;
  bool isBase;
  bool isMain;
  String barcode;
  double? price;

  ZxUnit({
    required this.name,
    this.baseFactor = 1,
    this.isBase = false,
    this.isMain = false,
    this.barcode = '',
    this.price,
  });

  ZxUnit copy() => ZxUnit(
        name: name,
        baseFactor: baseFactor,
        isBase: isBase,
        isMain: isMain,
        barcode: barcode,
        price: price,
      );
}

class ZxLineItem {
  String id;

  /// 服务端单据明细 id（用于追溯码按行绑定；本地新增行无此值）。
  int? backendId;
  String skuId;
  String spuId;
  String skuName;
  String productName;
  String spec;
  String barcode;
  String inputUnit;
  double inputQty;
  double unitPrice;
  String mainUnit;
  List<ZxUnit> units;
  bool isGift;
  bool priceManual;
  String priceType;
  bool traceEnabled;
  List<String> traceCodes;
  bool shelfLifeOn;
  bool batchOn;
  String expiryDate;
  double? availableQty;
  String baseUnit;
  double inputFactor;
  double baseQty;
  double mainFactor;
  double amount;
  double? retailPrice;
  double? wholesalePrice;

  ZxLineItem({
    required this.id,
    this.backendId,
    required this.skuId,
    this.spuId = '',
    this.skuName = '',
    this.productName = '',
    this.spec = '',
    this.barcode = '',
    this.inputUnit = '',
    this.inputQty = 1,
    this.unitPrice = 0,
    this.mainUnit = '',
    List<ZxUnit>? units,
    this.isGift = false,
    this.priceManual = false,
    this.priceType = 'RETAIL',
    this.traceEnabled = false,
    List<String>? traceCodes,
    this.shelfLifeOn = false,
    this.batchOn = false,
    this.expiryDate = '',
    this.availableQty,
    this.baseUnit = '',
    this.inputFactor = 1,
    this.baseQty = 0,
    this.mainFactor = 1,
    this.amount = 0,
    this.retailPrice,
    this.wholesalePrice,
  })  : units = units ?? [],
        traceCodes = traceCodes ?? [];

  ZxLineItem copy() => ZxLineItem(
        id: id,
        backendId: backendId,
        skuId: skuId,
        spuId: spuId,
        skuName: skuName,
        productName: productName,
        spec: spec,
        barcode: barcode,
        inputUnit: inputUnit,
        inputQty: inputQty,
        unitPrice: unitPrice,
        mainUnit: mainUnit,
        units: units.map((u) => u.copy()).toList(),
        isGift: isGift,
        priceManual: priceManual,
        priceType: priceType,
        traceEnabled: traceEnabled,
        traceCodes: List<String>.from(traceCodes),
        shelfLifeOn: shelfLifeOn,
        batchOn: batchOn,
        expiryDate: expiryDate,
        availableQty: availableQty,
        baseUnit: baseUnit,
        inputFactor: inputFactor,
        baseQty: baseQty,
        mainFactor: mainFactor,
        amount: amount,
        retailPrice: retailPrice,
        wholesalePrice: wholesalePrice,
      );
}

double zxToNumber(dynamic value, [double fallback = 0]) {
  if (value == null) return fallback;
  if (value is num) return value.toDouble();
  if (value is String) {
    final t = value.trim();
    if (t.isEmpty) return fallback;
    return double.tryParse(t) ?? fallback;
  }
  return fallback;
}

/// 全局小数位自适应：按数值本身显示，最多保留 [maxPlaces] 位并自动去掉末尾 0。
/// 对齐 H5 `ADAPTIVE_DECIMAL_PLACES = 'auto'`（12 → 12 / 12.5 → 12.5 / 12.50 → 12.5）。
String zxFormatAdaptive(dynamic value, {int maxPlaces = 6}) {
  final n = zxToNumber(value);
  if (!n.isFinite) return '0';
  final places = maxPlaces.clamp(0, 6);
  var rounded = double.parse(n.toStringAsFixed(places));
  if (rounded == 0) rounded = 0; // 消除 -0
  if (rounded == rounded.roundToDouble()) return rounded.toInt().toString();
  var text = rounded.toStringAsFixed(places);
  if (text.contains('.')) {
    text = text.replaceFirst(RegExp(r'0+$'), '');
    text = text.replaceFirst(RegExp(r'\.$'), '');
  }
  return text;
}

/// 金额/价格统一遵循全局业务设置（`price_decimal_places`），未配置时自适应。
String zxFormatMoney(dynamic value) => ZxBusinessSettings.formatMoney(value);

/// 数量统一遵循全局业务设置（`quantity_decimal_places`），未配置时自适应。
String zxFormatQty(dynamic value) => ZxBusinessSettings.formatQuantity(value);

String zxFormatEditable(dynamic value) {
  if (value == null) return '';
  if (value is num) return zxFormatAdaptive(value);
  return value.toString();
}

/// 单位相对主单位的换算说明（开单单位选择器用）。
String zxUnitRelationText(ZxUnit unit, String mainUnit, List<ZxUnit> units) {
  if (unit.name == mainUnit) return '主单位（开单结算）';
  var mainFactor = 1.0;
  for (final u in units) {
    if (u.name == mainUnit && u.baseFactor > 0) {
      mainFactor = u.baseFactor;
      break;
    }
  }
  final unitFactor = unit.baseFactor > 0 ? unit.baseFactor : 1.0;
  if ((unitFactor - mainFactor).abs() < 1e-9) {
    return '1${unit.name} = 1${mainUnit.isEmpty ? '主单位' : mainUnit}';
  }
  if (unitFactor > mainFactor) {
    return '1${unit.name} = ${zxFormatAdaptive(unitFactor / mainFactor)}${mainUnit.isEmpty ? '主单位' : mainUnit}';
  }
  return '${zxFormatAdaptive(mainFactor / unitFactor)}${unit.name} = 1${mainUnit.isEmpty ? '主单位' : mainUnit}';
}

/// 规则求值结果（visible/required/disabled/readonly/error）。
class ZxRuleState {
  final Map<String, bool> visible;
  final Map<String, bool> required;
  final Map<String, bool> disabled;
  final Map<String, bool> readonly;
  final Map<String, String> errors;
  final Map<String, String> requiredMessages;

  const ZxRuleState({
    required this.visible,
    required this.required,
    required this.disabled,
    required this.readonly,
    required this.errors,
    required this.requiredMessages,
  });
}

class ZxValidationResult {
  final bool valid;
  final Map<String, List<String>> errors;

  const ZxValidationResult({required this.valid, required this.errors});

  String get firstError {
    for (final list in errors.values) {
      if (list.isNotEmpty) return list.first;
    }
    return '';
  }
}

class ZxFormModel extends ChangeNotifier {
  final ZxFormDefinition definition;
  final String tenantId;
  String localId;
  String state = 'draft';

  final Map<String, dynamic> _values = {};
  final Map<String, List<ZxLineItem>> _rows = {};
  final Set<String> _touched = {};
  final Map<String, List<String>> _errors = {};
  int _rowSeq = 0;

  ZxFormModel({
    required this.definition,
    this.tenantId = 'default',
    String? localId,
    Map<String, dynamic>? values,
  }) : localId = localId ?? _generateLocalId(definition.formKey) {
    _initValues();
    if (values != null) {
      values.forEach((key, value) {
        if (value is List && _isLineItemsField(key)) {
          _ingestRows(key, value);
        } else {
          _values[key] = value;
        }
      });
    }
    _initDefaultStore();
    recalculateAll(silent: true);
  }

  static int _idSeq = 0;
  static String _generateLocalId(String formKey) {
    final seq = (_idSeq++).toRadixString(36);
    return '${formKey.replaceAll('.', '-')}-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}-$seq';
  }

  bool _isLineItemsField(String key) {
    final f = definition.field(key);
    return f != null && f.type == ZxFieldType.lineItems;
  }

  void _initValues() {
    for (final f in definition.allFields) {
      if (f.defaultValue != null) {
        _values[f.key] = f.defaultValue;
      } else if (f.type == ZxFieldType.lineItems) {
        _rows[f.key] = [];
        _values[f.key] = [];
      } else if (f.type == ZxFieldType.toggle) {
        _values[f.key] = false;
      } else if (f.type == ZxFieldType.number || f.type == ZxFieldType.amount) {
        _values[f.key] = 0;
      } else if (f.type == ZxFieldType.unitChain) {
        _values[f.key] = [];
      } else {
        _values[f.key] = '';
      }
    }
    _values['clientId'] = localId;
    _values['idempotencyKey'] = '';
  }

  /// H5 `initializeStore`：表单族需要门店时默认取首项（不写死 1）。
  void _initDefaultStore() {
    if (formNeedsStore(definition.formKey)) {
      final id = zxToNumber(_values['storeId']);
      final name = (_values['storeName'] ?? '').toString();
      if (id <= 0 && name.isEmpty) {
        _values['storeId'] = zxDemoStores.first.id;
        _values['storeName'] = zxDemoStores.first.name;
      }
    }
    if (definition.formKey == 'sale.create') {
      final name = (_values['storeName'] ?? '').toString();
      if (name.isEmpty) {
        _values['storeName'] = zxDefaultStoreName;
        _values['storeId'] = zxDemoStores.first.id;
      }
    }
  }

  void _ingestRows(String key, List raw) {
    final list = <ZxLineItem>[];
    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      if (item is ZxLineItem) {
        list.add(item.copy());
      } else if (item is Map) {
        final row = ZxLineItem(
          id: (item['id'] ?? 'row-${i + 1}').toString(),
          backendId:
              int.tryParse('${item['backendId'] ?? item['itemId'] ?? ''}'),
          skuId: (item['skuId'] ?? '').toString(),
          spuId: (item['spuId'] ?? '').toString(),
          skuName: (item['skuName'] ?? '').toString(),
          productName:
              (item['productName'] ?? item['skuName'] ?? '').toString(),
          spec: (item['spec'] ?? '').toString(),
          barcode: (item['barcode'] ?? '').toString(),
          inputUnit: (item['inputUnit'] ?? '').toString(),
          inputQty: zxToNumber(item['inputQty'], 1),
          unitPrice: zxToNumber(item['unitPrice']),
          mainUnit: (item['mainUnit'] ?? '').toString(),
          units: _decodeUnits(item['units']),
          isGift: item['isGift'] == true,
          priceManual: item['priceManual'] == true,
          priceType: (item['priceType'] ?? 'RETAIL').toString(),
          traceEnabled: item['traceEnabled'] == true,
          traceCodes: item['traceCodes'] is List
              ? (item['traceCodes'] as List).map((e) => e.toString()).toList()
              : [],
          shelfLifeOn: item['shelfLifeOn'] == true,
          batchOn: item['batchOn'] == true,
          expiryDate: (item['expiryDate'] ?? '').toString(),
          availableQty: item['availableQty'] == null
              ? null
              : zxToNumber(item['availableQty']),
          baseUnit: (item['baseUnit'] ?? '').toString(),
          retailPrice: item['retailPrice'] == null
              ? null
              : zxToNumber(item['retailPrice']),
          wholesalePrice: item['wholesalePrice'] == null
              ? null
              : zxToNumber(item['wholesalePrice']),
        );
        list.add(row);
      }
    }
    _rows[key] = list;
    _values[key] = list;
    if (list.length > _rowSeq) _rowSeq = list.length;
  }

  List<ZxUnit> _decodeUnits(dynamic raw) {
    if (raw is! List) return [];
    final out = <ZxUnit>[];
    for (final u in raw) {
      if (u is ZxUnit) {
        out.add(u.copy());
      } else if (u is Map) {
        out.add(ZxUnit(
          name: (u['name'] ?? '').toString(),
          baseFactor: zxToNumber(u['baseFactor'], 1),
          isBase: u['isBase'] == true,
          isMain: u['isMain'] == true,
          barcode: (u['barcode'] ?? '').toString(),
          price: u['price'] == null ? null : zxToNumber(u['price']),
        ));
      }
    }
    return out;
  }

  // ───────────────────────── 基础访问 ─────────────────────────

  dynamic value(String key) {
    if (_rows.containsKey(key)) return _rows[key];
    return _values[key];
  }

  Map<String, dynamic> get values => Map.unmodifiable(_values);

  List<ZxLineItem> rows(String key) => _rows[key] ?? const [];

  int get itemCount => rows('items').length;

  Map<String, List<String>> get errors => _errors;

  List<String> errorsOf(String key) => _errors[key] ?? const [];

  bool isTouched(String key) => _touched.contains(key);

  void setValue(String key, dynamic v) {
    if (_isLineItemsField(key)) {
      if (v is List) {
        _setRowsRaw(key, v);
      }
      notifyListeners();
      return;
    }
    _values[key] = v;
    _touched.add(key);
    _errors.remove(key);
    if (key == 'customerName') {
      applyCustomerByName(v?.toString() ?? '');
    }
    if (definition.formKey == 'inventory.adjust' && key == 'adjustMode') {
      // 规则显隐随模式切换重算；校验错误先清空避免误报隐藏字段
      _errors.remove('items');
      _errors.remove('reason');
    }
    notifyListeners();
  }

  void setRows(String key, List<ZxLineItem> list) {
    _setRowsRaw(key, list);
    recalculateAll();
  }

  void _setRowsRaw(String key, List raw) {
    final list = <ZxLineItem>[];
    for (final r in raw) {
      if (r is ZxLineItem) list.add(r.copy());
    }
    _rows[key] = list;
    _values[key] = list;
    _errors.remove(key);
    syncDerivedCount();
  }

  void syncDerivedCount() {
    if (definition.field('itemCount') != null) {
      _values['itemCount'] = itemCount;
    }
  }

  void clearErrors() {
    _errors.clear();
  }

  void clearFieldError(String key) {
    _errors.remove(key);
  }

  // ───────────────────────── 明细行 / 计算 ─────────────────────────

  ZxLineItem? rowById(String key, String id) {
    for (final r in rows(key)) {
      if (r.id == id) return r;
    }
    return null;
  }

  ZxLineItem addRow(String key, ZxLineItem row) {
    final list = _rows.putIfAbsent(key, () => []);
    _rowSeq++;
    final item = row.copy()
      ..id = 'row-${DateTime.now().millisecondsSinceEpoch}-$_rowSeq';
    recalculateRow(item);
    list.add(item);
    _values[key] = list;
    syncDerivedCount();
    _errors.remove(key);
    notifyListeners();
    return item;
  }

  void removeRow(String key, String id) {
    final list = _rows[key];
    if (list == null) return;
    list.removeWhere((r) => r.id == id);
    _values[key] = list;
    syncDerivedCount();
    notifyListeners();
  }

  void updateRow(String key, String id, void Function(ZxLineItem row) patch) {
    final row = rowById(key, id);
    if (row == null) return;
    patch(row);
    recalculateRow(row);
    notifyListeners();
  }

  void recalculateRow(ZxLineItem row) {
    final units = row.units.isNotEmpty ? row.units : _fallbackUnits;
    double factorOf(String name) {
      for (final u in units) {
        if (u.name == name && u.baseFactor > 0) return u.baseFactor;
      }
      return 1;
    }

    row.inputFactor = factorOf(row.inputUnit);
    row.baseQty = row.inputQty * row.inputFactor;
    if (row.mainUnit.isEmpty) {
      ZxUnit? main;
      for (final u in units) {
        if (u.isMain) {
          main = u;
          break;
        }
      }
      main ??= units.isNotEmpty ? units.first : null;
      row.mainUnit = main?.name ?? row.inputUnit;
    }
    row.mainFactor = factorOf(row.mainUnit);
    row.amount = row.unitPrice *
        row.baseQty /
        (row.mainFactor == 0 ? 1 : row.mainFactor);
    if (row.unitPrice == 0) row.isGift = true;
  }

  static final List<ZxUnit> _fallbackUnits = [
    ZxUnit(name: '个', baseFactor: 1, isBase: true, isMain: true),
  ];

  void recalculateAll({bool silent = false}) {
    for (final list in _rows.values) {
      for (final row in list) {
        recalculateRow(row);
      }
    }
    syncDerivedCount();
    if (!silent) notifyListeners();
  }

  ZxLineItem addProduct(
    ZxProduct product, {
    double qty = 1,
    bool? preferWholesale,
  }) {
    final customer = currentCustomer();
    final isWholesale = preferWholesale ??
        (customer?.type ?? '').toUpperCase().contains('WHOLESALE');
    final mainUnit = product.mainUnit.isNotEmpty
        ? product.mainUnit
        : (product.units.isNotEmpty ? product.units.first.name : '');
    // ZxProduct 价格字段即主单位价（H5 口径），开单默认按主单位结算，切换单位按换算链折算。
    final price = isWholesale ? product.wholesalePrice : product.retailPrice;
    final row = ZxLineItem(
      id: '',
      skuId: product.skuId.toString(),
      spuId: product.spuId.toString(),
      skuName: product.skuName,
      productName:
          product.spuName.isNotEmpty ? product.spuName : product.skuName,
      spec: product.spec,
      barcode: product.barcode,
      inputUnit: mainUnit,
      inputQty: qty,
      unitPrice: price,
      mainUnit: mainUnit,
      units: product.units.map((u) => u.copy()).toList(),
      isGift: price == 0,
      priceType: isWholesale ? 'WHOLESALE' : 'RETAIL',
      traceEnabled: product.traceEnabled,
      traceCodes: [],
      shelfLifeOn: product.shelfLifeOn,
      batchOn: product.batchOn,
      expiryDate: '',
      availableQty: product.availableQty,
      baseUnit: product.baseUnit,
      retailPrice: product.retailPrice,
      wholesalePrice: product.wholesalePrice,
    );
    return addRow('items', row);
  }

  /// 扫码选择商品：同一 SKU 已在明细中时累加数量，不再重复建行。
  ///
  /// 商品条码允许连续重复扫描；扫到辅单位条码时按该单位换算为当前行单位数量。
  /// 追溯码不走这里，仍由 `_TraceBox` 按“一码一件”严格去重。
  ZxLineItem addScannedProduct(
    ZxProduct product, {
    String scannedCode = '',
    double qty = 1,
    bool? preferWholesale,
  }) {
    final safeQty = qty > 0 ? qty : 1.0;
    final skuId = product.skuId.toString();
    ZxLineItem? existing;
    for (final r in rows('items')) {
      if (r.skuId == skuId) {
        existing = r;
        break;
      }
    }
    final scanUnit = _resolveScannedUnit(product, scannedCode);
    if (existing != null) {
      final row = existing;
      final scannedFactor = scanUnit?.baseFactor ?? 1.0;
      final inputFactor = row.inputFactor > 0 ? row.inputFactor : 1.0;
      final delta = safeQty * scannedFactor / inputFactor;
      updateRow('items', row.id, (r) => r.inputQty += delta);
      return rowById('items', row.id)!;
    }
    final row =
        addProduct(product, qty: safeQty, preferWholesale: preferWholesale);
    if (scanUnit != null &&
        scanUnit.name.isNotEmpty &&
        scanUnit.name != row.inputUnit) {
      updateRow('items', row.id, (r) {
        r.inputUnit = scanUnit.name;
        r.inputQty = safeQty;
      });
    }
    return rowById('items', row.id)!;
  }

  ZxUnit? _resolveScannedUnit(ZxProduct product, String rawCode) {
    final code = rawCode.trim();
    if (code.isEmpty) return null;
    for (final u in product.units) {
      if (u.barcode.trim() == code) return u;
    }
    if (product.barcode.trim() == code) {
      for (final u in product.units) {
        if (u.isBase || u.baseFactor <= 1) return u;
      }
      for (final u in product.units) {
        if (u.isMain) return u;
      }
    }
    return null;
  }

  ZxProduct? findProductByBarcode(String barcode) {
    final code = barcode.trim();
    for (final p in zxDemoProducts) {
      if (p.barcode == code) return p;
    }
    return null;
  }

  ZxParty? currentCustomer() {
    final name = (_values['customerName'] ?? '').toString();
    if (name.isEmpty) return null;
    final explicitType = (_values['customerType'] ?? '').toString();
    if (explicitType.isNotEmpty) {
      return ZxParty(
        id: int.tryParse('${_values['customerId'] ?? ''}') ?? 0,
        name: name,
        type: explicitType,
      );
    }
    for (final c in zxDemoCustomers) {
      if (c.name == name) return c;
    }
    return null;
  }

  /// 客户性质变化：仅重定价未手填的行（手填价保持）。
  void applyCustomerByName(String name) {
    ZxParty? customer;
    final explicitType = (_values['customerType'] ?? '').toString();
    final existingId = int.tryParse('${_values['customerId'] ?? ''}') ?? 0;
    for (final c in zxDemoCustomers) {
      if (c.name == name) {
        customer = c;
        break;
      }
    }
    // 真实客户（来自 /api/admin/members）不在内置示例表内：以选客时写入的真实类型为准。
    if (explicitType.isNotEmpty &&
        (customer == null || customer.type != explicitType)) {
      customer = ZxParty(
        id: existingId,
        name: name,
        type: explicitType,
      );
    }
    if (customer == null) {
      // 未知客户（非内置示例、且未带 customerType）：保留已写入的真实 customerId，
      // 无法判定价格档时不重定价，避免把批发/手填价误当零售或把真实 id 清 0。
      _values['customerName'] = name;
      return;
    }
    if (customer.id > 0) {
      _values['customerId'] = customer.id;
    } else if (existingId > 0) {
      _values['customerId'] = existingId;
    }
    _values['customerName'] = name;
    final isWholesale = customer.type.toUpperCase().contains('WHOLESALE');
    for (final row in rows('items')) {
      if (row.priceManual) continue;
      final next = isWholesale
          ? (row.wholesalePrice ?? row.retailPrice ?? row.unitPrice)
          : (row.retailPrice ?? row.wholesalePrice ?? row.unitPrice);
      row.unitPrice = next;
      row.priceType = isWholesale ? 'WHOLESALE' : 'RETAIL';
      recalculateRow(row);
    }
  }

  // ───────────────────────── 规则 / 可见性 / 校验 ─────────────────────────

  ZxRuleState get ruleState => evaluateRules();

  ZxRuleState evaluateRules() {
    final visible = <String, bool>{};
    final required = <String, bool>{};
    final disabled = <String, bool>{};
    final readonly = <String, bool>{};
    final errors = <String, String>{};
    final requiredMessages = <String, String>{};
    final visibleRules = <String, List<bool>>{};

    for (final f in definition.allFields) {
      visible[f.key] = true;
      if (f.required) required[f.key] = true;
      if (f.disabled) disabled[f.key] = true;
      if (f.readonly) readonly[f.key] = true;
    }
    final ctx = _evalContext();
    for (final rule in definition.rules) {
      final hit = ZxRuleExpr.evaluateBool(rule.when, ctx);
      final target = rule.target;
      if (target == null || target.isEmpty) continue;
      switch (rule.effect) {
        case ZxRuleEffect.visible:
          visibleRules.putIfAbsent(target, () => []).add(hit);
          break;
        case ZxRuleEffect.required:
          required[target] = (required[target] ?? false) || hit;
          if (hit && rule.message.isNotEmpty) {
            requiredMessages[target] = rule.message;
          }
          break;
        case ZxRuleEffect.disabled:
          disabled[target] = (disabled[target] ?? false) || hit;
          break;
        case ZxRuleEffect.readonly:
          readonly[target] = (readonly[target] ?? false) || hit;
          break;
        case ZxRuleEffect.error:
          if (hit)
            errors[target] = rule.message.isEmpty ? '字段校验未通过' : rule.message;
          break;
      }
    }
    visibleRules.forEach((target, results) {
      visible[target] = results.every((e) => e);
    });
    return ZxRuleState(
      visible: visible,
      required: required,
      disabled: disabled,
      readonly: readonly,
      errors: errors,
      requiredMessages: requiredMessages,
    );
  }

  Map<String, dynamic> _evalContext() {
    final ctx = <String, dynamic>{};
    _values.forEach((k, v) {
      ctx[k] = v;
    });
    _rows.forEach((k, v) {
      ctx[k] = v;
    });
    if (definition.field('itemCount') != null) {
      ctx['itemCount'] = itemCount;
    }
    return ctx;
  }

  bool isVisible(String key) {
    final rs = ruleState;
    return rs.visible[key] != false;
  }

  /// 可见字段列表（过滤模板 hidden 与规则 visible=false），供渲染层消费。
  List<ZxFieldDef> visibleFieldsOf(ZxSectionDef section, ZxRuleState rs) {
    return section.fields
        .where((f) => !f.hidden && rs.visible[f.key] != false)
        .toList();
  }

  ZxValidationResult validate() {
    final rs = ruleState;
    final errors = <String, List<String>>{};

    for (final f in definition.allFields) {
      if (rs.visible[f.key] == false) continue;
      final messages = <String>[];
      final value =
          f.type == ZxFieldType.lineItems ? rows(f.key) : _values[f.key];
      final isRequired = f.required || (rs.required[f.key] ?? false);
      final effectiveRequired = f.type == ZxFieldType.selectCustom
          ? (f.required || (rs.required[f.key] ?? false))
          : isRequired;
      if (effectiveRequired && _isEmptyValue(value)) {
        messages.add(rs.requiredMessages[f.key] ?? '${f.label}不能为空');
      } else if (!_isEmptyValue(value)) {
        for (final rule in f.validations) {
          final msg = _checkValidationRule(rule, value);
          if (msg != null) {
            messages.add(msg);
            break;
          }
        }
      }
      if (rs.errors[f.key] != null) {
        messages.add(rs.errors[f.key]!);
      }
      if (messages.isNotEmpty) errors[f.key] = messages;
    }
    // 规则 error 目标即使字段模板 hidden 也保留（如 itemCount 自身无 error，这里兜底）
    rs.errors.forEach((key, message) {
      if (errors.containsKey(key)) return;
      final f = definition.field(key);
      if (f != null && rs.visible[key] == false) return;
      errors[key] = [message];
    });
    // 同时写回模型供渲染层显示
    _errors
      ..clear()
      ..addAll(errors);
    // 排除仅由 itemCount 规则产生的多余错误键（目标为 items）
    return ZxValidationResult(valid: errors.isEmpty, errors: errors);
  }

  bool _isEmptyValue(dynamic value) {
    if (value == null) return true;
    if (value is String) return value.trim().isEmpty;
    if (value is List) return value.isEmpty;
    return false;
  }

  String? _checkValidationRule(ZxValidation rule, dynamic value) {
    switch (rule.rule) {
      case 'required':
        return _isEmptyValue(value) ? rule.message : null;
      case 'min':
        final min = zxToNumber(rule.value);
        if (!(zxToNumber(value) >= min)) return rule.message;
        return null;
      case 'max':
        final max = zxToNumber(rule.value);
        if (!(zxToNumber(value) <= max)) return rule.message;
        return null;
      case 'minLength':
        if (value.toString().length < zxToNumber(rule.value))
          return rule.message;
        return null;
      case 'maxLength':
        if (value.toString().length > zxToNumber(rule.value))
          return rule.message;
        return null;
      case 'integer':
        final n = zxToNumber(value, double.nan);
        if (n.isNaN || n != n.roundToDouble()) return rule.message;
        return null;
      case 'positive':
        final n = zxToNumber(value);
        if (!(n > 0)) return rule.message;
        return null;
      case 'pattern':
        try {
          final re = RegExp(rule.value.toString());
          if (!re.hasMatch(value.toString())) return rule.message;
        } catch (_) {
          return rule.message;
        }
        return null;
      default:
        return null;
    }
  }

  // ───────────────────────── 汇总 / 派生 ─────────────────────────

  double goodsAmount() {
    final list = rows('items');
    if (list.isEmpty) {
      return zxToNumber(_values['amount']);
    }
    var sum = 0.0;
    for (final row in list) {
      sum += zxToNumber(row.unitPrice) *
          row.baseQty /
          (row.mainFactor == 0 ? 1 : row.mainFactor);
    }
    return sum;
  }

  double totalQty() {
    var sum = 0.0;
    for (final row in rows('items')) {
      sum += zxToNumber(row.inputQty);
    }
    return sum;
  }

  double receivableAmount() {
    final discount = zxToNumber(_values['discount']);
    final rounding = zxToNumber(_values['rounding']);
    final v = goodsAmount() - discount - rounding;
    return v < 0 ? 0 : v;
  }

  String derivedText(ZxFieldDef field) {
    final display = field.widgetDisplay ?? field.key;
    switch (display) {
      case 'itemCount':
        return itemCount.toString();
      case 'totalQty':
        return zxFormatQty(totalQty());
      case 'goodsAmount':
      case 'amount':
      case 'totalAmount':
        return zxFormatMoney(goodsAmount());
      case 'discountAmount':
        return zxFormatMoney(_values['discountAmount']);
      case 'receivableAmount':
      case 'remainAmount':
      case 'payableAmount':
        return zxFormatMoney(receivableAmount());
      case 'taxAmount':
        return zxFormatMoney(_values['taxAmount']);
      case 'pendingVerifyTotal':
        return zxFormatMoney(_values['pendingVerifyTotal']);
      case 'verifiedTotal':
        return zxFormatMoney(_values['verifiedTotal']);
      case 'docTotal':
        return zxFormatMoney(_values['docTotal'] ?? goodsAmount());
      case 'stockAmount':
        final cost = zxToNumber(_values['costPrice']);
        final stock = zxToNumber(_values['availableQty']);
        return cost > 0 ? '¥${zxFormatMoney(stock * cost)}' : '¥—';
      case 'stockBreakdown':
        return _stockBreakdownText();
      case 'margin':
        final retail = zxToNumber(_values['retailPrice']);
        final cost = zxToNumber(_values['costPrice']);
        if (cost <= 0 || retail <= 0) return '—';
        final profit = retail - cost;
        final rate = (profit / retail * 100).toStringAsFixed(1);
        return '¥${zxFormatMoney(profit)} · $rate%';
      case 'createdAt':
      case 'updatedAt':
        return (_values[display] ?? '').toString().replaceFirst('T', ' ');
      default:
        final raw = _values[field.key];
        if (raw == null || raw.toString().isEmpty)
          return field.type == ZxFieldType.amount ? zxFormatMoney(0) : '';
        return raw.toString();
    }
  }

  /// H5 `formatBaseQuantity`：按单位链从大到小拆解基准库存数量（如 3箱2瓶）。
  String _stockBreakdownText() {
    final stock = zxToNumber(_values['availableQty']);
    final rawUnits = _values['units'];
    final units =
        rawUnits is List ? rawUnits.whereType<ZxUnit>().toList() : <ZxUnit>[];
    if (units.isEmpty) {
      final base =
          (_values['baseUnit'] ?? _values['mainUnit'] ?? '').toString();
      return '${zxFormatQty(stock)}${base.isNotEmpty ? base : '件'}';
    }
    final mainName = (_values['mainUnit'] ?? '').toString();
    ZxUnit? main;
    for (final u in units) {
      if (mainName.isNotEmpty && u.name == mainName) {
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

  /// 选项显示文案（chips / selectCustom 等）
  String optionLabel(ZxFieldDef field) {
    final raw = _values[field.key];
    if (raw == null) return '';
    final rawStr = raw.toString();
    for (final o in field.effectiveOptions) {
      if (o.value == rawStr) return o.label;
    }
    return rawStr;
  }

  /// 提交载荷：记录当前字段 + 明细快照。
  Map<String, dynamic> snapshotValues() {
    final out = <String, dynamic>{};
    _values.forEach((k, v) {
      if (_rows.containsKey(k)) return;
      final f = definition.field(k);
      if (f != null && f.hidden && k != 'clientId' && k != 'idempotencyKey')
        return;
      out[k] = v;
    });
    final items = rows('items');
    if (items.isNotEmpty || definition.field('items') != null) {
      out['items'] = items.map(_rowToMap).toList();
    }
    return out;
  }

  Map<String, dynamic> _rowToMap(ZxLineItem r) => {
        'id': r.id,
        'backendId': r.backendId,
        'skuId': r.skuId,
        'spuId': r.spuId,
        'skuName': r.skuName,
        'productName': r.productName,
        'spec': r.spec,
        'barcode': r.barcode,
        'inputUnit': r.inputUnit,
        'inputQty': r.inputQty,
        'unitPrice': r.unitPrice,
        'mainUnit': r.mainUnit,
        'isGift': r.isGift,
        'priceManual': r.priceManual,
        'priceType': r.priceType,
        'traceCodes': r.traceCodes,
        'traceEnabled': r.traceEnabled,
        'shelfLifeOn': r.shelfLifeOn,
        'batchOn': r.batchOn,
        'expiryDate': r.expiryDate,
        'availableQty': r.availableQty,
        'baseUnit': r.baseUnit,
        'retailPrice': r.retailPrice,
        'wholesalePrice': r.wholesalePrice,
        'units': r.units
            .map((u) => {
                  'name': u.name,
                  'baseFactor': u.baseFactor,
                  'isBase': u.isBase,
                  'isMain': u.isMain,
                  'barcode': u.barcode,
                  'price': u.price,
                })
            .toList(),
      };
}

// ───────────────────────── 草稿存储（内存） ─────────────────────────

class ZxLocalDoc {
  final String formKey;
  final String clientId;
  final String idempotencyKey;
  String status; // draft | queued | synced | conflict | failed
  String title;
  String billNo;
  String errorCode;
  final Map<String, dynamic> values;
  final List<ZxLineItem> rows;

  ZxLocalDoc({
    required this.formKey,
    required this.clientId,
    required this.idempotencyKey,
    required this.status,
    required this.title,
    this.billNo = '',
    this.errorCode = '',
    required this.values,
    required this.rows,
  });

  String get statusText {
    if (status == 'submitted' || status == 'synced') return '已提交';
    if (status == 'conflict') return '冲突';
    if (status == 'failed') return '失败';
    if (status == 'queued' || status == 'pending') return '草稿';
    return '草稿';
  }
}

/// 内存草稿仓（不冒充 SQLite 持久化）。
class ZxLocalDocumentStore {
  final Map<String, List<ZxLocalDoc>> _byForm = {};
  int _seq = 0;

  List<ZxLocalDoc> list(String formKey) =>
      List<ZxLocalDoc>.unmodifiable(_byForm[formKey] ?? const []);

  ZxLocalDoc? get(String formKey, String clientId) {
    for (final d in _byForm[formKey] ?? const <ZxLocalDoc>[]) {
      if (d.clientId == clientId) return d;
    }
    return null;
  }

  String newClientId(String formKey) {
    final prefix = formKey.replaceAll('.', '-');
    _seq++;
    return '$prefix-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}-$_seq';
  }

  /// 稳定幂等键：同一单据同一操作保持不变，避免重复提交。
  String stableIdempotencyKey({
    required String formKey,
    required String clientId,
    required String operation,
  }) {
    final safeForm = formKey.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final safeClient = clientId.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final safeOp = operation.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return 'zx-idem-$safeForm-$safeClient-$safeOp';
  }

  String newBillNo(String formKey) {
    const prefix = {
      'sale.create': 'XS',
      'purchase.create': 'CG',
      'purchase.inbound': 'RK',
      'sale.return': 'XT',
      'purchase.return': 'CT',
      'finance.receipt': 'SK',
      'finance.payment': 'FK',
      'inventory.adjust': 'PD',
      'party.master': 'KH',
    };
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}${two(now.hour)}${two(now.minute)}${two(now.second)}';
    return '${prefix[formKey] ?? 'ZX'}$stamp';
  }

  ZxLocalDoc save({
    required String formKey,
    required String clientId,
    required Map<String, dynamic> values,
    required List<ZxLineItem> rows,
    required String title,
    String status = 'draft',
    String billNo = '',
    String errorCode = '',
  }) {
    final existing = get(formKey, clientId);
    final idem = 'zx-op-${clientId.hashCode.toRadixString(16)}';
    if (existing != null) {
      existing
        ..status = status
        ..title = title
        ..billNo = billNo.isNotEmpty ? billNo : existing.billNo
        ..errorCode = errorCode;
      existing.values
        ..clear()
        ..addAll(values);
      existing.rows
        ..clear()
        ..addAll(rows.map((r) => r.copy()));
      return existing;
    }
    final doc = ZxLocalDoc(
      formKey: formKey,
      clientId: clientId,
      idempotencyKey: idem,
      status: status,
      title: title,
      billNo: billNo,
      errorCode: errorCode,
      values: Map<String, dynamic>.from(values),
      rows: rows.map((r) => r.copy()).toList(),
    );
    _byForm.putIfAbsent(formKey, () => []).insert(0, doc);
    return doc;
  }
}

final ZxLocalDocumentStore zxLocalDocs = ZxLocalDocumentStore();

// ───────────────────────── 内置示例主数据（主数据接口由后端接入） ─────────────────────────

class ZxParty {
  final int id;
  final String name;
  final String mobile;
  final String type;

  const ZxParty({
    required this.id,
    required this.name,
    this.mobile = '',
    this.type = '',
  });
}

class ZxProduct {
  final int skuId;
  final int spuId;
  final String skuName;
  final String spuName;
  final String spec;
  final String barcode;
  final String mainUnit;
  final String baseUnit;
  final List<ZxUnit> units;
  final double retailPrice;
  final double wholesalePrice;
  final double? availableQty;
  final bool traceEnabled;
  final bool shelfLifeOn;
  final bool batchOn;

  const ZxProduct({
    required this.skuId,
    this.spuId = 0,
    required this.skuName,
    required this.spuName,
    this.spec = '',
    this.barcode = '',
    this.mainUnit = '',
    this.baseUnit = '',
    required this.units,
    required this.retailPrice,
    required this.wholesalePrice,
    this.availableQty,
    this.traceEnabled = false,
    this.shelfLifeOn = true,
    this.batchOn = false,
  });
}

const String zxDefaultStoreName = '默认门店';

const List<ZxParty> zxDemoStores = [
  ZxParty(id: 1001, name: '默认门店', mobile: '', type: '直营门店'),
  ZxParty(id: 1002, name: '城南分店', mobile: '', type: '直营门店'),
];

const List<ZxParty> zxDemoSuppliers = [
  ZxParty(id: 2001, name: '杭州华商供应链有限公司', mobile: '13800138021', type: '酒水饮料'),
  ZxParty(id: 2002, name: '义乌百汇商贸有限公司', mobile: '13900139022', type: '休闲食品'),
];

const List<ZxParty> zxDemoCustomers = [
  ZxParty(id: 3001, name: '兴盛超市', mobile: '13800138001', type: 'WHOLESALE'),
  ZxParty(id: 3002, name: '便民小店', mobile: '13900139002', type: 'RETAIL'),
  ZxParty(id: 3003, name: '张先生', mobile: '13700137003', type: 'RETAIL'),
];

const List<String> zxDemoReturnReasons = [
  '质量问题',
  '临期退回',
  '包装破损',
  '客户拒收',
  '其他',
];

final List<ZxProduct> zxDemoProducts = [
  ZxProduct(
    skuId: 10001,
    spuId: 20001,
    skuName: '飞天茅台 53度 2026年 原箱',
    spuName: '飞天茅台 53度 2026年 原箱',
    spec: '500ml×6瓶/箱',
    barcode: '6901028075380',
    mainUnit: '瓶',
    baseUnit: '瓶',
    units: [
      ZxUnit(name: '箱', baseFactor: 6, barcode: '16901028075387'),
      ZxUnit(
          name: '瓶',
          baseFactor: 1,
          isBase: true,
          isMain: true,
          barcode: '6901028075380'),
    ],
    retailPrice: 12.5,
    wholesalePrice: 11.5,
    availableQty: 120,
    traceEnabled: true,
    batchOn: true,
  ),
  ZxProduct(
    skuId: 10002,
    spuId: 20002,
    skuName: '可口可乐 330ml×24',
    spuName: '可口可乐 330ml×24',
    spec: '330ml×24罐/箱',
    barcode: '6921168509256',
    mainUnit: '瓶',
    baseUnit: '瓶',
    units: [
      ZxUnit(name: '箱', baseFactor: 24, barcode: '16921168509253'),
      ZxUnit(
          name: '瓶',
          baseFactor: 1,
          isBase: true,
          isMain: true,
          barcode: '6921168509256'),
    ],
    retailPrice: 3.0,
    wholesalePrice: 2.7,
    availableQty: 480,
  ),
  ZxProduct(
    skuId: 10003,
    spuId: 20003,
    skuName: '农夫山泉 550ml×24',
    spuName: '农夫山泉 550ml×24',
    spec: '550ml×24瓶/箱',
    barcode: '6921168594946',
    mainUnit: '瓶',
    baseUnit: '瓶',
    units: [
      ZxUnit(name: '箱', baseFactor: 24, barcode: '16921168594943'),
      ZxUnit(
          name: '瓶',
          baseFactor: 1,
          isBase: true,
          isMain: true,
          barcode: '6921168594946'),
    ],
    retailPrice: 2.0,
    wholesalePrice: 1.8,
    availableQty: 600,
  ),
  ZxProduct(
    skuId: 10004,
    spuId: 20004,
    skuName: '康师傅红烧牛肉面 桶',
    spuName: '康师傅红烧牛肉面 桶',
    spec: '104g×12桶/箱',
    barcode: '6920152400440',
    mainUnit: '桶',
    baseUnit: '桶',
    units: [
      ZxUnit(name: '箱', baseFactor: 12, barcode: '16920152400447'),
      ZxUnit(
          name: '桶',
          baseFactor: 1,
          isBase: true,
          isMain: true,
          barcode: '6920152400440'),
    ],
    retailPrice: 4.5,
    wholesalePrice: 4.0,
    availableQty: 260,
  ),
];
