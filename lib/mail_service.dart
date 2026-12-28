import 'package:enough_mail/enough_mail.dart';
import 'models.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'dart:convert';

class MailAccountConfig {
  final String email;
  final String password;
  final String imapHost;
  final String smtpHost;
  final int colorValue;

  MailAccountConfig({
    required this.email,
    required this.password,
    required this.imapHost,
    required this.smtpHost,
    this.colorValue = 0xFF38BDF8,
  });
}


class MailService {
  // 1. Быстро качаем ТОЛЬКО заголовки и список вложений (без текстов и файлов)
  static Future<List<CleanEmail>> fetchHeaders(MailAccountConfig cfg, {int limit = 100, int? beforeUid}) async {
    final client = ImapClient(isLogEnabled: false);
    final List<CleanEmail> result = [];

    try {
      await client.connectToServer(cfg.imapHost, 993, isSecure: true);
      await client.login(cfg.email, cfg.password);
      final mailbox = await client.selectInbox();

      if (mailbox.messagesExists == 0) {
        await client.logout();
        return [];
      }

      FetchImapResult fetchResult;
      if (beforeUid != null && beforeUid > 1) {
        final refRes = await client.uidFetchMessages(
          MessageSequence.fromId(beforeUid),
          '(UID)',
        );
        final seqNum = refRes.messages.isNotEmpty ? refRes.messages.first.sequenceId : null;
        if (seqNum == null || seqNum <= 1) {
          await client.logout();
          return [];
        }
        final endSeq = seqNum - 1;
        final startSeq = (endSeq - limit + 1).clamp(1, endSeq);
        fetchResult = await client.fetchMessages(
          MessageSequence.fromRange(startSeq, endSeq),
          '(UID FLAGS ENVELOPE BODYSTRUCTURE)',
        );
      } else {
        fetchResult = await client.fetchRecentMessages(
          messageCount: limit,
          criteria: '(UID FLAGS ENVELOPE BODYSTRUCTURE)',
        );
      }

      for (final msg in fetchResult.messages) {
        final files = msg.findContentInfo(disposition: ContentDisposition.attachment)
            .map((info) => info.fileName ?? 'file')
            .toList();

        result.add(CleanEmail(
          uid: msg.uid.toString(),
          account: cfg.email,
          senderName: msg.from?.first.personalName ?? msg.from?.first.email ?? 'Неизвестно',
          senderEmail: msg.from?.first.email ?? '',
          subject: msg.decodeSubject() ?? '(Без темы)',
          date: msg.decodeDate() ?? DateTime.now(),
          attachments: files,
          isRead: msg.isSeen,
          isBodyLoaded: false,
        ));
      }
      await client.logout();
    } catch (e) {
      try { await client.logout(); } catch (_) {}
      rethrow;
    }
    return result;
  }

  // Дельта-синхронизация: качаем только новые UID и обновляем статусы прочтения
  static Future<Map<String, dynamic>> syncDelta(MailAccountConfig cfg, Set<String> knownUids) async {
    final client = ImapClient(isLogEnabled: false);
    final List<CleanEmail> newEmails = [];
    final Map<String, bool> serverFlags = {}; // uid -> isRead

    try {
      await client.connectToServer(cfg.imapHost, 993, isSecure: true);
      await client.login(cfg.email, cfg.password);
      final mailbox = await client.selectInbox();

      if (mailbox.messagesExists > 0) {
        // Запрашиваем только UID и флаги последних 200 писем (весит пару килобайт)
        final flagsRes = await client.fetchRecentMessages(
          messageCount: 200,
          criteria: '(UID FLAGS)',
        );

        final List<int> missingUids = [];
        for (final msg in flagsRes.messages) {
          final uidStr = msg.uid.toString();
          serverFlags[uidStr] = msg.isSeen;
          if (!knownUids.contains(uidStr) && msg.uid != null) {
            missingUids.add(msg.uid!);
          }
        }

        // Скачиваем заголовки ТОЛЬКО для тех писем, которых еще нет в телефоне
        if (missingUids.isNotEmpty) {
          final seq = MessageSequence.fromIds(missingUids);
          final headersRes = await client.uidFetchMessages(seq, '(UID FLAGS ENVELOPE BODYSTRUCTURE)');
          for (final msg in headersRes.messages) {
            final files = msg.findContentInfo(disposition: ContentDisposition.attachment)
                .map((info) => info.fileName ?? 'file')
                .toList();
            newEmails.add(CleanEmail(
              uid: msg.uid.toString(),
              account: cfg.email,
              senderName: msg.from?.first.personalName ?? msg.from?.first.email ?? 'Неизвестно',
              senderEmail: msg.from?.first.email ?? '',
              subject: msg.decodeSubject() ?? '(Без темы)',
              date: msg.decodeDate() ?? DateTime.now(),
              attachments: files,
              isRead: msg.isSeen,
            ));
          }
        }
      }
      await client.logout();
    } catch (e) {
      try { await client.logout(); } catch (_) {}
      rethrow;
    }
    return {'new': newEmails, 'flags': serverFlags};
  }

