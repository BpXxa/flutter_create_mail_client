import 'package:flutter/material.dart';
import 'background_sync.dart';
import 'storage_service.dart';

class SettingsScreen extends StatefulWidget {
  final int accountsCount;
  final int rulesCount;
  final int vipContactsCount;
  final VoidCallback onOpenAccounts;
  final VoidCallback onOpenRules;
  final VoidCallback onOpenMenuTree;

  const SettingsScreen({
    super.key,
    required this.accountsCount,
    required this.rulesCount,
    required this.vipContactsCount,
    required this.onOpenAccounts,
    required this.onOpenRules,
    required this.onOpenMenuTree,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _notifyEnabled = false;
  int _intervalMinutes = 30;
  bool _loading = true;

  static const Map<int, String> _intervals = {
    15: 'Каждые 15 минут',
    30: 'Каждые 30 минут',
    60: 'Каждый час',
    180: 'Каждые 3 часа',
    360: 'Каждые 6 часов',
  };

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final en = await StorageService.loadNotifyEnabled();
    final iv = await StorageService.loadNotifyInterval();
    if (!mounted) return;
    setState(() {
      _notifyEnabled = en;
      _intervalMinutes = _intervals.containsKey(iv) ? iv : 30;
      _loading = false;
    });
  }

  Future<void> _toggleNotify(bool val) async {
    if (val) {
      final ok = await BackgroundSyncService.requestPermission();
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Разрешите уведомления в настройках телефона')),
        );
      }
    }
    setState(() => _notifyEnabled = val);
    await StorageService.saveNotifyEnabled(val);
    await BackgroundSyncService.applySchedule(enabled: val, intervalMinutes: _intervalMinutes);
  }

  Future<void> _changeInterval(int minutes) async {
    setState(() => _intervalMinutes = minutes);
    await StorageService.saveNotifyInterval(minutes);
    if (_notifyEnabled) {
      await BackgroundSyncService.applySchedule(enabled: true, intervalMinutes: minutes);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.manage_accounts_outlined),
            title: const Text('Почтовые ящики'),
            subtitle: Text('Подключено: ${widget.accountsCount}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: widget.onOpenAccounts,
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.tune),
            title: const Text('Редактор правил'),
            subtitle: Text('Активных папок с правилами: ${widget.rulesCount}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: widget.onOpenRules,
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.account_tree_outlined),
            title: const Text('Дерево папок'),
            subtitle: const Text('Порядок и вложенность разделов'),
            trailing: const Icon(Icons.chevron_right),
            onTap: widget.onOpenMenuTree,
          ),
          const Divider(height: 1),
          if (!_loading) ...[
            SwitchListTile(
              secondary: const Icon(Icons.notifications_active_outlined),
              title: const Text('VIP-уведомления в фоне'),
              subtitle: Text('Избранных контактов с колокольчиком: ${widget.vipContactsCount}'),
              value: _notifyEnabled,
              onChanged: _toggleNotify,
            ),
            if (_notifyEnabled)
              ListTile(
                leading: const Icon(Icons.schedule),
                title: const Text('Период проверки почты'),
                trailing: DropdownButton<int>(
                  value: _intervalMinutes,
                  underline: const SizedBox.shrink(),
                  items: _intervals.entries
                      .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) _changeInterval(v);
                  },
                ),
              ),
            const Divider(height: 1),
          ],
        ],
      ),
    );
  }
}
