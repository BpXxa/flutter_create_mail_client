import 'package:enough_mail/enough_mail.dart';
import 'models.dart';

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
        final plainText = msg.decodeTextPlainPart() ??
            HtmlToPlainTextConverter.convert(msg.decodeTextHtmlPart() ?? '');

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
      print('Ошибка IMAP (${cfg.email}): $e');
    }
    return result;
  }
