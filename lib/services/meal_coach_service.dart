import '../models/meal_entry.dart';
import 'user_profile_service.dart';

class PostMealFeedback {
  final String title;
  final String message;
  final bool hasExceededLimits;
  final List<String> exceededMetrics;

  const PostMealFeedback({
    required this.title,
    required this.message,
    required this.hasExceededLimits,
    required this.exceededMetrics,
  });
}

class SmartFoodCoachAdvice {
  final String mealPeriodTitle;
  final String motivationalMessage;
  final List<MealEntry> suggestedItems;

  const SmartFoodCoachAdvice({
    required this.mealPeriodTitle,
    required this.motivationalMessage,
    required this.suggestedItems,
  });
}

class MealCoachService {
  PostMealFeedback buildPostMealFeedback({
    required List<MealEntry> justAddedItems,
    required MacroSummary todaySummary,
    required UserNutritionTargets targets,
  }) {
    final exceeded = <String>[];

    if (todaySummary.calories > targets.targetCalories) {
      final over =
          (todaySummary.calories - targets.targetCalories).toStringAsFixed(0);
      exceeded.add('Calories (+$over kcal over)');
    }
    if (todaySummary.protein > targets.targetProtein) {
      final over =
          (todaySummary.protein - targets.targetProtein).toStringAsFixed(0);
      exceeded.add('Protein (+${over}g over)');
    }
    if (todaySummary.carbs > targets.targetCarbs) {
      final over =
          (todaySummary.carbs - targets.targetCarbs).toStringAsFixed(0);
      exceeded.add('Carbs (+${over}g over)');
    }
    if (todaySummary.fat > targets.targetFat) {
      final over = (todaySummary.fat - targets.targetFat).toStringAsFixed(0);
      exceeded.add('Fat (+${over}g over)');
    }

    final addedProtein =
        justAddedItems.fold<double>(0, (sum, e) => sum + e.protein);
    final addedCalories =
        justAddedItems.fold<double>(0, (sum, e) => sum + e.calories);
    final calPct = targets.targetCalories > 0
        ? (todaySummary.calories / targets.targetCalories) * 100.0
        : 0.0;

    if (exceeded.isNotEmpty) {
      return PostMealFeedback(
        title: 'Daily Limit Exceeded',
        message:
            'Heads up: You have exceeded your daily target for ${exceeded.join(', ')}. '
            'Keep your next items light and hydration steady to stay balanced.',
        hasExceededLimits: true,
        exceededMetrics: exceeded,
      );
    }

    if (addedProtein >= 22) {
      return PostMealFeedback(
        title: 'Great Protein Choice!',
        message:
            'Awesome discipline! You just added ${addedProtein.toStringAsFixed(0)}g of protein '
            '(${addedCalories.toStringAsFixed(0)} kcal) while keeping every macro cleanly inside your daily target.',
        hasExceededLimits: false,
        exceededMetrics: const [],
      );
    }

    if (calPct >= 75 && calPct <= 100) {
      return PostMealFeedback(
        title: 'Strong Consistency Today!',
        message:
            'You are at ${calPct.toStringAsFixed(0)}% of your daily calorie goal with all macros under control. '
            'Your mindful portion tracking is paying off!',
        hasExceededLimits: false,
        exceededMetrics: const [],
      );
    }

    return PostMealFeedback(
      title: 'Well-Balanced Logging!',
      message:
          'Nice job staying consistent with your meals! Every macro remains well within your daily budget.',
      hasExceededLimits: false,
      exceededMetrics: const [],
    );
  }

  String _pickMessage(List<String> pool, int seed) {
    return pool[seed.abs() % pool.length];
  }

