import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/mantra_matcher.dart';
import '../models/mantra.dart';

class MantraFormResult {
  const MantraFormResult({required this.text, required this.target});

  final String text;
  final int target;
}

class MantraEditorDialog extends StatefulWidget {
  const MantraEditorDialog({super.key, this.existing});

  final Mantra? existing;

  static Future<MantraFormResult?> show(
    BuildContext context, {
    Mantra? existing,
  }) {
    return showDialog<MantraFormResult>(
      context: context,
      builder: (_) => MantraEditorDialog(existing: existing),
    );
  }

  @override
  State<MantraEditorDialog> createState() => _MantraEditorDialogState();
}

class _MantraEditorDialogState extends State<MantraEditorDialog> {
  static const List<int> _targetPresets = [11, 21, 51, 108, 1008];

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _textController;
  late final TextEditingController _targetController;
  late int _selectedChip;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController(text: widget.existing?.text ?? '');
    _selectedChip = widget.existing?.target ?? 108;
    _targetController = TextEditingController(text: '$_selectedChip');
  }

  @override
  void dispose() {
    _textController.dispose();
    _targetController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentText = _textController.text.trim();
    final hasNoPhonetics =
        currentText.isNotEmpty && !MantraMatcher(currentText).isValid;

    return AlertDialog(
      title: Text(widget.existing == null ? 'Add Mantra' : 'Edit Mantra'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                controller: _textController,
                decoration: const InputDecoration(
                  labelText: 'Mantra',
                  hintText: 'e.g. Om Namah Shivaya',
                  border: OutlineInputBorder(),
                ),
                maxLines: 2,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() {}),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Please enter a mantra';
                  }
                  return null;
                },
              ),
              if (hasNoPhonetics) ...[
                const SizedBox(height: 8),
                Text(
                  'Note: No phonetic letters detected — voice recognition will be skipped; manual counting (+1) still works.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              TextFormField(
                controller: _targetController,
                decoration: const InputDecoration(
                  labelText: 'Target count',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (value) {
                  final parsed = int.tryParse(value);
                  if (parsed != null) {
                    setState(() {
                      _selectedChip = parsed;
                    });
                  }
                },
                validator: (value) {
                  final parsed = int.tryParse(value ?? '');
                  if (parsed == null || parsed < 1 || parsed > 1000000) {
                    return 'Enter a target between 1 and 1,000,000';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _targetPresets.map((preset) {
                  return ChoiceChip(
                    label: Text('$preset'),
                    selected: _selectedChip == preset,
                    onSelected: (_) {
                      setState(() {
                        _selectedChip = preset;
                        _targetController.text = '$preset';
                      });
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (_formKey.currentState?.validate() ?? false) {
              Navigator.of(context).pop(
                MantraFormResult(
                  text: _textController.text.trim(),
                  target: int.parse(_targetController.text.trim()),
                ),
              );
            }
          },
          child: Text(widget.existing == null ? 'Add' : 'Save'),
        ),
      ],
    );
  }
}
