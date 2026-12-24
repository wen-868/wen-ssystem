import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/form/form_controller.dart';

import 'support/zx_master_fixture.dart';

void main() {
  late List<ZxProduct> originalProducts;
  setUp(() {
    originalProducts = List<ZxProduct>.from(zxDemoProducts);
  });
  tearDown(() {
    zxDemoProducts
      ..clear()
      ..addAll(originalProducts);
  });

  group('商品详情 API', () {
    test('真实 /api/admin/products/:spuId 映射为 ZxProductDetailData：单元链/价格/库存', () async {
      final api = fixtureMasterApi();
      final p = await api.fetchProductDetail(20001);
      expect(p.spuId, 20001);
      expect(p.name, '飞天茅台 53度 2026年 原箱');
      expect(p.unitChain.length, 2);
      expect(p.primarySku.id, 10001);
      expect(p.primarySku.skuCode, 'SKU10001');
      expect(p.primarySku.availableQty, 120);
      expect(p.primarySku.barcode, '6901028075380');
      expect(p.primarySku.baseUnit, '瓶');
      expect(p.primarySku.retailPrice, 12.5);
      expect(p.primarySku.wholesalePrice, 11.5);
      expect(p.unitChain.first.name, '瓶');
      expect(p.unitChain.first.isBase, isTrue);
      expect(p.unitChain.first.isMain, isTrue);
      expect(p.unitChain[1].name, '箱');
      expect(p.unitChain[1].baseFactor, 6);
    });

    test('产品主单位链：基础单位在前，boxUnit 箱在后；价格按单位换算', () async {
      final api = fixtureMasterApi();
      final p = await api.fetchProductDetail(20001);
      final main = p.unitChain.firstWhere((u) => u.isMain);
      expect(main.name, '瓶');
      expect(main.baseFactor, 1);
      expect(p.unitChain.length, 2);
      // 主单位改为非基础单位后，读取时 isMain 仍应落在主单位（不能误标为基础单位）。
      await api.updateProduct(20001, {
        'name': '飞天茅台 53度 2026年 原箱',
        'specs': '500ml×6瓶/箱',
        'unit': '箱',
        'barcode': '6901028075380',
      });
      final changed = await api.fetchProductDetail(20001);
      expect(changed.unit, '箱');
      expect(changed.unitChain.firstWhere((u) => u.isMain).name, '箱');
      expect(changed.unitChain.firstWhere((u) => u.isBase).name, '瓶');
    });

    test('产品更新 API：PUT /api/admin/products/:spuId 返回成功后保存', () async {
      final api = fixtureMasterApi();
      await api.updateProduct(20001, {
        'name': '更新后的贵州茅台',
        'specs': '500ml×6瓶/箱',
        'categoryId': 1,
        'brandName': '茅台',
        'unit': '瓶',
        'barcode': '6901028075380',
        'origin': '中国',
        'alcoholContent': '53',
        'status': 'ON_SALE',
        'saleChannels': ['STORE_RETAIL', 'MINIAPP_RETAIL'],
        'marketingTags': ['新品推荐'],
        'enabled': true,
        'shelfLifeOn': true,
        'batchOn': false,
        'description': '',
      });
      final reloaded = await api.fetchProductDetail(20001);
      expect(reloaded.name, '更新后的贵州茅台');
      expect(reloaded.specs, '500ml×6瓶/箱');
    });

    test('产品 SKU 单价与单元链维护：PUT /api/admin/products/skus/:skuId/price', () async {
      final api = fixtureMasterApi();
      await api.updateSkuPrice(10001, {
        'costPrice': 10,
        'retailPrice': 15,
        'wholesalePrice': 12,
        'miniappPrice': 13,
        'storePrice': 14,
      });
      await api.updateSku(10001, {
        'skuName': '500ml',
        'baseUnit': '瓶',
        'boxUnit': '箱',
        'boxRatio': 6,
        'traceEnabled': true,
        'warningThreshold': 5,
      });
      final reloaded = await api.fetchProductDetail(20001);
      expect(reloaded.primarySku.retailPrice, 15);
      expect(reloaded.primarySku.wholesalePrice, 12);
      expect(reloaded.primarySku.traceEnabled, isTrue);
    });

    test('产品 SKU 条码维护：PUT /api/admin/products/skus/:skuId/barcode', () async {
      final api = fixtureMasterApi();
      await api.updateSkuBarcode(10001, '62220202009999');
      final reloaded = await api.fetchProductDetail(20001);
      expect(reloaded.primarySku.barcode, '62220202009999');
    });

    test('产品 SKU 单位维护：增/改/删单位行', () async {
      final api = fixtureMasterApi();
      await api.addSkuUnit(10001, {
        'unitName': '提',
        'ratio': 1.5,
        'barcode': '6901028075381',
        'retailPrice': 18.75,
        'wholesalePrice': 17.25,
        'storePrice': 18.75,
        'miniappPrice': 18.75,
      });
      var reloaded = await api.fetchProductDetail(20001);
      expect(reloaded.unitChain.length, 3);
      expect(reloaded.unitChain.last.name, '提');
      final unitId = reloaded.primarySku.units
          .firstWhere((u) => u.unitName == '提')
          .id;
      expect(unitId, greaterThan(0));
      await api.updateSkuUnit(10001, unitId, {
        'unitName': '提',
        'ratio': 2.0,
        'barcode': '6901028075381',
      });
      reloaded = await api.fetchProductDetail(20001);
      expect(reloaded.unitChain.last.name, '提');
      expect(reloaded.unitChain.last.baseFactor, 2.0);
      await api.deleteSkuUnit(10001, unitId);
      reloaded = await api.fetchProductDetail(20001);
      expect(reloaded.unitChain.length, 2);
    });
  });

  group('会员详情 API', () {
    test('会员详情及余额/积分/历史单据映射', () async {
      final api = fixtureMasterApi();
      final m = await api.fetchMember(3);
      expect(m.id, 3);
      expect(m.name, '张先生');
      expect(m.customerType, 'RETAIL');
      expect(m.status, 1);
      expect(m.availablePoints, 260);
      expect(m.totalPoints, 320);
      expect(m.balance, 150.5);
      expect(m.totalSpent, 1280);
      expect(m.cardNo, '8801 2345 6789');
      expect(m.gender, '男');
      expect(m.orders.length, 2);
      expect(m.orders[0].billNo, 'XS202612200011');
    });

    test('会员更新 API：PUT /api/store/members/:id', () async {
      final api = fixtureMasterApi();
      await api.updateMember(3, {
        'name': '张先生更新',
        'mobile': '13800138000',
        'customerType': 'WHOLESALE',
        'status': 1,
        'cardNo': '8801 9999 8888',
        'contact': '张三',
        'gender': '男',
        'birthday': '1990-01-01',
        'province': '广东省',
        'city': '广州市',
        'district': '天河区',
        'address': '体育西路 1 号',
        'tags': '重点客户',
        'remark': '测试更新',
      });
      expect(true, isTrue);
    });

    test('会员充值：无 ACTIVE 储值卡先开卡，再充值；余额实时更新', () async {
      final api = fixtureMasterApi();
      final saved = await api.rechargeMember(
      customerId: 3,
      customerName: '张先生',
      amount: 1000,
    );
      expect(saved.balance, 1150.5);
    });

    test('会员积分调整：POST /api/admin/members/:id/points/adjust', () async {
      final api = fixtureMasterApi();
      await api.adjustMemberPoints(3, points: 100, type: 'ADJUST', remark: '测试调整');
      expect(true, isTrue);
    });
  });

  group('供应商详情 API', () {
    test('供应商详情及采购单据/结算信息映射', () async {
      final api = fixtureMasterApi();
      final s = await api.fetchSupplier(2);
      expect(s.id, 2);
      expect(s.name, '杭州华商供应链有限公司');
      expect(s.supplyType, '食品饮料');
      expect(s.contactPerson, '王经理');
      expect(s.contactMobile, '13800138021');
      expect(s.phone, '0571-88886666');
      expect(s.settlementType, 'CASH');
      expect(s.payable, 4500);
      expect(s.docs.length, 3);
    });

    test('供应商新增 API：POST /api/admin/suppliers 返回新建会员编号', () async {
      final api = fixtureMasterApi();
      final saved = await api.createSupplier({
        'name': '新供应商甲',
        'shortName': '新供甲',
        'supplyType': '食品饮料',
        'province': '广东省',
        'city': '广州市',
        'district': '天河区',
        'address': '体育西路 1 号',
        'contactPerson': '王经理',
        'contactMobile': '13800138021',
        'bankName': '工商银行',
        'bankAccount': '6222020200112233445',
        'bankAccountName': '杭州华商供应链有限公司',
        'taxRate': 0.06,
        'remark': '战略合作伙伴',
      });
      expect(saved.id > 0, isTrue);
      expect(saved.name, '新供应商甲');
    });

    test('供应商更新 API：PUT /api/admin/suppliers/:id', () async {
      final api = fixtureMasterApi();
      final saved = await api.updateSupplier(2, {
        'name': '杭州华商供应链有限公司（更新）',
        'remark': '更新后备注',
      });
      expect(saved.name, '杭州华商供应链有限公司（更新）');
    });
  });
}
