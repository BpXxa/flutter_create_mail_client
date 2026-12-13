import 'package:flutter/material.dart';
import 'models.dart';
import 'rule_engine.dart';
import 'mail_service.dart';
import 'detail_screen.dart';
import 'rule_builder.dart';
import 'storage_service.dart';
import 'accounts_screen.dart';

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

class _InboxScreenState extends State<InboxScreen> {
  List<MailAccountConfig> _accounts = [];
  List<VirtualFolder> _folders = [VirtualFolder(id: 'all', name: 'Входящие')];
  List<CleanEmail> _allEmails = [];
  bool _isLoading = false;
  int _selectedFolderIdx = 0;

  bool _selectionMode = false;
  final Set<String> _selectedKeys = {};

  String _mailKey(CleanEmail e) => '${e.account}_${e.uid}';

  @override
  void initState() {
    super.initState();
    _initData();
  }

  Future<void> _initData() async {
    final accs = await StorageService.loadAccounts();
    final flds = await StorageService.loadFolders();
    setState(() {
      _accounts = accs;
      _folders = flds;
    });
    if (_accounts.isNotEmpty) _syncAll();
  }

  void _openAccounts() {
    Navigator.push(context, MaterialPageRoute(
      builder: (_) => AccountsScreen(accounts: _accounts, onChanged: () => setState(() {})),
    ));
  }