  SmartFoodCoachAdvice buildTimedCoachAdvice({
    required MacroSummary todaySummary,
    required UserNutritionTargets targets,
    required bool strictVegOnly,
    int variationSeed = 0,
    DateTime? currentTime,
  }) {
    final now = currentTime ?? DateTime.now();
    final hour = now.hour;

    final String timeWindow;
    if (hour < 11) {
      timeWindow = 'Morning Fuel';
    } else if (hour < 15) {
      timeWindow = 'Afternoon Lunch Guide';
    } else if (hour < 19) {
      timeWindow = 'Evening Snack Guide';
    } else if (hour < 22) {
      timeWindow = 'Dinner Balance Guide';
    } else {
      timeWindow = 'Late-Night Light Guide';
    }

    final calPct = targets.targetCalories > 0
        ? (todaySummary.calories / targets.targetCalories) * 100.0
        : 0.0;
    final proPct = targets.targetProtein > 0
        ? (todaySummary.protein / targets.targetProtein) * 100.0
        : 0.0;
    final carbsPct = targets.targetCarbs > 0
        ? (todaySummary.carbs / targets.targetCarbs) * 100.0
        : 0.0;

    final calStr = calPct.toStringAsFixed(0);
    final proStr = proPct.toStringAsFixed(0);
    final remCalories =
        (targets.targetCalories - todaySummary.calories).clamp(0.0, 4000.0);
    final remProtein =
        (targets.targetProtein - todaySummary.protein).clamp(0.0, 400.0);

    // Case 1: Calories already near or above 95%
    if (calPct >= 95) {
      final messages = [
        'You have reached $calStr% of your daily calories and $proStr% of your protein—fantastic self-control! If hunger strikes later, stick to light, cooling options like buttermilk or plain curd.',
        'Impressive consistency today at $calStr% calories and $proStr% protein! You have fueled your body right on target; keep any late bites ultra-light with chaas or dahi.',
        'Great discipline hitting $calStr% of your calorie goal! Your targets are practically locked in—stay hydrated and opt for low-calorie curd or buttermilk if needed.',
        'You are at $calStr% calories and $proStr% protein—wonderful pacing! Protect your progress by keeping the rest of your day light and refreshing.',
      ];

      return SmartFoodCoachAdvice(
        mealPeriodTitle: timeWindow,
        motivationalMessage: _pickMessage(messages, variationSeed),
        suggestedItems: [
          _buildQuickItem(
            name: 'Buttermilk / Chaas',
            code: 'IND-031',
            isVeg: true,
            grams: 200,
            kcal100: 28,
            pro100: 1.7,
            carbs100: 2.5,
            fat100: 1.2,
          ),
          _buildQuickItem(
            name: 'Plain Curd / Dahi',
            code: 'IND-030',
            isVeg: true,
            grams: 100,
            kcal100: 62,
            pro100: 3.5,
            carbs100: 4.7,
            fat100: 3.2,
          ),
        ],
      );
    }

    // Case 2: Protein percentage is lagging behind calorie percentage
    if (remProtein >= 20 && (proPct + 8 < calPct || hour >= 16)) {
      final remProStr = remProtein.toStringAsFixed(0);
      final messages = [
        'You are at $calStr% of your calories and $proStr% of your protein right now—keep up the great effort! Adding lean protein next (${remProStr}g left) will keep recovery strong.',
        'Solid progress today ($calStr% calories, $proStr% protein)! Prioritizing a protein-rich serving with your remaining ${remProStr}g budget will balance your macros cleanly.',
        'You are doing great at $calStr% calories, with ${remProStr}g of protein still open ($proStr% done). A high-protein pick right now will keep you full and energized.',
        'Nice momentum so far! With $proStr% of your protein completed and ${remProStr}g remaining, a clean protein boost will help you finish right on the mark.',
      ];

      final List<MealEntry> proteinSuggestions = [
        _buildQuickItem(
          name: 'Soya Chunks (Cooked / Boiled)',
          code: 'IND-038',
          isVeg: true,
          grams: 100,
          kcal100: 115,
          pro100: 17.5,
          carbs100: 11.0,
          fat100: 0.3,
        ),
        _buildQuickItem(
          name: 'Paneer Bhurji',
          code: 'IND-020',
          isVeg: true,
          grams: 120,
          kcal100: 225,
          pro100: 13.8,
          carbs100: 5.4,
          fat100: 16.5,
        ),
      ];

      if (!strictVegOnly) {
        proteinSuggestions.insert(
          0,
          _buildQuickCountItem(
            name: 'Boiled Egg White (1 Egg White)',
            code: 'IND-032',
            isVeg: false,
            count: 4,
            unitLabel: 'egg white',
            unitWeight: 33,
            kcal100: 52,
            pro100: 10.9,
            carbs100: 0.7,
            fat100: 0.2,
          ),
        );
      }

      return SmartFoodCoachAdvice(
        mealPeriodTitle: timeWindow,
        motivationalMessage: _pickMessage(messages, variationSeed),
        suggestedItems: proteinSuggestions.take(2).toList(),
      );
    }

    // Case 3: Morning or Lunch balanced Indian meal suggestion
    if (hour < 15 && carbsPct < 60 && remCalories >= 350) {
      final messages = [
        'You are off to a steady start ($calStr% calories and $proStr% protein completed). A wholesome Indian meal with rotis and dal will give you sustained energy.',
        'Great focus early in the day! With $calStr% of your calories logged, pairing whole wheat rotis with protein-rich dal keeps energy steady without spikes.',
        'Every mindful meal builds lasting habits—you are at $calStr% calories and $proStr% protein. Fuel up cleanly with balanced home-style staples:',
        'You have plenty of room in your daily budget ($calStr% calories used). A classic roti and dal combination will keep you sharp and satisfied:',
      ];

      return SmartFoodCoachAdvice(
        mealPeriodTitle: timeWindow,
        motivationalMessage: _pickMessage(messages, variationSeed),
        suggestedItems: [
          _buildQuickCountItem(
            name: 'Whole Wheat Roti / Chapati',
            code: 'IND-001',
            isVeg: true,
            count: 2,
            unitLabel: 'roti',
            unitWeight: 35,
            kcal100: 297,
            pro100: 9.8,
            carbs100: 56.0,
            fat100: 3.7,
          ),
          _buildQuickItem(
            name: 'Dal Tadka / Yellow Dal',
            code: 'IND-015',
            isVeg: true,
            grams: 150,
            kcal100: 118,
            pro100: 5.8,
            carbs100: 15.2,
            fat100: 3.9,
          ),
        ],
      );
    }

    // Case 4: Balanced afternoon/evening snack or light dinner
    final remCalStr = remCalories.toStringAsFixed(0);
    final messages = [
      'You are pacing wonderfully today at $calStr% calories and $proStr% protein, with $remCalStr kcal remaining. Here are nourishing, high-satiety options to finish strong:',
      'Small, consistent choices add up—you have completed $calStr% of your calories and $proStr% of your protein. Try these light, nutrient-dense picks next:',
      'Your macro balance looks clean at $calStr% calories and $proStr% protein ($remCalStr kcal left). Keep the momentum going with high-fiber, satisfying bites:',
      'You are staying right on track today! With $remCalStr kcal remaining in your budget, these wholesome Indian snacks will keep cravings away:',
    ];

    return SmartFoodCoachAdvice(
      mealPeriodTitle: timeWindow,
      motivationalMessage: _pickMessage(messages, variationSeed),
      suggestedItems: [
        _buildQuickItem(
          name: 'Moong Sprouts Salad',
          code: 'IND-040',
          isVeg: true,
          grams: 120,
          kcal100: 85,
          pro100: 7.2,
          carbs100: 13.5,
          fat100: 0.5,
        ),
        _buildQuickItem(
          name: 'Roasted Chana (Bengal Gram)',
          code: 'IND-039',
          isVeg: true,
          grams: 40,
          kcal100: 369,
          pro100: 22.5,
          carbs100: 58.0,
          fat100: 5.2,
        ),
      ],
    );
  }

