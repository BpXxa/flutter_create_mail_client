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
  @override
  Widget build(BuildContext context) {
    final editableFolders = widget.folders
        .where((f) => f.id != 'all' && (f.id != 'trash' || f.rules.isNotEmpty))
        .toList();
    final selectableTargets = widget.folders.where((f) => f.id != 'all').toList();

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
      body: editableFolders.isEmpty
          ? const Center(child: Text('Пока нет пользовательских правил'))
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 80),
              itemCount: editableFolders.length,
              itemBuilder: (ctx, i) {
                final folder = editableFolders[i];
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
                            Icon(isTrash ? Icons.delete_outline : (folder.hideFromInbox ? Icons.folder : Icons.label_outline), size: 20),
                            const SizedBox(width: 8),
                            Expanded(child: Text(folder.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
                            IconButton(
                              icon: const Icon(Icons.edit_outlined),
                              tooltip: 'Редактировать папку и правила',
                              onPressed: () => showModalBottomSheet(
                                context: context,
                                isScrollControlled: true,
                                builder: (_) => RuleBuilderSheet(
                                  editFolder: folder,
                                  existingFolders: selectableTargets,
                                  onSave: (f, isUpd) {
                                    widget.onSaveFolder(f, isUpd);
                                    setState(() {});
                                  },
                                ),
                              ),
                            ),
                            if (!isTrash)
                              IconButton(
                                icon: const Icon(Icons.delete_outline, color: Colors.red),
                                tooltip: 'Удалить папку',
                                onPressed: () {
                                  widget.onDeleteFolder(folder);
                                  setState(() {});
                                },
                              ),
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
              },
            ),
    );
  }
}
