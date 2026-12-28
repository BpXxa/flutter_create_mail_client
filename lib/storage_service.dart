import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart' as pc;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'mail_service.dart';
import 'models.dart';

class StorageService {
  static const _accKey = 'saved_accounts';
  static const _fldKey = 'saved_folders';
  static const _delKey = 'deleted_uids';

  static const _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static String _passStorageKey(String email) => 'acc_pass_${email.trim().toLowerCase()}';

  static Future<void> saveAccounts(List<MailAccountConfig> list) async {
    final prefs = await SharedPreferences.getInstance();
    final activeKeys = <String>{};

    for (final a in list) {
      final k = _passStorageKey(a.email);
      activeKeys.add(k);
      await _secureStorage.write(key: k, value: a.password);
    }

    final allSecure = await _secureStorage.readAll();
    for (final existingKey in allSecure.keys) {
      if (existingKey.startsWith('acc_pass_') && !activeKeys.contains(existingKey)) {
        await _secureStorage.delete(key: existingKey);
      }
    }

    final data = list.map((a) => jsonEncode({
      'email': a.email,
      'imap': a.imapHost,
      'smtp': a.smtpHost,
      'color': a.colorValue,
    })).toList();
    await prefs.setStringList(_accKey, data);
  }

  static Future<List<MailAccountConfig>> loadAccounts() async {
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getStringList(_accKey) ?? [];
    final List<MailAccountConfig> result = [];
    bool needsSave = false;

    for (final s in data) {
      final m = jsonDecode(s);
      final email = (m['email'] ?? '').toString();
      int? c = m['color'] as int?;
      if (c == null) {
        c = pickDefaultAccountColor(result.map((a) => a.colorValue));
        needsSave = true;
      }

      String pass = await _secureStorage.read(key: _passStorageKey(email)) ?? '';
      final legacyPass = (m['pass'] ?? '').toString();
      if (pass.isEmpty && legacyPass.isNotEmpty) {
        pass = legacyPass;
        needsSave = true;
      }

      result.add(MailAccountConfig(
        email: email,
        password: pass,
        imapHost: m['imap'] ?? '',
        smtpHost: m['smtp'] ?? '',
        colorValue: c,
      ));
    }

    if (needsSave) {
      await saveAccounts(result);
    }
    return result;
  }

