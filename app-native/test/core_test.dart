/// ZXForm Engine — 引擎内核单元测试
///
/// 覆盖核心不变量：
///  1. Schema DSL 解析（服务端下发 → FormSchema）
///  2. 表达式白名单求值（算术/逻辑/字段引用/函数/防注入）
///  3. 联动引擎（金额汇总 / 条件显隐 / 拓扑顺序）
///  4. fill-if-empty（AI 不覆盖人填字段）
///  5. 状态机五要素（非法迁移事前封死 / AI 分域）
///  6. 门禁分级（L1 自动 / L2 确认卡 / L3 强确认）
///  7. 取价链四级 / 效期三档
///  8. 校验引擎
///
/// Dart 2.17 兼容。

import 'package:flutter_test/flutter_test.dart';

import 'package:zxform_engine/src/core/schema.dart';
import 'package:zxform_engine/src/core/form_model.dart';
import 'package:zxform_engine/src/core/expression.dart';
import 'package:zxform_engine/src/core/linkage.dart';
import 'package:zxform_engine/src/core/validator.dart';
import 'package:zxform_engine/src/core/engine.dart';
import 'package:zxform_engine/src/data/sales_order_schema.dart';

void main() {
  group('1. Schema DSL 解析', () {
    test('服务端下发模型可解析为完整 FormSchema', () {
      final schema = SalesOrderSchema.build();
      expect(schema.schemaId, 'sales_order_v1');
      expect(schema.formType, 'sales_order');
      expect(schema.blocks.length, 5); // 骨架五区块固定
      expect(schema.fields.length, greaterThan(10));
      expect(schema.linkages.length, greaterThan(3));
      expect(schema.transitions.length, 5);
      expect(schema.printMappings.length, 1);
    });

    test('字段语义标注完整（AI 填入依据）', () {
      final schema = SalesOrderSchema.build();
      final customer = schema.field('customer');
      expect(customer, isNotNull);
      expect(customer!.semantic, isNotNull);
      expect(customer.semantic!.aliases, contains('兴盛'));
      expect(customer.semantic!.source, 'api:customers');
    });

    test('骨架五区块顺序固定', () {
      final schema = SalesOrderSchema.build();
      expect(schema.blocks.map((b) => b.key).toList(), [
        ZxBlockKey.header,
        ZxBlockKey.items,
        ZxBlockKey.summary,
        ZxBlockKey.confirm,
        ZxBlockKey.status,
      ]);
    });

    test('Schema round-trip：toJson → fromJson 不丢信息', () {
      final schema = SalesOrderSchema.build();
      final json = schema.toJson();
      final restored = FormSchema.fromJson(json);
      expect(restored.schemaId, schema.schemaId);
      expect(restored.fields.length, schema.fields.length);
      expect(restored.transitions.length, schema.transitions.length);
      expect(restored.field('customer')!.semantic!.hint,
          schema.field('customer')!.semantic!.hint);
    });
  });

  group('2. 表达式白名单求值', () {
    test('字段引用与算术', () {
      final ctx = {'qty': 20, 'price': 68.0};
      expect(ExprEvaluator.evalNum(r'$qty * $price', ctx), 1360.0);
      expect(ExprEvaluator.evalNum(r'$qty + 5', ctx), 25);
    });

    test('比较与逻辑', () {
      expect(ExprEvaluator.evalBool(r'20 > 10 && 5 < 8', {}), true);
      expect(ExprEvaluator.evalBool(r'20 < 10 || true', {}), true);
      expect(ExprEvaluator.evalBool(r'!false', {}), true);
      expect(ExprEvaluator.evalBool(r'$missing > 0', {}), false);
    });

    test('白名单函数 sum/count/len/round/coalesce', () {
      final items = [
        {'subtotal': 100.0},
        {'subtotal': 200.0},
        {'subtotal': 60.0},
      ];
      expect(ExprEvaluator.evalNum("sum(\$items, 'subtotal')", {'items': items}), 360.0);
      expect(ExprEvaluator.eval(r'count($items)', {'items': items}), 3);
      expect(ExprEvaluator.eval(r"len('hello')", {}), 5);
      expect(ExprEvaluator.eval(r'round(1.236, 2)', {}), 1.24);
      expect(ExprEvaluator.eval(r'coalesce($missing, 0)', {}), 0);
    });

    test('防注入：未知函数返回 null，不抛异常', () {
      expect(ExprEvaluator.eval("danger('rm -rf')", {}), isNull);
      expect(ExprEvaluator.eval('eval(1+1)', {}), isNull);
      // 非法表达式不崩溃
      expect(ExprEvaluator.eval('((((', {}), isNull);
    });

    test('提取 \$refs 用于依赖分析', () {
      final refs = LinkageEngine.extractRefs(r'sum($items, $qty) + $freight');
      expect(refs.contains('items'), true);
      expect(refs.contains('qty'), true);
      expect(refs.contains('freight'), true);
    });
  });

  group('3. 联动引擎', () {
    test('金额汇总联动：明细 → 数量合计/金额合计/应收', () {
      final engine = ZxFormEngine(SalesOrderSchema.build(), tenantId: 'T001');
      engine.model.field('items')?.setHuman([
        {'qty': 20, 'subtotal': 1360.0},
        {'qty': 5, 'subtotal': 340.0},
      ]);
      engine.model.field('freight')?.setHuman(12.0);
      engine.model.field('discount')?.setHuman(100.0);
      // 触发联动
      final linkage = LinkageEngine();
      linkage.run(engine.model);
      expect(engine.model.value('totalQty'), 25);
      expect(engine.model.value('totalAmount'), 1700.0);
      expect(engine.model.value('receivable'), 1612.0); // 1700+12-100
    });

    test('联动轨迹可解释（确认卡"为什么这么填"）', () {
      final engine = ZxFormEngine(SalesOrderSchema.build(), tenantId: 'T001');
      engine.model.field('items')?.setHuman([
        {'qty': 3, 'subtotal': 204.0},
      ]);
      final traces = LinkageEngine().run(engine.model);
      expect(traces.isNotEmpty, true);
      expect(traces.any((t) => t.explain.contains('数量汇总')), true);
    });

    test('计算字段夺回控制权：人填金额也被引擎重算覆盖', () {
      final engine = ZxFormEngine(SalesOrderSchema.build(), tenantId: 'T001');
      engine.model.field('items')?.setHuman([
        {'qty': 2, 'subtotal': 136.0},
      ]);
      engine.model.field('totalAmount')?.setHuman(99999); // 人乱填
      LinkageEngine().run(engine.model);
      expect(engine.model.value('totalAmount'), 136.0);
      expect(engine.model.field('totalAmount')!.source, ZxValueSource.computed);
    });
  });

  group('4. fill-if-empty 并发策略', () {
    test('AI 不覆盖人已填字段', () {
      final engine = ZxFormEngine(SalesOrderSchema.build(), tenantId: 'T001');
      // 人先填客户
      engine.fillHuman('customer', 'C002');
      // AI 想填另一个客户
      engine.fillAI({'customer': 'C001', 'warehouse': 'W01'});
      expect(engine.model.value('customer'), 'C002'); // 人值保留
      expect(engine.model.value('warehouse'), 'W01'); // 空字段 AI 填入
    });

    test('AI 填入返回实际写入字段数', () {
      final engine = ZxFormEngine(SalesOrderSchema.build(), tenantId: 'T001');
      engine.fillHuman('customer', 'C002');
      final written = engine.fillAI({
        'customer': 'C001',
        'warehouse': 'W01',
        'orderDate': '2026-12-18',
      });
      expect(written, 2); // customer 被人占用，只写 2 个
    });

    test('AI 填入字段被标记来源 ai', () {
      final engine = ZxFormEngine(SalesOrderSchema.build(), tenantId: 'T001');
      engine.fillAI({'warehouse': 'W01'});
      expect(engine.model.field('warehouse')!.source, ZxValueSource.ai);
    });
  });

  group('5. 状态机五要素', () {
    test('非法迁移事前封死：AI 无审核通道', () {
      final engine = ZxFormEngine(SalesOrderSchema.build(), tenantId: 'T001');
      // 先把状态推进到 pending
      engine.model.state = 'pending';
      final verdict = engine.stateMachine.canTransition(
        engine.model,
        transitionId: 't_approve',
        actor: ZxActor.ai,
      );
      expect(verdict.allowed, false); // t_approve actors 只有 human
      expect(verdict.reason, contains('无此迁移通道'));
    });

    test('前置状态不匹配被拒', () {
      final engine = ZxFormEngine(SalesOrderSchema.build(), tenantId: 'T001');
      final verdict = engine.stateMachine.canTransition(
        engine.model,
        transitionId: 't_approve',
        actor: ZxActor.human,
      );
      expect(verdict.allowed, false); // 当前 draft，t_approve 需 pending
      expect(verdict.reason, contains('前置'));
    });

    test('未注册迁移通道不存在', () {
      final engine = ZxFormEngine(SalesOrderSchema.build(), tenantId: 'T001');
      final verdict = engine.stateMachine.canTransition(
        engine.model,
        transitionId: 't_fake',
        actor: ZxActor.human,
      );
      expect(verdict.allowed, false);
      expect(verdict.reason, contains('通道不存在'));
    });

    test('守卫条件拦截：stockOk=false', () {
      final engine = ZxFormEngine(SalesOrderSchema.build(), tenantId: 'T001');
      engine.model.state = 'pending';
      final verdict = engine.stateMachine.canTransition(
        engine.model,
        transitionId: 't_approve',
        actor: ZxActor.human,
        guardCtx: {'_stockOk': false},
      );
      expect(verdict.allowed, false);
      expect(verdict.reason, contains('守卫未通过'));
    });

    test('状态×操作矩阵收编单据规则', () {
      final engine = ZxFormEngine(SalesOrderSchema.build(), tenantId: 'T001');
      final sm = engine.stateMachine;
      expect(sm.operationAllowed('draft', 'delete'), true);
      expect(sm.operationAllowed('pending', 'cancel'), true);
      expect(sm.operationAllowed('cancelled', 'delete'), false); // 已作废仅可删？此处按矩阵：作废不可再作废
      expect(sm.operationAllowed('picked', 'edit'), false);
    });

    test('AI 可用路径清单：清单外无通道', () {
      final engine = ZxFormEngine(SalesOrderSchema.build(), tenantId: 'T001');
      // draft 状态下 AI 只能提交
      final paths = engine.aiAvailablePaths();
      expect(paths.length, 1);
      expect(paths.first.id, 't_submit');
    });
  });

  group('6. 门禁分级', () {
    test('L1 自动执行：提交直接通过', () {
      final engine = ZxFormEngine(SalesOrderSchema.build(), tenantId: 'T001');
      // 准备数据
      _prepareOrder(engine);
      final intent = ActionIntent(
        transitionId: 't_submit',
        actorName: 'AI收银助理',
        actor: ZxActor.ai,
        reason: '测试提交',
      );
      final result = engine.execute(
        intent,
        guardCtx: {'_allValid': true, '_stockOk': true},
      );
      expect(result.status, 'executed');
      expect(result.gate, ZxGateLevel.l1);
      expect(engine.model.state, 'pending');
    });

    test('L2 出确认卡：AI 触发 L2 动作不自动执行', () {
      final engine = ZxFormEngine(SalesOrderSchema.build(), tenantId: 'T001');
      _prepareOrder(engine);
      engine.model.state = 'approved'; // 拣货前置状态
      // t_pick：actors 含 ai，gate=L2——AI 可走但需确认卡
      final intent = ActionIntent(
        transitionId: 't_pick',
        actorName: 'AI拣货助理',
        actor: ZxActor.ai,
        reason: '测试 AI 触发拣货',
      );
      final result = engine.execute(
        intent,
        guardCtx: {'_allValid': true, '_stockOk': true},
      );
      expect(result.status, 'need_confirm');
      expect(result.gate, ZxGateLevel.l2);
      expect(engine.model.state, 'approved'); // 未放行，状态不变
    });

    test('确认卡放行后执行', () {
      final engine = ZxFormEngine(SalesOrderSchema.build(), tenantId: 'T001');
      _prepareOrder(engine);
      engine.model.state = 'pending';
      final intent = ActionIntent(
        transitionId: 't_approve',
        actorName: '老板',
        actor: ZxActor.human,
        reason: '确认放行',
      );
      final result = engine.approveAndExecute(
        intent,
        guardCtx: {'_allValid': true, '_stockOk': true},
      );
      expect(result.status, 'executed');
      expect(engine.model.state, 'approved');
      expect(engine.stateMachine.audit.length, 1);
      expect(engine.stateMachine.audit.first.approved, true);
    });

    test('L3 强确认：作废需 L3 门禁', () {
      final schema = SalesOrderSchema.build();
      final cancelRule = schema.transition('t_cancel');
      expect(cancelRule, isNotNull);
      expect(cancelRule!.gate, ZxGateLevel.l3);
      expect(cancelRule.actorAllowed(ZxActor.ai), false);
    });
  });

  group('7. 取价链四级 / 效期三档', () {
    test('取价链：客户专属价优先', () {
      final chain = PriceChain(
        customerId: 'C001',
        productId: 'P001',
        customerExtraPrices: {'P001': 60.0},
        pricePlanPrices: {'B:P001': 65.0},
        basePrice: 70.0,
        defaultPrice: 75.0,
      );
      final r = chain.resolve();
      expect(r['price'], 60.0);
      expect(r['level'], '客户专属价');
    });

    test('取价链：无专属价走价格方案', () {
      final chain = PriceChain(
        customerId: 'C001',
        productId: 'P001',
        customerPricePlanId: 'B',
        pricePlanPrices: {'B:P001': 65.0},
        basePrice: 70.0,
        defaultPrice: 75.0,
      );
      final r = chain.resolve();
      expect(r['price'], 65.0);
      expect(r['level'], contains('价格方案'));
    });

    test('取价链：四级兜底', () {
      final chain = PriceChain(
        customerId: 'C999',
        productId: 'P999',
        basePrice: 0,
        defaultPrice: 75.0,
      );
      final r = chain.resolve();
      expect(r['price'], 75.0);
      expect(r['level'], '默认价');
    });

    test('效期三档标色 + 生鲜默认关', () {
      expect(ExpiryRules.level(fresh: true, enabled: false, daysRemaining: 3), 'disabled');
      expect(ExpiryRules.level(fresh: false, enabled: true, daysRemaining: 5), 'critical');
      expect(ExpiryRules.level(fresh: false, enabled: true, daysRemaining: 12), 'warning');
      expect(ExpiryRules.level(fresh: false, enabled: true, daysRemaining: 25), 'notice');
      expect(ExpiryRules.level(fresh: false, enabled: true, daysRemaining: 90), 'normal');
    });
  });

  group('8. 校验引擎', () {
    test('必填校验拦截空字段', () {
      final engine = ZxFormEngine(SalesOrderSchema.build(), tenantId: 'T001');
      final result = engine.validate();
      expect(result.ok, false);
      expect(result.errors.any((e) => e.key == 'customer'), true);
      expect(result.errors.any((e) => e.key == 'warehouse'), true);
    });

    test('必填齐备 + 明细非空 → 校验通过', () {
      final engine = ZxFormEngine(SalesOrderSchema.build(), tenantId: 'T001');
      _prepareOrder(engine);
      final result = engine.validate();
      expect(result.ok, true);
    });

    test('校验结果写回模型供渲染层显示', () {
      final engine = ZxFormEngine(SalesOrderSchema.build(), tenantId: 'T001');
      engine.validate();
      expect(engine.model.field('customer')!.error, isNotNull);
    });
  });

  group('9. 快照与审计', () {
    test('提交快照冻结 schema 版本', () {
      final engine = ZxFormEngine(SalesOrderSchema.build(), tenantId: 'T001');
      _prepareOrder(engine);
      final snap = engine.createSnapshot();
      expect(snap['schema']['version'], '1.0.0');
      expect(snap['values']['_meta']['version'], '1.0.0');
      expect(snap['snappedAt'], isNotNull);
    });

    test('审计记录含五要素留痕', () {
      final engine = ZxFormEngine(SalesOrderSchema.build(), tenantId: 'T001');
      _prepareOrder(engine);
      engine.execute(
        ActionIntent(
          transitionId: 't_submit',
          actorName: 'AI助理',
          actor: ZxActor.ai,
          reason: '测试',
        ),
        guardCtx: {'_allValid': true, '_stockOk': true},
      );
      final audit = engine.stateMachine.audit.first;
      expect(audit.from, 'draft');
      expect(audit.to, 'pending');
      expect(audit.actor, contains('ai'));
      expect(audit.gate, ZxGateLevel.l1);
      expect(audit.basis, contains('守卫通过'));
    });
  });
}

/// 准备一张完整可提交的销售单。
void _prepareOrder(ZxFormEngine engine) {
  engine.fillHuman('customer', 'C001');
  engine.fillHuman('warehouse', 'W01');
  engine.model.field('items')?.setHuman([
    {
      'product': '可口可乐 330ml×24',
      'qty': 20,
      'price': 68.0,
      'subtotal': 1360.0,
      'priceLevel': '价格方案B',
      'expiry': 'notice',
    },
  ]);
  LinkageEngine().run(engine.model);
}
