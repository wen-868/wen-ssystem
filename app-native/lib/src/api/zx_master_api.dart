import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../form/form_controller.dart';
import 'zx_api_client.dart';

double _num(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

int _int(dynamic value) {
  if (value is num) return value.round();
  return int.tryParse(value?.toString() ?? '') ?? _num(value).round();
}

int? _intOrNull(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.round();
  return int.tryParse(value.toString());
}

int? _positiveInt(dynamic value) {
  final n = _intOrNull(value);
  return (n != null && n > 0) ? n : null;
}

String _str(dynamic value) => value == null ? '' : value.toString();

List<String> _stringList(dynamic value) {
  if (value is List) return value.map((e) => e.toString()).toList();
  return const <String>[];
}

Map<String, dynamic> _asMap(dynamic data) {
  if (data is Map) {
    final map = Map<String, dynamic>.from(data);
    final inner = map['result'] ?? map['data'];
    if (inner is Map) {
      final merged = <String, dynamic>{...map, ...Map<String, dynamic>.from(inner)};
      return merged;
    }
    return map;
  }
  return <String, dynamic>{};
}

List<dynamic> _asList(dynamic data) {
  if (data is List) return data;
  if (data is Map) {
    final raw = data['records'] ?? data['list'] ?? data['items'] ?? data['data'];
    if (raw is List) return raw;
  }
  return const <dynamic>[];
}

class ZxProductUnitData {
  const ZxProductUnitData({
    required this.id,
    required this.unitName,
    required this.ratio,
    this.barcode = '',
    this.retailPrice = 0,
    this.wholesalePrice = 0,
    this.miniappPrice = 0,
    this.storePrice = 0,
    this.isBase = false,
    this.isBox = false,
  });

  final int id;
  final String unitName;
  final double ratio;
  final String barcode;
  final double retailPrice;
  final double wholesalePrice;
  final double miniappPrice;
  final double storePrice;
  final bool isBase;
  final bool isBox;

  factory ZxProductUnitData.fromJson(Map<String, dynamic> json) {
    return ZxProductUnitData(
      id: _int(json['id'] ?? 0),
      unitName: _str(json['unitName'] ?? json['name']),
      ratio: _num(json['ratio'] ?? json['baseFactor'] ?? 1),
      barcode: _str(json['barcode']),
      retailPrice: _num(json['retailPrice']),
      wholesalePrice: _num(json['wholesalePrice']),
      miniappPrice: _num(json['miniappPrice']),
      storePrice: _num(json['storePrice']),
      isBase: json['isBase'] == true || _int(json['isBase']) == 1,
    );
  }
}

class ZxProductSkuData {
  const ZxProductSkuData({
    required this.id,
    required this.skuCode,
    this.barcode = '',
    this.baseUnit = '',
    this.boxUnit = '',
    this.boxRatio = 1,
    this.traceEnabled = false,
    this.warningThreshold = 0,
    this.costPrice = 0,
    this.retailPrice = 0,
    this.wholesalePrice = 0,
    this.miniappPrice = 0,
    this.storePrice = 0,
    this.availableQty = 0,
    this.units = const <ZxProductUnitData>[],
  });

  final int id;
  final String skuCode;
  final String barcode;
  final String baseUnit;
  final String boxUnit;
  final double boxRatio;
  final bool traceEnabled;
  final double warningThreshold;
  final double costPrice;
  final double retailPrice;
  final double wholesalePrice;
  final double miniappPrice;
  final double storePrice;
  final double availableQty;
  final List<ZxProductUnitData> units;

  factory ZxProductSkuData.fromJson(Map<String, dynamic> json) {
    return ZxProductSkuData(
      id: _int(json['id'] ?? json['skuId'] ?? 0),
      skuCode: _str(json['skuCode']),
      barcode: _str(json['barcode']),
      baseUnit: _str(json['baseUnit'] ?? json['unit']),
      boxUnit: _str(json['boxUnit']),
      boxRatio: _num(json['boxRatio'] ?? 1),
      traceEnabled: json['traceEnabled'] == true || _int(json['traceEnabled']) == 1,
      warningThreshold: _num(json['warningThreshold']),
      costPrice: _num(json['costPrice']),
      retailPrice: _num(json['retailPrice']),
      wholesalePrice: _num(json['wholesalePrice']),
      miniappPrice: _num(json['miniappPrice']),
      storePrice: _num(json['storePrice']),
      availableQty: _num(json['availableQty'] ?? json['stock']),
      units: _asList(json['units'])
          .whereType<Map>()
          .map((u) => ZxProductUnitData.fromJson(Map<String, dynamic>.from(u)))
          .toList(),
    );
  }
}

class ZxProductDetailData {
  ZxProductDetailData({
    required this.spuId,
    required this.name,
    this.categoryId = 0,
    this.categoryName = '',
    this.brandName = '',
    this.unit = '',
    this.specs = '',
    this.origin = '',
    this.alcoholContent = '',
    this.mainImage = '',
    this.status = 'ON_SALE',
    this.isNew = false,
    this.isRecommend = false,
    this.enabled = true,
    this.shelfLifeOn = true,
    this.batchOn = false,
    this.createdAt = '',
    this.updatedAt = '',
    this.saleChannels = const <String>[],
    this.marketingTags = const <String>[],
    this.skus = const <ZxProductSkuData>[],
    this.supplyType = '',
  });

  final int spuId;
  final String name;
  final int categoryId;
  final String categoryName;
  final String brandName;
  final String unit;
  final String specs;
  final String origin;
  final String alcoholContent;
  final String mainImage;
  final String status;
  final String supplyType;
  final bool isNew;
  final bool isRecommend;
  final bool enabled;
  final bool shelfLifeOn;
  final bool batchOn;
  final String createdAt;
  final String updatedAt;
  final List<String> saleChannels;
  final List<String> marketingTags;
  final List<ZxProductSkuData> skus;

  ZxProductSkuData get primarySku => skus.isNotEmpty
      ? skus.first
      : const ZxProductSkuData(id: 0, skuCode: '');

  List<ZxUnit> get unitChain {
    final sku = primarySku;
    final mainName = unit.isNotEmpty ? unit : sku.baseUnit;
    if (sku.units.isNotEmpty) {
      final mapped = sku.units
          .map((u) => ZxUnit(
                name: u.unitName,
                baseFactor: u.ratio > 0 ? u.ratio : 1,
                isBase: u.isBase || u.unitName == sku.baseUnit,
                isMain: u.unitName == mainName,
                barcode: u.barcode,
                price: u.retailPrice,
              ))
          .toList();
      if (mapped.isNotEmpty && !mapped.any((u) => u.isMain)) {
        mapped.first.isMain = true;
      }
      return mapped;
    }
    final base = sku.baseUnit.isNotEmpty ? sku.baseUnit : unit;
    if (base.isEmpty) return const <ZxUnit>[];
    final out = <ZxUnit>[
      ZxUnit(name: base, baseFactor: 1, isBase: true, isMain: base == mainName,
          barcode: sku.barcode, price: sku.retailPrice),
    ];
    if (sku.boxUnit.isNotEmpty) {
      out.add(ZxUnit(
        name: sku.boxUnit,
        baseFactor: sku.boxRatio > 0 ? sku.boxRatio : 1,
        isMain: sku.boxUnit == mainName,
        price: sku.wholesalePrice,
      ));
    }
    if (out.isNotEmpty && !out.any((u) => u.isMain)) out.first.isMain = true;
    return out;
  }

  factory ZxProductDetailData.fromJson(Map<String, dynamic> json) {
    final skus = _asList(json['skus'])
        .whereType<Map>()
        .map((s) => ZxProductSkuData.fromJson(Map<String, dynamic>.from(s)))
        .toList();
    return ZxProductDetailData(
      spuId: _int(json['id'] ?? json['spuId'] ?? 0),
      name: _str(json['name'] ?? json['spuName']),
      categoryId: _int(json['categoryId']),
      categoryName: _str(json['categoryName']),
      brandName: _str(json['brandName'] ?? json['brand']),
      unit: _str(json['unit']),
      specs: _str(json['specs']),
      origin: _str(json['origin']),
      alcoholContent: json['alcoholContent'] == null
          ? ''
          : _str(json['alcoholContent']),
      mainImage: _str(json['mainImage'] ?? json['image']),
      status: (json['status'] == null || json['status'].toString().isEmpty)
          ? 'ON_SALE'
          : _str(json['status']),
      isNew: json['isNew'] == true || _int(json['isNew']) == 1,
      isRecommend: json['isRecommend'] == true || _int(json['isRecommend']) == 1,
      enabled: json['enabled'] == null ? true : (json['enabled'] == true || _int(json['enabled']) == 1),
      shelfLifeOn: json['shelfLifeOn'] == null ? true : (json['shelfLifeOn'] == true || _int(json['shelfLifeOn']) == 1),
      batchOn: json['batchOn'] == true || _int(json['batchOn']) == 1,
      createdAt: _str(json['createdAt']),
      updatedAt: _str(json['updatedAt']),
      saleChannels: _stringList(json['saleChannels']),
      marketingTags: _stringList(json['marketingTags']),
      skus: skus,
    );
  }
}

class ZxMasterMemberOrder {
  const ZxMasterMemberOrder({
    required this.billNo,
    required this.receivableAmount,
    this.receivedAmount = 0,
    this.collectionStatus = '',
    this.businessStatus = '',
    required this.createdAt,
  });

  final String billNo;
  final double receivableAmount;
  final double receivedAmount;
  final String collectionStatus;
  final String businessStatus;
  final String createdAt;

  factory ZxMasterMemberOrder.fromJson(Map<String, dynamic> json) {
    return ZxMasterMemberOrder(
      billNo: _str(json['billNo']),
      receivableAmount: _num(json['receivableAmount'] ?? json['totalAmount']),
      receivedAmount: _num(json['receivedAmount']),
      collectionStatus: _str(json['collectionStatus']),
      businessStatus: _str(json['businessStatus'] ?? json['orderStatus']),
      createdAt: _str(json['createdAt']),
    );
  }
}

/// 会员等级配置（GET /api/admin/members/levels/config 的 rows）。
class ZxMasterMemberLevel {
  const ZxMasterMemberLevel({
    required this.id,
    required this.levelName,
    required this.minPoints,
    this.maxPoints = 0,
    this.discountRate = 0,
    this.active = true,
  });

  final int id;
  final String levelName;
  final int minPoints;
  final int maxPoints;
  final double discountRate;
  final bool active;

  factory ZxMasterMemberLevel.fromJson(Map<String, dynamic> json) {
    final rawStatus = json['status'];
    bool active;
    if (rawStatus == null) {
      active = true;
    } else if (rawStatus is bool) {
      active = rawStatus;
    } else if (rawStatus is num) {
      active = rawStatus != 0;
    } else {
      final s = rawStatus.toString().toLowerCase();
      active = !(s == '0' ||
          s == 'false' ||
          s == 'disabled' ||
          s == 'inactive' ||
          s == 'off');
    }
    return ZxMasterMemberLevel(
      id: _int(json['id']),
      levelName: _str(json['levelName'] ?? json['level_name'] ?? json['name']),
      minPoints: _int(json['minPoints'] ?? json['min_points']),
      maxPoints: _int(json['maxPoints'] ?? json['max_points']),
      discountRate: _num(json['discountRate'] ?? json['discount_rate']),
      active: active,
    );
  }
}

class ZxMasterMemberData {
  ZxMasterMemberData({
    required this.id,
    required this.name,
    required this.mobile,
    this.customerType = 'RETAIL',
    this.levelCode = '',
    this.levelName = '',
    this.status = 1,
    this.availablePoints = 0,
    this.totalPoints = 0,
    this.frozenPoints = 0,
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
    this.orders = const <ZxMasterMemberOrder>[],
  });

  final int id;
  final String name;
  final String mobile;
  final String customerType;
  final String levelCode;
  final String levelName;
  final int status;
  final int availablePoints;
  final int totalPoints;
  final int frozenPoints;
  final double balance;
  final double totalSpent;
  final String? lastConsumeAt;
  final String? createdAt;
  final String cardNo;
  final String contact;
  final String gender;
  final String birthday;
  final String province;
  final String city;
  final String district;
  final String address;
  final String tags;
  final String remark;
  final List<ZxMasterMemberOrder> orders;

  factory ZxMasterMemberData.fromJson(
    Map<String, dynamic> json, {
    List<ZxMasterMemberOrder> orders = const <ZxMasterMemberOrder>[],
  }) {
    return ZxMasterMemberData(
      id: _int(json['id'] ?? json['memberId'] ?? 0),
      name: _str(json['name']),
      mobile: _str(json['mobile']),
      customerType: (json['customerType'] == null || json['customerType'].toString().isEmpty)
          ? 'RETAIL'
          : _str(json['customerType']),
      levelCode: _str(json['levelCode']),
      levelName: _str(json['levelName']),
      status: _int(json['status'] ?? 1),
      availablePoints: _int(json['availablePoints'] ?? json['points']),
      totalPoints: _int(json['totalPoints']),
      frozenPoints: _int(json['frozenPoints']),
      balance: _num(json['balance']),
      totalSpent: _num(json['totalSpent']),
      lastConsumeAt: _strOrNull(json['lastConsumeAt'] ?? json['lastOrderAt']),
      createdAt: _strOrNull(json['createdAt']),
      cardNo: _str(json['cardNo']),
      contact: _str(json['contact']),
      gender: (json['gender'] == null || json['gender'].toString().isEmpty)
          ? '未填写'
          : _str(json['gender']),
      birthday: _str(json['birthday']),
      province: _str(json['province']),
      city: _str(json['city']),
      district: _str(json['district']),
      address: _str(json['address']),
      tags: _str(json['tags']),
      remark: _str(json['remark']),
      orders: orders,
    );
  }
}

/// 会员管理列表行（GET /api/store/members/manage）。
class ZxMasterMemberListRow {
  const ZxMasterMemberListRow({
    required this.id,
    required this.name,
    required this.mobile,
    this.customerType = 'RETAIL',
    this.levelName = '',
    this.points = 0,
    this.status = 1,
    this.contact = '',
    this.balance,
    this.lastOrderAt,
    this.createdAt,
    this.totalConsume = 0,
    this.province = '',
    this.city = '',
    this.district = '',
    this.address = '',
  });

  final int id;
  final String name;
  final String mobile;
  final String customerType;
  final String levelName;
  final int points;
  final int status;
  final String contact;
  final double? balance;
  final String? lastOrderAt;
  final String? createdAt;
  final double totalConsume;
  final String province;
  final String city;
  final String district;
  final String address;

  bool get wholesale => customerType.trim().toUpperCase() == 'WHOLESALE';

  String get addressText =>
      <String>[province, city, district, address]
          .where((part) => part.trim().isNotEmpty)
          .join();

  factory ZxMasterMemberListRow.fromJson(Map<String, dynamic> json) {
    return ZxMasterMemberListRow(
      id: _int(json['id'] ?? json['memberId']),
      name: _str(json['name']).trim().isNotEmpty
          ? _str(json['name'])
          : (_str(json['nickname']).trim().isNotEmpty
              ? _str(json['nickname'])
              : '会员'),
      mobile: _str(json['mobile']),
      customerType: _str(json['customerType'] ?? json['customer_type'])
              .trim()
              .isNotEmpty
          ? _str(json['customerType'] ?? json['customer_type'])
              .trim()
              .toUpperCase()
          : 'RETAIL',
      levelName: _str(json['levelName'] ?? json['level_name']),
      points: _int(json['availablePoints'] ?? json['points']),
      status: json['status'] == null ? 1 : _int(json['status']),
      contact: _str(json['contact']),
      balance: json['balance'] == null ? null : _num(json['balance']),
      lastOrderAt: _strOrNull(json['lastOrderAt'] ?? json['last_order_at']),
      createdAt: _strOrNull(json['createdAt'] ?? json['created_at']),
      totalConsume: _num(json['totalConsume'] ?? json['total_consume']),
      province: _str(json['province']),
      city: _str(json['city']),
      district: _str(json['district']),
      address: _str(json['address']),
    );
  }
}

/// 会员管理汇总卡真实字段（接口无 stats 时为 null，不伪造 0）。
class ZxMasterMemberListStats {
  const ZxMasterMemberListStats({
    required this.totalMembers,
    required this.activeRate,
    required this.wholesaleCount,
    required this.retailCount,
    this.balanceSum,
  });

  final int totalMembers;
  final double activeRate;
  final int wholesaleCount;
  final int retailCount;
  final double? balanceSum;

  factory ZxMasterMemberListStats.fromJson(Map<String, dynamic> json) {
    return ZxMasterMemberListStats(
      totalMembers: _int(json['totalMembers']),
      activeRate: _num(json['activeRate']),
      wholesaleCount: _int(json['wholesaleCount']),
      retailCount: _int(json['retailCount']),
      balanceSum:
          json['balanceSum'] == null ? null : _num(json['balanceSum']),
    );
  }
}

class ZxMasterMemberListPageData {
  const ZxMasterMemberListPageData({
    required this.records,
    this.total,
    this.stats,
  });

  final List<ZxMasterMemberListRow> records;
  final int? total;
  final ZxMasterMemberListStats? stats;
}

String? _strOrNull(dynamic value) {
  if (value == null) return null;
  final s = value.toString();
  return s.isEmpty ? null : s;
}

class ZxMasterSupplierDoc {
  const ZxMasterSupplierDoc({
    required this.no,
    required this.date,
    required this.amount,
    this.status = '',
    this.statusType = 'default',
    this.sub = '',
  });

  final String no;
  final String date;
  final double amount;
  final String status;
  final String statusType;
  final String sub;
}

class ZxMasterSupplierData {
  ZxMasterSupplierData({
    required this.id,
    required this.name,
    this.supplierCode = '',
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
    this.docs = const <ZxMasterSupplierDoc>[],
  });

  final int id;
  final String name;
  final String supplierCode;
  final String shortName;
  final String supplyType;
  final String contactPerson;
  final String contactMobile;
  final String phone;
  final String wechat;
  final String email;
  final String settlementType;
  final int? settlementDay;
  final double taxRate;
  final String bankName;
  final String bankAccount;
  final String bankAccountName;
  final String province;
  final String city;
  final String district;
  final String address;
  final String remark;
  final int status;
  final double payable;
  final List<ZxMasterSupplierDoc> docs;

  factory ZxMasterSupplierData.fromJson(
    Map<String, dynamic> json, {
    List<ZxMasterSupplierDoc> docs = const <ZxMasterSupplierDoc>[],
    double payable = 0,
  }) {
    final contacts = _asList(json['contacts']).whereType<Map>().toList();
    final primary = contacts.isNotEmpty ? Map<String, dynamic>.from(contacts.first) : <String, dynamic>{};
    return ZxMasterSupplierData(
      id: _int(json['id'] ?? json['supplierId'] ?? 0),
      name: _str(json['name']),
      supplierCode: _str(json['supplierCode']),
      shortName: _str(json['shortName']),
      supplyType: _str(json['supplyType'] ?? json['category']),
      contactPerson: _str(json['contactPerson'] ?? primary['name']),
      contactMobile: _str(json['contactMobile'] ?? primary['mobile']),
      phone: _str(json['phone'] ?? json['contactPhone'] ?? primary['phone']),
      wechat: _str(json['wechat'] ?? primary['wechat']),
      email: _str(json['email'] ?? primary['email']),
      settlementType: (json['settlementType'] == null || json['settlementType'].toString().isEmpty)
          ? 'CASH'
          : _str(json['settlementType']),
      settlementDay: _intOrNull(json['settlementDay']),
      taxRate: _num(json['taxRate']),
      bankName: _str(json['bankName']),
      bankAccount: _str(json['bankAccount']),
      bankAccountName: _str(json['bankAccountName']),
      province: _str(json['province']),
      city: _str(json['city']),
      district: _str(json['district']),
      address: _str(json['address']),
      remark: _str(json['remark']),
      status: _int(json['status'] ?? 1),
      payable: payable,
      docs: docs,
    );
  }
}

String _supplierOrderStatusText(String raw) {
  switch (raw.toUpperCase()) {
    case 'DRAFT':
      return '暂存';
    case 'PENDING':
      return '待审核';
    case 'APPROVED':
      return '已审核';
    case 'PARTIAL':
      return '部分入库';
    case 'COMPLETED':
      return '已完成';
    case 'CANCELLED':
      return '已取消';
    case 'RETURNED':
      return '已退货';
    default:
      return raw;
  }
}

String _supplierOrderStatusType(String raw) {
  switch (raw.toUpperCase()) {
    case 'COMPLETED':
      return 'success';
    case 'PENDING':
    case 'APPROVED':
    case 'PARTIAL':
      return 'warning';
    case 'CANCELLED':
      return 'danger';
    case 'RETURNED':
      return 'info';
    default:
      return 'default';
  }
}

String _supplierDocSub(String raw) {
  switch (raw.toUpperCase()) {
    case 'IN_STOCK':
      return '采购入库';
    case 'RETURN':
      return '退货单';
    case 'PURCHASE_ORDER':
      return '采购单';
    default:
      return raw.isEmpty ? '采购单' : raw;
  }
}

/// t_purchase_order 原始行 → 供应商历史单据展示模型。
ZxMasterSupplierDoc _supplierDocFromOrder(Map<String, dynamic> m) {
  final statusRaw =
      _str(m['order_status'] ?? m['orderStatus'] ?? m['status'] ?? '');
  final explicitStatus = _str(m['status']);
  final explicitType = _str(m['statusType']);
  final explicitSub = _str(m['sub']);
  final docType = _str(m['doc_type'] ?? m['docType'] ?? m['sub'] ?? '');
  return ZxMasterSupplierDoc(
    no: _str(m['order_no'] ?? m['no'] ?? m['orderNo'] ?? m['billNo']),
    date: _str(m['created_at'] ?? m['date'] ?? m['createdAt']),
    amount: _num(m['payable_amount'] ?? m['amount'] ?? m['payableAmount']),
    status: explicitStatus.isNotEmpty
        ? explicitStatus
        : _supplierOrderStatusText(statusRaw),
    statusType: explicitType.isNotEmpty
        ? explicitType
        : _supplierOrderStatusType(statusRaw),
    sub: explicitSub.isNotEmpty ? explicitSub : _supplierDocSub(docType),
  );
}

/// 会员新增/编辑请求体归一：后端把 `gender` 直接写 tinyint、`birthday` 写 date，
/// 页面空值/「未填写」不能原样发送（会被严格模式拒绝成 500）；只发送非空可选字段，
/// 性别仅「男/女」映射为 1/2，生日仅合法 YYYY-MM-DD 才发送。
Map<String, dynamic> zxBuildMemberMutationBody({
  required String name,
  required String mobile,
  required String customerType,
  String cardNo = '',
  String contact = '',
  String gender = '',
  String birthday = '',
  String province = '',
  String city = '',
  String district = '',
  String address = '',
  String tags = '',
  String remark = '',
}) {
  final body = <String, dynamic>{
    'name': name.trim(),
    'mobile': mobile.trim(),
    'customerType': customerType.trim().toUpperCase(),
  };
  void putText(String key, String value) {
    final trimmed = value.trim();
    if (trimmed.isNotEmpty) body[key] = trimmed;
  }

  putText('cardNo', cardNo);
  putText('contact', contact);
  final g = gender.trim();
  if (g == '男' || g == '1') {
    body['gender'] = '1';
  } else if (g == '女' || g == '2') {
    body['gender'] = '2';
  }
  final b = birthday.trim();
  if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(b)) body['birthday'] = b;
  putText('province', province);
  putText('city', city);
  putText('district', district);
  putText('address', address);
  putText('tags', tags);
  putText('remark', remark);
  return body;
}

