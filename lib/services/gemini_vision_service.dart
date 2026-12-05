import 'dart:async' as dart_async;
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import '../models/meal_entry.dart';
import 'ifct_nutrition_service.dart';
import 'nutrition_api_service.dart';

typedef JsonMap = Map<String, dynamic>;

enum PlateType { veg, nonVeg, mix }

extension PlateTypeLabel on PlateType {
  String get displayLabel {
    switch (this) {
      case PlateType.veg:
        return 'Veg';
      case PlateType.nonVeg:
        return 'Non-Veg';
      case PlateType.mix:
        return 'Mix';
    }
  }
}

class EdibilityVerdict {
  final bool isEdible;
  final String normalizedName;
  final String reason;

  const EdibilityVerdict({
    required this.isEdible,
    required this.normalizedName,
    required this.reason,
  });
}

class GeminiVisionService {
  GeminiVisionService();

  static const String _baseUrl =
      'https://generativelanguage.googleapis.com/v1beta';

  static String? _cachedWorkingModel;
  static const Duration _requestTimeout = Duration(seconds: 28);

  final NutritionApiService _nutritionService = NutritionApiService();
  final IfctNutritionService _ifctService = IfctNutritionService();

  String get _apiKey => dotenv.env['GEMINI_API_KEY']?.trim() ?? '';

  dart_async.Future<List<String>> _getCandidateModels() async {
    const fallbackModels = [
      'gemini-3.5-flash',
      'gemini-3.5-flash-lite',
      'gemini-2.5-flash',
      'gemini-2.5-flash-lite',
    ];

    if (_cachedWorkingModel != null) {
      return [
        _cachedWorkingModel!,
        ...fallbackModels.where((m) => m != _cachedWorkingModel),
      ];
    }

    try {
      final listUri = Uri.parse('$_baseUrl/models?key=$_apiKey');
      final response =
          await http.get(listUri).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final models = (data['models'] as List<dynamic>?) ?? [];
        final availableFlash = <String>[];

        for (final m in models) {
          final map = m as Map<String, dynamic>;
          final rawName = (map['name'] ?? '').toString();
          final methods = (map['supportedGenerationMethods'] as List<dynamic>?)
                  ?.map((e) => e.toString())
                  .toList() ??
              [];

          if (methods.contains('generateContent') &&
              rawName.contains('gemini') &&
              rawName.contains('flash') &&
              !rawName.contains('2.0') &&
              !rawName.contains('1.') &&
              !rawName.contains('thinking') &&
              !rawName.contains('image') &&
              !rawName.contains('audio') &&
              !rawName.contains('tts') &&
              !rawName.contains('live')) {
            availableFlash.add(rawName.replaceFirst('models/', ''));
          }
        }

        if (availableFlash.isNotEmpty) {
          availableFlash.sort((a, b) => b.compareTo(a));
          return [
            ...availableFlash,
            ...fallbackModels.where((m) => !availableFlash.contains(m)),
          ];
        }
      }
    } catch (e) {
      debugPrint('Gemini model discovery skipped: $e');
    }

