class MealEntry {
  final String id;
  final String name;
  final String dataSource;
  final double weightGrams;
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final DateTime timestamp;
  final bool isVeg;
  final bool isCountBased;
  final double itemCount;
  final String unitLabel;

  const MealEntry({
    required this.id,
    required this.name,
    required this.dataSource,
    required this.weightGrams,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.timestamp,
    this.isVeg = true,
    this.isCountBased = false,
    this.itemCount = 1.0,
    this.unitLabel = 'g',
  });

  String get quantityDisplay {
    if (isCountBased) {
      final countStr = itemCount % 1 == 0
          ? itemCount.toInt().toString()
          : itemCount.toStringAsFixed(1);
      final cleanUnit = unitLabel.trim().isEmpty ? 'pc' : unitLabel.trim();
      final pluralUnit = (itemCount == 1 || cleanUnit.endsWith('s'))
          ? cleanUnit
          : '${cleanUnit}s';
      return '$countStr $pluralUnit (${weightGrams.toStringAsFixed(0)}g)';
    }
    return '${weightGrams.toStringAsFixed(0)}g';
  }

  MealEntry copyWith({
    String? id,
    String? name,
    String? dataSource,
    double? weightGrams,
    double? calories,
    double? protein,
    double? carbs,
    double? fat,
    DateTime? timestamp,
    bool? isVeg,
    bool? isCountBased,
    double? itemCount,
    String? unitLabel,
  }) {
    return MealEntry(
      id: id ?? this.id,
      name: name ?? this.name,
      dataSource: dataSource ?? this.dataSource,
      weightGrams: weightGrams ?? this.weightGrams,
      calories: calories ?? this.calories,
      protein: protein ?? this.protein,
      carbs: carbs ?? this.carbs,
      fat: fat ?? this.fat,
      timestamp: timestamp ?? this.timestamp,
      isVeg: isVeg ?? this.isVeg,
      isCountBased: isCountBased ?? this.isCountBased,
      itemCount: itemCount ?? this.itemCount,
      unitLabel: unitLabel ?? this.unitLabel,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'dataSource': dataSource,
        'weightGrams': weightGrams,
        'calories': calories,
        'protein': protein,
        'carbs': carbs,
        'fat': fat,
        'timestamp': timestamp.toIso8601String(),
        'isVeg': isVeg,
        'isCountBased': isCountBased,
        'itemCount': itemCount,
        'unitLabel': unitLabel,
      };

  factory MealEntry.fromJson(Map<String, dynamic> json) {
    return MealEntry(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Food Item').toString(),
      dataSource: (json['dataSource'] ?? 'Local Entry').toString(),
      weightGrams: (json['weightGrams'] as num?)?.toDouble() ?? 100.0,
      calories: (json['calories'] as num?)?.toDouble() ?? 0.0,
      protein: (json['protein'] as num?)?.toDouble() ?? 0.0,
      carbs: (json['carbs'] as num?)?.toDouble() ?? 0.0,
      fat: (json['fat'] as num?)?.toDouble() ?? 0.0,
      timestamp: DateTime.tryParse((json['timestamp'] ?? '').toString()) ??
          DateTime.now(),
      isVeg: json['isVeg'] != false,
      isCountBased: json['isCountBased'] == true,
      itemCount: (json['itemCount'] as num?)?.toDouble() ?? 1.0,
      unitLabel: (json['unitLabel'] ?? 'g').toString(),
    );
  }
}

class MacroSummary {
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final int mealCount;

  const MacroSummary({
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.mealCount,
  });

  factory MacroSummary.fromEntries(List<MealEntry> entries) {
    double kcal = 0;
    double pro = 0;
    double carbs = 0;
    double fat = 0;
    for (final e in entries) {
      kcal += e.calories;
      pro += e.protein;
      carbs += e.carbs;
      fat += e.fat;
    }
    return MacroSummary(
      calories: kcal,
      protein: pro,
      carbs: carbs,
      fat: fat,
      mealCount: entries.length,
    );
  }
}