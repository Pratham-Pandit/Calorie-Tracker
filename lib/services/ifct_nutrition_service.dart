import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import '../models/meal_entry.dart';

class IfctFoodItem {
  final String code;
  final String name;
  final List<String> aliases;
  final bool isVeg;
  final double kcal100g;
  final double protein100g;
  final double carbs100g;
  final double fat100g;

  const IfctFoodItem({
    required this.code,
    required this.name,
    required this.aliases,
    required this.isVeg,
    required this.kcal100g,
    required this.protein100g,
    required this.carbs100g,
    required this.fat100g,
  });

  factory IfctFoodItem.fromJson(Map<String, dynamic> json) {
    final rawAliases = (json['aliases'] as List<dynamic>?) ?? [];
    return IfctFoodItem(
      code: (json['code'] ?? 'IFCT').toString(),
      name: (json['name'] ?? 'Indian Food Item').toString(),
      aliases: rawAliases.map((e) => e.toString().toLowerCase()).toList(),
      isVeg: json['is_veg'] != false,
      kcal100g: (json['kcal_100g'] as num?)?.toDouble() ?? 0.0,
      protein100g: (json['protein_100g'] as num?)?.toDouble() ?? 0.0,
      carbs100g: (json['carbs_100g'] as num?)?.toDouble() ?? 0.0,
      fat100g: (json['fat_100g'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class IfctNutritionService {
  static List<IfctFoodItem>? _cachedItems;

  Future<List<IfctFoodItem>> _loadDataset() async {
    if (_cachedItems != null) return _cachedItems!;
    final rawJson = await rootBundle.loadString('assets/data/ifct2017.json');
    final decoded = jsonDecode(rawJson) as List<dynamic>;
    _cachedItems = decoded
        .map((e) => IfctFoodItem.fromJson(e as Map<String, dynamic>))
        .toList();
    return _cachedItems!;
  }

  /// Searches the bundled ICMR-NIN IFCT 2017 dataset offline and returns a
  /// scaled [MealEntry] if a strong match is found.
  Future<MealEntry?> lookupIfctFood(
    String query,
    double weightGrams, {
    bool strictVegOnly = false,
  }) async {
    final cleanQuery = query.trim().toLowerCase();
    if (cleanQuery.isEmpty) return null;

    final items = await _loadDataset();
    final queryTokens = cleanQuery
        .split(RegExp(r'[^a-z0-9]+'))
        .where((t) => t.length >= 3)
        .toSet();

    IfctFoodItem? bestMatch;
    int bestScore = 0;

    for (final item in items) {
      if (strictVegOnly && !item.isVeg) continue;

      int score = 0;
      final lowerName = item.name.toLowerCase();

      if (lowerName == cleanQuery) {
        score += 100;
      } else if (lowerName.contains(cleanQuery)) {
        score += 55;
      }

      for (final alias in item.aliases) {
        if (alias == cleanQuery) {
          score += 95;
        } else if (cleanQuery.contains(alias) || alias.contains(cleanQuery)) {
          score += 65;
        } else {
          final aliasTokens = alias
              .split(RegExp(r'[^a-z0-9]+'))
              .where((t) => t.length >= 3)
              .toSet();
          final overlap = queryTokens.intersection(aliasTokens).length;
          if (overlap > 0) {
            score += overlap * 30;
          }
        }
      }

      if (score > bestScore) {
        bestScore = score;
        bestMatch = item;
      }
    }

    if (bestMatch == null || bestScore < 30) {
      return null;
    }

    final factor = weightGrams / 100.0;

    return MealEntry(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: bestMatch.name,
      dataSource: 'ICMR-NIN IFCT 2017 (Code: ${bestMatch.code})',
      weightGrams: weightGrams,
      calories: bestMatch.kcal100g * factor,
      protein: bestMatch.protein100g * factor,
      carbs: bestMatch.carbs100g * factor,
      fat: bestMatch.fat100g * factor,
      timestamp: DateTime.now(),
    );
  }
}