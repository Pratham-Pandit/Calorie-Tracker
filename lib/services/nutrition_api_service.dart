import 'dart:async';
import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import '../models/meal_entry.dart';
import 'gemini_vision_service.dart';

enum BarcodeOutcomeType {
  foundEdible,
  notEdible,
  unknownProduct,
}

class BarcodeLookupOutcome {
  final BarcodeOutcomeType type;
  final MealEntry? mealEntry;
  final String? detectedName;
  final String? reason;

  const BarcodeLookupOutcome({
    required this.type,
    this.mealEntry,
    this.detectedName,
    this.reason,
  });
}

class NutritionApiService {
  /// Looks up a barcode in Open Food Facts first. If missing, checks
  /// Open Products Facts, Open Beauty Facts, and UPCitemdb to detect
  /// non-edible items (like AAA batteries) before allowing manual macro entry.
  Future<BarcodeLookupOutcome> lookupBarcodeWithEdibilityCheck(
    String barcode, {
    double? customGrams,
  }) async {
    final cleanBarcode = barcode.trim();
    if (cleanBarcode.isEmpty) {
      return const BarcodeLookupOutcome(type: BarcodeOutcomeType.unknownProduct);
    }

    final foodEntry =
        await lookupBarcode(cleanBarcode, customGrams: customGrams);
    if (foodEntry != null) {
      return BarcodeLookupOutcome(
        type: BarcodeOutcomeType.foundEdible,
        mealEntry: foodEntry,
        detectedName: foodEntry.name,
      );
    }

    // Check general & non-food barcode catalogs in parallel
    final externalMatches = await Future.wait([
      _lookupOpenFactsDomain(
        'world.openproductsfacts.org',
        cleanBarcode,
        defaultCategory: 'Household / General Product',
      ),
      _lookupOpenFactsDomain(
        'world.openbeautyfacts.org',
        cleanBarcode,
        defaultCategory: 'Cosmetics / Personal Care',
      ),
      _lookupUpcItemDb(cleanBarcode),
    ]);

    _ExternalProductInfo? matchedProduct;
    for (final item in externalMatches) {
      if (item != null && item.title.isNotEmpty) {
        matchedProduct = item;
        break;
      }
    }

    if (matchedProduct != null) {
      final verdict = await GeminiVisionService().classifyProductEdibility(
        productName: matchedProduct.title,
        category: matchedProduct.category,
      );

      if (!verdict.isEdible) {
        return BarcodeLookupOutcome(
          type: BarcodeOutcomeType.notEdible,
          detectedName: verdict.normalizedName,
          reason: verdict.reason,
        );
      }

      return BarcodeLookupOutcome(
        type: BarcodeOutcomeType.unknownProduct,
        detectedName: verdict.normalizedName,
        reason: verdict.reason,
      );
    }

    return const BarcodeLookupOutcome(type: BarcodeOutcomeType.unknownProduct);
  }

  /// Fetches verified label macros from Open Food Facts using a product barcode.
  Future<MealEntry?> lookupBarcode(String barcode, {double? customGrams}) async {
    final cleanBarcode = barcode.trim();
    if (cleanBarcode.isEmpty) return null;

    final uri = Uri.parse(
      'https://world.openfoodfacts.org/api/v2/product/$cleanBarcode.json',
    );

    final response = await http.get(
      uri,
      headers: {
        'User-Agent': 'CalorieTrackerApp/1.0 (com.example.calorie_tracker)',
      },
    );

    if (response.statusCode == 404) {
      return null;
    }

    if (response.statusCode != 200) {
      throw Exception('Open Food Facts request failed (${response.statusCode})');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (data['status'] != 1 || data['product'] == null) {
      return null;
    }

    final product = data['product'] as Map<String, dynamic>;
    final rawNutriments = product['nutriments'];
    final Map<String, dynamic> nutriments =
        rawNutriments is Map<String, dynamic> ? rawNutriments : {};

    final productName = (product['product_name'] ??
            product['product_name_en'] ??
            'Packaged Product ($cleanBarcode)')
        .toString()
        .trim();

    double weightGrams = customGrams ?? 100.0;
    if (customGrams == null) {
      final rawServing = product['serving_quantity'];
      if (rawServing is num && rawServing > 0) {
        weightGrams = rawServing.toDouble();
      } else if (rawServing is String) {
        final parsed = double.tryParse(rawServing);
        if (parsed != null && parsed > 0) weightGrams = parsed;
      }
    }

    final kcalPer100g = _readNum(nutriments, ['energy-kcal_100g', 'energy-kcal']);
    final proteinPer100g = _readNum(nutriments, ['proteins_100g', 'proteins']);
    final carbsPer100g =
        _readNum(nutriments, ['carbohydrates_100g', 'carbohydrates']);
    final fatPer100g = _readNum(nutriments, ['fat_100g', 'fat']);

    final hasPer100g = kcalPer100g > 0 ||
        proteinPer100g > 0 ||
        carbsPer100g > 0 ||
        fatPer100g > 0;

    double calories;
    double protein;
    double carbs;
    double fat;

    if (hasPer100g) {
      final factor = weightGrams / 100.0;
      calories = kcalPer100g * factor;
      protein = proteinPer100g * factor;
      carbs = carbsPer100g * factor;
      fat = fatPer100g * factor;
    } else {
      calories = _readNum(nutriments, ['energy-kcal_serving']);
      protein = _readNum(nutriments, ['proteins_serving']);
      carbs = _readNum(nutriments, ['carbohydrates_serving']);
      fat = _readNum(nutriments, ['fat_serving']);
    }

    return MealEntry(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: productName.isEmpty ? 'Packaged Product ($cleanBarcode)' : productName,
      dataSource: 'Open Food Facts (Barcode: $cleanBarcode)',
      weightGrams: weightGrams,
      calories: calories,
      protein: protein,
      carbs: carbs,
      fat: fat,
      timestamp: DateTime.now(),
    );
  }

  Future<_ExternalProductInfo?> _lookupOpenFactsDomain(
    String domain,
    String barcode, {
    required String defaultCategory,
  }) async {
    try {
      final uri = Uri.parse('https://$domain/api/v2/product/$barcode.json');
      final response = await http.get(
        uri,
        headers: {
          'User-Agent': 'CalorieTrackerApp/1.0 (com.example.calorie_tracker)',
        },
      ).timeout(const Duration(seconds: 6));

      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (data['status'] != 1 || data['product'] == null) return null;

      final product = data['product'] as Map<String, dynamic>;
      final title = (product['product_name'] ??
              product['product_name_en'] ??
              product['generic_name'] ??
              '')
          .toString()
          .trim();
      if (title.isEmpty) return null;

      final category =
          (product['categories'] ?? defaultCategory).toString().trim();
      return _ExternalProductInfo(title: title, category: category);
    } catch (_) {
      return null;
    }
  }

  Future<_ExternalProductInfo?> _lookupUpcItemDb(String barcode) async {
    try {
      final uri = Uri.parse(
        'https://api.upcitemdb.com/prod/trial/lookup?upc=$barcode',
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 6));
      if (response.statusCode != 200) return null;

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final items = (data['items'] as List<dynamic>?) ?? [];
      if (items.isEmpty) return null;

      final first = items.first as Map<String, dynamic>;
      final title = (first['title'] ?? '').toString().trim();
      if (title.isEmpty) return null;

      final category = (first['category'] ?? '').toString().trim();
      return _ExternalProductInfo(title: title, category: category);
    } catch (_) {
      return null;
    }
  }

