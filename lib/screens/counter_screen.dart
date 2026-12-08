import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../controllers/jap_counter_controller.dart';
import '../models/mantra.dart';
import '../widgets/progress_ring.dart';

class CounterScreen extends StatefulWidget {
  const CounterScreen({
    super.key,
    required this.mantra,
    required this.onMantraChanged,
    this.speech,
  });

  final Mantra mantra;
  final ValueChanged<Mantra> onMantraChanged;
  final SpeechToText? speech;

  @override
  State<CounterScreen> createState() => _CounterScreenState();
}

class _CounterScreenState extends State<CounterScreen>
    with SingleTickerProviderStateMixin {
  late final JapCounterController _controller;
  late final AnimationController _pulseController;
  late final Animation<double> _pulseScale;
  bool _completionDialogOpen = false;
  bool _completionHandledForCycle = false;

  @override
  void initState() {
    super.initState();
    _controller = JapCounterController(
      mantra: widget.mantra,
      onMantraChanged: widget.onMantraChanged,
      speech: widget.speech,
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _pulseScale = Tween<double>(begin: 1.0, end: 1.12).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    _controller.addListener(_onControllerChanged);
    _controller.init();
  }

  void _onControllerChanged() {
    if (!mounted) return;

    if (_controller.isListening) {
      if (!_pulseController.isAnimating) {
        _pulseController.repeat(reverse: true);
      }
    } else {
      if (_pulseController.isAnimating) {
        _pulseController.stop();
        _pulseController.value = 0;
      }
    }

    if (!_controller.targetJustReached) {
      _completionHandledForCycle = false;
    } else if (!_completionDialogOpen && !_completionHandledForCycle) {
      _completionHandledForCycle = true;
      _completionDialogOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _showCompletionDialog();
        }
      });
    }
  }

  Future<void> _showCompletionDialog() async {
    final m = _controller.mantra;
    final action = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text('🙏 Jap complete — ${m.count} / ${m.target}'),
        content: Text(
          'You completed "${m.text}" (${m.target} recitations). Would you like to start the next mala?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('done'),
            child: const Text('Done'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop('next'),
            child: const Text('Start next mala'),
          ),
        ],
      ),
    );

    _completionDialogOpen = false;
    if (!mounted) return;

    if (action == 'next') {
      _controller.startNextMala();
    } else {
      _controller.acknowledgeTargetReached();
    }
  }

  Future<void> _confirmReset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reset count?'),
        content: const Text('Reset current jap count to 0?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      _controller.resetCount();
    }
  }

  void _openSettingsSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return ListenableBuilder(
          listenable: _controller,
          builder: (context, _) {
            final locales = _controller.locales;
            final currentLocale = _controller.localeId;
            final hasCurrentInList =
                currentLocale != null &&
                locales.any((l) => l.localeId == currentLocale);

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Recognition Settings',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 16),
                    InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Speech language',
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          value: hasCurrentInList ? currentLocale : null,
                          hint: Text(
                            currentLocale ??
                                (locales.isEmpty
                                    ? 'System default (speech unavailable)'
                                    : 'Select language'),
                          ),
                          items: locales.map((loc) {
                            return DropdownMenuItem<String>(
                              value: loc.localeId,
                              child: Text('${loc.name} (${loc.localeId})'),
                            );
                          }).toList(),
                          onChanged: locales.isEmpty
                              ? null
                              : (val) {
                                  if (val != null) {
                                    _controller.setLocale(val);
                                  }
                                },
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Tip: Hindi (hi_IN) works well for Sanskrit mantras',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Match strictness',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        Text(
                          '${(_controller.mantra.threshold * 100).round()}%',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ],
                    ),
                    Slider(
                      value: _controller.mantra.threshold.clamp(0.60, 0.95),
                      min: 0.60,
                      max: 0.95,
                      divisions: 7,
                      label: '${(_controller.mantra.threshold * 100).round()}%',
                      onChanged: _controller.setThreshold,
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Lenient',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        Text(
                          'Strict',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Keep screen awake'),
                      value: _controller.keepAwake,
                      onChanged: _controller.setKeepAwake,
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _pulseController.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Chant & Count'),
        actions: [
          IconButton(
            onPressed: _openSettingsSheet,
            icon: const Icon(Icons.settings),
            tooltip: 'Settings',
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) {
          final mantra = _controller.mantra;
          final listening = _controller.isListening;
          final available = _controller.speechAvailable;

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (!available) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: scheme.errorContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.mic_off, color: scheme.onErrorContainer),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _controller.statusMessage.isNotEmpty
                                  ? '${_controller.statusMessage}. You can still count manually with +1.'
                                  : 'Speech recognition unavailable. You can still count manually with +1.',
                              style: TextStyle(color: scheme.onErrorContainer),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  Text(
                    mantra.text,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 24),
                  ProgressRing(
                    count: mantra.count,
                    target: mantra.target,
                    malasCompleted: mantra.malasCompleted,
                  ),
                  const SizedBox(height: 28),
                  ScaleTransition(
                    scale: _pulseScale,
                    child: SizedBox(
                      width: 84,
                      height: 84,
                      child: ElevatedButton(
                        onPressed: !available || mantra.isComplete
                            ? null
                            : () {
                                if (listening) {
                                  _controller.stopListening();
                                } else {
                                  _controller.startListening();
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          shape: const CircleBorder(),
                          padding: EdgeInsets.zero,
                          backgroundColor: listening
                              ? Colors.red.shade600
                              : scheme.primary,
                          foregroundColor: Colors.white,
                          elevation: listening ? 8 : 4,
                        ),
                        child: Icon(
                          listening ? Icons.stop_rounded : Icons.mic_rounded,
                          size: 38,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    mantra.isComplete
                        ? 'Target reached!'
                        : listening
                        ? 'Listening… chant now'
                        : 'Tap mic to start',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: listening
                          ? Colors.red.shade700
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Text(
                      _controller.lastHeard.isEmpty
                          ? 'Heard: —'
                          : 'Heard: ${_controller.lastHeard}',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 36,
                    child: switch (_controller.feedback) {
                      MatchFeedback.matched => Chip(
                        backgroundColor: Colors.green.shade100,
                        side: BorderSide(color: Colors.green.shade300),
                        label: Text(
                          '✓ Matched +${_controller.lastDelta}',
                          style: TextStyle(
                            color: Colors.green.shade900,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      MatchFeedback.notMatched => Chip(
                        backgroundColor: scheme.surfaceContainerHighest,
                        label: Text(
                          '✗ Not the mantra',
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      MatchFeedback.none => const SizedBox.shrink(),
                    },
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        onPressed: mantra.count > 0 ? _controller.undo : null,
                        icon: const Icon(Icons.remove),
                        label: const Text('−1'),
                      ),
                      const SizedBox(width: 12),
                      FilledButton.tonalIcon(
                        onPressed: mantra.isComplete
                            ? null
                            : _controller.manualIncrement,
                        icon: const Icon(Icons.add),
                        label: const Text('+1'),
                      ),
                      const SizedBox(width: 12),
                      OutlinedButton.icon(
                        onPressed: _confirmReset,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Reset'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
