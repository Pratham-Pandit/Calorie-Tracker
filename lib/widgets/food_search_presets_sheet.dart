import 'package:flutter/material.dart';
import '../models/meal_entry.dart';
import '../services/gemini_vision_service.dart';
import '../services/ifct_nutrition_service.dart';
import '../services/nutrition_api_service.dart';
import '../services/user_profile_service.dart';
import 'veg_nonveg_indicator.dart';

class FoodSearchPresetsSheet extends StatefulWidget {
  const FoodSearchPresetsSheet({super.key});

  @override
  State<FoodSearchPresetsSheet> createState() => _FoodSearchPresetsSheetState();
}

class _FoodSearchPresetsSheetState extends State<FoodSearchPresetsSheet> {
  final IfctNutritionService _ifctService = IfctNutritionService();
  final NutritionApiService _nutritionService = NutritionApiService();
  final GeminiVisionService _geminiService = GeminiVisionService();
  final UserProfileService _profileService = UserProfileService();

  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _gramsController =
      TextEditingController(text: '100');
  final TextEditingController _countController =
      TextEditingController(text: '2');

  List<IfctFoodItem> _ifctResults = [];
  List<MealEntry> _presets = [];
  MealEntry? _onlineResult;
  bool _isSearchingOnline = false;
  String? _statusNote;

  @override
  void initState() {
    super.initState();
    _runOfflineSearch('');
    _loadPresets();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _gramsController.dispose();
    _countController.dispose();
    super.dispose();
  }

  double get _enteredGrams {
    final val = double.tryParse(_gramsController.text.trim()) ?? 100.0;
    return val > 0 ? val : 100.0;
  }

  double get _enteredCount {
    final val = double.tryParse(_countController.text.trim()) ?? 1.0;
    return val > 0 ? val : 1.0;
  }

  bool get _isCountQuery {
    if (_ifctResults.isNotEmpty &&
        _searchController.text.trim().isNotEmpty &&
        _ifctResults.first.isCountBased) {
      return true;
    }
    return IfctFoodItem.inferCountBased(_searchController.text);
  }

  Future<void> _loadPresets() async {
    final loaded = await _profileService.loadPresets();
    if (!mounted) return;
    setState(() => _presets = loaded);
  }

  Future<void> _runOfflineSearch(String query) async {
    final matches = await _ifctService.searchIfctFoods(query);
    if (!mounted) return;
    setState(() {
      _ifctResults = matches;
      _onlineResult = null;
      _statusNote = null;
    });
  }

  Future<void> _searchGoogleNutrition() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;

    setState(() {
      _isSearchingOnline = true;
      _statusNote = null;
    });

    try {
      final match = await _geminiService.lookupGoogleFoodNutrition(
        query,
        weightGrams: _enteredGrams,
        count: _isCountQuery ? _enteredCount : null,
      );
      if (!mounted) return;
      setState(() {
        _isSearchingOnline = false;
        _onlineResult = match;
        if (match == null) {
          _statusNote = 'No Google nutrition result found for "$query".';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSearchingOnline = false;
        _statusNote = 'Google search error: $e';
      });
    }
  }

  Future<void> _searchUsdaOnline() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;

    setState(() {
      _isSearchingOnline = true;
      _statusNote = null;
    });

    try {
      final match = await _nutritionService.lookupUsdaFood(query, _enteredGrams);
      if (!mounted) return;
      setState(() {
        _isSearchingOnline = false;
        _onlineResult = match;
        if (match == null) {
          _statusNote =
              'No USDA match for "$query". Try "Search Google" next to it.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSearchingOnline = false;
        _statusNote = 'USDA search error: $e';
      });
    }
  }

