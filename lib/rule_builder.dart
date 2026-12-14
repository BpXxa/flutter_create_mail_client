import 'package:flutter/material.dart';
import 'models.dart';

class RuleBuilderSheet extends StatefulWidget {
  final Function(VirtualFolder) onSave;
  final CleanEmail? sourceEmail;

  const RuleBuilderSheet({super.key, required this.onSave, this.sourceEmail});

  @override
  State<RuleBuilderSheet> createState() => _RuleBuilderSheetState();
}

class _RuleBuilderSheetState extends State<RuleBuilderSheet> {
  late final TextEditingController _nameCtrl;
  bool _matchAll = true;
  bool _hideFromInbox = true;
  final List<RuleCondition> _conditions = [];

  FilterField _selectedField = FilterField.senderEmail;
  FilterOperator _selectedOp = FilterOperator.regex;
  final _valCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.sourceEmail?.senderName ?? '');
  }

  // Подставляем в редактор для правки (например, чтобы заменить имя на *@domain.ru)
  void _fillEditor(FilterField field, String val) {
    setState(() {
      _selectedField = field;
      _selectedOp = FilterOperator.regex;
      _valCtrl.text = val;
    });
  }

  void _addManualCondition() {
    if (_valCtrl.text.trim().isEmpty && _selectedField != FilterField.hasAttachments) return;
    setState(() {
      _conditions.add(RuleCondition(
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
            const Text('Правило для папки', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Название папки', border: OutlineInputBorder())),
            if (mail != null) ...[
              const SizedBox(height: 10),
              const Text('Нажмите, чтобы подставить и отредактировать:', style: TextStyle(fontSize: 12, color: Colors.grey)),
              Wrap(
                spacing: 6,
                children: [
                  ActionChip(label: Text('От: ${mail.senderEmail}'), onPressed: () => _fillEditor(FilterField.senderEmail, mail.senderEmail)),
                  ActionChip(label: Text('Тема: ${mail.subject}'), onPressed: () => _fillEditor(FilterField.subject, mail.subject)),
                  ActionChip(label: Text('Ящик: ${mail.account.split('@').first}'), onPressed: () => _fillEditor(FilterField.account, mail.account)),
                ],
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                const Text('Условия: '),
                ChoiceChip(label: const Text('Все (И)'), selected: _matchAll, onSelected: (_) => setState(() => _matchAll = true)),
                const SizedBox(width: 8),
                ChoiceChip(label: const Text('Любое (ИЛИ)'), selected: !_matchAll, onSelected: (_) => setState(() => _matchAll = false)),
              ],
            ),
            const Divider(),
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
                IconButton.filled(onPressed: _addManualCondition, icon: const Icon(Icons.add)),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: _conditions.map((c) => InputChip(
                label: Text('${c.field.name}: "${c.value}"'),
                onPressed: () {
                  _fillEditor(c.field, c.value);
                  setState(() => _conditions.remove(c));
                },
                onDeleted: () => setState(() => _conditions.remove(c)),
              )).toList(),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Скрывать письма из «Входящих»'),
              subtitle: Text(_hideFromInbox ? 'Сортирующая папка' : 'Срез (письма остаются во Входящих)', style: const TextStyle(fontSize: 12)),
              value: _hideFromInbox,
              onChanged: (v) => setState(() => _hideFromInbox = v),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  if (_nameCtrl.text.trim().isEmpty || _conditions.isEmpty) return;
                  widget.onSave(VirtualFolder(
                    id: DateTime.now().millisecondsSinceEpoch.toString(),
                    name: _nameCtrl.text.trim(),
                    matchAll: _matchAll,
                    hideFromInbox: _hideFromInbox,
                    conditions: _conditions,
                  ));
                  Navigator.pop(context);
                },
                child: const Text('Сохранить папку'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

