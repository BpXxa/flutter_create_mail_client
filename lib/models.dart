enum FilterField { account, senderEmail, senderName, subject, hasAttachments }
enum FilterOperator { contains, notContains, equals, regex }

class RuleCondition {
  final FilterField field;
  final FilterOperator operator;
  final String value;

  RuleCondition({required this.field, required this.operator, required this.value});

  Map<String, dynamic> toJson() => {'field': field.index, 'op': operator.index, 'val': value};

  factory RuleCondition.fromJson(Map<String, dynamic> j) => RuleCondition(
        field: FilterField.values[j['field']],
        operator: FilterOperator.values[j['op']],
        value: j['val'],
      );
}

class FilterRule {
  final String id;
  final bool matchAll; // true = Все условия (И), false = Любое (ИЛИ)
  final List<RuleCondition> conditions;

  FilterRule({
    required this.id,
    this.matchAll = true,
    required this.conditions,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'matchAll': matchAll,
        'conds': conditions.map((c) => c.toJson()).toList(),
      };

  factory FilterRule.fromJson(Map<String, dynamic> j) => FilterRule(
        id: j['id'],
        matchAll: j['matchAll'] ?? true,
        conditions: (j['conds'] as List).map((c) => RuleCondition.fromJson(c)).toList(),
      );
}

class VirtualFolder {
  final String id;
  final String name;
  final bool hideFromInbox;
  final List<FilterRule> rules;

  VirtualFolder({
    required this.id,
    required this.name,
    this.hideFromInbox = true,
    this.rules = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'hide': hideFromInbox,
        'rules': rules.map((r) => r.toJson()).toList(),
      };

  factory VirtualFolder.fromJson(Map<String, dynamic> j) => VirtualFolder(
        id: j['id'],
        name: j['name'],
        hideFromInbox: j['hide'] ?? true,
        rules: (j['rules'] as List).map((r) => FilterRule.fromJson(r)).toList(),
      );
}
