import 'package:flutter/material.dart';
import 'models.dart';

class MenuEditorScreen extends StatefulWidget {
  final List<VirtualFolder> folders;
  final List<MenuNode> menuTree;
  final Function(List<MenuNode> updatedTree) onSave;

  const MenuEditorScreen({
    super.key,
    required this.folders,
    required this.menuTree,
    required this.onSave,
  });

  @override
  State<MenuEditorScreen> createState() => _MenuEditorScreenState();
}

class _MenuEditorScreenState extends State<MenuEditorScreen> {
  late List<MenuNode> _tree;

  @override
  void initState() {
    super.initState();
    _tree = _normalizeTree(widget.menuTree);
  }

  // Синхронизируем дерево с актуальными папками (убираем удаленные, добавляем новые в конец 1-го уровня)
  List<MenuNode> _normalizeTree(List<MenuNode> raw) {
    final hidingFolders = widget.folders
        .where((f) => f.id != 'all' && f.id != 'trash' && f.hideFromInbox)
        .toList();
    final validIds = hidingFolders.map((f) => f.id).toSet();
    final seen = <String>{};
    final List<MenuNode> result = [];

    for (final node in raw) {
      if (!validIds.contains(node.folderId) || seen.contains(node.folderId)) continue;
      seen.add(node.folderId);
      final children = <String>[];
      for (final cId in node.childIds) {
        if (validIds.contains(cId) && !seen.contains(cId) && cId != node.folderId) {
          seen.add(cId);
          children.add(cId);
        }
      }
      result.add(MenuNode(folderId: node.folderId, childIds: children));
    }

    for (final f in hidingFolders) {
      if (!seen.contains(f.id)) {
        seen.add(f.id);
        result.add(MenuNode(folderId: f.id));
      }
    }
    return result;
  }

  String _folderName(String id) =>
      widget.folders.where((f) => f.id == id).firstOrNull?.name ?? id;

  void _commit() {
    setState(() {});
    widget.onSave(_tree);
  }

  Future<void> _moveIntoParent(int nodeIdx) async {
    final moving = _tree[nodeIdx];
    final candidates = [
      for (int i = 0; i < _tree.length; i++)
        if (i != nodeIdx) _tree[i],
    ];
    if (candidates.isEmpty) return;

    final target = await showModalBottomSheet<MenuNode>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Вложить «${_folderName(moving.folderId)}» в папку:', style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: candidates.map((c) => ListTile(
                  leading: const Icon(Icons.folder_outlined),
                  title: Text(_folderName(c.folderId)),
                  onTap: () => Navigator.pop(ctx, c),
                )).toList(),
              ),
            ),
          ],
        ),
      ),
    );

    if (target == null) return;
    _tree.removeAt(nodeIdx);
    target.childIds.add(moving.folderId);
    // Если у перемещаемой папки были свои подпапки — поднимаем их на 1-й уровень (максимум 2 уровня)
    for (final orphanId in moving.childIds) {
      _tree.add(MenuNode(folderId: orphanId));
    }
    _commit();
  }

  @override
  Widget build(BuildContext context) {
    final slices = widget.folders.where((f) => f.id != 'all' && f.id != 'trash' && !f.hideFromInbox).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Дерево папок в меню')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const ListTile(
            leading: Icon(Icons.inbox),
            title: Text('Входящие (корень)', style: TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('Все новые письма попадают сюда'),
          ),
          const Divider(height: 1),
          for (int i = 0; i < _tree.length; i++) ...[
            ListTile(
              contentPadding: const EdgeInsets.only(left: 24, right: 8),
              leading: const Icon(Icons.folder),
              title: Text(_folderName(_tree[i].folderId), style: const TextStyle(fontWeight: FontWeight.w600)),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (i > 0)
                    IconButton(
                      icon: const Icon(Icons.arrow_upward, size: 20),
                      tooltip: 'Выше',
                      onPressed: () {
                        final item = _tree.removeAt(i);
                        _tree.insert(i - 1, item);
                        _commit();
                      },
                    ),
                  if (i < _tree.length - 1)
                    IconButton(
                      icon: const Icon(Icons.arrow_downward, size: 20),
                      tooltip: 'Ниже',
                      onPressed: () {
                        final item = _tree.removeAt(i);
                        _tree.insert(i + 1, item);
                        _commit();
                      },
                    ),
                  if (_tree.length > 1)
                    IconButton(
                      icon: const Icon(Icons.subdirectory_arrow_right, size: 20),
                      tooltip: 'Сделать подпапкой',
                      onPressed: () => _moveIntoParent(i),
                    ),
                ],
              ),
            ),
            for (int cIdx = 0; cIdx < _tree[i].childIds.length; cIdx++)
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.only(left: 48, right: 8),
                leading: const Text('└─ 📁', style: TextStyle(fontSize: 15)),
                title: Text(_folderName(_tree[i].childIds[cIdx])),
                trailing: IconButton(
                  icon: const Icon(Icons.west, size: 20),
                  tooltip: 'Вынести на 1-й уровень',
                  onPressed: () {
                    final movedId = _tree[i].childIds.removeAt(cIdx);
                    _tree.insert(i + 1, MenuNode(folderId: movedId));
                    _commit();
                  },
                ),
              ),
            const Divider(height: 1),
          ],
          if (slices.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text('Срезы / Теги (отдельно от дерева)', style: TextStyle(fontSize: 12, color: Colors.grey)),
            ),
            ...slices.map((s) => ListTile(
                  dense: true,
                  leading: const Icon(Icons.label_outline),
                  title: Text(s.name),
                )),
          ],
          const Divider(height: 1),
          const ListTile(
            dense: true,
            leading: Icon(Icons.delete_outline),
            title: Text('Корзина'),
          ),
        ],
      ),
    );
  }
}

