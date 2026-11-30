import 'package:material_ui/material_ui.dart';
import '../models/meal_entry.dart';

class ScanResultSheet extends StatelessWidget {
  final List<MealEntry> detectedItems;

  const ScanResultSheet({
    super.key,
    required this.detectedItems,
  });

  @override
  Widget build(BuildContext context) {
    final summary = MacroSummary.fromEntries(detectedItems);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Nutrition Breakdown',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(false),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _MacroStat(
                    label: 'Calories',
                    value: '${summary.calories.toStringAsFixed(0)} kcal',
                  ),
                  _MacroStat(
                    label: 'Protein',
                    value: '${summary.protein.toStringAsFixed(1)} g',
                  ),
                  _MacroStat(
                    label: 'Carbs',
                    value: '${summary.carbs.toStringAsFixed(1)} g',
                  ),
                  _MacroStat(
                    label: 'Fat',
                    value: '${summary.fat.toStringAsFixed(1)} g',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: detectedItems.length,
                separatorBuilder: (_, _) => const Divider(height: 12),
                itemBuilder: (context, index) {
                  final item = detectedItems[index];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${item.name} (${item.weightGrams.toStringAsFixed(0)}g)',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${item.calories.toStringAsFixed(0)} kcal • '
                        'P: ${item.protein.toStringAsFixed(1)}g • '
                        'C: ${item.carbs.toStringAsFixed(1)}g • '
                        'F: ${item.fat.toStringAsFixed(1)}g',
                        style: const TextStyle(fontSize: 13),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Source: ${item.dataSource}',
                        style: TextStyle(
                          fontSize: 11,
                          color: Theme.of(context).colorScheme.secondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Do you want to add this to today\'s calorie & macro count?',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('Just Checking'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => Navigator.of(context).pop(true),
                    icon: const Icon(Icons.add_task),
                    label: const Text('Add to Today'),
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

class _MacroStat extends StatelessWidget {
  final String label;
  final String value;

  const _MacroStat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    );
  }
}