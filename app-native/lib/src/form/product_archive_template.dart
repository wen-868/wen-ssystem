/// 商品档案模板 product.archive（对齐 H5 `pages/products/product-detail.vue` 真源）
/// 字段 key/标签/分区顺序逐字对齐 H5 预览页：基本信息 / 单位信息 / 价格信息 /
/// 库存信息 / 销售渠道 / 扩展信息 / 标签与标记。

import 'form_definition.dart';

final ZxFormDefinition productArchiveDefinition = ZxFormDefinition(
  formKey: 'product.archive',
  version: 1,
  title: '商品档案',
  plugins: const ['unitChain', 'scan'],
  sections: const [
    ZxSectionDef(
      key: 'basic',
      title: '基本信息',
      widget: {
        'layout': 'basic',
        'stackKeys': ['spuName', 'brandName', 'categoryName'],
      },
      fields: [
        ZxFieldDef(key: 'spuId', label: 'SPU ID', type: ZxFieldType.readonly, hidden: true),
        ZxFieldDef(key: 'skuId', label: 'SKU ID', type: ZxFieldType.readonly, hidden: true),
        ZxFieldDef(key: 'spuCode', label: 'SPU 编码', type: ZxFieldType.readonly, hidden: true),
        ZxFieldDef(key: 'skuCode', label: 'SKU 编码', type: ZxFieldType.text, hidden: true),
        ZxFieldDef(key: 'categoryId', label: '分类 ID', type: ZxFieldType.readonly, hidden: true),
        ZxFieldDef(key: 'skuStatus', label: 'SKU 状态值', type: ZxFieldType.readonly, hidden: true),
        ZxFieldDef(
          key: 'mainImage',
          label: '主图',
          type: ZxFieldType.image,
          widget: {'initial': '商', 'action': 'image-action'},
        ),
        ZxFieldDef(
          key: 'spuName',
          label: '商品名称',
          type: ZxFieldType.text,
          required: true,
          placeholder: '请输入商品名称',
        ),
        ZxFieldDef(
          key: 'brandName',
          label: '商品品牌',
          type: ZxFieldType.selectCustom,
          placeholder: '请选择',
          widget: {'library': 'brands'},
        ),
        ZxFieldDef(
          key: 'categoryName',
          label: '商品分类',
          type: ZxFieldType.selectCustom,
          placeholder: '请选择',
          widget: {'library': 'categories', 'picker': true},
        ),
        ZxFieldDef(
          key: 'specs',
          label: '规格/净含量',
          type: ZxFieldType.selectCustom,
          placeholder: '请选择',
          widget: {'library': 'specs'},
        ),
        ZxFieldDef(
          key: 'mainUnit',
          label: '主单位',
          type: ZxFieldType.selectCustom,
          placeholder: '请选择',
          widget: {'library': 'units'},
        ),
        ZxFieldDef(
          key: 'barcode',
          label: '商品条码',
          type: ZxFieldType.scanInput,
          widget: {'scanType': 'base'},
        ),
        ZxFieldDef(
          key: 'origin',
          label: '产地',
          type: ZxFieldType.selectCustom,
          placeholder: '请选择',
          widget: {'library': 'origins'},
        ),
        ZxFieldDef(
          key: 'alcoholContent',
          label: '酒精度',
          type: ZxFieldType.text,
          placeholder: '%vol，非酒类可不填',
          widget: {'suffix': '%vol'},
        ),
        ZxFieldDef(
          key: 'status',
          label: '状态',
          type: ZxFieldType.chips,
          defaultValue: 'ON_SALE',
          widget: {
            'options': [
              {'label': '上架', 'value': 'ON_SALE'},
              {'label': '下架', 'value': 'OFF_SALE'},
            ],
            'labelText': '状态',
          },
        ),
      ],
    ),
    ZxSectionDef(
      key: 'units',
      title: '单位信息',
      fields: [
        ZxFieldDef(key: 'units', label: '单位', type: ZxFieldType.unitChain, widget: {'rich': true}),
      ],
    ),
    ZxSectionDef(
      key: 'prices',
      title: '价格信息',
      fields: [
        ZxFieldDef(key: 'retailPrice', label: '零售价', type: ZxFieldType.amount, hidden: true, defaultValue: 0),
        ZxFieldDef(key: 'wholesalePrice', label: '批发价', type: ZxFieldType.amount, hidden: true, defaultValue: 0),
        ZxFieldDef(key: 'costPrice', label: '成本价', type: ZxFieldType.amount, hidden: true, defaultValue: 0),
        ZxFieldDef(key: 'miniappPrice', label: '小程序价', type: ZxFieldType.amount, hidden: true, defaultValue: 0),
        ZxFieldDef(key: 'storePrice', label: '门店价', type: ZxFieldType.amount, hidden: true, defaultValue: 0),
        ZxFieldDef(key: 'priceMatrix', label: '价格', type: ZxFieldType.priceMatrix, widget: {'rows': 'systemPriceTypes'}),
        ZxFieldDef(
          key: 'margin',
          label: '零售毛利 / 毛利率',
          type: ZxFieldType.derived,
          widget: {'display': 'margin'},
        ),
      ],
    ),
    ZxSectionDef(
      key: 'stock',
      title: '库存信息',
      widget: {'badge': 'stockBreakdown'},
      fields: [
        ZxFieldDef(
          key: 'availableQty',
          label: '当前库存',
          type: ZxFieldType.derived,
          widget: {'display': 'stockBreakdown', 'badge': true},
        ),
        ZxFieldDef(key: 'warningThreshold', label: '预警阈值', type: ZxFieldType.number, defaultValue: 0),
        ZxFieldDef(
          key: 'stockAmount',
          label: '按成本价计算的库存金额',
          type: ZxFieldType.derived,
          widget: {'display': 'stockAmount'},
        ),
      ],
    ),
    ZxSectionDef(
      key: 'channels',
      title: '销售渠道',
      fields: [
        ZxFieldDef(key: 'saleChannels', label: '销售渠道', type: ZxFieldType.chips, widget: {
          'options': [
            {'label': '门店零售', 'value': 'STORE_RETAIL'},
            {'label': '门店批发', 'value': 'STORE_WHOLESALE'},
            {'label': '小程序零售', 'value': 'MINIAPP_RETAIL'},
            {'label': '小程序批发', 'value': 'MINIAPP_WHOLESALE'},
            {'label': '京东秒送', 'value': 'jd'},
            {'label': '美团', 'value': 'mt'},
            {'label': '饿了么', 'value': 'ele'},
          ],
        }),
      ],
    ),
    ZxSectionDef(
      key: 'extended',
      title: '扩展信息',
      fields: [
        ZxFieldDef(key: 'enabled', label: '商品启用', type: ZxFieldType.toggle, defaultValue: true, hint: '停用后开单/采购选不到该商品，历史单据不受影响'),
        ZxFieldDef(key: 'traceEnabled', label: '启用追溯码', type: ZxFieldType.toggle, defaultValue: false, hint: '开单时需扫码录入追溯信息'),
        ZxFieldDef(key: 'shelfLifeOn', label: '保质期', type: ZxFieldType.toggle, defaultValue: true, hint: '开单时需录入生产日期与保质期'),
        ZxFieldDef(key: 'batchOn', label: '批次', type: ZxFieldType.toggle, defaultValue: false, hint: '开单时需选择商品批次'),
        ZxFieldDef(key: 'onSale', label: '上架销售', type: ZxFieldType.toggle, widget: {'display': 'status'}, hint: '关闭后开单时不再显示'),
        ZxFieldDef(key: 'createdAt', label: '创建时间', type: ZxFieldType.derived, widget: {'display': 'createdAt'}),
        ZxFieldDef(key: 'updatedAt', label: '更新时间', type: ZxFieldType.derived, widget: {'display': 'updatedAt'}),
      ],
    ),
    ZxSectionDef(
      key: 'tags',
      title: '标签与标记',
      fields: [
        ZxFieldDef(key: 'marketingTags', label: '商品标签', type: ZxFieldType.tags),
        ZxFieldDef(key: 'isRecommend', label: '推荐', type: ZxFieldType.toggle, hidden: true, defaultValue: false),
        ZxFieldDef(key: 'isNew', label: '商品标记', type: ZxFieldType.chips, widget: {
          'marks': true,
          'labelText': '商品标记',
          'options': [
            {'label': '新品', 'value': 'isNew'},
            {'label': '推荐', 'value': 'isRecommend'},
          ],
        }),
      ],
    ),
  ],
  rules: const [
    ZxRule(id: 'rule-spu-name-required', when: "spuName === ''", effect: ZxRuleEffect.error, target: 'spuName', message: '商品名称不能为空'),
    ZxRule(id: 'rule-retail-negative', when: 'retailPrice < 0', effect: ZxRuleEffect.error, target: 'retailPrice', message: '零售价不能为负'),
  ],
);
