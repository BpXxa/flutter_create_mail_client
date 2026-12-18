import 'package:flutter/material.dart';
import 'models.dart';
import 'mail_service.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/gestures.dart';
import 'package:open_filex/open_filex.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'dart:io';
import 'package:file_picker/file_picker.dart';

class EmailDetailScreen extends StatefulWidget {
  final CleanEmail email;
  final MailAccountConfig accountConfig;
  final VoidCallback onDelete;
  final Future<bool> Function(MailContact contact)? onAddContact;

  const EmailDetailScreen({
    super.key,
    required this.email,
    required this.accountConfig,
    required this.onDelete,
    this.onAddContact,
  });

  @override
  State<EmailDetailScreen> createState() => _EmailDetailScreenState();
}

class _EmailDetailScreenState extends State<EmailDetailScreen> {
  bool _loadingBody = false;
  bool _showHtml = false;
  WebViewController? _webController;

  @override
  void initState() {
    super.initState();
    if (!widget.email.isBodyLoaded || (widget.email.rawHtml.isEmpty && _showHtml)) {
      _loadBody();
    }
  }

  Future<void> _loadBody() async {
    setState(() => _loadingBody = true);
    final data = await MailService.fetchBody(widget.accountConfig, widget.email.uid);
    if (mounted) {
      setState(() {
        widget.email.cleanBody = data['text'] ?? '';
        widget.email.rawHtml = data['html'] ?? '';
        widget.email.isBodyLoaded = true;
        _loadingBody = false;
        if (_showHtml && widget.email.rawHtml.isNotEmpty) _initWebView();
      });
    }
  }

  void _initWebView() {
    final html = widget.email.rawHtml.isNotEmpty
        ? widget.email.rawHtml
        : '<pre style="font-size:16px;white-space:pre-wrap;">${widget.email.cleanBody}</pre>';
    final wrappedHtml = '<!DOCTYPE html><html><head><meta name="viewport" content="width=device-width, initial-scale=1.0"></head><body>$html</body></html>';
    _webController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.disabled)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (NavigationRequest request) {
            final url = request.url;
            if (url == 'about:blank' || url.startsWith('data:')) {
              return NavigationDecision.navigate;
            }
            final uri = Uri.tryParse(url);
            if (uri != null) {
              launchUrl(uri, mode: LaunchMode.externalApplication);
            }
            return NavigationDecision.prevent;
          },
        ),
      )
      ..loadHtmlString(wrappedHtml);
  }

  Widget _buildClickableText(String text) {
    final urlRegExp = RegExp(r'(https?://[^\s]+)');
    final matches = urlRegExp.allMatches(text);
    if (matches.isEmpty) {
      return SelectableText(text, style: const TextStyle(fontSize: 16, height: 1.5));
    }
    final List<TextSpan> spans = [];
    int lastEnd = 0;
    for (final m in matches) {
      if (m.start > lastEnd) spans.add(TextSpan(text: text.substring(lastEnd, m.start)));
      final url = m.group(0)!;
      spans.add(TextSpan(
        text: url,
        style: const TextStyle(color: Colors.lightBlueAccent, decoration: TextDecoration.underline),
        recognizer: TapGestureRecognizer()..onTap = () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
      ));
      lastEnd = m.end;
    }
    if (lastEnd < text.length) spans.add(TextSpan(text: text.substring(lastEnd)));
    return SelectableText.rich(TextSpan(style: const TextStyle(fontSize: 16, height: 1.5), children: spans));
  }
  @override
  Widget build(BuildContext context) {
    final email = widget.email;
    final accountConfig = widget.accountConfig;
    final onDelete = widget.onDelete;

    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            icon: Icon(_showHtml ? Icons.text_snippet_outlined : Icons.language),
            tooltip: _showHtml ? 'Чистый текст' : 'Показать оригинал (HTML)',
            onPressed: () {
              setState(() {
                _showHtml = !_showHtml;
                if (_showHtml) {
                  if (widget.email.rawHtml.isEmpty) {
                    _loadBody();
                  } else {
                    _initWebView();
                  }
                }
              });
            },
          ),
                    if (widget.onAddContact != null)
            IconButton(
              icon: const Icon(Icons.contact_page_outlined),
              tooltip: 'Сохранить в адресную книгу',
              onPressed: () async {
                final cleanName = email.senderName.trim() == email.senderEmail.trim() ? '' : email.senderName.trim();
                final added = await widget.onAddContact!(
                  MailContact(name: cleanName, email: email.senderEmail.trim()),
                );
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(added ? 'Контакт сохранён' : 'Уже есть в адресной книге'),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                }
              },
            ),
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
            Text(
              'Ящик: ${email.account} • ${email.date.toLocal().toString().substring(0, 16)}',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
            ),
            const Divider(height: 24),
            Expanded(
              child: _loadingBody
                  ? const Center(child: CircularProgressIndicator())
                  : (_showHtml && _webController != null)
                      ? WebViewWidget(controller: _webController!)
                      : SingleChildScrollView(child: _buildClickableText(email.cleanBody)),
            ),
            if (email.attachments.isNotEmpty) ...[
              const Divider(),
              const Text('Вложения (нажмите для открытия или сохранения):', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: List.generate(email.attachments.length, (idx) {
                  final f = email.attachments[idx];
                  return InputChip(
                    avatar: const Icon(Icons.insert_drive_file_outlined, size: 18),
                    label: Text(f),
                    deleteIcon: const Icon(Icons.save_alt, size: 18),
                    deleteButtonTooltipMessage: 'Сохранить на устройство',
                    onPressed: () async {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Открытие $f...'), duration: const Duration(seconds: 1)),
                      );
                      final path = await MailService.downloadAttachment(
                        accountConfig,
                        email.uid,
                        f,
                        attachmentIndex: idx,
                      );
                      if (path != null) {
                        await OpenFilex.open(path);
                      } else if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Не удалось получить файл')),
                        );
                      }
                    },
                    onDeleted: () async {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Подготовка $f...'), duration: const Duration(seconds: 1)),
                      );
                      final path = await MailService.downloadAttachment(
                        accountConfig,
                        email.uid,
                        f,
                        attachmentIndex: idx,
                      );
                      if (path == null) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Не удалось получить файл')),
                          );
                        }
                        return;
                      }
                      final bytes = await File(path).readAsBytes();
                      final savedPath = await FilePicker.platform.saveFile(
                        dialogTitle: 'Сохранить вложение',
                        fileName: f,
                        bytes: bytes,
                      );
                      if (savedPath != null && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Файл сохранён на устройство')),
                        );
                      }
                    },
                  );
                }),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _showReplyDialog(BuildContext context) {
    final email = widget.email;
    final accountConfig = widget.accountConfig;
    final ctrl = TextEditingController(
      text: '\n\n--- Исходное сообщение от ${email.senderName} ---\n${email.cleanBody}',
    );
    ctrl.selection = const TextSelection.collapsed(offset: 0);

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
            TextField(controller: ctrl, maxLines: 8, autofocus: true, decoration: const InputDecoration(border: OutlineInputBorder())),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                icon: const Icon(Icons.send),
                label: const Text('Отправить'),
                onPressed: () async {
                  Navigator.pop(ctx);
                  final ok = await MailService.sendReply(accountConfig, email.senderEmail, email.subject, ctrl.text);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok ? 'Отправлено!' : 'Ошибка отправки')));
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
