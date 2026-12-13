import 'models.dart';

class RuleEngine {
  static List<CleanEmail> filterEmails(List<CleanEmail> all, VirtualFolder folder) {
    if (folder.conditions.isEmpty) return all;
    return all.where((email) => _matchesFolder(email, folder)).toList();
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

    return switch (cond.operator) {
      FilterOperator.contains => tLow.contains(vLow),
      FilterOperator.notContains => !tLow.contains(vLow),
      FilterOperator.equals => tLow == vLow,
      FilterOperator.regex => RegExp(cond.value, caseSensitive: false).hasMatch(target),
    };
  }
}
