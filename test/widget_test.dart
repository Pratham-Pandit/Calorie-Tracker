import 'package:calorie_tracker/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Dashboard renders app title', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const CalorieTrackerApp());
    await tester.pumpAndSettle();
    expect(find.text('Calorie & Macro Tracker'), findsOneWidget);
  });
}