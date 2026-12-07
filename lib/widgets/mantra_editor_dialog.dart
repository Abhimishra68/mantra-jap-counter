import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/mantra_matcher.dart';
import '../models/mantra.dart';

class MantraFormResult {
  const MantraFormResult({
    required this.text,
    required this.target,
    this.localeId,
    required this.threshold,
    this.aliases = const [],
    this.category,
    this.startImmediately = false,
  });

  final String text;
  final int target;
  final String? localeId;
  final double threshold;
  final List<String> aliases;
  final String? category;
  final bool startImmediately;
}

class MantraEditorDialog extends StatefulWidget {
  const MantraEditorDialog({
    super.key,
    this.existing,
    this.existingMantraTexts = const [],
  });

  final Mantra? existing;
  final List<String> existingMantraTexts;

  static Future<MantraFormResult?> show(
    BuildContext context, {
    Mantra? existing,
    List<String> existingMantraTexts = const [],
  }) {
    return showDialog<MantraFormResult>(
      context: context,
      builder: (_) => MantraEditorDialog(
        existing: existing,
        existingMantraTexts: existingMantraTexts,
      ),
    );
  }

  @override
  State<MantraEditorDialog> createState() => _MantraEditorDialogState();
}

class _MantraEditorDialogState extends State<MantraEditorDialog> {
  static const List<int> _targetPresets = [11, 21, 51, 108, 1008];
  static const List<String> _categoryPresets = [
    'Shiva',
    'Radha Naam',
    'Ram Naam',
    'Krishna',
    'Devi',
    'Ganesha',
    'Custom',
  ];
  static const List<({String? id, String label})> _localeOptions = [
    (id: null, label: 'Auto (Recommended)'),
    (id: 'en-IN', label: 'English (India) — en-IN'),
    (id: 'hi-IN', label: 'Hindi / Sanskrit — hi-IN'),
    (id: 'en-US', label: 'English (US) — en-US'),
    (id: 'mr-IN', label: 'Marathi — mr-IN'),
    (id: 'gu-IN', label: 'Gujarati — gu-IN'),
    (id: 'bn-IN', label: 'Bengali — bn-IN'),
    (id: 'pa-IN', label: 'Punjabi — pa-IN'),
  ];

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _textController;
  late final TextEditingController _targetController;
  late final TextEditingController _aliasController;
  late final TextEditingController _customCategoryController;
  late final TextEditingController _samplePhraseController;

  late int _selectedChip;
  late double _threshold;
  late String? _localeId;
  late List<String> _aliases;
  String? _selectedCategoryChip;
  bool _thresholdEditedManually = false;
  bool _localeEditedManually = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _textController = TextEditingController(text: existing?.text ?? '');
    _selectedChip = existing?.target ?? 108;
    _targetController = TextEditingController(text: '$_selectedChip');
    _aliasController = TextEditingController();
    _samplePhraseController = TextEditingController();

    _threshold = (existing?.threshold ?? 0.75).clamp(0.50, 0.95);
    _localeId = existing?.localeId?.replaceAll('_', '-');
    _aliases = List<String>.from(existing?.aliases ?? const []);
    _thresholdEditedManually = existing != null;
    _localeEditedManually = existing?.localeId != null;

    final existingCat = existing?.category?.trim();
    if (existingCat != null && existingCat.isNotEmpty) {
      if (_categoryPresets.contains(existingCat) && existingCat != 'Custom') {
        _selectedCategoryChip = existingCat;
        _customCategoryController = TextEditingController();
      } else {
        _selectedCategoryChip = 'Custom';
        _customCategoryController = TextEditingController(text: existingCat);
      }
    } else {
      _customCategoryController = TextEditingController();
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    _targetController.dispose();
    _aliasController.dispose();
    _customCategoryController.dispose();
    _samplePhraseController.dispose();
    super.dispose();
  }

  void _onMantraTextChanged(String raw) {
    final trimmed = raw.trim();
    setState(() {
      if (!_thresholdEditedManually && trimmed.isNotEmpty) {
        _threshold = MantraMatcher.recommendedThreshold(
          trimmed,
        ).clamp(0.50, 0.95);
      }
      if (!_localeEditedManually && trimmed.isNotEmpty) {
        _localeId = MantraMatcher.isLikelyIndicMantra(trimmed)
            ? 'hi-IN'
            : 'en-IN';
      }
    });
  }

  void _addAlias() {
    final candidate = _aliasController.text.trim();
    if (candidate.isEmpty) return;
    final alreadyExists = _aliases.any(
      (a) => a.toLowerCase() == candidate.toLowerCase(),
    );
    if (!alreadyExists &&
        candidate.toLowerCase() != _textController.text.trim().toLowerCase()) {
      setState(() {
        _aliases.add(candidate);
      });
    }
    _aliasController.clear();
  }

  String? _resolveCategory() {
    if (_selectedCategoryChip == null) return null;
    if (_selectedCategoryChip == 'Custom') {
      final custom = _customCategoryController.text.trim();
      return custom.isEmpty ? null : custom;
    }
    return _selectedCategoryChip;
  }

