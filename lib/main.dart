import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'controllers/mantra_list_controller.dart';
import 'screens/home_screen.dart';
import 'screens/monthly_stats_screen.dart';
import 'widgets/mantra_editor_dialog.dart';

void main() {
  runApp(const MantraJapCounterApp());
}

class MantraJapCounterApp extends StatefulWidget {
  const MantraJapCounterApp({super.key, this.controller});

  final MantraListController? controller;

  @override
  State<MantraJapCounterApp> createState() => _MantraJapCounterAppState();
}

class _MantraJapCounterAppState extends State<MantraJapCounterApp> {
  late final MantraListController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? MantraListController();
    _controller.load();
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFFFF8F00);
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: _controller.themeModeNotifier,
      builder: (context, themeMode, _) {
        return MaterialApp(
          title: 'Mantra Jap Counter',
          debugShowCheckedModeBanner: false,
          themeMode: themeMode,
          theme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: seed,
            brightness: Brightness.light,
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: seed,
            brightness: Brightness.dark,
          ),
          home: AppShell(controller: _controller),
        );
      },
    );
  }
}

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.controller});

  final MantraListController controller;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _tabIndex = 0;

  Future<void> _showAddMantraDialog() async {
    final result = await MantraEditorDialog.show(
      context,
      existingMantraTexts: widget.controller.mantras.map((m) => m.text).toList(),
    );
    if (result == null) return;
    final created = await widget.controller.add(
      result.text,
      result.target,
      localeId: result.localeId,
      threshold: result.threshold,
      aliases: result.aliases,
      category: result.category,
    );
    if (result.startImmediately && created != null && mounted) {
      HomeScreen.openCounter(context, widget.controller, created);
    }
  }

  Future<void> _showDailyGoalDialog() async {
    final goal = await showDialog<int>(
      context: context,
      builder: (_) => _DailyGoalDialog(
        initialGoal: widget.controller.settings.dailyGoal,
      ),
    );
    if (goal != null) {
      await widget.controller.updateSettings(
        widget.controller.settings.copyWith(dailyGoal: goal),
      );
    }
  }

  Future<void> _showExportDialog() async {
    final json = widget.controller.exportBackup();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Export Backup JSON'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: SelectableText(
              json,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: json));
              if (dialogContext.mounted) {
                Navigator.of(dialogContext).pop();
              }
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Backup JSON copied to clipboard!'),
                  ),
                );
              }
            },
            icon: const Icon(Icons.copy, size: 18),
            label: const Text('Copy JSON'),
          ),
        ],
      ),
    );
  }

  Future<void> _showImportDialog() async {
    final imported = await showDialog<bool>(
      context: context,
      builder: (_) => _ImportBackupDialog(
        onImport: widget.controller.importBackup,
      ),
    );
    if (imported == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Backup restored successfully!')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 720;

    final bodyContent = IndexedStack(
      index: _tabIndex,
      children: [
        HomeScreen(controller: widget.controller, embedded: true),
        MonthlyStatsScreen(
          controller: widget.controller,
          onStartChantingRequested: () => setState(() => _tabIndex = 0),
        ),
      ],
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _tabIndex == 0 ? 'Mantra Jap Counter' : 'Monthly Naam Jap',
        ),
        actions: [
          ListenableBuilder(
            listenable: widget.controller,
            builder: (context, _) {
              final mode = widget.controller.settings.themeMode;
              final icon = switch (mode) {
                ThemeMode.light => Icons.light_mode,
                ThemeMode.dark => Icons.dark_mode,
                ThemeMode.system => Icons.brightness_auto,
              };
              final tooltip = switch (mode) {
                ThemeMode.light => 'Theme: Light (tap to switch)',
                ThemeMode.dark => 'Theme: Dark (tap to switch)',
                ThemeMode.system => 'Theme: System (tap to switch)',
              };
              return IconButton(
                tooltip: tooltip,
                onPressed: widget.controller.toggleThemeMode,
                icon: Icon(icon),
              );
            },
          ),
          PopupMenuButton<String>(
            tooltip: 'Backup & Goals',
            onSelected: (action) {
              switch (action) {
                case 'goal':
                  _showDailyGoalDialog();
                case 'export':
                  _showExportDialog();
                case 'import':
                  _showImportDialog();
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'goal',
                child: ListTile(
                  leading: Icon(Icons.flag_outlined),
                  title: Text('Set daily goal'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: 'export',
                child: ListTile(
                  leading: Icon(Icons.download_outlined),
                  title: Text('Export backup JSON'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: 'import',
                child: ListTile(
                  leading: Icon(Icons.upload_outlined),
                  title: Text('Restore backup JSON'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ],
      ),
      body: isWide
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: _tabIndex,
                  labelType: NavigationRailLabelType.all,
                  onDestinationSelected: (idx) =>
                      setState(() => _tabIndex = idx),
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.self_improvement_outlined),
                      selectedIcon: Icon(Icons.self_improvement),
                      label: Text('Mantras'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.bar_chart_outlined),
                      selectedIcon: Icon(Icons.bar_chart),
                      label: Text('Monthly Stats'),
                    ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: bodyContent),
              ],
            )
          : bodyContent,
      bottomNavigationBar: isWide
          ? null
          : NavigationBar(
              selectedIndex: _tabIndex,
              onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.self_improvement_outlined),
                  selectedIcon: Icon(Icons.self_improvement),
                  label: 'Mantras',
                ),
                NavigationDestination(
                  icon: Icon(Icons.bar_chart_outlined),
                  selectedIcon: Icon(Icons.bar_chart),
                  label: 'Monthly Stats',
                ),
              ],
            ),
      floatingActionButton: _tabIndex == 0
          ? FloatingActionButton.extended(
              onPressed: _showAddMantraDialog,
              icon: const Icon(Icons.add),
              label: const Text('Add Mantra'),
            )
          : null,
    );
  }
}

