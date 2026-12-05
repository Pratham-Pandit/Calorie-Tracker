import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/meal_entry.dart';
import 'user_profile_service.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized || kIsWeb) return;

    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidSettings);

    await _plugin.initialize(initSettings);

    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.requestNotificationsPermission();

    _initialized = true;
  }

  String _todayLedgerKey() {
    final now = DateTime.now();
    return 'macro_notif_milestones_${now.year}_${now.month}_${now.day}';
  }

  Future<void> evaluateAndNotify({
    required MacroSummary todaySummary,
    required UserNutritionTargets targets,
  }) async {
    if (kIsWeb) return;
    if (!_initialized) {
      await init();
    }

    final prefs = await SharedPreferences.getInstance();
    final ledgerKey = _todayLedgerKey();
    final sentMilestones =
        (prefs.getStringList(ledgerKey) ?? []).toSet();

    final metrics = [
      _MetricCheck(
        key: 'calories',
        label: 'Calories',
        current: todaySummary.calories,
        limit: targets.targetCalories,
        unit: 'kcal',
      ),
      _MetricCheck(
        key: 'protein',
        label: 'Protein',
        current: todaySummary.protein,
        limit: targets.targetProtein,
        unit: 'g',
      ),
      _MetricCheck(
        key: 'carbs',
        label: 'Carbs',
        current: todaySummary.carbs,
        limit: targets.targetCarbs,
        unit: 'g',
      ),
      _MetricCheck(
        key: 'fat',
        label: 'Fat',
        current: todaySummary.fat,
        limit: targets.targetFat,
        unit: 'g',
      ),
    ];

    int notifId = DateTime.now().millisecondsSinceEpoch.remainder(100000);
    bool ledgerChanged = false;

    for (final m in metrics) {
      if (m.limit <= 0) continue;
      final pct = (m.current / m.limit) * 100.0;

      if (pct > 100.0) {
        final overBy = m.current - m.limit;
        await _showAndroidNotification(
          id: notifId++,
          title: 'Limit Exceeded: ${m.label}',
          body:
              '${m.label} reached ${m.current.toStringAsFixed(0)} ${m.unit} '
              '(${overBy.toStringAsFixed(0)} ${m.unit} over your ${m.limit.toStringAsFixed(0)} ${m.unit} daily target).',
          isWarning: true,
        );
        sentMilestones.add('${m.key}_50');
        sentMilestones.add('${m.key}_75');
        sentMilestones.add('${m.key}_100');
        ledgerChanged = true;
      } else if (pct >= 75.0 && !sentMilestones.contains('${m.key}_75')) {
        await _showAndroidNotification(
          id: notifId++,
          title: '75% Milestone: ${m.label}',
          body:
              'You have completed ${pct.toStringAsFixed(0)}% of your daily ${m.label} target '
              '(${m.current.toStringAsFixed(0)} / ${m.limit.toStringAsFixed(0)} ${m.unit}).',
          isWarning: false,
        );
        sentMilestones.add('${m.key}_50');
        sentMilestones.add('${m.key}_75');
        ledgerChanged = true;
      } else if (pct >= 50.0 && !sentMilestones.contains('${m.key}_50')) {
        await _showAndroidNotification(
          id: notifId++,
          title: '50% Milestone: ${m.label}',
          body:
              'Halfway there! ${m.label} is at ${pct.toStringAsFixed(0)}% '
              '(${m.current.toStringAsFixed(0)} / ${m.limit.toStringAsFixed(0)} ${m.unit}).',
          isWarning: false,
        );
        sentMilestones.add('${m.key}_50');
        ledgerChanged = true;
      }
    }

    if (ledgerChanged) {
      await prefs.setStringList(ledgerKey, sentMilestones.toList());
    }
  }

  Future<void> _showAndroidNotification({
    required int id,
    required String title,
    required String body,
    required bool isWarning,
  }) async {
    final androidDetails = AndroidNotificationDetails(
      isWarning ? 'macro_limit_alerts' : 'macro_milestone_alerts',
      isWarning ? 'Macro Limit Alerts' : 'Macro Milestone Alerts',
      channelDescription:
          'Notifications for 50%, 75%, and exceeded daily macro targets',
      importance: isWarning ? Importance.high : Importance.defaultImportance,
      priority: isWarning ? Priority.high : Priority.defaultPriority,
    );

    await _plugin.show(
      id,
      title,
      body,
      NotificationDetails(android: androidDetails),
    );
  }
}

class _MetricCheck {
  final String key;
  final String label;
  final double current;
  final double limit;
  final String unit;

  const _MetricCheck({
    required this.key,
    required this.label,
    required this.current,
    required this.limit,
    required this.unit,
  });
}