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
  final bool isCountBased;
  final String unitLabel;
  final double unitWeightGrams;

  const IfctFoodItem({
    required this.code,
    required this.name,
    required this.aliases,
    required this.isVeg,
    required this.kcal100g,
    required this.protein100g,
    required this.carbs100g,
    required this.fat100g,
    this.isCountBased = false,
    this.unitLabel = 'g',
    this.unitWeightGrams = 100.0,
  });

  static bool inferCountBased(String name) {
    final lower = name.toLowerCase();
    const countKeywords = [
      'roti',
      'chapati',
      'phulka',
      'paratha',
      'parantha',
      'naan',
      'kulcha',
      'puri',
      'bhatura',
      'idli',
      'dosa',
      'uttapam',
      'vada',
      'samosa',
      'kachori',
      'boiled egg',
      'egg white',
      'whole egg',
      'omelette',
      'bread slice',
      'gulab jamun',
      'rasgulla',
      'ladoo',
      'banana',
      'apple',
    ];
    return countKeywords.any((k) => lower.contains(k));
  }

  static String inferUnitLabel(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('chapati')) return 'chapati';
    if (lower.contains('phulka')) return 'phulka';
    if (lower.contains('roti')) return 'roti';
    if (lower.contains('paratha') || lower.contains('parantha')) {
      return 'paratha';
    }
    if (lower.contains('naan')) return 'naan';
    if (lower.contains('puri')) return 'puri';
    if (lower.contains('bhatura')) return 'bhatura';
    if (lower.contains('idli')) return 'idli';
    if (lower.contains('dosa')) return 'dosa';
    if (lower.contains('vada')) return 'vada';
    if (lower.contains('samosa')) return 'samosa';
    if (lower.contains('egg')) return 'egg';
    if (lower.contains('bread')) return 'slice';
    return 'pc';
  }

  static double inferUnitWeight(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('phulka')) return 30.0;
    if (lower.contains('chapati') || lower.contains('roti')) return 35.0;
    if (lower.contains('aloo paratha') || lower.contains('paneer paratha')) {
      return 110.0;
    }
    if (lower.contains('paratha') || lower.contains('parantha')) return 80.0;
    if (lower.contains('naan')) return 90.0;
    if (lower.contains('puri')) return 25.0;
    if (lower.contains('bhatura')) return 65.0;
    if (lower.contains('idli')) return 45.0;
    if (lower.contains('masala dosa')) return 150.0;
    if (lower.contains('dosa')) return 100.0;
    if (lower.contains('vada')) return 40.0;
    if (lower.contains('samosa')) return 60.0;
    if (lower.contains('egg white')) return 33.0;
    if (lower.contains('egg')) return 50.0;
    if (lower.contains('bread')) return 30.0;
    if (lower.contains('banana')) return 115.0;
    if (lower.contains('apple')) return 150.0;
    return 50.0;
  }

  factory IfctFoodItem.fromJson(Map<String, dynamic> json) {
    final rawAliases = (json['aliases'] as List<dynamic>?) ?? [];
    final name = (json['name'] ?? 'Indian Food Item').toString();
    final isCount = json['is_count_based'] != null
        ? json['is_count_based'] == true
        : inferCountBased(name);
    final unitLbl = (json['unit_label'] ?? '').toString().trim().isNotEmpty
        ? json['unit_label'].toString().trim()
        : (isCount ? inferUnitLabel(name) : 'g');
    final unitWt = (json['unit_weight_grams'] as num?)?.toDouble() ??
        (isCount ? inferUnitWeight(name) : 100.0);

    return IfctFoodItem(
      code: (json['code'] ?? 'IFCT').toString(),
      name: name,
      aliases: rawAliases.map((e) => e.toString().toLowerCase()).toList(),
      isVeg: json['is_veg'] != false,
      kcal100g: (json['kcal_100g'] as num?)?.toDouble() ?? 0.0,
      protein100g: (json['protein_100g'] as num?)?.toDouble() ?? 0.0,
      carbs100g: (json['carbs_100g'] as num?)?.toDouble() ?? 0.0,
      fat100g: (json['fat_100g'] as num?)?.toDouble() ?? 0.0,
      isCountBased: isCount,
      unitLabel: unitLbl,
      unitWeightGrams: unitWt,
    );
  }

  MealEntry toMealEntry({double? weightGrams, double? count}) {
    if (isCountBased) {
      final effectiveCount = (count != null && count > 0) ? count : 1.0;
      final totalGrams = effectiveCount * unitWeightGrams;
      final factor = totalGrams / 100.0;
      return MealEntry(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: name,
        dataSource: 'Indian Cuisine / IFCT ($code)',
        weightGrams: totalGrams,
        calories: kcal100g * factor,
        protein: protein100g * factor,
        carbs: carbs100g * factor,
        fat: fat100g * factor,
        timestamp: DateTime.now(),
        isVeg: isVeg,
        isCountBased: true,
        itemCount: effectiveCount,
        unitLabel: unitLabel,
      );
    }

    final grams = (weightGrams != null && weightGrams > 0) ? weightGrams : 100.0;
    final factor = grams / 100.0;
    return MealEntry(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: name,
      dataSource: 'Indian Cuisine / IFCT ($code)',
      weightGrams: grams,
      calories: kcal100g * factor,
      protein: protein100g * factor,
      carbs: carbs100g * factor,
      fat: fat100g * factor,
      timestamp: DateTime.now(),
      isVeg: isVeg,
      isCountBased: false,
      itemCount: 1.0,
      unitLabel: 'g',
    );
  }
}

