/// ZXForm Engine — Schema DSL v1
///
/// 这是服务端下发给移动端渲染器的唯一契约。设计要点（对应 v2.0 方案评审补齐项）：
///  1. 骨架五区块固定（表头/明细/汇总/确认/状态），字段级可配置——模板 = 骨架结构 + 字段配置
///  2. 字段携带语义标注（semantic），AI 填入无需额外意图映射层
///  3. 联动/校验/状态迁移全部声明式，AST 白名单求值，不做图灵完备脚本
///  4. 每条迁移显式五要素（前置/目标/触发者/守卫/门禁）——非法迁移事前封死
///  5. 租户字段级覆盖由服务端合并后下发，客户端只消费最终模型
///
/// Dart 2.17 兼容写法（Flutter 3.0.0）。

/// 字段控件类型——对应移动端原生模板集。
enum ZxFieldType {
  text('text'),
  textarea('textarea'),
  number('number'),
  select('select'),
  date('date'),
  scan('scan'),
  lineItems('lineItems'),
  signature('signature'),
  amountPad('amountPad'),
  amount('amount'),
  checkbox('checkbox'),
  hidden('hidden');

  final String wire;
  const ZxFieldType(this.wire);

  static ZxFieldType fromWire(String? v) {
    if (v == null) return ZxFieldType.text;
    return ZxFieldType.values.firstWhere(
      (e) => e.wire == v,
      orElse: () => ZxFieldType.text,
    );
  }
}

/// 骨架固定区块——所有单据共用这五个区块，租户不可改结构。
enum ZxBlockKey {
  header('header'),
  items('items'),
  summary('summary'),
  confirm('confirm'),
  status('status');

  final String wire;
  const ZxBlockKey(this.wire);

  static ZxBlockKey fromWire(String? v) {
    if (v == null) return ZxBlockKey.header;
    return ZxBlockKey.values.firstWhere(
      (e) => e.wire == v,
      orElse: () => ZxBlockKey.header,
    );
  }
}

/// 门禁分级：L1 自动留痕 / L2 确认卡 / L3 强确认。
enum ZxGateLevel {
  l1('L1'),
  l2('L2'),
  l3('L3');

  final String wire;
  const ZxGateLevel(this.wire);

  static ZxGateLevel fromWire(String? v) {
    if (v == null) return ZxGateLevel.l1;
    return ZxGateLevel.values.firstWhere(
      (e) => e.wire == v,
      orElse: () => ZxGateLevel.l1,
    );
  }

  bool get needsConfirm => this != ZxGateLevel.l1;
  bool get needsStrongConfirm => this == ZxGateLevel.l3;
}

/// 迁移触发者——AI 只能走声明了 ai 的迁移，其余通道不存在。
enum ZxActor {
  human('human'),
  ai('ai'),
  system('system'),
  event('event');

  final String wire;
  const ZxActor(this.wire);

  static ZxActor fromWire(String? v) {
    if (v == null) return ZxActor.human;
    return ZxActor.values.firstWhere(
      (e) => e.wire == v,
      orElse: () => ZxActor.human,
    );
  }
}

/// 联动规则类型。
enum ZxLinkageType {
  visibility('visibility'), // 条件显隐
  required('required'),     // 条件必填
  compute('compute'),       // 计算赋值（金额/小计）
  defaultValue('defaultValue');

  final String wire;
  const ZxLinkageType(this.wire);

  static ZxLinkageType fromWire(String? v) {
    if (v == null) return ZxLinkageType.compute;
    return ZxLinkageType.values.firstWhere(
      (e) => e.wire == v,
      orElse: () => ZxLinkageType.compute,
    );
  }
}

/// 下拉/单选选项。
class OptionSchema {
  final String value;
  final String label;
  final Map<String, dynamic>? extra; // 如价格方案、效期档位等附加数据

  const OptionSchema({
    required this.value,
    required this.label,
    this.extra,
  });

