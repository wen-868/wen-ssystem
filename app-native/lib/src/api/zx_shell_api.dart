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
      todaySales: _num(json['todaySalesAmount'] ??
          json['todaySales'] ??
          json['todayAmount']),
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

/// 首页「今日待办」逐条数据：库存预警（与 H5 `inventoryApi.alerts()` 同源）。
class ZxHomeAlert {
  const ZxHomeAlert({
    required this.productId,
    required this.skuId,
    required this.productName,
    required this.stock,
    required this.safetyStock,
    required this.shortage,
    required this.warningLevel,
    required this.stockType,
    required this.storeName,
  });

  final int productId;
  final String skuId;
  final String productName;
  final double stock;
  final double safetyStock;
  final double shortage;
  final String warningLevel;
  final String stockType;
  final String storeName;

  factory ZxHomeAlert.fromJson(Map<String, dynamic> json) {
    final stock = _num(json['currentStock'] ??
        json['availableQty'] ??
        json['physicalQty'] ??
        json['stock']);
    final safetyStock = _num(json['minQty'] ??
        json['warningThreshold'] ??
        json['safetyStock']);
    final shortage = json['shortage'] != null
        ? _num(json['shortage'])
        : (safetyStock > stock ? safetyStock - stock : 0.0);
    return ZxHomeAlert(
      productId: _int(json['productId'] ??
          json['product_id'] ??
          json['skuId'] ??
          json['id']),
      skuId: _str(json['skuId'] ?? json['sku_id'] ?? json['id']),
      productName: _str(json['skuName'] ??
          json['productName'] ??
          json['product_name'] ??
          json['name']),
      stock: stock,
      safetyStock: safetyStock,
      shortage: shortage,
      warningLevel: _str(json['warningLevel'] ?? json['warning_level']),
      stockType: _str(json['stockType'] ?? json['stock_type']),
      storeName: _str(json['storeName'] ?? json['store_name']),
    );
  }
}

/// 首页「今日待办」逐条数据：业务消息事件（与 H5 `notificationsApi.list` 同源）。
class ZxHomeNotice {
  const ZxHomeNotice({
    required this.id,
    required this.type,
    required this.title,
    required this.summary,
  });

  final int id;
  final String type;
  final String title;
  final String summary;

  factory ZxHomeNotice.fromJson(Map<String, dynamic> json) {
    final rawType =
        _str(json['type'] ?? json['category']).trim().toUpperCase();
    final type = switch (rawType) {
      'ORDER' || 'PAYMENT' => 'order',
      'ALERT' || 'INVENTORY' => 'inventory',
      'MARKETING' => 'marketing',
      'SYSTEM' || 'CREDIT' || 'RECALL' => 'system',
      _ => rawType.toLowerCase(),
    };
    return ZxHomeNotice(
      id: _int(json['id']),
      type: type,
      title: _str(json['title']),
      summary: _str(json['summary'] ?? json['content']),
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
      amount:
          _num(json['salesAmount'] ?? json['amount'] ?? json['totalAmount']),
      orderCount: _int(json['orderCount'] ?? json['count']),
    );
  }
}

class ZxHomeOrder {
  const ZxHomeOrder({
    required this.orderNo,
    required this.customerName,
    required this.channel,
    required this.amount,
    required this.status,
    required this.createdAt,
    required this.goodsText,
    required this.isSaleBill,
    this.fulfillmentStatus = '',
  });

  final String orderNo;
  final String customerName;
  final String channel;
  final double amount;
  final String status;
  final String createdAt;
  final String goodsText;
  final bool isSaleBill;

  /// 销售单真实履约状态（`/api/store/sale-bills/fulfillment/queue`）。
  final String fulfillmentStatus;

  String get actionPath => isSaleBill
      ? '/pages-sub/order/sales/sale-detail?billNo=${Uri.encodeQueryComponent(orderNo)}&action=collect'
      : '/pages/orders/order-detail?orderNo=${Uri.encodeQueryComponent(orderNo)}';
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
  const ZxShellCategory({
    required this.id,
    required this.name,
    this.parentId,
  });

