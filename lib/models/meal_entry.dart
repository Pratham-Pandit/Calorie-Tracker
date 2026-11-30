class MealEntry {
  final String id;
  final String name;
  final String dataSource; // e.g., "USDA FoodData Central" or "Open Food Facts"
  final double weightGrams;
  final double calories;
  final double protein;
  final double carbs;
  final double fat;
  final DateTime timestamp;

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
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'dataSource': dataSource,
      'weightGrams': weightGrams,
      'calories': calories,
      'protein': protein,
      'carbs': carbs,
      'fat': fat,
      'timestamp': timestamp.toIso8601String(),
    };
  }

  factory MealEntry.fromJson(Map<String, dynamic> json) {
    return MealEntry(
      id: json['id'] as String,
      name: json['name'] as String,
      dataSource: json['dataSource'] as String? ?? 'Verified Database',
      weightGrams: (json['weightGrams'] as num).toDouble(),
      calories: (json['calories'] as num).toDouble(),
      protein: (json['protein'] as num).toDouble(),
      carbs: (json['carbs'] as num).toDouble(),
      fat: (json['fat'] as num).toDouble(),
      timestamp: DateTime.parse(json['timestamp'] as String),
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
    double totalCalories = 0;
    double totalProtein = 0;
    double totalCarbs = 0;
    double totalFat = 0;

    for (final entry in entries) {
      totalCalories += entry.calories;
      totalProtein += entry.protein;
      totalCarbs += entry.carbs;
      totalFat += entry.fat;
    }

    return MacroSummary(
      calories: totalCalories,
      protein: totalProtein,
      carbs: totalCarbs,
      fat: totalFat,
      mealCount: entries.length,
    );
  }
}