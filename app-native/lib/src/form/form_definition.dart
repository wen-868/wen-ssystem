/// ZXForm 表单模板定义（对齐 H5 `app-mobile/src/zxform/core/types.ts`）
///
/// 一份模板（FormDefinition）只描述字段语义 / 分区 / 规则 / 控件变体，
/// 不携带任何业务数据；记录数据由运行时 `ZxFormModel` 持有。
/// 字段模板集与 H5 `ZxFormField.vue` 完全同源：
///  text / textarea / number / amount / select / date / switch / readonly /
///  unitChain / lineItems / chips / image / selectCustom / scanInput /
///  tags / priceMatrix / derived

enum ZxFieldType {
  text('text'),
  textarea('textarea'),
  number('number'),
  amount('amount'),
  select('select'),
  date('date'),
  toggle('switch'),
  readonly('readonly'),
  unitChain('unitChain'),
  lineItems('lineItems'),
  chips('chips'),
  image('image'),
  selectCustom('selectCustom'),
  scanInput('scanInput'),
  tags('tags'),
  priceMatrix('priceMatrix'),
  derived('derived');

  final String wire;
  const ZxFieldType(this.wire);

  /// H5 `RICH_TYPES`：富字段走 `.f-row` / 专用样式层；其余走 `.zxf-field` 纵向字段。
  static const Set<ZxFieldType> richTypes = {
    ZxFieldType.selectCustom,
    ZxFieldType.chips,
    ZxFieldType.scanInput,
    ZxFieldType.tags,
    ZxFieldType.priceMatrix,
    ZxFieldType.derived,
    ZxFieldType.image,
  };

  bool get isRich => richTypes.contains(this);

  static ZxFieldType fromWire(String? v) {
    if (v == null) return ZxFieldType.text;
    for (final t in ZxFieldType.values) {
      if (t.wire == v) return t;
    }
    return ZxFieldType.text;
  }
}

class ZxOption {
  final String label;
  final String value;

  const ZxOption(this.label, this.value);
}

class ZxValidation {
  final String rule;
  final dynamic value;
  final String message;

  const ZxValidation({
    required this.rule,
    this.value,
    required this.message,
  });
}

class ZxFieldDef {
  final String key;
  final String label;
  final ZxFieldType type;
  final bool required;
  final bool disabled;
  final bool readonly;
  final String? placeholder;
  final List<ZxOption> options;
  final dynamic defaultValue;
  final List<ZxValidation> validations;
  final String? suffix;
  final double? span;
  final String? hint;

  /// 通用组件变体配置（H5 `field.widget`）：
  /// options / picker / pickerAction / library / variant / addLabel / scanLabel /
  /// display / badge / marks / labelText / rich / initial 等。
  final Map<String, dynamic> widget;
  final bool hidden;

  const ZxFieldDef({
    required this.key,
    required this.label,
    required this.type,
    this.required = false,
    this.disabled = false,
    this.readonly = false,
    this.placeholder,
    this.options = const [],
    this.defaultValue,
    this.validations = const [],
    this.suffix,
    this.span,
    this.hint,
    this.widget = const {},
    this.hidden = false,
  });

  /// 模板选项优先；没有显式 `options` 时回退 `widget.options`（chips / selectCustom）。
  List<ZxOption> get effectiveOptions {
    if (options.isNotEmpty) return options;
    final raw = widget['options'];
    if (raw is! List) return const [];
    final out = <ZxOption>[];
    for (final item in raw) {
      if (item is Map) {
        final label = (item['label'] ?? '').toString();
        final value = (item['value'] ?? '').toString();
        out.add(ZxOption(label, value));
      } else if (item is ZxOption) {
        out.add(item);
      }
    }
    return out;
  }

  String? get widgetLabelText {
    final v = widget['labelText'];
    return v == null ? null : v.toString();
  }

  String? get widgetDisplay {
    final v = widget['display'];
    return v == null ? null : v.toString();
  }

  String? get pickerAction {
    final v = widget['pickerAction'];
    return v == null ? null : v.toString();
  }

  bool get isPicker => widget['picker'] == true;

  String? get variant {
    final v = widget['variant'];
    return v == null ? null : v.toString();
  }

  String? get addLabel {
    final v = widget['addLabel'];
    return v == null ? null : v.toString();
  }

