import 'models.dart';

class RuleEngine {
  static void applyRulesToEmails(
    List<CleanEmail> emails,
    List<VirtualFolder> folders, {
    String? recheckFolderId,
  }) {
    final validFolderIds = folders.map((f) => f.id).toSet();
    final trashFolder = folders.where((f) => f.id == 'trash' && f.rules.isNotEmpty).firstOrNull;
    final sortingFolders = folders
        .where((f) => f.id != 'all' && f.id != 'trash' && f.id != 'sent' && f.hideFromInbox && f.rules.isNotEmpty)
        .toList();
    final sliceFolders = folders
        .where((f) => f.id != 'all' && f.id != 'trash' && f.id != 'sent' && !f.hideFromInbox && f.rules.isNotEmpty)
        .toList();

    for (final email in emails) {
      if (email.folderId == 'sent') {
        email.sliceTags.clear();
        continue;
      }

      // 1. Если папка письма удалена или её фильтр отредактирован — возвращаем во Входящие ('all') для перепроверки
      if (!validFolderIds.contains(email.folderId) ||
          (recheckFolderId != null && email.folderId == recheckFolderId)) {
        email.folderId = 'all';
      }

      // 2. Обновляем слот срезов ("Непрочитанные", "С файлами") для всех писем не в Корзине
      email.sliceTags.clear();
      if (email.folderId != 'trash') {
        if (!email.isRead) {
          email.sliceTags.add('unread');
        }
        for (final slice in sliceFolders) {
          if (_folderScore(email, slice) > 0) {
            email.sliceTags.add(slice.id);
          }
        }
      }
      // 3. Неприкосновенность назначенной папки: если письмо уже не во 'all' — не трогаем
      if (email.folderId != 'all') continue;

      // 4. Высший приоритет у Корзины
      if (trashFolder != null && _folderScore(email, trashFolder) > 0) {
        email.folderId = 'trash';
        email.sliceTags.clear();
        continue;
      }

      // 5. Разрешение конфликтов: побеждает фильтр с наибольшим весом точности (при равенстве — более свежий)
      String? bestFolderId;
      int bestScore = 0;
      for (final folder in sortingFolders) {
        final score = _folderScore(email, folder);
        if (score > 0 && score >= bestScore) {
          bestScore = score;
          bestFolderId = folder.id;
        }
      }
      if (bestFolderId != null) {
        email.folderId = bestFolderId;
      }
    }
  }

  static List<CleanEmail> filterEmails(List<CleanEmail> all, VirtualFolder targetFolder) {
    if (targetFolder.id == 'trash') {
      return all.where((e) => e.folderId == 'trash').toList();
    }
    if (!targetFolder.hideFromInbox) {
      return all.where((e) => e.folderId != 'trash' && e.sliceTags.contains(targetFolder.id)).toList();
    }
    return all.where((e) => e.folderId == targetFolder.id).toList();
  }

  static int _folderScore(CleanEmail email, VirtualFolder folder) {
    int maxScore = 0;
    for (final rule in folder.rules) {
      final s = _ruleScore(email, rule);
      if (s > maxScore) maxScore = s;
    }
    return maxScore;
  }

  static int _ruleScore(CleanEmail email, FilterRule rule) {
    if (rule.conditions.isEmpty) return 0;
    int total = 0;
    for (final c in rule.conditions) {
      final s = _conditionScore(email, c);
      if (s == 0 && rule.matchAll) return 0;
      if (s > 0) total += s;
    }
    return total;
  }

  static int _conditionScore(CleanEmail email, RuleCondition cond) {
    if (cond.field == FilterField.hasAttachments) {
      final wantFiles = cond.value.toLowerCase() == 'true';
      return email.attachments.isNotEmpty == wantFiles ? 2 : 0;
    }
    final target = switch (cond.field) {
      FilterField.account => email.account,
      FilterField.senderEmail => email.senderEmail,
      FilterField.senderName => email.senderName,
      FilterField.subject => email.subject,
      _ => '',
    };
    if (cond.operator == FilterOperator.regex) {
      final raw = cond.value.trim();
      final pattern = raw.startsWith('*') ? '.${raw}' : raw;
      try {
        if (!RegExp(pattern, caseSensitive: false).hasMatch(target)) return 0;
        final hasWildcard = raw.contains('*') || raw.contains('.*');
        return (hasWildcard ? 5 : 10) + raw.replaceAll('*', '').length;
      } catch (_) {
        final plain = raw.replaceAll('*', '').toLowerCase();
        if (plain.isEmpty || !target.toLowerCase().contains(plain)) return 0;
        return 3 + plain.length;
      }
    }
    final tLow = target.toLowerCase();
    final vLow = cond.value.toLowerCase();
    return switch (cond.operator) {
      FilterOperator.equals => tLow == vLow ? 10 + vLow.length : 0,
      FilterOperator.contains => tLow.contains(vLow) ? 3 + vLow.length : 0,
      FilterOperator.notContains => !tLow.contains(vLow) ? 2 : 0,
      _ => 0,
    };
  }
}