  static Future<void> saveDeletedUids(Set<String> uids) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_delKey, uids.toList());
  }

  static Future<Set<String>> loadDeletedUids() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_delKey) ?? []).toSet();
  }

  static Future<void> saveFolders(List<VirtualFolder> folders) async {
    final prefs = await SharedPreferences.getInstance();
    final toSave = folders
        .where((f) => f.id != 'all' && (f.id != 'trash' || f.rules.isNotEmpty))
        .toList();
    await prefs.setStringList(_fldKey, toSave.map((f) => jsonEncode(f.toJson())).toList());
  }

  static Future<List<VirtualFolder>> loadFolders() async {
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getStringList(_fldKey);
    final defaultSent = VirtualFolder(id: 'sent', name: 'Отправленные', ttlDays: 30);
    final defaultUnread = VirtualFolder(id: 'unread', name: 'Непрочитанные', hideFromInbox: false);
    final defaultFiles = VirtualFolder(
      id: 'files',
      name: 'С файлами',
      hideFromInbox: false,
      rules: [
        FilterRule(
          id: 'default_files_rule',
          conditions: [RuleCondition(field: FilterField.hasAttachments, operator: FilterOperator.equals, value: 'true')],
        ),
      ],
    );
    final defaultTrash = VirtualFolder(id: 'trash', name: 'Корзина');
    final defaultList = [
      VirtualFolder(id: 'all', name: 'Входящие'),
      defaultSent,
      defaultUnread,
      defaultFiles,
      defaultTrash,
    ];

    if (data == null) return defaultList;
    try {
      final parsed = data.map((s) => VirtualFolder.fromJson(jsonDecode(s))).toList();
      final savedSent = parsed.where((f) => f.id == 'sent').firstOrNull;
      final savedTrash = parsed.where((f) => f.id == 'trash').firstOrNull;
      final custom = parsed.where((f) => f.id != 'trash' && f.id != 'sent').toList();
      final hasUnread = custom.any((f) => f.id == 'unread');
      return [
        VirtualFolder(id: 'all', name: 'Входящие'),
        savedSent ?? defaultSent,
        if (!hasUnread) defaultUnread,
        ...custom,
        savedTrash ?? defaultTrash,
      ];
    } catch (_) {
      await prefs.remove(_fldKey);
      return defaultList;
    }
  }
  static Future<File> _getMenuFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/menu_tree.json');
  }

  static Future<void> saveMenuTree(List<MenuNode> nodes) async {
    try {
      final file = await _getMenuFile();
      final jsonStr = jsonEncode(nodes.map((n) => n.toJson()).toList());
      await file.writeAsString(jsonStr);
    } catch (e) {
      print('Ошибка записи дерева меню: $e');
    }
  }

  static Future<List<MenuNode>> loadMenuTree() async {
    try {
      final file = await _getMenuFile();
      if (!await file.exists()) return [];
      final List<dynamic> list = jsonDecode(await file.readAsString());
      return list.map((j) => MenuNode.fromJson(j)).toList();
    } catch (e) {
      print('Ошибка чтения дерева меню: $e');
      return [];
    }
  }

  static Future<File> _getEmailsFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/emails_cache.json');
  }

  static Future<void> saveEmails(List<CleanEmail> emails) async {
    try {
      final file = await _getEmailsFile();
      final jsonStr = jsonEncode(emails.map((e) => e.toJson()).toList());
      await file.writeAsString(jsonStr);
    } catch (e) {
      print('Ошибка записи кэша писем: $e');
    }
  }

  static Future<List<CleanEmail>> loadEmails() async {
    try {
      final file = await _getEmailsFile();
      if (!await file.exists()) return [];
      final List<dynamic> list = jsonDecode(await file.readAsString());
      return list.map((j) => CleanEmail.fromJson(j)).toList();
    } catch (e) {
      print('Ошибка чтения кэша писем: $e');
      return [];
    }
  }

  static Future<File> _getContactsFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/contacts.json');
  }

  static Future<void> saveContacts(List<MailContact> contacts) async {
    try {
      final file = await _getContactsFile();
      final jsonStr = jsonEncode(contacts.map((c) => c.toJson()).toList());
      await file.writeAsString(jsonStr);
    } catch (e) {
      print('Ошибка записи контактов: $e');
    }
  }

  static Future<List<MailContact>> loadContacts() async {
    try {
      final file = await _getContactsFile();
      if (!await file.exists()) return [];
      final List<dynamic> list = jsonDecode(await file.readAsString());
      return list.map((j) => MailContact.fromJson(j)).toList();
    } catch (e) {
      print('Ошибка чтения контактов: $e');
      return [];
    }
  }
    static Future<File> _getDraftsFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/drafts.json');
  }

  static Future<void> saveDrafts(List<MailDraft> drafts) async {
    try {
      final file = await _getDraftsFile();
      final jsonStr = jsonEncode(drafts.map((d) => d.toJson()).toList());
      await file.writeAsString(jsonStr);
    } catch (e) {
      print('Ошибка записи черновиков: $e');
    }
  }

  static Future<List<MailDraft>> loadDrafts() async {
    try {
      final file = await _getDraftsFile();
      if (!await file.exists()) return [];
      final List<dynamic> list = jsonDecode(await file.readAsString());
      return list.map((j) => MailDraft.fromJson(j)).toList();
    } catch (e) {
      print('Ошибка чтения черновиков: $e');
      return [];
    }
  }
  static const _notifyEnabledKey = 'vip_notify_enabled';
static const _notifyIntervalKey = 'vip_notify_interval_min';
static const _notifiedUidsKey = 'vip_notified_uids';

static Future<bool> loadNotifyEnabled() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  return prefs.getBool(_notifyEnabledKey) ?? false;
}

static Future<void> saveNotifyEnabled(bool enabled) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool(_notifyEnabledKey, enabled);
}

static Future<int> loadNotifyInterval() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  return prefs.getInt(_notifyIntervalKey) ?? 30;
}

static Future<void> saveNotifyInterval(int minutes) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setInt(_notifyIntervalKey, minutes);
}

static Future<Set<String>> loadNotifiedUids() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  return (prefs.getStringList(_notifiedUidsKey) ?? []).toSet();
}

static Future<void> saveNotifiedUids(Set<String> uids) async {
  final prefs = await SharedPreferences.getInstance();
  final trimmed = uids.length > 500 ? uids.toList().sublist(uids.length - 500) : uids.toList();
  await prefs.setStringList(_notifiedUidsKey, trimmed);
}
static Future<Directory> _getBodiesDir() async {
  final base = await getApplicationDocumentsDirectory();
  final dir = Directory('${base.path}/mail_bodies');
  if (!await dir.exists()) await dir.create(recursive: true);
  return dir;
}

