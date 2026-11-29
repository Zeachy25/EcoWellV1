import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../features/map/domain/green_space.dart';
import '../logger.dart';

/// Shows phone notifications (for example "You have arrived at ...") and
/// reports taps back to the app.
///
/// Written for flutter_local_notifications 22.x (named parameters).
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  final StreamController<String> _taps = StreamController<String>.broadcast();

  /// Payloads of notifications the user tapped: "arrival:placeId" or
  /// "exit:placeId".
  Stream<String> get taps => _taps.stream;

  bool _ready = false;

  /// Reminders follow Philippine time, whatever zone the phone is set to.
  static tz.Location get manila => tz.getLocation('Asia/Manila');

  Future<void> init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null && payload.isNotEmpty) _taps.add(payload);
      },
    );
    _ready = true;
  }

  /// Android 13+ asks the user for permission. Returns true if allowed.
  Future<bool> requestPermission() async {
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      return await android?.requestNotificationsPermission() ?? true;
    } catch (e) {
      logDebug('Notification permission error: $e');
      return false;
    }
  }

  static const _arrivalDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      'arrivals',
      'Arrival alerts',
      channelDescription:
          'Tells you when EcoWell detects that you arrived at a green space.',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  int _idFor(GreenSpace s) => s.id.hashCode & 0x7fffffff;

  Future<void> showArrival(GreenSpace space) async {
    if (!_ready) return;
    try {
      await _plugin.show(
        id: _idFor(space),
        title: 'You have arrived at ${space.name}',
        body: 'Tap to start your check-in.',
        notificationDetails: _arrivalDetails,
        payload: 'arrival:${space.id}',
      );
    } catch (e) {
      logDebug('Could not show arrival notification: $e');
    }
  }

  Future<void> showExit(GreenSpace space) async {
    if (!_ready) return;
    try {
      await _plugin.show(
        id: _idFor(space),
        title: 'Leaving ${space.name}?',
        body: 'Tap to finish your visit and see your Stress Reduction Score.',
        notificationDetails: _arrivalDetails,
        payload: 'exit:${space.id}',
      );
    } catch (e) {
      logDebug('Could not show exit notification: $e');
    }
  }

  static const _reminderDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      'reminders',
      'Reminders',
      channelDescription:
          'Visit reminders, streak reminders and gentle check-ins. '
          'Turn them off or set quiet hours in EcoWell Settings.',
    ),
  );

  /// Schedules a reminder at [at] (Philippine time). With [daily] it
  /// repeats every day at that time. Uses inexact timing, which needs no
  /// special permission and is kind to the battery.
  Future<void> scheduleReminder({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime at,
    bool daily = false,
    String? payload,
  }) async {
    if (!_ready) return;
    try {
      await _plugin.zonedSchedule(
        id: id,
        scheduledDate: at,
        notificationDetails: _reminderDetails,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: title,
        body: body,
        payload: payload,
        matchDateTimeComponents: daily ? DateTimeComponents.time : null,
      );
    } catch (e) {
      logDebug('Could not schedule reminder $id: $e');
    }
  }

  Future<void> cancelReminder(int id) async {
    if (!_ready) return;
    try {
      await _plugin.cancel(id: id);
    } catch (e) {
      logDebug('Could not cancel reminder $id: $e');
    }
  }

  /// Removes EcoWell's alerts from the notification shade.
  Future<void> cancelAll() async {
    if (!_ready) return;
    try {
      await _plugin.cancelAll();
    } catch (e) {
      logDebug('Could not clear notifications: $e');
    }
  }
}