  Future<void> _syncAll() async {
    if (_accounts.isEmpty) {
      _openAccounts();
      return;
    }
    setState(() => _isLoading = true);
    try {
      final oldMap = {for (final e in _allEmails) _mailKey(e): e};
      final List<CleanEmail> fetched = [];

      for (final acc in _accounts) {
        final list = await MailService.fetchHeaders(acc, limit: 100);
        for (final m in list) {
          final existing = oldMap[_mailKey(m)];
          if (existing != null) {
            m.isRead = existing.isRead;
            m.isDeleted = existing.isDeleted;
            m.manualFolderId = existing.manualFolderId;
            m.folderAssignedAt = existing.folderAssignedAt;
            if (existing.isBodyLoaded) {
              m.cleanBody = existing.cleanBody;
              m.isBodyLoaded = true;
            }
          } else {
            m.isRead = false;
            m.folderAssignedAt = DateTime.now();
          }
          fetched.add(m);
        }
      }
      fetched.sort((a, b) => b.date.compareTo(a.date));
      setState(() => _allEmails = fetched);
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
      final existingKeys = _allEmails.map(_mailKey).toSet();
      final List<CleanEmail> older = [];

      for (final acc in _accounts) {
        final accMails = _allEmails.where((e) => e.account == acc.email).toList();
        if (accMails.isEmpty) continue;
        final minUid = accMails.map((e) => int.tryParse(e.uid) ?? 0).reduce((a, b) => a < b ? a : b);
        if (minUid > 1) {
          final fetched = await MailService.fetchHeaders(acc, limit: 100, beforeUid: minUid);
          for (final m in fetched) {
            if (!existingKeys.contains(_mailKey(m))) {
              m.isRead = false;
              m.folderAssignedAt = DateTime.now();
              older.add(m);
            }
          }
        }
      }
      setState(() {
        _allEmails.addAll(older);
        _allEmails.sort((a, b) => b.date.compareTo(a.date));
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Загружено еще ${older.length} заголовков')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка: $e')));
    } finally {
      setState(() => _isLoading = false);
    }
  }
  void _moveSelectedToFolder() {
    final targetFolders = _folders.where((f) => f.id != 'trash').toList();
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Переместить выбранные в папку:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            ),
            ...targetFolders.map((f) => ListTile(
              leading: const Icon(Icons.folder_outlined),
              title: Text(f.name),
              onTap: () {
                setState(() {
                  for (final e in _allEmails) {
                    if (_selectedKeys.contains(_mailKey(e))) {
                      e.manualFolderId = f.id;
                      e.folderAssignedAt = DateTime.now();
                    }
                  }
                  _selectedKeys.clear();
                  _selectionMode = false;
                });
                Navigator.pop(ctx);
              },
            )),
          ],
        ),
      ),
    );
  }

  void _showLongPressMenu(CleanEmail email) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.check_box_outlined),
              title: const Text('Выделить'),
              onTap: () {
                Navigator.pop(ctx);
                setState(() {
                  _selectionMode = true;
                  _selectedKeys.add(_mailKey(email));
                });
              },
            ),
            ListTile(
              leading: const Icon(Icons.filter_alt_outlined),
              title: const Text('Создать фильтр по письму'),
              onTap: () {
                Navigator.pop(ctx);
                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => RuleBuilderSheet(
                    sourceEmail: email,
                    onSave: (f) {
                      setState(() => _folders.insert(_folders.length - 1, f));
                      StorageService.saveFolders(_folders);
                    },
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _emptyTrash() async {
    final trashMails = _allEmails.where((e) => e.isDeleted).toList();
    if (trashMails.isEmpty) return;

    setState(() => _isLoading = true);
    for (final mail in trashMails) {
      final cfg = _accounts.where((a) => a.email == mail.account).firstOrNull;
      if (cfg != null) await MailService.setFlag(cfg, mail.uid, r'\Deleted', delete: true);
    }
    setState(() {
      _allEmails.removeWhere((e) => e.isDeleted);
      _isLoading = false;
    });
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Корзина очищена на сервере')));
  }

  void _confirmDeleteFolder(int index) {
    final folder = _folders[index];
    if (folder.id == 'all' || folder.id == 'trash') return;
    final folderEmails = RuleEngine.filterEmails(_allEmails, folder, _folders);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить «${folder.name}»?'),
        content: Text('Писем в папке: ${folderEmails.length}. Что сделать с письмами?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              setState(() {
                for (final m in folderEmails) {
                  if (m.manualFolderId == folder.id) m.manualFolderId = null;
                }
                _folders.removeAt(index);
                _selectedFolderIdx = 0;
              });
              StorageService.saveFolders(_folders);
            },
            child: const Text('Только папку'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              setState(() {
                for (final m in folderEmails) { m.isDeleted = true; }
                _folders.removeAt(index);
                _selectedFolderIdx = 0;
              });
              StorageService.saveFolders(_folders);
            },
            child: const Text('В Корзину'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_selectedFolderIdx >= _folders.length) _selectedFolderIdx = 0;
    final currentFolder = _folders[_selectedFolderIdx];
    final isTrash = currentFolder.id == 'trash';
    final visibleEmails = RuleEngine.filterEmails(_allEmails, currentFolder, _folders);

    return Scaffold(
      appBar: AppBar(
        leading: _selectionMode
            ? IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => setState(() {
                  _selectionMode = false;
                  _selectedKeys.clear();
                }),
              )
            : null,
        title: Text(
          _selectionMode ? 'Выбрано: ${_selectedKeys.length}' : currentFolder.name,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          if (_selectionMode && _selectedKeys.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.drive_file_move_outlined),
              tooltip: 'Переместить в папку',
              onPressed: _moveSelectedToFolder,
            ),
          if (!_selectionMode && isTrash && visibleEmails.isNotEmpty)
            IconButton(icon: const Icon(Icons.delete_forever), tooltip: 'Очистить корзину', onPressed: _emptyTrash),
          if (!_selectionMode)
            IconButton(icon: const Icon(Icons.sync), tooltip: 'Обновить', onPressed: _syncAll),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 16, 4),
                child: Text('Папки', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: _folders.length,
                  itemBuilder: (ctx, i) {
                    final f = _folders[i];
                    final count = RuleEngine.filterEmails(_allEmails, f, _folders).length;
                    final icon = f.id == 'trash' ? Icons.delete_outline : (i == _selectedFolderIdx ? Icons.folder : Icons.folder_outlined);
                    return ListTile(
                      selected: i == _selectedFolderIdx,
                      leading: Icon(icon),
                      title: Text(f.name),
                      trailing: Text('$count'),
                      onTap: () {
                        setState(() {
                          _selectedFolderIdx = i;
                          _selectionMode = false;
                          _selectedKeys.clear();
                        });
                        Navigator.pop(context);
                      },
                      onLongPress: (f.id == 'all' || f.id == 'trash') ? null : () {
                        Navigator.pop(context);
                        _confirmDeleteFolder(i);
                      },
                    );
                  },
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
                    builder: (_) => RuleBuilderSheet(onSave: (f) {
                      setState(() => _folders.insert(_folders.length - 1, f));
                      StorageService.saveFolders(_folders);
                    }),
                  );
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
      ),
      body: Column(
        children: [
          if (_isLoading) const LinearProgressIndicator(),
          Expanded(
            child: visibleEmails.isEmpty
                ? Center(child: Text(isTrash ? 'Корзина пуста' : 'Нет писем'))
                : ListView.separated(
                    itemCount: visibleEmails.length + (isTrash ? 0 : 1),
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (ctx, i) {
                      if (i == visibleEmails.length) {
                        return Padding(
                          padding: const EdgeInsets.all(16),
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.history),
                            label: const Text('Загрузить еще 100 из архива'),
                            onPressed: _isLoading ? null : _loadOlder,
                          ),
                        );
                      }
                      return _buildEmailTile(visibleEmails[i], isTrash);
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmailTile(CleanEmail email, bool isTrash) {
    final accCfg = _accounts.firstWhere((a) => a.email == email.account);
    final key = _mailKey(email);
    final isSelected = _selectedKeys.contains(key);

    final tile = Container(
      // Вертикальная синяя полоска слева у непрочитанных писем
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(
            color: (!email.isRead && !isTrash) ? Colors.blueAccent : Colors.transparent,
            width: 4,
          ),
        ),
      ),
      child: ListTile(
        leading: _selectionMode
            ? Checkbox(
                value: isSelected,
                onChanged: (v) => setState(() => v == true ? _selectedKeys.add(key) : _selectedKeys.remove(key)),
              )
            : null,
        title: Row(
          children: [
            Expanded(child: Text(email.senderName, style: TextStyle(fontWeight: email.isRead ? FontWeight.normal : FontWeight.bold))),
            if (email.attachments.isNotEmpty) const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.attach_file, size: 15)),
            Text(email.account.split('@').first, style: const TextStyle(fontSize: 11, color: Colors.grey)),
          ],
        ),
        subtitle: Text(email.subject, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: isTrash
            ? IconButton(
                icon: const Icon(Icons.restore_from_trash),
                tooltip: 'Восстановить',
                onPressed: () => setState(() => email.isDeleted = false),
              )
            : null,
        onLongPress: (isTrash || _selectionMode) ? null : () => _showLongPressMenu(email),
        onTap: () {
          if (_selectionMode) {
            setState(() => isSelected ? _selectedKeys.remove(key) : _selectedKeys.add(key));
            return;
          }
          if (!email.isRead) {
            setState(() => email.isRead = true);
          }
          Navigator.push(context, MaterialPageRoute(builder: (_) => EmailDetailScreen(
            email: email,
            accountConfig: accCfg,
            onDelete: () => setState(() => email.isDeleted = true),
          )));
        },
      ),
    );

    if (isTrash || _selectionMode) return tile;

    return Dismissible(
      key: Key(key),
      background: Container(
        color: Colors.blueAccent,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 20),
        child: Icon(email.isRead ? Icons.mark_email_unread : Icons.mark_email_read, color: Colors.white),
      ),
      secondaryBackground: Container(
        color: Colors.orange,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          setState(() => email.isRead = !email.isRead);
          return false;
        }
        return true;
      },
      onDismissed: (_) {
        setState(() => email.isDeleted = true);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Перемещено в Корзину'), duration: Duration(seconds: 2)));
      },
      child: tile,
    );
  }
}
