import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'models/meal_entry.dart';
import 'screens/barcode_scanner_screen.dart';
import 'services/gemini_vision_service.dart';
import 'services/nutrition_api_service.dart';
import 'services/storage_service.dart';
import 'widgets/scan_result_sheet.dart';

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
  final StorageService _storageService = StorageService();
  final NutritionApiService _nutritionService = NutritionApiService();
  final GeminiVisionService _geminiService = GeminiVisionService();
  final ImagePicker _imagePicker = ImagePicker();

  List<MealEntry> _allMeals = [];
  TimeFilter _selectedFilter = TimeFilter.day;
  double _dailyCalorieGoal = 1800.0;
  bool _isLoading = false;
  String _loadingMessage = '';

  @override
  void initState() {
    super.initState();
    _loadMeals();
  }

  Future<void> _loadMeals() async {
    final meals = await _storageService.getAllMeals();
    if (!mounted) return;
    setState(() {
      _allMeals = meals;
    });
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

  Future<void> _startFoodPhotoFlow() async {
    final ImageSource? source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.camera_alt),
                title: const Text('Take Food Photo (Camera)'),
                subtitle: const Text('Best on Android phone'),
                onTap: () => Navigator.of(context).pop(ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library),
                title: const Text('Upload Food Image (Gallery / PC)'),
                subtitle: const Text('Works on both phone and laptop'),
                onTap: () => Navigator.of(context).pop(ImageSource.gallery),
              ),
            ],
          ),
        );
      },
    );

    if (source == null) return;

    try {
      final XFile? pickedFile = await _imagePicker.pickImage(
        source: source,
        maxWidth: 800,
        imageQuality: 75,
      );

      if (pickedFile == null) return;

      setState(() {
        _isLoading = true;
        _loadingMessage = 'Analyzing food & verifying with USDA database...';
      });

      final bytes = await pickedFile.readAsBytes();
      final mimeType = _detectMimeType(pickedFile);

      final detectedItems = await _geminiService.analyzeFoodImage(
        imageBytes: bytes,
        mimeType: mimeType,
      );

      if (!mounted) return;
      setState(() => _isLoading = false);

      if (detectedItems.isEmpty) {
        _showMessage('No food items detected in that image. Try a clearer photo.');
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
        _loadingMessage = 'Looking up barcode $barcode in Open Food Facts...';
      });

      final productEntry = await _nutritionService.lookupBarcode(barcode);

      if (!mounted) return;
      setState(() => _isLoading = false);

      if (productEntry == null) {
        final customEntry = await _promptCustomProductForBarcode(barcode);
        if (customEntry != null) {
          await _confirmAndSaveItems([customEntry]);
        }
        return;
      }

      await _confirmAndSaveItems([productEntry]);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showMessage('Barcode lookup error: $e');
    }
  }

  Future<MealEntry?> _promptCustomProductForBarcode(String barcode) async {
    final nameController = TextEditingController(text: 'Creatine Monohydrate');
    final gramsController = TextEditingController(text: '5');
    final kcalController = TextEditingController(text: '0');
    final proteinController = TextEditingController(text: '0');
    final carbsController = TextEditingController(text: '0');
    final fatController = TextEditingController(text: '0');

    final MealEntry? entry = await showDialog<MealEntry>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Product Not in Database'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Barcode $barcode is not indexed in Open Food Facts yet. Enter the label details per serving:',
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
                final grams = double.tryParse(gramsController.text.trim()) ?? 5.0;
                final kcal = double.tryParse(kcalController.text.trim()) ?? 0.0;
                final pro = double.tryParse(proteinController.text.trim()) ?? 0.0;
                final carbs = double.tryParse(carbsController.text.trim()) ?? 0.0;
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

  Future<void> _editDailyGoal() async {
    final controller = TextEditingController(
      text: _dailyCalorieGoal.toStringAsFixed(0),
    );

    final double? updatedGoal = await showDialog<double>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Daily Calorie Target'),
          content: TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Target (kcal)',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final val = double.tryParse(controller.text.trim());
                if (val != null && val > 0) {
                  Navigator.of(context).pop(val);
                }
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );

    controller.dispose();
    if (updatedGoal != null && mounted) {
      setState(() => _dailyCalorieGoal = updatedGoal);
    }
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
    final progress = (summary.calories / _dailyCalorieGoal).clamp(0.0, 1.0);

    return Stack(
      children: [
        Scaffold(
          appBar: AppBar(
            title: const Text('Calorie & Macro Tracker'),
            actions: [
              IconButton(
                icon: const Icon(Icons.tune),
                tooltip: 'Set Daily Calorie Target',
                onPressed: _editDailyGoal,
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
                            Text(
                              '${summary.mealCount} items',
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.secondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _selectedFilter == TimeFilter.day
                              ? '${summary.calories.toStringAsFixed(0)} / ${_dailyCalorieGoal.toStringAsFixed(0)} kcal'
                              : '${summary.calories.toStringAsFixed(0)} kcal total',
                          style: const TextStyle(
                            fontSize: 24,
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
                              color: Colors.blue,
                            ),
                            _MacroBadge(
                              label: 'Carbs',
                              grams: summary.carbs,
                              color: Colors.orange,
                            ),
                            _MacroBadge(
                              label: 'Fat',
                              grams: summary.fat,
                              color: Colors.purple,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _startFoodPhotoFlow,
                        icon: const Icon(Icons.camera_alt),
                        label: const Text('Scan Food Photo'),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: _startBarcodeFlow,
                        icon: const Icon(Icons.qr_code_scanner),
                        label: const Text('Scan Barcode'),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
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
                        'No meals logged for this period yet.\nTap a scan button above to analyze a food or product.',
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
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline),
                          tooltip: 'Delete entry',
                          onPressed: () => _deleteEntry(meal),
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
  final Color color;

  const _MacroBadge({
    required this.label,
    required this.grams,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          Text(
            '${grams.toStringAsFixed(1)}g',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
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