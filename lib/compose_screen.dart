import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'mail_service.dart';
import 'models.dart';

class ComposeScreen extends StatefulWidget {
  final List<MailAccountConfig> accounts;
  final List<MailContact> savedContacts;
  final List<MailContact> historyContacts;
  final MailAccountConfig? initialAccount;
  final String? initialTo;
  final String? initialSubject;
  final String? initialBody;
  final List<String> initialAttachments;
  final MailDraft? existingDraft;
  final Future<void> Function(MailDraft draft)? onSaveDraft;
  final Future<void> Function(String draftId)? onDeleteDraft;
  final VoidCallback? onSent;

  const ComposeScreen({
    super.key,
    required this.accounts,
    required this.savedContacts,
    required this.historyContacts,
    this.initialAccount,
    this.initialTo,
    this.initialSubject,
    this.initialBody,
    this.initialAttachments = const [],
    this.existingDraft,
    this.onSaveDraft,
    this.onDeleteDraft,
    this.onSent,
  });

  @override
  State<ComposeScreen> createState() => _ComposeScreenState();
}

class _ComposeScreenState extends State<ComposeScreen> {
  late MailAccountConfig _selectedAccount;
  TextEditingController? _toFieldCtrl;
  late final TextEditingController _subjCtrl;
  late final TextEditingController _bodyCtrl;
  final List<File> _attachments = [];
  bool _isSending = false;

  @override
  void initState() {
    super.initState();
    final draft = widget.existingDraft;
    if (draft != null) {
      _selectedAccount = widget.accounts.where((a) => a.email == draft.accountEmail).firstOrNull ??
          widget.initialAccount ??
          widget.accounts.first;
      _subjCtrl = TextEditingController(text: draft.subject);
      _bodyCtrl = TextEditingController(text: draft.body);
      for (final p in draft.attachmentPaths) {
        final f = File(p);
        if (f.existsSync()) _attachments.add(f);
      }
    } else {
      _selectedAccount = widget.initialAccount ?? widget.accounts.first;
      _subjCtrl = TextEditingController(text: widget.initialSubject ?? '');
      _bodyCtrl = TextEditingController(text: widget.initialBody ?? '');
      for (final p in widget.initialAttachments) {
        final f = File(p);
        if (f.existsSync()) _attachments.add(f);
      }
    }
  }

  Future<void> _pickFiles() async {
    final res = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (res == null) return;
    setState(() {
      for (final f in res.files) {
        if (f.path != null) _attachments.add(File(f.path!));
      }
    });
  }

  Future<void> _saveDraft() async {
    if (widget.onSaveDraft == null) return;
    final draft = MailDraft(
      id: widget.existingDraft?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
      accountEmail: _selectedAccount.email,
      to: (_toFieldCtrl?.text ?? '').trim(),
      subject: _subjCtrl.text.trim(),
      body: _bodyCtrl.text,
      attachmentPaths: _attachments.map((f) => f.path).toList(),
      updatedAt: DateTime.now(),
    );
    await widget.onSaveDraft!(draft);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Сохранено в черновики')));
    Navigator.pop(context);
  }

