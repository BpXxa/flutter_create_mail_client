import 'models.dart';

class RuleEngine {
  static List<CleanEmail> filterEmails(List<CleanEmail> all, VirtualFolder targetFolder, List<VirtualFolder> allFolders) {
    if (targetFolder.id == 'trash') {
      return all.where((e) => e.isDeleted).toList();
    }

    final activeEmails = all.where((e) => !e.isDeleted).toList();

    if (targetFolder.id == 'all') {
      final customFolders = allFolders.where((f) => f.id != 'all' && f.id != 'trash' && f.conditions.isNotEmpty).toList();
      return activeEmails.where((email) {
        if (email.manualFolderId != null) return email.manualFolderId == 'all';
        return !customFolders.any((f) => _matchesFolder(email, f));
      }).toList();
    }

    return activeEmails.where((email) {
      if (email.manualFolderId != null) return email.manualFolderId == targetFolder.id;
      if (targetFolder.conditions.isEmpty) return false;
      return _matchesFolder(email, targetFolder);
    }).toList();
  }

  static bool _matchesFolder(CleanEmail email, VirtualFolder folder) {
    if (folder.matchAll) {
      return folder.conditions.every((c) => _checkCondition(email, c));
    } else {
      return folder.conditions.any((c) => _checkCondition(email, c));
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
      FilterField.body => email.cleanBody,
      _ => '',
    };

    final tLow = target.toLowerCase();
    final vLow = cond.value.toLowerCase();

    if (cond.operator == FilterOperator.regex) {
      // Поддержка привычной маски *@domain.ru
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