  final int id;
  final String name;
  final int? parentId;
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

class ZxShellBusinessHours {
  const ZxShellBusinessHours({
    required this.known,
    required this.hours,
    this.notice,
  });

  /// 服务端是否成功返回了配置；网络/权限/服务异常时为 false，不能冒充“休息中”。
  final bool known;
  final String hours;

  /// 非关键配置读取失败时给个人中心的用户可读提示；成功时为 null。
  final String? notice;
}

class ZxShellProfileExtras {
  const ZxShellProfileExtras({
    required this.businessHours,
    required this.companyName,
    required this.notice,
  });

  final ZxShellBusinessHours businessHours;
  final String companyName;
  final String? notice;
}

ZxProduct? _mapProductRow(Map<String, dynamic> r) {
  final skuId = _positiveInt(r['skuId']);
  if (skuId == null) return null;
  final spuId = _positiveInt(r['spuId']) ?? 0;
  final name =
      _str(r['name'] ?? r['spuName'] ?? r['productName'] ?? r['skuName']);
  final rawSkuName = _str(r['skuName']);
  final spec =
      _str(r['specs'] ?? r['spec'] ?? (rawSkuName != name ? rawSkuName : ''));
  final retail = _num(r['retailPrice'] ?? r['price']);
  final wholesale = r['wholesalePrice'] != null
      ? _num(r['wholesalePrice'])
      : _num(r['price'] ?? r['retailPrice']);
  final baseUnit = _str(r['baseUnit'] ?? r['unit']);
  final shelfLifeOn =
      r['shelfLifeOn'] == null ? true : _int(r['shelfLifeOn']) != 0;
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

  /// 首页逐条待办：库存预警。非 401 失败不拖垮首页（与 H5 同源口径）。
  Future<List<ZxHomeAlert>> fetchHomeAlerts() async {
    try {
      final res = await _client.request('GET', '/api/admin/inventory-alerts');
      final rows = _homeRows(res.data);
      final out = <ZxHomeAlert>[];
      for (final item in rows) {
        final alert = ZxHomeAlert.fromJson(item);
        if (alert.productName.isEmpty &&
            alert.skuId.isEmpty &&
            alert.productId <= 0) {
          continue;
        }
        out.add(alert);
      }
      return out;
    } on ZxApiException catch (e) {
      if (e.isUnauthorized) rethrow;
      return const <ZxHomeAlert>[];
    }
  }

  /// 首页逐条待办：订单 / 库存 / 营销消息。系统消息由消息中心处理。
  Future<List<ZxHomeNotice>> fetchHomeNotifications() async {
    try {
      final res = await _client.request(
        'GET',
        '/api/admin/notifications',
        query: const <String, String>{'page': '1', 'pageSize': '50'},
      );
      final rows = _homeRows(res.data);
      final out = <ZxHomeNotice>[];
      for (final item in rows) {
        final notice = ZxHomeNotice.fromJson(item);
        if (notice.title.isEmpty && notice.summary.isEmpty) continue;
        out.add(notice);
      }
      return out;
    } on ZxApiException catch (e) {
      if (e.isUnauthorized) rethrow;
      return const <ZxHomeNotice>[];
    }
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
        final point =
            ZxShellTrendPoint.fromJson(Map<String, dynamic>.from(item));
        if (point.date.isNotEmpty || point.amount != 0) out.add(point);
      }
    }
    return out;
  }

  /// 首页“未完成订单”：与 H5 home.vue 同源，读取即时零售订单与门店销售单。
  /// 任一可选来源失败不拖垮首页（401 仍必须抛出让统一会话收口）。
  Future<List<ZxHomeOrder>> fetchHomeOrders() async {
    Future<ZxApiResponse?> optional(String path, {int pageSize = 20}) async {
      try {
        return await _client.request(
          'GET',
          path,
          query: <String, String>{'page': '1', 'pageSize': '$pageSize'},
        );
      } on ZxApiException catch (e) {
        if (e.isUnauthorized) rethrow;
        return null;
      }
    }

    final results = await Future.wait<ZxApiResponse?>([
      optional('/api/admin/orders'),
      optional('/api/store/sale-bills'),
      optional('/api/store/sale-bills/fulfillment/queue', pageSize: 100),
    ]);
    final out = <ZxHomeOrder>[];

    final fulfillmentByBill = <String, String>{};
    for (final raw in _homeRows(results[2]?.data)) {
      final no = _str(raw['billNo'] ?? raw['bill_no']);
      final f = _str(raw['fulfillmentStatus'] ?? raw['fulfillment_status']);
      if (no.isNotEmpty && f.isNotEmpty) fulfillmentByBill[no] = f;
    }

    final retailRows = _homeRows(results[0]?.data);
    for (final row in retailRows) {
      final status =
          _str(row['orderStatus'] ?? row['order_status'] ?? row['status'])
              .toUpperCase();
      if (const <String>{'COMPLETED', 'CANCELLED', 'REFUNDED', 'CLOSED'}
          .contains(status)) {
        continue;
      }
      final orderNo =
          _str(row['orderNo'] ?? row['order_no'] ?? row['platformOrderId']);
      if (orderNo.isEmpty) continue;
      final platform = _str(row['channel'] ?? row['platform']).toLowerCase();
      final channel = switch (platform) {
        'jd' || 'jd_seconds' || 'jd_sec' => '京东秒送',
        'meituan' || 'mt' => '美团',
        'eleme' || 'elm' => '饿了么',
        _ => platform.isNotEmpty ? platform : '即时零售',
      };
      final amount = _num(row['totalAmount'] ??
          row['total_amount'] ??
          row['receivableAmount'] ??
          row['receivable_amount']);
      final itemCount = _int(row['itemCount'] ?? row['item_count']);
      final goods = _str(row['goodsName'] ?? row['goods_name']);
      out.add(ZxHomeOrder(
        orderNo: orderNo,
        customerName: _str(row['customerName'] ??
                row['customer_name'] ??
                row['receiverName'] ??
                row['receiver_name'] ??
                row['memberName'])
            .ifEmpty('客户'),
        channel: channel,
        amount: amount,
        status: status,
        createdAt:
            _str(row['createdAt'] ?? row['created_at'] ?? row['createTime']),
        goodsText:
            goods.isNotEmpty ? goods : (itemCount > 0 ? '$itemCount 种' : '—'),
        isSaleBill: false,
      ));
    }

    final saleRows = _homeRows(results[1]?.data);
    for (final row in saleRows) {
      final status =
          _str(row['status'] ?? row['businessStatus'] ?? row['business_status'])
              .toUpperCase();
      if (const <String>{'PAID', 'COMPLETED', 'CANCELLED', 'REFUNDED', 'VOIDED'}
          .contains(status)) {
        continue;
      }
      final billNo = _str(row['billNo'] ?? row['bill_no']);
      if (billNo.isEmpty) continue;
      final customerType =
          _str(row['customerType'] ?? row['customer_type']).toUpperCase();
      final goods = _str(row['goodsName'] ?? row['goods_name']);
      final itemCount = _int(row['itemCount'] ?? row['item_count']);
      out.add(ZxHomeOrder(
        orderNo: billNo,
        customerName:
            _str(row['partyName'] ?? row['party_name'] ?? row['customerName'])
                .ifEmpty('客户'),
        channel: customerType.contains('WHOLESALE') ? '门店批发' : '门店零售',
        amount: _num(row['amount'] ??
            row['receivableAmount'] ??
            row['receivable_amount']),
        status: status,
        createdAt: _str(row['createdAt'] ?? row['created_at']),
        goodsText:
            goods.isNotEmpty ? goods : (itemCount > 0 ? '$itemCount 种' : '—'),
        isSaleBill: true,
        fulfillmentStatus: fulfillmentByBill[billNo] ?? '',
      ));
    }

    out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return out.take(10).toList();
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
    final recordsRaw = raw['records'] ??
        raw['list'] ??
        (data is List ? data : const <dynamic>[]);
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
        out.add(
          ZxShellCategory(
            id: id,
            name: name,
            parentId: _positiveInt(item['parentId'] ?? item['parent_id']),
          ),
        );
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
      role: _str(me['role'] ??
          me['roleCode'] ??
          (roles.isNotEmpty ? roles.first : '')),
      storeName: _str(info['storeName'] ?? info['name']),
      storeId: _intOrNull(me['storeId'] ?? info['storeId']),
      permissions: _stringList(me['permissions']),
      menus: _stringList(me['menus'] ?? info['menus']),
    );
  }

  /// 与 H5 我的页同源：读取门店营业时间。该接口属于非关键展示配置，
  /// 除 401 必须交回统一会话收口外，其余失败只返回 known=false。
  Future<ZxShellBusinessHours> fetchBusinessHours() async {
    try {
      final res = await _client.request(
        'GET',
        '/api/admin/instant-retail/shop-config',
      );
      final data = _unwrapMap(res.data);
      final hours =
          _str(data['businessHours'] ?? data['business_hours']).trim();
      return ZxShellBusinessHours(known: true, hours: hours);
    } on ZxApiException catch (e) {
      if (e.isUnauthorized) rethrow;
      return ZxShellBusinessHours(
        known: false,
        hours: '',
        notice: retailShopConfigNotice(e.userMessage),
      );
    }
  }

  /// 对齐 H5 `profile.vue#loadProfileExtras`：门店营业配置与租户企业信息并行读取。
  /// 两项均是非关键展示数据，除 401 必须交回统一会话失效外，失败不阻断账号卡与退出。
  Future<ZxShellProfileExtras> fetchProfileExtras() async {
    String firstError = '';

    Future<ZxShellBusinessHours> loadShop() async {
      try {
        return await fetchBusinessHours();
      } on ZxApiException catch (e) {
        if (e.isUnauthorized) rethrow;
        if (firstError.isEmpty) firstError = e.userMessage;
        return const ZxShellBusinessHours(known: false, hours: '');
      }
    }

    Future<String> loadTenant() async {
      try {
        final res = await _client.request(
          'GET',
          '/api/admin/sys-config/tenant-info',
        );
        final data = _unwrapMap(res.data);
        return _str(
          data['companyName'] ??
              data['company_name'] ??
              data['companyShortName'] ??
              data['company_short_name'],
        ).trim();
      } on ZxApiException catch (e) {
        if (e.isUnauthorized) rethrow;
        if (firstError.isEmpty) firstError = e.userMessage;
        return '';
      }
    }

    final results = await Future.wait<Object>([
      loadShop(),
      loadTenant(),
    ]);
    final businessHours = results[0] as ZxShellBusinessHours;
    final companyName = results[1] as String;
    String? notice = businessHours.notice;
    if (notice == null && firstError.isNotEmpty) {
      notice = retailShopConfigNotice(firstError);
    }
    return ZxShellProfileExtras(
      businessHours: businessHours,
      companyName: companyName,
      notice: notice,
    );
  }
}

String retailShopConfigNotice(String raw) {
  if (RegExp(r'403|无权限|权限不足', caseSensitive: false).hasMatch(raw)) {
    return '无权限读取门店营业配置（不影响账号信息与退出登录）';
  }
  if (RegExp(r'超时|timeout', caseSensitive: false).hasMatch(raw)) {
    return '门店营业配置加载超时，可点击重试（不影响账号信息与退出登录）';
  }
  return '门店营业配置暂时无法读取，不影响账号信息与退出登录';
}

extension on String {
  String ifEmpty(String fallback) => trim().isEmpty ? fallback : this;
}

List<Map<String, dynamic>> _homeRows(dynamic data) {
  dynamic raw = data;
  if (data is Map) {
    final map = Map<String, dynamic>.from(data);
    raw = map['records'] ??
        map['list'] ??
        map['items'] ??
        map['result'] ??
        map['data'];
  }
  if (raw is! List) return const <Map<String, dynamic>>[];
  return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
}