  String? get scanLabel {
    final v = widget['scanLabel'];
    return v == null ? null : v.toString();
  }

  ZxFieldDef copyWith({
    String? label,
    bool? required,
    bool? hidden,
    String? placeholder,
    List<ZxOption>? options,
    Map<String, dynamic>? widget,
  }) {
    return ZxFieldDef(
      key: key,
      label: label ?? this.label,
      type: type,
      required: required ?? this.required,
      disabled: disabled,
      readonly: readonly,
      placeholder: placeholder ?? this.placeholder,
      options: options ?? this.options,
      defaultValue: defaultValue,
      validations: validations,
      suffix: suffix,
      span: span,
      hint: hint,
      widget: widget ?? this.widget,
      hidden: hidden ?? this.hidden,
    );
  }
}

class ZxSectionDef {
  final String key;
  final String title;
  final String? description;
  final List<ZxFieldDef> fields;
  final Map<String, dynamic> widget;

  const ZxSectionDef({
    required this.key,
    this.title = '',
    this.description,
    required this.fields,
    this.widget = const {},
  });

  bool get isGrouped => widget['grouped'] == true;
}

enum ZxRuleEffect { visible, required, disabled, readonly, error }

class ZxRule {
  final String id;
  final String when;
  final ZxRuleEffect effect;
  final String? target;
  final String message;

  const ZxRule({
    required this.id,
    required this.when,
    required this.effect,
    this.target,
    this.message = '',
  });
}

class ZxFieldPatch {
  final String key;
  final bool? hidden;
  final bool? required;
  final String? label;
  final String? placeholder;

  const ZxFieldPatch({
    required this.key,
    this.hidden,
    this.required,
    this.label,
    this.placeholder,
  });
}

class ZxVariant {
  final String name;
  final String? title;
  final List<ZxFieldPatch> fieldOverrides;
  final List<ZxRule> rules;

  const ZxVariant({
    required this.name,
    this.title,
    this.fieldOverrides = const [],
    this.rules = const [],
  });
}

class ZxFormDefinition {
  final String formKey;
  final int version;
  final String title;
  final String? variant;
  final List<ZxSectionDef> sections;
  final List<ZxRule> rules;
  final List<ZxVariant> variants;
  final List<String> plugins;
  final String themeTokenSet;

  const ZxFormDefinition({
    required this.formKey,
    this.version = 1,
    required this.title,
    this.variant,
    required this.sections,
    this.rules = const [],
    this.variants = const [],
    this.plugins = const [],
    this.themeTokenSet = 'zx-business',
  });

  String get templateTag => '$formKey@$version';

  List<ZxFieldDef> get allFields {
    final out = <ZxFieldDef>[];
    for (final s in sections) {
      out.addAll(s.fields);
    }
    return out;
  }

  ZxFieldDef? field(String key) {
    for (final f in allFields) {
      if (f.key == key) return f;
    }
    return null;
  }

  /// 解析模板变体：按 `variant.fieldOverrides` 合并字段属性并追加规则（不改模板数据）。
  ZxFormDefinition resolve(String? variantName) {
    if (variantName == null || variantName.isEmpty) return this;
    ZxVariant? hit;
    for (final v in variants) {
      if (v.name == variantName) {
        hit = v;
        break;
      }
    }
    if (hit == null) return this;
    final patches = <String, ZxFieldPatch>{
      for (final p in hit.fieldOverrides) p.key: p,
    };
    final resolvedSections = <ZxSectionDef>[];
    for (final s in sections) {
      final fields = <ZxFieldDef>[];
      for (final f in s.fields) {
        final p = patches[f.key];
        if (p == null) {
          fields.add(f);
        } else {
          fields.add(f.copyWith(
            hidden: p.hidden ?? f.hidden,
            required: p.required ?? f.required,
            label: p.label ?? f.label,
            placeholder: p.placeholder ?? f.placeholder,
          ));
        }
      }
      resolvedSections.add(ZxSectionDef(
        key: s.key,
        title: s.title,
        description: s.description,
        fields: fields,
        widget: s.widget,
      ));
    }
    return ZxFormDefinition(
      formKey: formKey,
      version: version,
      title: hit.title ?? title,
      variant: hit.name,
      sections: resolvedSections,
      rules: [...rules, ...hit.rules],
      variants: variants,
      plugins: plugins,
      themeTokenSet: themeTokenSet,
    );
  }
}
