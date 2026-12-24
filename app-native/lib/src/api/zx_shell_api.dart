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

Map<String, dynamic> _unwrapMap(dynamic data) {
  if (data is Map) {
    final map = Map<String, dynamic>.from(data);
    final inner = map['result'];
    if (inner is Map) return Map<String, dynamic>.from(inner);
    return map;
  }
  return <String, dynamic>{};
}

class ZxShellDashboard {
  const ZxShellDashboard({
    required this.todaySales,
    required this.todayOrders,
    required this.monthSales,
    required this.monthOrders,
    required this.monthProfit,
    required this.pendingDelivery,
    required this.pendingPickup,
    required this.pendingPayment,
    required this.completedToday,
  });

  final double todaySales;
  final int todayOrders;
  final double monthSales;
  final int monthOrders;
  final double monthProfit;
  final int pendingDelivery;
  final int pendingPickup;
  final int pendingPayment;
  final int completedToday;

  factory ZxShellDashboard.fromJson(Map<String, dynamic> json) {
    return ZxShellDashboard(
      todaySales: _num(json['todaySalesAmount'] ?? json['todaySales'] ?? json['todayAmount']),
      todayOrders: _int(json['todayOrderCount'] ?? json['todayOrders']),
      monthSales: _num(json['monthSalesAmount'] ?? json['monthSales']),
      monthOrders: _int(json['monthOrderCount'] ?? json['monthOrders']),
      monthProfit: _num(json['monthProfit']),
      pendingDelivery: _int(json['pendingDeliveryCount']),
      pendingPickup: _int(json['pendingPickupCount']),
      pendingPayment: _int(json['pendingPaymentCount']),
      completedToday: _int(json['completedTodayCount']),
    );
  }
}

class ZxShellTodo {
  const ZxShellTodo({
    required this.type,
    required this.title,
    required this.subtitle,
    required this.count,
    required this.priority,
  });

  final String type;
  final String title;
  final String subtitle;
  final int count;
  final String priority;

  factory ZxShellTodo.fromJson(Map<String, dynamic> json) {
    return ZxShellTodo(
      type: _str(json['type']),
      title: _str(json['title']),
      subtitle: _str(json['subtitle']),
      count: _int(json['count']),
      priority: _str(json['priority']),
    );
  }
}

class ZxShellTrendPoint {
  const ZxShellTrendPoint({
    required this.date,
    required this.amount,
    required this.orderCount,
  });

  final String date;
  final double amount;
  final int orderCount;

  factory ZxShellTrendPoint.fromJson(Map<String, dynamic> json) {
    return ZxShellTrendPoint(
      date: _str(json['date'] ?? json['day'] ?? json['month']),
      amount: _num(json['salesAmount'] ?? json['amount'] ?? json['totalAmount']),
      orderCount: _int(json['orderCount'] ?? json['count']),
    );
  }
}

class ZxShellProductPage {
  const ZxShellProductPage({
    required this.items,
    required this.total,
    required this.page,
    required this.pageSize,
  });

  final List<ZxProduct> items;
  final int total;
  final int page;
  final int pageSize;

  bool get hasMore => page * pageSize < total;
}

class ZxShellCategory {
  const ZxShellCategory({required this.id, required this.name});

  final int id;
  final String name;
}

class ZxShellProfile {
  const ZxShellProfile({
    required this.realName,
    required this.role,
    required this.storeName,
    required this.permissions,
    required this.menus,
    this.storeId,
  });

  final String realName;
  final String role;
  final String storeName;
  final List<String> permissions;
  final List<String> menus;
  final int? storeId;
}

ZxProduct? _mapProductRow(Map<String, dynamic> r) {
  final skuId = _positiveInt(r['skuId']);
  if (skuId == null) return null;
  final spuId = _positiveInt(r['spuId']) ?? 0;
  final name = _str(r['name'] ?? r['spuName'] ?? r['productName'] ?? r['skuName']);
  final rawSkuName = _str(r['skuName']);
  final spec = _str(r['specs'] ?? r['spec'] ?? (rawSkuName != name ? rawSkuName : ''));
  final retail = _num(r['retailPrice'] ?? r['price']);
  final wholesale = r['wholesalePrice'] != null
      ? _num(r['wholesalePrice'])
      : _num(r['price'] ?? r['retailPrice']);
  final baseUnit = _str(r['baseUnit'] ?? r['unit']);
  final shelfLifeOn = r['shelfLifeOn'] == null ? true : _int(r['shelfLifeOn']) != 0;
  return ZxProduct(
    skuId: skuId,
    spuId: spuId,
    skuName: name,
    spuName: name,
    spec: spec,
    barcode: _str(r['barcode']),
    mainUnit: baseUnit,
    baseUnit: baseUnit,
    units: <ZxUnit>[
      ZxUnit(
        name: baseUnit.isEmpty ? '件' : baseUnit,
        baseFactor: 1,
        isBase: true,
        isMain: true,
        barcode: _str(r['barcode']),
        price: retail,
      ),
    ],
    retailPrice: retail,
    wholesalePrice: wholesale,
    availableQty: _num(r['availableQty'] ?? r['stock']),
    traceEnabled: _int(r['traceEnabled']) != 0,
    shelfLifeOn: shelfLifeOn,
    batchOn: _int(r['batchOn']) != 0,
  );
}

/// 五主页面真实数据访问层：只经 [ZxApiClient]（真实 HTTP + 当前会话 + 配置的 base URL）。
class ZxShellApi {
  ZxShellApi({required ZxApiClient client}) : _client = client;

  final ZxApiClient _client;

  Future<ZxShellDashboard> fetchDashboard() async {
    final res = await _client.request('GET', '/api/store/dashboard');
    return ZxShellDashboard.fromJson(res.dataAsMap);
  }

