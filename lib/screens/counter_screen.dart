import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../controllers/jap_counter_controller.dart';
import '../models/mantra.dart';
import '../widgets/progress_ring.dart';

class CounterScreen extends StatefulWidget {
  const CounterScreen({
    super.key,
    required this.mantra,
    required this.onMantraChanged,
    this.onJapDelta,
    this.onMalaCompleted,
    this.onJapProgress,
    this.autoAdvanceMala = false,
    this.tapAnywhereToCount = true,
    this.onSettingsChanged,
    this.speech,
    this.speechEngine,
  });

  final Mantra mantra;
  final ValueChanged<Mantra> onMantraChanged;
  final ValueChanged<int>? onJapDelta;
  final VoidCallback? onMalaCompleted;
  final void Function(Mantra updated, int delta, bool malaCompleted)?
  onJapProgress;
  final bool autoAdvanceMala;
  final bool tapAnywhereToCount;
  final void Function({bool? autoAdvanceMala, bool? tapAnywhereToCount})?
  onSettingsChanged;
  final SpeechToText? speech;
  final SpeechEngine? speechEngine;

  @override
  State<CounterScreen> createState() => _CounterScreenState();
}

class _CounterScreenState extends State<CounterScreen>
    with SingleTickerProviderStateMixin {
  late final JapCounterController _controller;
  late final AnimationController _pulseController;
  late final Animation<double> _pulseScale;
  final FocusNode _keyboardFocusNode = FocusNode();
  bool _completionDialogOpen = false;
  bool _completionHandledForCycle = false;
  double _ringTapScale = 1.0;

  @override
  void initState() {
    super.initState();
    _controller = JapCounterController(
      mantra: widget.mantra,
      onMantraChanged: widget.onMantraChanged,
      onJapDelta: widget.onJapDelta,
      onMalaCompleted: widget.onMalaCompleted,
      onJapProgress: widget.onJapProgress,
      autoAdvanceMala: widget.autoAdvanceMala,
      tapAnywhereToCount: widget.tapAnywhereToCount,
      speech: widget.speech,
      speechEngine: widget.speechEngine,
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

    if (_controller.malaJustAutoAdvanced) {
      _controller.acknowledgeAutoAdvance();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '🙏 Mala #${_controller.mantra.malasCompleted} completed! Continuing automatically.',
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      });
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

  void _handleRingTap() {
    if (!_controller.tapAnywhereToCount || _controller.mantra.isComplete) {
      return;
    }
    setState(() => _ringTapScale = 0.96);
    Future<void>.delayed(const Duration(milliseconds: 90), () {
      if (mounted) setState(() => _ringTapScale = 1.0);
    });
    _controller.manualIncrement();
  }

  void _toggleMic() {
    if (!_controller.speechAvailable || _controller.mantra.isComplete) return;
    if (_controller.isListening) {
      _controller.stopListening();
    } else {
      _controller.startListening();
    }
  }

  void _openSettingsSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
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
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Recognition & Counter Settings',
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
                      'Tip: Use Hindi (hi-IN) for Devanagari / Sanskrit mantras, or English India (en-IN) for fast English phonetics.',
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
                          _controller.rapidMode
                              ? '${(_controller.mantra.threshold * 100).round()}% (Rapid: ${(_controller.effectiveThreshold * 100).round()}%)'
                              : '${(_controller.mantra.threshold * 100).round()}%',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ],
                    ),
                    Slider(
                      value: _controller.mantra.threshold.clamp(0.50, 0.95),
                      min: 0.50,
                      max: 0.95,
                      divisions: 45,
                      label: '${(_controller.mantra.threshold * 100).round()}%',
                      onChanged: _controller.setThreshold,
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '50% Lenient (Fast)',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        Text(
                          '95% Strict',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Rapid Naam Jap mode'),
                      subtitle: const Text(
                        'Optimizes voice threshold for rapid continuous chanting',
                      ),
                      value: _controller.rapidMode,
                      onChanged: _controller.setRapidMode,
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Tap progress ring to count (+1)'),
                      subtitle: const Text(
                        'Tap the mala ring directly like digital beads',
                      ),
                      value: _controller.tapAnywhereToCount,
                      onChanged: (val) {
                        _controller.setTapAnywhereToCount(val);
                        widget.onSettingsChanged?.call(tapAnywhereToCount: val);
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Auto-advance to next mala'),
                      subtitle: const Text(
                        'Reset to 0 and keep counting on completion',
                      ),
                      value: _controller.autoAdvanceMala,
                      onChanged: (val) {
                        _controller.setAutoAdvanceMala(val);
                        widget.onSettingsChanged?.call(autoAdvanceMala: val);
                      },
                    ),
                    if (!kIsWeb)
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
    _keyboardFocusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isWide = MediaQuery.sizeOf(context).width >= 600;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.space): () {
          if (!_controller.mantra.isComplete) {
            _controller.manualIncrement();
          }
        },
        const SingleActivator(LogicalKeyboardKey.enter): () {
          if (!_controller.mantra.isComplete) {
            _controller.manualIncrement();
          }
        },
        const SingleActivator(LogicalKeyboardKey.backspace): () {
          _controller.undo();
        },
        const SingleActivator(LogicalKeyboardKey.keyM): _toggleMic,
      },
      child: Focus(
        focusNode: _keyboardFocusNode,
        autofocus: true,
        child: Scaffold(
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
              final scorePct = (_controller.lastMatchScore * 100).round();
              final needPct = (_controller.effectiveThreshold * 100).round();

              return SafeArea(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 16,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          if (!available ||
                              _controller.statusMessage.isNotEmpty) ...[
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              margin: const EdgeInsets.only(bottom: 14),
                              decoration: BoxDecoration(
                                color: scheme.errorContainer,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.mic_off,
                                    color: scheme.onErrorContainer,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      _controller.statusMessage.isNotEmpty
                                          ? '${_controller.statusMessage} Tap the ring, +1, or Spacebar to count.'
                                          : 'Voice recognition works in Chrome/Edge over HTTPS. Tap the ring or +1 to count anytime.',
                                      style: TextStyle(
                                        color: scheme.onErrorContainer,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          Text(
                            mantra.text,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Lifetime: ${mantra.lifetimeCount} japs • ${mantra.malasCompleted} malas',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                          const SizedBox(height: 12),
                          // Quick Voice Mode Controls (Rapid Mode + Speech Lang)
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            alignment: WrapAlignment.center,
                            children: [
                              FilterChip(
                                avatar: Icon(
                                  Icons.bolt,
                                  size: 16,
                                  color: _controller.rapidMode
                                      ? scheme.onSecondaryContainer
                                      : scheme.primary,
                                ),
                                label: Text(
                                  _controller.rapidMode
                                      ? 'Rapid Mode ($needPct%)'
                                      : 'Rapid Mode',
                                ),
                                selected: _controller.rapidMode,
                                onSelected: _controller.setRapidMode,
                              ),
                              if (available && _controller.localeId != null)
                                ActionChip(
                                  avatar: const Icon(Icons.translate, size: 16),
                                  label: Text(
                                    'Lang: ${_controller.localeId} • $needPct%',
                                  ),
                                  onPressed: _openSettingsSheet,
                                ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          GestureDetector(
                            onTap: _handleRingTap,
                            child: AnimatedScale(
                              scale: _ringTapScale,
                              duration: const Duration(milliseconds: 90),
                              child: Tooltip(
                                message: _controller.tapAnywhereToCount
                                    ? 'Tap ring to count +1'
                                    : '',
                                child: ProgressRing(
                                  count: mantra.count,
                                  target: mantra.target,
                                  malasCompleted: mantra.malasCompleted,
                                ),
                              ),
                            ),
                          ),
                          if (mantra.isComplete) ...[
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: _controller.startNextMala,
                              icon: const Icon(Icons.celebration),
                              label: Text(
                                'Start Next Mala #${mantra.malasCompleted + 2}',
                              ),
                            ),
                          ],
                          const SizedBox(height: 22),
                          ScaleTransition(
                            scale: _pulseScale,
                            child: SizedBox(
                              width: 84,
                              height: 84,
                              child: ElevatedButton(
                                onPressed: !available || mantra.isComplete
                                    ? null
                                    : _toggleMic,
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
                                  listening
                                      ? Icons.stop_rounded
                                      : Icons.mic_rounded,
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
                                ? 'Listening continuously… chant at any pace'
                                : available
                                ? 'Tap mic to start voice counting'
                                : 'Manual bead mode active',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: listening
                                      ? Colors.red.shade700
                                      : scheme.onSurfaceVariant,
                                ),
                          ),
                          const SizedBox(height: 16),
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
                                color: scheme.outlineVariant.withValues(
                                  alpha: 0.6,
                                ),
                              ),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  _controller.lastHeard.isEmpty
                                      ? 'Heard: —'
                                      : 'Heard: ${_controller.lastHeard}',
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                                if (_controller.lastHeard.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    'Phonetic match: $scorePct% (need $needPct%)',
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: scorePct >= needPct
                                              ? Colors.green.shade700
                                              : scheme.onSurfaceVariant,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            height: 36,
                            child: switch (_controller.feedback) {
                              MatchFeedback.matched => Chip(
                                backgroundColor: Colors.green.shade100,
                                side: BorderSide(color: Colors.green.shade300),
                                label: Text(
                                  '✓ Matched +${_controller.lastDelta} ($scorePct%)',
                                  style: TextStyle(
                                    color: Colors.green.shade900,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              MatchFeedback.notMatched => Chip(
                                backgroundColor: scheme.surfaceContainerHighest,
                                label: Text(
                                  '✗ Not matched ($scorePct% / need $needPct%)',
                                  style: TextStyle(
                                    color: scheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              MatchFeedback.none => const SizedBox.shrink(),
                            },
                          ),
                          const SizedBox(height: 16),
                          Wrap(
                            spacing: 12,
                            runSpacing: 10,
                            alignment: WrapAlignment.center,
                            children: [
                              OutlinedButton.icon(
                                onPressed: mantra.count > 0
                                    ? _controller.undo
                                    : null,
                                icon: const Icon(Icons.remove),
                                label: const Text('−1'),
                              ),
                              FilledButton.tonalIcon(
                                onPressed: mantra.isComplete
                                    ? null
                                    : _controller.manualIncrement,
                                icon: const Icon(Icons.add),
                                label: const Text('+1'),
                              ),
                              OutlinedButton.icon(
                                onPressed: _confirmReset,
                                icon: const Icon(Icons.refresh),
                                label: const Text('Reset'),
                              ),
                            ],
                          ),
                          if (isWide) ...[
                            const SizedBox(height: 18),
                            Text(
                              'Shortcuts: Space / Enter (+1) • Backspace (−1) • M (Mic)',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
