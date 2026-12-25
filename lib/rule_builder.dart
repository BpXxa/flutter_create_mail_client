import 'package:flutter/material.dart';
import 'models.dart';

class RuleBuilderSheet extends StatefulWidget {
  final Function(VirtualFolder folder, bool isUpdate) onSave;
  final CleanEmail? sourceEmail;
  final List<VirtualFolder> existingFolders;
  final VirtualFolder? editFolder;
  final int? editRuleIndex;

  const RuleBuilderSheet({
    super.key,
    required this.onSave,
    this.sourceEmail,
    this.existingFolders = const [],
    this.editFolder,
    this.editRuleIndex,
  });

  @override
  State<RuleBuilderSheet> createState() => _RuleBuilderSheetState();
}

class _RuleBuilderSheetState extends State<RuleBuilderSheet> {
  late final TextEditingController _nameCtrl;
  VirtualFolder? _selectedExisting;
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
      _nameCtrl = TextEditingController(text: ef.name);
      _hideFromInbox = ef.hideFromInbox;
      _folderRules.addAll(ef.rules);

      final rIdx = widget.editRuleIndex;
      if (rIdx != null && rIdx >= 0 && rIdx < ef.rules.length) {
        final rule = ef.rules[rIdx];
        _ruleMatchAll = rule.matchAll;
        for (final c in rule.conditions) {
          if (c.field == FilterField.senderEmail) {
            _useSender = true;
            _senderCtrl.text = c.value;
          } else if (c.field == FilterField.subject) {
            _useSubject = true;
            _subjectCtrl.text = c.value;
          } else if (c.field == FilterField.account) {
            _useAccount = true;
            _accountCtrl.text = c.value;
          } else if (c.field == FilterField.hasAttachments) {
            _useAttachments = c.value == 'true';
          }
        }
      }
    } else {
      final initialName = mail != null ? _shortenFolderName(mail.senderName) : '';
      _nameCtrl = TextEditingController(text: initialName);
    }
  }

  Future<void> _pickExistingFolder() async {
    if (widget.existingFolders.isEmpty) return;
    final picked = await showModalBottomSheet<VirtualFolder>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Выберите папку', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: widget.existingFolders.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final f = widget.existingFolders[i];
                  return ListTile(
                    leading: Icon(f.id == 'trash' ? Icons.delete_outline : Icons.folder_outlined),
                    title: Text(f.name),
                    trailing: _selectedExisting?.id == f.id ? const Icon(Icons.check) : null,
                    onTap: () => Navigator.pop(ctx, f),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (picked != null) {
      setState(() {
        _selectedExisting = picked;
        _nameCtrl.text = picked.name;
        _hideFromInbox = picked.hideFromInbox;
        _folderRules
          ..clear()
          ..addAll(picked.rules);
      });
    }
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

    final rIdx = widget.editRuleIndex;
    if (rIdx != null && rIdx >= 0 && rIdx < _folderRules.length) {
      if (conditions.isEmpty) return;
      _folderRules[rIdx] = FilterRule(
        id: _folderRules[rIdx].id,
        matchAll: _ruleMatchAll,
        conditions: conditions,
      );
    } else if (conditions.isNotEmpty) {
      _folderRules.add(FilterRule(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        matchAll: _ruleMatchAll,
        conditions: conditions,
      ));
    }
    if (_folderRules.isEmpty) return;

    final target = _selectedExisting ??
        widget.existingFolders.where((f) => f.id != 'trash' && f.name.toLowerCase() == name.toLowerCase()).firstOrNull;

    widget.onSave(
      VirtualFolder(
        id: target?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
        name: name,
        hideFromInbox: isTrash ? true : _hideFromInbox,
        rules: _folderRules,
        ttlDays: target?.ttlDays ?? 0,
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
    bool bordered = false,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: bordered
          ? BoxDecoration(
              color: checked ? cs.primaryContainer.withOpacity(0.28) : cs.surfaceContainerHighest.withOpacity(0.3),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: checked ? cs.primary : cs.outlineVariant),
            )
          : null,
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
                      contentPadding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                    ),
                  )
                : InkWell(
                    onTap: () => onChanged(!checked),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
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
    final isEditingRule = widget.editRuleIndex != null;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isEditingRule
                  ? 'Редактирование правила'
                  : (widget.editFolder != null ? 'Редактирование папки' : 'Фильтр для писем'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _nameCtrl,
              readOnly: isTrash || isEditingRule || widget.editFolder != null,
              onChanged: (_) {
                if (_selectedExisting != null) {
                  setState(() {
                    _selectedExisting = null;
                    _folderRules.clear();
                  });
                }
              },
              decoration: InputDecoration(
                labelText: 'Папка (введите новую или выберите)',
                border: const OutlineInputBorder(),
                isDense: true,
                suffixIcon: (widget.editFolder == null && widget.existingFolders.isNotEmpty)
                    ? IconButton(
                        icon: const Icon(Icons.arrow_drop_down_circle_outlined),
                        tooltip: 'Выбрать существующую папку',
                        onPressed: _pickExistingFolder,
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 10),
            _buildConditionRow(
              checked: _useSender,
              onChanged: (v) => setState(() => _useSender = v ?? false),
              label: 'Отправитель (можно *домен.ru)',
              controller: _senderCtrl,
            ),
            _buildConditionRow(
              checked: _useSubject,
              onChanged: (v) => setState(() => _useSubject = v ?? false),
              label: 'Тема письма',
              controller: _subjectCtrl,
            ),
            _buildConditionRow(
              checked: _useAccount,
              onChanged: (v) => setState(() => _useAccount = v ?? false),
              label: 'Мой ящик',
              controller: _accountCtrl,
            ),
            _buildConditionRow(
              checked: _useAttachments,
              onChanged: (v) => setState(() => _useAttachments = v ?? false),
              label: 'Есть вложения',
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('Совпадение:', style: TextStyle(fontSize: 13)),
                ChoiceChip(
                  label: const Text('Все (И)'),
                  selected: _ruleMatchAll,
                  onSelected: (_) => setState(() => _ruleMatchAll = true),
                ),
                ChoiceChip(
                  label: const Text('Любое (ИЛИ)'),
                  selected: !_ruleMatchAll,
                  onSelected: (_) => setState(() => _ruleMatchAll = false),
                ),
              ],
            ),
            if (!isTrash && !isEditingRule)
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
