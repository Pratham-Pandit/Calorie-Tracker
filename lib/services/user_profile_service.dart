import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/meal_entry.dart';

enum BiologicalSex { male, female }

enum ActivityLevel {
  sedentary,
  lightlyActive,
  moderatelyActive,
  veryActive,
  extraActive,
}

extension ActivityLevelInfo on ActivityLevel {
  String get title {
    switch (this) {
      case ActivityLevel.sedentary:
        return 'Sedentary (Desk job, little exercise)';
      case ActivityLevel.lightlyActive:
        return 'Lightly Active (1–3 workouts/week)';
      case ActivityLevel.moderatelyActive:
        return 'Moderately Active (3–5 workouts/week)';
      case ActivityLevel.veryActive:
        return 'Very Active (6–7 hard workouts/week)';
      case ActivityLevel.extraActive:
        return 'Extra Active (Physical job + daily training)';
    }
  }

  double get multiplier {
    switch (this) {
      case ActivityLevel.sedentary:
        return 1.2;
      case ActivityLevel.lightlyActive:
        return 1.375;
      case ActivityLevel.moderatelyActive:
        return 1.55;
      case ActivityLevel.veryActive:
        return 1.725;
      case ActivityLevel.extraActive:
        return 1.9;
    }
  }
}

enum FitnessGoal {
  fatLoss,
  mildFatLoss,
  maintenance,
  leanBulk,
}

extension FitnessGoalInfo on FitnessGoal {
  String get label {
    switch (this) {
      case FitnessGoal.fatLoss:
        return 'Fat Loss (-500 kcal)';
      case FitnessGoal.mildFatLoss:
        return 'Mild Cut (-300 kcal)';
      case FitnessGoal.maintenance:
        return 'Maintenance (TDEE)';
      case FitnessGoal.leanBulk:
        return 'Lean Bulk (+300 kcal)';
    }
  }

  double get calorieOffset {
    switch (this) {
      case FitnessGoal.fatLoss:
        return -500.0;
      case FitnessGoal.mildFatLoss:
        return -300.0;
      case FitnessGoal.maintenance:
        return 0.0;
      case FitnessGoal.leanBulk:
        return 300.0;
    }
  }

  double get proteinPerKg {
    switch (this) {
      case FitnessGoal.fatLoss:
      case FitnessGoal.mildFatLoss:
        return 1.8;
      case FitnessGoal.maintenance:
        return 1.6;
      case FitnessGoal.leanBulk:
        return 1.8;
    }
  }
}

class UserNutritionTargets {
  final BiologicalSex sex;
  final int age;
  final double heightCm;
  final double weightKg;
  final ActivityLevel activityLevel;
  final FitnessGoal fitnessGoal;
  final double bmr;
  final double maintenanceCalories;
  final double targetCalories;
  final double targetProtein;
  final double targetCarbs;
  final double targetFat;

  const UserNutritionTargets({
    required this.sex,
    required this.age,
    required this.heightCm,
    required this.weightKg,
    required this.activityLevel,
    required this.fitnessGoal,
    required this.bmr,
    required this.maintenanceCalories,
    required this.targetCalories,
    required this.targetProtein,
    required this.targetCarbs,
    required this.targetFat,
  });

  factory UserNutritionTargets.defaults() {
    return calculate(
      sex: BiologicalSex.male,
      age: 22,
      heightCm: 175.0,
      weightKg: 75.0,
      activityLevel: ActivityLevel.moderatelyActive,
      fitnessGoal: FitnessGoal.maintenance,
    );
  }

  /// Calculates BMR (Mifflin-St Jeor), Maintenance Calories (TDEE), and
  /// balanced macro targets from user inputs.
  static UserNutritionTargets calculate({
    required BiologicalSex sex,
    required int age,
    required double heightCm,
    required double weightKg,
    required ActivityLevel activityLevel,
    required FitnessGoal fitnessGoal,
  }) {
    final base = (10.0 * weightKg) + (6.25 * heightCm) - (5.0 * age);
    final bmr = sex == BiologicalSex.male ? base + 5.0 : base - 161.0;
    final tdee = bmr * activityLevel.multiplier;

    final rawTarget = tdee + fitnessGoal.calorieOffset;
    final minSafe = sex == BiologicalSex.male ? 1400.0 : 1200.0;
    final targetCalories = rawTarget < minSafe ? minSafe : rawTarget;

    final proteinGrams = (weightKg * fitnessGoal.proteinPerKg).roundToDouble();
    final fatGrams = ((targetCalories * 0.25) / 9.0).roundToDouble();
    final remainingKcal =
        (targetCalories - (proteinGrams * 4.0) - (fatGrams * 9.0))
            .clamp(0.0, double.infinity);
    final carbsGrams = (remainingKcal / 4.0).roundToDouble();

    return UserNutritionTargets(
      sex: sex,
      age: age,
      heightCm: heightCm,
      weightKg: weightKg,
      activityLevel: activityLevel,
      fitnessGoal: fitnessGoal,
      bmr: bmr.roundToDouble(),
      maintenanceCalories: tdee.roundToDouble(),
      targetCalories: targetCalories.roundToDouble(),
      targetProtein: proteinGrams,
      targetCarbs: carbsGrams,
      targetFat: fatGrams,
    );
  }

