import 'package:material_ui/material_ui.dart';
import '../services/user_profile_service.dart';

class MaintenanceCalculatorSheet extends StatefulWidget {
  final UserNutritionTargets initialTargets;

  const MaintenanceCalculatorSheet({
    super.key,
    required this.initialTargets,
  });

  @override
  State<MaintenanceCalculatorSheet> createState() =>
      _MaintenanceCalculatorSheetState();
}

class _MaintenanceCalculatorSheetState
    extends State<MaintenanceCalculatorSheet> {
  late BiologicalSex _sex;
  late ActivityLevel _activity;
  late FitnessGoal _goal;

  late TextEditingController _ageController;
  late TextEditingController _heightController;
  late TextEditingController _weightController;

  late TextEditingController _customKcalController;
  late TextEditingController _customProteinController;
  late TextEditingController _customCarbsController;
  late TextEditingController _customFatController;

  bool _manualOverride = false;
  late UserNutritionTargets _preview;

  @override
  void initState() {
    super.initState();
    final t = widget.initialTargets;
    _sex = t.sex;
    _activity = t.activityLevel;
    _goal = t.fitnessGoal;
    _preview = t;

    _ageController = TextEditingController(text: t.age.toString());
    _heightController =
        TextEditingController(text: t.heightCm.toStringAsFixed(0));
    _weightController =
        TextEditingController(text: t.weightKg.toStringAsFixed(1));

    _customKcalController =
        TextEditingController(text: t.targetCalories.toStringAsFixed(0));
    _customProteinController =
        TextEditingController(text: t.targetProtein.toStringAsFixed(0));
    _customCarbsController =
        TextEditingController(text: t.targetCarbs.toStringAsFixed(0));
    _customFatController =
        TextEditingController(text: t.targetFat.toStringAsFixed(0));
  }

  @override
  void dispose() {
    _ageController.dispose();
    _heightController.dispose();
    _weightController.dispose();
    _customKcalController.dispose();
    _customProteinController.dispose();
    _customCarbsController.dispose();
    _customFatController.dispose();
    super.dispose();
  }

  void _recalculate() {
    final age = int.tryParse(_ageController.text.trim()) ?? _preview.age;
    final height =
        double.tryParse(_heightController.text.trim()) ?? _preview.heightCm;
    final weight =
        double.tryParse(_weightController.text.trim()) ?? _preview.weightKg;

    if (age <= 0 || height <= 0 || weight <= 0) return;

    final updated = UserNutritionTargets.calculate(
      sex: _sex,
      age: age,
      heightCm: height,
      weightKg: weight,
      activityLevel: _activity,
      fitnessGoal: _goal,
    );

    setState(() {
      _preview = updated;
      if (!_manualOverride) {
        _customKcalController.text = updated.targetCalories.toStringAsFixed(0);
        _customProteinController.text =
            updated.targetProtein.toStringAsFixed(0);
        _customCarbsController.text = updated.targetCarbs.toStringAsFixed(0);
        _customFatController.text = updated.targetFat.toStringAsFixed(0);
      }
    });
  }

  void _saveAndClose() {
    _recalculate();
    UserNutritionTargets finalTargets = _preview;

    if (_manualOverride) {
      final kcal = double.tryParse(_customKcalController.text.trim()) ??
          _preview.targetCalories;
      final pro = double.tryParse(_customProteinController.text.trim()) ??
          _preview.targetProtein;
      final carbs = double.tryParse(_customCarbsController.text.trim()) ??
          _preview.targetCarbs;
      final fat = double.tryParse(_customFatController.text.trim()) ??
          _preview.targetFat;

      finalTargets = _preview.copyWithCustomMacros(
        targetCalories: kcal > 0 ? kcal : _preview.targetCalories,
        targetProtein: pro >= 0 ? pro : _preview.targetProtein,
        targetCarbs: carbs >= 0 ? carbs : _preview.targetCarbs,
        targetFat: fat >= 0 ? fat : _preview.targetFat,
      );
    }

    Navigator.of(context).pop(finalTargets);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, bottomInset + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Maintenance & Target Calculator',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SegmentedButton<BiologicalSex>(
              segments: const [
                ButtonSegment(
                  value: BiologicalSex.male,
                  icon: Icon(Icons.male, size: 18),
                  label: Text('Male'),
                ),
                ButtonSegment(
                  value: BiologicalSex.female,
                  icon: Icon(Icons.female, size: 18),
                  label: Text('Female'),
                ),
              ],
              selected: {_sex},
              onSelectionChanged: (selection) {
                setState(() => _sex = selection.first);
                _recalculate();
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ageController,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => _recalculate(),
                    decoration: const InputDecoration(
                      labelText: 'Age (yrs)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _heightController,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => _recalculate(),
                    decoration: const InputDecoration(
                      labelText: 'Height (cm)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _weightController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => _recalculate(),
                    decoration: const InputDecoration(
                      labelText: 'Weight (kg)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<ActivityLevel>(
              initialValue: _activity,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Activity Level',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: ActivityLevel.values
                  .map(
                    (level) => DropdownMenuItem(
                      value: level,
                      child: Text(
                        level.title,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (val) {
                if (val == null) return;
                setState(() => _activity = val);
                _recalculate();
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<FitnessGoal>(
              initialValue: _goal,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Goal Adjustment',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: FitnessGoal.values
                  .map(
                    (g) => DropdownMenuItem(
                      value: g,
                      child: Text(
                        g.label,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (val) {
                if (val == null) return;
                setState(() => _goal = val);
                _recalculate();
              },
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .primaryContainer
                    .withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'BMR: ${_preview.bmr.toStringAsFixed(0)} kcal/day',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      Text(
                        'Maintenance (TDEE): ${_preview.maintenanceCalories.toStringAsFixed(0)} kcal',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 16),
                  Text(
                    'Recommended Daily Target: ${_preview.targetCalories.toStringAsFixed(0)} kcal',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Protein: ${_preview.targetProtein.toStringAsFixed(0)}g  •  '
                    'Carbs: ${_preview.targetCarbs.toStringAsFixed(0)}g  •  '
                    'Fat: ${_preview.targetFat.toStringAsFixed(0)}g',
                    style: const TextStyle(fontSize: 13),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Custom Override Targets',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Manually fine-tune calories or macros instead of auto-calculated values',
                style: TextStyle(fontSize: 12),
              ),
              value: _manualOverride,
              onChanged: (val) => setState(() => _manualOverride = val),
            ),
            if (_manualOverride) ...[
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _customKcalController,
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
                      controller: _customProteinController,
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
                      controller: _customCarbsController,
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
                      controller: _customFatController,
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
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _saveAndClose,
              icon: const Icon(Icons.check),
              label: const Text('Save & Apply Daily Targets'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }
}