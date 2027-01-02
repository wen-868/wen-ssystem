import 'dart:convert';

import 'package:zxform_engine/src/api/zx_api_client.dart';
import 'package:zxform_engine/src/api/zx_master_api.dart';
import 'package:zxform_engine/src/foundation/memory_adapters.dart';
import 'package:zxform_engine/src/foundation/platform_ports.dart';
import 'package:zxform_engine/src/form/form_controller.dart';
import 'package:zxform_engine/src/render/zx_member_detail_page.dart';
import 'package:zxform_engine/src/render/zx_supplier_detail_page.dart';

import 'zx_test_support.dart';

/// 以既有示例主数据仓库为内存后端的脚本化 HTTP 发送器。
///
/// 仅用于测试：让三张详情页在真实 `ZxApiClient` → `ZxMasterApi` → HTTP 边界
/// 全链路上运行，同时保持既有 13 个 golden 视觉基线与页面级断言零变更。
class ZxMasterFixtureSender implements ZxHttpSender {
  ZxMasterFixtureSender({
    this.overrides,
    Map<String, double>? cardBalances,
  }) : _cardBalances = <String, double>{...?cardBalances};

  /// 按 `METHOD path` 注入异常/自定义响应（如 401/403/5xx/超时）。
  final Map<String, Future<ZxHttpExchangeResponse> Function(ZxHttpExchangeRequest)>
      ? overrides;
  final Map<String, double> _cardBalances;
  final Map<int, Map<String, dynamic>> _spuMeta = <int, Map<String, dynamic>>{};
  final Map<int, Map<String, dynamic>> _skuMeta = <int, Map<String, dynamic>>{};