  factory OptionSchema.fromJson(Map<String, dynamic> j) {
    return OptionSchema(
      value: (j['value'] ?? '').toString(),
      label: (j['label'] ?? '').toString(),
      extra: j['extra'] is Map ? Map<String, dynamic>.from(j['extra']) : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'value': value,
        'label': label,
        if (extra != null) 'extra': extra,
      };
}

/// 单条校验规则（Standard Schema 风格，前端即时 + 后端同源复核）。
class ValidationRule {
  final String type; // required | min | max | pattern | enum | custom
  final dynamic value;
  final String message;

  const ValidationRule({
    required this.type,
    this.value,
    required this.message,
  });

  factory ValidationRule.fromJson(Map<String, dynamic> j) {
    return ValidationRule(
      type: (j['type'] ?? '').toString(),
      value: j['value'],
      message: (j['message'] ?? '校验未通过').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'type': type,
        if (value != null) 'value': value,
        'message': message,
      };
}

/// 字段语义标注——AI 填入的核心依据（替代 v1 的意图映射翻译层）。
class SemanticMeta {
  final String label;
  final List<String> aliases;   // 自然语言别名："兴盛超市" → customerId
  final String hint;            // 填写线索
  final String? source;         // 数据来源：api:customers / api:stock / user

  const SemanticMeta({
    required this.label,
    this.aliases = const [],
    required this.hint,
    this.source,
  });

  factory SemanticMeta.fromJson(Map<String, dynamic> j) {
    final rawAliases = j['aliases'];
    return SemanticMeta(
      label: (j['label'] ?? '').toString(),
      aliases: rawAliases is List
          ? rawAliases.map((e) => e.toString()).toList()
          : const [],
      hint: (j['hint'] ?? '').toString(),
      source: j['source']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'label': label,
        'aliases': aliases,
        'hint': hint,
        if (source != null) 'source': source,
      };
}

/// 字段定义——骨架里可变的部分（改字段只改配置，零开发）。
class FieldSchema {
  final String key;
  final String label;
  final ZxFieldType type;
  final bool required;
  final String? widget;          // 模板提示：customerPicker / barcodeScan / amountPad
  final String? placeholder;
  final dynamic defaultValue;
  final List<OptionSchema> options;
  final List<ValidationRule> validations;
  final SemanticMeta? semantic;
  final bool sensitive;          // 脱敏渲染 + 日志不落明文
  final String? permission;      // 字段级权限
  final int? maxLines;
  final String? unit;
  final String? block;           // 所属区块 key

  const FieldSchema({
    required this.key,
    required this.label,
    required this.type,
    this.required = false,
    this.widget,
    this.placeholder,
    this.defaultValue,
    this.options = const [],
    this.validations = const [],
    this.semantic,
    this.sensitive = false,
    this.permission,
    this.maxLines,
    this.unit,
    this.block,
  });

