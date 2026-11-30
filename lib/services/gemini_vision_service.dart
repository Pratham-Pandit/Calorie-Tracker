import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import '../models/meal_entry.dart';
import 'nutrition_api_service.dart';

class GeminiVisionService {
  final NutritionApiService _nutritionService = NutritionApiService();

  /// Queries the Gemini API for alternative Flash models enabled on [apiKey]
  /// in case the primary model returns 503 (high demand).
  Future<List<String>> _fetchFallbackFlashModels(String apiKey) async {
    try {
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models?key=$apiKey',
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return [];

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final models = (data['models'] as List<dynamic>?) ?? [];
      final List<String> alternatives = [];

      for (final raw in models) {
        final m = raw as Map<String, dynamic>;
        final fullName = (m['name'] ?? '').toString(); // e.g. models/gemini-...
        final methods = (m['supportedGenerationMethods'] as List<dynamic>?) ?? [];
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

  /// Analyzes an image of food/fruits/dishes using Gemini Flash with automatic
  /// retry and live fallback model discovery, then grounds items against USDA.
  Future<List<MealEntry>> analyzeFoodImage({
    required Uint8List imageBytes,
    required String mimeType,
  }) async {
    final apiKey = dotenv.env['GEMINI_API_KEY'] ?? '';
    if (apiKey.isEmpty) {
      throw Exception('GEMINI_API_KEY is missing in .env');
    }

    const prompt = '''
You are a precision nutrition vision assistant. Analyze this image and identify every edible food, fruit, beverage, or dish component visible.
If there is a composite meal (for example, rice with curry, or eggs with toast), list each distinct component separately so it can be matched against the USDA FoodData Central database.
If no food or edible item is visible, return an empty JSON array: [].

Return ONLY a valid JSON array where each object has these exact keys:
- "display_name": Clear human-readable name of the food item (e.g., "Boiled Egg Whites", "Banana", "Paneer Curry")
- "usda_query": Simple, generic English search term for USDA FoodData Central (e.g., "egg white cooked", "bananas raw", "paneer cheese")
- "estimated_grams": Realistic portion weight in grams as a number (e.g., 120)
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
        'temperature': 0.2,
      },
    });

    final List<String> modelQueue = ['gemini-3.8-flash', 'gemini-3.8-flash'];
    http.Response? successfulResponse;
    String lastErrorDetail = 'No response';
    bool fetchedFallbacks = false;

    int index = 0;
    while (index < modelQueue.length) {
      final model = modelQueue[index];
      index++;

      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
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
        'Gemini AI servers are currently busy ($lastErrorDetail). Please wait 15–20 seconds and tap Scan Food Photo again.',
      );
    }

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
      final displayName = (item['display_name'] ?? 'Detected Food').toString();
      final usdaQuery = (item['usda_query'] ?? displayName).toString();
      final grams = (item['estimated_grams'] as num?)?.toDouble() ?? 100.0;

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