import 'package:flutter/material.dart';
import 'models.dart';
import 'rule_engine.dart';
import 'mail_service.dart';
import 'detail_screen.dart';
import 'rule_builder.dart';
import 'storage_service.dart';
import 'accounts_screen.dart';
import 'rules_manager_screen.dart';
import 'menu_editor_screen.dart';

void main() => runApp(const CleanMailApp());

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
  final bool isExpanded;
  _SenderHeader(this.key, this.title, this.subtitle, this.count, this.isExpanded);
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
      final isExpanded = _expandedSenders.contains(key);

      result.add(_SenderHeader(key, title, subtitle, group.length, isExpanded));
      if (isExpanded) result.addAll(group);
    }
    return result;
  }

  @override
  void initState() {
    super.initState();
    _initData();
  }
  Future<void> _initData() async {
    final accs = await StorageService.loadAccounts();
    final flds = await StorageService.loadFolders();
    final dels = await StorageService.loadDeletedUids();
    final tree = await StorageService.loadMenuTree();
    final cachedEmails = await StorageService.loadEmails();

    for (final m in cachedEmails) {
      if (dels.contains('${m.account}_${m.uid}')) m.folderId = 'trash';
    }
    RuleEngine.applyRulesToEmails(cachedEmails, flds);

    setState(() {
      _accounts = accs;
      _folders = flds;
      _deletedUids = dels;
      _menuTree = tree;
      _allEmails = cachedEmails;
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

      if (changed) {
        _allEmails.sort((a, b) => b.date.compareTo(a.date));
        _senderOrder.clear();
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
        if (idx != -1) _folders[idx] = folder;
      } else {
        _folders.insert(_folders.length - 1, folder);
      }
      RuleEngine.applyRulesToEmails(_allEmails, _folders, recheckFolderId: isUpdate ? folder.id : null);
      for (final m in _allEmails) {
        if (m.folderId == 'trash') _deletedUids.add('${m.account}_${m.uid}');
      }
    });
    StorageService.saveDeletedUids(_deletedUids);
    StorageService.saveFolders(_folders);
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

  @override
  Widget build(BuildContext context) {
    if (_selectedFolderIdx >= _folders.length) _selectedFolderIdx = 0;
    final currentFolder = _folders[_selectedFolderIdx];
    final isTrash = currentFolder.id == 'trash';
    final visibleEmails = RuleEngine.filterEmails(_allEmails, currentFolder);
    final displayItems = _buildDisplayItems(visibleEmails);

    return Scaffold(
      appBar: AppBar(
        title: Text(currentFolder.name, style: const TextStyle(fontWeight: FontWeight.bold)),
        actions: [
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
            IconButton(icon: const Icon(Icons.delete_forever), tooltip: 'Очистить корзину', onPressed: _emptyTrash),
          IconButton(icon: const Icon(Icons.sync), tooltip: 'Обновить', onPressed: _syncAll),
        ],
      ),
      drawer: _buildDrawer(),
      body: Column(
        children: [
          if (_isLoading) const LinearProgressIndicator(),
          Expanded(
            child: displayItems.isEmpty
                ? Center(child: Text(isTrash ? 'Корзина пуста' : 'Нет писем'))
                : ListView.separated(
                    itemCount: displayItems.length + (isTrash ? 0 : 1),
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
        ],
      ),
    );
  }
  Widget _buildDrawer() {
    final inboxIdx = _folders.indexWhere((f) => f.id == 'all');
    final trashIdx = _folders.indexWhere((f) => f.id == 'trash');
    final hidingMap = <String, int>{};
    final tagIndices = <int>[];

    for (int i = 0; i < _folders.length; i++) {
      final f = _folders[i];
      if (f.id == 'all' || f.id == 'trash') continue;
      if (f.hideFromInbox) {
        hidingMap[f.id] = i;
      } else {
        tagIndices.add(i);
      }
    }

    final seenIds = <String>{};
    final treeWidgets = <Widget>[
      if (inboxIdx != -1) _buildDrawerFolderTile(inboxIdx),
    ];

    for (final node in _menuTree) {
      final pIdx = hidingMap[node.folderId];
      if (pIdx == null || seenIds.contains(node.folderId)) continue;
      seenIds.add(node.folderId);
      treeWidgets.add(_buildDrawerFolderTile(pIdx, level: 1));
      for (final cId in node.childIds) {
        final cIdx = hidingMap[cId];
        if (cIdx != null && !seenIds.contains(cId)) {
          seenIds.add(cId);
          treeWidgets.add(_buildDrawerFolderTile(cIdx, level: 2));
        }
      }
    }

    for (final entry in hidingMap.entries) {
      if (!seenIds.contains(entry.key)) {
        treeWidgets.add(_buildDrawerFolderTile(entry.value, level: 1));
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
                  ...tagIndices.map((idx) => _buildDrawerFolderTile(idx)),
                  if (trashIdx != -1) ...[
                    const Divider(height: 12, indent: 16, endIndent: 16),
                    _buildDrawerFolderTile(trashIdx),
                  ],
                ],
              ),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.create_new_folder_outlined),
              title: const Text('Новая папка'),
              onTap: () {
                Navigator.pop(context);
                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => RuleBuilderSheet(
                    existingFolders: _folders.where((f) => f.id != 'all' && f.id != 'trash').toList(),
                    onSave: _saveOrUpdateFolder,
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.account_tree_outlined),
              title: const Text('Дерево папок'),
              onTap: () {
                Navigator.pop(context);
                _openMenuEditor();
              },
            ),
            ListTile(
              leading: const Icon(Icons.tune),
              title: const Text('Редактор правил'),
              onTap: () {
                Navigator.pop(context);
                _openRulesEditor();
              },
            ),
            ListTile(
              leading: const Icon(Icons.manage_accounts_outlined),
              title: Text('Почтовые ящики (${_accounts.length})'),
              onTap: () {
                Navigator.pop(context);
                _openAccounts();
              },
            ),
          ],
        ),
      ),
    );
  }