  void _submit({required bool startImmediately}) {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    // Also commit any pending text typed into the alias box before submitting.
    final pendingAlias = _aliasController.text.trim();
    final finalAliases = List<String>.from(_aliases);
    if (pendingAlias.isNotEmpty &&
        !finalAliases.any(
          (a) => a.toLowerCase() == pendingAlias.toLowerCase(),
        ) &&
        pendingAlias.toLowerCase() !=
            _textController.text.trim().toLowerCase()) {
      finalAliases.add(pendingAlias);
    }

    Navigator.of(context).pop(
      MantraFormResult(
        text: _textController.text.trim(),
        target: int.parse(_targetController.text.trim()),
        localeId: _localeId,
        threshold: _threshold,
        aliases: finalAliases,
        category: _resolveCategory(),
        startImmediately: startImmediately,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final currentText = _textController.text.trim();
    final hasNoPhonetics =
        currentText.isNotEmpty && !MantraMatcher(currentText).isValid;

    final existingLower = widget.existing?.text.trim().toLowerCase();
    final isDuplicate =
        currentText.isNotEmpty &&
        currentText.toLowerCase() != existingLower &&
        widget.existingMantraTexts.any(
          (t) => t.trim().toLowerCase() == currentText.toLowerCase(),
        );

    final sampleText = _samplePhraseController.text.trim();
    final previewAnalysis = (currentText.isNotEmpty && sampleText.isNotEmpty)
        ? MantraMatcher(
            currentText,
            threshold: _threshold,
            aliases: _aliases,
          ).analyze(sampleText)
        : null;

    return AlertDialog(
      title: Text(widget.existing == null ? 'Add Custom Mantra' : 'Edit Mantra'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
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
                    hintText: 'e.g. Om Namah Shivaya or ॐ नमः शिवाय',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 2,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: _onMantraTextChanged,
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
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: scheme.error),
                  ),
                ],
                if (isDuplicate) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Heads up: A mantra with this exact text already exists in your list.',
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: scheme.tertiary),
                  ),
                ],
                const SizedBox(height: 14),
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
                const SizedBox(height: 10),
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
                const SizedBox(height: 14),
                Text(
                  'Category (optional)',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _categoryPresets.map((cat) {
                    final selected = _selectedCategoryChip == cat;
                    return ChoiceChip(
                      label: Text(cat),
                      selected: selected,
                      onSelected: (isSel) {
                        setState(() {
                          _selectedCategoryChip = isSel ? cat : null;
                        });
                      },
                    );
                  }).toList(),
                ),
                if (_selectedCategoryChip == 'Custom') ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: _customCategoryController,
                    decoration: const InputDecoration(
                      labelText: 'Custom category name',
                      hintText: 'e.g. Morning Sankalp',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Text(
                  'Spoken Variants / Aliases (optional)',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  'Add alternate pronunciations or spellings that should also count.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _aliasController,
                        decoration: const InputDecoration(
                          labelText: 'Spoken variant',
                          hintText: 'e.g. Radhe Radhe',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        onSubmitted: (_) => _addAlias(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _addAlias,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add Variant'),
                    ),
                  ],
                ),
                if (_aliases.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final alias in _aliases)
                        InputChip(
                          label: Text(alias),
                          onDeleted: () {
                            setState(() {
                              _aliases.remove(alias);
                            });
                          },
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                Text(
                  'Live Voice-Match Tester',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _samplePhraseController,
                  decoration: const InputDecoration(
                    labelText: 'Test a sample spoken phrase',
                    hintText: 'Type what speech-to-text might hear…',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                if (previewAnalysis != null) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(
                        previewAnalysis.count > 0
                            ? Icons.check_circle
                            : Icons.cancel,
                        size: 18,
                        color: previewAnalysis.count > 0
                            ? Colors.green.shade700
                            : scheme.error,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          previewAnalysis.count > 0
                              ? '✓ Matches ${previewAnalysis.count}× (${(previewAnalysis.bestScore * 100).round()}%)'
                              : '✗ No match (${(previewAnalysis.bestScore * 100).round()}% / need ${(_threshold * 100).round()}%)',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: previewAnalysis.count > 0
                                ? Colors.green.shade800
                                : scheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text(
                    'Voice Language & Match Strictness (${(_threshold * 100).round()}%)',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  children: [
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String?>(
                      initialValue: _localeOptions.any((o) => o.id == _localeId)
                          ? _localeId
                          : null,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Preferred speech language',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      items: _localeOptions
                          .map(
                            (opt) => DropdownMenuItem<String?>(
                              value: opt.id,
                              child: Text(opt.label),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        setState(() {
                          _localeEditedManually = true;
                          _localeId = val;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Match strictness',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        Text(
                          '${(_threshold * 100).round()}%',
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                      ],
                    ),
                    Slider(
                      value: _threshold.clamp(0.50, 0.95),
                      min: 0.50,
                      max: 0.95,
                      divisions: 45,
                      label: '${(_threshold * 100).round()}%',
                      onChanged: (v) {
                        setState(() {
                          _thresholdEditedManually = true;
                          _threshold = v;
                        });
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (widget.existing == null)
          OutlinedButton.icon(
            onPressed: () => _submit(startImmediately: true),
            icon: const Icon(Icons.play_arrow, size: 18),
            label: const Text('Add & Chant'),
          ),
        FilledButton(
          onPressed: () => _submit(startImmediately: false),
          child: Text(widget.existing == null ? 'Add' : 'Save'),
        ),
      ],
    );
  }
}
