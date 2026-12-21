/// 销售开单 Schema（示例——服务端下发的模拟数据）
///
/// 这是 DSL 的完整可运行样例，证明 v2.0 评审里"DSL 从没给出结构样例"的缺口已补上。
/// 真实环境由字段库生成管线产出（v2.0 §2.2），客户端只消费这份最终模型。
///
/// Dart 2.17 兼容。

import '../core/schema.dart';

class SalesOrderSchema {
  static Map<String, dynamic> downstream() {
    return {
      'schemaId': 'sales_order_v1',
      'formType': 'sales_order',
      'version': '1.0.0',
      'title': '销售开单',
      'skeleton': 'order',
      'statusField': 'status',
      'initialState': 'draft',
      'config': {
        'expiryNoticeDays': 30,
        'expiryWarningDays': 15,
        'expiryCriticalDays': 7,
        'freshDefaultOff': true,
      },
      'blocks': [
        {
          'key': 'header',
          'title': '表头',
          'layout': 'grid',
          'columns': 2,
          'editable': true,
          'fieldKeys': [
            'customer',
            'customerType',
            'pricePlan',
            'warehouse',
            'orderDate',
          ],
        },
        {
          'key': 'items',
          'title': '商品明细',
          'layout': 'table',
          'columns': 1,
          'editable': true,
          'fieldKeys': ['items'],
        },
        {
          'key': 'summary',
          'title': '汇总',
          'layout': 'form',
          'columns': 2,
          'editable': false,
          'fieldKeys': ['totalQty', 'totalAmount', 'discount', 'freight', 'receivable'],
        },
        {
          'key': 'confirm',
          'title': '确认',
          'layout': 'form',
          'columns': 2,
          'editable': true,
          'fieldKeys': ['remark', 'signature'],
        },
        {
          'key': 'status',
          'title': '状态',
          'layout': 'status',
          'columns': 1,
          'editable': false,
          'fieldKeys': ['status'],
        },
      ],
      'fields': [
        {
          'key': 'customer',
          'label': '客户',
          'type': 'select',
          'required': true,
          'widget': 'customerPicker',
          'placeholder': '搜索或选择客户',
          'options': [
            {
              'value': 'C001',
              'label': '兴盛超市',
              'extra': {'type': 'wholesale', 'pricePlan': 'B'},
            },
            {
              'value': 'C002',
              'label': '便民小店',
              'extra': {'type': 'retail', 'pricePlan': 'A'},
            },
          ],
          'semantic': {
            'label': '客户',
            'aliases': ['客户', '买家', '发给谁', '兴盛', '超市'],
            'hint': '从客户库直查，不猜——批发身份与价格方案由此带出',
            'source': 'api:customers',
          },
        },
        {
          'key': 'customerType',
          'label': '客户类型',
          'type': 'select',
          'widget': 'readonly',
          'semantic': {
            'label': '客户类型',
            'aliases': ['批发', '零售', '身份'],
            'hint': '由客户带出：批发身份四件套之一',
          },
          'options': [
            {'value': 'wholesale', 'label': '批发'},
            {'value': 'retail', 'label': '零售'},
          ],
        },
        {
          'key': 'pricePlan',
          'label': '价格方案',
          'type': 'select',
          'widget': 'readonly',
          'semantic': {
            'label': '价格方案',
            'aliases': ['价格方案', '价表', '方案B'],
            'hint': '由客户绑定带出，取价链二级',
          },
          'options': [
            {'value': 'A', 'label': '方案A（零售价）'},
            {'value': 'B', 'label': '方案B（批发价）'},
          ],
        },
        {
          'key': 'warehouse',
          'label': '发货仓库',
          'type': 'select',
          'required': true,
          'semantic': {
            'label': '发货仓库',
            'aliases': ['仓库', '出库', '从哪发'],
            'hint': '库存直查按仓库过滤',
            'source': 'api:warehouses',
          },
          'options': [
            {'value': 'W01', 'label': '中心仓'},
            {'value': 'W02', 'label': '城南分仓'},
          ],
        },
        {
          'key': 'orderDate',
          'label': '开单日期',
          'type': 'date',
          'semantic': {
            'label': '开单日期',
            'aliases': ['日期', '今天', '什么时候'],
            'hint': '默认当天',
          },
        },
        {
          'key': 'items',
          'label': '商品明细',
          'type': 'lineItems',
          'required': true,
          'widget': 'barcodeScan',
          'semantic': {
            'label': '商品明细',
            'aliases': ['商品', '明细', '货', '可乐'],
            'hint': '连续扫码直接写入；取价链自动算价，效期三档标色',
            'source': 'api:products',
          },
          'validations': [
            {'type': 'min', 'value': 1, 'message': '至少需要一条商品明细'},
          ],
        },
        {
          'key': 'totalQty',
          'label': '数量合计',
          'type': 'number',
          'unit': '件',
        },
        {
          'key': 'totalAmount',
          'label': '金额合计',
          'type': 'amount',
          'unit': '元',
        },
        {
          'key': 'discount',
          'label': '优惠金额',
          'type': 'amount',
          'defaultValue': 0,
          'unit': '元',
        },
        {
          'key': 'freight',
          'label': '运费',
          'type': 'amount',
          'defaultValue': 0,
          'unit': '元',
        },
        {
          'key': 'receivable',
          'label': '应收应付',
          'type': 'amount',
          'unit': '元',
        },
        {
          'key': 'remark',
          'label': '备注',
          'type': 'textarea',
          'maxLines': 3,
          'semantic': {
            'label': '备注',
            'aliases': ['备注', '说明', '要求'],
            'hint': 'AI 批注在此沉淀为商户偏好',
          },
        },
        {
          'key': 'signature',
          'label': '客户签名',
          'type': 'signature',
        },
        {
          'key': 'status',
          'label': '单据状态',
          'type': 'hidden',
          'semantic': {
            'label': '单据状态',
            'aliases': ['状态'],
            'hint': '状态机轨道，AI 不可直接改写，只能走迁移',
          },
        },
      ],
      'linkages': [
        {
          'id': 'r_customer_type',
          'type': 'compute',
          'target': 'customerType',
          'expr': "coalesce(customerExtra.C001.type, 'wholesale')",
          'explain': '由客户带出身份',
          'dependsOn': [],
        },
        {
          'id': 'r_total_qty',
          'type': 'compute',
          'target': 'totalQty',
          'expr': "sum(\$items, 'qty')",
          'explain': '明细数量汇总',
          'dependsOn': [],
        },
        {
          'id': 'r_total_amount',
          'type': 'compute',
          'target': 'totalAmount',
          'expr': "sum(\$items, 'subtotal')",
          'explain': '明细金额汇总',
          'dependsOn': ['r_total_qty'],
        },
        {
          'id': 'r_receivable',
          'type': 'compute',
          'target': 'receivable',
          'expr': 'round(\$totalAmount + \$freight - \$discount, 2)',
          'explain': '应收 = 金额合计 + 运费 - 优惠',
          'dependsOn': ['r_total_amount'],
        },
        {
          'id': 'r_remark_visibility',
          'type': 'visibility',
          'target': 'remark',
          'expr': 'len(\$remark) > 0 || \$totalAmount > 1000',
          'explain': '大额或已有备注时显示备注区',
          'dependsOn': ['r_total_amount'],
        },
      ],
      'transitions': [
        {
          'id': 't_submit',
          'label': '提交待审',
          'from': 'draft',
          'to': 'pending',
          'actors': ['human', 'ai'],
          'guard': 'validateAll',
          'gate': 'L1',
          'editableFields': [],
        },
        {
          'id': 't_approve',
          'label': '审核通过',
          'from': 'pending',
          'to': 'approved',
          'actors': ['human'],
          'guard': 'stockOk && validateAll',
          'gate': 'L2',
          'editableFields': ['discount', 'freight', 'remark'],
        },
        {
          'id': 't_pick',
          'label': '拣货完成',
          'from': 'approved',
          'to': 'picked',
          'actors': ['ai', 'human'],
          'guard': 'stockOk',
          'gate': 'L2',
          'editableFields': [],
        },
        {
          'id': 't_ship',
          'label': '发货',
          'from': 'picked',
          'to': 'shipped',
          'actors': ['ai', 'human'],
          'guard': 'true',
          'gate': 'L2',
          'editableFields': [],
        },
        {
          'id': 't_cancel',
          'label': '作废',
          'from': 'approved',
          'to': 'cancelled',
          'actors': ['human'],
          'guard': 'true',
          'gate': 'L3',
          'editableFields': [],
        },
      ],
      'printMappings': [
        {
          'template': 'receipt80',
          'fieldMap': {
            'customer': '客户',
            'items': '商品明细',
            'totalAmount': '合计',
            'receivable': '应收',
          },
        },
      ],
    };
  }

  static FormSchema build() => FormSchema.fromJson(downstream());
}