  factory FieldSchema.fromJson(Map<String, dynamic> j) {
    final opts = j['options'];
    final vals = j['validations'];
    return FieldSchema(
      key: (j['key'] ?? '').toString(),
      label: (j['label'] ?? '').toString(),
      type: ZxFieldType.fromWire(j['type']?.toString()),
      required: j['required'] == true,
      widget: j['widget']?.toString(),
      placeholder: j['placeholder']?.toString(),
      defaultValue: j['defaultValue'],
      options: opts is List
          ? opts
              .whereType<Map>()
              .map((e) => OptionSchema.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
      validations: vals is List
          ? vals
              .whereType<Map>()
              .map((e) => ValidationRule.fromJson(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
      semantic: j['semantic'] is Map
          ? SemanticMeta.fromJson(Map<String, dynamic>.from(j['semantic']))
          : null,
      sensitive: j['sensitive'] == true,
      permission: j['permission']?.toString(),
      maxLines: j['maxLines'] is int ? j['maxLines'] as int : null,
      unit: j['unit']?.toString(),
      block: j['block']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        'label': label,
        'type': type.wire,
        'required': required,
        if (widget != null) 'widget': widget,
        if (placeholder != null) 'placeholder': placeholder,
        if (defaultValue != null) 'defaultValue': defaultValue,
        if (options.isNotEmpty) 'options': options.map((e) => e.toJson()).toList(),
        if (validations.isNotEmpty)
          'validations': validations.map((e) => e.toJson()).toList(),
        if (semantic != null) 'semantic': semantic!.toJson(),
        if (sensitive) 'sensitive': true,
        if (permission != null) 'permission': permission,
        if (block != null) 'block': block,
      };
}

/// 区块定义——骨架结构层（租户不可改）。
class BlockSchema {
  final ZxBlockKey key;
  final String title;
  final String layout; // grid | table | form | confirm | status
  final int columns;
  final List<String> fieldKeys;
  final bool editable;

  const BlockSchema({
    required this.key,
    required this.title,
    required this.layout,
    this.columns = 2,
    this.fieldKeys = const [],
    this.editable = true,
  });

  factory BlockSchema.fromJson(Map<String, dynamic> j) {
    final fks = j['fieldKeys'];
    return BlockSchema(
      key: ZxBlockKey.fromWire(j['key']?.toString()),
      title: (j['title'] ?? '').toString(),
      layout: (j['layout'] ?? 'form').toString(),
      columns: j['columns'] is int ? j['columns'] as int : 2,
      fieldKeys: fks is List ? fks.map((e) => e.toString()).toList() : const [],
      editable: j['editable'] != false,
    );
  }

  Map<String, dynamic> toJson() => {
        'key': key.wire,
        'title': title,
        'layout': layout,
        'columns': columns,
        'fieldKeys': fieldKeys,
        'editable': editable,
      };
}

/// 联动规则——声明式，AST 白名单求值。
class LinkageRule {
  final String id;
  final ZxLinkageType type;
  final String target;
  final String expr;     // 白名单表达式
  final String explain;  // 给人看的解释（确认卡展示"为什么这么填"）
  final List<String> dependsOn;

  const LinkageRule({
    required this.id,
    required this.type,
    required this.target,
    required this.expr,
    required this.explain,
    this.dependsOn = const [],
  });

  factory LinkageRule.fromJson(Map<String, dynamic> j) {
    final dep = j['dependsOn'];
    return LinkageRule(
      id: (j['id'] ?? '').toString(),
      type: ZxLinkageType.fromWire(j['type']?.toString()),
      target: (j['target'] ?? '').toString(),
      expr: (j['expr'] ?? '').toString(),
      explain: (j['explain'] ?? '').toString(),
      dependsOn: dep is List ? dep.map((e) => e.toString()).toList() : const [],
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.wire,
        'target': target,
        'expr': expr,
        'explain': explain,
        'dependsOn': dependsOn,
      };
}

/// 状态迁移五要素——AI 动作 = 受控迁移。
class TransitionRule {
  final String id;
  final String label;
  final String from;
  final String to;
  final List<ZxActor> actors;
  final String guard;            // 守卫表达式，如 "validateAll && stockOk"
  final ZxGateLevel gate;
  final List<String> editableFields; // 确认卡人可改字段集

  const TransitionRule({
    required this.id,
    required this.label,
    required this.from,
    required this.to,
    required this.actors,
    required this.guard,
    required this.gate,
    this.editableFields = const [],
  });

  bool actorAllowed(ZxActor a) => actors.contains(a);

  factory TransitionRule.fromJson(Map<String, dynamic> j) {
    final acts = j['actors'];
    final edits = j['editableFields'];
    return TransitionRule(
      id: (j['id'] ?? '').toString(),
      label: (j['label'] ?? '').toString(),
      from: (j['from'] ?? '').toString(),
      to: (j['to'] ?? '').toString(),
      actors: acts is List
          ? acts.map((e) => ZxActor.fromWire(e?.toString())).toList()
          : const [],
      guard: (j['guard'] ?? 'true').toString(),
      gate: ZxGateLevel.fromWire(j['gate']?.toString()),
      editableFields: edits is List
          ? edits.map((e) => e.toString()).toList()
          : const [],
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'from': from,
        'to': to,
        'actors': actors.map((e) => e.wire).toList(),
        'guard': guard,
        'gate': gate.wire,
        'editableFields': editableFields,
      };
}

/// 打印字段映射——同一 Schema 派生小票/价签/A4。
class PrintMapping {
  final String template; // receipt58 / receipt80 / label / a4
  final Map<String, String> fieldMap;

  const PrintMapping({
    required this.template,
    required this.fieldMap,
  });

  factory PrintMapping.fromJson(Map<String, dynamic> j) {
    final fm = j['fieldMap'];
    return PrintMapping(
      template: (j['template'] ?? '').toString(),
      fieldMap: fm is Map
          ? fm.map((k, v) => MapEntry(k.toString(), v.toString()))
          : const {},
    );
  }

  Map<String, dynamic> toJson() => {
        'template': template,
        'fieldMap': fieldMap,
      };
}

/// 完整表单 Schema——服务端下发的最小契约单元。
class FormSchema {
  final String schemaId;
  final String formType;       // sales_order / purchase_order / ...
  final String version;
  final String title;
  final String skeleton;       // order / party / product
  final String statusField;
  final String initialState;
  final List<BlockSchema> blocks;
  final List<FieldSchema> fields;
  final List<LinkageRule> linkages;
  final List<TransitionRule> transitions;
  final List<PrintMapping> printMappings;
  final Map<String, dynamic> config; // 租户可配参数（效期阈值等）

  const FormSchema({
    required this.schemaId,
    required this.formType,
    required this.version,
    required this.title,
    required this.skeleton,
    required this.statusField,
    required this.initialState,
    required this.blocks,
    required this.fields,
    required this.linkages,
    required this.transitions,
    this.printMappings = const [],
    this.config = const {},
  });

  FieldSchema? field(String key) {
    for (var i = 0; i < fields.length; i++) {
      if (fields[i].key == key) return fields[i];
    }
    return null;
  }

  TransitionRule? transition(String id) {
    for (var i = 0; i < transitions.length; i++) {
      if (transitions[i].id == id) return transitions[i];
    }
    return null;
  }

  /// 找出从某状态出发、某触发者可用的迁移——AI 权限精确到"哪条路存在"。
  List<TransitionRule> availableTransitions(String state, ZxActor actor) {
    return transitions
        .where((t) => t.from == state && t.actorAllowed(actor))
        .toList();
  }

  factory FormSchema.fromJson(Map<String, dynamic> j) {
    List<T> parseList<T>(String key, T Function(Map<String, dynamic>) fn) {
      final raw = j[key];
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((e) => fn(Map<String, dynamic>.from(e)))
          .toList();
    }

    return FormSchema(
      schemaId: (j['schemaId'] ?? '').toString(),
      formType: (j['formType'] ?? '').toString(),
      version: (j['version'] ?? '1.0.0').toString(),
      title: (j['title'] ?? '').toString(),
      skeleton: (j['skeleton'] ?? 'order').toString(),
      statusField: (j['statusField'] ?? 'status').toString(),
      initialState: (j['initialState'] ?? 'draft').toString(),
      blocks: parseList('blocks', BlockSchema.fromJson),
      fields: parseList('fields', FieldSchema.fromJson),
      linkages: parseList('linkages', LinkageRule.fromJson),
      transitions: parseList('transitions', TransitionRule.fromJson),
      printMappings: parseList('printMappings', PrintMapping.fromJson),
      config: j['config'] is Map
          ? Map<String, dynamic>.from(j['config'])
          : const {},
    );
  }

  Map<String, dynamic> toJson() => {
        'schemaId': schemaId,
        'formType': formType,
        'version': version,
        'title': title,
        'skeleton': skeleton,
        'statusField': statusField,
        'initialState': initialState,
        'blocks': blocks.map((e) => e.toJson()).toList(),
        'fields': fields.map((e) => e.toJson()).toList(),
        'linkages': linkages.map((e) => e.toJson()).toList(),
        'transitions': transitions.map((e) => e.toJson()).toList(),
        'printMappings': printMappings.map((e) => e.toJson()).toList(),
        'config': config,
      };
}
