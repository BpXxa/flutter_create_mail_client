class CleanEmail {
  final String uid;
  final String account;
  final String senderName;
  final String senderEmail;
  final String subject;
  String cleanBody;
  String rawHtml;
  final DateTime date;
  final List<String> attachments;
  bool isRead;
  bool isBodyLoaded;
  String folderId;
  Set<String> sliceTags;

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
    this.isBodyLoaded = false,
    this.folderId = 'all',
    Set<String>? sliceTags,
  }) : sliceTags = sliceTags ?? {};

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
        'loaded': isBodyLoaded,
        'folderId': folderId,
        'slices': sliceTags.toList(),
      };

  factory CleanEmail.fromJson(Map<String, dynamic> j) {
    String fId = j['folderId'] ?? 'all';
    final Set<String> slices = Set<String>.from(j['slices'] ?? []);
    if (j['folderId'] == null) {
      if (j['del'] == true) {
        fId = 'trash';
      } else if (j['tags'] is List) {
        final oldTags = List<String>.from(j['tags']);
        if (oldTags.contains('files')) slices.add('files');
        final folderTag = oldTags.where((t) => t != 'files').firstOrNull;
        if (folderTag != null) fId = folderTag;
      }
    }
    return CleanEmail(
      uid: j['uid'],
      account: j['acc'],
      senderName: j['sName'],
      senderEmail: j['sMail'],
      subject: j['subj'],
      cleanBody: j['body'] ?? '',
      date: DateTime.parse(j['date']),
      attachments: List<String>.from(j['att'] ?? []),
      isRead: j['read'] ?? false,
      isBodyLoaded: j['loaded'] ?? false,
      folderId: fId,
      sliceTags: slices,
    );
  }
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
  final bool isEnabled;
  final List<FilterRule> rules;
  final int ttlDays;

  VirtualFolder({
    required this.id,
    required this.name,
    this.hideFromInbox = true,
    this.isEnabled = true,
    this.rules = const [],
    this.ttlDays = 0,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'hide': hideFromInbox,
        'enabled': isEnabled,
        'rules': rules.map((r) => r.toJson()).toList(),
        'ttlDays': ttlDays,
      };

  factory VirtualFolder.fromJson(Map<String, dynamic> j) => VirtualFolder(
        id: j['id'],
        name: j['name'],
        hideFromInbox: j['hide'] ?? true,
        isEnabled: j['enabled'] ?? true,
        rules: (j['rules'] as List).map((r) => FilterRule.fromJson(r)).toList(),
        ttlDays: j['ttlDays'] ?? 0,
      );
}

class MenuNode {
  final String folderId;
  final List<String> childIds;

  MenuNode({required this.folderId, List<String>? childIds}) : childIds = childIds ?? [];

  Map<String, dynamic> toJson() => {'id': folderId, 'children': childIds};

  factory MenuNode.fromJson(Map<String, dynamic> j) => MenuNode(
        folderId: j['id'],
        childIds: List<String>.from(j['children'] ?? []),
      );
}
const List<int> kAccountColors = [
  0xFF38BDF8, // Небесно-голубой
  0xFF34D399, // Изумрудный
  0xFFA78BFA, // Лавандовый
  0xFFFB7185, // Кораллово-розовый
  0xFF2DD4BF, // Бирюзовый
  0xFF818CF8, // Индиго
  0xFFA3E635, // Лаймовый
  0xFFE879F9, // Фуксия
  0xFF4ADE80, // Мятно-зелёный
  0xFFFB923C, // Персиково-оранжевый
];

int pickDefaultAccountColor(Iterable<int?> usedColors) {
  final usedSet = usedColors.whereType<int>().toSet();
  for (final c in kAccountColors) {
    if (!usedSet.contains(c)) return c;
  }
  return kAccountColors[usedSet.length % kAccountColors.length];
}
class MailContact {
  final String name;
  final String email;
  final bool notify;

  MailContact({
    required this.name,
    required this.email,
    this.notify = false,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'email': email,
        'notify': notify,
      };

  factory MailContact.fromJson(Map<String, dynamic> j) => MailContact(
        name: j['name'] ?? '',
        email: j['email'] ?? '',
        notify: j['notify'] ?? false,
      );
}

final _junkAddressPattern = RegExp(
  r'(no-?reply|donotreply|mailer-daemon|notification|subscribe|newsletter|bounce|postmaster|robot|automated|info@|support@|billing@)',
  caseSensitive: false,
);

List<MailContact> extractCleanHistoryContacts(
  List<CleanEmail> emails,
  List<MailContact> savedContacts,
) {
  final savedSet = savedContacts.map((c) => c.email.trim().toLowerCase()).toSet();
  final Map<String, MailContact> historyMap = {};

  for (final m in emails) {
    final addr = m.senderEmail.trim();
    final lower = addr.toLowerCase();
    if (addr.isEmpty || !addr.contains('@')) continue;
    if (savedSet.contains(lower) || historyMap.containsKey(lower)) continue;
    if (_junkAddressPattern.hasMatch(lower)) continue;

    final cleanName = m.senderName.trim() == addr ? '' : m.senderName.trim();
    historyMap[lower] = MailContact(name: cleanName, email: addr);
  }
  return historyMap.values.toList();
}
class MailDraft {
  final String id;
  final String accountEmail;
  final String to;
  final String subject;
  final String body;
  final List<String> attachmentPaths;
  final DateTime updatedAt;

  MailDraft({
    required this.id,
    required this.accountEmail,
    this.to = '',
    this.subject = '',
    this.body = '',
    this.attachmentPaths = const [],
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'acc': account,
        'sName': senderName,
        'sMail': senderEmail,
        'subj': subject,
        'date': date.toIso8601String(),
        'att': attachments,
        'read': isRead,
        'loaded': isBodyLoaded,
        'folderId': folderId,
        'slices': sliceTags.toList(),
      };

  factory MailDraft.fromJson(Map<String, dynamic> j) => MailDraft(
        id: j['id'],
        accountEmail: j['acc'] ?? '',
        to: j['to'] ?? '',
        subject: j['subj'] ?? '',
        body: j['body'] ?? '',
        attachmentPaths: List<String>.from(j['atts'] ?? []),
        updatedAt: DateTime.tryParse(j['updated'] ?? '') ?? DateTime.now(),
      );
}