  @override
  Future<ZxHttpExchangeResponse> send(ZxHttpExchangeRequest request) async {
    final key = '${request.method} ${request.uri.path}';
    final custom = overrides?[key];
    if (custom != null) return custom(request);

    final path = request.uri.path;
    final body = request.body == null || request.body!.isEmpty
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(jsonDecode(request.body!) as Map);
    final query = request.uri.queryParameters;

    if (path == '/api/admin/members/levels/config' && request.method == 'GET') {
      return envelopeResponse(200, data: _memberLevelsJson());
    }

    if (path.startsWith('/api/store/members/')) {
      final rest = path.substring('/api/store/members/'.length);
      if (rest == 'manage' && request.method == 'GET') {
        final keyword = (query['keyword'] ?? '').trim().toLowerCase();
        final page = int.tryParse(query['page'] ?? '') ?? 1;
        final pageSize = int.tryParse(query['pageSize'] ?? '') ?? 20;
        final all = zxMemberStore
            .where((m) =>
                keyword.isEmpty ||
                m.name.toLowerCase().contains(keyword) ||
                m.mobile.toLowerCase().contains(keyword) ||
                m.contact.toLowerCase().contains(keyword))
            .toList()
          ..sort((a, b) => b.id.compareTo(a.id));
        final start = ((page - 1) * pageSize).clamp(0, all.length);
        final end = (start + pageSize).clamp(0, all.length);
        final balanceSum = zxMemberStore.fold<double>(
          0,
          (sum, m) => sum + (m.balance > 0 ? m.balance : 0),
        );
        return envelopeResponse(200, data: <String, dynamic>{
          'records': all
              .skip(start)
              .take(end - start)
              .map((m) => <String, dynamic>{
                    'id': m.id,
                    'name': m.name,
                    'mobile': m.mobile,
                    'customerType': m.customerType,
                    'levelName': m.levelName,
                    'points': m.availablePoints,
                    'status': m.status,
                    'contact': m.contact,
                    'balance': m.balance,
                    'lastOrderAt': m.lastConsumeAt,
                    'createdAt': m.createdAt,
                    'totalConsume': m.totalSpent,
                    'province': m.province,
                    'city': m.city,
                    'district': m.district,
                    'address': m.address,
                  })
              .toList(),
          'total': all.length,
          'page': page,
          'pageSize': pageSize,
          'stats': <String, dynamic>{
            'totalMembers': zxMemberStore.length,
            'activeRate': 0,
            'wholesaleCount': zxMemberStore
                .where((m) => m.customerType.toUpperCase() == 'WHOLESALE')
                .length,
            'retailCount': zxMemberStore
                .where((m) => m.customerType.toUpperCase() != 'WHOLESALE')
                .length,
            'balanceSum': balanceSum,
          },
        });
      }
      if (rest == 'manage' && request.method == 'POST') {
        final id = zxMemberStore.fold<int>(
                0, (mx, e) => e.id > mx ? e.id : mx) +
            1;
        zxMemberStore.add(ZxMember(
          id: id,
          name: '${body['name'] ?? ''}',
          mobile: '${body['mobile'] ?? ''}',
          customerType: '${body['customerType'] ?? 'RETAIL'}',
          levelName: '普通会员',
          cardNo: '${body['cardNo'] ?? ''}',
          contact: '${body['contact'] ?? ''}',
          gender: '${body['gender'] ?? '未填写'}',
          birthday: '${body['birthday'] ?? ''}',
          province: '${body['province'] ?? ''}',
          city: '${body['city'] ?? ''}',
          district: '${body['district'] ?? ''}',
          address: '${body['address'] ?? ''}',
          tags: '${body['tags'] ?? ''}',
          remark: '${body['remark'] ?? ''}',
          createdAt: _now,
        ));
        return envelopeResponse(200, data: <String, dynamic>{'id': id});
      }
      final parts = rest.split('/');
      final id = int.tryParse(parts.first);
      if (id != null && request.method == 'GET' && parts.length == 1) {
        final m = _findMember(id);
        if (m == null) {
          return envelopeResponse(404, code: '404', msg: '会员不存在或已失效');
        }
        return envelopeResponse(200, data: _memberJson(m));
      }
      if (id != null && request.method == 'GET' && parts.length > 1 && parts[1] == 'orders') {
        final m = _findMember(id);
        if (m == null) {
          return envelopeResponse(404, code: '404', msg: '会员不存在或已失效');
        }
        return envelopeResponse(200, data: <String, dynamic>{
          'records': m.orders.map(_orderJson).toList(),
          'total': m.orders.length,
          'page': 1,
          'pageSize': 20,
        });
      }
      if (id != null && request.method == 'PUT' && parts.length == 1) {
        final idx = zxMemberStore.indexWhere((e) => e.id == id);
        if (idx < 0) {
          return envelopeResponse(404, code: '404', msg: '会员不存在或已失效');
        }
        final m = zxMemberStore[idx];
        if (body.containsKey('name')) m.name = '${body['name']}';
        if (body.containsKey('mobile')) m.mobile = '${body['mobile']}';
        if (body.containsKey('customerType')) m.customerType = '${body['customerType']}';
        if (body.containsKey('status')) m.status = (body['status'] is num)
            ? (body['status'] as num).toInt()
            : int.tryParse('${body['status']}') ?? m.status;
        if (body.containsKey('cardNo')) m.cardNo = '${body['cardNo']}';
        if (body.containsKey('contact')) m.contact = '${body['contact']}';
        if (body.containsKey('gender')) m.gender = '${body['gender']}';
        if (body.containsKey('birthday')) m.birthday = '${body['birthday']}';
        if (body.containsKey('province')) m.province = '${body['province']}';
        if (body.containsKey('city')) m.city = '${body['city']}';
        if (body.containsKey('district')) m.district = '${body['district']}';
        if (body.containsKey('address')) m.address = '${body['address']}';
        if (body.containsKey('tags')) m.tags = '${body['tags']}';
        if (body.containsKey('remark')) m.remark = '${body['remark']}';
        return envelopeResponse(200, data: _memberJson(m));
      }
    }

    if (path.startsWith('/api/admin/members/') && path.endsWith('/points/adjust')) {
      final id = int.tryParse(path.split('/')[4]);
      final m = id == null ? null : _findMember(id);
      if (m == null) {
        return envelopeResponse(404, code: '404', msg: '会员不存在或已失效');
      }
      final delta = (body['points'] is num)
          ? (body['points'] as num).round()
          : int.tryParse('${body['points']}') ?? 0;
      m.availablePoints += delta;
      m.totalPoints = (m.totalPoints + delta).clamp(0, 999999999);
      return envelopeResponse(200, data: <String, dynamic>{'success': true});
    }

    if (path == '/api/admin/store-value-cards') {
      final cid = int.tryParse(query['customerId'] ?? '');
      if (request.method == 'GET') {
        if (cid == null || (_cardBalances['CARD-$cid'] == null && _cardBalances['CARD-default'] == null)) {
          return envelopeResponse(200, data: <String, dynamic>{
            'records': <dynamic>[],
          });
        }
        return envelopeResponse(200, data: <String, dynamic>{
          'records': <dynamic>[
            <String, dynamic>{
              'cardNo': 'CARD-$cid',
              'customerId': cid,
              'balance': _cardBalances['CARD-$cid'] ?? _cardBalances['CARD-default'],
              'status': 'ACTIVE',
            },
          ],
        });
      }
      if (request.method == 'POST') {
        final initial = (body['initialAmount'] is num)
            ? (body['initialAmount'] as num).toDouble()
            : double.tryParse('${body['initialAmount']}') ?? 0;
        final cardNo = 'CARD-${body['customerId']}';
        _cardBalances[cardNo] = initial;
        final m = _findMember(int.tryParse('${body['customerId']}') ?? 0);
        if (m != null) m.balance += initial;
        return envelopeResponse(200, data: <String, dynamic>{
          'cardNo': cardNo,
          'balance': initial,
        });
      }
    }

    if (path.startsWith('/api/admin/store-value-cards/') &&
        path.endsWith('/recharge')) {
      final cardNo = path.split('/')[4];
      final amount = (body['amount'] is num)
          ? (body['amount'] as num).toDouble()
          : double.tryParse('${body['amount']}') ?? 0;
      _cardBalances[cardNo] = (_cardBalances[cardNo] ?? 0) + amount;
      final cid = int.tryParse(cardNo.replaceFirst('CARD-', ''));
      final m = cid == null ? null : _findMember(cid);
      if (m != null) m.balance += amount;
      return envelopeResponse(200, data: <String, dynamic>{
        'cardNo': cardNo,
        'balance': _cardBalances[cardNo],
      });
    }

    if (path == '/api/admin/suppliers' && request.method == 'GET') {
      final keyword = (query['keyword'] ?? '').trim().toLowerCase();
      final status = (query['status'] ?? '').trim();
      final filtered = zxSupplierStore.where((s) {
        if (status.isNotEmpty && '${s.status}' != status) return false;
        if (keyword.isEmpty) return true;
        return s.name.toLowerCase().contains(keyword) ||
            s.supplierCode.toLowerCase().contains(keyword) ||
            s.contactPerson.toLowerCase().contains(keyword) ||
            s.contactMobile.toLowerCase().contains(keyword);
      }).toList(growable: false);
      final currentPage = int.tryParse(query['page'] ?? '1') ?? 1;
      final currentPageSize =
          int.tryParse(query['pageSize'] ?? '20') ?? 20;
      final start = (currentPage - 1) * currentPageSize;
      final end = (start + currentPageSize).clamp(0, filtered.length);
      final paged = start >= filtered.length
          ? const <ZxSupplier>[]
          : filtered.sublist(start, end);
      return envelopeResponse(200, data: <String, dynamic>{
        'records': paged
            .map((s) => <String, dynamic>{
                  ..._supplierJson(s),
                  'totalPurchase': s.payable,
                  'unpaidTotal': s.payable,
                  'lastPurchase': s.docs.isEmpty ? null : s.docs.first.date,
                })
            .toList(),
        'total': filtered.length,
        'page': currentPage,
        'pageSize': currentPageSize,
      });
    }

    if (path == '/api/admin/suppliers' && request.method == 'POST') {
      final id = zxSupplierStore.fold<int>(
                0, (mx, e) => e.id > mx ? e.id : mx) +
            1;
      zxSupplierStore.add(ZxSupplier(
        id: id,
        supplierCode: 'GYS$id',
        name: '${body['name'] ?? ''}',
        shortName: '${body['shortName'] ?? ''}',
        supplyType: '${body['supplyType'] ?? ''}',
        contactPerson: '${body['contactPerson'] ?? ''}',
        contactMobile: '${body['contactMobile'] ?? ''}',
        settlementType: '${body['settlementType'] ?? 'CASH'}',
        settlementDay: body['settlementDay'] == null
            ? null
            : int.tryParse('${body['settlementDay']}'),
        province: '${body['province'] ?? ''}',
        city: '${body['city'] ?? ''}',
        district: '${body['district'] ?? ''}',
        address: '${body['address'] ?? ''}',
        remark: '${body['remark'] ?? ''}',
      ));
      return envelopeResponse(200, data: <String, dynamic>{'id': id});
    }

    if (RegExp(r'^/api/admin/suppliers/\d+/purchase-orders$').hasMatch(path) &&
        request.method == 'GET') {
      final id = int.tryParse(path.split('/')[4]);
      final idx =
          id == null ? -1 : zxSupplierStore.indexWhere((e) => e.id == id);
      if (idx < 0) {
        return envelopeResponse(404, code: '404', msg: '供应商不存在或已失效');
      }
      final s = zxSupplierStore[idx];
      return envelopeResponse(200, data: <String, dynamic>{
        'records': s.docs
            .map((d) => <String, dynamic>{
                  'order_no': d.no,
                  'supplier_id': s.id,
                  'supplier_name': s.name,
                  'payable_amount': d.amount,
                  'unpaid_amount': d.amount,
                  'order_status': _orderStatusCodeFor(d.status),
                  'created_at': d.date,
                  'doc_type': d.sub,
                })
            .toList(),
        'total': s.docs.length,
        'page': 1,
        'pageSize': 50,
      });
    }

    if (RegExp(r'^/api/admin/suppliers/\d+/stats$').hasMatch(path) &&
        request.method == 'GET') {
      final id = int.tryParse(path.split('/')[4]);
      final idx =
          id == null ? -1 : zxSupplierStore.indexWhere((e) => e.id == id);
      if (idx < 0) {
        return envelopeResponse(404, code: '404', msg: '供应商不存在或已失效');
      }
      final s = zxSupplierStore[idx];
      return envelopeResponse(200, data: <String, dynamic>{
        'orderCount': s.docs.length,
        'totalAmount': s.payable,
      });
    }

    if (path.startsWith('/api/admin/suppliers/')) {
      final id = int.tryParse(path.substring('/api/admin/suppliers/'.length));
      final idx = id == null ? -1 : zxSupplierStore.indexWhere((e) => e.id == id);
      if (idx < 0) {
        return envelopeResponse(404, code: '404', msg: '供应商不存在或已失效');
      }
      final s = zxSupplierStore[idx];
      if (request.method == 'GET') {
        return envelopeResponse(200, data: _supplierJson(s));
      }
      if (request.method == 'PUT') {
        if (body.containsKey('name')) s.name = '${body['name']}';
        if (body.containsKey('shortName')) s.shortName = '${body['shortName']}';
        if (body.containsKey('supplyType')) s.supplyType = '${body['supplyType']}';
        if (body.containsKey('contactPerson')) s.contactPerson = '${body['contactPerson']}';
        if (body.containsKey('contactMobile')) s.contactMobile = '${body['contactMobile']}';
        if (body.containsKey('settlementType')) s.settlementType = '${body['settlementType']}';
        if (body.containsKey('settlementDay')) {
          s.settlementDay = body['settlementDay'] == null
              ? null
              : int.tryParse('${body['settlementDay']}');
        }
        if (body.containsKey('province')) s.province = '${body['province']}';
        if (body.containsKey('city')) s.city = '${body['city']}';
        if (body.containsKey('district')) s.district = '${body['district']}';
        if (body.containsKey('address')) s.address = '${body['address']}';
        if (body.containsKey('remark')) s.remark = '${body['remark']}';
        if (body.containsKey('status')) s.status = (body['status'] is num)
            ? (body['status'] as num).toInt()
            : int.tryParse('${body['status']}') ?? s.status;
        return envelopeResponse(200, data: _supplierJson(s));
      }
    }

    if (RegExp(r'^/api/admin/products/\d+$').hasMatch(path)) {
      final id = int.tryParse(path.split('/').last);
      final idx = id == null
          ? -1
          : zxDemoProducts.indexWhere((p) => p.spuId == id);
      if (idx < 0) {
        return envelopeResponse(404, code: '404', msg: '商品不存在或已失效');
      }
      if (request.method == 'GET') {
        return envelopeResponse(200, data: _productJson(zxDemoProducts[idx]));
      }
      if (request.method == 'PUT') {
        final p = zxDemoProducts[idx];
        final meta = _spuMetaFor(p);
        // 模拟后端 zod strip：仅应用 product.controller.ts updateProduct schema 允许的键。
        String? name;
        if (body.containsKey('name')) name = '${body['name']}'.trim();
        final spec = body.containsKey('specs') ? '${body['specs']}'.trim() : null;
        final unit = body.containsKey('unit') ? '${body['unit']}'.trim() : null;
        final barcode =
            body.containsKey('barcode') ? '${body['barcode']}'.trim() : null;
        if (body.containsKey('brand')) {
          meta['brandName'] = '${body['brand']}'.trim();
        }
        if (body.containsKey('category')) {
          meta['categoryName'] = '${body['category']}'.trim();
        }
        if (body.containsKey('mainImage')) {
          meta['mainImage'] = '${body['mainImage']}'.trim();
        }
        if (body.containsKey('isNew')) meta['isNew'] = body['isNew'] == true;
        if (body.containsKey('isRecommend')) {
          meta['isRecommend'] = body['isRecommend'] == true;
        }
        if (body.containsKey('enabled')) meta['enabled'] = body['enabled'] == true;
        if (body.containsKey('origin')) {
          meta['origin'] = '${body['origin']}'.trim();
        }
        if (body.containsKey('alcoholContent')) {
          meta['alcoholContent'] = body['alcoholContent'] == null
              ? ''
              : '${body['alcoholContent']}';
        }
        if (body.containsKey('saleChannels') && body['saleChannels'] is List) {
          meta['saleChannels'] =
              (body['saleChannels'] as List).map((e) => '$e').toList();
        }
        if (body.containsKey('status')) {
          final st = '${body['status']}';
          if (const <String>['DRAFT', 'ON_SALE', 'OFF_SALE'].contains(st)) {
            meta['status'] = st;
          }
        }
        // 注意：brandName/categoryId/marketingTags 等非 schema 键被 zod strip，这里同样忽略。
        zxDemoProducts[idx] = _copyProduct(
          p,
          skuName: name == null || name.isEmpty ? null : name,
          spuName: name == null || name.isEmpty ? null : name,
          spec: spec,
          mainUnit: unit == null || unit.isEmpty ? null : unit,
          barcode: barcode == null || barcode.isEmpty ? null : barcode,
        );
        return envelopeResponse(200, data: _productJson(zxDemoProducts[idx]));
      }
    }

    if (RegExp(r'^/api/admin/products/\d+/marketing-tags$').hasMatch(path) &&
        request.method == 'PUT') {
      final id = int.tryParse(path.split('/')[4]);
      final idx =
          id == null ? -1 : zxDemoProducts.indexWhere((p) => p.spuId == id);
      if (idx < 0) {
        return envelopeResponse(404, code: '404', msg: '商品不存在或已失效');
      }
      final meta = _spuMetaFor(zxDemoProducts[idx]);
      meta['marketingTags'] = body['tags'] is List
          ? (body['tags'] as List).map((e) => '$e').toList()
          : <String>[];
      return envelopeResponse(200, data: <String, dynamic>{
        'spuId': id,
        'marketingTags': meta['marketingTags'],
      });
    }

    if (path.startsWith('/api/admin/products/skus/')) {
      final seg = path.split('/');
      // /api/admin/products/skus/:skuId[/price|/barcode|/units/:unitId]
      final skuId = seg.length > 5 ? int.tryParse(seg[5]) : null;
      final action = seg.length >= 7 ? seg[6] : '';
      final idx = skuId == null
          ? -1
          : zxDemoProducts.indexWhere((p) => p.skuId == skuId);
      if (skuId == null || idx < 0) {
        return envelopeResponse(404, code: '404', msg: 'SKU不存在');
      }
      final p = zxDemoProducts[idx];
      if (request.method == 'PUT' && action == '') {
        final meta = _skuMetaFor(p);
        if (body.containsKey('skuName')) meta['skuName'] = '${body['skuName']}';
        if (body.containsKey('boxUnit')) meta['boxUnit'] = '${body['boxUnit']}';
        if (body.containsKey('boxRatio')) {
          meta['boxRatio'] = body['boxRatio'] is num
              ? (body['boxRatio'] as num).toDouble()
              : double.tryParse('${body['boxRatio']}') ?? meta['boxRatio'];
        }
        if (body.containsKey('traceEnabled')) {
          meta['traceEnabled'] = body['traceEnabled'] == true;
        }
        if (body.containsKey('warningThreshold')) {
          meta['warningThreshold'] = body['warningThreshold'] is num
              ? (body['warningThreshold'] as num).toDouble()
              : double.tryParse('${body['warningThreshold']}') ??
                  meta['warningThreshold'];
        }
        if (body.containsKey('traceEnabled')) {
          zxDemoProducts[idx] =
              _copyProduct(p, traceEnabled: body['traceEnabled'] == true);
        }
        return envelopeResponse(200, data: <String, dynamic>{'id': skuId});
      }
      if (request.method == 'PUT' && action == 'barcode') {
        final barcode = '${body['barcode'] ?? ''}';
        zxDemoProducts[idx] = _copyProduct(p, barcode: barcode);
        return envelopeResponse(200, data: <String, dynamic>{'barcode': body['barcode']});
      }
      if (request.method == 'POST' && action == 'units') {
        final name = '${body['unitName'] ?? ''}'.trim();
        final ratio = body['ratio'] is num
            ? (body['ratio'] as num).toDouble()
            : double.tryParse('${body['ratio']}') ?? 1.0;
        final list = _orderedUnits(p);
        if (name.isNotEmpty && !list.any((u) => u.name == name)) {
          list.add(ZxUnit(
            name: name,
            baseFactor: ratio,
            barcode: '${body['barcode'] ?? ''}',
            isBase: ratio == 1,
            isMain: name == p.mainUnit,
            price: body['retailPrice'] is num
                ? (body['retailPrice'] as num).toDouble()
                : double.tryParse('${body['retailPrice']}') ?? null,
          ));
        }
        zxDemoProducts[idx] = _copyProduct(p, units: list);
        return envelopeResponse(200, data: <String, dynamic>{'id': list.length});
      }
      if (request.method == 'PUT' && action == 'units') {
        final unitId = seg.length > 7 ? int.tryParse(seg[7]) : null;
        final list = _orderedUnits(p);
        if (unitId != null && unitId >= 1 && unitId <= list.length) {
          final u = list[unitId - 1];
          if (body.containsKey('unitName')) u.name = '${body['unitName']}';
          if (body.containsKey('ratio')) {
            u.baseFactor = body['ratio'] is num
                ? (body['ratio'] as num).toDouble()
                : double.tryParse('${body['ratio']}') ?? u.baseFactor;
          }
          if (body.containsKey('barcode')) u.barcode = '${body['barcode']}';
          if (body.containsKey('retailPrice') && body['retailPrice'] is num) {
            u.price = (body['retailPrice'] as num).toDouble();
          }
        }
        zxDemoProducts[idx] = _copyProduct(p, units: list);
        return envelopeResponse(200, data: <String, dynamic>{'id': unitId, 'unitName': body['unitName']});
      }
      if (request.method == 'DELETE' && action == 'units') {
        final unitId = seg.length > 7 ? int.tryParse(seg[7]) : null;
        final list = _orderedUnits(p);
        if (unitId != null && unitId >= 1 && unitId <= list.length) {
          list.removeAt(unitId - 1);
        }
        zxDemoProducts[idx] = _copyProduct(p, units: list);
        return envelopeResponse(200, data: <String, dynamic>{'success': true});
      }
    }

    if (path.startsWith('/api/admin/products/') && path.endsWith('/price')) {
      final seg = path.split('/');
      final skuId = int.tryParse(seg[4]);
      final idx = skuId == null
          ? -1
          : zxDemoProducts.indexWhere((p) => p.skuId == skuId);
      if (request.method == 'PUT' && idx >= 0) {
        final p = zxDemoProducts[idx];
        final mainFactor = _mainFactorFor(p);
        final retailBase = body['retailPrice'] is num
            ? (body['retailPrice'] as num).toDouble()
            : double.tryParse('${body['retailPrice']}') ?? p.retailPrice;
        final wholesaleBase = body['wholesalePrice'] is num
            ? (body['wholesalePrice'] as num).toDouble()
            : double.tryParse('${body['wholesalePrice']}') ??
                p.wholesalePrice;
        zxDemoProducts[idx] = _copyProduct(
          p,
          retailPrice: retailBase * mainFactor,
          wholesalePrice: wholesaleBase * mainFactor,
        );
        return envelopeResponse(200, data: <String, dynamic>{'success': true});
      }
    }

    return envelopeResponse(404, code: '404', msg: 'not found');
  }

