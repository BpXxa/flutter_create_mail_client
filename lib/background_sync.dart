import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:workmanager/workmanager.dart';
import 'mail_service.dart';
import 'storage_service.dart';

const String kVipCheckTaskName = 'ravenail_vip_check_task';
const String kVipCheckUniqueName = 'ravenail_vip_periodic_check';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      final enabled = await StorageService.loadNotifyEnabled();
      if (!enabled) return true;

      final contacts = await StorageService.loadContacts();
      final vipEmails = contacts
          .where((c) => c.notify)
          .map((c) => c.email.trim().toLowerCase())
          .toSet();
      if (vipEmails.isEmpty) return true;

      final accounts = await StorageService.loadAccounts();
      if (accounts.isEmpty) return true;

      final cachedEmails = await StorageService.loadEmails();
      final deletedUids = await StorageService.loadDeletedUids();
      final notifiedUids = await StorageService.loadNotifiedUids();

      final plugin = FlutterLocalNotificationsPlugin();
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      await plugin.initialize(settings: const InitializationSettings(android: androidInit));

      bool updatedNotified = false;
      int notifId = DateTime.now().millisecondsSinceEpoch % 100000;

      for (final acc in accounts) {
        final knownUids = cachedEmails
            .where((e) => e.account == acc.email)
            .map((e) => e.uid)
            .toSet();

        final delta = await MailService.syncDelta(acc, knownUids);
        final List newMails = delta['new'] ?? [];

        for (final m in newMails) {
          final key = '${m.account}_${m.uid}';
          if (m.isRead || deletedUids.contains(key) || notifiedUids.contains(key)) {
            continue;
          }
          final sender = m.senderEmail.trim().toLowerCase();
          if (vipEmails.contains(sender)) {
            final title = m.senderName.isNotEmpty ? m.senderName : m.senderEmail;
            const details = NotificationDetails(
              android: AndroidNotificationDetails(
                'vip_mail_channel',
                'Важные письма',
                channelDescription: 'Уведомления от избранных контактов',
                importance: Importance.high,
                priority: Priority.high,
              ),
            );
            await plugin.show(
              id: notifId++,
              title: title,
              body: m.subject,
              notificationDetails: details,
            );
            notifiedUids.add(key);
            updatedNotified = true;
          }
        }
      }

      if (updatedNotified) {
        await StorageService.saveNotifiedUids(notifiedUids);
      }
    } catch (e) {
      print('Ошибка фоновой проверки VIP-почты: $e');
    }
    return true;
  });
}

class BackgroundSyncService {
  static Future<void> init() async {
    await Workmanager().initialize(callbackDispatcher, isInDebugMode: false);
    final enabled = await StorageService.loadNotifyEnabled();
    final interval = await StorageService.loadNotifyInterval();
    await applySchedule(enabled: enabled, intervalMinutes: interval);
  }

  static Future<bool> requestPermission() async {
    final plugin = FlutterLocalNotificationsPlugin();
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    await plugin.initialize(settings: const InitializationSettings(android: androidInit));
    final androidImpl = plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    final granted = await androidImpl?.requestNotificationsPermission();
    return granted ?? true;
  }

  static Future<void> applySchedule({
    required bool enabled,
    required int intervalMinutes,
  }) async {
    await Workmanager().cancelByUniqueName(kVipCheckUniqueName);
    if (!enabled) return;

    final safeMinutes = intervalMinutes < 15 ? 15 : intervalMinutes;
    await Workmanager().registerPeriodicTask(
      kVipCheckUniqueName,
      kVipCheckTaskName,
      frequency: Duration(minutes: safeMinutes),
      constraints: Constraints(networkType: NetworkType.connected),
    );
  }
}
