import 'package:flutter/material.dart';
import 'mail_service.dart';
import 'storage_service.dart';

class AccountsScreen extends StatefulWidget {
  final List<MailAccountConfig> accounts;
  final VoidCallback onChanged;

  const AccountsScreen({super.key, required this.accounts, required this.onChanged});

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  void _openEditor({MailAccountConfig? existing, int? index}) {
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final passCtrl = TextEditingController(text: existing?.password ?? '');
    final imapCtrl = TextEditingController(text: existing?.imapHost ?? '');
    final smtpCtrl = TextEditingController(text: existing?.smtpHost ?? '');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Новый ящик' : 'Редактировать ящик'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: emailCtrl,
                decoration: const InputDecoration(labelText: 'Email'),
                onChanged: (val) {
                  if (existing != null) return;
                  final d = val.split('@').last.toLowerCase();
                  if (d.contains('yandex')) {
                    imapCtrl.text = 'imap.yandex.ru';
                    smtpCtrl.text = 'smtp.yandex.ru';
                  } else if (d.contains('mail.ru')) {
                    imapCtrl.text = 'imap.mail.ru';
                    smtpCtrl.text = 'smtp.mail.ru';
                  } else if (d.contains('gmail')) {
                    imapCtrl.text = 'imap.' + 'gmail.com';
                    smtpCtrl.text = 'smtp.' + 'gmail.com';
                  }
                },
              ),
              TextField(controller: passCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'Пароль приложения')),
              TextField(controller: imapCtrl, decoration: const InputDecoration(labelText: 'IMAP сервер')),
              TextField(controller: smtpCtrl, decoration: const InputDecoration(labelText: 'SMTP сервер')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(
            onPressed: () {
              final cfg = MailAccountConfig(
                email: emailCtrl.text.trim(),
                password: passCtrl.text.trim(),
                imapHost: imapCtrl.text.trim(),
                smtpHost: smtpCtrl.text.trim(),
              );
              setState(() {
                if (index != null) {
                  widget.accounts[index] = cfg;
                } else {
                  widget.accounts.add(cfg);
                }
              });
              StorageService.saveAccounts(widget.accounts);
              widget.onChanged();
              Navigator.pop(ctx);
            },
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Почтовые ящики')),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openEditor(),
        child: const Icon(Icons.add),
      ),
      body: widget.accounts.isEmpty
          ? const Center(child: Text('Нет подключенных ящиков. Нажмите + снизу.'))
          : ListView.separated(
              itemCount: widget.accounts.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (ctx, i) {
                final acc = widget.accounts[i];
                return ListTile(
                  leading: const Icon(Icons.mail_outline),
                  title: Text(acc.email),
                  subtitle: Text('${acc.imapHost} • ${acc.smtpHost}'),
                  onTap: () => _openEditor(existing: acc, index: i),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    onPressed: () {
                      setState(() => widget.accounts.removeAt(i));
                      StorageService.saveAccounts(widget.accounts);
                      widget.onChanged();
                    },
                  ),
                );
              },
            ),
    );
  }
}

