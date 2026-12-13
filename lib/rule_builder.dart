import 'package:flutter/material.dart';
import 'models.dart';

class RuleBuilderSheet extends StatefulWidget {
  final Function(VirtualFolder) onSave;

  const RuleBuilderSheet({super.key, required this.onSave});

  @override
  State<RuleBuilderSheet> createState() => _RuleBuilderSheetState();
}

class _RuleBuilderSheetState extends State<RuleBuilderSheet> {
  final _nameCtrl = TextEditingController();
  bool _matchAll = true; // true = И, false = ИЛИ
  final List<RuleCondition> _conditions = [];

  FilterField _selectedField = FilterField.subject;
  FilterOperator _selectedOp = FilterOperator.contains;
  final _valCtrl = TextEditingController();

  void _addCondition() {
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
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Новая виртуальная папка', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: 'Название папки', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const Text('Совпадение условий: '),
                ChoiceChip(label: const Text('И (Все)'), selected: _matchAll, onSelected: (_) => setState(() => _matchAll = true)),
                const SizedBox(width: 8),
                ChoiceChip(label: const Text('ИЛИ (Любое)'), selected: !_matchAll, onSelected: (_) => setState(() => _matchAll = false)),
              ],
            ),

            const Divider(height: 20),
            Row(
              children: [
                Expanded(
                  child: DropdownButton<FilterField>(
                    isExpanded: true,
                    value: _selectedField,
                    items: FilterField.values.map((f) => DropdownMenuItem(value: f, child: Text(f.name))).toList(),
                    onChanged: (v) => setState(() => _selectedField = v!),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButton<FilterOperator>(
                    isExpanded: true,
                    value: _selectedOp,
                    items: FilterOperator.values.map((o) => DropdownMenuItem(value: o, child: Text(o.name))).toList(),
                    onChanged: (v) => setState(() => _selectedOp = v!),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _valCtrl,
                    decoration: const InputDecoration(hintText: 'Значение или RegEx (напр. \\d{4})'),
                  ),
                ),
                IconButton.filled(onPressed: _addCondition, icon: const Icon(Icons.add)),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: _conditions.map((c) => Chip(
                label: Text('${c.field.name} ${c.operator.name} "${c.value}"'),
                onDeleted: () => setState(() => _conditions.remove(c)),
              )).toList(),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  if (_nameCtrl.text.trim().isEmpty || _conditions.isEmpty) return;
                  widget.onSave(VirtualFolder(
                    id: DateTime.now().millisecondsSinceEpoch.toString(),
                    name: _nameCtrl.text.trim(),
                    matchAll: _matchAll,
                    conditions: _conditions,
                  ));
                  Navigator.pop(context);
                },
                child: const Text('Создать папку'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