static String _bodyFileName(CleanEmail email) {
  final safeAcc = email.account.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
  final prefix = email.folderId == 'sent' ? 'body_sent' : 'body';
  return '${prefix}_${safeAcc}_${email.uid}.json';
}

static Future<void> deleteEmailBody(CleanEmail email) async {
  try {
    final dir = await _getBodiesDir();
    final file = File('${dir.path}/${_bodyFileName(email)}');
    if (await file.exists()) await file.delete();
  } catch (_) {}
}

static Future<bool> saveEmailBody(CleanEmail email) async {
  if (email.cleanBody.isEmpty && email.rawHtml.isEmpty) return false;
  try {
    final dir = await _getBodiesDir();
    final file = File('${dir.path}/${_bodyFileName(email)}');
    await file.writeAsString(jsonEncode({
      'cleanBody': email.cleanBody,
      'rawHtml': email.rawHtml,
    }));
    email.isBodyLoaded = true;
    return true;
  } catch (_) {
    return false;
  }
}

static Future<bool> loadEmailBody(CleanEmail email) async {
  try {
    final dir = await _getBodiesDir();
    final file = File('${dir.path}/${_bodyFileName(email)}');
    if (!await file.exists()) {
      email.isBodyLoaded = false;
      return false;
    }
    final map = jsonDecode(await file.readAsString());
    final text = (map['cleanBody'] ?? '').toString();
    final html = (map['rawHtml'] ?? '').toString();
    if (text.isEmpty && html.isEmpty) {
      email.isBodyLoaded = false;
      return false;
    }
    email.cleanBody = text;
    email.rawHtml = html;
    email.isBodyLoaded = true;
    return true;
  } catch (_) {
    return false;
  }
}

static Future<int> getCacheSizeBytes() async {
  int total = 0;
  try {
    final tmp = await getTemporaryDirectory();
    await for (final entity in tmp.list(recursive: false, followLinks: false)) {
      if (entity is File && entity.uri.pathSegments.last.startsWith('att_')) {
        total += await entity.length();
      }
    }
    final bodiesDir = await _getBodiesDir();
    if (await bodiesDir.exists()) {
      await for (final entity in bodiesDir.list(recursive: false, followLinks: false)) {
        if (entity is File) total += await entity.length();
      }
    }
  } catch (_) {}
  return total;
}

static Future<void> clearCache(List<CleanEmail> emails) async {
  try {
    final tmp = await getTemporaryDirectory();
    await for (final entity in tmp.list(recursive: false, followLinks: false)) {
      if (entity is File && entity.uri.pathSegments.last.startsWith('att_')) {
        await entity.delete();
      }
    }
    final bodiesDir = await _getBodiesDir();
    if (await bodiesDir.exists()) {
      await bodiesDir.delete(recursive: true);
    }
    for (final m in emails) {
      m.cleanBody = '';
      m.rawHtml = '';
      m.isBodyLoaded = false;
    }
    await saveEmails(emails);
  } catch (_) {}
}

static const String _builtInBackupSecret = 'Ravenail#Desktop&Mobile_AES256_Key_2026!';

static const String _builtInBackupSecret = 'Ravenail#Desktop&Mobile_AES256_Key_2026!';

static Uint8List _deriveAesKey(String? customPassword) {
  final secret = (customPassword != null && customPassword.trim().isNotEmpty)
      ? customPassword.trim()
      : _builtInBackupSecret;
  final digest = sha256.convert(utf8.encode(secret));
  return Uint8List.fromList(digest.bytes);
}

static Uint8List _aes256Cbc(Uint8List input, Uint8List key, Uint8List iv, {required bool encrypt}) {
  final cipher = pc.PaddedBlockCipherImpl(
    pc.PKCS7Padding(),
    pc.CBCBlockCipher(pc.AESEngine()),
  )..init(
      encrypt,
      pc.PaddedBlockCipherParameters<pc.CipherParameters, pc.CipherParameters>(
        pc.ParametersWithIV<pc.KeyParameter>(pc.KeyParameter(key), iv),
        null,
      ),
    );
  return cipher.process(input);
}