  String get _now => '2026-12-24 10:00:00';

  List<ZxUnit> _orderedUnits(ZxProduct p) {
    final baseName = p.baseUnit.isNotEmpty ? p.baseUnit : p.mainUnit;
    final base = p.units
        .where((u) => u.name == baseName)
        .map((u) => u.copy())
        .toList();
    final others = p.units
        .where((u) => u.name != baseName)
        .map((u) => u.copy())
        .toList();
    return <ZxUnit>[...base, ...others];
  }

  double _mainFactorFor(ZxProduct p) {
    for (final u in p.units) {
      if (u.name == p.mainUnit && u.baseFactor > 0) return u.baseFactor;
    }
    return 1.0;
  }

  ZxProduct _copyProduct(
    ZxProduct p, {
    String? skuName,
    String? spuName,
    String? spec,
    String? barcode,
    String? mainUnit,
    List<ZxUnit>? units,
    double? retailPrice,
    double? wholesalePrice,
    bool? traceEnabled,
  }) {
    return ZxProduct(
      skuId: p.skuId,
      spuId: p.spuId,
      skuName: skuName ?? p.skuName,
      spuName: spuName ?? p.spuName,
      spec: spec ?? p.spec,
      barcode: barcode ?? p.barcode,
      mainUnit: mainUnit ?? p.mainUnit,
      baseUnit: p.baseUnit,
      units: units ?? p.units,
      retailPrice: retailPrice ?? p.retailPrice,
      wholesalePrice: wholesalePrice ?? p.wholesalePrice,
      availableQty: p.availableQty,
      traceEnabled: traceEnabled ?? p.traceEnabled,
      shelfLifeOn: p.shelfLifeOn,
      batchOn: p.batchOn,
    );
  }

