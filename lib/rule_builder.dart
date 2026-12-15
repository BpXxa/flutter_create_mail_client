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