class IfctNutritionService {
  static List<IfctFoodItem>? _cachedItems;

  static const List<IfctFoodItem> _builtInIndianCuisine = [
    IfctFoodItem(
      code: 'IND-001',
      name: 'Whole Wheat Roti / Chapati',
      aliases: ['roti', 'chapati', 'chapathi', 'atta roti', 'tawa roti'],
      isVeg: true,
      kcal100g: 297,
      protein100g: 9.8,
      carbs100g: 56.0,
      fat100g: 3.7,
      isCountBased: true,
      unitLabel: 'roti',
      unitWeightGrams: 35,
    ),
    IfctFoodItem(
      code: 'IND-002',
      name: 'Phulka (Dry Whole Wheat Roti)',
      aliases: ['phulka', 'fulka', 'dry roti'],
      isVeg: true,
      kcal100g: 280,
      protein100g: 10.0,
      carbs100g: 57.0,
      fat100g: 1.4,
      isCountBased: true,
      unitLabel: 'phulka',
      unitWeightGrams: 30,
    ),
    IfctFoodItem(
      code: 'IND-003',
      name: 'Tandoori Roti',
      aliases: ['tandoori roti', 'tandoor roti'],
      isVeg: true,
      kcal100g: 295,
      protein100g: 9.5,
      carbs100g: 58.0,
      fat100g: 2.5,
      isCountBased: true,
      unitLabel: 'roti',
      unitWeightGrams: 45,
    ),
    IfctFoodItem(
      code: 'IND-004',
      name: 'Plain Tawa Paratha',
      aliases: ['paratha', 'parantha', 'plain paratha'],
      isVeg: true,
      kcal100g: 326,
      protein100g: 7.8,
      carbs100g: 45.0,
      fat100g: 12.6,
      isCountBased: true,
      unitLabel: 'paratha',
      unitWeightGrams: 80,
    ),
    IfctFoodItem(
      code: 'IND-005',
      name: 'Aloo Paratha',
      aliases: ['aloo paratha', 'aalu parantha', 'potato paratha'],
      isVeg: true,
      kcal100g: 290,
      protein100g: 6.4,
      carbs100g: 42.0,
      fat100g: 10.8,
      isCountBased: true,
      unitLabel: 'paratha',
      unitWeightGrams: 110,
    ),
    IfctFoodItem(
      code: 'IND-006',
      name: 'Paneer Paratha',
      aliases: ['paneer paratha', 'cottage cheese paratha'],
      isVeg: true,
      kcal100g: 315,
      protein100g: 11.5,
      carbs100g: 36.0,
      fat100g: 13.8,
      isCountBased: true,
      unitLabel: 'paratha',
      unitWeightGrams: 115,
    ),
    IfctFoodItem(
      code: 'IND-007',
      name: 'Butter Naan',
      aliases: ['naan', 'butter naan', 'garlic naan'],
      isVeg: true,
      kcal100g: 335,
      protein100g: 8.9,
      carbs100g: 52.0,
      fat100g: 10.2,
      isCountBased: true,
      unitLabel: 'naan',
      unitWeightGrams: 90,
    ),
    IfctFoodItem(
      code: 'IND-008',
      name: 'Poori / Puri',
      aliases: ['puri', 'poori'],
      isVeg: true,
      kcal100g: 395,
      protein100g: 7.5,
      carbs100g: 48.0,
      fat100g: 19.0,
      isCountBased: true,
      unitLabel: 'puri',
      unitWeightGrams: 25,
    ),
    IfctFoodItem(
      code: 'IND-009',
      name: 'Steamed Idli',
      aliases: ['idli', 'idly', 'rice idli'],
      isVeg: true,
      kcal100g: 146,
      protein100g: 4.5,
      carbs100g: 30.2,
      fat100g: 0.6,
      isCountBased: true,
      unitLabel: 'idli',
      unitWeightGrams: 45,
    ),
    IfctFoodItem(
      code: 'IND-010',
      name: 'Plain Dosa',
      aliases: ['dosa', 'plain dosa', 'sada dosa'],
      isVeg: true,
      kcal100g: 185,
      protein100g: 4.4,
      carbs100g: 31.0,
      fat100g: 4.8,
      isCountBased: true,
      unitLabel: 'dosa',
      unitWeightGrams: 100,
    ),
    IfctFoodItem(
      code: 'IND-011',
      name: 'Masala Dosa',
      aliases: ['masala dosa', 'aloo dosa'],
      isVeg: true,
      kcal100g: 215,
      protein100g: 4.6,
      carbs100g: 33.5,
      fat100g: 7.2,
      isCountBased: true,
      unitLabel: 'dosa',
      unitWeightGrams: 150,
    ),
    IfctFoodItem(
      code: 'IND-012',
      name: 'Medu Vada',
      aliases: ['medu vada', 'urad vada', 'vada'],
      isVeg: true,
      kcal100g: 310,
      protein100g: 9.2,
      carbs100g: 33.0,
      fat100g: 15.8,
      isCountBased: true,
      unitLabel: 'vada',
      unitWeightGrams: 40,
    ),
    IfctFoodItem(
      code: 'IND-013',
      name: 'Steamed White Rice (Cooked)',
      aliases: ['rice', 'white rice', 'steamed rice', 'chawal', 'bhat'],
      isVeg: true,
      kcal100g: 130,
      protein100g: 2.7,
      carbs100g: 28.2,
      fat100g: 0.3,
    ),
    IfctFoodItem(
      code: 'IND-014',
      name: 'Jeera Rice',
      aliases: ['jeera rice', 'cumin rice', 'pulao'],
      isVeg: true,
      kcal100g: 165,
      protein100g: 3.1,
      carbs100g: 29.0,
      fat100g: 4.1,
    ),
    IfctFoodItem(
      code: 'IND-015',
      name: 'Dal Tadka / Yellow Dal',
      aliases: ['dal', 'dal tadka', 'toor dal', 'arhar dal', 'dal fry'],
      isVeg: true,
      kcal100g: 118,
      protein100g: 5.8,
      carbs100g: 15.2,
      fat100g: 3.9,
    ),
    IfctFoodItem(
      code: 'IND-016',
      name: 'Dal Makhani',
      aliases: ['dal makhani', 'black dal', 'urad dal makhani'],
      isVeg: true,
      kcal100g: 158,
      protein100g: 6.4,
      carbs100g: 16.5,
      fat100g: 7.4,
    ),
    IfctFoodItem(
      code: 'IND-017',
      name: 'Chole / Chana Masala',
      aliases: ['chole', 'chana masala', 'kabuli chana', 'chickpea curry'],
      isVeg: true,
      kcal100g: 145,
      protein100g: 7.2,
      carbs100g: 19.5,
      fat100g: 4.4,
    ),
    IfctFoodItem(
      code: 'IND-018',
      name: 'Rajma Masala',
      aliases: ['rajma', 'rajma curry', 'kidney beans curry'],
      isVeg: true,
      kcal100g: 140,
      protein100g: 6.9,
      carbs100g: 18.8,
      fat100g: 4.1,
    ),
    IfctFoodItem(
      code: 'IND-019',
      name: 'Sambar',
      aliases: ['sambar', 'sambhar', 'south indian dal'],
      isVeg: true,
      kcal100g: 75,
      protein100g: 3.4,
      carbs100g: 11.2,
      fat100g: 1.9,
    ),
    IfctFoodItem(
      code: 'IND-020',
      name: 'Paneer Bhurji',
      aliases: ['paneer bhurji', 'scrambled paneer'],
      isVeg: true,
      kcal100g: 225,
      protein100g: 13.8,
      carbs100g: 5.4,
      fat100g: 16.5,
    ),
    IfctFoodItem(
      code: 'IND-021',
      name: 'Palak Paneer',
      aliases: ['palak paneer', 'spinach paneer'],
      isVeg: true,
      kcal100g: 175,
      protein100g: 10.2,
      carbs100g: 6.8,
      fat100g: 12.1,
    ),
    IfctFoodItem(
      code: 'IND-022',
      name: 'Paneer Butter Masala / Shahi Paneer',
      aliases: ['paneer butter masala', 'shahi paneer', 'kadai paneer', 'paneer'],
      isVeg: true,
      kcal100g: 235,
      protein100g: 10.5,
      carbs100g: 9.2,
      fat100g: 17.5,
    ),
    IfctFoodItem(
      code: 'IND-023',
      name: 'Raw / Fresh Paneer (Cottage Cheese)',
      aliases: ['raw paneer', 'fresh paneer', 'malai paneer'],
      isVeg: true,
      kcal100g: 265,
      protein100g: 18.3,
      carbs100g: 3.4,
      fat100g: 20.8,
    ),
    IfctFoodItem(
      code: 'IND-024',
      name: 'Bhindi Masala (Okra)',
      aliases: ['bhindi', 'bhindi masala', 'okra sabzi', 'ladyfinger'],
      isVeg: true,
      kcal100g: 110,
      protein100g: 2.6,
      carbs100g: 10.4,
      fat100g: 6.5,
    ),
    IfctFoodItem(
      code: 'IND-025',
      name: 'Aloo Gobi Sabzi',
      aliases: ['aloo gobi', 'gobi sabzi', 'cauliflower potato'],
      isVeg: true,
      kcal100g: 115,
      protein100g: 2.8,
      carbs100g: 14.5,
      fat100g: 5.2,
    ),
    IfctFoodItem(
      code: 'IND-026',
      name: 'Mix Veg Sabzi',
      aliases: ['mix veg', 'mixed vegetable curry', 'sabzi'],
      isVeg: true,
      kcal100g: 122,
      protein100g: 3.2,
      carbs100g: 13.0,
      fat100g: 6.4,
    ),
    IfctFoodItem(
      code: 'IND-027',
      name: 'Kanda Poha (Flattened Rice)',
      aliases: ['poha', 'kanda poha', 'flattened rice', 'chivda'],
      isVeg: true,
      kcal100g: 158,
      protein100g: 3.4,
      carbs100g: 27.5,
      fat100g: 3.8,
    ),
    IfctFoodItem(
      code: 'IND-028',
      name: 'Rava Upma',
      aliases: ['upma', 'suji upma', 'rava upma'],
      isVeg: true,
      kcal100g: 152,
      protein100g: 3.8,
      carbs100g: 24.5,
      fat100g: 4.3,
    ),
    IfctFoodItem(
      code: 'IND-029',
      name: 'Moong Dal Khichdi',
      aliases: ['khichdi', 'dal khichdi', 'moong khichdi'],
      isVeg: true,
      kcal100g: 125,
      protein100g: 4.9,
      carbs100g: 20.1,
      fat100g: 2.8,
    ),
    IfctFoodItem(
      code: 'IND-030',
      name: 'Plain Curd / Dahi',
      aliases: ['curd', 'dahi', 'yogurt', 'plain curd'],
      isVeg: true,
      kcal100g: 62,
      protein100g: 3.5,
      carbs100g: 4.7,
      fat100g: 3.2,
    ),
    IfctFoodItem(
      code: 'IND-031',
      name: 'Buttermilk / Chaas',
      aliases: ['chaas', 'buttermilk', 'mattha'],
      isVeg: true,
      kcal100g: 28,
      protein100g: 1.7,
      carbs100g: 2.5,
      fat100g: 1.2,
    ),
    IfctFoodItem(
      code: 'IND-032',
      name: 'Boiled Egg White (1 Egg White)',
      aliases: ['egg white', 'boiled egg white', 'anda safedi'],
      isVeg: false,
      kcal100g: 52,
      protein100g: 10.9,
      carbs100g: 0.7,
      fat100g: 0.2,
      isCountBased: true,
      unitLabel: 'egg white',
      unitWeightGrams: 33,
    ),
    IfctFoodItem(
      code: 'IND-033',
      name: 'Whole Boiled Egg (1 Egg)',
      aliases: ['boiled egg', 'whole egg', 'egg', 'anda'],
      isVeg: false,
      kcal100g: 155,
      protein100g: 12.6,
      carbs100g: 1.1,
      fat100g: 10.6,
      isCountBased: true,
      unitLabel: 'egg',
      unitWeightGrams: 50,
    ),
    IfctFoodItem(
      code: 'IND-034',
      name: 'Egg Bhurji (Indian Scrambled Eggs)',
      aliases: ['egg bhurji', 'anda bhurji', 'scrambled egg'],
      isVeg: false,
      kcal100g: 175,
      protein100g: 11.4,
      carbs100g: 3.8,
      fat100g: 12.8,
    ),
    IfctFoodItem(
      code: 'IND-035',
      name: 'Chicken Curry (Home Style)',
      aliases: ['chicken curry', 'chicken gravy', 'chicken masala'],
      isVeg: false,
      kcal100g: 168,
      protein100g: 16.5,
      carbs100g: 4.5,
      fat100g: 9.2,
    ),
    IfctFoodItem(
      code: 'IND-036',
      name: 'Tandoori Chicken / Chicken Tikka',
      aliases: ['tandoori chicken', 'chicken tikka', 'grilled chicken'],
      isVeg: false,
      kcal100g: 165,
      protein100g: 24.5,
      carbs100g: 2.2,
      fat100g: 6.4,
    ),
    IfctFoodItem(
      code: 'IND-037',
      name: 'Chicken Biryani',
      aliases: ['chicken biryani', 'biryani', 'dum biryani'],
      isVeg: false,
      kcal100g: 185,
      protein100g: 10.8,
      carbs100g: 21.5,
      fat100g: 6.2,
    ),
    IfctFoodItem(
      code: 'IND-038',
      name: 'Soya Chunks (Cooked / Boiled)',
      aliases: ['soya chunks', 'nutrela', 'soy chunks'],
      isVeg: true,
      kcal100g: 115,
      protein100g: 17.5,
      carbs100g: 11.0,
      fat100g: 0.3,
    ),
    IfctFoodItem(
      code: 'IND-039',
      name: 'Roasted Chana (Bengal Gram)',
      aliases: ['roasted chana', 'bhuna chana', 'chana'],
      isVeg: true,
      kcal100g: 369,
      protein100g: 22.5,
      carbs100g: 58.0,
      fat100g: 5.2,
    ),
    IfctFoodItem(
      code: 'IND-040',
      name: 'Moong Sprouts Salad',
      aliases: ['sprouts', 'moong sprouts', 'sprout salad'],
      isVeg: true,
      kcal100g: 85,
      protein100g: 7.2,
      carbs100g: 13.5,
      fat100g: 0.5,
    ),
  ];