  MealEntry _buildQuickItem({
    required String name,
    required String code,
    required bool isVeg,
    required double grams,
    required double kcal100,
    required double pro100,
    required double carbs100,
    required double fat100,
  }) {
    final factor = grams / 100.0;
    return MealEntry(
      id: '${DateTime.now().microsecondsSinceEpoch}_$code',
      name: name,
      dataSource: 'Coach Suggestion ($code)',
      weightGrams: grams,
      calories: kcal100 * factor,
      protein: pro100 * factor,
      carbs: carbs100 * factor,
      fat: fat100 * factor,
      timestamp: DateTime.now(),
      isVeg: isVeg,
    );
  }

  MealEntry _buildQuickCountItem({
    required String name,
    required String code,
    required bool isVeg,
    required double count,
    required String unitLabel,
    required double unitWeight,
    required double kcal100,
    required double pro100,
    required double carbs100,
    required double fat100,
  }) {
    final totalGrams = count * unitWeight;
    final factor = totalGrams / 100.0;
    return MealEntry(
      id: '${DateTime.now().microsecondsSinceEpoch}_$code',
      name: name,
      dataSource: 'Coach Suggestion ($code)',
      weightGrams: totalGrams,
      calories: kcal100 * factor,
      protein: pro100 * factor,
      carbs: carbs100 * factor,
      fat: fat100 * factor,
      timestamp: DateTime.now(),
      isVeg: isVeg,
      isCountBased: true,
      itemCount: count,
      unitLabel: unitLabel,
    );
  }
}