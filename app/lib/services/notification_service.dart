import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Одно запланированное уведомление.
class PlannedNotification {
  final int id;
  final DateTime at;
  final String title;
  final String body;
  const PlannedNotification(this.id, this.at, this.title, this.body);
}

/// Локальные уведомления (без своего push-сервера). Планируются при уходе
/// приложения в фон и снимаются при возвращении.
class NotificationService {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  bool get ready => _ready;

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'decisions',
      'Решения',
      channelDescription: 'Событие ждёт вашего решения',
      importance: Importance.high,
      priority: Priority.high,
    ),
    iOS: DarwinNotificationDetails(),
  );

  Future<void> init() async {
    if (_ready) return;
    try {
      tzdata.initializeTimeZones();
      try {
        final info = await FlutterTimezone.getLocalTimezone();
        tz.setLocalLocation(tz.getLocation(info.identifier));
      } catch (_) {
        // оставляем UTC: время уведомлений всё равно считается от абсолютного момента
      }
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
      );
      _ready = true;
    } catch (e) {
      debugPrint('Уведомления недоступны: $e');
    }
  }

  /// Запрос разрешения (Android 13+, iOS). Вызывается из экрана расписания.
  Future<bool> requestPermission() async {
    if (!_ready || kIsWeb) return false;
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (android != null) {
        return await android.requestNotificationsPermission() ?? false;
      }
      final ios = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      if (ios != null) {
        return await ios.requestPermissions(alert: true, badge: true, sound: true) ?? false;
      }
    } catch (e) {
      debugPrint('Разрешение на уведомления: $e');
    }
    return false;
  }

  Future<void> replaceAll(List<PlannedNotification> list) async {
    if (!_ready || kIsWeb) return;
    try {
      await _plugin.cancelAll();
      final now = DateTime.now();
      for (final n in list) {
        if (!n.at.isAfter(now)) continue;
        await _plugin.zonedSchedule(
          id: n.id,
          scheduledDate: tz.TZDateTime.from(n.at, tz.local),
          notificationDetails: _details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          title: n.title,
          body: n.body,
        );
      }
    } catch (e) {
      debugPrint('Не удалось запланировать уведомления: $e');
    }
  }

  Future<void> cancelAll() async {
    if (!_ready || kIsWeb) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {}
  }
}