  Future<List<IfctFoodItem>> _loadDataset() async {
    if (_cachedItems != null) return _cachedItems!;

    final List<IfctFoodItem> merged = List.of(_builtInIndianCuisine);
    final existingNames =
        merged.map((e) => e.name.toLowerCase().trim()).toSet();

    try {
      final rawJson = await rootBundle.loadString('assets/data/ifct2017.json');
      final decoded = jsonDecode(rawJson) as List<dynamic>;
      for (final raw in decoded) {
        final item = IfctFoodItem.fromJson(raw as Map<String, dynamic>);
        if (!existingNames.contains(item.name.toLowerCase().trim())) {
          merged.add(item);
          existingNames.add(item.name.toLowerCase().trim());
        }
      }
    } catch (_) {
      // Built-in Indian cuisine catalog remains available even if asset is missing.
    }

    _cachedItems = merged;
    return _cachedItems!;
  }

  int _scoreItem(IfctFoodItem item, String cleanQuery, Set<String> queryTokens) {
    int score = 0;
    final lowerName = item.name.toLowerCase();

    if (lowerName == cleanQuery) {
      score += 100;
    } else if (lowerName.contains(cleanQuery)) {
      score += 60;
    }

    for (final alias in item.aliases) {
      if (alias == cleanQuery) {
        score += 95;
      } else if (cleanQuery.contains(alias) || alias.contains(cleanQuery)) {
        score += 65;
      } else {
        final aliasTokens = alias
            .split(RegExp(r'[^a-z0-9]+'))
            .where((t) => t.length >= 2)
            .toSet();
        final overlap = queryTokens.intersection(aliasTokens).length;
        if (overlap > 0) {
          score += overlap * 30;
        }
      }
    }
    return score;
  }