  Map<String, dynamic> _productJson(ZxProduct p) {
    final base = p.baseUnit.isNotEmpty ? p.baseUnit : p.mainUnit;
    final ordered = _orderedUnits(p);
    final mainFactor = _mainFactorFor(p);
    final baseRetail = mainFactor > 0 ? p.retailPrice / mainFactor : p.retailPrice;
    final baseWholesale =
        mainFactor > 0 ? p.wholesalePrice / mainFactor : p.wholesalePrice;
    final unitJson = <Map<String, dynamic>>[];
    for (var i = 0; i < ordered.length; i++) {
      final u = ordered[i];
      unitJson.add(<String, dynamic>{
        'id': i + 1,
        'unitName': u.name,
        'ratio': u.baseFactor,
        'barcode': u.barcode,
        'retailPrice': baseRetail * u.baseFactor,
        'wholesalePrice': baseWholesale * u.baseFactor,
        'storePrice': baseRetail * u.baseFactor,
        'miniappPrice': baseRetail * u.baseFactor,
        'isBase': u.name == base,
      });
    }
    final meta = _spuMetaFor(p);
    final skuMeta = _skuMetaFor(p);
    return <String, dynamic>{
      'id': p.spuId,
      'name': p.spuName,
      'brandName': meta['brandName'],
      'categoryName': meta['categoryName'],
      'specs': p.spec,
      'unit': p.mainUnit,
      'origin': meta['origin'],
      'alcoholContent': meta['alcoholContent'],
      'status': meta['status'],
      'enabled': meta['enabled'],
      'isNew': meta['isNew'],
      'isRecommend': meta['isRecommend'],
      'mainImage': meta['mainImage'],
      'saleChannels': meta['saleChannels'],
      'marketingTags': meta['marketingTags'],
      'createdAt': '2026-12-01 10:00:00',
      'updatedAt': '2026-12-20 16:30:00',
      'shelfLifeOn': p.shelfLifeOn,
      'batchOn': p.batchOn,
      'skus': <Map<String, dynamic>>[
        <String, dynamic>{
          'id': p.skuId,
          'skuName': skuMeta['skuName'],
          'skuCode': 'SKU${p.skuId}',
          'barcode': p.barcode,
          'baseUnit': base,
          'boxUnit': skuMeta['boxUnit'],
          'boxRatio': skuMeta['boxRatio'],
          'traceEnabled': skuMeta['traceEnabled'],
          'warningThreshold': skuMeta['warningThreshold'],
          'costPrice': baseRetail * 0.7,
          'retailPrice': baseRetail,
          'wholesalePrice': baseWholesale,
          'miniappPrice': baseRetail,
          'storePrice': baseRetail,
          'availableQty': p.availableQty ?? 0,
          'units': unitJson,
        },
      ],
    };
  }

