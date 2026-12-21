import 'package:flutter/material.dart';
import 'compose_screen.dart';
import 'mail_service.dart';
import 'models.dart';

class DraftsScreen extends StatefulWidget {
  final List<MailDraft> drafts;
  final List<MailAccountConfig> accounts;
  final List<MailContact> savedContacts;
  final List<MailContact> historyContacts;
  final Future<void> Function(MailDraft draft) onSaveDraft;
  final Future<void> Function(String draftId) onDeleteDraft;

  const DraftsScreen({
    super.key,
    required this.drafts,
    required this.accounts,
    required this.savedContacts,
    required this.historyContacts,
    required this.onSaveDraft,
    required this.onDeleteDraft,
  });

  @override
  State<DraftsScreen> createState() => _DraftsScreenState();
}

class _DraftsScreenState extends State<DraftsScreen> {
  String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(local.day)}.${two(local.month)} ${two(local.hour)}:${two(local.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Черновики')),
      body: widget.drafts.isEmpty
          ? const Center(child: Text('Черновиков нет'))
          : ListView.separated(
              itemCount: widget.drafts.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (ctx, i) {
                final d = widget.drafts[i];
                final title = d.to.isNotEmpty ? d.to : '(Получатель не указан)';
                final subj = d.subject.isNotEmpty ? d.subject : '(Без темы)';
                return ListTile(
                  leading: const Icon(Icons.drafts_outlined),
                  title: Row(
                    children: [
                      Expanded(child: Text(title, overflow: TextOverflow.ellipsis)),
                      if (d.attachmentPaths.isNotEmpty)
                        const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.attach_file, size: 15)),
                      Text(_formatDate(d.updatedAt), style: const TextStyle(fontSize: 12, color: Colors.grey)),
                    ],
                  ),
                  subtitle: Text(subj, maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () async {
                    if (widget.accounts.isEmpty) return;
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ComposeScreen(
                          accounts: widget.accounts,
                          savedContacts: widget.savedContacts,
                          historyContacts: widget.historyContacts,
                          existingDraft: d,
                          onSaveDraft: widget.onSaveDraft,
                          onDeleteDraft: widget.onDeleteDraft,
                        ),
                      ),
                    );
                    if (mounted) setState(() {});
                  },
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    onPressed: () async {
                      await widget.onDeleteDraft(d.id);
                      if (mounted) setState(() {});
                    },
                  ),
                );
              },
            ),
    );
  }
}