/// 供应商新增/编辑请求体归一：`settlementDay` 后端仅接受 1..31 数字（可选），
/// 空字符串/未填写必须省略而不是传 null（Zod number().optional() 不接受 null）。
Map<String, dynamic> zxBuildSupplierMutationBody({
  required String name,
  String shortName = '',
  String supplyType = '',
  String contactPerson = '',
  String contactMobile = '',
  String settlementType = '',
  String settlementDay = '',
  String province = '',
  String city = '',
  String district = '',
  String address = '',
  String remark = '',
}) {
  final body = <String, dynamic>{'name': name.trim()};
  void putText(String key, String value) {
    final trimmed = value.trim();
    if (trimmed.isNotEmpty) body[key] = trimmed;
  }

  putText('shortName', shortName);
  putText('supplyType', supplyType);
  putText('contactPerson', contactPerson);
  putText('contactMobile', contactMobile);
  putText('settlementType', settlementType);
  final day = int.tryParse(settlementDay.trim());
  if (day != null && day >= 1 && day <= 31) body['settlementDay'] = day;
  putText('province', province);
  putText('city', city);
  putText('district', district);
  putText('address', address);
  putText('remark', remark);
  return body;
}

/// 供应商列表页的一行真实数据（GET /api/admin/suppliers）。
class ZxSupplierListRow {
  const ZxSupplierListRow({
    required this.id,
    required this.supplierCode,
    required this.name,
    required this.contactPerson,
    required this.contactMobile,
    required this.supplyType,
    required this.status,
    required this.settlementType,
    this.settlementDay,
    this.creditLevel = '',
    this.totalPurchase,
    this.unpaidTotal,
    this.lastPurchase,
  });