  Future<List<IfctFoodItem>> searchIfctFoods(
    String query, {
    bool strictVegOnly = false,
  }) async {
    final items = await _loadDataset();
    final filtered =
        strictVegOnly ? items.where((i) => i.isVeg).toList() : items;

    final cleanQuery = query.trim().toLowerCase();
    if (cleanQuery.isEmpty) {
      return filtered;
    }

    final queryTokens = cleanQuery
        .split(RegExp(r'[^a-z0-9]+'))
        .where((t) => t.length >= 2)
        .toSet();

    final scored = <MapEntry<IfctFoodItem, int>>[];
    for (final item in filtered) {
      final score = _scoreItem(item, cleanQuery, queryTokens);
      if (score >= 25) {
        scored.add(MapEntry(item, score));
      }
    }

    scored.sort((a, b) => b.value.compareTo(a.value));
    return scored.map((e) => e.key).toList();
  }

  Future<MealEntry?> lookupIfctFood(
    String query,
    double weightGrams, {
    bool strictVegOnly = false,
    double? itemCount,
  }) async {
    final cleanQuery = query.trim().toLowerCase();
    if (cleanQuery.isEmpty) return null;

    final items = await _loadDataset();
    final queryTokens = cleanQuery
        .split(RegExp(r'[^a-z0-9]+'))
        .where((t) => t.length >= 2)
        .toSet();

    IfctFoodItem? bestMatch;
    int bestScore = 0;

    for (final item in items) {
      if (strictVegOnly && !item.isVeg) continue;
      final score = _scoreItem(item, cleanQuery, queryTokens);
      if (score > bestScore) {
        bestScore = score;
        bestMatch = item;
      }
    }

    if (bestMatch == null || bestScore < 30) {
      return null;
    }

    if (bestMatch.isCountBased) {
      final resolvedCount = (itemCount != null && itemCount > 0)
          ? itemCount
          : (weightGrams / bestMatch.unitWeightGrams).clamp(0.5, 20.0);
      return bestMatch.toMealEntry(count: resolvedCount);
    }

    return bestMatch.toMealEntry(weightGrams: weightGrams);
  }
}