  /// Fetches lab-verified per-100g nutrition data from USDA FoodData Central
  /// and scales it to [weightGrams].
  Future<MealEntry?> lookupUsdaFood(String foodName, double weightGrams) async {
    final apiKey = dotenv.env['USDA_API_KEY'] ?? '';
    if (apiKey.isEmpty) {
      throw Exception('USDA_API_KEY is missing in .env');
    }

    final cleanQuery = foodName.trim();
    if (cleanQuery.isEmpty) return null;

    final uri = Uri.parse(
      'https://api.nal.usda.gov/fdc/v1/foods/search'
      '?query=${Uri.encodeComponent(cleanQuery)}'
      '&pageSize=5'
      '&api_key=$apiKey',
    );

    final response = await http.get(uri);
    if (response.statusCode != 200) {
      throw Exception('USDA API request failed (${response.statusCode})');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final foods = (data['foods'] as List<dynamic>?) ?? [];
    if (foods.isEmpty) return null;

    Map<String, dynamic> selectedFood = foods.first as Map<String, dynamic>;
    for (final item in foods) {
      final foodMap = item as Map<String, dynamic>;
      final dataType = (foodMap['dataType'] ?? '').toString();
      if (dataType == 'Foundation' || dataType == 'SR Legacy') {
        selectedFood = foodMap;
        break;
      }
    }

    final fdcId = selectedFood['fdcId']?.toString() ?? 'N/A';
    final description = (selectedFood['description'] ?? cleanQuery).toString();
    final nutrients = (selectedFood['foodNutrients'] as List<dynamic>?) ?? [];

    double kcalPer100g = 0;
    double proteinPer100g = 0;
    double carbsPer100g = 0;
    double fatPer100g = 0;

    for (final rawNutrient in nutrients) {
      final n = rawNutrient as Map<String, dynamic>;
      final id = n['nutrientId'] as int? ?? 0;
      final name = (n['nutrientName'] ?? '').toString().toLowerCase();
      final unit = (n['unitName'] ?? '').toString().toUpperCase();
      final value = (n['value'] as num?)?.toDouble() ?? 0.0;

      if (id == 1008 ||
          (name.contains('energy') && unit == 'KCAL' && kcalPer100g == 0)) {
        kcalPer100g = value;
      } else if (id == 1003) {
        proteinPer100g = value;
      } else if (id == 1005) {
        carbsPer100g = value;
      } else if (id == 1004) {
        fatPer100g = value;
      }
    }

    final factor = weightGrams / 100.0;

    return MealEntry(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: description,
      dataSource: 'USDA FoodData Central (ID: $fdcId)',
      weightGrams: weightGrams,
      calories: kcalPer100g * factor,
      protein: proteinPer100g * factor,
      carbs: carbsPer100g * factor,
      fat: fatPer100g * factor,
      timestamp: DateTime.now(),
    );
  }

  double _readNum(Map<String, dynamic> map, List<String> keys) {
    for (final key in keys) {
      final val = map[key];
      if (val is num) return val.toDouble();
      if (val is String) {
        final parsed = double.tryParse(val);
        if (parsed != null) return parsed;
      }
    }
    return 0.0;
  }
}

class _ExternalProductInfo {
  final String title;
  final String category;

  const _ExternalProductInfo({
    required this.title,
    required this.category,
  });
}