  final int id;
  final String supplierCode;
  final String name;
  final String contactPerson;
  final String contactMobile;
  final String supplyType;
  final int status;
  final String settlementType;
  final int? settlementDay;
  final String creditLevel;
  final double? totalPurchase;
  final double? unpaidTotal;
  final String? lastPurchase;

  bool get active => status == 1;
}

class ZxSupplierListPageData {
  const ZxSupplierListPageData({
    required this.records,
    this.total,
    this.onTotal,
  });

  final List<ZxSupplierListRow> records;
  final int? total;
  final int? onTotal;
}

/// 商品/会员/供应商详情真实接口适配层（全部经 [ZxApiClient] 与真实会话）。
class ZxMasterApi {
  ZxMasterApi({required ZxApiClient client}) : _client = client;

  final ZxApiClient _client;

  int _firstRecordId(dynamic data) {
    final map = _asMap(data);
    final raw = map['records'] ?? map['list'] ?? map['rows'];
    if (raw is List && raw.isNotEmpty && raw.first is Map) {
      final row = Map<String, dynamic>.from(raw.first as Map);
      return _positiveInt(row['id'] ?? row['memberId'] ?? row['supplierId']) ?? 0;
    }
    return 0;
  }

  /// 功能入口「客户/会员」真实列表首条（用于进入既有会员详情；无记录返回 0）。
  Future<int> fetchFirstMemberId() async {
    final res = await _client.request('GET', '/api/store/members/manage',
        query: <String, String>{'page': '1', 'pageSize': '1'});
    return _firstRecordId(res.data);
  }

