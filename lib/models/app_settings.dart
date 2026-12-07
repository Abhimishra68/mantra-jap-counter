import 'dart:math';

import 'package:flutter/material.dart';

class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.dailyGoal = 108,
    this.autoAdvanceMala = false,
    this.tapAnywhereToCount = true,
  });

  final ThemeMode themeMode;
  final int dailyGoal;
  final bool autoAdvanceMala;
  final bool tapAnywhereToCount;

  AppSettings copyWith({
    ThemeMode? themeMode,
    int? dailyGoal,
    bool? autoAdvanceMala,
    bool? tapAnywhereToCount,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      dailyGoal: max(1, dailyGoal ?? this.dailyGoal),
      autoAdvanceMala: autoAdvanceMala ?? this.autoAdvanceMala,
      tapAnywhereToCount: tapAnywhereToCount ?? this.tapAnywhereToCount,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'themeMode': themeMode.name,
      'dailyGoal': dailyGoal,
      'autoAdvanceMala': autoAdvanceMala,
      'tapAnywhereToCount': tapAnywhereToCount,
    };
  }

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final modeRaw = json['themeMode']?.toString();
    final mode = switch (modeRaw) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };

    final rawGoal = json['dailyGoal'];
    final parsedGoal = rawGoal is num ? max(1, rawGoal.toInt()) : 108;

    return AppSettings(
      themeMode: mode,
      dailyGoal: parsedGoal,
      autoAdvanceMala: json['autoAdvanceMala'] == true,
      tapAnywhereToCount: json['tapAnywhereToCount'] != false,
    );
  }
}