  ZxMember? _findMember(int id) {
    for (final m in zxMemberStore) {
      if (m.id == id) return m;
    }
    return null;
  }

  Map<String, dynamic> _memberJson(ZxMember m) => <String, dynamic>{
        'id': m.id,
        'name': m.name,
        'mobile': m.mobile,
        'customerType': m.customerType,
        'levelName': m.levelName,
        'status': m.status,
        'availablePoints': m.availablePoints,
        'totalPoints': m.totalPoints,
        'balance': m.balance,
        'totalSpent': m.totalSpent,
        'lastConsumeAt': m.lastConsumeAt,
        'createdAt': m.createdAt,
        'cardNo': m.cardNo,
        'contact': m.contact,
        'gender': m.gender,
        'birthday': m.birthday,
        'province': m.province,
        'city': m.city,
        'district': m.district,
        'address': m.address,
        'tags': m.tags,
        'remark': m.remark,
        'orders': m.orders.map(_orderJson).toList(),
      };

  Map<String, dynamic> _orderJson(ZxMemberOrder o) => <String, dynamic>{
        'billNo': o.billNo,
        'receivableAmount': o.receivableAmount,
        'receivedAmount': o.receivedAmount,
        'collectionStatus': o.collectionStatus,
        'businessStatus': o.businessStatus,
        'createdAt': o.createdAt,
      };

