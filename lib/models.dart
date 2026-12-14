class CleanEmail {
  final String uid;
  final String account;
  final String senderName;
  final String senderEmail;
  final String subject;
  String cleanBody;
  final DateTime date;
  final List<String> attachments;
  bool isRead;
  bool isDeleted;
  bool isBodyLoaded;
  String? manualFolderId;
  DateTime? folderAssignedAt;

  CleanEmail({
    required this.uid,
    required this.account,
    required this.senderName,
    required this.senderEmail,
    required this.subject,
    this.cleanBody = '',
    required this.date,
    this.attachments = const [],
    this.isRead = false,
    this.isDeleted = false,
    this.isBodyLoaded = false,
    this.manualFolderId,
    this.folderAssignedAt,
  });
}

enum FilterField { account, senderEmail, senderName, subject, hasAttachments }
enum FilterOperator { contains, notContains, equals, regex }

class RuleCondition {
  final FilterField field;
  final FilterOperator operator;
  final String value;

  RuleCondition({required this.field, required this.operator, required this.value});

  Map<String, dynamic> toJson() => {'field': field.index, 'op': operator.index, 'val': value};

  factory RuleCondition.fromJson(Map<String, dynamic> j) {
    final idx = (j['field'] as int).clamp(0, FilterField.values.length - 1);
    return RuleCondition(
      field: FilterField.values[idx],
      operator: FilterOperator.values[j['op']],
      value: j['val'],
    );
  }
}

class VirtualFolder {
  final String id;
  final String name;
  final bool matchAll;
  final bool hideFromInbox; // true = забирать из Входящих, false = оставлять во Входящих (Срез)
  final List<RuleCondition> conditions;

  VirtualFolder({
    required this.id,
    required this.name,
    this.matchAll = true,
    this.hideFromInbox = true,
    this.conditions = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'matchAll': matchAll,
        'hide': hideFromInbox,
        'conds': conditions.map((c) => c.toJson()).toList(),
      };

  factory VirtualFolder.fromJson(Map<String, dynamic> j) => VirtualFolder(
        id: j['id'],
        name: j['name'],
        matchAll: j['matchAll'] ?? true,
        hideFromInbox: j['hide'] ?? true,
        conditions: (j['conds'] as List).map((c) => RuleCondition.fromJson(c)).toList(),
      );
}