  // Пакетное удаление всех писем Корзины за одно подключение
  static Future<void> deleteBatch(MailAccountConfig cfg, List<String> uids) async {
    if (uids.isEmpty) return;
    final client = ImapClient(isLogEnabled: false);
    try {
      await client.connectToServer(cfg.imapHost, 993, isSecure: true);
      await client.login(cfg.email, cfg.password);
      await client.selectInbox();

      final seq = MessageSequence.fromIds(uids.map((u) => int.parse(u)).toList());
      await client.uidStore(seq, [r'\Deleted'], action: StoreAction.add);
      await client.expunge();
      await client.logout();
    } catch (e) {
      try { await client.logout(); } catch (_) {}
      print('Ошибка пакетного удаления: $e');
    }
  }
  static Future<Mailbox?> _selectSentMailbox(ImapClient client) async {
    final boxes = await client.listMailboxes(recursive: true);
    for (final b in boxes) {
      if (b.flags.contains(MailboxFlag.sent)) {
        return await client.selectMailbox(b);
      }
    }
    const candidates = {'sent', 'sent items', 'sent messages', 'отправленные', '[gmail]/sent mail'};
    for (final b in boxes) {
      final lowName = b.name.toLowerCase();
      final lowPath = b.path.toLowerCase();
      if (candidates.contains(lowName) || candidates.contains(lowPath)) {
        return await client.selectMailbox(b);
      }
    }
    return null;
  }

  static Future<List<CleanEmail>> syncSentDelta(
    MailAccountConfig cfg,
    Set<String> knownSentUids, {
    int daysBack = 30,
  }) async {
    final client = ImapClient(isLogEnabled: false);
    final List<CleanEmail> newSent = [];
    final safeDays = daysBack > 0 ? daysBack : 30;
    final cutoff = DateTime.now().subtract(Duration(days: safeDays));

    try {
      await client.connectToServer(cfg.imapHost, 993, isSecure: true);
      await client.login(cfg.email, cfg.password);
      final mailbox = await _selectSentMailbox(client);

      if (mailbox != null && mailbox.messagesExists > 0) {
        final flagsRes = await client.fetchRecentMessages(
          messageCount: 150,
          criteria: '(UID ENVELOPE)',
        );

        final List<int> missingUids = [];
        for (final msg in flagsRes.messages) {
          final uidStr = msg.uid.toString();
          final msgDate = msg.decodeDate();
          if (msgDate != null && msgDate.isBefore(cutoff)) continue;
          if (!knownSentUids.contains(uidStr) && msg.uid != null) {
            missingUids.add(msg.uid!);
          }
        }

        if (missingUids.isNotEmpty) {
          final seq = MessageSequence.fromIds(missingUids);
          final headersRes = await client.uidFetchMessages(seq, '(UID ENVELOPE BODYSTRUCTURE)');
          for (final msg in headersRes.messages) {
            final msgDate = msg.decodeDate() ?? DateTime.now();
            if (msgDate.isBefore(cutoff)) continue;

            final files = msg.findContentInfo(disposition: ContentDisposition.attachment)
                .map((info) => info.fileName ?? 'file')
                .toList();
            final toAddr = msg.to?.isNotEmpty == true ? msg.to!.first : null;
            final toEmail = toAddr?.email ?? '';
            final toName = (toAddr?.personalName ?? '').trim().isNotEmpty
                ? toAddr!.personalName!.trim()
                : (toEmail.isNotEmpty ? toEmail : 'Без получателя');

            newSent.add(CleanEmail(
              uid: msg.uid.toString(),
              account: cfg.email,
              senderName: 'Кому: $toName',
              senderEmail: toEmail,
              subject: msg.decodeSubject() ?? '(Без темы)',
              date: msgDate,
              attachments: files,
              isRead: true,
              folderId: 'sent',
            ));
          }
        }
      }
      await client.logout();
    } catch (e) {
      try { await client.logout(); } catch (_) {}
      print('Ошибка синхронизации Отправленных: $e');
    }
    return newSent;
  }