  Map<String, dynamic> _supplierJson(ZxSupplier s) => <String, dynamic>{
        'id': s.id,
        'supplierCode': s.supplierCode,
        'name': s.name,
        'shortName': s.shortName,
        'supplyType': s.supplyType,
        'contactPerson': s.contactPerson,
        'contactMobile': s.contactMobile,
        'phone': s.phone,
        'wechat': s.wechat,
        'email': s.email,
        'settlementType': s.settlementType,
        'settlementDay': s.settlementDay,
        'taxRate': s.taxRate,
        'bankName': s.bankName,
        'bankAccount': s.bankAccount,
        'bankAccountName': s.bankAccountName,
        'province': s.province,
        'city': s.city,
        'district': s.district,
        'address': s.address,
        'remark': s.remark,
        'status': s.status,
      };

  /// 商品 SPU 级字段（不全部落在 ZxProduct 模型里，测试 fixture 单独保存）。
  Map<String, dynamic> _spuMetaFor(ZxProduct p) =>
      _spuMeta.putIfAbsent(p.spuId, () => <String, dynamic>{
            'brandName': '示例品牌',
            'categoryName': '酒水饮料',
            'origin': '中国',
            'alcoholContent': '53',
            'status': 'ON_SALE',
            'enabled': true,
            'isNew': true,
            'isRecommend': false,
            'mainImage': '',
            'saleChannels': <String>['STORE_RETAIL', 'MINIAPP_RETAIL'],
            'marketingTags': <String>['新品推荐'],
          });

