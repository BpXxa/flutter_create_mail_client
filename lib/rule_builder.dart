import 'package:flutter/material.dart';
import 'models.dart';

class RuleBuilderSheet extends StatefulWidget {
  final Function(VirtualFolder folder, bool isUpdate) onSave;
  final CleanEmail? sourceEmail;
  final List<VirtualFolder> existingFolders;
  final VirtualFolder? editFolder;

  const RuleBuilderSheet({
    super.key,
    required this.onSave,
    this.sourceEmail,
    this.existingFolders = const [],
    this.editFolder,
  });

  @override
  State<RuleBuilderSheet> createState() => _RuleBuilderSheetState();
}

class _RuleBuilderSheetState extends State<RuleBuilderSheet> {
  late final TextEditingController _nameCtrl;
  bool _isCreatingNew = true;
  VirtualFolder? _selectedExisting;
  String? _parentId;
  bool _hideFromInbox = true;
  final List<FilterRule> _folderRules = [];

  bool _ruleMatchAll = true;
  bool _useSender = false;
  late final TextEditingController _senderCtrl;
  bool _useSubject = false;
  late final TextEditingController _subjectCtrl;
  bool _useAccount = false;
  late final TextEditingController _accountCtrl;
  bool _useAttachments = false;

  String _shortenFolderName(String raw) {
    final cleaned = raw.split(RegExp(r'\s*[—–\-:|]\s*')).first.trim();
    return cleaned.length <= 24 ? cleaned : cleaned.substring(0, 24).trim();
  }

  @override
  void initState() {
    super.initState();
    final mail = widget.sourceEmail;
    _senderCtrl = TextEditingController(text: mail?.senderEmail ?? '');
    _subjectCtrl = TextEditingController(text: mail?.subject ?? '');
    _accountCtrl = TextEditingController(text: mail?.account ?? '');
    _useSender = mail != null && mail.senderEmail.isNotEmpty;

    final ef = widget.editFolder;
    if (ef != null) {
      _selectedExisting = ef;
      _isCreatingNew = false;
      _nameCtrl = TextEditingController(text: ef.name);
      _parentId = ef.parentId;
      _hideFromInbox = ef.hideFromInbox;
      _folderRules.addAll(ef.rules);
    } else {
      final initialName = mail != null ? _shortenFolderName(mail.senderName) : '';
      final match = widget.existingFolders
          .where((f) => f.id != 'trash' && f.name.toLowerCase() == initialName.toLowerCase())
          .firstOrNull;
      if (match != null) {
        _selectedExisting = match;
        _isCreatingNew = false;
        _nameCtrl = TextEditingController(text: match.name);
        _parentId = match.parentId;
        _hideFromInbox = match.hideFromInbox;
        _folderRules.addAll(match.rules);
      } else {
        _isCreatingNew = true;
        _nameCtrl = TextEditingController(text: initialName);
      }
    }
  }

  void _selectExistingFolder(VirtualFolder? folder) {
    setState(() {
      _selectedExisting = folder;
      if (folder != null) {
        _isCreatingNew = false;
        _nameCtrl.text = folder.name;
        _parentId = folder.parentId;
        _hideFromInbox = folder.hideFromInbox;
        _folderRules
          ..clear()
          ..addAll(folder.rules);
      } else {
        _isCreatingNew = true;
        _parentId = null;
        _folderRules.clear();
      }
    });
  }
  void _save() {
    final isTrash = _selectedExisting?.id == 'trash';
    final name = isTrash ? 'Корзина' : _nameCtrl.text.trim();
    if (name.isEmpty) return;

    final List<RuleCondition> conditions = [];
    if (_useSender && _senderCtrl.text.trim().isNotEmpty) {
      conditions.add(RuleCondition(field: FilterField.senderEmail, operator: FilterOperator.regex, value: _senderCtrl.text.trim()));
    }
    if (_useSubject && _subjectCtrl.text.trim().isNotEmpty) {
      conditions.add(RuleCondition(field: FilterField.subject, operator: FilterOperator.regex, value: _subjectCtrl.text.trim()));
    }
    if (_useAccount && _accountCtrl.text.trim().isNotEmpty) {
      conditions.add(RuleCondition(field: FilterField.account, operator: FilterOperator.regex, value: _accountCtrl.text.trim()));
    }
    if (_useAttachments) {
      conditions.add(RuleCondition(field: FilterField.hasAttachments, operator: FilterOperator.equals, value: 'true'));
    }

    if (conditions.isNotEmpty) {
      _folderRules.add(FilterRule(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        matchAll: _ruleMatchAll,
        conditions: conditions,
      ));
    }

    final allowEmptyRules = widget.sourceEmail == null && widget.editFolder == null && !isTrash;
    if (_folderRules.isEmpty && !allowEmptyRules) return;

    final target = _selectedExisting ??
        widget.existingFolders.where((f) => f.id != 'trash' && f.name.toLowerCase() == name.toLowerCase()).firstOrNull;

    widget.onSave(
      VirtualFolder(
        id: target?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
        name: name,
        hideFromInbox: isTrash ? true : _hideFromInbox,
        parentId: isTrash ? null : _parentId,
        rules: _folderRules,
      ),
      target != null,
    );
    Navigator.pop(context);
  }