  Future<List<ZxShellTodo>> fetchTodos() async {
    final res = await _client.request('GET', '/api/admin/dashboard/todos');
    final data = res.dataAsMap;
    final raw = data['items'] ?? data['list'];
    if (raw is! List) return const <ZxShellTodo>[];
    final out = <ZxShellTodo>[];
    for (final item in raw) {
      if (item is Map) {
        final todo = ZxShellTodo.fromJson(Map<String, dynamic>.from(item));
        if (todo.title.isNotEmpty) out.add(todo);
      }
    }
    return out;
  }

  Future<List<ZxShellTrendPoint>> fetchSalesTrend({int days = 7}) async {
    final res = await _client.request(
      'GET',
      '/api/admin/dashboard/sales-trend-daily',
      query: <String, String>{'days': '$days'},
    );
    final data = res.data;
    dynamic raw = data;
    if (data is Map) {
      final map = _unwrapMap(data);
      raw = map['list'] ?? map['records'] ?? map['items'] ?? map['data'];
    }
    if (raw is! List) return const <ZxShellTrendPoint>[];
    final out = <ZxShellTrendPoint>[];
    for (final item in raw) {
      if (item is Map) {
        final point = ZxShellTrendPoint.fromJson(Map<String, dynamic>.from(item));
        if (point.date.isNotEmpty || point.amount != 0) out.add(point);
      }
    }
    return out;
  }

  Future<ZxShellProductPage> fetchProducts({
    int page = 1,
    int pageSize = 20,
    String keyword = '',
    int? categoryId,
  }) async {
    // 主壳商品名录取门店在售商品接口：/api/store/products 真正支持 keyword 与 categoryId
    // （/api/admin/products 只消费 page/pageSize/keyword，不消费 categoryId，不能做分类筛选）。
    final res = await _client.request(
      'GET',
      '/api/store/products',
      query: <String, String>{
        if (keyword.trim().isNotEmpty) 'keyword': keyword.trim(),
        if (categoryId != null) 'categoryId': '$categoryId',
      },
    );
    final data = res.data;
    final raw = data is Map ? _unwrapMap(data) : <String, dynamic>{};
    final recordsRaw =
        raw['records'] ?? raw['list'] ?? (data is List ? data : const <dynamic>[]);
    final all = <ZxProduct>[];
    final seen = <int>{};
    if (recordsRaw is List) {
      for (final item in recordsRaw) {
        if (item is! Map) continue;
        final product = _mapProductRow(Map<String, dynamic>.from(item));
        if (product == null) continue;
        if (!seen.add(product.skuId)) continue;
        all.add(product);
      }
    }
    // /api/store/products 单次最多返回 50 条且无分页参数：按其真实返回集合做本地分页，
    // total 即真实返回条数；超过 50 条的规模化分页需后端扩展（见回传 BACKEND_HANDOFF_REQUIRED）。
    final effectivePage = page < 1 ? 1 : page;
    final effectivePageSize = pageSize < 1 ? 20 : pageSize;
    final start = (effectivePage - 1) * effectivePageSize;
    final end = start + effectivePageSize;
    final items = start >= all.length
        ? const <ZxProduct>[]
        : all.sublist(start, end > all.length ? all.length : end);
    return ZxShellProductPage(
      items: items,
      total: all.length,
      page: effectivePage,
      pageSize: effectivePageSize,
    );
  }

  Future<ZxProduct?> fetchProductByBarcode(String barcode) async {
    final code = barcode.trim();
    if (code.isEmpty) return null;
    final res = await _client.request(
      'GET',
      '/api/admin/products/by-barcode',
      query: <String, String>{'barcode': code},
    );
    final data = res.data;
    dynamic raw = data;
    if (data is Map) {
      final map = Map<String, dynamic>.from(data);
      raw = map['record'] ?? map['product'] ?? map['result'] ?? map;
    }
    if (raw is List) {
      if (raw.isEmpty) return null;
      raw = raw.first;
    }
    if (raw is Map) return _mapProductRow(Map<String, dynamic>.from(raw));
    return null;
  }

  Future<List<ZxShellCategory>> fetchCategories() async {
    final res = await _client.request('GET', '/api/admin/products/categories');
    final data = res.data;
    List<dynamic> rows;
    if (data is List) {
      rows = data;
    } else {
      final map = _unwrapMap(data);
      final raw = map['list'] ?? map['records'] ?? map['data'];
      rows = raw is List ? raw : const <dynamic>[];
    }
    final out = <ZxShellCategory>[];
    for (final item in rows) {
      if (item is! Map) continue;
      final id = _positiveInt(item['id']);
      final name = _str(item['name'] ?? item['categoryName']);
      if (id != null && name.isNotEmpty) {
        out.add(ZxShellCategory(id: id, name: name));
      }
    }
    return out;
  }

  Future<ZxShellProfile> fetchProfile() async {
    final results = await Future.wait<ZxApiResponse>([
      _client.request('GET', '/api/store/me'),
      _client.request('GET', '/api/store/info'),
    ]);
    final me = _unwrapMap(results[0].data);
    final info = _unwrapMap(results[1].data);
    final roles = _stringList(me['roles']);
    return ZxShellProfile(
      realName: _str(me['realName'] ?? me['username'] ?? me['name']),
      role: _str(me['role'] ?? me['roleCode'] ?? (roles.isNotEmpty ? roles.first : '')),
      storeName: _str(info['storeName'] ?? info['name']),
      storeId: _intOrNull(me['storeId'] ?? info['storeId']),
      permissions: _stringList(me['permissions']),
      menus: _stringList(me['menus'] ?? info['menus']),
    );
  }
}
