import 'package:flutter/material.dart';
import 'models.dart';
import 'rule_engine.dart';
import 'mail_service.dart';
import 'detail_screen.dart';
import 'rule_builder.dart';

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
  final List<MailAccountConfig> _accounts = [];
  List<CleanEmail> _allEmails = [];
  bool _isLoading = false;
  int _selectedFolderIdx = 0;

  final List<VirtualFolder> _folders = [
    VirtualFolder(id: 'all', name: 'Все (Куча)'),
    VirtualFolder(
      id: 'files',
      name: 'С файлами',
      conditions: [RuleCondition(field: FilterField.hasAttachments, operator: FilterOperator.equals, value: 'true')],
    ),
  ];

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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Ошибка: $e'),
            duration: const Duration(seconds: 7),
          ),
        );
      }
    } finally {
      setState(() => _isLoading = false);
    }
  }


  @override
   @override
  Widget build(BuildContext context) {
    final currentFolder = _folders[_selectedFolderIdx];
    final visibleEmails = RuleEngine.filterEmails(_allEmails, currentFolder);

    return Scaffold(
      appBar: AppBar(
        title: Text(currentFolder.name, style: const TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(icon: const Icon(Icons.sync), tooltip: 'Обновить', onPressed: _syncAll),
        ],
      ),
      drawer: NavigationDrawer(
        selectedIndex: _selectedFolderIdx,
        onDestinationSelected: (idx) {
          setState(() => _selectedFolderIdx = idx);
          Navigator.pop(context); // Закрываем меню после выбора
        },
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(28, 16, 16, 10),
            child: Text('Виртуальные папки', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          ),
          ..._folders.map((f) {
            final count = RuleEngine.filterEmails(_allEmails, f).length;
            return NavigationDrawerDestination(
              icon: const Icon(Icons.folder_outlined),
              selectedIcon: const Icon(Icons.folder),
              label: Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(child: Text(f.name, overflow: TextOverflow.ellipsis)),
                    Text('$count', style: const TextStyle(color: Colors.grey)),
                  ],
                ),
              ),
            );
          }),
          const Divider(indent: 28, endIndent: 28),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 28),
            leading: const Icon(Icons.create_new_folder_outlined),
            title: const Text('Новая папка'),
            onTap: () {
              Navigator.pop(context);
              showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                builder: (_) => RuleBuilderSheet(onSave: (f) => setState(() => _folders.add(f))),
              );
            },
          ),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 28),
            leading: const Icon(Icons.person_add_alt_1),
            title: const Text('Добавить ящик'),
            onTap: () {
              Navigator.pop(context);
              _showAddAccountDialog();
            },
          ),
        ],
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
            onSave: (f) => setState(() => _folders.add(f)),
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