  Future<void> _send() async {
    final to = (_toFieldCtrl?.text ?? '').trim();
    if (to.isEmpty || !to.contains('@')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Укажите корректный адрес получателя')),
      );
      return;
    }
    setState(() => _isSending = true);
    final ok = await MailService.sendEmail(
      _selectedAccount,
      to: to,
      subject: _subjCtrl.text.trim().isEmpty ? '(Без темы)' : _subjCtrl.text.trim(),
      body: _bodyCtrl.text,
      attachments: _attachments,
    );
    if (_attachments.isNotEmpty) {
      await FilePicker.platform.clearTemporaryFiles();
    }
    if (!mounted) return;
    setState(() => _isSending = false);
    if (ok) {
      if (widget.existingDraft != null && widget.onDeleteDraft != null) {
        await widget.onDeleteDraft!(widget.existingDraft!.id);
      }
      if (!mounted) return;
      widget.onSent?.call();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Письмо отправлено')));
      Navigator.pop(context);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ошибка отправки')));
    }
  }
  @override
  Widget build(BuildContext context) {
    final savedEmails = widget.savedContacts.map((c) => c.email.toLowerCase()).toSet();
    final allSuggestions = [...widget.savedContacts, ...widget.historyContacts];

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existingDraft != null ? 'Черновик' : 'Новое письмо'),
        actions: [
          if (widget.onSaveDraft != null)
            IconButton(
              icon: const Icon(Icons.drafts_outlined),
              tooltip: 'Сохранить в черновики',
              onPressed: _isSending ? null : _saveDraft,
            ),
          IconButton(
            icon: const Icon(Icons.attach_file),
            tooltip: 'Прикрепить файл',
            onPressed: _isSending ? null : _pickFiles,
          ),
          IconButton(
            icon: const Icon(Icons.send),
            tooltip: 'Отправить',
            onPressed: _isSending ? null : _send,
          ),
        ],
      ),
      body: Column(
        children: [
          if (_isSending) const LinearProgressIndicator(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                DropdownButtonFormField<MailAccountConfig>(
                  value: _selectedAccount,
                  decoration: const InputDecoration(labelText: 'От кого', border: OutlineInputBorder()),
                  items: widget.accounts.map((acc) {
                    return DropdownMenuItem(
                      value: acc,
                      child: Row(
                        children: [
                          Icon(Icons.mail, size: 18, color: Color(acc.colorValue)),
                          const SizedBox(width: 8),
                          Text(acc.email),
                        ],
                      ),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) setState(() => _selectedAccount = val);
                  },
                ),
                const SizedBox(height: 12),
                Autocomplete<MailContact>(
                  initialValue: TextEditingValue(
                    text: widget.existingDraft?.to ?? widget.initialTo ?? '',
                  ),
                  displayStringForOption: (c) => c.email,
                  optionsBuilder: (textEditingValue) {
                    final q = textEditingValue.text.trim().toLowerCase();
                    if (q.isEmpty) return const Iterable<MailContact>.empty();
                    return allSuggestions.where((c) =>
                        c.email.toLowerCase().contains(q) || c.name.toLowerCase().contains(q));
                  },
                  onSelected: (selection) => _toFieldCtrl?.text = selection.email,
                  fieldViewBuilder: (ctx, fieldCtrl, focusNode, onFieldSubmitted) {
                    _toFieldCtrl = fieldCtrl;
                    return TextField(
                      controller: fieldCtrl,
                      focusNode: focusNode,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Кому',
                        hintText: 'Введите имя или email',
                        border: OutlineInputBorder(),
                      ),
                    );
                  },
                  optionsViewBuilder: (ctx, onSelected, options) {
                    return Align(
                      alignment: Alignment.topLeft,
                      child: Material(
                        elevation: 4,
                        borderRadius: BorderRadius.circular(8),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 220, maxWidth: 340),
                          child: ListView.builder(
                            padding: EdgeInsets.zero,
                            shrinkWrap: true,
                            itemCount: options.length,
                            itemBuilder: (_, i) {
                              final opt = options.elementAt(i);
                              final isSaved = savedEmails.contains(opt.email.toLowerCase());
                              return ListTile(
                                dense: true,
                                leading: Icon(
                                  isSaved ? Icons.contact_page_outlined : Icons.history,
                                  size: 18,
                                ),
                                title: Text(opt.name.isNotEmpty ? opt.name : opt.email),
                                subtitle: opt.name.isNotEmpty ? Text(opt.email) : null,
                                onTap: () => onSelected(opt),
                              );
                            },
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _subjCtrl,
                  decoration: const InputDecoration(labelText: 'Тема', border: OutlineInputBorder()),
                ),
                if (_attachments.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: _attachments.map((file) {
                      final name = file.path.split('/').last;
                      return InputChip(
                        avatar: const Icon(Icons.insert_drive_file, size: 16),
                        label: Text(name, overflow: TextOverflow.ellipsis),
                        onDeleted: () => setState(() => _attachments.remove(file)),
                      );
                    }).toList(),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: _bodyCtrl,
                  maxLines: 12,
                  decoration: const InputDecoration(
                    hintText: 'Текст письма...',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