  Future<void> _saveToFavorites(MealEntry item) async {
    await _profileService.savePreset(item);
    await _loadPresets();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Saved "${item.name}" to 1-Tap Favorites')),
    );
  }

  Future<void> _removeFavorite(String id) async {
    await _profileService.deletePreset(id);
    await _loadPresets();
  }

  void _logEntry(MealEntry entry) {
    Navigator.of(context).pop(
      entry.copyWith(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        timestamp: DateTime.now(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final showCountField = _isCountQuery;

    return DefaultTabController(
      length: 2,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, bottomInset + 12),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.82,
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Search Indian & Global Foods',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              TabBar(
                tabs: [
                  const Tab(
                    icon: Icon(Icons.search, size: 18),
                    text: 'Search Food',
                  ),
                  Tab(
                    icon: const Icon(Icons.star, size: 18),
                    text: 'Favorites (${_presets.length})',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: TabBarView(
                  children: [
                    // TAB 1: Offline Indian Cuisine + Google Search + USDA
                    Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextField(
                                controller: _searchController,
                                onChanged: _runOfflineSearch,
                                decoration: InputDecoration(
                                  hintText:
                                      'Roti, Chapati, Dal, Paneer, Samosa...',
                                  prefixIcon: const Icon(Icons.search),
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                  suffixIcon: _searchController.text.isNotEmpty
                                      ? IconButton(
                                          icon: const Icon(Icons.clear, size: 18),
                                          onPressed: () {
                                            _searchController.clear();
                                            _runOfflineSearch('');
                                          },
                                        )
                                      : null,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 1,
                              child: TextField(
                                controller: showCountField
                                    ? _countController
                                    : _gramsController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(
                                  labelText:
                                      showCountField ? 'Count' : 'Grams',
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (showCountField) ...[
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              const Text(
                                'Quick Roti/Piece Count:',
                                style: TextStyle(fontSize: 12),
                              ),
                              const SizedBox(width: 6),
                              for (final c in [1, 2, 3, 4])
                                Padding(
                                  padding: const EdgeInsets.only(left: 4),
                                  child: ChoiceChip(
                                    label: Text('$c'),
                                    selected: _enteredCount == c.toDouble(),
                                    onSelected: (_) {
                                      setState(() {
                                        _countController.text = '$c';
                                      });
                                    },
                                  ),
                                ),
                            ],
                          ),
                        ],
                        if (_searchController.text.trim().isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.tonalIcon(
                                  onPressed: _isSearchingOnline
                                      ? null
                                      : _searchGoogleNutrition,
                                  icon: _isSearchingOnline
                                      ? const SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.travel_explore, size: 16),
                                  label: const Text('Search Google'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: _isSearchingOnline
                                      ? null
                                      : _searchUsdaOnline,
                                  icon: const Icon(Icons.public, size: 16),
                                  label: const Text('Search USDA'),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (_statusNote != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Text(
                              _statusNote!,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: Colors.black54,
                              ),
                            ),
                          ),
                        if (_onlineResult != null)
                          Card(
                            color: Theme.of(context)
                                .colorScheme
                                .secondaryContainer
                                .withValues(alpha: 0.45),
                            child: ListTile(
                              leading: VegNonVegIndicator(
                                isVeg: _onlineResult!.isVeg,
                              ),
                              title: Text(
                                '${_onlineResult!.name} (${_onlineResult!.quantityDisplay})',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                              subtitle: Text(
                                '${_onlineResult!.calories.toStringAsFixed(0)} kcal • '
                                'P: ${_onlineResult!.protein.toStringAsFixed(1)}g • '
                                'C: ${_onlineResult!.carbs.toStringAsFixed(1)}g • '
                                'F: ${_onlineResult!.fat.toStringAsFixed(1)}g\n'
                                '${_onlineResult!.dataSource}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.star_border),
                                    tooltip: 'Save to Favorites',
                                    onPressed: () =>
                                        _saveToFavorites(_onlineResult!),
                                  ),
                                  FilledButton(
                                    onPressed: () => _logEntry(_onlineResult!),
                                    child: const Text('Add'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        const SizedBox(height: 4),
                        Expanded(
                          child: _ifctResults.isEmpty
                              ? const Center(
                                  child: Text(
                                    'No offline Indian food match.\nTap "Search Google" above to look up any food.',
                                    textAlign: TextAlign.center,
                                  ),
                                )
                              : ListView.builder(
                                  itemCount: _ifctResults.length,
                                  itemBuilder: (context, index) {
                                    final item = _ifctResults[index];
                                    final scaled = item.isCountBased
                                        ? item.toMealEntry(count: _enteredCount)
                                        : item.toMealEntry(
                                            weightGrams: _enteredGrams,
                                          );

                                    return Card(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      child: ListTile(
                                        leading: VegNonVegIndicator(
                                          isVeg: item.isVeg,
                                        ),
                                        title: Text(
                                          '${item.name} (${scaled.quantityDisplay})',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                        subtitle: Text(
                                          '${scaled.calories.toStringAsFixed(0)} kcal • '
                                          'P: ${scaled.protein.toStringAsFixed(1)}g • '
                                          'C: ${scaled.carbs.toStringAsFixed(1)}g • '
                                          'F: ${scaled.fat.toStringAsFixed(1)}g',
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                        trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              icon:
                                                  const Icon(Icons.star_border),
                                              tooltip: 'Save as 1-Tap Preset',
                                              onPressed: () =>
                                                  _saveToFavorites(scaled),
                                            ),
                                            FilledButton.tonal(
                                              onPressed: () =>
                                                  _logEntry(scaled),
                                              child: const Text('Add'),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),

                    // TAB 2: Saved 1-Tap Favorites
                    _presets.isEmpty
                        ? const Center(
                            child: Padding(
                              padding: EdgeInsets.all(24),
                              child: Text(
                                'No saved favorites yet.\nTap the star icon on any logged meal or search result to save staples for 1-tap logging.',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          )
                        : ListView.builder(
                            itemCount: _presets.length,
                            itemBuilder: (context, index) {
                              final preset = _presets[index];
                              return Card(
                                margin: const EdgeInsets.only(bottom: 8),
                                child: ListTile(
                                  leading: VegNonVegIndicator(
                                    isVeg: preset.isVeg,
                                  ),
                                  title: Text(
                                    '${preset.name} (${preset.quantityDisplay})',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  subtitle: Text(
                                    '${preset.calories.toStringAsFixed(0)} kcal • '
                                    'P: ${preset.protein.toStringAsFixed(1)}g • '
                                    'C: ${preset.carbs.toStringAsFixed(1)}g • '
                                    'F: ${preset.fat.toStringAsFixed(1)}g',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: const Icon(
                                          Icons.delete_outline,
                                          size: 20,
                                        ),
                                        tooltip: 'Remove Favorite',
                                        onPressed: () =>
                                            _removeFavorite(preset.id),
                                      ),
                                      FilledButton(
                                        onPressed: () => _logEntry(preset),
                                        child: const Text('Log'),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}