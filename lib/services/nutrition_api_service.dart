import 'dart:async';
import 'dart:convert';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import '../models/meal_entry.dart';

enum BarcodeOutcomeType {
  foundEdible,
  notEdible,
  notFound,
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
  static const Duration _timeout = Duration(seconds: 12);

  String get _usdaApiKey {
    final key = dotenv.env['USDA_API_KEY']?.trim() ?? '';
    return key.isEmpty ? 'DEMO_KEY' : key;
  }

  static const List<String> _nonFoodKeywords = [
    'battery',
    'alkaline',
    'lithium',
    'duracell',
    'eveready',
    'energizer',
    'shampoo',
    'conditioner',
    'soap',
    'body wash',
    'face wash',
    'lotion',
    'moisturizer',
    'sunscreen',
    'toothpaste',
    'toothbrush',
    'deodorant',
    'perfume',
    'detergent',
    'cleaner',
    'bleach',
    'sanitizer',
    'notebook',
    'pen',
    'pencil',
    'charger',
    'cable',
    'headphone',
    'earphone',
    'mouse',
    'keyboard',
    'toy',
    'cosmetic',
    'lipstick',
  ];

  bool _matchesNonFoodKeyword(String text) {
    final lower = text.toLowerCase();
    for (final kw in _nonFoodKeywords) {
      if (RegExp('\\b${RegExp.escape(kw)}\\b').hasMatch(lower)) {
        return true;
      }
    }
    return false;
  }

  double _readNum(Map<String, dynamic> map, String key) {
    final val = map[key];
    if (val is num) return val.toDouble();
    if (val is String) return double.tryParse(val) ?? 0.0;
    return 0.0;
  }

  bool _inferVegFromTags(Map<String, dynamic> product) {
    final analysisTags = (product['ingredients_analysis_tags'] as List<dynamic>?)
            ?.map((e) => e.toString().toLowerCase())
            .toList() ??
        [];
    if (analysisTags.contains('en:non-vegetarian')) return false;
    if (analysisTags.contains('en:vegetarian') ||
        analysisTags.contains('en:vegan')) {
      return true;
    }

    final nameAndCats =
        '${product['product_name'] ?? ''} ${product['categories'] ?? ''}'
            .toLowerCase();
    const nonVegWords = ['chicken', 'mutton', 'fish', 'prawn', 'egg', 'meat'];
    return !nonVegWords.any((w) => nameAndCats.contains(w));
  }

  double _extractServingGrams(Map<String, dynamic> product) {
    final servingQty = _readNum(product, 'serving_quantity');
    if (servingQty > 0 && servingQty <= 1000) return servingQty;

    final servingStr = (product['serving_size'] ?? '').toString();
    final match = RegExp(r'(\d+(?:\.\d+)?)\s*(?:g|ml)', caseSensitive: false)
        .firstMatch(servingStr);
    if (match != null) {
      final parsed = double.tryParse(match.group(1) ?? '');
      if (parsed != null && parsed > 0 && parsed <= 1000) return parsed;
    }
    return 100.0;
  }

  MealEntry? _parseOffProduct(
    Map<String, dynamic> product,
    String sourceLabel,
  ) {
    final nutriments = product['nutriments'] as Map<String, dynamic>?;
    if (nutriments == null) return null;

    double kcal100 = _readNum(nutriments, 'energy-kcal_100g');
    if (kcal100 == 0) {
      kcal100 = _readNum(nutriments, 'energy-kcal');
    }
    if (kcal100 == 0) {
      final kj100 = _readNum(nutriments, 'energy-kj_100g') > 0
          ? _readNum(nutriments, 'energy-kj_100g')
          : _readNum(nutriments, 'energy_100g');
      if (kj100 > 0) {
        kcal100 = kj100 / 4.184;
      }
    }

    final protein100 = _readNum(nutriments, 'proteins_100g');
    final carbs100 = _readNum(nutriments, 'carbohydrates_100g');
    final fat100 = _readNum(nutriments, 'fat_100g');

    if (kcal100 == 0 && protein100 == 0 && carbs100 == 0 && fat100 == 0) {
      return null;
    }

    final servingGrams = _extractServingGrams(product);
    final factor = servingGrams / 100.0;
    final name = (product['product_name'] ??
            product['generic_name'] ??
            'Packaged Food')
        .toString()
        .trim();

    return MealEntry(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: name.isEmpty ? 'Packaged Food' : name,
      dataSource: sourceLabel,
      weightGrams: servingGrams,
      calories: kcal100 * factor,
      protein: protein100 * factor,
      carbs: carbs100 * factor,
      fat: fat100 * factor,
      timestamp: DateTime.now(),
      isVeg: _inferVegFromTags(product),
    );
  }

