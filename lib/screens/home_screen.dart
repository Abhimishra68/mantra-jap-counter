import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controllers/mantra_list_controller.dart';
import '../models/mantra.dart';
import 'counter_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, MantraListController? controller})
    : _externalController = controller;

  final MantraListController? _externalController;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const List<int> _targetPresets = [11, 21, 51, 108, 1008];

  late final MantraListController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget._externalController == null;
    _controller = widget._externalController ?? MantraListController();
    _controller.load();
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  Future<void> _showMantraDialog({Mantra? existing}) async {
    final formKey = GlobalKey<FormState>();
    final textController = TextEditingController(text: existing?.text ?? '');
    final targetController = TextEditingController(
      text: '${existing?.target ?? 108}',
    );
    var selectedChip = existing?.target ?? 108;

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(existing == null ? 'Add Mantra' : 'Edit Mantra'),
              content: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextFormField(
                        controller: textController,
                        decoration: const InputDecoration(
                          labelText: 'Mantra',
                          hintText: 'e.g. Om Namah Shivaya',
                          border: OutlineInputBorder(),
                        ),
                        maxLines: 2,
                        textCapitalization: TextCapitalization.sentences,
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Please enter a mantra';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: targetController,
                        decoration: const InputDecoration(
                          labelText: 'Target count',
                          border: OutlineInputBorder(),
                        ),
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        onChanged: (value) {
                          final parsed = int.tryParse(value);
                          if (parsed != null) {
                            setDialogState(() {
                              selectedChip = parsed;
                            });
                          }
                        },
                        validator: (value) {
                          final parsed = int.tryParse(value ?? '');
                          if (parsed == null || parsed < 1) {
                            return 'Enter a target of at least 1';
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
                            selected: selectedChip == preset,
                            onSelected: (_) {
                              setDialogState(() {
                                selectedChip = preset;
                                targetController.text = '$preset';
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
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () {
                    if (formKey.currentState?.validate() ?? false) {
                      Navigator.of(dialogContext).pop(true);
                    }
                  },
                  child: Text(existing == null ? 'Add' : 'Save'),
                ),
              ],
            );
          },
        );
      },
    );

    if (saved == true) {
      final text = textController.text.trim();
      final target = int.parse(targetController.text.trim());
      if (existing == null) {
        await _controller.add(text, target);
      } else {
        await _controller.update(existing.copyWith(text: text, target: target));
      }
    }

    textController.dispose();
    targetController.dispose();
  }

  Future<void> _confirmDelete(Mantra mantra) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete mantra?'),
        content: Text('Delete "${mantra.text}" and its saved progress?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _controller.delete(mantra.id);
    }
  }

  void _openCounter(Mantra mantra) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CounterScreen(
          mantra: mantra,
          onMantraChanged: (updated) {
            _controller.update(updated);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Mantra Jap Counter')),
      body: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) {
          if (_controller.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          final mantras = _controller.mantras;
          if (mantras.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.self_improvement,
                      size: 64,
                      color: scheme.primary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No mantras added yet',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Tap "Add Mantra" below to set a mantra and target.',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
            itemCount: mantras.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final mantra = mantras[index];
              return Card(
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _openCounter(mantra),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    mantra.text,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    '${mantra.count} / ${mantra.target}  •  Malas: ${mantra.malasCompleted}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            PopupMenuButton<String>(
                              onSelected: (action) {
                                switch (action) {
                                  case 'edit':
                                    _showMantraDialog(existing: mantra);
                                  case 'reset':
                                    _controller.resetCount(mantra.id);
                                  case 'delete':
                                    _confirmDelete(mantra);
                                }
                              },
                              itemBuilder: (context) => const [
                                PopupMenuItem(
                                  value: 'edit',
                                  child: Text('Edit'),
                                ),
                                PopupMenuItem(
                                  value: 'reset',
                                  child: Text('Reset count'),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text('Delete'),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: mantra.progress,
                            minHeight: 7,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showMantraDialog(),
        icon: const Icon(Icons.add),
        label: const Text('Add Mantra'),
      ),
    );
  }
}
