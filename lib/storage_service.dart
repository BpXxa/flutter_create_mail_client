import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'models.dart';
import 'mail_service.dart';

class StorageService {
  static const _accKey = 'saved_accounts';
  static const _fldKey = 'saved_folders';

  static Future<void> saveAccounts(List<MailAccountConfig> list) async {
    final prefs = await SharedPreferences.getInstance();
    final data = list.map((a) => jsonEncode({
      'email': a.email, 'pass': a.password, 'imap': a.imapHost, 'smtp': a.smtpHost,
    })).toList();
    await prefs.setStringList(_accKey, data);
  }

  static Future<List<MailAccountConfig>> loadAccounts() async {
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getStringList(_accKey) ?? [];
    return data.map((s) {
      final m = jsonDecode(s);
      return MailAccountConfig(email: m['email'], password: m['pass'], imapHost: m['imap'], smtpHost: m['smtp']);
    }).toList();
  }

   static Future<void> saveFolders(List<VirtualFolder> folders) async {
    final prefs = await SharedPreferences.getInstance();
    final custom = folders.where((f) => f.id != 'all' && f.id != 'trash').toList();
    await prefs.setStringList(_fldKey, custom.map((f) => jsonEncode(f.toJson())).toList());
  }

  static Future<List<VirtualFolder>> loadFolders() async {
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getStringList(_fldKey);
    final trashFolder = VirtualFolder(id: 'trash', name: 'Корзина');

    if (data == null) {
      return [
        VirtualFolder(id: 'all', name: 'Входящие'),
        VirtualFolder(id: 'files', name: 'С файлами', conditions: [
          RuleCondition(field: FilterField.hasAttachments, operator: FilterOperator.equals, value: 'true'),
        ]),
        trashFolder,
      ];
    }
    return [
      VirtualFolder(id: 'all', name: 'Входящие'),
      ...data.map((s) => VirtualFolder.fromJson(jsonDecode(s))),
      trashFolder,
    ];
  }
}
