import 'dart:math';

import 'package:flutter/material.dart';

enum VoiceEngineMode { browserSpeech, geminiLive, acousticPulse }

class AppSettings {
  static const String defaultGeminiLiveModel =
      'models/gemini-2.5-flash-native-audio-preview-12-2025';

  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.dailyGoal = 108,
    this.autoAdvanceMala = false,
    this.tapAnywhereToCount = true,
    this.voiceEngineMode = VoiceEngineMode.browserSpeech,
    this.geminiApiKey = '',
    this.geminiProxyUrl = '',
    this.geminiModel = defaultGeminiLiveModel,
    this.acousticSensitivity = 0.55,
    this.acousticMinGapMs = 0, // 0 = auto-scaled per mantra length
  });

  final ThemeMode themeMode;
  final int dailyGoal;
  final bool autoAdvanceMala;
  final bool tapAnywhereToCount;
  final VoiceEngineMode voiceEngineMode;
  final String geminiApiKey;
  final String geminiProxyUrl;
  final String geminiModel;
  final double acousticSensitivity;
  final int acousticMinGapMs;

  bool get hasGeminiCredentials =>
      geminiApiKey.trim().isNotEmpty || geminiProxyUrl.trim().isNotEmpty;

  AppSettings copyWith({
    ThemeMode? themeMode,
    int? dailyGoal,
    bool? autoAdvanceMala,
    bool? tapAnywhereToCount,
    VoiceEngineMode? voiceEngineMode,
    String? geminiApiKey,
    String? geminiProxyUrl,
    String? geminiModel,
    double? acousticSensitivity,
    int? acousticMinGapMs,
  }) {
    final nextModel = (geminiModel ?? this.geminiModel).trim();
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      dailyGoal: max(1, dailyGoal ?? this.dailyGoal),
      autoAdvanceMala: autoAdvanceMala ?? this.autoAdvanceMala,
      tapAnywhereToCount: tapAnywhereToCount ?? this.tapAnywhereToCount,
      voiceEngineMode: voiceEngineMode ?? this.voiceEngineMode,
      geminiApiKey: (geminiApiKey ?? this.geminiApiKey).trim(),
      geminiProxyUrl: (geminiProxyUrl ?? this.geminiProxyUrl).trim(),
      geminiModel: nextModel.isEmpty ? defaultGeminiLiveModel : nextModel,
      acousticSensitivity:
          (acousticSensitivity ?? this.acousticSensitivity).clamp(0.10, 1.0),
      acousticMinGapMs: acousticMinGapMs == null
          ? this.acousticMinGapMs
          : (acousticMinGapMs <= 0 ? 0 : acousticMinGapMs.clamp(140, 2000)),
    );
  }

  /// Serializes settings. Set [includeSecrets] to `false` when creating
  /// shareable/exportable JSON backups so private API keys are never leaked.
  Map<String, dynamic> toJson({bool includeSecrets = true}) {
    return {
      'themeMode': themeMode.name,
      'dailyGoal': dailyGoal,
      'autoAdvanceMala': autoAdvanceMala,
      'tapAnywhereToCount': tapAnywhereToCount,
      'voiceEngineMode': voiceEngineMode.name,
      if (includeSecrets) 'geminiApiKey': geminiApiKey,
      'geminiProxyUrl': geminiProxyUrl,
      'geminiModel': geminiModel,
      'acousticSensitivity': acousticSensitivity,
      'acousticMinGapMs': acousticMinGapMs,
    };
  }

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final modeRaw = json['themeMode']?.toString();
    final mode = switch (modeRaw) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };

    final engineRaw = json['voiceEngineMode']?.toString();
    final engineMode = switch (engineRaw) {
      'geminiLive' => VoiceEngineMode.geminiLive,
      'acousticPulse' => VoiceEngineMode.acousticPulse,
      _ => VoiceEngineMode.browserSpeech,
    };

    final rawGoal = json['dailyGoal'];
    final parsedGoal = rawGoal is num ? max(1, rawGoal.toInt()) : 108;

    final rawModel = json['geminiModel']?.toString().trim() ?? '';
    final rawSens = (json['acousticSensitivity'] as num?)?.toDouble() ?? 0.55;
    final rawGap = (json['acousticMinGapMs'] as num?)?.toInt() ?? 0;

    return AppSettings(
      themeMode: mode,
      dailyGoal: parsedGoal,
      autoAdvanceMala: json['autoAdvanceMala'] == true,
      tapAnywhereToCount: json['tapAnywhereToCount'] != false,
      voiceEngineMode: engineMode,
      geminiApiKey: json['geminiApiKey']?.toString().trim() ?? '',
      geminiProxyUrl: json['geminiProxyUrl']?.toString().trim() ?? '',
      geminiModel: rawModel.isEmpty ? defaultGeminiLiveModel : rawModel,
      acousticSensitivity: rawSens.clamp(0.10, 1.0),
      acousticMinGapMs: rawGap <= 0 ? 0 : rawGap.clamp(140, 2000),
    );
  }
}
