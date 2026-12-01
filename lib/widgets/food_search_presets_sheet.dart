import 'package:material_ui/material_ui.dart';
import '../models/meal_entry.dart';
import '../services/ifct_nutrition_service.dart';
import '../services/nutrition_api_service.dart';
import '../services/user_profile_service.dart';

class FoodSearchPresetsSheet extends StatefulWidget {
  const FoodSearchPresetsSheet({super.key});

  @override
  State<FoodSearchPresetsSheet> createState() => _FoodSearchPresetsSheetState();
}

class _FoodSearchPresetsSheetState extends State<FoodSearchPresetsSheet> {
  final IfctNutritionService _ifctService = IfctNutritionService();
  final NutritionApiService _nutritionService = NutritionApiService();
  final UserProfileService _profileService = UserProfileService();

  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _gramsController = TextEditingController(text: '100');

  List<IfctFoodItem> _ifctResults = [];
  List<MealEntry> _presets = [];
  MealEntry? _usdaResult;
  bool _isSearchingUsda = false;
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
    super.dispose();
  }

  double get _enteredGrams {
    final val = double.tryParse(_gramsController.text.trim()) ?? 100.0;
    return val > 0 ? val : 100.0;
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
      _usdaResult = null;
      _statusNote = null;
    });
  }

  Future<void> _searchUsdaOnline() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;

    setState(() {
      _isSearchingUsda = true;
      _statusNote = null;
    });

    try {
      final match = await _nutritionService.lookupUsdaFood(query, _enteredGrams);
      if (!mounted) return;
      setState(() {
        _isSearchingUsda = false;
        _usdaResult = match;
        if (match == null) {
          _statusNote = 'No matching food found in USDA for "$query".';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSearchingUsda = false;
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
    final freshEntry = MealEntry(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: entry.name,
      dataSource: entry.dataSource,
      weightGrams: entry.weightGrams,
      calories: entry.calories,
      protein: entry.protein,
      carbs: entry.carbs,
      fat: entry.fat,
      timestamp: DateTime.now(),
    );
    Navigator.of(context).pop(freshEntry);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return DefaultTabController(
      length: 2,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, bottomInset + 12),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.78,
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Quick Search & Favorites',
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
                    // TAB 1: Manual Search (Offline IFCT + Online USDA)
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
                                  hintText: 'e.g., Paneer, Roti, Chole, Egg...',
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
                                controller: _gramsController,
                                keyboardType: TextInputType.number,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                  labelText: 'Grams',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (_searchController.text.trim().isNotEmpty)
                          Align(
                            alignment: Alignment.centerRight,
                            child: OutlinedButton.icon(
                              onPressed:
                                  _isSearchingUsda ? null : _searchUsdaOnline,
                              icon: _isSearchingUsda
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.public, size: 16),
                              label: const Text('Search Global USDA Online'),
                            ),
                          ),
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
                        if (_usdaResult != null)
                          Card(
                            color: Theme.of(context)
                                .colorScheme
                                .secondaryContainer
                                .withValues(alpha: 0.45),
                            child: ListTile(
                              title: Text(
                                '${_usdaResult!.name} (${_usdaResult!.weightGrams.toStringAsFixed(0)}g)',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                              subtitle: Text(
                                '${_usdaResult!.calories.toStringAsFixed(0)} kcal • '
                                'P: ${_usdaResult!.protein.toStringAsFixed(1)}g • '
                                'C: ${_usdaResult!.carbs.toStringAsFixed(1)}g • '
                                'F: ${_usdaResult!.fat.toStringAsFixed(1)}g\n'
                                '${_usdaResult!.dataSource}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.star_border),
                                    tooltip: 'Save to Favorites',
                                    onPressed: () =>
                                        _saveToFavorites(_usdaResult!),
                                  ),
                                  FilledButton(
                                    onPressed: () => _logEntry(_usdaResult!),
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
                                    'No offline IFCT match.\nTap "Search Global USDA Online" above.',
                                    textAlign: TextAlign.center,
                                  ),
                                )
                              : ListView.builder(
                                  itemCount: _ifctResults.length,
                                  itemBuilder: (context, index) {
                                    final item = _ifctResults[index];
                                    final scaled =
                                        item.toMealEntry(_enteredGrams);

                                    return Card(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      child: ListTile(
                                        title: Text(
                                          '${item.name} (${_enteredGrams.toStringAsFixed(0)}g)',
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
                                'No saved favorites yet.\nTap the star icon on any logged meal or search result to save staples (e.g., Whey Scoop, Creatine, Oats) for 1-tap logging.',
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
                                  title: Text(
                                    '${preset.name} (${preset.weightGrams.toStringAsFixed(0)}g)',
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