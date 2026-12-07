import 'package:flutter/material.dart';

import '../controllers/mantra_list_controller.dart';
import '../models/mantra.dart';
import '../widgets/mantra_editor_dialog.dart';
import 'counter_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    MantraListController? controller,
    this.embedded = false,
  }) : _externalController = controller;

  final MantraListController? _externalController;
  final bool embedded;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final MantraListController _controller;
  late final bool _ownsController;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _ownsController = widget._externalController == null;
    _controller = widget._externalController ?? MantraListController();
    if (_ownsController) {
      _controller.load();
    }
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  Future<void> _showMantraDialog({Mantra? existing}) async {
    final result = await MantraEditorDialog.show(context, existing: existing);
    if (result == null) return;
    if (existing == null) {
      await _controller.add(result.text, result.target);
    } else {
      await _controller.update(
        existing.copyWith(text: result.text, target: result.target),
      );
    }
  }

  Future<void> _showPresetLibrary() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final existingTexts = _controller.mantras
            .map((m) => m.text.toLowerCase())
            .toSet();
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.75,
            ),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              children: [
                Text(
                  'Popular Mantra Library',
                  style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Tap any mantra to add it to your list.',
                  style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                    color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                for (final preset in MantraListController.presetLibrary)
                  Card(
                    child: ListTile(
                      title: Text(
                        preset.text,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${preset.category} • Target ${preset.target}',
                      ),
                      trailing: existingTexts.contains(preset.text.toLowerCase())
                          ? const Icon(Icons.check_circle, color: Colors.green)
                          : FilledButton.tonal(
                              onPressed: () async {
                                await _controller.add(
                                  preset.text,
                                  preset.target,
                                );
                                if (sheetContext.mounted) {
                                  Navigator.of(sheetContext).pop();
                                }
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Added "${preset.text}"'),
                                    ),
                                  );
                                }
                              },
                              child: const Text('Add'),
                            ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmDelete(Mantra mantra) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete mantra?'),
        content: Text(
          'Delete "${mantra.text}"? Historical monthly stats for past chants are preserved.',
        ),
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
          autoAdvanceMala: _controller.settings.autoAdvanceMala,
          tapAnywhereToCount: _controller.settings.tapAnywhereToCount,
          onMantraChanged: (updated) {
            _controller.update(updated);
          },
          onJapDelta: (delta) {
            final latest = _controller.mantras.firstWhere(
              (m) => m.id == mantra.id,
              orElse: () => mantra,
            );
            _controller.recordJap(latest, delta);
          },
          onMalaCompleted: () {
            final latest = _controller.mantras.firstWhere(
              (m) => m.id == mantra.id,
              orElse: () => mantra,
            );
            _controller.recordMalaCompleted(latest);
          },
          onSettingsChanged: ({autoAdvanceMala, tapAnywhereToCount}) {
            _controller.updateSettings(
              _controller.settings.copyWith(
                autoAdvanceMala: autoAdvanceMala,
                tapAnywhereToCount: tapAnywhereToCount,
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        if (_controller.isLoading) {
          return const Center(child: CircularProgressIndicator());
        }

        final allMantras = _controller.mantras;
        final query = _searchQuery.trim().toLowerCase();
        final mantras = query.isEmpty
            ? allMantras
            : allMantras
                  .where((m) => m.text.toLowerCase().contains(query))
                  .toList();

        final today = _controller.todayCount();
        final monthTotal = _controller.thisMonthCount();
        final streak = _controller.currentStreak();
        final goal = _controller.settings.dailyGoal;
        final goalProgress = _controller.dailyGoalProgress();

        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 92),
              children: [
                // Daily & Monthly Summary Banner
                Card(
                  color: scheme.primaryContainer.withValues(alpha: 0.45),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 16,
                          runSpacing: 10,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Today\'s Naam Jap',
                                  style: Theme.of(context).textTheme.labelMedium
                                      ?.copyWith(color: scheme.onSurfaceVariant),
                                ),
                                Text(
                                  '$today / $goal',
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ],
                            ),
                            Wrap(
                              spacing: 12,
                              runSpacing: 8,
                              children: [
                                _SummaryPill(
                                  icon: Icons.calendar_month,
                                  label: 'This Month: $monthTotal',
                                ),
                                _SummaryPill(
                                  icon: Icons.local_fire_department,
                                  label: 'Streak: $streak d',
                                ),
                                _SummaryPill(
                                  icon: Icons.all_inclusive,
                                  label:
                                      'Total: ${_controller.history.allTimeTotal}',
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: goalProgress,
                            minHeight: 8,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),

                // Toolbar: Search + Preset Library
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (allMantras.length > 3)
                      SizedBox(
                        width: 260,
                        child: TextField(
                          decoration: const InputDecoration(
                            hintText: 'Search mantras…',
                            prefixIcon: Icon(Icons.search, size: 20),
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (v) => setState(() => _searchQuery = v),
                        ),
                      ),
                    OutlinedButton.icon(
                      onPressed: _showPresetLibrary,
                      icon: const Icon(Icons.library_books, size: 18),
                      label: const Text('Preset Library'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                if (allMantras.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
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
                          'Tap "Add Mantra" below or pick from the Preset Library.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  )
                else if (mantras.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Center(
                      child: Text(
                        'No mantras match "$_searchQuery"',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                else
                  for (final mantra in mantras) ...[
                    Card(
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
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          mantra.text,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium
                                              ?.copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          '${mantra.count} / ${mantra.target}  •  Malas: ${mantra.malasCompleted}  •  Lifetime: ${mantra.lifetimeCount}',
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
                    ),
                    const SizedBox(height: 10),
                  ],
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) {
      return _buildBody(context);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Mantra Jap Counter')),
      body: _buildBody(context),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showMantraDialog(),
        icon: const Icon(Icons.add),
        label: const Text('Add Mantra'),
      ),
    );
  }
}

class _SummaryPill extends StatelessWidget {
  const _SummaryPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: scheme.primary),
          const SizedBox(width: 5),
          Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}
