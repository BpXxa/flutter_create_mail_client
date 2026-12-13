import 'package:flutter/material.dart';
import 'models.dart';
import 'rule_engine.dart';
import 'mail_service.dart';
import 'detail_screen.dart';
import 'rule_builder.dart';
import 'storage_service.dart';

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

  Future<void> _syncAll() async {
    if (_accounts.isEmpty) {
      _showAddAccountDialog();
      return;
    }
    setState(() => _isLoading = true);
    final List<CleanEmail> fetched = [];
    try {
      for (final acc in _accounts) {
        fetched.addAll(await MailService.fetchInbox(acc, limit: 25));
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

  void _confirmDeleteFolder(int index) {
    final folder = _folders[index];
    if (folder.id == 'all') return; // Системную папку не удаляем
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
              for (final mail in folderEmails) {
                final cfg = _accounts.firstWhere((a) => a.email == mail.account);
                MailService.setFlag(cfg, mail.uid, r'\Deleted', delete: true);
              }
              setState(() {
                _allEmails.removeWhere((e) => folderEmails.contains(e));
                _folders.removeAt(index);
                _selectedFolderIdx = 0;
              });
              StorageService.saveFolders(_folders);
            },
            child: const Text('Папку и письма'),
          ),
        ],
      ),
    );
  }
  @override
  Widget build(BuildContext context) {
    if (_selectedFolderIdx >= _folders.length) _selectedFolderIdx = 0;
    final currentFolder = _folders[_selectedFolderIdx];
    final visibleEmails = RuleEngine.filterEmails(_allEmails, currentFolder, _folders);

    return Scaffold(
      appBar: AppBar(
        title: Text(currentFolder.name, style: const TextStyle(fontWeight: FontWeight.bold)),
        actions: [IconButton(icon: const Icon(Icons.sync), onPressed: _syncAll)],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 16, 4),
                child: Text('Виртуальные папки', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 16, 8),
                child: Text('Удерживайте папку для удаления', style: TextStyle(fontSize: 12, color: Colors.grey)),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: _folders.length,
                  itemBuilder: (ctx, i) {
                    final f = _folders[i];
                    final count = RuleEngine.filterEmails(_allEmails, f, _folders).length;
                    return ListTile(
                      selected: i == _selectedFolderIdx,
                      leading: Icon(i == _selectedFolderIdx ? Icons.folder : Icons.folder_outlined),
                      title: Text(f.name),
                      trailing: Text('$count'),
                      onTap: () {
                        setState(() => _selectedFolderIdx = i);
                        Navigator.pop(context);
                      },
                      onLongPress: f.id == 'all' ? null : () {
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
                      setState(() => _folders.add(f));
                      StorageService.saveFolders(_folders);
                    }),
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.person_add_alt_1),
                title: const Text('Добавить ящик'),
                onTap: () {
                  Navigator.pop(context);
                  _showAddAccountDialog();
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
                ? const Center(child: Text('Нет писем. Откройте меню слева, чтобы добавить ящик.'))
                : ListView.separated(
                    itemCount: visibleEmails.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (ctx, i) => _buildEmailTile(visibleEmails[i]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmailTile(CleanEmail email) {
    final accCfg = _accounts.firstWhere((a) => a.email == email.account);
    return Dismissible(
      key: Key('${email.account}_${email.uid}'),
      direction: DismissDirection.endToStart,
      background: Container(color: Colors.red, alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 20), child: const Icon(Icons.delete, color: Colors.white)),
      onDismissed: (_) {
        setState(() => _allEmails.remove(email));
        MailService.setFlag(accCfg, email.uid, r'\Deleted', delete: true);
      },
      child: ListTile(
        title: Row(
          children: [
            Expanded(child: Text(email.senderName, style: TextStyle(fontWeight: email.isRead ? FontWeight.normal : FontWeight.bold))),
            Text(email.account.split('@').first, style: const TextStyle(fontSize: 11, color: Colors.grey)),
          ],
        ),
        subtitle: Text('${email.subject}\n${email.cleanBody}', maxLines: 2, overflow: TextOverflow.ellipsis),
        onLongPress: () => showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          builder: (_) => RuleBuilderSheet(
            sourceEmail: email,
            onSave: (f) {
              setState(() => _folders.add(f));
              StorageService.saveFolders(_folders);
            },
          ),
        ),
        onTap: () {
          if (!email.isRead) {
            setState(() => email.isRead = true);
            MailService.setFlag(accCfg, email.uid, r'\Seen');
          }
          Navigator.push(context, MaterialPageRoute(builder: (_) => EmailDetailScreen(
            email: email,
            accountConfig: accCfg,
            onDelete: () {
              setState(() => _allEmails.remove(email));
              MailService.setFlag(accCfg, email.uid, r'\Deleted', delete: true);
            },
          )));
        },
      ),
    );
  }

  void _showAddAccountDialog() {
    final emailCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Добавить ящик'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: emailCtrl, decoration: const InputDecoration(labelText: 'Email (yandex, mail.ru, gmail)')),
            TextField(controller: passCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'Пароль приложения')),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () {
              final mail = emailCtrl.text.trim();
              final domain = mail.split('@').last.toLowerCase();
              final imap = domain.contains('yandex') ? 'imap.yandex.ru' : domain.contains('mail.ru') ? 'imap.mail.ru' : 'imap.' + 'gmail.com';
              final smtp = domain.contains('yandex') ? 'smtp.yandex.ru' : domain.contains('mail.ru') ? 'smtp.mail.ru' : 'smtp.' + 'gmail.com';
              _accounts.add(MailAccountConfig(email: mail, password: passCtrl.text.trim(), imapHost: imap, smtpHost: smtp));
              StorageService.saveAccounts(_accounts);
              Navigator.pop(ctx);
              _syncAll();
            },
            child: const Text('Подключить'),
          ),
        ],
      ),
    );
  }
}