static Future<String> exportBackupJson({String? customPassword}) async {
  final accounts = await loadAccounts();
  final folders = await loadFolders();
  final menuTree = await loadMenuTree();
  final contacts = await loadContacts();
  final notifyEnabled = await loadNotifyEnabled();
  final notifyInterval = await loadNotifyInterval();

  final fullAccounts = accounts.map((a) => {
    'email': a.email,
    'password': a.password,
    'imapHost': a.imapHost,
    'smtpHost': a.smtpHost,
    'color': a.colorValue,
  }).toList();

  final payload = {
    'app': 'Ravenail',
    'version': 2,
    'exportedAt': DateTime.now().toIso8601String(),
    'accounts': fullAccounts,
    'folders': folders.map((f) => f.toJson()).toList(),
    'menuTree': menuTree.map((n) => n.toJson()).toList(),
    'contacts': contacts.map((c) => c.toJson()).toList(),
    'notifyEnabled': notifyEnabled,
    'notifyInterval': notifyInterval,
  };

  final plainBytes = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
  final key = _deriveAesKey(customPassword);
  final iv = Uint8List.fromList(
    sha256.convert(utf8.encode('${DateTime.now().microsecondsSinceEpoch}_${plainBytes.length}')).bytes.sublist(0, 16),
  );
  final cipherBytes = _aes256Cbc(plainBytes, key, iv, encrypt: true);

  final wrapper = {
    'app': 'RavenailEncrypted',
    'v': 2,
    'custom': customPassword != null && customPassword.trim().isNotEmpty,
    'iv': base64Encode(iv),
    'data': base64Encode(cipherBytes),
  };
  return const JsonEncoder.withIndent('  ').convert(wrapper);
}

static Future<String> importBackupJson(String rawJson, {String? customPassword}) async {
  try {
    final dynamic decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) return 'invalid';

    Map<String, dynamic> data;
    if (decoded['app'] == 'RavenailEncrypted') {
      final ivBase64 = (decoded['iv'] ?? '').toString();
      final cipherBase64 = (decoded['data'] ?? '').toString();
      if (ivBase64.isEmpty || cipherBase64.isEmpty) return 'invalid';

      try {
        final key = _deriveAesKey(customPassword);
        final iv = base64Decode(ivBase64);
        final cipherBytes = base64Decode(cipherBase64);
        final plainBytes = _aes256Cbc(cipherBytes, key, iv, encrypt: false);
        data = Map<String, dynamic>.from(jsonDecode(utf8.decode(plainBytes)));
      } catch (_) {
        return 'wrong_password';
      }
    } else {
      data = decoded;
    }

    if (data['app'] != 'Ravenail') return 'invalid';

    if (data['accounts'] is List) {
      final existing = await loadAccounts();
      final existingPassMap = {for (final a in existing) a.email.toLowerCase(): a.password};
      final List<MailAccountConfig> importedAccounts = [];
      for (final item in (data['accounts'] as List)) {
        final map = Map<String, dynamic>.from(item);
        final email = (map['email'] ?? '').toString().trim();
        if (email.isEmpty) continue;
        final backupPass = (map['password'] ?? '').toString();
        final resolvedPass = backupPass.isNotEmpty
            ? backupPass
            : (existingPassMap[email.toLowerCase()] ?? '');
        importedAccounts.add(MailAccountConfig(
          email: email,
          password: resolvedPass,
          imapHost: (map['imapHost'] ?? '').toString(),
          smtpHost: (map['smtpHost'] ?? '').toString(),
          colorValue: map['color'] is int ? map['color'] : kAccountColors.first,
        ));
      }
      await saveAccounts(importedAccounts);
    }

    if (data['folders'] is List) {
      final folders = (data['folders'] as List).map((j) => VirtualFolder.fromJson(j)).toList();
      await saveFolders(folders);
    }

    if (data['menuTree'] is List) {
      final tree = (data['menuTree'] as List).map((j) => MenuNode.fromJson(j)).toList();
      await saveMenuTree(tree);
    }

    if (data['contacts'] is List) {
      final contacts = (data['contacts'] as List).map((j) => MailContact.fromJson(j)).toList();
      await saveContacts(contacts);
    }

    if (data['notifyEnabled'] is bool) {
      await saveNotifyEnabled(data['notifyEnabled']);
    }
    if (data['notifyInterval'] is int) {
      await saveNotifyInterval(data['notifyInterval']);
    }
    return 'ok';
  } catch (e) {
    print('Ошибка импорта бэкапа: $e');
    return 'invalid';
  }
}

}
