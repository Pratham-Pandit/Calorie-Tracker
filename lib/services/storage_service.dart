import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/meal_entry.dart';

class StorageService {
  static const String _storageKey = 'logged_meals_v1';

  Future<List<MealEntry>> getAllMeals() async {
    final prefs = await SharedPreferences.getInstance();
    final rawList = prefs.getStringList(_storageKey) ?? [];

    final meals = rawList
        .map((item) => MealEntry.fromJson(jsonDecode(item) as Map<String, dynamic>))
        .toList();

    meals.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return meals;
  }

  Future<void> addMeal(MealEntry meal) async {
    final prefs = await SharedPreferences.getInstance();
    final rawList = prefs.getStringList(_storageKey) ?? [];
    rawList.add(jsonEncode(meal.toJson()));
    await prefs.setStringList(_storageKey, rawList);
  }

  Future<void> deleteMeal(String id) async {
    final meals = await getAllMeals();
    meals.removeWhere((meal) => meal.id == id);

    final prefs = await SharedPreferences.getInstance();
    final updatedRaw = meals.map((meal) => jsonEncode(meal.toJson())).toList();
    await prefs.setStringList(_storageKey, updatedRaw);
  }

  List<MealEntry> filterByDay(List<MealEntry> meals, DateTime date) {
    return meals.where((m) {
      return m.timestamp.year == date.year &&
          m.timestamp.month == date.month &&
          m.timestamp.day == date.day;
    }).toList();
  }

  List<MealEntry> filterByCurrentWeek(List<MealEntry> meals) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final startOfWeek = today.subtract(Duration(days: now.weekday - 1));
    final endOfWeek = startOfWeek.add(const Duration(days: 7));

    return meals.where((m) {
      final entryDate = DateTime(m.timestamp.year, m.timestamp.month, m.timestamp.day);
      return !entryDate.isBefore(startOfWeek) && entryDate.isBefore(endOfWeek);
    }).toList();
  }

  List<MealEntry> filterByMonth(List<MealEntry> meals, int year, int month) {
    return meals.where((m) {
      return m.timestamp.year == year && m.timestamp.month == month;
    }).toList();
  }

  List<MealEntry> filterByYear(List<MealEntry> meals, int year) {
    return meals.where((m) => m.timestamp.year == year).toList();
  }
}