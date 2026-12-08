import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../controllers/jap_counter_controller.dart';
import '../models/app_settings.dart';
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
    this.initialSettings = const AppSettings(),
    this.onAppSettingsChanged,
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
  final AppSettings initialSettings;
  final ValueChanged<AppSettings>? onAppSettingsChanged;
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
  late AppSettings _settings;
  final FocusNode _keyboardFocusNode = FocusNode();
  bool _completionDialogOpen = false;
  bool _completionHandledForCycle = false;
  bool _showLiveMonitor = false;
  double _ringTapScale = 1.0;

  @override
  void initState() {
    super.initState();
    _settings = widget.initialSettings;
    _controller = JapCounterController(
      mantra: widget.mantra,
      onMantraChanged: widget.onMantraChanged,
      onJapDelta: widget.onJapDelta,
      onMalaCompleted: widget.onMalaCompleted,
      onJapProgress: widget.onJapProgress,
      autoAdvanceMala: widget.autoAdvanceMala,
      tapAnywhereToCount: widget.tapAnywhereToCount,
      voiceEngineMode: _settings.voiceEngineMode,
      geminiApiKey: _settings.geminiApiKey,
      geminiProxyUrl: _settings.geminiProxyUrl,
      geminiModel: _settings.geminiModel,
      acousticSensitivity: _settings.acousticSensitivity,
      acousticMinGapMs: _settings.acousticMinGapMs,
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

  void _persistSettings(AppSettings next) {
    _settings = next;
    widget.onAppSettingsChanged?.call(next);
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

  Future<bool> _showGeminiSetupDialog() async {
    final result = await showDialog<_GeminiSetupResult>(
      context: context,
      builder: (_) => _GeminiSetupDialog(
        initialApiKey: _controller.geminiApiKey,
        initialProxyUrl: _controller.geminiProxyUrl,
        initialModel: _controller.geminiModel,
      ),
    );
    if (result == null) return false;
    _controller.setGeminiConfig(
      apiKey: result.apiKey,
      proxyUrl: result.proxyUrl,
      model: result.model,
    );
    _persistSettings(
      _settings.copyWith(
        geminiApiKey: result.apiKey,
        geminiProxyUrl: result.proxyUrl,
        geminiModel: result.model,
      ),
    );
    return _controller.hasGeminiCredentials;
  }

  Future<void> _selectVoiceEngine(VoiceEngineMode mode) async {
    await _controller.setVoiceEngineMode(mode);
    _persistSettings(_settings.copyWith(voiceEngineMode: mode));
    if (mode == VoiceEngineMode.geminiLive &&
        !_controller.hasGeminiCredentials &&
        mounted) {
      await _showGeminiSetupDialog();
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

  Future<void> _toggleMic() async {
    if (!_controller.speechAvailable || _controller.mantra.isComplete) return;
    if (_controller.isListening) {
      await _controller.stopListening();
      return;
    }
    if (_controller.voiceEngineMode == VoiceEngineMode.geminiLive &&
        !_controller.hasGeminiCredentials) {
      final configured = await _showGeminiSetupDialog();
      if (!configured || !mounted) return;
    }
    await _controller.startListening();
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
                      'Voice Engine & Counter Settings',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Recognition Engine',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('Smart Voice (hi-IN)'),
                          selected:
                              _controller.voiceEngineMode ==
                              VoiceEngineMode.browserSpeech,
                          onSelected: (_) => _selectVoiceEngine(
                            VoiceEngineMode.browserSpeech,
                          ),
                        ),
                        ChoiceChip(
                          label: const Text('Gemini Live AI'),
                          selected:
                              _controller.voiceEngineMode ==
                              VoiceEngineMode.geminiLive,
                          onSelected: (_) =>
                              _selectVoiceEngine(VoiceEngineMode.geminiLive),
                        ),
                        ChoiceChip(
                          label: const Text('Rapid Pulse (Offline)'),
                          selected:
                              _controller.voiceEngineMode ==
                              VoiceEngineMode.acousticPulse,
                          onSelected: (_) => _selectVoiceEngine(
                            VoiceEngineMode.acousticPulse,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Gemini Live AI section
                    if (_controller.voiceEngineMode ==
                        VoiceEngineMode.geminiLive) ...[
                      Card(
                        child: ListTile(
                          leading: const Icon(Icons.auto_awesome),
                          title: const Text('Gemini Live AI Audio'),
                          subtitle: Text(
                            _controller.hasGeminiCredentials
                                ? 'Configured (${_controller.geminiProxyUrl.isNotEmpty ? "Custom Proxy" : "API Key stored locally"})'
                                : 'Tap Configure to enter a Gemini API key or proxy URL',
                          ),
                          trailing: FilledButton.tonal(
                            onPressed: _showGeminiSetupDialog,
                            child: const Text('Configure'),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    // Acoustic Pulse sensitivity & gap controls
                    if (_controller.voiceEngineMode ==
                        VoiceEngineMode.acousticPulse) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Mic sensitivity',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          Text(
                            '${(_controller.acousticSensitivity * 100).round()}%',
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                        ],
                      ),
                      Slider(
                        value: _controller.acousticSensitivity,
                        min: 0.10,
                        max: 1.0,
                        divisions: 18,
                        onChanged: (v) {
                          _controller.setAcousticConfig(sensitivity: v);
                          _persistSettings(
                            _settings.copyWith(acousticSensitivity: v),
                          );
                        },
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Min gap between chants',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          Text(
                            '${_controller.acousticMinGapMs} ms',
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                        ],
                      ),
                      Slider(
                        value: _controller.acousticMinGapMs
                            .toDouble()
                            .clamp(150, 2000),
                        min: 150,
                        max: 2000,
                        divisions: 37,
                        onChanged: (v) {
                          final ms = v.round();
                          _controller.setAcousticConfig(minGapMs: ms);
                          _persistSettings(
                            _settings.copyWith(acousticMinGapMs: ms),
                          );
                        },
                      ),
                      const SizedBox(height: 10),
                    ],

                    // Browser speech language & strictness
                    if (_controller.voiceEngineMode !=
                        VoiceEngineMode.acousticPulse) ...[
                      if (_controller.voiceEngineMode ==
                          VoiceEngineMode.browserSpeech) ...[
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
                                        ? 'System default'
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
                          'Recommended: Hindi / Sanskrit (hi-IN) for Om Namah Shivaya, Radha, Ram, Hare Krishna, Gayatri, etc.',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                        const SizedBox(height: 16),
                      ],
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
                        label:
                            '${(_controller.mantra.threshold * 100).round()}%',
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
                          'Optimizes phonetic threshold for rapid continuous chanting',
                        ),
                        value: _controller.rapidMode,
                        onChanged: _controller.setRapidMode,
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Whisper / Soft Jap flow assist'),
                        subtitle: const Text(
                          'After confirming the full mantra, keeps counting soft whispered recitations (Upamshu jap) when leading syllables are faint',
                        ),
                        value: _controller.whisperAssist,
                        onChanged: _controller.setWhisperAssist,
                      ),
                    ],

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
                        _persistSettings(
                          _settings.copyWith(tapAnywhereToCount: val),
                        );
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
                        _persistSettings(
                          _settings.copyWith(autoAdvanceMala: val),
                        );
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
        const SingleActivator(LogicalKeyboardKey.keyM): () {
          _toggleMic();
        },
      },
      child: Focus(
        focusNode: _keyboardFocusNode,
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Chant & Count'),
            actions: [
              IconButton(
                onPressed: () =>
                    setState(() => _showLiveMonitor = !_showLiveMonitor),
                icon: Icon(
                  _showLiveMonitor
                      ? Icons.monitor_heart
                      : Icons.monitor_heart_outlined,
                  color: _showLiveMonitor ? scheme.primary : null,
                ),
                tooltip: 'Live Mic & Mismatch Monitor',
              ),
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
              final engine = _controller.voiceEngineMode;
              final scorePct = (_controller.lastMatchScore * 100).round();
              final needPct = (_controller.effectiveThreshold * 100).round();

              final engineHint = switch (engine) {
                VoiceEngineMode.geminiLive =>
                  _controller.hasGeminiCredentials
                      ? 'Gemini Live AI Neural Audio (slow, fast & approximate chants)'
                      : 'Tap "Connect Gemini Live" to enable neural raw-audio chanting',
                VoiceEngineMode.acousticPulse =>
                  'On-device zero-latency vocal pulse counter (counts any chant speed offline)',
                VoiceEngineMode.browserSpeech =>
                  'Browser Speech (${_controller.localeId ?? "hi-IN"}) with auto anti-drift refresh',
              };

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
                                          ? _controller.statusMessage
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
                          const SizedBox(height: 4),
                          Text(
                            'Lifetime: ${mantra.lifetimeCount} japs • ${mantra.malasCompleted} malas',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                          const SizedBox(height: 12),

                          // Voice Engine Switcher
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            alignment: WrapAlignment.center,
                            children: [
                              ChoiceChip(
                                avatar: const Icon(Icons.record_voice_over, size: 16),
                                label: const Text('Smart Voice'),
                                selected:
                                    engine == VoiceEngineMode.browserSpeech,
                                onSelected: (_) => _selectVoiceEngine(
                                  VoiceEngineMode.browserSpeech,
                                ),
                              ),
                              ChoiceChip(
                                avatar: const Icon(Icons.auto_awesome, size: 16),
                                label: const Text('Gemini Live AI'),
                                selected: engine == VoiceEngineMode.geminiLive,
                                onSelected: (_) => _selectVoiceEngine(
                                  VoiceEngineMode.geminiLive,
                                ),
                              ),
                              ChoiceChip(
                                avatar: const Icon(Icons.graphic_eq, size: 16),
                                label: const Text('Rapid Pulse'),
                                selected:
                                    engine == VoiceEngineMode.acousticPulse,
                                onSelected: (_) => _selectVoiceEngine(
                                  VoiceEngineMode.acousticPulse,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            engineHint,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                          const SizedBox(height: 8),

                          // Engine-specific quick controls
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            alignment: WrapAlignment.center,
                            children: [
                              if (engine == VoiceEngineMode.geminiLive &&
                                  !_controller.hasGeminiCredentials)
                                FilledButton.tonalIcon(
                                  onPressed: _showGeminiSetupDialog,
                                  icon: const Icon(Icons.key, size: 16),
                                  label: const Text('Connect Gemini Live'),
                                ),
                              if (engine != VoiceEngineMode.acousticPulse)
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
                              if (engine == VoiceEngineMode.browserSpeech &&
                                  available &&
                                  _controller.localeId != null)
                                ActionChip(
                                  avatar: const Icon(Icons.translate, size: 16),
                                  label: Text(
                                    '${_controller.localeId} • $needPct%',
                                  ),
                                  onPressed: _openSettingsSheet,
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),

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
                                  size: 200,
                                ),
                              ),
                            ),
                          ),
                          if (mantra.isComplete) ...[
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: _controller.startNextMala,
                              icon: const Icon(Icons.celebration),
                              label: Text(
                                'Start Next Mala #${mantra.malasCompleted + 2}',
                              ),
                            ),
                          ],
                          const SizedBox(height: 14),

                          ScaleTransition(
                            scale: _pulseScale,
                            child: SizedBox(
                              width: 76,
                              height: 76,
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
                                  size: 34,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            mantra.isComplete
                                ? 'Target reached!'
                                : listening
                                ? switch (engine) {
                                    VoiceEngineMode.geminiLive =>
                                      'Gemini Live AI listening… chant slow or fast',
                                    VoiceEngineMode.acousticPulse =>
                                      'Rapid Pulse listening… zero-latency mic',
                                    VoiceEngineMode.browserSpeech =>
                                      'Listening (${_controller.localeId ?? "hi-IN"})… chant now',
                                  }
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

                          // Live mic energy meter for Gemini Live & Rapid Pulse
                          if (listening &&
                              (engine == VoiceEngineMode.geminiLive ||
                                  engine == VoiceEngineMode.acousticPulse)) ...[
                            const SizedBox(height: 10),
                            SizedBox(
                              width: 220,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: _controller.audioLevel,
                                  minHeight: 6,
                                ),
                              ),
                            ),
                          ],

                          const SizedBox(height: 14),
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
                                if (_controller.lastHeard.isNotEmpty &&
                                    engine !=
                                        VoiceEngineMode.acousticPulse) ...[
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
                                  engine == VoiceEngineMode.acousticPulse
                                      ? '✓ Pulse +${_controller.lastDelta}'
                                      : _controller.lastMatchWasWhisper
                                      ? '✓ Whisper flow +${_controller.lastDelta}'
                                      : '✓ Matched +${_controller.lastDelta} ($scorePct%)',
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
                          const SizedBox(height: 14),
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
                            const SizedBox(height: 14),
                            Text(
                              'Shortcuts: Space / Enter (+1) • Backspace (−1) • M (Mic)',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                          if (_showLiveMonitor) ...[
                            const SizedBox(height: 14),
                            _LiveMonitorCard(
                              controller: _controller,
                              onCopyReport: () async {
                                await Clipboard.setData(
                                  ClipboardData(
                                    text: _controller.buildDiagnosticReport(),
                                  ),
                                );
                                if (!mounted) return;
                                ScaffoldMessenger.of(this.context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Live diagnostic report copied! Paste it to analyze any mismatch.',
                                    ),
                                  ),
                                );
                              },
                            ),
                          ] else if (_controller.traceLog.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            ExpansionTile(
                              tilePadding: EdgeInsets.zero,
                              title: Text(
                                'Live Speech Trace (${_controller.traceLog.length})',
                                style: Theme.of(context).textTheme.labelMedium
                                    ?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                              children: [
                                for (final line in _controller.traceLog.take(8))
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 2,
                                      ),
                                      child: Text(
                                        line,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              fontFamily: 'monospace',
                                            ),
                                      ),
                                    ),
                                  ),
                              ],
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

class _LiveMonitorCard extends StatelessWidget {
  const _LiveMonitorCard({
    required this.controller,
    required this.onCopyReport,
  });

  final JapCounterController controller;
  final VoidCallback onCopyReport;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final needPct = (controller.effectiveThreshold * 100).round();
    final scorePct = (controller.lastMatchScore * 100).round();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.monitor_heart, size: 18, color: scheme.primary),
                  const SizedBox(width: 6),
                  Text(
                    'Live Mic & Match Monitor',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: controller.clearTraceLog,
                    icon: const Icon(Icons.delete_outline, size: 15),
                    label: const Text('Clear'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: onCopyReport,
                    icon: const Icon(Icons.copy, size: 15),
                    label: const Text('Copy Report'),
                  ),
                ],
              ),
            ],
          ),
          const Divider(height: 14),
          _kv(
            context,
            'Engine / Lang',
            '${controller.voiceEngineMode.name} • ${controller.localeId ?? "auto"} • Need $needPct%',
          ),
          _kv(
            context,
            'Target Phonetic',
            '[${controller.targetPhoneticKey}]  (anchor: ${controller.whisperAnchorKey ?? "none"}, flow: ${controller.isWhisperFlowActive ? "ACTIVE" : "cold"})',
          ),
          _kv(
            context,
            'Mic Detected',
            controller.lastAlternatives.isEmpty
                ? '—'
                : controller.lastAlternatives.map((a) => '"$a"').join(' | '),
          ),
          _kv(
            context,
            'Heard Phonetic',
            controller.lastHeardPhonetics.isEmpty
                ? '—'
                : '[${controller.lastHeardPhonetics}]  ($scorePct%)',
          ),
          _kv(context, 'Why / Decision', controller.lastDecisionReason),
          const SizedBox(height: 8),
          Text(
            'Event Stream (${controller.traceLog.length}):',
            style: Theme.of(
              context,
            ).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxHeight: 190),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
            child: controller.traceLog.isEmpty
                ? Text(
                    'Start the mic and chant to stream live Edge/Chrome diagnostics…',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  )
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: controller.traceLog.length,
                    itemBuilder: (context, idx) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 1.5),
                      child: Text(
                        controller.traceLog[idx],
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _kv(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: RichText(
        text: TextSpan(
          style: Theme.of(context).textTheme.bodySmall,
          children: [
            TextSpan(
              text: '$label: ',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            TextSpan(text: value),
          ],
        ),
      ),
    );
  }
}

class _GeminiSetupResult {
  const _GeminiSetupResult({
    required this.apiKey,
    required this.proxyUrl,
    required this.model,
  });

  final String apiKey;
  final String proxyUrl;
  final String model;
}

class _GeminiSetupDialog extends StatefulWidget {
  const _GeminiSetupDialog({
    required this.initialApiKey,
    required this.initialProxyUrl,
    required this.initialModel,
  });

  final String initialApiKey;
  final String initialProxyUrl;
  final String initialModel;

  @override
  State<_GeminiSetupDialog> createState() => _GeminiSetupDialogState();
}

class _GeminiSetupDialogState extends State<_GeminiSetupDialog> {
  late final TextEditingController _apiKeyController;
  late final TextEditingController _proxyController;
  late final TextEditingController _modelController;
  bool _obscureKey = true;

  @override
  void initState() {
    super.initState();
    _apiKeyController = TextEditingController(text: widget.initialApiKey);
    _proxyController = TextEditingController(text: widget.initialProxyUrl);
    _modelController = TextEditingController(text: widget.initialModel);
  }

  @override
  void dispose() {
    _apiKeyController.dispose();
    _proxyController.dispose();
    _modelController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Configure Gemini Live AI'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Streams raw 16kHz microphone audio directly to Gemini Live API for neural slow/fast/approximate mantra recognition. Stored only in your browser.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _apiKeyController,
                obscureText: _obscureKey,
                decoration: InputDecoration(
                  labelText: 'Gemini API Key (from aistudio.google.com)',
                  hintText: 'AIza...',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureKey ? Icons.visibility : Icons.visibility_off,
                    ),
                    onPressed: () => setState(() => _obscureKey = !_obscureKey),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _proxyController,
                decoration: const InputDecoration(
                  labelText: 'OR Custom WebSocket Proxy URL (optional)',
                  hintText: 'wss://your-worker.workers.dev',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _modelController,
                decoration: const InputDecoration(
                  labelText: 'Gemini Live Model ID',
                  border: OutlineInputBorder(),
                ),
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
            Navigator.of(context).pop(
              _GeminiSetupResult(
                apiKey: _apiKeyController.text.trim(),
                proxyUrl: _proxyController.text.trim(),
                model: _modelController.text.trim().isEmpty
                    ? AppSettings.defaultGeminiLiveModel
                    : _modelController.text.trim(),
              ),
            );
          },
          child: const Text('Save & Use Gemini Live'),
        ),
      ],
    );
  }
}
