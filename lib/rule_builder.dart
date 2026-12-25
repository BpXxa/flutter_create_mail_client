import 'package:flutter/material.dart';
import 'models.dart';
import 'rule_builder.dart';

class RulesManagerScreen extends StatefulWidget {
  final List<VirtualFolder> folders;
  final Function(VirtualFolder folder, bool isUpdate) onSaveFolder;
  final Function(VirtualFolder folder) onDeleteFolder;

  const RulesManagerScreen({
    super.key,
    required this.folders,
    required this.onSaveFolder,
    required this.onDeleteFolder,
  });

  @override
  State<RulesManagerScreen> createState() => _RulesManagerScreenState();
}

class _RulesManagerScreenState extends State<RulesManagerScreen> {
  void _renameFolder(VirtualFolder folder) {
    final ctrl = TextEditingController(text: folder.name);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Переименовать папку'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Название папки',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(
            onPressed: () {
              final newName = ctrl.text.trim();
              if (newName.isEmpty) return;
              final updated = VirtualFolder(
                id: folder.id,
                name: newName,
                hideFromInbox: folder.hideFromInbox,
                isEnabled: folder.isEnabled,
                rules: folder.rules,
                ttlDays: folder.ttlDays,
              );
              widget.onSaveFolder(updated, true);
              setState(() {});
              Navigator.pop(ctx);
            },
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final slices = widget.folders.where((f) => f.id != 'all' && f.id != 'trash' && !f.hideFromInbox).toList();
    final editableFolders = widget.folders
        .where((f) => f.id != 'all' && f.hideFromInbox && (f.id != 'trash' || f.rules.isNotEmpty))
        .toList();
    final selectableTargets = widget.folders.where((f) => f.id != 'all' && (f.id == 'trash' || f.hideFromInbox)).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Редактор правил')),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Новое правило'),
        onPressed: () => showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          builder: (_) => RuleBuilderSheet(
            existingFolders: selectableTargets,
            onSave: (f, isUpd) {
              widget.onSaveFolder(f, isUpd);
              setState(() {});
            },
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 80),
        children: [
          if (slices.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text('Срезы в меню', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.grey)),
            ),
            ...slices.map((s) => SwitchListTile(
                  secondary: Icon(s.id == 'unread' ? Icons.mark_email_unread_outlined : Icons.label_outline),
                  title: Text(s.name),
                  value: s.isEnabled,
                  onChanged: (val) {
                    final updated = VirtualFolder(
                      id: s.id,
                      name: s.name,
                      hideFromInbox: false,
                      isEnabled: val,
                      rules: s.rules,
                    );
                    widget.onSaveFolder(updated, true);
                    setState(() {});
                  },
                )),
            const Divider(),
          ],
          if (editableFolders.isEmpty)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: Text('Пока нет пользовательских правил')),
            )
          else
            ...editableFolders.map((folder) {
              final isTrash = folder.id == 'trash';
              return Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(isTrash ? Icons.delete_outline : Icons.folder, size: 20),
                          const SizedBox(width: 8),
                          Expanded(child: Text(folder.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
                          if (!isTrash) ...[
                            IconButton(
                              icon: const Icon(Icons.edit_outlined),
                              tooltip: 'Переименовать папку',
                              onPressed: () => _renameFolder(folder),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, color: Colors.red),
                              tooltip: 'Удалить папку',
                              onPressed: () {
                                widget.onDeleteFolder(folder);
                                setState(() {});
                              },
                            ),
                          ],
                        ],
                      ),
                      const Divider(),
                      ...folder.rules.asMap().entries.map((entry) {
                        final idx = entry.key;
                        final rule = entry.value;
                        final text = rule.conditions
                            .map((c) => '${c.field.name} ${c.operator.name} "${c.value}"')
                            .join(rule.matchAll ? ' И ' : ' ИЛИ ');
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('Правило ${idx + 1}: $text', style: const TextStyle(fontSize: 13)),
                          onTap: () => showModalBottomSheet(
                            context: context,
                            isScrollControlled: true,
                            builder: (_) => RuleBuilderSheet(
                              editFolder: folder,
                              editRuleIndex: idx,
                              onSave: (f, isUpd) {
                                widget.onSaveFolder(f, isUpd);
                                setState(() {});
                              },
                            ),
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.close, size: 18),
                            tooltip: 'Удалить это правило',
                            onPressed: () {
                              setState(() => folder.rules.removeAt(idx));
                              widget.onSaveFolder(folder, true);
                            },
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
