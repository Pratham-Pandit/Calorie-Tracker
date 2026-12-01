import 'package:material_ui/material_ui.dart';
import '../models/meal_entry.dart';

class WeeklyTrendChart extends StatelessWidget {
  final List<MealEntry> allMeals;
  final double dailyCalorieTarget;

  const WeeklyTrendChart({
    super.key,
    required this.allMeals,
    required this.dailyCalorieTarget,
  });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    const dayLetters = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

    final List<_DayBarData> days = List.generate(7, (i) {
      final date = today.subtract(Duration(days: 6 - i));
      double kcal = 0;
      double protein = 0;

      for (final meal in allMeals) {
        final mDate = DateTime(
          meal.timestamp.year,
          meal.timestamp.month,
          meal.timestamp.day,
        );
        if (mDate == date) {
          kcal += meal.calories;
          protein += meal.protein;
        }
      }

      return _DayBarData(
        label: dayLetters[date.weekday - 1],
        calories: kcal,
        protein: protein,
        isToday: i == 6,
      );
    });

    double maxCal = dailyCalorieTarget;
    for (final d in days) {
      if (d.calories > maxCal) maxCal = d.calories;
    }
    if (maxCal <= 0) maxCal = 2000;

    return Card(
      elevation: 1,
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  '7-Day Calorie & Protein Trend',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
                Text(
                  'Goal: ${dailyCalorieTarget.toStringAsFixed(0)} kcal',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 145,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: days.map((d) {
                  final barFraction = (d.calories / maxCal).clamp(0.0, 1.0);
                  final overTarget = d.calories > dailyCalorieTarget;
                  final barColor = d.calories == 0
                      ? Colors.grey.withValues(alpha: 0.25)
                      : (overTarget
                          ? Colors.orangeAccent
                          : Theme.of(context).colorScheme.primary);

                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            d.calories > 0
                                ? d.calories.toStringAsFixed(0)
                                : '-',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            height: (88 * barFraction).clamp(6.0, 88.0),
                            width: 22,
                            decoration: BoxDecoration(
                              color: barColor,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            d.label,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: d.isToday
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                          Text(
                            '${d.protein.toStringAsFixed(0)}g P',
                            style: const TextStyle(
                              fontSize: 9.5,
                              color: Colors.blueGrey,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DayBarData {
  final String label;
  final double calories;
  final double protein;
  final bool isToday;

  const _DayBarData({
    required this.label,
    required this.calories,
    required this.protein,
    required this.isToday,
  });
}