  Future<MealEntry?> _searchOpenFoodFactsByName(String productName) async {
    final clean = productName.trim();
    if (clean.isEmpty) return null;

    final uri = Uri.https(
      'world.openfoodfacts.org',
      '/cgi/search.pl',
      {
        'search_terms': clean,
        'search_simple': '1',
        'action': 'process',
        'json': '1',
        'page_size': '3',
      },
    );

    try {
      final response = await http.get(
        uri,
        headers: {'User-Agent': 'CalorieTrackerApp/1.0 (Flutter)'},
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final products = (data['products'] as List<dynamic>?) ?? [];
        for (final p in products) {
          final parsed = _parseOffProduct(
            p as Map<String, dynamic>,
            'Open Food Facts (Matched)',
          );
          if (parsed != null) return parsed;
        }
      }
    } catch (_) {
      // Continue to next fallback stage
    }
    return null;
  }

  /// Stages 1–4 Barcode Lookup:
  /// 1. Open Food Facts India + Global (with kJ->kcal & serving size extraction)
  /// 2. Non-food database check (Open Beauty Facts / Open Products Facts)
  /// 3. UPCitemdb product lookup
  /// 4. Open Food Facts name search fallback
  Future<BarcodeLookupOutcome> lookupBarcodeWithEdibilityCheck(
    String barcode,
  ) async {
    final cleanBarcode = barcode.trim();
    if (cleanBarcode.isEmpty) {
      throw Exception('Scanned barcode was empty.');
    }

    String? discoveredProductName;

    // Stage 1: Open Food Facts India & Global
    for (final host in ['in.openfoodfacts.org', 'world.openfoodfacts.org']) {
      final offUri = Uri.parse('https://$host/api/v2/product/$cleanBarcode.json');
      try {
        final response = await http.get(
          offUri,
          headers: {'User-Agent': 'CalorieTrackerApp/1.0 (Flutter)'},
        ).timeout(_timeout);

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          if (data['status'] == 1 && data['product'] != null) {
            final product = data['product'] as Map<String, dynamic>;
            final name = (product['product_name'] ??
                    product['generic_name'] ??
                    '')
                .toString()
                .trim();
            final categories = (product['categories'] ?? '').toString();

            if (_matchesNonFoodKeyword('$name $categories')) {
              return BarcodeLookupOutcome(
                type: BarcodeOutcomeType.notEdible,
                detectedName: name.isEmpty ? 'Non-Food Item' : name,
                reason:
                    'Identified as a non-food item ($categories). Macro logging is disabled.',
              );
            }

            if (name.isNotEmpty) {
              discoveredProductName = name;
            }

            final parsedEntry = _parseOffProduct(product, 'Open Food Facts');
            if (parsedEntry != null) {
              return BarcodeLookupOutcome(
                type: BarcodeOutcomeType.foundEdible,
                mealEntry: parsedEntry,
              );
            }
          }
        }
      } catch (_) {
        // Try next source
      }
    }

