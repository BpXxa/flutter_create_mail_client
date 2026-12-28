import 'package:flutter/material.dart';
import 'dart:io';
import 'models.dart';
import 'rule_engine.dart';
import 'mail_service.dart';
import 'detail_screen.dart';
import 'rule_builder.dart';
import 'storage_service.dart';
import 'accounts_screen.dart';
import 'rules_manager_screen.dart';
import 'menu_editor_screen.dart';
import 'package:flutter/rendering.dart';
import 'compose_screen.dart';
import 'contacts_screen.dart';
import 'drafts_screen.dart';
import 'settings_screen.dart';
import 'package:workmanager/workmanager.dart';
import 'background_sync.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid || Platform.isIOS) {
    await Workmanager().initialize(callbackDispatcher, isInDebugMode: false);
  }
  runApp(const CleanMailApp());
}

class CleanMailApp extends StatelessWidget {
  const CleanMailApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.blueGrey),
      darkTheme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.blueGrey, brightness: Brightness.dark),
      home: const InboxScreen(),
    );
  }
}

class InboxScreen extends StatefulWidget {
  const InboxScreen({super.key});

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _SenderHeader {
  final String key;
  final String title;
  final String subtitle;
  final int count;
  final int unreadCount;
  final bool isExpanded;
  _SenderHeader(this.key, this.title, this.subtitle, this.count, this.unreadCount, this.isExpanded);
}

class _InboxScreenState extends State<InboxScreen> {
  List<MailAccountConfig> _accounts = [];
  List<VirtualFolder> _folders = [VirtualFolder(id: 'all', name: 'Входящие')];
  List<MenuNode> _menuTree = [];
  Set<String> _deletedUids = {};
  List<CleanEmail> _allEmails = [];
  bool _isLoading = false;
  int _selectedFolderIdx = 0;
  bool _groupBySender = false;
  final Set<String> _expandedSenders = {};
  List<String> _senderOrder = [];
  List<MailContact> _contacts = [];
  List<MailContact> _historyContacts = [];
  void _rebuildHistoryContacts() {
    _historyContacts = extractCleanHistoryContacts(_allEmails, _contacts);
  }
  bool _showComposeFab = true;
  final Set<String> _selectedKeys = {};
  bool get _isSelectionMode => _selectedKeys.isNotEmpty;
  String _mailKey(CleanEmail m) => '${m.account}_${m.uid}';

  List<CleanEmail> get _selectedEmails =>
      _allEmails.where((m) => _selectedKeys.contains(_mailKey(m))).toList();

  void _clearSelection() {
    if (_selectedKeys.isNotEmpty) {
      setState(() => _selectedKeys.clear());
    }
  }

  void _toggleMailSelection(CleanEmail mail) {
    final k = _mailKey(mail);
    setState(() {
      if (_selectedKeys.contains(k)) {
        _selectedKeys.remove(k);
      } else {
        _selectedKeys.add(k);
      }
    });
  }

  void _toggleGroupSelection(List<CleanEmail> groupMails) {
    if (groupMails.isEmpty) return;
    final keys = groupMails.map(_mailKey).toList();
    final allSelected = keys.every(_selectedKeys.contains);
    setState(() {
      if (allSelected) {
        _selectedKeys.removeAll(keys);
      } else {
        _selectedKeys.addAll(keys);
      }
    });
  }

  Future<void> _markEmailsRead(List<CleanEmail> mails) async {
    final unread = mails.where((m) => !m.isRead).toList();
    if (unread.isEmpty) return;

    final Map<String, List<String>> byAccount = {};
    setState(() {
      for (final m in unread) {
        m.isRead = true;
        m.sliceTags.remove('unread');
        byAccount.putIfAbsent(m.account, () => []).add(m.uid);
      }
    });
    StorageService.saveEmails(_allEmails);

    for (final entry in byAccount.entries) {
      final cfg = _accounts.where((a) => a.email == entry.key).firstOrNull;
      if (cfg != null) {
        await MailService.setFlagsBatch(cfg, entry.value, r'\Seen');
      }
    }
  }

  void _moveEmailsToTrash(List<CleanEmail> mails) {
    if (mails.isEmpty) return;
    setState(() {
      for (final m in mails) {
        m.folderId = 'trash';
        m.sliceTags.clear();
        _deletedUids.add(_mailKey(m));
        _selectedKeys.remove(_mailKey(m));
      }
    });
    StorageService.saveDeletedUids(_deletedUids);
    StorageService.saveEmails(_allEmails);
  }
  bool _isSearching = false;
  bool _searchEverywhere = false;
  final TextEditingController _searchCtrl = TextEditingController();
  Future<void> _preloadCachedBodiesForSearch() async {
    bool updated = false;
    for (final m in _allEmails) {
      if (m.isBodyLoaded && m.cleanBody.isEmpty) {
        final ok = await StorageService.loadEmailBody(m);
        if (ok) updated = true;
      }
    }
    if (updated && mounted && _isSearching) {
      setState(() {});
    }
  }
  List<CleanEmail> _applySearchFilter(List<CleanEmail> source) {
    final q = _searchCtrl.text.trim().toLowerCase();
    if (!_isSearching || q.isEmpty) return source;
    return source.where((m) {
      if (m.senderName.toLowerCase().contains(q)) return true;
      if (m.senderEmail.toLowerCase().contains(q)) return true;
      if (m.subject.toLowerCase().contains(q)) return true;
      if (m.cleanBody.isNotEmpty && m.cleanBody.toLowerCase().contains(q)) return true;
      if (m.attachments.any((f) => f.toLowerCase().contains(q))) return true;
      return false;
    }).toList();
  }
  List<MailDraft> _drafts = [];

  Future<void> _saveDraft(MailDraft draft) async {
    setState(() {
      final idx = _drafts.indexWhere((d) => d.id == draft.id);
      if (idx != -1) {
        _drafts[idx] = draft;
      } else {
        _drafts.insert(0, draft);
      }
    });
    await StorageService.saveDrafts(_drafts);
  }

  Future<void> _deleteDraft(String draftId) async {
    setState(() => _drafts.removeWhere((d) => d.id == draftId));
    await StorageService.saveDrafts(_drafts);
  }