class _DailyGoalDialog extends StatefulWidget {
  const _DailyGoalDialog({required this.initialGoal});

  final int initialGoal;

  @override
  State<_DailyGoalDialog> createState() => _DailyGoalDialogState();
}

class _DailyGoalDialogState extends State<_DailyGoalDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _goalController;

  @override
  void initState() {
    super.initState();
    _goalController = TextEditingController(text: '${widget.initialGoal}');
  }

  @override
  void dispose() {
    _goalController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Daily Naam Jap Goal'),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _goalController,
          decoration: const InputDecoration(
            labelText: 'Daily goal',
            hintText: 'e.g. 108 or 1080',
            border: OutlineInputBorder(),
          ),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          validator: (value) {
            final n = int.tryParse(value ?? '');
            if (n == null || n < 1 || n > 1000000) {
              return 'Enter a goal between 1 and 1,000,000';
            }
            return null;
          },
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
                int.parse(_goalController.text.trim()),
              );
            }
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _ImportBackupDialog extends StatefulWidget {
  const _ImportBackupDialog({required this.onImport});

  final Future<String?> Function(String raw) onImport;

  @override
  State<_ImportBackupDialog> createState() => _ImportBackupDialogState();
}

class _ImportBackupDialogState extends State<_ImportBackupDialog> {
  final _textController = TextEditingController();
  String? _errorMsg;

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Restore Backup JSON'),
      content: SizedBox(
        width: 460,
        child: TextField(
          controller: _textController,
          maxLines: 8,
          decoration: InputDecoration(
            hintText: 'Paste exported backup JSON here…',
            border: const OutlineInputBorder(),
            errorText: _errorMsg,
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            final err = await widget.onImport(_textController.text);
            if (!mounted) return;
            if (err == null) {
              Navigator.of(this.context).pop(true);
            } else {
              setState(() {
                _errorMsg = err;
              });
            }
          },
          child: const Text('Restore'),
        ),
      ],
    );
  }
}
