/// ZXForm Engine — 运行时表单模型
///
/// FormModel 是引擎内核与渲染层之间的唯一数据契约：
///  - 字段值、校验态、显隐态、来源（human/ai/default）集中管理
///  - fill-if-empty：AI 只填空字段，不覆盖人已填（并发协核心策略）
///  - 快照：提交时冻结字段配置版本，历史单据永远按当时样子渲染
///
/// Dart 2.17 兼容。

import 'schema.dart';

/// 字段值来源——决定 fill-if-empty 行为。
enum ZxValueSource {
  unset('unset'),
  defaulted('defaulted'),
  human('human'),
  ai('ai'),
  computed('computed');

  final String wire;
  const ZxValueSource(this.wire);

  static ZxValueSource fromWire(String? v) {
    if (v == null) return ZxValueSource.unset;
    return ZxValueSource.values.firstWhere(
      (e) => e.wire == v,
      orElse: () => ZxValueSource.unset,
    );
  }
}

/// 单个字段的运行时状态。
class FieldModel {
  final String key;
  final FieldSchema schema;
  dynamic _value;
  ZxValueSource _source;
  bool _visible;
  bool _required;
  String? _error;
  bool _dirty;

  FieldModel({
    required this.key,
    required this.schema,
    dynamic value,
    ZxValueSource source = ZxValueSource.unset,
    bool visible = true,
    bool required = false,
  })  : _value = value,
        _source = source,
        _visible = visible,
        _required = required,
        _error = null,
        _dirty = false;

  dynamic get value => _value;
  ZxValueSource get source => _source;
  bool get visible => _visible;
  bool get required => _required;
  String? get error => _error;
  bool get dirty => _dirty;

  /// 该字段是否已被人填过——AI 不可覆盖。
  bool get isHumanFilled =>
      _source == ZxValueSource.human && _value != null && _value != '';

  bool get isEmpty => _value == null || _value == '';

  set error(String? e) => _error = e;

  /// 人工写入：最高优先级，标记 human。
  void setHuman(dynamic v) {
    _value = v;
    _source = ZxValueSource.human;
    _dirty = true;
    _error = null;
  }

  /// AI 写入：可被人工覆盖，标记 ai。
  void setAI(dynamic v) {
    _value = v;
    _source = ZxValueSource.ai;
    _dirty = true;
    _error = null;
  }

  /// 引擎计算写入：用于金额/小计，标记 computed。
  void setComputed(dynamic v) {
    _value = v;
    _source = ZxValueSource.computed;
    _error = null;
  }

  /// fill-if-empty 核心：仅当字段为空且非人工占用时写入。
  bool fillIfEmpty(dynamic v, {ZxValueSource source = ZxValueSource.ai}) {
    if (isHumanFilled) return false;
    if (!isEmpty && _source == ZxValueSource.computed) return false;
    if (!isEmpty) return false;
    _value = v;
    _source = source;
    _error = null;
    return true;
  }

  void setVisible(bool v) => _visible = v;
  void setRequired(bool v) => _required = v;

  /// 导出为可提交的数据（只导可见且非隐藏字段）。
  Map<String, dynamic> toValueMap() => {key: _value};

  FieldModel copy() => FieldModel(
        key: key,
        schema: schema,
        value: _value,
        source: _source,
        visible: _visible,
        required: _required,
      );
}

/// 表单运行时模型——引擎操作的核心对象。
class FormModel {
  final FormSchema schema;
  final Map<String, FieldModel> _fields = {};
  String _state;
  final String tenantId;
  final String? formVersionSnapshot; // 提交时冻结的 schema 版本

  FormModel({
    required this.schema,
    required this.tenantId,
    String? state,
    this.formVersionSnapshot,
  }) : _state = state ?? schema.initialState {
    _initFields();
  }

  String get state => _state;
  set state(String s) => _state = s;

  Map<String, FieldModel> get fields => Map.unmodifiable(_fields);

  FieldModel? field(String key) => _fields[key];

  dynamic value(String key) => _fields[key]?._value;

  void _initFields() {
    for (var i = 0; i < schema.fields.length; i++) {
      final f = schema.fields[i];
      _fields[f.key] = FieldModel(
        key: f.key,
        schema: f,
        value: f.defaultValue,
        source: f.defaultValue != null
            ? ZxValueSource.defaulted
            : ZxValueSource.unset,
        required: f.required,
      );
    }
  }

  /// 人工填单入口（UI 层调用）。
  void setHuman(String key, dynamic v) {
    _fields[key]?.setHuman(v);
  }

  /// AI 填入入口——fill-if-empty，绝不覆盖人填字段。
  /// 返回实际写入的字段数（用于汇报"AI 填了几个字段"）。
  int fillFromAI(Map<String, dynamic> values) {
    var written = 0;
    values.forEach((key, v) {
      final f = _fields[key];
      if (f != null && f.fillIfEmpty(v)) written++;
    });
    return written;
  }

  /// AI 强写（仅用于受约束解码后经门禁放行的动作，谨慎使用）。
  int forceAI(Map<String, dynamic> values) {
    var written = 0;
    values.forEach((key, v) {
      final f = _fields[key];
      if (f != null && !f.isHumanFilled) {
        f.setAI(v);
        written++;
      }
    });
    return written;
  }

  /// 构造表达式求值上下文——字段 key → 值。
  Map<String, dynamic> toEvalContext() {
    final ctx = <String, dynamic>{};
    _fields.forEach((key, f) {
      ctx[key] = f._value;
    });
    ctx['status'] = _state;
    return ctx;
  }

  /// 导出业务数据（提交给后端复核）。
  Map<String, dynamic> toPayload() {
    final payload = <String, dynamic>{};
    _fields.forEach((key, f) {
      if (f._visible && f.schema.type != ZxFieldType.hidden) {
        payload[key] = f._value;
      }
    });
    payload[schema.statusField] = _state;
    payload['_meta'] = {
      'schemaId': schema.schemaId,
      'version': formVersionSnapshot ?? schema.version,
      'tenantId': tenantId,
    };
    return payload;
  }

  /// 快照：当前模型的结构化副本，历史单据按此渲染。
  Map<String, dynamic> snapshot() => {
        'schema': schema.toJson(),
        'values': toPayload(),
        'state': _state,
        'snappedAt': DateTime.now().toIso8601String(),
      };

  /// 重置所有校验错误。
  void clearErrors() {
    _fields.forEach((key, f) => f.error = null);
  }
}
