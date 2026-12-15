class CleanEmail {
  final String uid;
  final String account;
  final String senderName;
  final String senderEmail;
  final String subject;
  String cleanBody;
  String rawHtml; // Оригинальный HTML для сложных писем
  final DateTime date;
  final List<String> attachments;
  bool isRead;
  bool isDeleted;
  bool isBodyLoaded;
  Set<String> tags;

  CleanEmail({
    required this.uid,
    required this.account,
    required this.senderName,
    required this.senderEmail,
    required this.subject,
    this.cleanBody = '',
    this.rawHtml = '',
    required this.date,
    this.attachments = const [],
    this.isRead = false,
    this.isDeleted = false,
    this.isBodyLoaded = false,
    Set<String>? tags,
  }) : tags = tags ?? {};


  Map<String, dynamic> toJson() => {
        'uid': uid,
        'acc': account,
        'sName': senderName,
        'sMail': senderEmail,
        'subj': subject,
        'body': cleanBody,
        'date': date.toIso8601String(),
        'att': attachments,
        'read': isRead,
        'del': isDeleted,
        'loaded': isBodyLoaded,
        'tags': tags.toList(),
      };

  factory CleanEmail.fromJson(Map<String, dynamic> j) => CleanEmail(
        uid: j['uid'],
        account: j['acc'],
        senderName: j['sName'],
        senderEmail: j['sMail'],
        subject: j['subj'],
        cleanBody: j['body'] ?? '',
        date: DateTime.parse(j['date']),
        attachments: List<String>.from(j['att'] ?? []),
        isRead: j['read'] ?? false,
        isDeleted: j['del'] ?? false,
        isBodyLoaded: j['loaded'] ?? false,
        tags: Set<String>.from(j['tags'] ?? []),
      );
}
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
  final bool matchAll;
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
  final String? parentId;
  final List<FilterRule> rules;

  VirtualFolder({
    required this.id,
    required this.name,
    this.hideFromInbox = true,
    this.parentId,
    this.rules = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'hide': hideFromInbox,
        if (parentId != null) 'parentId': parentId,
        'rules': rules.map((r) => r.toJson()).toList(),
      };

  factory VirtualFolder.fromJson(Map<String, dynamic> j) => VirtualFolder(
        id: j['id'],
        name: j['name'],
        hideFromInbox: j['hide'] ?? true,
        parentId: j['parentId'],
        rules: (j['rules'] as List).map((r) => FilterRule.fromJson(r)).toList(),
      );
}

