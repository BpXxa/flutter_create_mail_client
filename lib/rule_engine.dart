import 'models.dart';

class RuleEngine {
  static bool applyRulesToEmails(
    List<CleanEmail> emails,
    List<VirtualFolder> folders, {
    bool clearExisting = false,
    Set<String>? deletedUids,
  }) {
    final customFolders = folders.where((f) => f.id != 'all' && f.id != 'trash' && f.rules.isNotEmpty).toList();
    final trashFolder = folders.where((f) => f.id == 'trash' && f.rules.isNotEmpty).firstOrNull;
    bool deletedChanged = false;

    for (final email in emails) {
      if (clearExisting) email.tags.clear();
      for (final folder in customFolders) {
        if (_matchesFolder(email, folder)) {
          email.tags.add(folder.id);
        }
      }
      if (trashFolder != null && !email.isDeleted && _matchesFolder(email, trashFolder)) {
        email.isDeleted = true;
        if (deletedUids != null && deletedUids.add('${email.account}_${email.uid}')) {
          deletedChanged = true;
        }
      }
    }
    return deletedChanged;
  }


  static List<CleanEmail> filterEmails(List<CleanEmail> all, VirtualFolder targetFolder, List<VirtualFolder> allFolders) {
    if (targetFolder.id == 'trash') {
      return all.where((e) => e.isDeleted).toList();
    }

    final active = all.where((e) => !e.isDeleted).toList();

    if (targetFolder.id == 'all') {
      final hidingIds = allFolders
          .where((f) => f.id != 'all' && f.id != 'trash' && f.hideFromInbox)
          .map((f) => f.id)
          .toSet();
      return active.where((e) => !e.tags.any((t) => hidingIds.contains(t))).toList();
    }

    return active.where((e) => e.tags.contains(targetFolder.id)).toList();
  }

  static bool _matchesFolder(CleanEmail email, VirtualFolder folder) {
    return folder.rules.any((rule) => _matchesRule(email, rule));
  }

  static bool _matchesRule(CleanEmail email, FilterRule rule) {
    if (rule.conditions.isEmpty) return false;
    if (rule.matchAll) {
      return rule.conditions.every((c) => _checkCondition(email, c));
    } else {
      return rule.conditions.any((c) => _checkCondition(email, c));
    }
  }

  static bool _checkCondition(CleanEmail email, RuleCondition cond) {
    if (cond.field == FilterField.hasAttachments) {
      final wantFiles = cond.value.toLowerCase() == 'true';
      return email.attachments.isNotEmpty == wantFiles;
    }

    final target = switch (cond.field) {
      FilterField.account => email.account,
      FilterField.senderEmail => email.senderEmail,
      FilterField.senderName => email.senderName,
      FilterField.subject => email.subject,
      _ => '',
    };

    final tLow = target.toLowerCase();
    final vLow = cond.value.toLowerCase();

    if (cond.operator == FilterOperator.regex) {
      final pattern = cond.value.startsWith('*') ? '.${cond.value}' : cond.value;
      try {
        return RegExp(pattern, caseSensitive: false).hasMatch(target);
      } catch (_) {
        return false;
      }
    }

    return switch (cond.operator) {
      FilterOperator.contains => tLow.contains(vLow),
      FilterOperator.notContains => !tLow.contains(vLow),
      FilterOperator.equals => tLow == vLow,
      _ => false,
    };
  }
}

