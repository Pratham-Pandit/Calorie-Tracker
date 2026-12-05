import 'package:flutter/material.dart';
import '../models/meal_entry.dart';
import 'veg_nonveg_indicator.dart';

class ScanResultSheet extends StatefulWidget {
  final List<MealEntry> detectedItems;

  const ScanResultSheet({
    super.key,
    required this.detectedItems,
  });

  @override
  State<ScanResultSheet> createState() => _ScanResultSheetState();
}

class _ScanResultSheetState extends State<ScanResultSheet> {
  late List<_EditableScanItem> _editableItems;

  @override
  void initState() {
    super.initState();
    _editableItems = widget.detectedItems
        .map((entry) => _EditableScanItem.fromEntry(entry))
        .toList();
  }

  @override
  void dispose() {
    for (final item in _editableItems) {
      item.controller.dispose();
    }
    super.dispose();
  }

  void _removeItem(int index) {
    final removed = _editableItems.removeAt(index);
    removed.controller.dispose();
    setState(() {});
  }

  void _stepCount(_EditableScanItem item, double delta) {
    final next = (item.currentCount + delta).clamp(0.5, 50.0);
    setState(() {
      item.currentCount = next;
      item.controller.text =
          next % 1 == 0 ? next.toInt().toString() : next.toStringAsFixed(1);
    });
  }

  void _onQuantityChanged(_EditableScanItem item, String raw) {
    final parsed = double.tryParse(raw.trim());
    if (parsed == null || parsed <= 0) return;
    setState(() {
      if (item.baseEntry.isCountBased) {
        item.currentCount = parsed;
      } else {
        item.currentGrams = parsed;
      }
    });
  }

