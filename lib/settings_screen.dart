import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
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
  final Future<void> Function()? onClearCache;
  final Future<void> Function()? onBackupRestored;

  const SettingsScreen({
    super.key,
    required this.accountsCount,
    required this.rulesCount,
    required this.vipContactsCount,
    required this.onOpenAccounts,
    required this.onOpenRules,
    required this.onOpenMenuTree,
    this.onClearCache,
    this.onBackupRestored,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _notifyEnabled = false;
  int _intervalMinutes = 30;
  bool _loaded = false;
  int _cacheBytes = 0;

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
    final mins = await StorageService.loadNotifyInterval();
    final bytes = await StorageService.getCacheSizeBytes();
    if (!mounted) return;
    setState(() {
      _notifyEnabled = en;
      _intervalMinutes = _intervals.containsKey(mins) ? mins : 30;
      _cacheBytes = bytes;
      _loaded = true;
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
  String get _formattedCacheSize {
    if (_cacheBytes < 1024) return '$_cacheBytes Б';
    if (_cacheBytes < 1024 * 1024) return '${(_cacheBytes / 1024).toStringAsFixed(1)} КБ';
    return '${(_cacheBytes / (1024 * 1024)).toStringAsFixed(1)} МБ';
  }

  Future<void> _confirmClearCache() async {
    if (widget.onClearCache == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Очистить кэш?'),
        content: const Text('Будут удалены сохранённые тексты писем и временные файлы просмотра. Ваши ящики, правила, контакты и список писем останутся на месте.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Очистить')),
        ],
      ),
    );
    if (ok != true) return;
    await widget.onClearCache!();
    final bytes = await StorageService.getCacheSizeBytes();
    if (!mounted) return;
    setState(() => _cacheBytes = bytes);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Кэш очищен')));
  }
  Future<String?> _askBackupPassword({required bool isExport, bool retry = false}) async {
    final ctrl = TextEditingController();
    bool obscure = true;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text(isExport ? 'Шифрование бэкапа' : 'Пароль резервной копии'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isExport
                    ? 'Бэкап включает пароли от ящиков и всегда шифруется. Оставьте поле пустым для встроенного ключа или задайте свой пароль:'
                    : (retry
                        ? 'Неверный пароль. Попробуйте ввести пароль ещё раз:'
                        : 'Этот файл защищён пользовательским паролем. Введите его для расшифровки:'),
                style: TextStyle(color: retry ? Colors.red : null, fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                autofocus: true,
                obscureText: obscure,
                decoration: InputDecoration(
                  labelText: isExport ? 'Свой пароль (необязательно)' : 'Пароль',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(obscure ? Icons.visibility : Icons.visibility_off),
                    onPressed: () => setDlgState(() => obscure = !obscure),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, null), child: const Text('Отмена')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: Text(isExport ? 'Сохранить' : 'Расшифровать'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportBackup() async {
    final pwd = await _askBackupPassword(isExport: true);
    if (pwd == null || !mounted) return;

    final jsonStr = await StorageService.exportBackupJson(customPassword: pwd);
    final dateStr = DateTime.now().toIso8601String().substring(0, 10);
    final savedPath = await FilePicker.platform.saveFile(
      dialogTitle: 'Сохранить зашифрованную резервную копию',
      fileName: 'ravenail_backup_$dateStr.json',
      bytes: utf8.encode(jsonStr),
    );
    if (savedPath != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Зашифрованная резервная копия сохранена')),
      );
    }
  }

  Future<void> _importBackup() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    final path = res?.files.single.path;
    if (path == null) return;

    final raw = await File(path).readAsString();
    String status = await StorageService.importBackupJson(raw);

    bool retry = false;
    while (status == 'wrong_password' && mounted) {
      final pwd = await _askBackupPassword(isExport: false, retry: retry);
      if (pwd == null) return;
      status = await StorageService.importBackupJson(raw, customPassword: pwd);
      retry = true;
    }

    if (!mounted) return;
    if (status != 'ok') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Неверный или повреждённый файл резервной копии')),
      );
      return;
    }

    await _loadPrefs();
    if (Platform.isAndroid || Platform.isIOS) {
      await BackgroundSyncService.applySchedule(
        enabled: _notifyEnabled,
        intervalMinutes: _intervalMinutes,
      );
    }
    if (widget.onBackupRestored != null) {
      await widget.onBackupRestored!();
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Настройки и пароли успешно восстановлены!')),
    );
    Navigator.pop(context);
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
          if (_loaded) ...[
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
            if (widget.onClearCache != null) ...[
              ListTile(
                leading: const Icon(Icons.cleaning_services_outlined),
                title: const Text('Очистить кэш'),
                subtitle: Text('Занято: $_formattedCacheSize (тексты писем и файлы просмотра)'),
                onTap: _cacheBytes > 0 ? _confirmClearCache : null,
              ),
              const Divider(height: 1),
            ],
            ListTile(
              leading: const Icon(Icons.upload_file_outlined),
              title: const Text('Экспорт настроек (бэкап)'),
              subtitle: const Text('Сохранить ящики с паролями, папки и контакты в зашифрованный JSON'),
              onTap: _exportBackup,
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.download_outlined),
              title: const Text('Импорт настроек (восстановить)'),
              subtitle: const Text('Загрузить резервную копию из файла JSON'),
              onTap: _importBackup,
            ),
            const Divider(height: 1),
          ],
        ],
      ),
    );
  }
}
