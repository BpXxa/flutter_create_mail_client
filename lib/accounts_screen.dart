import 'package:flutter/material.dart';
import 'mail_service.dart';
import 'models.dart';
import 'storage_service.dart';

class AccountsScreen extends StatefulWidget {
  final List<MailAccountConfig> accounts;
  final VoidCallback onChanged;

  const AccountsScreen({super.key, required this.accounts, required this.onChanged});

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  Future<int?> _pickColorDialog(int currentColor) {
    return showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Цвет ящика'),
        content: Wrap(
          spacing: 12,
          runSpacing: 12,
          children: kAccountColors.map((hex) {
            final selected = hex == currentColor;
            return InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: () => Navigator.pop(ctx, hex),
              child: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Color(hex),
                  shape: BoxShape.circle,
                  border: selected ? Border.all(color: Colors.white, width: 3) : null,
                ),
                child: selected ? const Icon(Icons.check, color: Colors.black87, size: 22) : null,
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  void _openEditor({MailAccountConfig? existing, int? index}) {
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final passCtrl = TextEditingController(text: existing?.password ?? '');
    final imapCtrl = TextEditingController(text: existing?.imapHost ?? '');
    final smtpCtrl = TextEditingController(text: existing?.smtpHost ?? '');
    int selectedColor = existing?.colorValue ??
        pickDefaultAccountColor(widget.accounts.map((a) => a.colorValue));

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Row(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () async {
                  final picked = await _pickColorDialog(selectedColor);
                  if (picked != null) {
                    setDialogState(() => selectedColor = picked);
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(Icons.mail, color: Color(selectedColor), size: 28),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(existing == null ? 'Новый ящик' : 'Редактировать ящик'),
              ),
            ],
          ),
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
                  colorValue: selectedColor,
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
                  leading: Icon(Icons.mail_outline, color: Color(acc.colorValue)),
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
