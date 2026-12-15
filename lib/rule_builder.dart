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

  // Быстрые переключатели из письма
  bool _useSender = false;
  late final TextEditingController _senderCtrl;
  bool _useSubject = false;
  late final TextEditingController _subjectCtrl;
  bool _useAccount = false;

  // Расширенные условия
  bool _showAdvanced = false;
  bool _ruleMatchAll = true;
  final List<RuleCondition> _extraConditions = [];
  FilterField _selectedField = FilterField.senderEmail;
  FilterOperator _selectedOp = FilterOperator.regex;
  final _valCtrl = TextEditingController();

  String _shortenFolderName(String raw) {
    final cleaned = raw.split(RegExp(r'\s*[—–\-:|]\s*')).first.trim();
    if (cleaned.length <= 24) return cleaned;
    return cleaned.substring(0, 24).trim();
  }

  @override
  void initState() {
    super.initState();
    final mail = widget.sourceEmail;
    _senderCtrl = TextEditingController(text: mail?.senderEmail ?? '');
    _subjectCtrl = TextEditingController(text: mail?.subject ?? '');
    _useSender = mail != null && mail.senderEmail.isNotEmpty;
    _showAdvanced = mail == null;

    final ef = widget.editFolder;
    if (ef != null) {
      _selectedExisting = ef;
      _nameCtrl = TextEditingController(text: ef.name);
      _hideFromInbox = ef.hideFromInbox;
      _folderRules.addAll(ef.rules);
    } else {
      final initialName = mail != null ? _shortenFolderName(mail.senderName) : '';
      _nameCtrl = TextEditingController(text: initialName);
      final match = widget.existingFolders
          .where((f) => f.name.toLowerCase() == initialName.toLowerCase())
          .firstOrNull;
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
  Widget _buildQuickField({
    required bool checked,
    required ValueChanged<bool?> onChanged,
    required String label,
    TextEditingController? controller,
    String? staticText,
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
                      child: Text('$label: $staticText', overflow: TextOverflow.ellipsis),
                    ),
                  ),
          ),
          const SizedBox(width: 8),
        ],
      ),
    );
  }

  void _save() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;

    final List<RuleCondition> conditions = [..._extraConditions];
    if (_useSender && _senderCtrl.text.trim().isNotEmpty) {
      conditions.add(RuleCondition(field: FilterField.senderEmail, operator: FilterOperator.regex, value: _senderCtrl.text.trim()));
    }
    if (_useSubject && _subjectCtrl.text.trim().isNotEmpty) {
      conditions.add(RuleCondition(field: FilterField.subject, operator: FilterOperator.regex, value: _subjectCtrl.text.trim()));
    }
    if (_useAccount && widget.sourceEmail != null) {
      conditions.add(RuleCondition(field: FilterField.account, operator: FilterOperator.equals, value: widget.sourceEmail!.account));
    }
    if (_valCtrl.text.trim().isNotEmpty) {
      conditions.add(RuleCondition(field: _selectedField, operator: _selectedOp, value: _valCtrl.text.trim()));
    }

    if (conditions.isNotEmpty) {
      _folderRules.add(FilterRule(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        matchAll: _ruleMatchAll,
        conditions: conditions,
      ));
    }
    if (_folderRules.isEmpty) return;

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
            Text(widget.editFolder != null ? 'Редактирование папки' : 'Фильтр для писем', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            if (widget.editFolder == null) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<VirtualFolder?>(
                value: _selectedExisting,
                decoration: const InputDecoration(labelText: 'Папка назначения', border: OutlineInputBorder(), isDense: true),
                items: [
                  const DropdownMenuItem(value: null, child: Text('+ Создать новую папку')),
                  ...widget.existingFolders.map((f) => DropdownMenuItem(value: f, child: Text('В папку: ${f.name}'))),
                ],
                onChanged: _selectExistingFolder,
              ),
            ],
            if (_selectedExisting == null) ...[
              const SizedBox(height: 10),
              TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Название папки', border: OutlineInputBorder(), isDense: true)),
            ],
            if (mail != null) ...[
              const SizedBox(height: 12),
              _buildQuickField(checked: _useSender, onChanged: (v) => setState(() => _useSender = v ?? false), label: 'Отправитель (можно *домен.ru)', controller: _senderCtrl),
              _buildQuickField(checked: _useSubject, onChanged: (v) => setState(() => _useSubject = v ?? false), label: 'Тема письма', controller: _subjectCtrl),
              _buildQuickField(checked: _useAccount, onChanged: (v) => setState(() => _useAccount = v ?? false), label: 'Только для ящика', staticText: mail.account.split('@').first),
            ],
            if (_folderRules.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('Уже в папке правил: ${_folderRules.length} (нажмите в редакторе, чтобы изменить)', style: const TextStyle(fontSize: 12, color: Colors.grey)),
            ],
            TextButton.icon(
              onPressed: () => setState(() => _showAdvanced = !_showAdvanced),
              icon: Icon(_showAdvanced ? Icons.expand_less : Icons.tune, size: 18),
              label: Text(_showAdvanced ? 'Скрыть доп. условия' : 'Доп. условия (И/ИЛИ, вложения)'),
            ),
            if (_showAdvanced) ...[
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Совпадение:', style: TextStyle(fontSize: 13)),
                  ChoiceChip(label: const Text('Все (И)'), selected: _ruleMatchAll, onSelected: (_) => setState(() => _ruleMatchAll = true)),
                  ChoiceChip(label: const Text('Любое (ИЛИ)'), selected: !_ruleMatchAll, onSelected: (_) => setState(() => _ruleMatchAll = false)),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(child: DropdownButton<FilterField>(isExpanded: true, value: _selectedField, items: FilterField.values.map((f) => DropdownMenuItem(value: f, child: Text(f.name))).toList(), onChanged: (v) => setState(() => _selectedField = v!))),
                  const SizedBox(width: 8),
                  Expanded(child: DropdownButton<FilterOperator>(isExpanded: true, value: _selectedOp, items: FilterOperator.values.map((o) => DropdownMenuItem(value: o, child: Text(o.name))).toList(), onChanged: (v) => setState(() => _selectedOp = v!))),
                ],
              ),
              Row(
                children: [
                  Expanded(child: TextField(controller: _valCtrl, decoration: const InputDecoration(hintText: 'Значение или *маска'))),
                  IconButton.filled(
                    onPressed: () {
                      if (_valCtrl.text.trim().isEmpty && _selectedField != FilterField.hasAttachments) return;
                      setState(() {
                        _extraConditions.add(RuleCondition(field: _selectedField, operator: _selectedOp, value: _selectedField == FilterField.hasAttachments ? 'true' : _valCtrl.text.trim()));
                        _valCtrl.clear();
                      });
                    },
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                children: _extraConditions.map((c) => InputChip(label: Text('${c.field.name}: "${c.value}"'), onDeleted: () => setState(() => _extraConditions.remove(c)))).toList(),
              ),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Скрывать письма из «Входящих»'),
              value: _hideFromInbox,
              onChanged: (v) => setState(() => _hideFromInbox = v),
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
