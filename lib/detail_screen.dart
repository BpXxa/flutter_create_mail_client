import 'package:flutter/material.dart';
import 'models.dart';
import 'mail_service.dart';

class EmailDetailScreen extends StatelessWidget {
  final CleanEmail email;
  final MailAccountConfig accountConfig;
  final VoidCallback onDelete;

  const EmailDetailScreen({
    super.key,
    required this.email,
    required this.accountConfig,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            icon: const Icon(Icons.reply),
            tooltip: 'Ответить',
            onPressed: () => _showReplyDialog(context),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Удалить на сервере',
            onPressed: () {
              onDelete();
              Navigator.pop(context);
            },
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(email.subject, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text('От: ${email.senderName} <${email.senderEmail}>'),
            Text('Ящик: ${email.account}', style: TextStyle(color: Colors.grey.shade600, fontSize: 13)),
            const Divider(height: 24),
            Expanded(
              child: SingleChildScrollView(
                child: SelectableText(email.cleanBody, style: const TextStyle(fontSize: 16, height: 1.5)),
              ),
            ),

            if (email.attachments.isNotEmpty) ...[
              const Divider(),
              const Text('Вложения:', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: email.attachments.map((f) => Chip(label: Text(f))).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _showReplyDialog(BuildContext context) {
    final ctrl = TextEditingController(
      text: '\n\n--- Исходное сообщение от ${email.senderName} ---\n${email.cleanBody}',
    );
    ctrl.selection = const TextSelection.collapsed(offset: 0); // Курсор ставим в самое начало

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Ответ: ${email.senderEmail}', style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              maxLines: 8,
              autofocus: true,
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                icon: const Icon(Icons.send),
                label: const Text('Отправить'),
                onPressed: () async {
                  Navigator.pop(ctx);
                  final ok = await MailService.sendReply(
                    accountConfig,
                    email.senderEmail,
                    email.subject,
                    ctrl.text,
                  );
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(ok ? 'Отправлено!' : 'Ошибка отправки')),
                    );
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