  List<MealEntry> _buildFinalEntries() {
    return _editableItems.map((item) => item.toScaledEntry()).toList();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final finalEntries = _buildFinalEntries();
    final summary = MacroSummary.fromEntries(finalEntries);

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
                const Expanded(
                  child: Text(
                    'Verify Scanned Meal Items',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(null),
                ),
              ],
            ),
            const Text(
              'Confirm each food item is accurate, remove anything that should not be logged, or adjust counts/weights below.',
              style: TextStyle(fontSize: 12.5, color: Colors.black54),
            ),
            const SizedBox(height: 12),
            if (_editableItems.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(
                  child: Text(
                    'All scanned items were removed.\nTap Close to return without logging.',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            else
              ...List.generate(_editableItems.length, (index) {
                final item = _editableItems[index];
                final scaled = item.toScaledEntry();

                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            InkWell(
                              onTap: () {
                                setState(() => item.isVeg = !item.isVeg);
                              },
                              child: VegNonVegIndicator(isVeg: item.isVeg),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                scaled.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.delete_outline,
                                color: Colors.redAccent,
                              ),
                              tooltip: 'Remove wrong item',
                              onPressed: () => _removeItem(index),
                            ),
                          ],
                        ),
                        Text(
                          'Source: ${scaled.dataSource}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Colors.black54,
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (item.baseEntry.isCountBased)
                          Row(
                            children: [
                              const Text(
                                'Count:',
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(width: 8),
                              IconButton.outlined(
                                icon: const Icon(Icons.remove, size: 16),
                                onPressed: () => _stepCount(item, -1),
                              ),
                              SizedBox(
                                width: 58,
                                child: TextField(
                                  controller: item.controller,
                                  textAlign: TextAlign.center,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  onChanged: (v) => _onQuantityChanged(item, v),
                                  decoration: const InputDecoration(
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                    contentPadding: EdgeInsets.symmetric(
                                      vertical: 8,
                                      horizontal: 4,
                                    ),
                                  ),
                                ),
                              ),
                              IconButton.outlined(
                                icon: const Icon(Icons.add, size: 16),
                                onPressed: () => _stepCount(item, 1),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '${scaled.unitLabel}(s) (~${scaled.weightGrams.toStringAsFixed(0)}g)',
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                              ),
                            ],
                          )
                        else
                          Row(
                            children: [
                              SizedBox(
                                width: 125,
                                child: TextField(
                                  controller: item.controller,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  onChanged: (v) => _onQuantityChanged(item, v),
                                  decoration: const InputDecoration(
                                    labelText: 'Weight (g)',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              ActionChip(
                                label: const Text('-25g'),
                                onPressed: () {
                                  final next = (item.currentGrams - 25)
                                      .clamp(5.0, 2000.0);
                                  setState(() {
                                    item.currentGrams = next;
                                    item.controller.text =
                                        next.toStringAsFixed(0);
                                  });
                                },
                              ),
                              const SizedBox(width: 6),
                              ActionChip(
                                label: const Text('+25g'),
                                onPressed: () {
                                  final next = item.currentGrams + 25;
                                  setState(() {
                                    item.currentGrams = next;
                                    item.controller.text =
                                        next.toStringAsFixed(0);
                                  });
                                },
                              ),
                            ],
                          ),
                        const SizedBox(height: 10),
                        Text(
                          '${scaled.calories.toStringAsFixed(0)} kcal  •  '
                          'Protein: ${scaled.protein.toStringAsFixed(1)}g  •  '
                          'Carbs: ${scaled.carbs.toStringAsFixed(1)}g  •  '
                          'Fat: ${scaled.fat.toStringAsFixed(1)}g',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            if (_editableItems.isNotEmpty) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .primaryContainer
                      .withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Confirmed Total (${finalEntries.length} items): '
                  '${summary.calories.toStringAsFixed(0)} kcal  •  '
                  'P: ${summary.protein.toStringAsFixed(1)}g  •  '
                  'C: ${summary.carbs.toStringAsFixed(1)}g  •  '
                  'F: ${summary.fat.toStringAsFixed(1)}g',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(null),
                    child: const Text('Just Checking'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _editableItems.isEmpty
                        ? null
                        : () => Navigator.of(context).pop(finalEntries),
                    icon: const Icon(Icons.check),
                    label: const Text('Add to Today\'s Log'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EditableScanItem {
  final MealEntry baseEntry;
  final TextEditingController controller;
  double currentGrams;
  double currentCount;
  bool isVeg;

  _EditableScanItem({
    required this.baseEntry,
    required this.controller,
    required this.currentGrams,
    required this.currentCount,
    required this.isVeg,
  });

  factory _EditableScanItem.fromEntry(MealEntry entry) {
    final initialText = entry.isCountBased
        ? (entry.itemCount % 1 == 0
            ? entry.itemCount.toInt().toString()
            : entry.itemCount.toStringAsFixed(1))
        : entry.weightGrams.toStringAsFixed(0);

    return _EditableScanItem(
      baseEntry: entry,
      controller: TextEditingController(text: initialText),
      currentGrams: entry.weightGrams > 0 ? entry.weightGrams : 100.0,
      currentCount: entry.itemCount > 0 ? entry.itemCount : 1.0,
      isVeg: entry.isVeg,
    );
  }

  MealEntry toScaledEntry() {
    if (baseEntry.isCountBased) {
      final baseCount = baseEntry.itemCount > 0 ? baseEntry.itemCount : 1.0;
      final ratio = currentCount / baseCount;
      return baseEntry.copyWith(
        itemCount: currentCount,
        weightGrams: baseEntry.weightGrams * ratio,
        calories: baseEntry.calories * ratio,
        protein: baseEntry.protein * ratio,
        carbs: baseEntry.carbs * ratio,
        fat: baseEntry.fat * ratio,
        isVeg: isVeg,
      );
    }

    final baseGrams = baseEntry.weightGrams > 0 ? baseEntry.weightGrams : 100.0;
    final ratio = currentGrams / baseGrams;
    return baseEntry.copyWith(
      weightGrams: currentGrams,
      calories: baseEntry.calories * ratio,
      protein: baseEntry.protein * ratio,
      carbs: baseEntry.carbs * ratio,
      fat: baseEntry.fat * ratio,
      isVeg: isVeg,
    );
  }
}