  /// 会员管理列表（GET /api/store/members/manage）。
  ///
  /// 关键词由服务端过滤；汇总卡只消费后端真实 stats，不把当前页条数冒充全量。
  Future<ZxMasterMemberListPageData> fetchMemberList({
    int page = 1,
    int pageSize = 20,
    String keyword = '',
  }) async {
    final res = await _client.request(
      'GET',
      '/api/store/members/manage',
      query: <String, String>{
        'page': '$page',
        'pageSize': '$pageSize',
        if (keyword.trim().isNotEmpty) 'keyword': keyword.trim(),
      },
    );
    final data = _asMap(res.data);
    final rows = <ZxMasterMemberListRow>[];
    for (final raw in _asList(data)) {
      if (raw is! Map) continue;
      final row = ZxMasterMemberListRow.fromJson(
        Map<String, dynamic>.from(raw),
      );
      if (row.id > 0) rows.add(row);
    }
    final rawStats = data['stats'];
    return ZxMasterMemberListPageData(
      records: rows,
      total: _intOrNull(data['total']),
      stats: rawStats is Map
          ? ZxMasterMemberListStats.fromJson(
              Map<String, dynamic>.from(rawStats),
            )
          : null,
    );
  }

  /// 功能入口「供应商」真实列表首条（用于进入既有供应商详情；无记录返回 0）。
  Future<int> fetchFirstSupplierId() async {
    final res = await _client.request('GET', '/api/admin/suppliers',
        query: <String, String>{'page': '1', 'pageSize': '1'});
    return _firstRecordId(res.data);
  }

