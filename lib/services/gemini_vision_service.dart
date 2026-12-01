import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import '../models/meal_entry.dart';
import 'ifct_nutrition_service.dart';
import 'nutrition_api_service.dart';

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

  String get promptInstruction {
    switch (this) {
      case PlateType.veg:
        return '''
DIETARY CONSTRAINT — STRICTLY VEGETARIAN (VEG):
The user explicitly marked this entire plate as 100% VEGETARIAN.
- NEVER classify any item as chicken, mutton, lamb, beef, pork, fish, prawns, seafood, or egg.
- Visually similar dishes (such as tikka, gravy curry, biryani, kebab, kofta, patty, or nuggets) MUST be identified as vegetarian dishes (for example: "Paneer Tikka", "Soya Chaap Curry", "Mushroom Masala", "Veg Biryani", "Aloo Tikki") and paired with vegetarian search queries.
''';
      case PlateType.nonVeg:
        return '''
DIETARY CONSTRAINT — NON-VEGETARIAN (NON-VEG):
The user explicitly marked this plate as NON-VEGETARIAN.
- Protein curries, kebabs, tikkas, or fried pieces on this plate likely contain meat, poultry, fish, or eggs. Identify them accurately (for example: "Chicken Curry", "Chicken Tikka", "Boiled Egg Whites", "Fish Fry") rather than defaulting ambiguous pieces to paneer or tofu.
''';
      case PlateType.mix:
        return '''
DIETARY CONSTRAINT — MIXED PLATE (VEG + NON-VEG):
The user marked this plate as MIXED (containing both vegetarian and non-vegetarian items).
- Carefully inspect texture, bone/muscle fibers, and garnish to distinguish vegetarian sides (such as dal, rice, roti, paneer, salad) from non-vegetarian mains (such as chicken, egg, fish, or mutton).
''';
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
  final IfctNutritionService _ifctService = IfctNutritionService();
  final NutritionApiService _nutritionService = NutritionApiService();

  static const String _apiHost = 'generativelanguage.googleapis.com';

  static const List<String> _nonFoodKeywords = [
    'battery',
    'batteries',
    'alkaline',
    'lithium',
    'aaa cell',
    'aa cell',
    'charger',
    'cable',
    'earphone',
    'headphone',
    'electronics',
    'shampoo',
    'conditioner',
    'soap',
    'body wash',
    'face wash',
    'toothpaste',
    'toothbrush',
    'detergent',
    'bleach',
    'cleaner',
    'deodorant',
    'perfume',
    'lotion',
    'moisturizer',
    'sunscreen',
    'cosmetic',
    'stationery',
    'notebook',
    'ballpoint',
    'pencil',
    'marker',
    'eraser',
    'adhesive',
    'glue',
    'hardware',
    'screwdriver',
    'light bulb',
  ];

  Uri _buildGeminiUri(String path, String apiKey) {
    return Uri.parse('https' '://$_apiHost$path?key=$apiKey');
  }

  /// Reads the exact printed Nutrition Facts / Nutritional Information table
  /// from a package photo without overriding values with generic database data.
  Future<MealEntry?> analyzeNutritionLabel({
    required Uint8List imageBytes,
    required String mimeType,
    String? fallbackProductName,
  }) async {
    final apiKey = dotenv.env['GEMINI_API_KEY'] ?? '';
    if (apiKey.isEmpty) {
      throw Exception('GEMINI_API_KEY is missing in .env');
    }

    const prompt = '''
You are a high-precision Nutrition Facts label OCR reader. Examine this image for a printed Nutrition Facts / Nutritional Information table on a food or supplement package.

STRICT EXTRACTION RULES:
1. Transcribe the EXACT printed numbers from the label—do NOT estimate or substitute generic database values.
2. Column selection:
   - If the label has a "Per Serve" / "Per Serving" / "Per Pack" / "Per Bar" / "Per Scoop" column AND lists the serving weight in grams (e.g., "Serving Size: 60g" or "Net Wt: 55g"), extract that serving weight in grams and the exact macros for 1 serving.
   - If the label ONLY lists a "Per 100g" (or "Per 100ml") column, set "serving_grams" to 100 and extract the exact "Per 100g" values.
3. Energy unit rule: Extract Energy in **kcal** ONLY. If the label prints both kJ and kcal (for example, "540 kJ / 129 kcal"), extract `129`, NEVER the kJ number.
4. Macro rules:
   - "protein_g": Total Protein in grams.
   - "carbs_g": Total Carbohydrate in grams (NOT just Added Sugars).
   - "fat_g": Total Fat in grams (NOT Saturated Fat or Trans Fat).
5. If no nutrition facts table or numbers are readable in the image, set "is_nutrition_label" to false.

Return ONLY a valid JSON object with these exact keys:
- "is_nutrition_label": boolean
- "product_name": string (brand/product name if visible on the pack, otherwise "")
- "serving_grams": number (e.g., 60 or 100)
- "calories_kcal": number
- "protein_g": number
- "carbs_g": number
- "fat_g": number
''';

    final requestBody = jsonEncode({
      'contents': [
        {
          'parts': [
            {'text': prompt},
            {
              'inline_data': {
                'mime_type': mimeType,
                'data': base64Encode(imageBytes),
              },
            },
          ],
        },
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'temperature': 0.0,
      },
    });

    final successfulResponse = await _postWithModelFallback(
      apiKey: apiKey,
      requestBody: requestBody,
    );

    final responseData =
        jsonDecode(successfulResponse.body) as Map<String, dynamic>;
    final candidates = (responseData['candidates'] as List<dynamic>?) ?? [];
    if (candidates.isEmpty) return null;

    final content = candidates.first['content'] as Map<String, dynamic>?;
    final parts = (content?['parts'] as List<dynamic>?) ?? [];
    if (parts.isEmpty) return null;

    String rawJsonText = (parts.first['text'] ?? '{}').toString().trim();
    if (rawJsonText.startsWith('```')) {
      rawJsonText = rawJsonText
          .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), '');
    }

    final parsed = jsonDecode(rawJsonText) as Map<String, dynamic>;
    if (parsed['is_nutrition_label'] != true) {
      return null;
    }

    final detectedName = (parsed['product_name'] ?? '').toString().trim();
    final finalName = detectedName.isNotEmpty
        ? detectedName
        : (fallbackProductName != null && fallbackProductName.trim().isNotEmpty
            ? fallbackProductName.trim()
            : 'Packaged Food (Label Scan)');

    final rawGrams = (parsed['serving_grams'] as num?)?.toDouble() ?? 100.0;
    final servingGrams = rawGrams > 0 ? rawGrams : 100.0;

    final kcal = (parsed['calories_kcal'] as num?)?.toDouble() ?? 0.0;
    final protein = (parsed['protein_g'] as num?)?.toDouble() ?? 0.0;
    final carbs = (parsed['carbs_g'] as num?)?.toDouble() ?? 0.0;
    final fat = (parsed['fat_g'] as num?)?.toDouble() ?? 0.0;

    return MealEntry(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: finalName,
      dataSource: 'Nutrition Facts Label (Scanned)',
      weightGrams: servingGrams,
      calories: kcal,
      protein: protein,
      carbs: carbs,
      fat: fat,
      timestamp: DateTime.now(),
    );
  }

  /// Classifies whether a product name/category represents a human-edible
  /// food, beverage, or dietary/sports supplement.
  Future<EdibilityVerdict> classifyProductEdibility({
    required String productName,
    String? category,
  }) async {
    final cleanName = productName.trim();
    final combinedLower =
        '${cleanName.toLowerCase()} ${(category ?? '').toLowerCase()}';

    for (final keyword in _nonFoodKeywords) {
      if (combinedLower.contains(keyword)) {
        return EdibilityVerdict(
          isEdible: false,
          normalizedName: cleanName,
          reason:
              '"$cleanName" is a non-edible household or personal care item.',
        );
      }
    }

    final apiKey = dotenv.env['GEMINI_API_KEY'] ?? '';
    if (apiKey.isEmpty) {
      throw Exception('GEMINI_API_KEY is missing in .env');
    }

    final prompt = '''
Determine whether the following product is safe and intended for human consumption (food, beverage, cooking ingredient, or ingestible dietary/sports supplement like protein powder or creatine).
Non-food items such as batteries (AAA/AA cells), electronics, toiletries, cosmetics, cleaning supplies, stationery, pet food, or household goods MUST be marked as NOT edible.

Product Name: "$cleanName"
${category != null && category.trim().isNotEmpty ? 'Category: "$category"' : ''}

Return ONLY a valid JSON object with these exact keys:
- "is_edible": boolean (true ONLY if human food, beverage, or ingestible supplement; false otherwise)
- "normalized_name": string (clean display name of the product)
- "reason": string (one short sentence explaining why it is edible or non-edible)
''';

    final requestBody = jsonEncode({
      'contents': [
        {
          'parts': [
            {'text': prompt},
          ],
        },
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'temperature': 0.0,
      },
    });

    final response = await _postWithModelFallback(
      apiKey: apiKey,
      requestBody: requestBody,
    );

    final responseData = jsonDecode(response.body) as Map<String, dynamic>;
    final candidates = (responseData['candidates'] as List<dynamic>?) ?? [];
    if (candidates.isEmpty) {
      throw Exception('Could not verify product edibility.');
    }

    final content = candidates.first['content'] as Map<String, dynamic>?;
    final parts = (content?['parts'] as List<dynamic>?) ?? [];
    if (parts.isEmpty) {
      throw Exception('Empty verification response from AI.');
    }

    String rawJsonText = (parts.first['text'] ?? '{}').toString().trim();
    if (rawJsonText.startsWith('```')) {
      rawJsonText = rawJsonText
          .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), '');
    }

    final parsed = jsonDecode(rawJsonText) as Map<String, dynamic>;
    final isEdible = parsed['is_edible'] == true;
    final normalized =
        (parsed['normalized_name'] ?? cleanName).toString().trim();
    final reason = (parsed['reason'] ??
            (isEdible
                ? 'Verified as an edible food or supplement.'
                : 'This item is not edible.'))
        .toString()
        .trim();

    return EdibilityVerdict(
      isEdible: isEdible,
      normalizedName: normalized.isEmpty ? cleanName : normalized,
      reason: reason,
    );
  }

  Future<List<String>> _fetchFallbackFlashModels(String apiKey) async {
    try {
      final uri = _buildGeminiUri('/v1beta/models', apiKey);
      final response = await http.get(uri).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return [];

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final models = (data['models'] as List<dynamic>?) ?? [];
      final List<String> alternatives = [];

      for (final raw in models) {
        final m = raw as Map<String, dynamic>;
        final fullName = (m['name'] ?? '').toString();
        final methods =
            (m['supportedGenerationMethods'] as List<dynamic>?) ?? [];
        if (!methods.contains('generateContent')) continue;

        final shortName = fullName.replaceFirst('models/', '');
        if (shortName.contains('flash') &&
            shortName != 'gemini-3.8-flash' &&
            !shortName.contains('2.5')) {
          alternatives.add(shortName);
        }
      }
      return alternatives;
    } catch (_) {
      return [];
    }
  }

  Future<http.Response> _postWithModelFallback({
    required String apiKey,
    required String requestBody,
  }) async {
    final List<String> modelQueue = ['gemini-3.8-flash', 'gemini-3.8-flash'];
    http.Response? successfulResponse;
    String lastErrorDetail = 'No response';
    bool fetchedFallbacks = false;

    int index = 0;
    while (index < modelQueue.length) {
      final model = modelQueue[index];
      index++;

      final uri = _buildGeminiUri(
        '/v1beta/models/$model:generateContent',
        apiKey,
      );

      try {
        final response = await http
            .post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: requestBody,
            )
            .timeout(const Duration(seconds: 25));

        if (response.statusCode == 200) {
          successfulResponse = response;
          break;
        }

        lastErrorDetail = '$model returned HTTP${response.statusCode}';

        if (response.statusCode == 503 || response.statusCode == 429) {
          if (!fetchedFallbacks && index >= modelQueue.length) {
            fetchedFallbacks = true;
            final alternatives = await _fetchFallbackFlashModels(apiKey);
            modelQueue.addAll(alternatives.take(2));
          }
          if (index < modelQueue.length) {
            await Future.delayed(const Duration(seconds: 2));
          }
        } else if (response.statusCode == 404 && index < modelQueue.length) {
          continue;
        } else {
          throw Exception(
            'Gemini API error (${response.statusCode}):${response.body}',
          );
        }
      } on TimeoutException {
        lastErrorDetail = '$model timed out after 25s';
        if (!fetchedFallbacks && index >= modelQueue.length) {
          fetchedFallbacks = true;
          final alternatives = await _fetchFallbackFlashModels(apiKey);
          modelQueue.addAll(alternatives.take(2));
        }
      }
    }

    if (successfulResponse == null) {
      throw Exception(
        'Gemini AI servers are currently busy ($lastErrorDetail). Please try again in a few seconds.',
      );
    }

    return successfulResponse;
  }

  /// Analyzes an image of food/dishes OR a printed Nutrition Facts label.
  /// Grounds Indian dishes against offline ICMR-NIN IFCT 2017 first, then
  /// falls back to USDA FoodData Central and Gemini portion estimates.
  Future<List<MealEntry>> analyzeFoodImage({
    required Uint8List imageBytes,
    required String mimeType,
    PlateType plateType = PlateType.mix,
  }) async {
    final apiKey = dotenv.env['GEMINI_API_KEY'] ?? '';
    if (apiKey.isEmpty) {
      throw Exception('GEMINI_API_KEY is missing in .env');
    }

    final prompt = '''
You are a precision nutrition vision assistant specialized in Indian and global foods. Analyze this image:

CASE A — PRINTED NUTRITION FACTS / NUTRITIONAL INFORMATION LABEL:
If the image shows a printed Nutrition Facts / Nutritional Information table on a package:
- Set "is_label_scan": true.
- Transcribe the EXACT printed numbers from the label (prefer "Per Serve" + serving grams if shown; otherwise use "Per 100g" with "estimated_grams": 100).
- Use Energy in **kcal** only (never kJ), Total Carbohydrate, Total Fat, and Protein.
- Put the exact serving totals into "exact_calories", "exact_protein", "exact_carbs", "exact_fat".

CASE B — FOOD / MEAL / FRUIT / BEVERAGE PHOTO:
If the image shows actual food or dishes (not a nutrition table):
- Set "is_label_scan": false.
- Identify every distinct edible food component separately so it can be matched against the Indian ICMR-NIN IFCT 2017 dataset or USDA FoodData Central.
- If no food or edible item is visible (e.g., batteries, electronics, non-food objects), return [].

${plateType.promptInstruction}

Return ONLY a valid JSON array where each object has these exact keys:
- "is_label_scan": boolean
- "display_name": Clear human-readable name of the food or product (e.g., "Paneer Tikka", "Whole Wheat Roti", "Chole", "Boiled Egg Whites")
- "ifct_query": Common Indian dish or ingredient name for ICMR-NIN IFCT 2017 matching (e.g., "paneer", "roti", "chole", "toor dal", "steamed rice", "boiled egg white", "chicken curry")
- "usda_query": Simple generic English search term for USDA FoodData Central fallback (e.g., "paneer cheese", "whole wheat bread", "chickpeas cooked")
- "estimated_grams": Serving or portion weight in grams as a number
- "exact_calories": Exact printed kcal for that serving when is_label_scan is true (0 otherwise)
- "exact_protein": Exact printed protein in grams when is_label_scan is true (0 otherwise)
- "exact_carbs": Exact printed carbs in grams when is_label_scan is true (0 otherwise)
- "exact_fat": Exact printed fat in grams when is_label_scan is true (0 otherwise)
- "fallback_kcal_per_100g": Estimated calories per 100g as a number
- "fallback_protein_per_100g": Estimated protein in grams per 100g as a number
- "fallback_carbs_per_100g": Estimated carbohydrates in grams per 100g as a number
- "fallback_fat_per_100g": Estimated fat in grams per 100g as a number
''';

    final requestBody = jsonEncode({
      'contents': [
        {
          'parts': [
            {'text': prompt},
            {
              'inline_data': {
                'mime_type': mimeType,
                'data': base64Encode(imageBytes),
              },
            },
          ],
        },
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'temperature': 0.1,
      },
    });

    final successfulResponse = await _postWithModelFallback(
      apiKey: apiKey,
      requestBody: requestBody,
    );

    final responseData =
        jsonDecode(successfulResponse.body) as Map<String, dynamic>;
    final candidates = (responseData['candidates'] as List<dynamic>?) ?? [];
    if (candidates.isEmpty) {
      throw Exception('Gemini returned no response candidates.');
    }

    final content = candidates.first['content'] as Map<String, dynamic>?;
    final parts = (content?['parts'] as List<dynamic>?) ?? [];
    if (parts.isEmpty) {
      throw Exception('Gemini response contained no content parts.');
    }

    String rawJsonText = (parts.first['text'] ?? '[]').toString().trim();
    if (rawJsonText.startsWith('```')) {
      rawJsonText = rawJsonText
          .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), '');
    }

    final decodedList = jsonDecode(rawJsonText) as List<dynamic>;
    final List<MealEntry> results = [];

    for (final rawItem in decodedList) {
      final item = rawItem as Map<String, dynamic>;
      final isLabelScan = item['is_label_scan'] == true;
      final displayName = (item['display_name'] ?? 'Detected Food').toString();
      final rawGrams = (item['estimated_grams'] as num?)?.toDouble() ?? 100.0;
      final grams = rawGrams > 0 ? rawGrams : 100.0;

      if (isLabelScan) {
        results.add(
          MealEntry(
            id: '${DateTime.now().microsecondsSinceEpoch}_${results.length}',
            name: displayName,
            dataSource: 'Nutrition Facts Label (Scanned)',
            weightGrams: grams,
            calories: (item['exact_calories'] as num?)?.toDouble() ?? 0.0,
            protein: (item['exact_protein'] as num?)?.toDouble() ?? 0.0,
            carbs: (item['exact_carbs'] as num?)?.toDouble() ?? 0.0,
            fat: (item['exact_fat'] as num?)?.toDouble() ?? 0.0,
            timestamp: DateTime.now(),
          ),
        );
        continue;
      }

      // 1. Primary lookup: Offline ICMR-NIN IFCT 2017 Indian food dataset
      final ifctQuery = (item['ifct_query'] ?? displayName).toString();
      final ifctMatch = await _ifctService.lookupIfctFood(
        ifctQuery,
        grams,
        strictVegOnly: plateType == PlateType.veg,
      );

      if (ifctMatch != null) {
        results.add(
          MealEntry(
            id: '${DateTime.now().microsecondsSinceEpoch}_${results.length}',
            name: '$displayName (${ifctMatch.name})',
            dataSource: ifctMatch.dataSource,
            weightGrams: ifctMatch.weightGrams,
            calories: ifctMatch.calories,
            protein: ifctMatch.protein,
            carbs: ifctMatch.carbs,
            fat: ifctMatch.fat,
            timestamp: DateTime.now(),
          ),
        );
        continue;
      }

      // 2. Secondary lookup: USDA FoodData Central for non-IFCT / global foods
      final usdaQuery = (item['usda_query'] ?? displayName).toString();
      final usdaMatch = await _nutritionService.lookupUsdaFood(usdaQuery, grams);

      if (usdaMatch != null) {
        results.add(
          MealEntry(
            id: '${DateTime.now().microsecondsSinceEpoch}_${results.length}',
            name: '$displayName (${usdaMatch.name})',
            dataSource: usdaMatch.dataSource,
            weightGrams: usdaMatch.weightGrams,
            calories: usdaMatch.calories,
            protein: usdaMatch.protein,
            carbs: usdaMatch.carbs,
            fat: usdaMatch.fat,
            timestamp: DateTime.now(),
          ),
        );
      } else {
        // 3. Fallback: Gemini Vision per-100g portion estimate
        final factor = grams / 100.0;
        final kcal100 =
            (item['fallback_kcal_per_100g'] as num?)?.toDouble() ?? 0.0;
        final pro100 =
            (item['fallback_protein_per_100g'] as num?)?.toDouble() ?? 0.0;
        final carb100 =
            (item['fallback_carbs_per_100g'] as num?)?.toDouble() ?? 0.0;
        final fat100 =
            (item['fallback_fat_per_100g'] as num?)?.toDouble() ?? 0.0;

        results.add(
          MealEntry(
            id: '${DateTime.now().microsecondsSinceEpoch}_${results.length}',
            name: displayName,
            dataSource: 'Gemini Vision Portion Estimate',
            weightGrams: grams,
            calories: kcal100 * factor,
            protein: pro100 * factor,
            carbs: carb100 * factor,
            fat: fat100 * factor,
            timestamp: DateTime.now(),
          ),
        );
      }
    }

    return results;
  }
}