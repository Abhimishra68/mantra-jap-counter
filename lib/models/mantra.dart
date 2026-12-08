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
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory Mantra.fromJson(Map<String, dynamic> json) {
    return Mantra(
      id: json['id'] as String,
      text: json['text'] as String,
      target: (json['target'] as num).toInt(),
      count: (json['count'] as num?)?.toInt() ?? 0,
      malasCompleted: (json['malasCompleted'] as num?)?.toInt() ?? 0,
      lifetimeCount: (json['lifetimeCount'] as num?)?.toInt() ?? 0,
      localeId: json['localeId'] as String?,
      threshold: (json['threshold'] as num?)?.toDouble() ?? 0.75,
      createdAt: DateTime.parse(json['createdAt'] as String),
    );
  }
}