  UserNutritionTargets copyWithCustomMacros({
    required double targetCalories,
    required double targetProtein,
    required double targetCarbs,
    required double targetFat,
  }) {
    return UserNutritionTargets(
      sex: sex,
      age: age,
      heightCm: heightCm,
      weightKg: weightKg,
      activityLevel: activityLevel,
      fitnessGoal: fitnessGoal,
      bmr: bmr,
      maintenanceCalories: maintenanceCalories,
      targetCalories: targetCalories,
      targetProtein: targetProtein,
      targetCarbs: targetCarbs,
      targetFat: targetFat,
    );
  }

  Map<String, dynamic> toJson() => {
        'sex': sex.name,
        'age': age,
        'heightCm': heightCm,
        'weightKg': weightKg,
        'activityLevel': activityLevel.name,
        'fitnessGoal': fitnessGoal.name,
        'bmr': bmr,
        'maintenanceCalories': maintenanceCalories,
        'targetCalories': targetCalories,
        'targetProtein': targetProtein,
        'targetCarbs': targetCarbs,
        'targetFat': targetFat,
      };

  factory UserNutritionTargets.fromJson(Map<String, dynamic> json) {
    return UserNutritionTargets(
      sex: BiologicalSex.values.firstWhere(
        (e) => e.name == json['sex'],
        orElse: () => BiologicalSex.male,
      ),
      age: (json['age'] as num?)?.toInt() ?? 22,
      heightCm: (json['heightCm'] as num?)?.toDouble() ?? 175.0,
      weightKg: (json['weightKg'] as num?)?.toDouble() ?? 75.0,
      activityLevel: ActivityLevel.values.firstWhere(
        (e) => e.name == json['activityLevel'],
        orElse: () => ActivityLevel.moderatelyActive,
      ),
      fitnessGoal: FitnessGoal.values.firstWhere(
        (e) => e.name == json['fitnessGoal'],
        orElse: () => FitnessGoal.maintenance,
      ),
      bmr: (json['bmr'] as num?)?.toDouble() ?? 1700.0,
      maintenanceCalories:
          (json['maintenanceCalories'] as num?)?.toDouble() ?? 2400.0,
      targetCalories: (json['targetCalories'] as num?)?.toDouble() ?? 2000.0,
      targetProtein: (json['targetProtein'] as num?)?.toDouble() ?? 140.0,
      targetCarbs: (json['targetCarbs'] as num?)?.toDouble() ?? 220.0,
      targetFat: (json['targetFat'] as num?)?.toDouble() ?? 60.0,
    );
  }
}

class UserProfileService {
  static const String _targetsKey = 'user_nutrition_targets_v1';
  static const String _presetsKey = 'saved_meal_presets_v1';

  Future<UserNutritionTargets> loadTargets() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_targetsKey);
    if (raw == null || raw.isEmpty) {
      return UserNutritionTargets.defaults();
    }
    try {
      return UserNutritionTargets.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return UserNutritionTargets.defaults();
    }
  }

  Future<void> saveTargets(UserNutritionTargets targets) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_targetsKey, jsonEncode(targets.toJson()));
  }

  Future<List<MealEntry>> loadPresets() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_presetsKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list.map((item) {
        final m = item as Map<String, dynamic>;
        return MealEntry(
          id: (m['id'] ?? '').toString(),
          name: (m['name'] ?? 'Saved Meal').toString(),
          dataSource: (m['dataSource'] ?? 'Saved Favorite Preset').toString(),
          weightGrams: (m['weightGrams'] as num?)?.toDouble() ?? 100.0,
          calories: (m['calories'] as num?)?.toDouble() ?? 0.0,
          protein: (m['protein'] as num?)?.toDouble() ?? 0.0,
          carbs: (m['carbs'] as num?)?.toDouble() ?? 0.0,
          fat: (m['fat'] as num?)?.toDouble() ?? 0.0,
          timestamp: DateTime.now(),
        );
      }).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> savePreset(MealEntry entry) async {
    final presets = await loadPresets();
    final presetId = DateTime.now().microsecondsSinceEpoch.toString();
    final newPreset = MealEntry(
      id: presetId,
      name: entry.name,
      dataSource: 'Saved Favorite (${entry.dataSource})',
      weightGrams: entry.weightGrams,
      calories: entry.calories,
      protein: entry.protein,
      carbs: entry.carbs,
      fat: entry.fat,
      timestamp: DateTime.now(),
    );

    presets.removeWhere(
      (p) =>
          p.name.toLowerCase() == newPreset.name.toLowerCase() &&
          (p.weightGrams - newPreset.weightGrams).abs() < 0.5,
    );
    presets.insert(0, newPreset);

    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(
      presets
          .map(
            (e) => {
              'id': e.id,
              'name': e.name,
              'dataSource': e.dataSource,
              'weightGrams': e.weightGrams,
              'calories': e.calories,
              'protein': e.protein,
              'carbs': e.carbs,
              'fat': e.fat,
            },
          )
          .toList(),
    );
    await prefs.setString(_presetsKey, encoded);
  }

  Future<void> deletePreset(String presetId) async {
    final presets = await loadPresets();
    presets.removeWhere((p) => p.id == presetId);

    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(
      presets
          .map(
            (e) => {
              'id': e.id,
              'name': e.name,
              'dataSource': e.dataSource,
              'weightGrams': e.weightGrams,
              'calories': e.calories,
              'protein': e.protein,
              'carbs': e.carbs,
              'fat': e.fat,
            },
          )
          .toList(),
    );
    await prefs.setString(_presetsKey, encoded);
  }
}