  void _openDrafts() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DraftsScreen(
          drafts: _drafts,
          accounts: _accounts,
          savedContacts: _contacts,
          historyContacts: _historyContacts,
          onSaveDraft: _saveDraft,
          onDeleteDraft: _deleteDraft,
        ),
      ),
    );
  }
  List<dynamic> _buildDisplayItems(List<CleanEmail> emails) {
    final sorted = List<CleanEmail>.from(emails)..sort((a, b) => b.date.compareTo(a.date));
    if (!_groupBySender) return sorted;

    final Map<String, List<CleanEmail>> groups = {};
    for (final mail in sorted) {
      final key = mail.senderEmail.trim().toLowerCase();
      groups.putIfAbsent(key, () => []).add(mail);
    }

    _senderOrder.removeWhere((key) => !groups.containsKey(key));
    final newKeys = groups.keys.where((k) => !_senderOrder.contains(k)).toList()
      ..sort((a, b) => groups[b]!.first.date.compareTo(groups[a]!.first.date));
    if (newKeys.isNotEmpty) _senderOrder.insertAll(0, newKeys);

    final List<dynamic> result = [];
    for (final key in _senderOrder) {
      final group = groups[key]!;
      final first = group.first;
      final title = first.senderName.isNotEmpty ? first.senderName : first.senderEmail;
      final subtitle = first.senderName.isNotEmpty && first.senderName != first.senderEmail ? first.senderEmail : '';
      final unreadCount = group.where((m) => !m.isRead).length;
      final isExpanded = _expandedSenders.contains(key);

      result.add(_SenderHeader(key, title, subtitle, group.length, unreadCount, isExpanded));
      if (isExpanded) result.addAll(group);
    }
    return result;
  }

  @override
  void initState() {
    super.initState();
    _initData();
  }
  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }
  bool _applyFolderTtl(List<CleanEmail> emails, List<VirtualFolder> folders) {
    final now = DateTime.now();
    final sentFolder = folders.where((f) => f.id == 'sent').firstOrNull;
    final sentTtl = sentFolder?.ttlDays ?? 30;

    bool changed = false;
    if (sentTtl > 0) {
      final expiredSent = emails
          .where((m) => m.folderId == 'sent' && now.difference(m.date).inDays >= sentTtl)
          .toList();
      if (expiredSent.isNotEmpty) {
        for (final m in expiredSent) {
          StorageService.deleteEmailBody(m);
        }
        emails.removeWhere((m) => expiredSent.contains(m));
        changed = true;
      }
    }

    final ttlMap = <String, int>{};
    for (final f in folders) {
      if (f.ttlDays > 0 && f.id != 'all' && f.id != 'trash' && f.id != 'sent') {
        ttlMap[f.id] = f.ttlDays;
      }
    }
    if (ttlMap.isEmpty) return changed;

    for (final m in emails) {
      final ttl = ttlMap[m.folderId];
      if (ttl != null && now.difference(m.date).inDays >= ttl) {
        m.folderId = 'trash';
        m.sliceTags.clear();
        _deletedUids.add('${m.account}_${m.uid}');
        changed = true;
      }
    }
    return changed;
  }
  Future<void> _initData() async {
    final accs = await StorageService.loadAccounts();
    final flds = await StorageService.loadFolders();
    final dels = await StorageService.loadDeletedUids();
    final tree = await StorageService.loadMenuTree();
    final cachedEmails = await StorageService.loadEmails();
    final savedContacts = await StorageService.loadContacts();
    final savedDrafts = await StorageService.loadDrafts();

    for (final m in cachedEmails) {
      if (dels.contains('${m.account}_${m.uid}')) m.folderId = 'trash';
    }
    RuleEngine.applyRulesToEmails(cachedEmails, flds);
    final ttlMoved = _applyFolderTtl(cachedEmails, flds);
    if (ttlMoved) {
      StorageService.saveDeletedUids(dels);
      StorageService.saveEmails(cachedEmails);
    }
    setState(() {
      _accounts = accs;
      _folders = flds;
      _deletedUids = dels;
      _menuTree = tree;
      _allEmails = cachedEmails;
      _contacts = savedContacts;
      _drafts = savedDrafts;
      _rebuildHistoryContacts();
    });
    if (_accounts.isNotEmpty) _syncAll();
  }

  void _openAccounts() {
    Navigator.push(context, MaterialPageRoute(
      builder: (_) => AccountsScreen(
        accounts: _accounts,
        onChanged: () {
          final activeEmails = _accounts.map((a) => a.email).toSet();
          setState(() => _allEmails.removeWhere((e) => !activeEmails.contains(e.account)));
          StorageService.saveEmails(_allEmails);
        },
      ),
    ));
  }

  void _openContacts() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ContactsScreen(
          contacts: _contacts,
          onChanged: () => setState(() => _rebuildHistoryContacts()),
        ),
      ),
    );
  }

  Future<bool> _addContact(MailContact contact) async {
    final exists = _contacts.any((c) => c.email.trim().toLowerCase() == contact.email.trim().toLowerCase());
    if (exists) return false;
    setState(() {
      _contacts.add(contact);
      _rebuildHistoryContacts();
    });
    await StorageService.saveContacts(_contacts);
    return true;
  }
  Future<void> _syncSent() async {
    if (_accounts.isEmpty) return;
    final sentFolder = _folders.where((f) => f.id == 'sent').firstOrNull;
    final days = (sentFolder != null && sentFolder.ttlDays > 0) ? sentFolder.ttlDays : 30;
    bool added = false;

    for (final acc in _accounts) {
      final knownSentUids = _allEmails
          .where((e) => e.account == acc.email && e.folderId == 'sent')
          .map((e) => e.uid)
          .toSet();
      final fresh = await MailService.syncSentDelta(acc, knownSentUids, daysBack: days);
      if (fresh.isNotEmpty) {
        _allEmails.addAll(fresh);
        added = true;
      }
    }

    if (added && mounted) {
      _applyFolderTtl(_allEmails, _folders);
      _allEmails.sort((a, b) => b.date.compareTo(a.date));
      _senderOrder.clear();
      setState(() {});
      await StorageService.saveEmails(_allEmails);
    }
  }

  void _openCompose() {
    if (_accounts.isEmpty) {
      _openAccounts();
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ComposeScreen(
          accounts: _accounts,
          savedContacts: _contacts,
          historyContacts: _historyContacts,
          onSaveDraft: _saveDraft,
          onSent: () {
            Future.delayed(const Duration(seconds: 2), () {
              if (mounted) _syncSent();
            });
          },
        ),
      ),
    );
  }
  void _moveToTrash(CleanEmail email) {
    setState(() {
      email.folderId = 'trash';
      email.sliceTags.clear();
      _deletedUids.add('${email.account}_${email.uid}');
    });
    StorageService.saveDeletedUids(_deletedUids);
    StorageService.saveEmails(_allEmails);
  }

  void _restoreFromTrash(CleanEmail email) {
    setState(() {
      email.folderId = 'all';
      _deletedUids.remove('${email.account}_${email.uid}');
      RuleEngine.applyRulesToEmails([email], _folders);
    });
    StorageService.saveDeletedUids(_deletedUids);
    StorageService.saveEmails(_allEmails);
  }

  Future<void> _syncAll() async {
    if (_accounts.isEmpty) {
      _openAccounts();
      return;
    }
    setState(() => _isLoading = true);
    try {
      bool changed = false;
      for (final acc in _accounts) {
        final accEmails = _allEmails.where((e) => e.account == acc.email).toList();
        final knownUids = accEmails.map((e) => e.uid).toSet();

        final delta = await MailService.syncDelta(acc, knownUids);
        final List<CleanEmail> newMails = delta['new'];
        final Map<String, bool> flags = delta['flags'];

        for (final m in accEmails) {
          if (flags.containsKey(m.uid) && m.isRead != flags[m.uid]) {
            m.isRead = flags[m.uid]!;
            changed = true;
          }
          if (m.isRead) m.sliceTags.remove('unread'); else if (m.folderId != 'trash') m.sliceTags.add('unread');
        }

        if (newMails.isNotEmpty) {
          for (final m in newMails) {
            if (_deletedUids.contains('${m.account}_${m.uid}')) m.folderId = 'trash';
          }
          RuleEngine.applyRulesToEmails(newMails, _folders);
          for (final m in newMails) {
            if (m.folderId == 'trash') _deletedUids.add('${m.account}_${m.uid}');
          }
          _allEmails.addAll(newMails);
          changed = true;
        }
      }
      final sentFolder = _folders.where((f) => f.id == 'sent').firstOrNull;
      final sentDays = (sentFolder != null && sentFolder.ttlDays > 0) ? sentFolder.ttlDays : 30;
      for (final acc in _accounts) {
        final knownSentUids = _allEmails
            .where((e) => e.account == acc.email && e.folderId == 'sent')
            .map((e) => e.uid)
            .toSet();
        final newSent = await MailService.syncSentDelta(acc, knownSentUids, daysBack: sentDays);
        if (newSent.isNotEmpty) {
          _allEmails.addAll(newSent);
          changed = true;
        }
      }
      if (changed) {
        _applyFolderTtl(_allEmails, _folders);
        _allEmails.sort((a, b) => b.date.compareTo(a.date));
        _senderOrder.clear();
        _rebuildHistoryContacts();
        setState(() {});
        await StorageService.saveDeletedUids(_deletedUids);
        await StorageService.saveEmails(_allEmails);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка: $e'), duration: const Duration(seconds: 7)));
      }
    } finally {
      setState(() => _isLoading = false);
    }
  }
  Future<void> _loadOlder() async {
    if (_accounts.isEmpty || _isLoading) return;
    setState(() => _isLoading = true);
    try {
      final existingKeys = _allEmails.map((e) => '${e.account}_${e.uid}').toSet();
      final List<CleanEmail> older = [];

      for (final acc in _accounts) {
        final accMails = _allEmails.where((e) => e.account == acc.email).toList();
        if (accMails.isEmpty) continue;
        final minUid = accMails.map((e) => int.tryParse(e.uid) ?? 0).reduce((a, b) => a < b ? a : b);
        if (minUid > 1) {
          final fetched = await MailService.fetchHeaders(acc, limit: 100, beforeUid: minUid);
          for (final m in fetched) {
            final key = '${m.account}_${m.uid}';
            if (!existingKeys.contains(key)) {
              if (_deletedUids.contains(key)) m.folderId = 'trash';
              older.add(m);
            }
          }
        }
      }
      if (older.isNotEmpty) {
        RuleEngine.applyRulesToEmails(older, _folders);
        for (final m in older) {
          if (m.folderId == 'trash') _deletedUids.add('${m.account}_${m.uid}');
        }
        setState(() {
          _allEmails.addAll(older);
          _allEmails.sort((a, b) => b.date.compareTo(a.date));
          _rebuildHistoryContacts();
        });
        await StorageService.saveDeletedUids(_deletedUids);
        await StorageService.saveEmails(_allEmails);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Загружено еще ${older.length} заголовков')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка: $e')));
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _emptyTrash() async {
    final trashMails = _allEmails.where((e) => e.folderId == 'trash').toList();
    if (trashMails.isEmpty) return;

    setState(() => _isLoading = true);
    final Map<String, List<String>> byAccount = {};
    for (final mail in trashMails) {
      byAccount.putIfAbsent(mail.account, () => []).add(mail.uid);
      _deletedUids.remove('${mail.account}_${mail.uid}');
    }

    for (final entry in byAccount.entries) {
      final cfg = _accounts.where((a) => a.email == entry.key).firstOrNull;
      if (cfg != null) await MailService.deleteBatch(cfg, entry.value);
    }

    await StorageService.saveDeletedUids(_deletedUids);
    setState(() {
      _allEmails.removeWhere((e) => e.folderId == 'trash');
      _isLoading = false;
    });
    await StorageService.saveEmails(_allEmails);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Корзина очищена на сервере')));
  }
  Future<void> _markFolderRead(VirtualFolder folder) async {
    final unread = _allEmails.where((e) => e.folderId == folder.id && !e.isRead).toList();
    if (unread.isEmpty) return;

    final Map<String, List<String>> byAccount = {};
    setState(() {
      for (final m in unread) {
        m.isRead = true;
        m.sliceTags.remove('unread');
        byAccount.putIfAbsent(m.account, () => []).add(m.uid);
      }
    });
    StorageService.saveEmails(_allEmails);

    for (final entry in byAccount.entries) {
      final cfg = _accounts.where((a) => a.email == entry.key).firstOrNull;
      if (cfg != null) {
        await MailService.setFlagsBatch(cfg, entry.value, r'\Seen');
      }
    }
  }

  void _showFolderTtlDialog(int index) {
    final folder = _folders[index];
    final ctrl = TextEditingController(text: folder.ttlDays.toString());
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Срок жизни: «${folder.name}»'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Хранить дней (0 — бессрочно)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(
            onPressed: () {
              final days = (int.tryParse(ctrl.text.trim()) ?? 0).clamp(0, 36500);
              Navigator.pop(ctx);
              setState(() {
                _folders[index] = VirtualFolder(
                  id: folder.id,
                  name: folder.name,
                  hideFromInbox: folder.hideFromInbox,
                  isEnabled: folder.isEnabled,
                  rules: folder.rules,
                  ttlDays: days,
                );
                _applyFolderTtl(_allEmails, _folders);
              });
              StorageService.saveFolders(_folders);
              StorageService.saveDeletedUids(_deletedUids);
              StorageService.saveEmails(_allEmails);
              if (folder.id == 'sent') _syncSent();
            },
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
  }

    void _showFolderActions(int index) {
      final folder = _folders[index];
      final isInbox = folder.id == 'all';
      final isSent = folder.id == 'sent';
      showModalBottomSheet(
        context: context,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(folder.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
              const Divider(height: 1),
              if (!isSent)
                ListTile(
                  leading: const Icon(Icons.done_all),
                  title: const Text('Прочитать всё'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _markFolderRead(folder);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.create_new_folder_outlined),
                title: const Text('Создать папку'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showNewFolderDialog();
                },
              ),
              if (!isInbox) ...[
                ListTile(
                  leading: const Icon(Icons.auto_delete_outlined),
                  title: const Text('Срок жизни писем'),
                  subtitle: Text(folder.ttlDays > 0 ? '${folder.ttlDays} дн.' : 'Бессрочно'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showFolderTtlDialog(index);
                  },
                ),
                if (!isSent)
                  ListTile(
                    leading: const Icon(Icons.delete_outline, color: Colors.red),
                    title: const Text('Удалить папку', style: TextStyle(color: Colors.red)),
                    onTap: () {
                      Navigator.pop(ctx);
                      _confirmDeleteFolder(index);
                    },
                  ),
              ],
            ],
          ),
        ),
      );
    }

  void _confirmDeleteFolder(int index) {
    final folder = _folders[index];
    if (folder.id == 'all' || folder.id == 'trash') return;

    final node = _menuTree.where((n) => n.folderId == folder.id).firstOrNull;
    final idsToRemove = {folder.id, ...?node?.childIds};
    final subCount = idsToRemove.length - 1;
    final affectedEmails = _allEmails.where((e) => idsToRemove.contains(e.folderId)).toList();
    final subNote = subCount > 0 ? ' (и вложенных папок: $subCount)' : '';

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить «${folder.name}»$subNote?'),
        content: Text('Писем в папке и подпапках: ${affectedEmails.length}. Что сделать с письмами?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              setState(() {
                for (final m in _allEmails) {
                  if (idsToRemove.contains(m.folderId)) m.folderId = 'all';
                  m.sliceTags.removeWhere((t) => idsToRemove.contains(t));
                }
                _folders.removeWhere((f) => idsToRemove.contains(f.id));
                _menuTree.removeWhere((n) => idsToRemove.contains(n.folderId));
                for (final n in _menuTree) {
                  n.childIds.removeWhere((cId) => idsToRemove.contains(cId));
                }
                _selectedFolderIdx = 0;
              });
              StorageService.saveFolders(_folders);
              StorageService.saveMenuTree(_menuTree);
              StorageService.saveEmails(_allEmails);
            },
            child: const Text('Во Входящие'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              for (final m in affectedEmails) {
                _moveToTrash(m);
              }
              setState(() {
                _folders.removeWhere((f) => idsToRemove.contains(f.id));
                _menuTree.removeWhere((n) => idsToRemove.contains(n.folderId));
                for (final n in _menuTree) {
                  n.childIds.removeWhere((cId) => idsToRemove.contains(cId));
                }
                _selectedFolderIdx = 0;
              });
              StorageService.saveFolders(_folders);
              StorageService.saveMenuTree(_menuTree);
            },
            child: const Text('В Корзину'),
          ),
        ],
      ),
    );
  }
  void _saveOrUpdateFolder(VirtualFolder folder, bool isUpdate) {
    setState(() {
      if (isUpdate) {
        final idx = _folders.indexWhere((f) => f.id == folder.id);
        if (idx != -1) {
          final oldTtl = _folders[idx].ttlDays;
          _folders[idx] = (folder.ttlDays == 0 && oldTtl > 0)
              ? VirtualFolder(
                  id: folder.id,
                  name: folder.name,
                  hideFromInbox: folder.hideFromInbox,
                  isEnabled: folder.isEnabled,
                  rules: folder.rules,
                  ttlDays: oldTtl,
                )
              : folder;
        }
        if (!folder.hideFromInbox) {
          _menuTree.removeWhere((n) => n.folderId == folder.id);
          for (final n in _menuTree) {
            n.childIds.remove(folder.id);
          }
        } else if (!_menuTree.any((n) => n.folderId == folder.id || n.childIds.contains(folder.id))) {
          _menuTree.add(MenuNode(folderId: folder.id));
        }
      } else {
        _folders.insert(_folders.length - 1, folder);
        if (folder.hideFromInbox) {
          _menuTree.add(MenuNode(folderId: folder.id));
        }
      }
      RuleEngine.applyRulesToEmails(_allEmails, _folders, recheckFolderId: isUpdate ? folder.id : null);
      for (final m in _allEmails) {
        if (m.folderId == 'trash') _deletedUids.add('${m.account}_${m.uid}');
      }
    });
    StorageService.saveDeletedUids(_deletedUids);
    StorageService.saveFolders(_folders);
    StorageService.saveMenuTree(_menuTree);
    StorageService.saveEmails(_allEmails);
  }

  void _openRulesEditor() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RulesManagerScreen(
          folders: _folders,
          onSaveFolder: _saveOrUpdateFolder,
          onDeleteFolder: (folder) {
            final idx = _folders.indexWhere((f) => f.id == folder.id);
            if (idx != -1) _confirmDeleteFolder(idx);
          },
        ),
      ),
    );
  }

  void _openMenuEditor() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MenuEditorScreen(
          folders: _folders,
          menuTree: _menuTree,
          onSave: (updatedTree) {
            setState(() => _menuTree = updatedTree);
            StorageService.saveMenuTree(_menuTree);
          },
        ),
      ),
    );
  }

  void _openSettings() {
    final rulesCount = _folders.where((f) => f.id != 'all' && f.id != 'sent' && f.rules.isNotEmpty).length;
    final vipCount = _contacts.where((c) => c.notify).length;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          accountsCount: _accounts.length,
          rulesCount: rulesCount,
          vipContactsCount: vipCount,
          onOpenAccounts: _openAccounts,
          onOpenRules: _openRulesEditor,
          onOpenMenuTree: _openMenuEditor,
          onClearCache: () async {
            await StorageService.clearCache(_allEmails);
            if (mounted) setState(() {});
          },
          onBackupRestored: _initData,
        ),
      ),
    );
  }
  @override
  Widget build(BuildContext context) {
    if (_selectedFolderIdx >= _folders.length) _selectedFolderIdx = 0;
    final currentFolder = _folders[_selectedFolderIdx];
    final isTrash = currentFolder.id == 'trash';
    final isInbox = currentFolder.id == 'all';
    final isSent = currentFolder.id == 'sent';
    final baseEmails = (_isSearching && _searchEverywhere)
        ? _allEmails.where((e) => e.folderId != 'trash').toList()
        : RuleEngine.filterEmails(_allEmails, currentFolder);
    final visibleEmails = _applySearchFilter(baseEmails);
    final displayItems = _buildDisplayItems(visibleEmails);
    final selectedList = _selectedEmails;
    final selectedCount = selectedList.length;

    return Scaffold(
      appBar: AppBar(
        leading: _isSelectionMode
            ? IconButton(
                icon: const Icon(Icons.close),
                tooltip: 'Снять выделение',
                onPressed: _clearSelection,
              )
            : null,
        title: _isSearching
            ? TextField(
                controller: _searchCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Поиск по письмам...',
                  border: InputBorder.none,
                ),
                onChanged: (_) => setState(() {}),
              )
            : Text(
                _isSelectionMode ? 'Выбрано: $selectedCount' : currentFolder.name,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
        actions: [
          if (_isSearching) ...[
            TextButton(
              onPressed: () => setState(() => _searchEverywhere = !_searchEverywhere),
              child: Text(_searchEverywhere ? 'Везде' : 'В папке'),
            ),
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'Закрыть поиск',
              onPressed: () => setState(() {
                _searchCtrl.clear();
                _isSearching = false;
              }),
            ),
          ] else ...[
            IconButton(
              icon: Icon(_groupBySender ? Icons.sort : Icons.people_alt_outlined),
              tooltip: _groupBySender ? 'Сортировать по дате' : 'Группировать по отправителю',
              onPressed: () => setState(() {
                _groupBySender = !_groupBySender;
                _senderOrder.clear();
                _expandedSenders.clear();
              }),
            ),
            if (isTrash && visibleEmails.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.delete_forever),
                tooltip: 'Очистить корзину',
                onPressed: _emptyTrash,
              ),
            if (!_isSelectionMode)
              IconButton(
                icon: const Icon(Icons.sync),
                tooltip: 'Обновить',
                onPressed: _syncAll,
              ),
            PopupMenuButton<String>(
              tooltip: 'Действия',
              icon: Badge(
                isLabelVisible: selectedCount > 0,
                label: Text('$selectedCount'),
                child: const Icon(Icons.more_vert),
              ),
              onSelected: (action) {
                if (action == 'search') {
                  setState(() => _isSearching = true);
                  _preloadCachedBodiesForSearch();
                } else if (action == 'select_all') {
                  setState(() {
                    for (final m in visibleEmails) {
                      _selectedKeys.add(_mailKey(m));
                    }
                  });
                } else if (action == 'read') {
                  _markEmailsRead(selectedList);
                  _clearSelection();
                } else if (action == 'move') {
                  final toMove = List<CleanEmail>.from(selectedList);
                  _clearSelection();
                  _showMoveToFolderSheet(toMove);
                } else if (action == 'rule' && selectedCount == 1) {
                  final single = selectedList.first;
                  _clearSelection();
                  showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => RuleBuilderSheet(
                      sourceEmail: single,
                      existingFolders: _folders
                          .where((f) => f.id != 'all' && f.id != 'sent' && (f.id == 'trash' || f.hideFromInbox))
                          .toList(),
                      onSave: _saveOrUpdateFolder,
                    ),
                  );
                } else if (action == 'delete') {
                  final count = selectedList.length;
                  _moveEmailsToTrash(selectedList);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Перемещено в Корзину: $count'),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                }
              },
              itemBuilder: (ctx) => [
                const PopupMenuItem(
                  value: 'search',
                  child: ListTile(
                    leading: Icon(Icons.search),
                    title: Text('Поиск'),
                    contentPadding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                  ),
                ),
                PopupMenuItem(
                  value: 'select_all',
                  enabled: visibleEmails.isNotEmpty,
                  child: const ListTile(
                    leading: Icon(Icons.select_all),
                    title: Text('Выбрать все'),
                    contentPadding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                  ),
                ),
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: 'read',
                  enabled: selectedCount > 0 && !isSent,
                  child: const ListTile(
                    leading: Icon(Icons.done_all),
                    title: Text('Прочитать'),
                    contentPadding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                  ),
                ),
                PopupMenuItem(
                  value: 'move',
                  enabled: selectedCount > 0 && !isSent,
                  child: const ListTile(
                    leading: Icon(Icons.drive_file_move_outline),
                    title: Text('Переместить в папку'),
                    contentPadding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                  ),
                ),
                PopupMenuItem(
                  value: 'rule',
                  enabled: selectedCount == 1 && !isTrash && !isSent,
                  child: const ListTile(
                    leading: Icon(Icons.auto_fix_high),
                    title: Text('Создать правило'),
                    contentPadding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  enabled: selectedCount > 0 && !isTrash && !isSent,
                  child: const ListTile(
                    leading: Icon(Icons.delete_outline),
                    title: Text('Удалить'),
                    contentPadding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
      drawer: _buildDrawer(),
      floatingActionButton: AnimatedSlide(
        duration: const Duration(milliseconds: 200),
        offset: _showComposeFab ? Offset.zero : const Offset(0, 2),
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: _showComposeFab ? 1 : 0,
          child: FloatingActionButton(
            onPressed: _showComposeFab ? _openCompose : null,
            tooltip: 'Написать письмо',
            child: const Icon(Icons.edit_square),
          ),
        ),
      ),
      body: Column(
        children: [
          if (_isLoading) const LinearProgressIndicator(),
          Expanded(
            child: displayItems.isEmpty
                ? Center(child: Text(isTrash ? 'Корзина пуста' : 'Нет писем'))
                : NotificationListener<UserScrollNotification>(
                    onNotification: (notification) {
                      if (notification.direction == ScrollDirection.reverse && _showComposeFab) {
                        setState(() => _showComposeFab = false);
                      } else if (notification.direction == ScrollDirection.forward && !_showComposeFab) {
                        setState(() => _showComposeFab = true);
                      }
                      return false;
                    },
                    child: ListView.separated(
                      itemCount: displayItems.length + (isInbox && !_isSearching ? 1 : 0),
                      separatorBuilder: (_, idx) {
                        if (idx < displayItems.length && displayItems[idx] is _SenderHeader) {
                          final header = displayItems[idx] as _SenderHeader;
                          if (header.isExpanded) return const SizedBox.shrink();
                        }
                        return const Divider(height: 1);
                      },
                      itemBuilder: (ctx, i) {
                        if (i == displayItems.length) {
                          return Padding(
                            padding: const EdgeInsets.all(16),
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.history),
                              label: const Text('Загрузить еще 100 из архива'),
                              onPressed: _isLoading ? null : _loadOlder,
                            ),
                          );
                        }
                        final item = displayItems[i];
                        if (item is _SenderHeader) return _buildGroupHeader(item);
                        return _buildEmailTile(item as CleanEmail, isTrash);
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
  Widget _buildDrawer() {
    final inboxIdx = _folders.indexWhere((f) => f.id == 'all');
    final sentIdx = _folders.indexWhere((f) => f.id == 'sent');
    final trashIdx = _folders.indexWhere((f) => f.id == 'trash');
    final hidingMap = <String, int>{};
    final tagIndices = <int>[];

    final totalByFolder = <String, int>{};
    final unreadByFolder = <String, int>{};
    final totalByTag = <String, int>{};

    for (final m in _allEmails) {
      totalByFolder[m.folderId] = (totalByFolder[m.folderId] ?? 0) + 1;
      if (!m.isRead) {
        unreadByFolder[m.folderId] = (unreadByFolder[m.folderId] ?? 0) + 1;
      }
      if (m.folderId != 'trash') {
        for (final tag in m.sliceTags) {
          totalByTag[tag] = (totalByTag[tag] ?? 0) + 1;
        }
      }
    }

    for (int i = 0; i < _folders.length; i++) {
      final f = _folders[i];
      if (f.id == 'all' || f.id == 'trash' || f.id == 'sent') continue;
      if (f.hideFromInbox) {
        hidingMap[f.id] = i;
      } else if (f.isEnabled) {
        tagIndices.add(i);
      }
    }

    final seenIds = <String>{};
    final treeWidgets = <Widget>[
      if (inboxIdx != -1)
        _buildDrawerFolderTile(
          inboxIdx,
          totalCount: totalByFolder['all'] ?? 0,
          unreadCount: unreadByFolder['all'] ?? 0,
        ),
    ];

    for (final node in _menuTree) {
      final pIdx = hidingMap[node.folderId];
      if (pIdx == null || seenIds.contains(node.folderId)) continue;
      seenIds.add(node.folderId);
      treeWidgets.add(_buildDrawerFolderTile(
        pIdx,
        level: 1,
        totalCount: totalByFolder[node.folderId] ?? 0,
        unreadCount: unreadByFolder[node.folderId] ?? 0,
      ));
      for (final cId in node.childIds) {
        final cIdx = hidingMap[cId];
        if (cIdx != null && !seenIds.contains(cId)) {
          seenIds.add(cId);
          treeWidgets.add(_buildDrawerFolderTile(
            cIdx,
            level: 2,
            totalCount: totalByFolder[cId] ?? 0,
            unreadCount: unreadByFolder[cId] ?? 0,
          ));
        }
      }
    }

    for (final entry in hidingMap.entries) {
      if (!seenIds.contains(entry.key)) {
        treeWidgets.add(_buildDrawerFolderTile(
          entry.value,
          level: 1,
          totalCount: totalByFolder[entry.key] ?? 0,
          unreadCount: unreadByFolder[entry.key] ?? 0,
        ));
      }
    }
    return Drawer(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 16, 4),
              child: Text('Папки', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            ),
            Expanded(
              child: ListView(
                children: [
                  ...treeWidgets,
                  if (tagIndices.isNotEmpty) const Divider(height: 12, indent: 16, endIndent: 16),
                  ...tagIndices.map((idx) => _buildDrawerFolderTile(
                        idx,
                        totalCount: totalByTag[_folders[idx].id] ?? 0,
                      )),
                  if (trashIdx != -1) ...[
                    const Divider(height: 12, indent: 16, endIndent: 16),
                    _buildDrawerFolderTile(
                      trashIdx,
                      totalCount: totalByFolder['trash'] ?? 0,
                    ),
                  ],
                ],
              ),
            ),
            const Divider(),
            if (sentIdx != -1)
              _buildDrawerFolderTile(
                sentIdx,
                totalCount: totalByFolder['sent'] ?? 0,
              ),
            ListTile(
              leading: const Icon(Icons.drafts_outlined),
              title: Text('Черновики (${_drafts.length})'),
              onTap: () {
                Navigator.pop(context);
                _openDrafts();
              },
            ),
            ListTile(
              leading: const Icon(Icons.contact_page_outlined),
              title: Text('Адресная книга (${_contacts.length})'),
              onTap: () {
                Navigator.pop(context);
                _openContacts();
              },
            ),
            ListTile(
              leading: const Icon(Icons.settings_outlined),
              title: const Text('Настройки'),
              onTap: () {
                Navigator.pop(context);
                _openSettings();
              },
            ),
          ],
        ),
      ),
    );
  }
    void _showNewFolderDialog() {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Новая папка'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Введите название папки', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(
            onPressed: () {
              final name = ctrl.text.trim();
              Navigator.pop(ctx);
              if (name.isEmpty) return;
              final exists = _folders.any((f) => f.name.trim().toLowerCase() == name.toLowerCase());
              if (exists) return;
              _saveOrUpdateFolder(
                VirtualFolder(id: DateTime.now().millisecondsSinceEpoch.toString(), name: name),
                false,
              );
            },
            child: const Text('ОК'),
          ),
        ],
      ),
    );
  }

  void _showMoveToFolderSheet(List<CleanEmail> emailsToMove) {
    if (emailsToMove.isEmpty) return;
    final targetFolders = [
      ..._folders.where((f) => f.id == 'all'),
      ..._folders.where((f) => f.id == 'trash'),
      ..._folders.where((f) => f.id != 'all' && f.id != 'trash' && f.id != 'sent' && f.hideFromInbox),
    ];
    final currentSingleId = emailsToMove.length == 1 ? emailsToMove.first.folderId : null;

    showModalBottomSheet(
      context: context,
      builder: (listCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                emailsToMove.length == 1
                    ? 'Переместить в папку'
                    : 'Переместить писем (${emailsToMove.length}) в папку',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: targetFolders.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final f = targetFolders[i];
                  final icon = f.id == 'trash'
                      ? Icons.delete_outline
                      : (f.id == 'all' ? Icons.inbox_outlined : Icons.folder_outlined);
                  return ListTile(
                    leading: Icon(icon),
                    title: Text(f.name),
                    trailing: currentSingleId == f.id ? const Icon(Icons.check) : null,
                    onTap: () {
                      Navigator.pop(listCtx);
                      if (f.id == 'trash') {
                        for (final mail in emailsToMove) {
                          _moveToTrash(mail);
                        }
                      } else {
                        setState(() {
                          for (final mail in emailsToMove) {
                            mail.folderId = f.id;
                            _deletedUids.remove('${mail.account}_${mail.uid}');
                          }
                        });
                        StorageService.saveDeletedUids(_deletedUids);
                        StorageService.saveEmails(_allEmails);
                      }
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showEmailActions(CleanEmail email) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.auto_fix_high),
              title: const Text('Создать правило по этому письму'),
              onTap: () {
                Navigator.pop(ctx);
                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => RuleBuilderSheet(
                    sourceEmail: email,
                    existingFolders: _folders.where((f) => f.id != 'all' && (f.id == 'trash' || f.hideFromInbox)).toList(),
                    onSave: _saveOrUpdateFolder,
                  ),
                );
              },
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.drive_file_move_outline),
              title: const Text('Поместить письмо в папку'),
              onTap: () {
                Navigator.pop(ctx);
                _showMoveToFolderSheet([email]);
              },
            ),
          ],
        ),
      ),
    );
  }

  String _formatShortDate(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    if (local.year == now.year && local.month == now.month && local.day == now.day) {
      return '${two(local.hour)}:${two(local.minute)}';
    }
    if (local.year == now.year) {
      return '${two(local.day)}.${two(local.month)}';
    }
    return '${two(local.day)}.${two(local.month)}.${local.year.toString().substring(2)}';
  }

  Widget _buildDrawerFolderTile(
    int index, {
    int level = 0,
    required int totalCount,
    int unreadCount = 0,
  }) {
    final f = _folders[index];
    final isSelected = index == _selectedFolderIdx;
    final cs = Theme.of(context).colorScheme;
    final isChild = level > 0;
    final isInboxOrSub = f.id == 'all' || f.hideFromInbox;
    final hasUnread = isInboxOrSub && unreadCount > 0;

    final IconData icon;
    if (f.id == 'trash') {
      icon = Icons.delete_outline;
    } else if (f.id == 'sent') {
      icon = isSelected ? Icons.send : Icons.send_outlined;
    } else if (f.id == 'all') {
      icon = isSelected ? Icons.inbox : Icons.inbox_outlined;
    } else if (f.id == 'unread') {
      icon = Icons.mark_email_unread_outlined;
    } else if (!f.hideFromInbox) {
      icon = Icons.label_outline;
    } else {
      icon = isSelected ? Icons.folder : Icons.folder_outlined;
    }

    final Color? highlightColor = (!isSelected && hasUnread)
        ? (Theme.of(context).brightness == Brightness.dark
            ? Colors.amber.shade400
            : Colors.amber.shade800)
        : null;

    final countText = hasUnread ? '$unreadCount/$totalCount' : '$totalCount';

    return ListTile(
      dense: isChild,
      contentPadding: EdgeInsets.only(left: 16.0 + level * 20.0, right: 16),
      selected: isSelected,
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isChild)
            Text(
              '└─ ',
              style: TextStyle(
                color: highlightColor ?? cs.outline,
                fontWeight: FontWeight.bold,
              ),
            ),
          Icon(icon, size: isChild ? 20 : 24, color: highlightColor),
        ],
      ),
      title: Text(
        f.name,
        style: TextStyle(
          fontWeight: (f.id == 'all' || isSelected || hasUnread) ? FontWeight.bold : FontWeight.normal,
          color: highlightColor,
        ),
      ),
      trailing: Text(
        countText,
        style: TextStyle(
          fontWeight: hasUnread ? FontWeight.bold : FontWeight.normal,
          color: highlightColor,
        ),
      ),
      onTap: () {
        setState(() {
          _selectedFolderIdx = index;
          _isSearching = false;
          _searchCtrl.clear();
        });
        Navigator.pop(context);
      },
      onLongPress: (f.id == 'trash' || !f.hideFromInbox)
          ? null
          : () {
              Navigator.pop(context);
              _showFolderActions(index);
            },
    );
  }

  Widget _buildGroupHeader(_SenderHeader header) {
    final cs = Theme.of(context).colorScheme;
    final hasUnread = header.unreadCount > 0;
    final currentFolder = _folders[_selectedFolderIdx];
    final isTrash = currentFolder.id == 'trash';
    final isSent = currentFolder.id == 'sent';

    final groupMails = RuleEngine.filterEmails(_allEmails, currentFolder)
        .where((m) => m.senderEmail.trim().toLowerCase() == header.key)
        .toList();
    final selectedInGroup = groupMails.where((m) => _selectedKeys.contains(_mailKey(m))).length;
    final allSelected = groupMails.isNotEmpty && selectedInGroup == groupMails.length;
    final someSelected = selectedInGroup > 0 && !allSelected;

    final rowContent = InkWell(
      onLongPress: () => _toggleGroupSelection(groupMails),
      onTap: () {
        if (_isSelectionMode) {
          _toggleGroupSelection(groupMails);
        } else {
          setState(() {
            if (header.isExpanded) {
              _expandedSenders.remove(header.key);
            } else {
              _expandedSenders.add(header.key);
            }
          });
        }
      },
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 12, 16, 12),
        color: allSelected
            ? cs.primaryContainer.withOpacity(0.55)
            : hasUnread
                ? cs.primaryContainer.withOpacity(0.32)
                : cs.surfaceContainerHighest.withOpacity(0.55),
        child: Row(
          children: [
            if (_isSelectionMode) ...[
              Icon(
                allSelected
                    ? Icons.check_box
                    : (someSelected ? Icons.indeterminate_check_box : Icons.check_box_outline_blank),
                size: 20,
                color: cs.primary,
              ),
              const SizedBox(width: 8),
            ] else ...[
              if (hasUnread)
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(color: cs.primary, shape: BoxShape.circle),
                ),
              Icon(
                header.isExpanded ? Icons.expand_more : Icons.chevron_right,
                size: 20,
                color: cs.primary,
              ),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text(
                header.subtitle.isEmpty ? header.title : '${header.title} (${header.subtitle})',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: cs.primary),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: hasUnread ? cs.primary : cs.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                hasUnread ? '${header.unreadCount} / ${header.count}' : '${header.count}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: hasUnread ? cs.onPrimary : cs.onPrimaryContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    if (isTrash || isSent || _isSelectionMode) return rowContent;

    return Dismissible(
      key: Key('group_${currentFolder.id}_${header.key}'),
      direction: DismissDirection.horizontal,
      background: Container(
        color: Colors.green,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 20),
        child: const Icon(Icons.done_all, color: Colors.white),
      ),
      secondaryBackground: Container(
        color: Colors.orange,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          await _markEmailsRead(groupMails);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Группа отмечена прочитанной'), duration: Duration(seconds: 2)),
            );
          }
          return false;
        }
        return true;
      },
      onDismissed: (_) {
        final count = groupMails.length;
        _moveEmailsToTrash(groupMails);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Перемещено в Корзину: $count'), duration: const Duration(seconds: 2)),
        );
      },
      child: rowContent,
    );
  }

  Widget _buildEmailTile(CleanEmail email, bool isTrash) {
    final accCfg = _accounts.where((a) => a.email == email.account).firstOrNull;
    final cs = Theme.of(context).colorScheme;
    final isUnread = !email.isRead;
    final isSelected = _selectedKeys.contains(_mailKey(email));

    final tile = ListTile(
      selected: isSelected,
      selectedTileColor: cs.primaryContainer.withOpacity(0.45),
      tileColor: !isSelected && isUnread ? cs.primaryContainer.withOpacity(0.18) : null,
      leading: _isSelectionMode
          ? Icon(
              isSelected ? Icons.check_box : Icons.check_box_outline_blank,
              color: cs.primary,
            )
          : null,
      title: Row(
        children: [
          if (!_isSelectionMode && isUnread)
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(color: cs.primary, shape: BoxShape.circle),
            ),
          Expanded(
            child: Text(
              email.senderName,
              style: TextStyle(fontWeight: isUnread ? FontWeight.bold : FontWeight.normal),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (email.attachments.isNotEmpty)
            const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.attach_file, size: 15)),
          Text(
            email.account.split('@').first,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: accCfg != null ? Color(accCfg.colorValue).withOpacity(0.9) : Colors.grey,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            _formatShortDate(email.date),
            style: TextStyle(
              fontSize: 12,
              fontWeight: isUnread ? FontWeight.bold : FontWeight.normal,
              color: isUnread ? cs.primary : null,
            ),
          ),
        ],
      ),
      subtitle: Text(
        email.subject,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: isUnread ? FontWeight.w600 : FontWeight.normal,
          color: isUnread ? cs.onSurface : cs.onSurfaceVariant,
        ),
      ),
      trailing: isTrash
          ? IconButton(icon: const Icon(Icons.restore_from_trash), onPressed: () => _restoreFromTrash(email))
          : null,
      onLongPress: () => _toggleMailSelection(email),
      onTap: () {
        if (_isSelectionMode) {
          _toggleMailSelection(email);
          return;
        }
        if (accCfg == null) return;
        if (isUnread) {
          setState(() {
            email.isRead = true;
            email.sliceTags.remove('unread');
          });
          MailService.setFlag(accCfg, email.uid, r'\Seen');
          StorageService.saveEmails(_allEmails);
        }

        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => EmailDetailScreen(
              email: email,
              accountConfig: accCfg,
              onDelete: () => _moveToTrash(email),
              onAddContact: _addContact,
              accounts: _accounts,
              savedContacts: _contacts,
              historyContacts: _historyContacts,
              onSaveDraft: _saveDraft,
              onDeleteDraft: _deleteDraft,
            ),
          ),
        ).then((_) => StorageService.saveEmails(_allEmails));
      },
    );

    if (isTrash || email.folderId == 'sent' || _isSelectionMode) return tile;

    return Dismissible(
      key: Key(_mailKey(email)),
      direction: DismissDirection.horizontal,
      background: Container(
        color: Colors.green,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 20),
        child: const Icon(Icons.done_all, color: Colors.white),
      ),
      secondaryBackground: Container(
        color: Colors.orange,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          await _markEmailsRead([email]);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Письмо отмечено прочитанным'), duration: Duration(seconds: 2)),
            );
          }
          return false;
        }
        return true;
      },
      onDismissed: (_) {
        _moveToTrash(email);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Перемещено в Корзину'), duration: Duration(seconds: 2)),
        );
      },
      child: tile,
    );
  }
}
