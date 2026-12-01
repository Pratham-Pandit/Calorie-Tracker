import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'models/meal_entry.dart';
import 'screens/barcode_scanner_screen.dart';
import 'services/gemini_vision_service.dart';
import 'services/nutrition_api_service.dart';
import 'services/storage_service.dart';
import 'services/user_profile_service.dart';
import 'widgets/food_search_presets_sheet.dart';
import 'widgets/maintenance_calculator_sheet.dart';
import 'widgets/scan_result_sheet.dart';
import 'widgets/weekly_trend_chart.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await dotenv.load(fileName: '.env');
  } catch (e) {
    debugPrint('Failed to load .env: $e');
  }
  runApp(const CalorieTrackerApp());
}

class CalorieTrackerApp extends StatelessWidget {
  const CalorieTrackerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Calorie & Macro Tracker',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: const DashboardScreen(),
    );
  }
}

enum TimeFilter { day, week, month, year }

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  static const String _plateTypePrefKey = 'selected_plate_type_v1';
  static const String _pendingLabelModeKey = 'pending_label_scan_mode_v1';
  static const String _pendingLabelNameKey = 'pending_label_product_name_v1';

  final StorageService _storageService = StorageService();
  final NutritionApiService _nutritionService = NutritionApiService();
  final GeminiVisionService _geminiService = GeminiVisionService();
  final UserProfileService _profileService = UserProfileService();
  final ImagePicker _imagePicker = ImagePicker();

  List<MealEntry> _allMeals = [];
  TimeFilter _selectedFilter = TimeFilter.day;
  PlateType _selectedPlateType = PlateType.mix;
  UserNutritionTargets _targets = UserNutritionTargets.defaults();
  bool _isLoading = false;
  String _loadingMessage = '';

  @override
  void initState() {
    super.initState();
    _loadMeals();
    _loadSavedTargets();
    _initPlatePreferenceAndRecover();
  }

  Future<void> _loadSavedTargets() async {
    final saved = await _profileService.loadTargets();
    if (!mounted) return;
    setState(() => _targets = saved);
  }

  Future<void> _initPlatePreferenceAndRecover() async {
    final prefs = await SharedPreferences.getInstance();
    final savedName = prefs.getString(_plateTypePrefKey);
    if (savedName != null && mounted) {
      final restored = PlateType.values.firstWhere(
        (t) => t.name == savedName,
        orElse: () => PlateType.mix,
      );
      setState(() => _selectedPlateType = restored);
    }
    await _recoverLostImage();
  }

  Future<void> _savePlateType(PlateType type) async {
    setState(() => _selectedPlateType = type);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_plateTypePrefKey, type.name);
  }

  Future<void> _setPendingLabelState({
    required bool isLabelScan,
    String? productName,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_pendingLabelModeKey, isLabelScan);
    if (productName != null && productName.trim().isNotEmpty) {
      await prefs.setString(_pendingLabelNameKey, productName.trim());
    } else {
      await prefs.remove(_pendingLabelNameKey);
    }
  }

  Future<void> _loadMeals() async {
    final meals = await _storageService.getAllMeals();
    if (!mounted) return;
    setState(() {
      _allMeals = meals;
    });
  }

  Future<void> _recoverLostImage() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final LostDataResponse response = await _imagePicker.retrieveLostData();
      if (response.isEmpty) return;

      final prefs = await SharedPreferences.getInstance();
      final wasLabelScan = prefs.getBool(_pendingLabelModeKey) ?? false;
      final savedLabelName = prefs.getString(_pendingLabelNameKey);
      await _setPendingLabelState(isLabelScan: false);

      final XFile? lostFile = response.file ??
          (response.files != null && response.files!.isNotEmpty
              ? response.files!.first
              : null);

      if (lostFile != null) {
        if (wasLabelScan) {
          await _analyzeLabelFile(
            lostFile,
            fallbackProductName: savedLabelName,
          );
        } else {
          await _analyzePickedFile(lostFile);
        }
      } else if (response.exception != null) {
        _showMessage('Camera recovery error: ${response.exception!.message}');
      }
    } catch (e) {
      debugPrint('Lost data recovery skipped: $e');
    }
  }

  List<MealEntry> get _filteredMeals {
    final now = DateTime.now();
    switch (_selectedFilter) {
      case TimeFilter.day:
        return _storageService.filterByDay(_allMeals, now);
      case TimeFilter.week:
        return _storageService.filterByCurrentWeek(_allMeals);
      case TimeFilter.month:
        return _storageService.filterByMonth(_allMeals, now.year, now.month);
      case TimeFilter.year:
        return _storageService.filterByYear(_allMeals, now.year);
    }
  }

  String get _periodTitle {
    switch (_selectedFilter) {
      case TimeFilter.day:
        return 'Today\'s Summary';
      case TimeFilter.week:
        return 'This Week\'s Summary';
      case TimeFilter.month:
        return 'This Month\'s Summary';
      case TimeFilter.year:
        return 'This Year\'s Summary';
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  String _detectMimeType(XFile file) {
    if (file.mimeType != null && file.mimeType!.isNotEmpty) {
      return file.mimeType!;
    }
    final lowerName = file.name.toLowerCase();
    if (lowerName.endsWith('.png')) return 'image/png';
    if (lowerName.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }

  Future<void> _openMaintenanceCalculator() async {
    final UserNutritionTargets? updated =
        await showModalBottomSheet<UserNutritionTargets>(
      context: context,
      isScrollControlled: true,
      builder: (_) => MaintenanceCalculatorSheet(initialTargets: _targets),
    );

    if (updated != null && mounted) {
      await _profileService.saveTargets(updated);
      setState(() => _targets = updated);
      _showMessage(
        'Saved daily target: ${updated.targetCalories.toStringAsFixed(0)} kcal (Maintenance: ${updated.maintenanceCalories.toStringAsFixed(0)} kcal)',
      );
    }
  }

  Future<void> _openSearchAndPresets() async {
    final MealEntry? selectedEntry = await showModalBottomSheet<MealEntry>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const FoodSearchPresetsSheet(),
    );

    if (selectedEntry != null && mounted) {
      await _storageService.addMeal(selectedEntry);
      await _loadMeals();
      _showMessage('Logged ${selectedEntry.name}');
    }
  }

  Future<void> _saveMealAsFavorite(MealEntry meal) async {
    await _profileService.savePreset(meal);
    _showMessage('Saved "${meal.name}" to 1-Tap Favorites');
  }

  Future<void> _startLabelPhotoFlow({String? fallbackProductName}) async {
    try {
      await _setPendingLabelState(
        isLabelScan: true,
        productName: fallbackProductName,
      );

      final XFile? pickedFile = await _imagePicker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1280,
        imageQuality: 85,
      );

      await _setPendingLabelState(isLabelScan: false);
      if (pickedFile == null) return;

      await _analyzeLabelFile(
        pickedFile,
        fallbackProductName: fallbackProductName,
      );
    } catch (e) {
      await _setPendingLabelState(isLabelScan: false);
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showMessage('Label camera error: $e');
    }
  }

  Future<void> _analyzeLabelFile(
    XFile pickedFile, {
    String? fallbackProductName,
  }) async {
    try {
      if (!mounted) return;
      setState(() {
        _isLoading = true;
        _loadingMessage = 'Reading exact numbers from Nutrition Facts label...';
      });

      final bytes = await pickedFile.readAsBytes();
      final mimeType = _detectMimeType(pickedFile);

      final labelEntry = await _geminiService.analyzeNutritionLabel(
        imageBytes: bytes,
        mimeType: mimeType,
        fallbackProductName: fallbackProductName,
      );

      if (!mounted) return;
      setState(() => _isLoading = false);

      if (labelEntry == null) {
        _showMessage(
          'Could not read a Nutrition Facts table from that photo. Ensure the nutrition box is sharp and well-lit.',
        );
        return;
      }

      await _confirmAndSaveItems([labelEntry]);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showMessage('Label scan error: $e');
    }
  }

  Future<void> _startFoodPhotoFlow([ImageSource? directSource]) async {
    ImageSource? source = directSource;

    source ??= await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        '1. Select Plate Type (Improves Dish Accuracy)',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: SegmentedButton<PlateType>(
                        segments: const [
                          ButtonSegment(
                            value: PlateType.veg,
                            icon: Icon(Icons.eco, size: 16, color: Colors.green),
                            label: Text('Veg'),
                          ),
                          ButtonSegment(
                            value: PlateType.nonVeg,
                            icon: Icon(
                              Icons.set_meal,
                              size: 16,
                              color: Colors.redAccent,
                            ),
                            label: Text('Non-Veg'),
                          ),
                          ButtonSegment(
                            value: PlateType.mix,
                            icon: Icon(Icons.restaurant, size: 16),
                            label: Text('Mix'),
                          ),
                        ],
                        selected: {_selectedPlateType},
                        onSelectionChanged: (selection) async {
                          final chosen = selection.first;
                          await _savePlateType(chosen);
                          setSheetState(() {});
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.camera_alt),
                      title: const Text('Take Food / Label Photo (Camera)'),
                      subtitle: Text(
                        'Scanning as ${_selectedPlateType.displayLabel} plate (or Nutrition Facts label)',
                      ),
                      onTap: () =>
                          Navigator.of(sheetContext).pop(ImageSource.camera),
                    ),
                    ListTile(
                      leading: const Icon(Icons.photo_library),
                      title: const Text('Upload Image (Gallery / PC)'),
                      subtitle: const Text(
                        'Supports meal photos or Nutrition Facts labels',
                      ),
                      onTap: () =>
                          Navigator.of(sheetContext).pop(ImageSource.gallery),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (source == null) return;

    try {
      await _setPendingLabelState(isLabelScan: false);

      final XFile? pickedFile = await _imagePicker.pickImage(
        source: source,
        maxWidth: 1280,
        imageQuality: 85,
      );

      if (pickedFile == null) return;
      await _analyzePickedFile(pickedFile);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showMessage('Photo picker error: $e');
    }
  }

  Future<void> _analyzePickedFile(XFile pickedFile) async {
    try {
      if (!mounted) return;
      setState(() {
        _isLoading = true;
        _loadingMessage =
            'Analyzing ${_selectedPlateType.displayLabel} meal / label...';
      });

      final bytes = await pickedFile.readAsBytes();
      final mimeType = _detectMimeType(pickedFile);

      final detectedItems = await _geminiService.analyzeFoodImage(
        imageBytes: bytes,
        mimeType: mimeType,
        plateType: _selectedPlateType,
      );

      if (!mounted) return;
      setState(() => _isLoading = false);

      if (detectedItems.isEmpty) {
        _showMessage(
          'No edible food items detected in that image. Macro logging is disabled for non-food items.',
        );
        return;
      }

      await _confirmAndSaveItems(detectedItems);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showMessage('Photo scan error: $e');
    }
  }

  Future<void> _startBarcodeFlow() async {
    final String? barcode = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => const BarcodeScannerScreen(),
      ),
    );

    if (barcode == null || barcode.trim().isEmpty) return;

    try {
      setState(() {
        _isLoading = true;
        _loadingMessage = 'Looking up barcode $barcode & verifying product...';
      });

      final outcome =
          await _nutritionService.lookupBarcodeWithEdibilityCheck(barcode);

      if (!mounted) return;
      setState(() => _isLoading = false);

      if (outcome.type == BarcodeOutcomeType.foundEdible &&
          outcome.mealEntry != null) {
        await _confirmAndSaveItems([outcome.mealEntry!]);
        return;
      }

      if (outcome.type == BarcodeOutcomeType.notEdible) {
        await _showNotEdibleDialog(
          barcode: barcode,
          productName: outcome.detectedName ?? 'Scanned Item',
          reason: outcome.reason ??
              'This item is not edible. Macro logging is disabled.',
        );
        return;
      }

      if (outcome.detectedName != null && outcome.detectedName!.isNotEmpty) {
        final customEntry = await _promptCustomProductForBarcode(
          barcode,
          prefilledName: outcome.detectedName!,
        );
        if (customEntry != null) {
          await _confirmAndSaveItems([customEntry]);
        }
        return;
      }

      await _verifyUnknownBarcodeProduct(barcode);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showMessage('Barcode lookup error: $e');
    }
  }

  Future<void> _showNotEdibleDialog({
    required String barcode,
    required String productName,
    required String reason,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          icon: const Icon(
            Icons.block,
            color: Colors.redAccent,
            size: 40,
          ),
          title: const Text('Not an Edible Item'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Detected: $productName (Barcode: $barcode)',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(reason),
              const SizedBox(height: 10),
              const Text(
                'Macro entry is disabled for non-food items.',
                style: TextStyle(fontSize: 13, color: Colors.black54),
              ),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _verifyUnknownBarcodeProduct(String barcode) async {
    final nameController = TextEditingController();

    final String? actionOrName = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Unrecognized Barcode'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Barcode $barcode was not found in online databases. Scan its Nutrition Facts label directly or enter the product name to verify:',
                  style: const TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameController,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Product Name (e.g., Ice Cream, Creatine)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).pop('__SCAN_LABEL__'),
              icon: const Icon(Icons.document_scanner, size: 18),
              label: const Text('Scan Label Photo'),
            ),
            FilledButton(
              onPressed: () {
                final entered = nameController.text.trim();
                if (entered.isEmpty) return;
                Navigator.of(context).pop(entered);
              },
              child: const Text('Verify Name'),
            ),
          ],
        );
      },
    );

    final typedName = nameController.text.trim();
    nameController.dispose();

    if (actionOrName == null || actionOrName.isEmpty) return;

    if (actionOrName == '__SCAN_LABEL__') {
      await _startLabelPhotoFlow(
        fallbackProductName: typedName.isNotEmpty ? typedName : null,
      );
      return;
    }

    try {
      setState(() {
        _isLoading = true;
        _loadingMessage = 'Verifying if "$actionOrName" is edible...';
      });

      final verdict = await _geminiService.classifyProductEdibility(
        productName: actionOrName,
      );

      if (!mounted) return;
      setState(() => _isLoading = false);

      if (!verdict.isEdible) {
        await _showNotEdibleDialog(
          barcode: barcode,
          productName: verdict.normalizedName,
          reason: verdict.reason,
        );
        return;
      }

      final customEntry = await _promptCustomProductForBarcode(
        barcode,
        prefilledName: verdict.normalizedName,
      );
      if (customEntry != null) {
        await _confirmAndSaveItems([customEntry]);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showMessage('Product verification error: $e');
    }
  }

  Future<MealEntry?> _promptCustomProductForBarcode(
    String barcode, {
    String prefilledName = '',
  }) async {
    final nameController = TextEditingController(text: prefilledName);
    final gramsController = TextEditingController(text: '5');
    final kcalController = TextEditingController(text: '0');
    final proteinController = TextEditingController(text: '0');
    final carbsController = TextEditingController(text: '0');
    final fatController = TextEditingController(text: '0');

    final MealEntry? entry = await showDialog<MealEntry>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Enter Edible Product Macros'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Verified edible item (Barcode: $barcode). Enter the nutrition label details per serving:',
                  style: const TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(
                    labelText: 'Product Name',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: gramsController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Serving Weight (g)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: kcalController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Calories',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: proteinController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Protein (g)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: carbsController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Carbs (g)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: fatController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Fat (g)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final name = nameController.text.trim();
                final grams =
                    double.tryParse(gramsController.text.trim()) ?? 5.0;
                final kcal =
                    double.tryParse(kcalController.text.trim()) ?? 0.0;
                final pro =
                    double.tryParse(proteinController.text.trim()) ?? 0.0;
                final carbs =
                    double.tryParse(carbsController.text.trim()) ?? 0.0;
                final fat = double.tryParse(fatController.text.trim()) ?? 0.0;

                Navigator.of(context).pop(
                  MealEntry(
                    id: DateTime.now().microsecondsSinceEpoch.toString(),
                    name: name.isEmpty ? 'Supplement ($barcode)' : name,
                    dataSource: 'Nutrition Label Entry (Barcode: $barcode)',
                    weightGrams: grams,
                    calories: kcal,
                    protein: pro,
                    carbs: carbs,
                    fat: fat,
                    timestamp: DateTime.now(),
                  ),
                );
              },
              child: const Text('Continue'),
            ),
          ],
        );
      },
    );

    nameController.dispose();
    gramsController.dispose();
    kcalController.dispose();
    proteinController.dispose();
    carbsController.dispose();
    fatController.dispose();
    return entry;
  }

  Future<void> _confirmAndSaveItems(List<MealEntry> items) async {
    final bool? shouldLog = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ScanResultSheet(detectedItems: items),
    );

    if (shouldLog == true) {
      for (final item in items) {
        await _storageService.addMeal(item);
      }
      await _loadMeals();
      _showMessage('Added ${items.length} item(s) to today\'s log.');
    }
  }

  Future<void> _deleteEntry(MealEntry entry) async {
    await _storageService.deleteMeal(entry.id);
    await _loadMeals();
    _showMessage('Removed ${entry.name}');
  }

  String _formatTimestamp(DateTime dt) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final hour = dt.hour.toString().padLeft(2, '0');
    final minute = dt.minute.toString().padLeft(2, '0');
    return '${dt.day} ${months[dt.month - 1]} ${dt.year} • $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final meals = _filteredMeals;
    final summary = MacroSummary.fromEntries(meals);
    final dailyGoal = _targets.targetCalories;
    final progress = (summary.calories / dailyGoal).clamp(0.0, 1.0);

    return Stack(
      children: [
        Scaffold(
          appBar: AppBar(
            title: const Text('Calorie & Macro Tracker'),
            actions: [
              IconButton(
                icon: const Icon(Icons.calculate_outlined),
                tooltip: 'Maintenance Calorie & Target Calculator',
                onPressed: _openMaintenanceCalculator,
              ),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: _loadMeals,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SegmentedButton<TimeFilter>(
                  segments: const [
                    ButtonSegment(value: TimeFilter.day, label: Text('Day')),
                    ButtonSegment(value: TimeFilter.week, label: Text('Week')),
                    ButtonSegment(value: TimeFilter.month, label: Text('Month')),
                    ButtonSegment(value: TimeFilter.year, label: Text('Year')),
                  ],
                  selected: {_selectedFilter},
                  onSelectionChanged: (selection) {
                    setState(() => _selectedFilter = selection.first);
                  },
                ),
                const SizedBox(height: 16),
                Card(
                  elevation: 1,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _periodTitle,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            InkWell(
                              onTap: _openMaintenanceCalculator,
                              borderRadius: BorderRadius.circular(8),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                child: Text(
                                  'TDEE: ${_targets.maintenanceCalories.toStringAsFixed(0)} kcal',
                                  style: TextStyle(
                                    color:
                                        Theme.of(context).colorScheme.primary,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _selectedFilter == TimeFilter.day
                              ? '${summary.calories.toStringAsFixed(0)} / ${dailyGoal.toStringAsFixed(0)} kcal'
                              : '${summary.calories.toStringAsFixed(0)} kcal total (${summary.mealCount} items)',
                          style: const TextStyle(
                            fontSize: 23,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (_selectedFilter == TimeFilter.day) ...[
                          const SizedBox(height: 8),
                          LinearProgressIndicator(
                            value: progress,
                            minHeight: 8,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ],
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _MacroBadge(
                              label: 'Protein',
                              grams: summary.protein,
                              targetGrams: _selectedFilter == TimeFilter.day
                                  ? _targets.targetProtein
                                  : null,
                              color: Colors.blue,
                            ),
                            _MacroBadge(
                              label: 'Carbs',
                              grams: summary.carbs,
                              targetGrams: _selectedFilter == TimeFilter.day
                                  ? _targets.targetCarbs
                                  : null,
                              color: Colors.orange,
                            ),
                            _MacroBadge(
                              label: 'Fat',
                              grams: summary.fat,
                              targetGrams: _selectedFilter == TimeFilter.day
                                  ? _targets.targetFat
                                  : null,
                              color: Colors.purple,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (_selectedFilter == TimeFilter.week)
                  WeeklyTrendChart(
                    allMeals: _allMeals,
                    dailyCalorieTarget: dailyGoal,
                  ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => _startFoodPhotoFlow(),
                        icon: const Icon(Icons.camera_alt),
                        label: const Text('Scan Photo'),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: _startBarcodeFlow,
                        icon: const Icon(Icons.qr_code_scanner),
                        label: const Text('Barcode'),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _openSearchAndPresets,
                        icon: const Icon(Icons.search),
                        label: const Text('Search'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                InkWell(
                  onTap: _startBarcodeFlow,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .secondaryContainer
                          .withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.qr_code_scanner,
                          size: 20,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'Tip: Use Barcode for packaged foods for exact net weight & label macros—use Search to 1-tap log saved favorites.',
                            style: TextStyle(fontSize: 12.5, height: 1.3),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  'Logged Entries',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                if (meals.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: Center(
                      child: Text(
                        'No meals logged for this period yet.\nTap Scan Photo, Barcode, or Search above.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                else
                  ...meals.map(
                    (meal) => Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        title: Text(
                          '${meal.name} (${meal.weightGrams.toStringAsFixed(0)}g)',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 4),
                            Text(
                              '${meal.calories.toStringAsFixed(0)} kcal • '
                              'P: ${meal.protein.toStringAsFixed(1)}g • '
                              'C: ${meal.carbs.toStringAsFixed(1)}g • '
                              'F: ${meal.fat.toStringAsFixed(1)}g',
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${meal.dataSource} • ${_formatTimestamp(meal.timestamp)}',
                              style: const TextStyle(fontSize: 11),
                            ),
                          ],
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.star_border, size: 20),
                              tooltip: 'Save to 1-Tap Favorites',
                              onPressed: () => _saveMealAsFavorite(meal),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, size: 20),
                              tooltip: 'Delete entry',
                              onPressed: () => _deleteEntry(meal),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (_isLoading)
          Container(
            color: Colors.black.withValues(alpha: 0.45),
            child: Center(
              child: Card(
                margin: const EdgeInsets.symmetric(horizontal: 32),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 16),
                      Text(
                        _loadingMessage,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _MacroBadge extends StatelessWidget {
  final String label;
  final double grams;
  final double? targetGrams;
  final Color color;

  const _MacroBadge({
    required this.label,
    required this.grams,
    this.targetGrams,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final valueText = targetGrams != null
        ? '${grams.toStringAsFixed(0)}/${targetGrams!.toStringAsFixed(0)}g'
        : '${grams.toStringAsFixed(1)}g';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          Text(
            valueText,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 15,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}