  /// SKU 级字段：updateSku 后端对已给字段全量覆盖，fixture 按同样语义存储。
  Map<String, dynamic> _skuMetaFor(ZxProduct p) =>
      _skuMeta.putIfAbsent(p.skuId, () {
        final base = p.baseUnit.isNotEmpty ? p.baseUnit : p.mainUnit;
        final ordered = _orderedUnits(p);
        final nonBase = ordered.where((u) => u.name != base).toList();
        return <String, dynamic>{
          'skuName': p.skuName,
          'boxUnit': nonBase.isNotEmpty ? nonBase.first.name : '',
          'boxRatio': nonBase.isNotEmpty ? nonBase.first.baseFactor : 1.0,
          'traceEnabled': p.traceEnabled,
          'warningThreshold': 10,
        };
      });

  List<Map<String, dynamic>> _memberLevelsJson() => <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 1,
          'levelName': '普通会员',
          'minPoints': 0,
          'maxPoints': 199,
          'discountRate': 1.0,
          'status': 'active',
        },
        <String, dynamic>{
          'id': 2,
          'levelName': '银牌会员',
          'minPoints': 200,
          'maxPoints': 999,
          'discountRate': 0.95,
          'status': 'active',
        },
        <String, dynamic>{
          'id': 3,
          'levelName': '金牌会员',
          'minPoints': 1000,
          'maxPoints': 999999,
          'discountRate': 0.9,
          'status': 'active',
        },
      ];

  String _orderStatusCodeFor(String status) {
    switch (status) {
      case '暂存':
        return 'DRAFT';
      case '已完成':
        return 'COMPLETED';
      case '已退货':
        return 'RETURNED';
      case '已取消':
        return 'CANCELLED';
      case '待审核':
        return 'PENDING';
      default:
        return 'COMPLETED';
    }
  }
}

ZxMasterApi fixtureMasterApi({
  Map<String, Future<ZxHttpExchangeResponse> Function(ZxHttpExchangeRequest)>?
      override,
  SessionStorePort? sessionStore,
}) {
  return ZxMasterApi(
    client: ZxApiClient(
      config: const ZxApiConfig(baseUrl: 'https://fixture.example.test'),
      sessionStore: sessionStore ??
          MemorySessionStorePort(initial: testSession()),
      sender: ZxMasterFixtureSender(overrides: override),
    ),
  );
}