  // 2. Скачиваем и очищаем текст конкретного письма только при открытии
  static Future<Map<String, String>> fetchBody(MailAccountConfig cfg, String uid, {bool isSent = false}) async {
    final client = ImapClient(isLogEnabled: false);
    try {
      await client.connectToServer(cfg.imapHost, 993, isSecure: true);
      await client.login(cfg.email, cfg.password);
      if (isSent) {
        final sentBox = await _selectSentMailbox(client);
        if (sentBox == null) {
          await client.logout();
          return {'text': '(Папка Отправленные не найдена)', 'html': ''};
        }
      } else {
        await client.selectInbox();
      }

      final seq = MessageSequence.fromId(int.parse(uid));
      final res = await client.uidFetchMessages(seq, 'BODY.PEEK[]');
      await client.logout();

      if (res.messages.isEmpty) return {'text': '(Письмо не найдено)', 'html': ''};
      final msg = res.messages.first;

      var html = msg.decodeTextHtmlPart() ?? '';
      if (html.contains('cid:')) {
        for (final info in msg.findContentInfo()) {
          final cid = info.cid?.replaceAll('<', '').replaceAll('>', '');
          if (cid != null && html.contains('cid:$cid')) {
            final bytes = msg.getPart(info.fetchId)?.decodeContentBinary();
            if (bytes != null) {
              final mime = info.mediaType?.text ?? 'image/png';
              html = html.replaceAll('cid:$cid', 'data:$mime;base64,${base64Encode(bytes)}');
            }
          }
        }
      }

      var rawText = msg.decodeTextPlainPart();
      if (rawText == null || rawText.trim().isEmpty) {
        rawText = html
            .replaceAll(RegExp(r'<(style|script)[^>]*>[\s\S]*?</\1>', caseSensitive: false), '')
            .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '')
            .replaceAll(RegExp(r'<(br|p|div|tr|li)[^>]*>', caseSensitive: false), '\n')
            .replaceAll(RegExp(r'<[^>]*>'), ' ');
      }
      rawText = rawText
          .replaceAll(RegExp(r'(&nbsp;|&#160;|&ensp;|&emsp;|&thinsp;|&#8201;|&#8202;)'), ' ')
          .replaceAll(RegExp(r'(&zwnj;|&zwj;|&shy;|&#8203;|&#8204;|&#8205;|&#847;|&#65279;|[\u200B-\u200D\uFEFF\u034F])'), '')
          .replaceAll('&quot;', '"')
          .replaceAll('&amp;', '&')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&laquo;', '«')
          .replaceAll('&raquo;', '»')
          .replaceAll(RegExp(r'[ \t]+'), ' ')
          .replaceAll(RegExp(r'\n\s*\n+'), '\n\n')
          .trim();
      return {'text': rawText, 'html': html};
    } catch (e) {
      try { await client.logout(); } catch (_) {}
      return {'text': 'Ошибка загрузки текста: $e', 'html': ''};
    }
  }

    static Future<void> setFlag(MailAccountConfig cfg, String uid, String flag, {bool delete = false}) async {
    final client = ImapClient(isLogEnabled: false);
    try {
      await client.connectToServer(cfg.imapHost, 993, isSecure: true);
      await client.login(cfg.email, cfg.password);
      await client.selectInbox();

      final seq = MessageSequence.fromId(int.parse(uid));
      await client.uidStore(seq, [flag], action: StoreAction.add);
      if (delete) await client.expunge();

      await client.logout();
    } catch (e) {
      print('Ошибка флага IMAP: $e');
    }
  }
  static Future<void> setFlagsBatch(MailAccountConfig cfg, List<String> uids, String flag) async {
    if (uids.isEmpty) return;
    final client = ImapClient(isLogEnabled: false);
    try {
      await client.connectToServer(cfg.imapHost, 993, isSecure: true);
      await client.login(cfg.email, cfg.password);
      await client.selectInbox();

      final parsed = uids.map((u) => int.tryParse(u)).whereType<int>().toList();
      if (parsed.isNotEmpty) {
        final seq = MessageSequence.fromIds(parsed);
        await client.uidStore(seq, [flag], action: StoreAction.add);
      }
      await client.logout();
    } catch (e) {
      try { await client.logout(); } catch (_) {}
      print('Ошибка пакетного флага IMAP: $e');
    }
  }

  static Future<bool> sendReply(MailAccountConfig cfg, String to, String subject, String body) async {
    final client = SmtpClient('clean_mail_client', isLogEnabled: false);
    try {
      await client.connectToServer(cfg.smtpHost, 465, isSecure: true);
      await client.ehlo();
      await client.authenticate(cfg.email, cfg.password, AuthMechanism.plain);

      final builder = MessageBuilder.prepareMultipartAlternativeMessage(
        plainText: body,
        htmlText: body.replaceAll('\n', '<br>'),
      )
        ..from = [MailAddress('', cfg.email)]
        ..to = [MailAddress('', to)]
        ..subject = subject.startsWith('Re:') ? subject : 'Re: $subject';

      await client.sendMessage(builder.buildMimeMessage());
      await client.quit();
      return true;
    } catch (e) {
      print('Ошибка SMTP: $e');
      return false;
    }
  }
  static Future<bool> sendEmail(
    MailAccountConfig cfg, {
    required String to,
    required String subject,
    required String body,
    List<File> attachments = const [],
  }) async {
    final client = SmtpClient('clean_mail_client', isLogEnabled: false);
    try {
      await client.connectToServer(cfg.smtpHost, 465, isSecure: true);
      await client.ehlo();
      await client.authenticate(cfg.email, cfg.password, AuthMechanism.plain);

      final MessageBuilder builder;
      if (attachments.isEmpty) {
        builder = MessageBuilder.prepareMultipartAlternativeMessage(
          plainText: body,
          htmlText: body.replaceAll('\n', '<br>'),
        );
      } else {
        builder = MessageBuilder.prepareMultipartMixedMessage()
          ..addTextPlain(body);
        for (final file in attachments) {
          if (await file.exists()) {
            await builder.addFile(
              file,
              MediaType.guessFromFileName(file.path),
              disposition: ContentDispositionHeader.from(ContentDisposition.attachment),
            );
          }
        }
      }

      builder
        ..from = [MailAddress('', cfg.email)]
        ..to = [MailAddress('', to)]
        ..subject = subject;

        final mimeMsg = builder.buildMimeMessage();
        await client.sendMessage(mimeMsg);
        await client.quit();

        final host = cfg.imapHost.toLowerCase();
        final autoSaves = host.contains('yandex') ||
            host.contains('gmail') ||
            host.contains('mail.ru') ||
            host.contains('outlook') ||
            host.contains('office365');
        if (!autoSaves) {
          final imap = ImapClient(isLogEnabled: false);
          try {
            await imap.connectToServer(cfg.imapHost, 993, isSecure: true);
            await imap.login(cfg.email, cfg.password);
            final sentBox = await _selectSentMailbox(imap);
            if (sentBox != null) {
              await imap.appendMessage(mimeMsg, flags: [r'\Seen'], targetMailbox: sentBox);
            }
            await imap.logout();
          } catch (_) {
            try { await imap.logout(); } catch (_) {}
          }
        }
        return true;
    } catch (e) {
      print('Ошибка отправки SMTP: $e');
      return false;
    }
  }

  static Future<String?> downloadAttachment(
    MailAccountConfig cfg,
    String uid,
    String fileName, {
    int? attachmentIndex,
    bool isSent = false,
  }) async {
    final dir = await getTemporaryDirectory();
    final safeAcc = cfg.email.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final safeName = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final prefix = isSent ? 'att_sent' : 'att';
    final cachedFile = File('${dir.path}/${prefix}_${safeAcc}_${uid}_$safeName');
    if (await cachedFile.exists() && await cachedFile.length() > 0) {
      return cachedFile.path;
    }

    final client = ImapClient(isLogEnabled: false);
    try {
      await client.connectToServer(cfg.imapHost, 993, isSecure: true);
      await client.login(cfg.email, cfg.password);
      if (isSent) {
        final sentBox = await _selectSentMailbox(client);
        if (sentBox == null) {
          await client.logout();
          return null;
        }
      } else {
        await client.selectInbox();
      }

      final seq = MessageSequence.fromId(int.parse(uid));
      final fetchRes = await client.uidFetchMessages(seq, 'BODY.PEEK[]');
      if (fetchRes.messages.isEmpty) {
        await client.logout();
        return null;
      }

      final msg = fetchRes.messages.first;
      final parts = msg.findContentInfo().where((info) {
        final hasName = (info.fileName ?? '').trim().isNotEmpty;
        final isAttachment = info.contentDisposition?.disposition == ContentDisposition.attachment;
        return hasName || isAttachment;
      }).toList();

      ContentInfo? target;
      for (final info in parts) {
        if ((info.fileName ?? 'file').trim() == fileName.trim()) {
          target = info;
          break;
        }
      }
      if (target == null && attachmentIndex != null && attachmentIndex >= 0 && attachmentIndex < parts.length) {
        target = parts[attachmentIndex];
      }
      if (target == null && parts.length == 1) {
        target = parts.first;
      }

      if (target != null) {
        final bytes = msg.getPart(target.fetchId)?.decodeContentBinary();
        if (bytes != null) {
          await cachedFile.writeAsBytes(bytes);
          await client.logout();
          return cachedFile.path;
        }
      }
      await client.logout();
    } catch (e) {
      print('Ошибка скачивания вложения: $e');
    }
    return null;
  }
}