    return fallbackModels;
  }

  dart_async.Future<JsonMap> _postGenerateContent({
    required Map<String, dynamic> requestBody,
    bool enableGoogleSearch = false,
  }) async {
    if (_apiKey.isEmpty) {
      throw Exception('GEMINI_API_KEY is missing in your .env file.');
    }

    final candidates = await _getCandidateModels();
    String lastError = 'No Gemini Flash models responded.';

    for (final model in candidates) {
      final uri =
          Uri.parse('$_baseUrl/models/$model:generateContent?key=$_apiKey');

      final bodyToSend = Map<String, dynamic>.from(requestBody);
      if (enableGoogleSearch) {
        bodyToSend['tools'] = [
          {'google_search': {}}
        ];
      }

      try {
        final response = await http
            .post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(bodyToSend),
            )
            .timeout(_requestTimeout);

        if (response.statusCode == 200) {
          _cachedWorkingModel = model;
          return jsonDecode(response.body) as Map<String, dynamic>;
        }

        if (enableGoogleSearch && response.statusCode != 404) {
          final retryResponse = await http
              .post(
                uri,
                headers: {'Content-Type': 'application/json'},
                body: jsonEncode(requestBody),
              )
              .timeout(_requestTimeout);
          if (retryResponse.statusCode == 200) {
            _cachedWorkingModel = model;
            return jsonDecode(retryResponse.body) as Map<String, dynamic>;
          }
        }

        final errorJson = jsonDecode(response.body);
        final msg = errorJson['error']?['message']?.toString() ?? response.body;
        lastError = '$model (${response.statusCode}): $msg';

        if (response.statusCode == 400 &&
            msg.toLowerCase().contains('api key')) {
          throw Exception('Invalid GEMINI_API_KEY. Check your .env file.');
        }
      } on dart_async.TimeoutException {
        lastError = '$model timed out after ${_requestTimeout.inSeconds}s.';
      } catch (e) {
        if (e.toString().contains('Invalid GEMINI_API_KEY')) rethrow;
        lastError = '$model error: $e';
      }
    }

    throw Exception('Gemini API failed across available models. $lastError');
  }

  String _extractRawText(Map<String, dynamic> data) {
    final candidates = data['candidates'] as List<dynamic>?;
    if (candidates == null || candidates.isEmpty) {
      throw Exception('Gemini returned no response candidates.');
    }

    final parts = candidates[0]['content']?['parts'] as List<dynamic>?;
    if (parts == null || parts.isEmpty) {
      throw Exception('Gemini returned an empty response.');
    }

    final buffer = StringBuffer();
    for (final p in parts) {
      final text = (p as Map<String, dynamic>)['text'];
      if (text != null) buffer.write(text.toString());
    }
    return buffer.toString();
  }

  Map<String, dynamic> _extractJsonObject(String rawText) {
    final cleaned =
        rawText.replaceAll('```json', '').replaceAll('```', '').trim();
    final start = cleaned.indexOf('{');
    final end = cleaned.lastIndexOf('}');
    if (start == -1 || end == -1 || end <= start) {
      throw Exception('Unexpected AI response format.');
    }
    return jsonDecode(cleaned.substring(start, end + 1)) as Map<String, dynamic>;
  }

  /// Searches nutrition via Google Search grounding + Gemini when a food item
  /// is not found in offline IFCT 2017 or USDA datasets.
  dart_async.Future<MealEntry?> lookupGoogleFoodNutrition(
    String query, {
    double weightGrams = 100.0,
    double? count,
  }) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return null;

    final isCountHint = IfctFoodItem.inferCountBased(cleanQuery);
    final prompt = '''
Look up accurate nutritional information for this food item: "$cleanQuery".
Use Google Search to verify Indian or packaged food nutrition values.
Return ONLY valid JSON with no markdown:
{
  "found": true,
  "is_edible": true,
  "name": "Standardized Food Name",
  "is_veg": true,
  "is_count_based": $isCountHint,
  "unit_label": "${isCountHint ? IfctFoodItem.inferUnitLabel(cleanQuery) : 'g'}",
  "unit_weight_grams": ${isCountHint ? IfctFoodItem.inferUnitWeight(cleanQuery) : 100},
  "kcal_per_100g": 0.0,
  "protein_per_100g": 0.0,
  "carbs_per_100g": 0.0,
  "fat_per_100g": 0.0
}
Rules:
- Treat Indian flatbreads (roti, chapati, phulka, paratha, naan, puri, bhatura), idli, dosa, vada, samosa, and whole/boiled eggs as "is_count_based": true with accurate single-piece "unit_weight_grams".
- Set "is_veg": true for vegetarian foods (including dairy/paneer), and false for eggs, meat, fish, or poultry.
- If the query is non-food or unrecognizable, set "found": false and "is_edible": false.
''';

    final responseJson = await _postGenerateContent(
      enableGoogleSearch: true,
      requestBody: {
        'contents': [
          {
            'parts': [
              {'text': prompt}
            ]
          }
        ],
        'generationConfig': {'temperature': 0.1}
      },
    );

    final parsed = _extractJsonObject(_extractRawText(responseJson));
    if (parsed['found'] != true || parsed['is_edible'] != true) {
      return null;
    }

    final name = (parsed['name'] ?? cleanQuery).toString().trim();
    final isVeg = parsed['is_veg'] != false;
    final isCountBased = parsed['is_count_based'] == true;
    final unitLabel = (parsed['unit_label'] ?? 'pc').toString().trim();
    final unitWeight =
        (parsed['unit_weight_grams'] as num?)?.toDouble() ?? 35.0;

    final kcal100 = (parsed['kcal_per_100g'] as num?)?.toDouble() ?? 0.0;
    final pro100 = (parsed['protein_per_100g'] as num?)?.toDouble() ?? 0.0;
    final carbs100 = (parsed['carbs_per_100g'] as num?)?.toDouble() ?? 0.0;
    final fat100 = (parsed['fat_per_100g'] as num?)?.toDouble() ?? 0.0;

    if (isCountBased) {
      final effectiveCount = (count != null && count > 0) ? count : 1.0;
      final totalGrams = effectiveCount * (unitWeight > 0 ? unitWeight : 35.0);
      final factor = totalGrams / 100.0;
      return MealEntry(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: name,
        dataSource: 'Google Search Nutrition',
        weightGrams: totalGrams,
        calories: kcal100 * factor,
        protein: pro100 * factor,
        carbs: carbs100 * factor,
        fat: fat100 * factor,
        timestamp: DateTime.now(),
        isVeg: isVeg,
        isCountBased: true,
        itemCount: effectiveCount,
        unitLabel: unitLabel.isEmpty ? 'pc' : unitLabel,
      );
    }

    final grams = weightGrams > 0 ? weightGrams : 100.0;
    final factor = grams / 100.0;
    return MealEntry(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: name,
      dataSource: 'Google Search Nutrition',
      weightGrams: grams,
      calories: kcal100 * factor,
      protein: pro100 * factor,
      carbs: carbs100 * factor,
      fat: fat100 * factor,
      timestamp: DateTime.now(),
      isVeg: isVeg,
      isCountBased: false,
      itemCount: 1.0,
      unitLabel: 'g',
    );
  }

  /// Resolves an unindexed barcode (such as Indian 890... EAN barcodes) using
  /// Google Search grounding to retrieve product identity, edibility, and macros.
  dart_async.Future<MealEntry?> lookupBarcodeWithGoogleSearch({
    required String barcode,
    String? knownProductName,
  }) async {
    final hint = (knownProductName != null && knownProductName.trim().isNotEmpty)
        ? 'Product name hint: "${knownProductName.trim()}".'
        : '';

    final prompt = '''
Search Google for retail product barcode "$barcode". $hint
Verify whether this barcode belongs to an edible food/beverage/supplement or a non-edible product.
Return ONLY valid JSON:
{
  "found": true,
  "is_edible": true,
  "product_name": "Brand + Product Name",
  "is_veg": true,
  "serving_weight_grams": 100.0,
  "calories_per_serving": 0.0,
  "protein_per_serving": 0.0,
  "carbs_per_serving": 0.0,
  "fat_per_serving": 0.0,
  "reason": "Brief explanation if non-edible"
}
Rules:
- If the barcode belongs to cosmetics, electronics, batteries, medicine, stationery, or household goods, set "found": true and "is_edible": false.
- If found and edible, extract accurate nutrition facts for one standard serving or pack size in grams.
- If the barcode cannot be verified on Google Search, set "found": false.
''';

    final responseJson = await _postGenerateContent(
      enableGoogleSearch: true,
      requestBody: {
        'contents': [
          {
            'parts': [
              {'text': prompt}
            ]
          }
        ],
        'generationConfig': {'temperature': 0.1}
      },
    );

    final parsed = _extractJsonObject(_extractRawText(responseJson));
    if (parsed['found'] != true) {
      return null;
    }

    if (parsed['is_edible'] != true) {
      throw NonEdibleBarcodeException(
        productName: (parsed['product_name'] ?? 'Non-Food Item').toString(),
        reason: (parsed['reason'] ??
                'This barcode belongs to a non-edible product.')
            .toString(),
      );
    }

    final productName =
        (parsed['product_name'] ?? knownProductName ?? 'Product ($barcode)')
            .toString()
            .trim();
    final isVeg = parsed['is_veg'] != false;
    final grams =
        (parsed['serving_weight_grams'] as num?)?.toDouble() ?? 100.0;
    final kcal = (parsed['calories_per_serving'] as num?)?.toDouble() ?? 0.0;
    final pro = (parsed['protein_per_serving'] as num?)?.toDouble() ?? 0.0;
    final carbs = (parsed['carbs_per_serving'] as num?)?.toDouble() ?? 0.0;
    final fat = (parsed['fat_per_serving'] as num?)?.toDouble() ?? 0.0;

    if (kcal == 0 && pro == 0 && carbs == 0 && fat == 0) {
      return null;
    }

    return MealEntry(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: productName,
      dataSource: 'Google Barcode Grounding ($barcode)',
      weightGrams: grams > 0 ? grams : 100.0,
      calories: kcal,
      protein: pro,
      carbs: carbs,
      fat: fat,
      timestamp: DateTime.now(),
      isVeg: isVeg,
    );
  }

  dart_async.Future<EdibilityVerdict> classifyProductEdibility({
    required String productName,
    String categoryHint = '',
  }) async {
    final prompt = '''
Determine whether the following retail product is an EDIBLE food, beverage, or ingestible nutritional supplement for humans:
Product Name: "$productName"
Category Hint: "$categoryHint"

Respond ONLY with valid JSON:
{
  "is_edible": true,
  "normalized_name": "Clean Product Name",
  "reason": "One concise sentence explaining why it is edible or non-edible."
}
''';

    final responseJson = await _postGenerateContent(
      requestBody: {
        'contents': [
          {
            'parts': [
              {'text': prompt}
            ]
          }
        ],
        'generationConfig': {'temperature': 0.0}
      },
    );

    final parsed = _extractJsonObject(_extractRawText(responseJson));
    return EdibilityVerdict(
      isEdible: parsed['is_edible'] == true,
      normalizedName: (parsed['normalized_name'] ?? productName).toString(),
      reason: (parsed['reason'] ?? 'Product classification completed.')
          .toString(),
    );
  }

  dart_async.Future<MealEntry?> analyzeNutritionLabel({
    required Uint8List imageBytes,
    required String mimeType,
    String? fallbackProductName,
  }) async {
    final base64Image = base64Encode(imageBytes);
    final hintText =
        (fallbackProductName != null && fallbackProductName.trim().isNotEmpty)
            ? 'The user entered product name: "${fallbackProductName.trim()}".'
            : '';

    const prompt = '''
Inspect this image of a packaged food or supplement Nutrition Facts / Nutritional Information label.
1. Extract the exact product name (if visible) and the serving size in grams or ml.
2. Read the exact Calories (kcal), Protein (g), Total Carbohydrates (g), and Total Fat (g) per serving (or per 100g if serving size is not listed).
3. Determine if the product is vegetarian ("is_veg": true) or non-vegetarian ("is_veg": false, e.g. contains egg, fish oil, chicken, meat, gelatin).
4. Respond ONLY with valid JSON:
{
  "is_nutrition_label": true,
  "is_edible": true,
  "is_veg": true,
  "product_name": "Product Name",
  "serving_grams": 30.0,
  "calories": 120.0,
  "protein": 24.0,
  "carbs": 3.0,
  "fat": 1.5
}
If the image is NOT a nutrition label or is non-food, return {"is_nutrition_label": false, "is_edible": false}.
''';

    final responseJson = await _postGenerateContent(
      requestBody: {
        'contents': [
          {
            'parts': [
              {'text': '$prompt\n$hintText'},
              {
                'inline_data': {
                  'mime_type': mimeType,
                  'data': base64Image,
                }
              }
            ]
          }
        ],
        'generationConfig': {'temperature': 0.1}
      },
    );

    final parsed = _extractJsonObject(_extractRawText(responseJson));
    if (parsed['is_nutrition_label'] != true || parsed['is_edible'] != true) {
      return null;
    }

    final rawName = (parsed['product_name'] ?? '').toString().trim();
    final finalName = rawName.isNotEmpty
        ? rawName
        : ((fallbackProductName != null &&
                fallbackProductName.trim().isNotEmpty)
            ? fallbackProductName.trim()
            : 'Packaged Food (Label Scan)');

    final grams = (parsed['serving_grams'] as num?)?.toDouble() ?? 100.0;
    final kcal = (parsed['calories'] as num?)?.toDouble() ?? 0.0;
    final pro = (parsed['protein'] as num?)?.toDouble() ?? 0.0;
    final carbs = (parsed['carbs'] as num?)?.toDouble() ?? 0.0;
    final fat = (parsed['fat'] as num?)?.toDouble() ?? 0.0;
    final isVeg = parsed['is_veg'] != false;

    return MealEntry(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: finalName,
      dataSource: 'Nutrition Facts Label OCR',
      weightGrams: grams > 0 ? grams : 100.0,
      calories: kcal,
      protein: pro,
      carbs: carbs,
      fat: fat,
      timestamp: DateTime.now(),
      isVeg: isVeg,
    );
  }

  /// Identifies meal items with precision portion-weight heuristics and
  /// count-based detection for Indian breads (roti, chapati, paratha, idli, etc.).
  dart_async.Future<List<MealEntry>> analyzeFoodImage({
    required Uint8List imageBytes,
    required String mimeType,
    required PlateType plateType,
  }) async {
    final base64Image = base64Encode(imageBytes);

    final String plateInstruction;
    switch (plateType) {
      case PlateType.veg:
        plateInstruction =
            'PLATE CONSTRAINT: The user explicitly selected VEG ONLY. Identify curries/gravies as vegetarian dishes (e.g., Paneer Masala, Soya Chaap, Dal Tadka, Chole, Rajma, Mix Veg) and NEVER output meat, chicken, fish, or egg.';
        break;
      case PlateType.nonVeg:
        plateInstruction =
            'PLATE CONSTRAINT: The user explicitly selected NON-VEG. Accurately identify meat, poultry, fish, or egg dishes alongside accompanying rice/roti.';
        break;
      case PlateType.mix:
        plateInstruction =
            'PLATE CONSTRAINT: The user selected MIX (both veg and non-veg items may be present).';
        break;
    }

    final prompt = '''
Analyze this image carefully for calorie and macro tracking.
$plateInstruction

CASE A — NUTRITION FACTS LABEL:
If this image clearly shows a packaged food "Nutrition Facts" or "Nutritional Information" table, extract the exact printed numbers and return:
{
  "mode": "nutrition_label",
  "is_edible": true,
  "items": [
    {
      "name": "Product Name",
      "is_veg": true,
      "is_count_based": false,
      "item_count": 1,
      "unit_label": "g",
      "estimated_grams": 30,
      "calories": 120,
      "protein": 24,
      "carbs": 3,
      "fat": 1.5
    }
  ]
}

CASE B — PREPARED MEAL / FOOD PHOTO:
Estimate weights precisely using standard Indian plate & utensil visual references:
- Standard full steel/ceramic dinner plate = 26–28 cm diameter.
- Standard Indian katori (small steel bowl) = 120–150 g cooked dal, sabzi, curry, or curd.
- 1 Whole wheat roti / chapati = ~35 g each (count exact visible pieces!).
- 1 Phulka = ~30 g each; 1 Stuffed paratha = ~110 g each; 1 Idli = ~45 g each; 1 Whole boiled egg = ~50 g each.
- 1 medium serving of cooked rice on a plate = 150–200 g.

Return ONLY valid JSON:
{
  "mode": "food_photo",
  "is_edible": true,
  "items": [
    {
      "name": "Whole Wheat Roti",
      "ifct_query": "roti",
      "usda_query": "whole wheat flatbread",
      "is_veg": true,
      "is_count_based": true,
      "item_count": 2,
      "unit_label": "roti",
      "estimated_grams": 70,
      "calories": 208,
      "protein": 6.8,
      "carbs": 39.2,
      "fat": 2.6
    }
  ]
}
Rules:
- Treat roti, chapati, phulka, paratha, naan, puri, idli, dosa, vada, samosa, and boiled eggs as "is_count_based": true with exact "item_count" and "estimated_grams" = item_count * single_piece_grams.
- Set "is_veg" accurately for each item (false if egg, chicken, mutton, fish, or prawns).
- If the image contains NO edible food (e.g., battery, phone, electronics, person, wall, cosmetics), return {"mode": "non_food", "is_edible": false, "items": []}.
''';

    final responseJson = await _postGenerateContent(
      requestBody: {
        'contents': [
          {
            'parts': [
              {'text': prompt},
              {
                'inline_data': {
                  'mime_type': mimeType,
                  'data': base64Image,
                }
              }
            ]
          }
        ],
        'generationConfig': {'temperature': 0.15}
      },
    );

    final parsed = _extractJsonObject(_extractRawText(responseJson));
    if (parsed['is_edible'] == false) {
      return [];
    }

    final mode = (parsed['mode'] ?? 'food_photo').toString();
    final rawItems = (parsed['items'] as List<dynamic>?) ?? [];
    final List<MealEntry> results = [];

    for (final raw in rawItems) {
      final item = raw as Map<String, dynamic>;
      final displayName = (item['name'] ?? 'Food Item').toString().trim();
      final ifctQuery = (item['ifct_query'] ?? displayName).toString().trim();
      final usdaQuery = (item['usda_query'] ?? displayName).toString().trim();

      final isVeg =
          plateType == PlateType.veg ? true : (item['is_veg'] != false);
      final isCountBased = item['is_count_based'] == true ||
          IfctFoodItem.inferCountBased(displayName);
      final itemCount = (item['item_count'] as num?)?.toDouble() ?? 1.0;
      final unitLabel = (item['unit_label'] ?? '').toString().trim().isNotEmpty
          ? item['unit_label'].toString().trim()
          : (isCountBased ? IfctFoodItem.inferUnitLabel(displayName) : 'g');

      final grams = (item['estimated_grams'] as num?)?.toDouble() ??
          (isCountBased
              ? itemCount * IfctFoodItem.inferUnitWeight(displayName)
              : 100.0);

      final fallbackKcal = (item['calories'] as num?)?.toDouble() ?? 0.0;
      final fallbackPro = (item['protein'] as num?)?.toDouble() ?? 0.0;
      final fallbackCarbs = (item['carbs'] as num?)?.toDouble() ?? 0.0;
      final fallbackFat = (item['fat'] as num?)?.toDouble() ?? 0.0;

      if (mode == 'nutrition_label') {
        results.add(
          MealEntry(
            id: '${DateTime.now().microsecondsSinceEpoch}_${results.length}',
            name: displayName,
            dataSource: 'Nutrition Facts Label OCR',
            weightGrams: grams,
            calories: fallbackKcal,
            protein: fallbackPro,
            carbs: fallbackCarbs,
            fat: fallbackFat,
            timestamp: DateTime.now(),
            isVeg: isVeg,
            isCountBased: isCountBased,
            itemCount: itemCount,
            unitLabel: unitLabel,
          ),
        );
        continue;
      }

      // Tier 1: Offline ICMR-NIN IFCT 2017 & Indian Cuisine grounding
      MealEntry? groundedMatch = await _ifctService.lookupIfctFood(
        ifctQuery,
        grams,
        strictVegOnly: plateType == PlateType.veg,
        itemCount: isCountBased ? itemCount : null,
      );

      // Tier 2: USDA FoodData Central grounding
      if (groundedMatch == null) {
        try {
          groundedMatch = await _nutritionService.lookupUsdaFood(
            usdaQuery,
            grams,
          );
        } catch (_) {
          // Fall back to Gemini estimate if USDA lookup fails
        }
      }

      if (groundedMatch != null) {
        results.add(
          groundedMatch.copyWith(
            id: '${DateTime.now().microsecondsSinceEpoch}_${results.length}',
            name: displayName,
            isVeg: isVeg,
            isCountBased: isCountBased,
            itemCount: itemCount,
            unitLabel: unitLabel,
          ),
        );
      } else {
        results.add(
          MealEntry(
            id: '${DateTime.now().microsecondsSinceEpoch}_${results.length}',
            name: displayName,
            dataSource: 'Gemini Vision Estimate',
            weightGrams: grams,
            calories: fallbackKcal,
            protein: fallbackPro,
            carbs: fallbackCarbs,
            fat: fallbackFat,
            timestamp: DateTime.now(),
            isVeg: isVeg,
            isCountBased: isCountBased,
            itemCount: itemCount,
            unitLabel: unitLabel,
          ),
        );
      }
    }

    return results;
  }
}

class NonEdibleBarcodeException implements Exception {
  final String productName;
  final String reason;

  const NonEdibleBarcodeException({
    required this.productName,
    required this.reason,
  });
}