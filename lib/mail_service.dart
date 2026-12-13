import 'package:enough_mail/enough_mail.dart';
import 'models.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

class MailAccountConfig {
  final String email;
  final String password;
  final String imapHost;
  final String smtpHost;

  MailAccountConfig({
    required this.email,
    required this.password,
    required this.imapHost,
    required this.smtpHost,
  });
}

class MailService {
  static Future<List<CleanEmail>> fetchInbox(MailAccountConfig cfg, {int limit = 20}) async {
    final client = ImapClient(isLogEnabled: false);
    final List<CleanEmail> result = [];

    try {
      await client.connectToServer(cfg.imapHost, 993, isSecure: true);
      await client.login(cfg.email, cfg.password);
      await client.selectInbox();

      final fetchResult = await client.fetchRecentMessages(
        messageCount: limit,
        criteria: 'BODY.PEEK[]',
      );

      for (final msg in fetchResult.messages) {
        var rawText = msg.decodeTextPlainPart();
        if (rawText == null || rawText.trim().isEmpty) {
          rawText = (msg.decodeTextHtmlPart() ?? '')
              .replaceAll(RegExp(r'<(style|script)[^>]*>[\s\S]*?</\1>', caseSensitive: false), '')
              .replaceAll(RegExp(r'<(br|p|div|tr|li)[^>]*>', caseSensitive: false), '\n')
              .replaceAll(RegExp(r'<[^>]*>'), ' ')
              .replaceAll(RegExp(r'(&nbsp;|&#160;|&#8202;|&#8203;)'), ' ')
              .replaceAll('&quot;', '"')
              .replaceAll('&amp;', '&')
              .replaceAll('&laquo;', '«')
              .replaceAll('&raquo;', '»')
              .replaceAll(RegExp(r'[ \t]+'), ' ')
              .replaceAll(RegExp(r'\n\s*\n+'), '\n\n');
        }
        final plainText = rawText;
        final files = msg.findContentInfo(disposition: ContentDisposition.attachment)
            .map((info) => info.fileName ?? 'file')
            .toList();

        result.add(CleanEmail(
          uid: msg.uid.toString(),
          account: cfg.email,
          senderName: msg.from?.first.personalName ?? msg.from?.first.email ?? 'Неизвестно',
          senderEmail: msg.from?.first.email ?? '',
          subject: msg.decodeSubject() ?? '(Без темы)',
          cleanBody: plainText.trim(),
          date: msg.decodeDate() ?? DateTime.now(),
          attachments: files,
          isRead: msg.isSeen,
        ));
      }
      await client.logout();
    } catch (e) {
      try { await client.logout(); } catch (_) {}
      rethrow;
    }
    return result;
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
    static Future<String?> downloadAttachment(MailAccountConfig cfg, String uid, String fileName) async {
    final client = ImapClient(isLogEnabled: false);
    try {
      await client.connectToServer(cfg.imapHost, 993, isSecure: true);
      await client.login(cfg.email, cfg.password);
      await client.selectInbox();

      final seq = MessageSequence.fromId(int.parse(uid));
      final fetchRes = await client.uidFetchMessages(seq, 'BODY.PEEK[]');
      if (fetchRes.messages.isEmpty) return null;

      final msg = fetchRes.messages.first;
      final parts = msg.findContentInfo(disposition: ContentDisposition.attachment);
      for (final info in parts) {
        if ((info.fileName ?? 'file') == fileName) {
          final part = msg.getPart(info.fetchId);
          final bytes = part?.decodeContentBinary();
          if (bytes != null) {
            final dir = await getTemporaryDirectory();
            final file = File('${dir.path}/$fileName');
            await file.writeAsBytes(bytes);
            await client.logout();
            return file.path;
          }
        }
      }
      await client.logout();
    } catch (e) {
      print('Ошибка скачивания вложения: $e');
    }
    return null;
  }

}