  /// 供应商列表（GET /api/admin/suppliers）。
  ///
  /// 关键词与合作状态均由服务端筛选；同时读取合作中总数供汇总卡展示。
  Future<ZxSupplierListPageData> fetchSupplierList({
    int page = 1,
    int pageSize = 20,
    String keyword = '',
    String? status,
  }) async {
    final normalizedStatus = (status ?? '').trim();
    final res = await _client.request(
      'GET',
      '/api/admin/suppliers',
      query: <String, String>{
        'page': '$page',
        'pageSize': '$pageSize',
        if (keyword.trim().isNotEmpty) 'keyword': keyword.trim(),
        if (normalizedStatus.isNotEmpty && normalizedStatus != 'all')
          'status': normalizedStatus,
      },
    );
    final data = _asMap(res.data);
    final rows = <ZxSupplierListRow>[];
    for (final raw in _asList(data)) {
      if (raw is! Map) continue;
      final row = Map<String, dynamic>.from(raw);
      final id = _positiveInt(row['id']);
      if (id == null) continue;
      final totalRaw = row['totalPurchase'];
      final unpaidRaw = row['unpaidTotal'];
      final lastRaw = row['lastPurchase'];
      rows.add(ZxSupplierListRow(
        id: id,
        supplierCode: _str(row['supplierCode'] ?? row['supplier_code']),
        name: _str(row['name']),
        contactPerson:
            _str(row['contactPerson'] ?? row['contact_person']),
        contactMobile:
            _str(row['contactMobile'] ?? row['contact_mobile']),
        supplyType: _str(row['supplyType'] ?? row['supply_type']),
        status: _int(row['status'] ?? 1),
        settlementType: _str(
            row['settlementType'] ?? row['settlement_type'] ?? ''),
        settlementDay: _intOrNull(
            row['settlementDay'] ?? row['settlement_day']),
        creditLevel: _str(row['creditLevel'] ?? row['credit_level']),
        totalPurchase: totalRaw == null ? null : _num(totalRaw),
        unpaidTotal: unpaidRaw == null ? null : _num(unpaidRaw),
        lastPurchase: lastRaw == null ? null : _str(lastRaw),
      ));
    }
    final total = _intOrNull(data['total']);
    int? onTotal;
    if (normalizedStatus == '1') {
      onTotal = total;
    } else {
      try {
        final onRes = await _client.request(
          'GET',
          '/api/admin/suppliers',
          query: const <String, String>{
            'page': '1',
            'pageSize': '1',
            'status': '1',
          },
        );
        onTotal = _intOrNull(_asMap(onRes.data)['total']);
      } catch (_) {
        onTotal = null;
      }
    }
    return ZxSupplierListPageData(
      records: rows,
      total: total,
      onTotal: onTotal,
    );
  }

