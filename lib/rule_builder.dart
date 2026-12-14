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
  bool _hideFromInbox = true;
  final List<FilterRule> _folderRules = [];
  VirtualFolder? _selectedExisting;

  bool _ruleMatchAll = true;
  final List<RuleCondition> _currentConditions = [];
  FilterField _selectedField = FilterField.senderEmail;
  FilterOperator _selectedOp = FilterOperator.regex;
  final _valCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final ef = widget.editFolder;
    if (ef != null) {
      _selectedExisting = ef;
      _nameCtrl = TextEditingController(text: ef.name);
      _hideFromInbox = ef.hideFromInbox;
      _folderRules.addAll(ef.rules);
    } else {
      final initialName = widget.sourceEmail?.senderName ?? '';
      _nameCtrl = TextEditingController(text: initialName);
      final match = widget.existingFolders.where((f) => f.name.toLowerCase() == initialName.toLowerCase()).firstOrNull;
      if (match != null) _selectExistingFolder(match);
    }
  }

  void _selectExistingFolder(VirtualFolder? folder) {
    setState(() {
      _selectedExisting = folder;
      if (folder != null) {
        _nameCtrl.text = folder.name;
        _hideFromInbox = folder.hideFromInbox;
        _folderRules
          ..clear()
          ..addAll(folder.rules);
      } else {
        _folderRules.clear();
      }
    });
  }

  void _fillEditor(FilterField field, String val) {
    setState(() {
      _selectedField = field;
      _selectedOp = FilterOperator.regex;
      _valCtrl.text = val;
    });
  }

  void _addCondition() {
    if (_valCtrl.text.trim().isEmpty && _selectedField != FilterField.hasAttachments) return;
    setState(() {
      _currentConditions.add(RuleCondition(
        field: _selectedField,
        operator: _selectedOp,
        value: _selectedField == FilterField.hasAttachments ? 'true' : _valCtrl.text.trim(),
      ));
      _valCtrl.clear();
    });
  }
  @override
  Widget build(BuildContext context) {
    final mail = widget.sourceEmail;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.editFolder != null ? 'Редактирование папки' : 'Настройка папки и правил', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            if (widget.editFolder == null) ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<VirtualFolder?>(
                value: _selectedExisting,
                decoration: const InputDecoration(labelText: 'Куда добавить правило', border: OutlineInputBorder()),
                items: [
                  const DropdownMenuItem(value: null, child: Text('+ Создать новую папку')),
                  ...widget.existingFolders.map((f) => DropdownMenuItem(value: f, child: Text('В папку: ${f.name}'))),
                ],
                onChanged: _selectExistingFolder,
              ),
            ],
            if (_selectedExisting == null) ...[
              const SizedBox(height: 8),
              TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Название новой папки', border: OutlineInputBorder())),
            ],
            if (_folderRules.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text('Активные правила папки (срабатывает любое):', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
              ..._folderRules.asMap().entries.map((e) {
                final desc = e.value.conditions.map((c) => '${c.field.name}="${c.value}"').join(e.value.matchAll ? ' И ' : ' ИЛИ ');
                return Card(
                  margin: const EdgeInsets.symmetric(vertical: 3),
                  child: ListTile(
                    dense: true,
                    title: Text('Правило ${e.key + 1}: $desc', style: const TextStyle(fontSize: 13)),
                    trailing: IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => setState(() => _folderRules.removeAt(e.key)),
                    ),
                  ),
                );
              }),
            ],
            const Divider(height: 20),
            const Text('Новое правило:', style: TextStyle(fontWeight: FontWeight.bold)),
            if (mail != null)
              Wrap(
                spacing: 6,
                children: [
                  ActionChip(label: Text('От: ${mail.senderEmail}'), onPressed: () => _fillEditor(FilterField.senderEmail, mail.senderEmail)),
                  ActionChip(label: Text('Тема: ${mail.subject}'), onPressed: () => _fillEditor(FilterField.subject, mail.subject)),
                  ActionChip(label: Text('Ящик: ${mail.account.split('@').first}'), onPressed: () => _fillEditor(FilterField.account, mail.account)),
                ],
              ),
            Row(
              children: [
                const Text('Условия внутри правила: '),
                ChoiceChip(label: const Text('Все (И)'), selected: _ruleMatchAll, onSelected: (_) => setState(() => _ruleMatchAll = true)),
                const SizedBox(width: 6),
                ChoiceChip(label: const Text('Любое (ИЛИ)'), selected: !_ruleMatchAll, onSelected: (_) => setState(() => _ruleMatchAll = false)),
              ],
            ),
            Row(
              children: [
                Expanded(child: DropdownButton<FilterField>(isExpanded: true, value: _selectedField, items: FilterField.values.map((f) => DropdownMenuItem(value: f, child: Text(f.name))).toList(), onChanged: (v) => setState(() => _selectedField = v!))),
                const SizedBox(width: 8),
                Expanded(child: DropdownButton<FilterOperator>(isExpanded: true, value: _selectedOp, items: FilterOperator.values.map((o) => DropdownMenuItem(value: o, child: Text(o.name))).toList(), onChanged: (v) => setState(() => _selectedOp = v!))),
              ],
            ),
            Row(
              children: [
                Expanded(child: TextField(controller: _valCtrl, decoration: const InputDecoration(hintText: 'Напр. *@domain.ru или слово'))),
                IconButton.filled(onPressed: _addCondition, icon: const Icon(Icons.add)),
              ],
            ),
            Wrap(
              spacing: 6,
              children: _currentConditions.map((c) => InputChip(
                label: Text('${c.field.name}: "${c.value}"'),
                onPressed: () { _fillEditor(c.field, c.value); setState(() => _currentConditions.remove(c)); },
                onDeleted: () => setState(() => _currentConditions.remove(c)),
              )).toList(),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Скрывать письма из «Входящих»'),
              value: _hideFromInbox,
              onChanged: (v) => setState(() => _hideFromInbox = v),
            ),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  final name = _nameCtrl.text.trim();
                  if (_currentConditions.isNotEmpty) {
                    _folderRules.add(FilterRule(
                      id: DateTime.now().millisecondsSinceEpoch.toString(),
                      matchAll: _ruleMatchAll,
                      conditions: List.from(_currentConditions),
                    ));
                  }
                  if (name.isEmpty || _folderRules.isEmpty) return;

                  final target = _selectedExisting ??
                      widget.existingFolders.where((f) => f.name.toLowerCase() == name.toLowerCase()).firstOrNull;

                  widget.onSave(
                    VirtualFolder(
                      id: target?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
                      name: name,
                      hideFromInbox: _hideFromInbox,
                      rules: _folderRules,
                    ),
                    target != null,
                  );
                  Navigator.pop(context);
                },
                child: const Text('Сохранить папку и правила'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
