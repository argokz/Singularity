import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../core/l10n.dart';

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
  int _revision = 0;
  Future<void> _operations = Future<void>.value();
  bool get ready => _ready;

  static NotificationDetails get _details => NotificationDetails(
    android: AndroidNotificationDetails(
      'decisions',
      tr('Решения', 'Decisions'),
      channelDescription: tr('Событие ждёт вашего решения', 'An event awaits your decision'),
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
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null) {
        return await android.requestNotificationsPermission() ?? false;
      }
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      if (ios != null) {
        return await ios.requestPermissions(
              alert: true,
              badge: true,
              sound: true,
            ) ??
            false;
      }
    } catch (e) {
      debugPrint('Разрешение на уведомления: $e');
    }
    return false;
  }

  Future<bool> requestPreciseTiming() async {
    if (!_ready || kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return false;
    }
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return false;
    try {
      if (await android.canScheduleExactNotifications() == true) return true;
      await android.requestExactAlarmsPermission();
      return await android.canScheduleExactNotifications() == true;
    } catch (e) {
      debugPrint('Точное время уведомлений: $e');
      return false;
    }
  }

  Future<bool> _canScheduleExactly() async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.canScheduleExactNotifications() ==
          true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _schedule(
    PlannedNotification notice,
    AndroidScheduleMode mode,
  ) => _plugin.zonedSchedule(
    id: notice.id,
    scheduledDate: tz.TZDateTime.from(notice.at, tz.local),
    notificationDetails: _details,
    androidScheduleMode: mode,
    title: notice.title,
    body: notice.body,
  );

  Future<void> replaceAll(List<PlannedNotification> list) {
    if (!_ready || kIsWeb) return Future<void>.value();
    final revision = ++_revision;
    return _operations = _operations.then((_) => _replace(list, revision));
  }

  Future<void> _replace(List<PlannedNotification> list, int revision) async {
    if (revision != _revision) return;
    try {
      await _plugin.cancelAll();
      final now = DateTime.now();
      var exact = await _canScheduleExactly();
      for (final n in list) {
        if (revision != _revision) return;
        if (!n.at.isAfter(now)) continue;
        try {
          await _schedule(
            n,
            exact
                ? AndroidScheduleMode.exactAllowWhileIdle
                : AndroidScheduleMode.inexactAllowWhileIdle,
          );
        } on PlatformException catch (error) {
          if (!exact || error.code != 'exact_alarms_not_permitted') rethrow;
          exact = false;
          await _schedule(n, AndroidScheduleMode.inexactAllowWhileIdle);
        }
      }
    } catch (e) {
      debugPrint('Не удалось запланировать уведомления: $e');
    }
  }

  Future<void> cancelAll() {
    if (!_ready || kIsWeb) return Future<void>.value();
    ++_revision;
    return _operations = _operations.then((_) async {
      try {
        await _plugin.cancelAll();
      } catch (e) {
        debugPrint('Не удалось отменить уведомления: $e');
      }
    });
  }
}