    // Stage 2: Non-food registries (Open Beauty Facts / Open Products Facts)
    for (final domain in [
      'world.openbeautyfacts.org',
      'world.openproductsfacts.org',
    ]) {
      final nonFoodUri =
          Uri.parse('https://$domain/api/v2/product/$cleanBarcode.json');
      try {
        final response = await http.get(
          nonFoodUri,
          headers: {'User-Agent': 'CalorieTrackerApp/1.0 (Flutter)'},
        ).timeout(const Duration(seconds: 7));

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body) as Map<String, dynamic>;
          if (data['status'] == 1 && data['product'] != null) {
            final product = data['product'] as Map<String, dynamic>;
            final name = (product['product_name'] ?? 'Non-Food Product')
                .toString()
                .trim();
            return BarcodeLookupOutcome(
              type: BarcodeOutcomeType.notEdible,
              detectedName: name.isEmpty ? 'Non-Food Product' : name,
              reason:
                  'Listed in a non-food product registry. Macro tracking is only allowed for edible items.',
            );
          }
        }
      } catch (_) {
        // Ignore and continue
      }
    }

    // Stage 3: UPCitemdb trial lookup
    try {
      final upcUri = Uri.parse(
        'https://api.upcitemdb.com/prod/trial/lookup?upc=$cleanBarcode',
      );
      final upcRes = await http.get(upcUri).timeout(const Duration(seconds: 8));
      if (upcRes.statusCode == 200) {
        final upcJson = jsonDecode(upcRes.body) as Map<String, dynamic>;
        final items = (upcJson['items'] as List<dynamic>?) ?? [];
        if (items.isNotEmpty) {
          final item = items.first as Map<String, dynamic>;
          final title = (item['title'] ?? '').toString().trim();
          final category = (item['category'] ?? '').toString().trim();
          final combined = '$title $category';

          if (_matchesNonFoodKeyword(combined)) {
            return BarcodeLookupOutcome(
              type: BarcodeOutcomeType.notEdible,
              detectedName: title.isEmpty ? 'Non-Food Product' : title,
              reason:
                  'Identified as non-edible ($category). Macro logging is disabled.',
            );
          }

          if (title.isNotEmpty) {
            discoveredProductName = title;
          }
        }
      }
    } catch (_) {
      // Continue
    }

    // Stage 4: If product name was discovered, search OFF by product name
    if (discoveredProductName != null && discoveredProductName.isNotEmpty) {
      final nameMatch = await _searchOpenFoodFactsByName(discoveredProductName);
      if (nameMatch != null) {
        return BarcodeLookupOutcome(
          type: BarcodeOutcomeType.foundEdible,
          mealEntry: nameMatch,
        );
      }
    }

    return BarcodeLookupOutcome(
      type: BarcodeOutcomeType.notFound,
      detectedName: discoveredProductName,
      reason: discoveredProductName != null
          ? 'Found "$discoveredProductName", but exact nutrition facts were not indexed.'
          : 'Barcode not found in online databases.',
    );
  }

  Future<MealEntry?> lookupUsdaFood(String query, double weightGrams) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return null;

    final uri = Uri.https(
      'api.nal.usda.gov',
      '/fdc/v1/foods/search',
      {
        'api_key': _usdaApiKey,
        'query': cleanQuery,
        'pageSize': '3',
        'dataType': 'Foundation,SR Legacy,Survey (FNDDS)',
      },
    );

    final response = await http.get(uri).timeout(_timeout);
    if (response.statusCode != 200) {
      throw Exception('USDA FoodData API error (${response.statusCode}).');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final foods = (data['foods'] as List<dynamic>?) ?? [];
    if (foods.isEmpty) return null;

    final bestMatch = foods.first as Map<String, dynamic>;
    final fdcId = bestMatch['fdcId']?.toString() ?? 'N/A';
    final description =
        (bestMatch['description'] ?? cleanQuery).toString().trim();
    final nutrients = (bestMatch['foodNutrients'] as List<dynamic>?) ?? [];

    double kcal100 = 0;
    double protein100 = 0;
    double carbs100 = 0;
    double fat100 = 0;

    for (final n in nutrients) {
      final map = n as Map<String, dynamic>;
      final nutrientId = map['nutrientId'];
      final number = map['nutrientNumber']?.toString() ?? '';
      final name = (map['nutrientName'] ?? '').toString().toLowerCase();
      final value = (map['value'] as num?)?.toDouble() ?? 0.0;

      if (nutrientId == 1008 || number == '208' || name == 'energy') {
        if ((map['unitName'] ?? '').toString().toUpperCase() == 'KCAL') {
          kcal100 = value;
        }
      } else if (nutrientId == 1003 || number == '203') {
        protein100 = value;
      } else if (nutrientId == 1005 || number == '205') {
        carbs100 = value;
      } else if (nutrientId == 1004 || number == '204') {
        fat100 = value;
      }
    }

    final factor = weightGrams / 100.0;
    final lowerDesc = description.toLowerCase();
    const nonVegWords = [
      'chicken',
      'beef',
      'pork',
      'fish',
      'salmon',
      'tuna',
      'egg',
      'turkey',
      'lamb',
      'shrimp',
    ];
    final isVeg = !nonVegWords.any((w) => lowerDesc.contains(w));

    return MealEntry(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: description,
      dataSource: 'USDA FoodData (ID: $fdcId)',
      weightGrams: weightGrams,
      calories: kcal100 * factor,
      protein: protein100 * factor,
      carbs: carbs100 * factor,
      fat: fat100 * factor,
      timestamp: DateTime.now(),
      isVeg: isVeg,
    );
  }
}