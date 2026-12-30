import 'dart:async';
import 'dart:io';
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../features/map/domain/green_space.dart';
import '../../features/visit/data/recent_visits.dart';
import '../logger.dart';

/// A tap on an EcoWell notification: its [payload] ("arrival:placeId",
/// "exit:placeId", ...) and which button was used ([action] is null for the
/// notification itself).
class NotificationTap {
  const NotificationTap(this.payload, {this.action});
  final String payload;
  final String? action;
}

/// The arrival notification's buttons.
const arrivalCheckInAction = 'check_in';
const arrivalLaterAction = 'later';

/// "LATER" on the arrival notification. Android runs this without opening
/// EcoWell, in a separate background isolate: it only saves the choice so
/// the arrival pop-up does not come back when the app is opened.
@pragma('vm:entry-point')
Future<void> onBackgroundNotificationAction(NotificationResponse r) async {
  final payload = r.payload ?? '';
  if (r.actionId != arrivalLaterAction || !payload.startsWith('arrival:')) {
    return;
  }
  try {
    DartPluginRegistrant.ensureInitialized();
    await RecentVisits.markLaterInBackground(payload.substring(8));
  } catch (_) {}
}

/// Shows phone notifications (for example "You made it to ...") and
/// reports taps back to the app.
///
/// Written for flutter_local_notifications 22.x (named parameters).
class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  final _taps = StreamController<NotificationTap>.broadcast();

  /// Notifications (or their buttons) the user tapped.
  Stream<NotificationTap> get taps => _taps.stream;

  bool _ready = false;
  NotificationTap? _launchTap;

  /// The notification that started EcoWell (once; null afterwards).
  NotificationTap? takeLaunchTap() {
    final tap = _launchTap;
    _launchTap = null;
    return tap;
  }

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
        if (payload == null || payload.isEmpty) return;
        _taps.add(NotificationTap(payload, action: response.actionId));
      },
      onDidReceiveBackgroundNotificationResponse:
          onBackgroundNotificationAction,
    );
    _ready = true;
    // EcoWell was started by tapping one of its notifications.
    try {
      final launch = await _plugin.getNotificationAppLaunchDetails();
      final r = launch?.notificationResponse;
      if (launch?.didNotificationLaunchApp == true &&
          r?.payload != null &&
          r!.payload!.isNotEmpty) {
        _launchTap = NotificationTap(r.payload!, action: r.actionId);
      }
    } catch (e) {
      logDebug('Notification launch details: $e');
    }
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

  static const _arrivalChannel = 'arrivals';
  static const _arrivalChannelName = 'Arrival alerts';
  static const _arrivalChannelText =
      'Tells you when EcoWell detects that you arrived at a green space.';

  static const _arrivalDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      _arrivalChannel,
      _arrivalChannelName,
      channelDescription: _arrivalChannelText,
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  int _idFor(GreenSpace s) => s.id.hashCode & 0x7fffffff;

  /// "You made it to ...!" with CHECK IN and LATER. High importance, so it
  /// drops down from the top over other apps and rings; on the lock screen
  /// it shows with the same buttons. The place photo shows on the right
  /// when it can be loaded within a few seconds.
  Future<void> showArrival(GreenSpace space) async {
    if (!_ready) return;
    final photo = await _placePhoto(space);
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _arrivalChannel,
        _arrivalChannelName,
        channelDescription: _arrivalChannelText,
        importance: Importance.high,
        priority: Priority.high,
        category: AndroidNotificationCategory.recommendation,
        visibility: NotificationVisibility.public,
        largeIcon: photo == null ? null : FilePathAndroidBitmap(photo),
        actions: const [
          AndroidNotificationAction(
            arrivalCheckInAction,
            'CHECK IN',
            showsUserInterface: true,
            cancelNotification: true,
          ),
          AndroidNotificationAction(
            arrivalLaterAction,
            'LATER',
            cancelNotification: true,
          ),
        ],
      ),
    );
    try {
      await _plugin.show(
        id: _idFor(space),
        title: 'You made it to ${space.name}!',
        body: "Before you explore, let's check in.",
        notificationDetails: details,
        payload: 'arrival:${space.id}',
      );
    } catch (e) {
      logDebug('Could not show arrival notification: $e');
    }
  }

  /// Removes the arrival / leaving alert for [placeId] only (reminders and
  /// other alerts stay).
  Future<void> cancelFor(String placeId) async {
    if (!_ready) return;
    try {
      await _plugin.cancel(id: placeId.hashCode & 0x7fffffff);
    } catch (e) {
      logDebug('Could not clear the alert: $e');
    }
  }

  /// The place photo as a file for the notification, downloaded once per
  /// place. Null when there is none or it takes too long.
  Future<String?> _placePhoto(GreenSpace space) async {
    final url = space.photoUrl;
    if (url == null || url.isEmpty) return null;
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/arrival_${_idFor(space)}.img');
      if (await file.exists() && await file.length() > 0) return file.path;
      final res = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 4));
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) return null;
      await file.writeAsBytes(res.bodyBytes, flush: true);
      return file.path;
    } catch (e) {
      logDebug('Arrival photo not loaded: $e');
      return null;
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
          'Turn them off in EcoWell Settings.',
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

  /// Whether the reminder [id] is waiting to be shown.
  Future<bool> isScheduled(int id) async {
    if (!_ready) return false;
    try {
      final waiting = await _plugin.pendingNotificationRequests();
      return waiting.any((r) => r.id == id);
    } catch (e) {
      logDebug('Could not read the scheduled reminders: $e');
      return false;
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