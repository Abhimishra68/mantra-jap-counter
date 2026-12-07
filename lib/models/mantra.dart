import 'dart:math';

class Mantra {
  const Mantra({
    required this.id,
    required this.text,
    required this.target,
    this.count = 0,
    this.malasCompleted = 0,
    this.lifetimeCount = 0,
    this.localeId,
    this.threshold = 0.75,
    this.aliases = const [],
    this.category,
    required this.createdAt,
  });

  final String id;
  final String text;
  final int target;
  final int count;
  final int malasCompleted;
  final int lifetimeCount;
  final String? localeId;
  final double threshold;
  final List<String> aliases;
  final String? category;
  final DateTime createdAt;

  double get progress {
    if (target <= 0) return 0.0;
    return (count / target).clamp(0.0, 1.0);
  }

  bool get isComplete => count >= target;

  Mantra copyWith({
    String? id,
    String? text,
    int? target,
    int? count,
    int? malasCompleted,
    int? lifetimeCount,
    String? localeId,
    bool clearLocaleId = false,
    double? threshold,
    List<String>? aliases,
    String? category,
    bool clearCategory = false,
    DateTime? createdAt,
  }) {
    return Mantra(
      id: id ?? this.id,
      text: text ?? this.text,
      target: target ?? this.target,
      count: count ?? this.count,
      malasCompleted: malasCompleted ?? this.malasCompleted,
      lifetimeCount: lifetimeCount ?? this.lifetimeCount,
      localeId: clearLocaleId ? null : (localeId ?? this.localeId),
      threshold: threshold ?? this.threshold,
      aliases: aliases != null ? List.unmodifiable(aliases) : this.aliases,
      category: clearCategory ? null : (category ?? this.category),
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'text': text,
      'target': target,
      'count': count,
      'malasCompleted': malasCompleted,
      'lifetimeCount': lifetimeCount,
      'localeId': localeId,
      'threshold': threshold,
      'aliases': aliases,
      'category': category,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory Mantra.fromJson(Map<String, dynamic> json) {
    final target = max(1, (json['target'] as num?)?.toInt() ?? 108);
    final rawCount = max(0, (json['count'] as num?)?.toInt() ?? 0);
    final rawThreshold = (json['threshold'] as num?)?.toDouble() ?? 0.75;
    final createdRaw = json['createdAt']?.toString();
    final createdAt = createdRaw != null
        ? (DateTime.tryParse(createdRaw) ?? DateTime.now())
        : DateTime.now();

    final rawAliases = json['aliases'];
    final aliases = rawAliases is List
        ? List<String>.unmodifiable(
            rawAliases
                .map((e) => e.toString().trim())
                .where((s) => s.isNotEmpty),
          )
        : const <String>[];

    final rawCategory = json['category']?.toString().trim();
    final category =
        (rawCategory == null || rawCategory.isEmpty) ? null : rawCategory;

    return Mantra(
      id: json['id']?.toString() ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      text: json['text']?.toString() ?? 'Om Namah Shivaya',
      target: target,
      count: min(rawCount, target),
      malasCompleted: max(0, (json['malasCompleted'] as num?)?.toInt() ?? 0),
      lifetimeCount: max(0, (json['lifetimeCount'] as num?)?.toInt() ?? 0),
      localeId: json['localeId'] as String?,
      threshold: rawThreshold.clamp(0.50, 0.98),
      aliases: aliases,
      category: category,
      createdAt: createdAt,
    );
  }
}