  // ===== 商品详情 =====
  Future<ZxProductDetailData> fetchProductDetail(int spuId) async {
    final res = await _client.request('GET', '/api/admin/products/$spuId');
    final data = _asMap(res.data);
    if (data.isEmpty) {
      throw const ZxApiException(
        kind: ZxApiErrorKind.malformed,
        code: 'PRODUCT_NOT_FOUND',
        message: '商品不存在或已失效',
      );
    }
    return ZxProductDetailData.fromJson(data);
  }

  Future<void> updateProduct(int spuId, Map<String, dynamic> body) async {
    await _client.request('PUT', '/api/admin/products/$spuId', body: body);
  }

  /// 第一版文件/图片上传：把相机/文件选择器返回的本地图片以 multipart `image`
  /// 上传到既有 `POST /api/admin/products/upload-image`（goods:create），返回服务端 URL。
  /// 仅复用原生会话（Bearer/X-Tenant-Id/x-csrf-token），不把令牌写日志或页面。
  Future<String> uploadProductImage(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw const ZxApiException(
        kind: ZxApiErrorKind.business,
        code: 'FILE_NOT_FOUND',
        message: '图片文件不存在，请重新选择',
      );
    }
    final cfg = _client.config;
    if (!cfg.isConfigured) {
      throw const ZxApiException(
        kind: ZxApiErrorKind.config,
        code: 'API_BASE_NOT_CONFIGURED',
        message: '服务暂不可用，请稍后重试',
      );
    }
    final store = _client.sessionStore;
    final session = store == null ? null : await store.read();
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw const ZxApiException(
        kind: ZxApiErrorKind.business,
        code: 'FILE_EMPTY',
        message: '图片文件为空，请重新选择',
      );
    }
    final boundary = '----zxform${DateTime.now().microsecondsSinceEpoch}';
    final rawName = filePath.split(Platform.pathSeparator).last;
    final filename = rawName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final head = utf8.encode(
        '--$boundary\r\nContent-Disposition: form-data; name="image"; filename="$filename"\r\nContent-Type: image/jpeg\r\n\r\n');
    final tail = utf8.encode('\r\n--$boundary--\r\n');
    final client = HttpClient()..connectionTimeout = cfg.connectTimeout;
    try {
      final req = await client.openUrl(
          'POST', cfg.resolve('/api/admin/products/upload-image'));
      req.headers.set('Accept', 'application/json');
      req.headers.set('Content-Type', 'multipart/form-data; boundary=$boundary');
      req.headers.set(
          'X-Request-Id', 'req-upload-${DateTime.now().millisecondsSinceEpoch}');
      final token = session?.accessToken ?? '';
      if (token.isNotEmpty) req.headers.set('Authorization', 'Bearer $token');
      final tenant = session?.tenantId ?? '';
      if (tenant.isNotEmpty) req.headers.set('X-Tenant-Id', tenant);
      final csrf = session?.csrfToken ?? '';
      if (csrf.isNotEmpty) req.headers.set('x-csrf-token', csrf);
      req.contentLength = head.length + bytes.length + tail.length;
      req.add(head);
      req.add(bytes);
      req.add(tail);
      final resp = await req.close().timeout(cfg.requestTimeout);
      final body = await utf8.decodeStream(resp);
      Map<String, dynamic>? env;
      try {
        final decoded = jsonDecode(body);
        if (decoded is Map) env = Map<String, dynamic>.from(decoded);
      } catch (_) {
        env = null;
      }
      final msg =
          (env?['msg'] ?? env?['message'] ?? '').toString().trim();
      if (resp.statusCode == 401) {
        throw ZxApiException(
          kind: ZxApiErrorKind.unauthorized,
          code: '401',
          message: msg.isNotEmpty ? msg : '登录已失效，请重新登录',
          httpStatus: resp.statusCode,
        );
      }
      if (resp.statusCode < 200 ||
          resp.statusCode >= 300 ||
          env == null ||
          env['code']?.toString() != '0') {
        throw ZxApiException(
          kind: ZxApiErrorKind.business,
          code: env?['code']?.toString() ?? '${resp.statusCode}',
          message: msg.isNotEmpty ? msg : '图片上传失败，请稍后重试',
          httpStatus: resp.statusCode,
        );
      }
      final data = env['data'];
      final map = data is Map ? Map<String, dynamic>.from(data) : const <String, dynamic>{};
      final url = (map['url'] ?? '').toString().trim();
      if (url.isEmpty) {
        throw const ZxApiException(
          kind: ZxApiErrorKind.malformed,
          code: 'UPLOAD_EMPTY_URL',
          message: '图片上传成功但未返回地址',
        );
      }
      return url;
    } on ZxApiException {
      rethrow;
    } on TimeoutException {
      throw const ZxApiException(
        kind: ZxApiErrorKind.timeout,
        code: 'TIMEOUT',
        message: '图片上传超时，请稍后重试',
      );
    } catch (_) {
      throw const ZxApiException(
        kind: ZxApiErrorKind.network,
        code: 'NETWORK_ERROR',
        message: '网络异常，图片上传失败',
      );
    } finally {
      client.close(force: true);
    }
  }

  /// 营销标签独立端点（后端 zod：`{ tags: string[] }`）。
  Future<void> setMarketingTags(int spuId, List<String> tags) async {
    await _client.request(
      'PUT',
      '/api/admin/products/$spuId/marketing-tags',
      body: <String, dynamic>{'tags': tags},
    );
  }

  Future<void> updateSkuPrice(int skuId, Map<String, dynamic> body) async {
    await _client.request('PUT', '/api/admin/products/$skuId/price', body: body);
  }

  Future<void> updateSku(int skuId, Map<String, dynamic> body) async {
    await _client.request('PUT', '/api/admin/products/skus/$skuId', body: body);
  }

  Future<void> updateSkuBarcode(int skuId, String barcode) async {
    await _client.request(
      'PUT',
      '/api/admin/products/skus/$skuId/barcode',
      body: <String, dynamic>{'barcode': barcode},
    );
  }

  Future<void> addSkuUnit(int skuId, Map<String, dynamic> body) async {
    await _client.request('POST', '/api/admin/products/skus/$skuId/units', body: body);
  }

  Future<void> updateSkuUnit(
      int skuId, int unitId, Map<String, dynamic> body) async {
    await _client.request(
        'PUT', '/api/admin/products/skus/$skuId/units/$unitId', body: body);
  }

  Future<void> deleteSkuUnit(int skuId, int unitId) async {
    await _client.request('DELETE', '/api/admin/products/skus/$skuId/units/$unitId');
  }

  // ===== 会员详情 =====
  Future<ZxMasterMemberData> fetchMember(int id) async {
    final results = await Future.wait<ZxApiResponse>([
      _client.request('GET', '/api/store/members/$id'),
      _client.request('GET', '/api/store/members/$id/orders',
          query: <String, String>{'page': '1', 'pageSize': '20'}),
    ]);
    final data = _asMap(results[0].data);
    final orders = _asList(results[1].data['records'] ?? results[1].data['list'])
        .whereType<Map>()
        .map((o) => ZxMasterMemberOrder.fromJson(Map<String, dynamic>.from(o)))
        .toList();
    return ZxMasterMemberData.fromJson(data, orders: orders);
  }

  /// 真实会员等级配置（不再用本地示例等级表）。
  Future<List<ZxMasterMemberLevel>> fetchMemberLevels() async {
    final res =
        await _client.request('GET', '/api/admin/members/levels/config');
    final rows = _asList(res.data);
    final out = rows
        .whereType<Map>()
        .map((e) => ZxMasterMemberLevel.fromJson(Map<String, dynamic>.from(e)))
        .where((l) => l.levelName.isNotEmpty)
        .toList();
    out.sort((a, b) => a.minPoints.compareTo(b.minPoints));
    return out;
  }

  Future<ZxMasterMemberData> createMember(Map<String, dynamic> body) async {
    final res = await _client.request('POST', '/api/store/members/manage', body: body);
    final created = _asMap(res.data);
    final id = _positiveInt(created['id'] ?? body['id']);
    if (id == null) {
      throw const ZxApiException(
        kind: ZxApiErrorKind.malformed,
        code: 'MEMBER_CREATE_NO_ID',
        message: '新增结果缺少会员编号，请刷新后重试',
      );
    }
    return fetchMember(id);
  }

  Future<ZxMasterMemberData> updateMember(int id, Map<String, dynamic> body) async {
    await _client.request('PUT', '/api/store/members/$id', body: body);
    return fetchMember(id);
  }

  Future<void> adjustMemberPoints(
    int id, {
    required int points,
    required String type,
    String? remark,
  }) async {
    await _client.request(
      'POST',
      '/api/admin/members/$id/points/adjust',
      body: <String, dynamic>{
        'points': points,
        'type': type,
        if (remark != null && remark.isNotEmpty) 'remark': remark,
      },
    );
  }

  /// 查询会员名下 ACTIVE 储值卡（对齐 H5 member-detail.vue 充值契约）。
  Future<Map<String, dynamic>?> fetchStoreValueCard(int customerId) async {
    final res = await _client.request(
      'GET',
      '/api/admin/store-value-cards',
      query: <String, String>{'customerId': '$customerId'},
    );
    final data = res.data;
    final rows = _asList(data is Map
        ? (data['records'] ?? data['list'] ?? data['data'])
        : data);
    for (final item in rows) {
      if (item is! Map) continue;
      final m = Map<String, dynamic>.from(item);
      final cardNo = _str(m['cardNo']);
      if (cardNo.isEmpty) continue;
      final status = _str(m['status']).toUpperCase();
      if (status.isEmpty || status == 'ACTIVE') return m;
    }
    return null;
  }

  Future<void> createStoreValueCard({
    required int customerId,
    required String customerName,
    required double initialAmount,
  }) async {
    await _client.request(
      'POST',
      '/api/admin/store-value-cards',
      body: <String, dynamic>{
        'customerId': customerId,
        'customerName': customerName,
        'initialAmount': initialAmount,
      },
    );
  }

  Future<void> rechargeStoreValueCard(String cardNo, double amount) async {
    await _client.request(
      'POST',
      '/api/admin/store-value-cards/$cardNo/recharge',
      body: <String, dynamic>{'amount': amount},
    );
  }

  /// 会员充值：无 ACTIVE 储值卡先开卡（首充），有卡直接充值；成功后以服务端会员详情为准。
  Future<ZxMasterMemberData> rechargeMember({
    required int customerId,
    required String customerName,
    required double amount,
  }) async {
    final card = await fetchStoreValueCard(customerId);
    final cardNo = card == null ? '' : _str(card['cardNo']);
    if (cardNo.isEmpty) {
      await createStoreValueCard(
        customerId: customerId,
        customerName: customerName,
        initialAmount: amount,
      );
    } else {
      await rechargeStoreValueCard(cardNo, amount);
    }
    return fetchMember(customerId);
  }

  // ===== 供应商详情 =====
  Future<ZxMasterSupplierData> fetchSupplier(int id) async {
    final res = await _client.request('GET', '/api/admin/suppliers/$id');
    final data = _asMap(res.data);
    if (data.isEmpty) {
      throw const ZxApiException(
        kind: ZxApiErrorKind.malformed,
        code: 'SUPPLIER_NOT_FOUND',
        message: '供应商不存在或已失效',
      );
    }
    // 后端 getDetail 只返回供应商字段 + contacts；历史采购单与应付在独立端点。
    final docs = await fetchSupplierPurchaseOrders(id);
    final payable = await fetchSupplierPayable(id);
    return ZxMasterSupplierData.fromJson(data, docs: docs, payable: payable);
  }

  /// 供应商历史采购单（GET /api/admin/suppliers/:id/purchase-orders）。
  /// 后端返回 t_purchase_order 原始行（order_no / payable_amount / order_status / created_at）。
  Future<List<ZxMasterSupplierDoc>> fetchSupplierPurchaseOrders(int id) async {
    final res = await _client.request(
      'GET',
      '/api/admin/suppliers/$id/purchase-orders',
      query: <String, String>{'page': '1', 'pageSize': '50'},
    );
    final raw = res.data;
    final rows = _asList(raw is Map
        ? (raw['records'] ?? raw['list'] ?? raw['data'])
        : raw);
    return rows
        .whereType<Map>()
        .map((r) => _supplierDocFromOrder(Map<String, dynamic>.from(r)))
        .toList();
  }

  /// 供应商统计（GET /api/admin/suppliers/:id/stats）：应付账款 = SUM(payable_amount) = totalAmount。
  Future<double> fetchSupplierPayable(int id) async {
    final res = await _client.request('GET', '/api/admin/suppliers/$id/stats');
    final stats = _asMap(res.data);
    return _num(stats['totalAmount']);
  }

  Future<ZxMasterSupplierData> createSupplier(Map<String, dynamic> body) async {
    final res = await _client.request('POST', '/api/admin/suppliers', body: body);
    final created = _asMap(res.data);
    final id = _positiveInt(created['id']);
    if (id == null) {
      throw const ZxApiException(
        kind: ZxApiErrorKind.malformed,
        code: 'SUPPLIER_CREATE_NO_ID',
        message: '新增结果缺少供应商编号，请刷新后重试',
      );
    }
    return fetchSupplier(id);
  }

  Future<ZxMasterSupplierData> updateSupplier(
      int id, Map<String, dynamic> body) async {
    await _client.request('PUT', '/api/admin/suppliers/$id', body: body);
    return fetchSupplier(id);
  }
}
