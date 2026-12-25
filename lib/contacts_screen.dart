import 'package:flutter/material.dart';
import 'models.dart';
import 'storage_service.dart';

class ContactsScreen extends StatefulWidget {
  final List<MailContact> contacts;
  final VoidCallback onChanged;

  const ContactsScreen({
    super.key,
    required this.contacts,
    required this.onChanged,
  });

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  void _openContactEditor({MailContact? existing, int? index}) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    bool notify = existing?.notify ?? false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'Новый контакт' : 'Редактировать контакт'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Имя (необязательно)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Email'),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Уведомлять о письмах'),
                value: notify,
                onChanged: (v) => setDialogState(() => notify = v),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
            FilledButton(
              onPressed: () {
                final email = emailCtrl.text.trim();
                if (email.isEmpty || !email.contains('@')) return;
                final item = MailContact(
                  name: nameCtrl.text.trim(),
                  email: email,
                  notify: notify,
                );
                setState(() {
                  if (index != null) {
                    widget.contacts[index] = item;
                  } else {
                    widget.contacts.add(item);
                  }
                });
                StorageService.saveContacts(widget.contacts);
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
      appBar: AppBar(title: const Text('Адресная книга')),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openContactEditor(),
        child: const Icon(Icons.person_add_alt_1),
      ),
      body: widget.contacts.isEmpty
          ? const Center(child: Text('Адресная книга пуста. Нажмите + снизу.'))
          : ListView.separated(
              itemCount: widget.contacts.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (ctx, i) {
                final c = widget.contacts[i];
                final hasName = c.name.isNotEmpty;
                return ListTile(
                  leading: const Icon(Icons.contact_page_outlined),
                  title: Text(hasName ? c.name : c.email),
                  subtitle: hasName ? Text(c.email) : null,
                  onTap: () => _openContactEditor(existing: c, index: i),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: Icon(
                          c.notify ? Icons.notifications_active : Icons.notifications_none,
                          color: c.notify ? Colors.amber : Colors.grey,
                        ),
                        tooltip: c.notify ? 'Уведомления включены' : 'Включить уведомления',
                        onPressed: () {
                          setState(() {
                            widget.contacts[i] = MailContact(
                              name: c.name,
                              email: c.email,
                              notify: !c.notify,
                            );
                          });
                          StorageService.saveContacts(widget.contacts);
                          widget.onChanged();
                        },
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, color: Colors.red),
                        onPressed: () {
                          setState(() => widget.contacts.removeAt(i));
                          StorageService.saveContacts(widget.contacts);
                          widget.onChanged();
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