  Widget _buildConditionRow({
    required bool checked,
    required ValueChanged<bool?> onChanged,
    required String label,
    TextEditingController? controller,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: checked ? cs.primaryContainer.withOpacity(0.28) : cs.surfaceContainerHighest.withOpacity(0.3),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: checked ? cs.primary : cs.outlineVariant),
      ),
      child: Row(
        children: [
          Checkbox(value: checked, onChanged: onChanged),
          Expanded(
            child: controller != null
                ? TextField(
                    controller: controller,
                    onChanged: (v) {
                      if (!checked && v.trim().isNotEmpty) onChanged(true);
                    },
                    decoration: InputDecoration(
                      labelText: label,
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                    ),
                  )
                : InkWell(
                    onTap: () => onChanged(!checked),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
                      child: Text(label),
                    ),
                  ),
          ),
          const SizedBox(width: 8),
        ],
      ),
    );
  }
  @override
  Widget build(BuildContext context) {
    final isTrash = _selectedExisting?.id == 'trash';
    // Для родительской папки доступны только корневые сортирующие папки (1-й уровень), кроме текущей
    final possibleParents = widget.existingFolders
        .where((f) => f.id != 'trash' && f.hideFromInbox && f.parentId == null && f.id != _selectedExisting?.id)
        .toList();

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.editFolder != null ? 'Редактирование папки' : 'Фильтр для писем', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            if ((widget.editFolder != null && !isTrash) || _isCreatingNew)
              TextField(
                controller: _nameCtrl,
                decoration: InputDecoration(
                  labelText: 'Название папки',
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: (widget.editFolder == null && widget.existingFolders.isNotEmpty)
                      ? IconButton(
                          icon: const Icon(Icons.list),
                          tooltip: 'Выбрать из существующих папок',
                          onPressed: () => setState(() {
                            _isCreatingNew = false;
                            _selectExistingFolder(widget.existingFolders.first);
                          }),
                        )
                      : null,
                ),
              )
            else
              DropdownButtonFormField<VirtualFolder?>(
                value: _selectedExisting,
                decoration: const InputDecoration(labelText: 'Папка назначения', border: OutlineInputBorder(), isDense: true),
                items: [
                  if (widget.editFolder == null)
                    const DropdownMenuItem(value: null, child: Text('+ Создать новую папку')),
                  ...widget.existingFolders.map((f) => DropdownMenuItem(value: f, child: Text(f.name))),
                ],
                onChanged: widget.editFolder != null ? null : _selectExistingFolder,
              ),
            if (!isTrash && _hideFromInbox && possibleParents.isNotEmpty) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<String?>(
                value: possibleParents.any((p) => p.id == _parentId) ? _parentId : null,
                decoration: const InputDecoration(labelText: 'Родительская папка', border: OutlineInputBorder(), isDense: true),
                items: [
                  const DropdownMenuItem(value: null, child: Text('Входящие (корень)')),
                  ...possibleParents.map((p) => DropdownMenuItem(value: p.id, child: Text(p.name))),
                ],
                onChanged: (v) => setState(() => _parentId = v),
              ),
            ],
            const SizedBox(height: 12),
            _buildConditionRow(checked: _useSender, onChanged: (v) => setState(() => _useSender = v ?? false), label: 'Отправитель (можно *домен.ru)', controller: _senderCtrl),
            _buildConditionRow(checked: _useSubject, onChanged: (v) => setState(() => _useSubject = v ?? false), label: 'Тема письма', controller: _subjectCtrl),
            _buildConditionRow(checked: _useAccount, onChanged: (v) => setState(() => _useAccount = v ?? false), label: 'Мой ящик', controller: _accountCtrl),
            _buildConditionRow(checked: _useAttachments, onChanged: (v) => setState(() => _useAttachments = v ?? false), label: 'Есть вложения'),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('Совпадение:', style: TextStyle(fontSize: 13)),
                ChoiceChip(label: const Text('Все (И)'), selected: _ruleMatchAll, onSelected: (_) => setState(() => _ruleMatchAll = true)),
                ChoiceChip(label: const Text('Любое (ИЛИ)'), selected: !_ruleMatchAll, onSelected: (_) => setState(() => _ruleMatchAll = false)),
              ],
            ),
            if (!isTrash)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Скрывать письма из «Входящих»'),
                value: _hideFromInbox,
                onChanged: (v) => setState(() {
                  _hideFromInbox = v;
                  if (!v) _parentId = null;
                }),
              ),
            SizedBox(
              width: double.infinity,
              child: FilledButton(onPressed: _save, child: const Text('Сохранить')),
            ),
          ],
        ),
      ),
    );
  }
}
