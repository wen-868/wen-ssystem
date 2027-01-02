/// ZXForm 表单层回归：模板字段逐字对齐 / 规则显隐 / 单位换算 / 校验 / 渲染结构。

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zxform_engine/src/form/form_controller.dart';
import 'package:zxform_engine/src/form/form_expr.dart';
import 'package:zxform_engine/src/form/form_templates.dart';
import 'package:zxform_engine/src/foundation/business_settings.dart';
import 'package:zxform_engine/src/render/zx_form_view.dart';

void _setTestView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('模板定义对齐 H5 真源', () {
    test('销售开单字段与分区顺序', () {
      final def = saleCreateDefinition;
      expect(def.formKey, 'sale.create');
      expect(def.sections.map((s) => s.key).toList(), [
        'header',
        'items',
        'summary',
      ]);
      final fields = def.sections[0].fields.map((f) => f.key).toList();
      expect(fields, [
        'clientId',
        'idempotencyKey',
        'customerId',
        'storeId',
        'customerName',
        'storeName',
        'orderDate',
        'deliveryMethod',
        'deliveryDate',
        'remark',
        'taxIncluded',
        'taxRate',
      ]);
      expect(def.sections[2].fields.map((f) => f.label).toList(), [
        '商品种数',
        '商品总额',
        '税额',
        '定金金额',
        '配送费',
        '物流单号',
        '剩余尾款',
      ]);
    });

    test('11 个表单模板全部注册且 key 唯一', () {
      expect(kFormDefinitions.keys.length, 11);
      for (final key in kFormDefinitions.keys) {
        expect(kFormDefinitions[key]!.formKey, key);
      }
    });

    test('往来主档变体隐藏字段正确', () {
      final customer =
          resolveFormDefinition('party.master', variant: 'customer');
      final supplier =
          resolveFormDefinition('party.master', variant: 'supplier');
      expect(customer.field('mobile')!.required, isTrue);
      expect(customer.field('shortName')!.hidden, isTrue);
      expect(supplier.field('mobile')!.hidden, isTrue);
      expect(supplier.field('contactPerson')!.label, '联系人');
    });

    test('规则表达式白名单求值', () {
      expect(
          ZxRuleExpr.evaluateBool("itemCount === 0", {'itemCount': 0}), isTrue);
      expect(ZxRuleExpr.evaluateBool("itemCount === 0", {'itemCount': 1}),
          isFalse);
      expect(
        ZxRuleExpr.evaluateBool(
          "adjustMode === 'ADJUST' && itemCount === 0",
          {'adjustMode': 'ADJUST', 'itemCount': 0},
        ),
        isTrue,
      );
      expect(
        ZxRuleExpr.evaluateBool(
          "adjustMode === 'ADJUST' && itemCount === 0",
          {'adjustMode': 'CHECK', 'itemCount': 0},
        ),
        isFalse,
      );
    });
  });

  group('运行时模型', () {
    test('单位换算与 0 元赠送保留', () {
      final model = ZxFormModel(definition: saleCreateDefinition);
      final product = zxDemoProducts.first;
      final row = model.addProduct(product);
      expect(row.inputQty, 1);
      expect(row.mainUnit, '瓶');
      expect(row.baseQty, 1);
      expect(row.amount, closeTo(product.retailPrice, 0.0001));

      model.updateRow('items', row.id, (r) {
        r.inputUnit = '箱';
        r.inputQty = 2;
      });
      final updated = model.rowById('items', row.id)!;
      expect(updated.inputFactor, 6);
      expect(updated.baseQty, 12);
      expect(updated.amount, closeTo(product.retailPrice * 12, 0.0001));

      model.updateRow('items', row.id, (r) => r.unitPrice = 0);
      expect(model.rowById('items', row.id)!.isGift, isTrue);
    });

    test('扫码选商品：重复条码累加同一行数量，不重复建行', () {
      final model = ZxFormModel(definition: saleCreateDefinition);
      final product = zxDemoProducts.first;

      final first = model.addScannedProduct(
        product,
        scannedCode: product.barcode,
      );
      expect(model.rows('items'), hasLength(1));
      expect(first.inputQty, 1);

      final second = model.addScannedProduct(
        product,
        scannedCode: product.barcode,
      );
      expect(model.rows('items'), hasLength(1),
          reason: '同一 SKU 重复扫码应累加数量，而不是生成重复商品行');
      expect(second.id, first.id);
      expect(second.inputQty, 2);
      expect(second.baseQty, 2);
      expect(second.amount, closeTo(product.retailPrice * 2, 0.0001));
    });

    test('扫码选商品：扫描辅单位条码按换算率累加当前行数量', () {
      final model = ZxFormModel(definition: saleCreateDefinition);
      final product = zxDemoProducts.first;
      final first = model.addScannedProduct(
        product,
        scannedCode: product.barcode,
      );
      model.updateRow('items', first.id, (r) {
        r.inputUnit = '箱';
        r.inputQty = 1;
      });
      final boxUnit = product.units.firstWhere((u) => u.name == '箱');

      model.addScannedProduct(product, scannedCode: boxUnit.barcode);
      final updated = model.rowById('items', first.id)!;
      expect(updated.inputUnit, '箱');
      expect(updated.inputQty, 2);
      expect(updated.baseQty, 12);
    });

    test('客户切换只重定价未手填行', () {
      final model = ZxFormModel(definition: saleCreateDefinition);
      final row = model.addProduct(zxDemoProducts.first);
      expect(row.priceType, 'RETAIL');
      model.setValue('customerName', '兴盛超市');
      expect(model.rowById('items', row.id)!.priceType, 'WHOLESALE');
      model.updateRow('items', row.id, (r) {
        r.priceManual = true;
        r.unitPrice = 99;
      });
      model.setValue('customerName', '便民小店');
      expect(model.rowById('items', row.id)!.unitPrice, 99);
    });

    test('库存盘点 CHECK 隐藏明细，ADJUST 显示明细', () {
      final model = ZxFormModel(definition: inventoryAdjustDefinition);
      expect(model.isVisible('items'), isFalse);
      expect(model.isVisible('reason'), isFalse);
      model.setValue('adjustMode', 'ADJUST');
      expect(model.isVisible('items'), isTrue);
      expect(model.isVisible('reason'), isTrue);
    });

    test('校验：规则错误 + 字段必填', () {
      final model = ZxFormModel(definition: saleCreateDefinition);
      final result = model.validate();
      expect(result.valid, isFalse);
      expect(result.errors['items'], isNotEmpty);
      model.setValue('customerName', '张先生');
      model.addProduct(zxDemoProducts.first);
      final again = model.validate();
      expect(again.valid, isTrue, reason: again.errors.toString());
    });

    test('草稿保存与恢复快照', () {
      final model = ZxFormModel(definition: saleCreateDefinition);
      model.setValue('customerName', '张先生');
      model.addProduct(zxDemoProducts.first);
      final saved = zxLocalDocs.save(
        formKey: saleCreateDefinition.formKey,
        clientId: model.localId,
        values: model.snapshotValues(),
        rows: model.rows('items'),
        title: '张先生',
      );
      final restoredDoc =
          zxLocalDocs.get(saleCreateDefinition.formKey, saved.clientId);
      expect(restoredDoc, isNotNull);
      final restored = ZxFormModel(
        definition: saleCreateDefinition,
        localId: restoredDoc!.clientId,
        values: Map<String, dynamic>.from(restoredDoc.values)
          ..['items'] = restoredDoc.rows.map((r) => r.copy()).toList(),
      );
      expect(restored.value('customerName'), '张先生');
      expect(restored.itemCount, 1);
    });
  });

  group('表单页渲染结构', () {
    testWidgets('销售开单页面字段顺序与按钮文案', (tester) async {
      _setTestView(tester);
      await tester.pumpWidget(
        const MaterialApp(home: ZxFormView(formKey: 'sale.create')),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('销售开单'), findsWidgets);
      expect(find.text('客户与单据'), findsOneWidget);
      expect(find.text('客户'), findsWidgets);
      expect(find.text('请选择客户'), findsOneWidget);
      expect(find.text('商品明细'), findsWidgets);
      expect(find.text('金额汇总'), findsOneWidget);
      expect(find.text('保存'), findsOneWidget);
      expect(find.text('转销售单'), findsOneWidget);
    });

    testWidgets('收银台展示收款方式 chips 与确认收款按钮', (tester) async {
      _setTestView(tester);
      await tester.pumpWidget(
        const MaterialApp(home: ZxFormView(formKey: 'finance.receipt')),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('收款单'), findsWidgets);
      for (final label in ['现金', '银行转账', '微信', '支付宝']) {
        expect(find.text(label), findsWidgets);
      }
      expect(find.text('确认收款'), findsOneWidget);
    });

    testWidgets('切换盘点/调整模式改变明细可见性', (tester) async {
      _setTestView(tester);
      await tester.pumpWidget(
        const MaterialApp(home: ZxFormView(formKey: 'inventory.adjust')),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('商品明细'), findsNothing);
      await tester.tap(find.text('库存调整'));
      await tester.pumpAndSettle();
      expect(find.text('商品明细'), findsWidgets);
      expect(find.text('添加商品'), findsOneWidget);
    });
  });

  group('全局小数位自适应', () {
    test('金额/数量/可编辑值自动去尾零，保留最多 6 位', () {
      expect(zxFormatMoney(1050), '1050');
      expect(zxFormatMoney(12.5), '12.5');
      expect(zxFormatMoney(3.75), '3.75');
      expect(zxFormatMoney(0.30000000000000004), '0.3');
      expect(zxFormatQty(120.0), '120');
      expect(zxFormatQty(1.25), '1.25');
      expect(zxFormatEditable(5.0), '5');
      expect(zxFormatEditable(5.50), '5.5');
      expect(zxFormatAdaptive(-0.0), '0');
      expect(zxFormatAdaptive(1.2345678), '1.234568');
    });

    test('全局业务设置固定位数 / auto 立即生效', () {
      addTearDown(ZxBusinessSettings.resetForTest);
      ZxBusinessSettings.applyValues(<String, dynamic>{
        'price_decimal_places': '2',
        'quantity_decimal_places': '0',
      });
      expect(zxFormatMoney(12.3), '12.30');
      expect(zxFormatQty(2), '2');

      ZxBusinessSettings.applyValues(<String, dynamic>{
        'price_decimal_places': '0',
        'quantity_decimal_places': '2',
      });
      expect(zxFormatMoney(12.3), '12');
      expect(zxFormatQty(2), '2.00');

      ZxBusinessSettings.applyValues(<String, dynamic>{
        'price_decimal_places': 'auto',
        'quantity_decimal_places': 'auto',
      });
      expect(zxFormatMoney(12.3), '12.3');
      expect(zxFormatQty(2.5), '2.5');
    });
  });
}
