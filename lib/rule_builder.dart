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
        _hideFromInbox = match.hideFromInbox;
        _folderRules.addAll(match.rules);
      } else {
        _isCreatingNew = true;
        _nameCtrl = TextEditingController(text: initialName);
      }
    }
  }
  void _selectExistingFolder(VirtualFolder folder) {
    setState(() {
      _selectedExisting = folder;
      _isCreatingNew = false;
      _nameCtrl.text = folder.name;
      _hideFromInbox = folder.hideFromInbox;
      _folderRules
        ..clear()
        ..addAll(folder.rules);
    });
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
              child: Text('Выберите папку назначения', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: widget.existingFolders.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final f = widget.existingFolders[i];
                  final isTrash = f.id == 'trash';
                  return ListTile(
                    leading: Icon(isTrash ? Icons.delete_outline : (f.hideFromInbox ? Icons.folder_outlined : Icons.label_outline)),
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
    if (picked != null) _selectExistingFolder(picked);
  }

  void _save() {
    final isTrash = !_isCreatingNew && _selectedExisting?.id == 'trash';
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

    final allowEmptyRules = widget.sourceEmail == null && widget.editFolder == null && _isCreatingNew;
    if (_folderRules.isEmpty && !allowEmptyRules) return;

    final target = !_isCreatingNew
        ? _selectedExisting
        : widget.existingFolders.where((f) => f.id != 'trash' && f.name.toLowerCase() == name.toLowerCase()).firstOrNull;

    widget.onSave(
      VirtualFolder(
        id: target?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
        name: name,
        hideFromInbox: isTrash ? true : _hideFromInbox,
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
    final isTrash = !_isCreatingNew && _selectedExisting?.id == 'trash';

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.editFolder != null ? 'Редактирование папки' : 'Фильтр для писем', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            if (widget.editFolder == null && widget.existingFolders.isNotEmpty) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('Новая папка')),
                      selected: _isCreatingNew,
                      onSelected: (_) => setState(() {
                        _isCreatingNew = true;
                        _selectedExisting = null;
                        _folderRules.clear();
                      }),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('В существующую')),
                      selected: !_isCreatingNew,
                      onSelected: (_) {
                        final target = _selectedExisting ?? widget.existingFolders.first;
                        _selectExistingFolder(target);
                      },
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            if (_isCreatingNew || (widget.editFolder != null && !isTrash))
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Название папки', border: OutlineInputBorder(), isDense: true),
              )
            else
              InkWell(
                onTap: widget.editFolder != null ? null : _pickExistingFolder,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Папка назначения',
                    border: OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: Icon(Icons.arrow_drop_down),
                  ),
                  child: Text(_selectedExisting?.name ?? 'Выберите папку'),
                ),
              ),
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
