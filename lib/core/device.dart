import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/timezone.dart' as tz;

import '../ui/avatar_art.dart';
import 'calendar.dart';
import 'desk.dart';
import 'destination.dart';
import 'domain.dart';
import 'inbox.dart';
import 'model.dart';
import 'reminder_scheduler.dart';
import 'reminders.dart';
import 'widget_snapshot.dart';
import 'cloud_avatar.dart';

class DeviceServices {
  final notifications = FlutterLocalNotificationsPlugin();
  static const widgetChannel = MethodChannel('miyori/widgets');
  String? _widgetState;
  late final _scheduler = ReminderScheduler(_PluginNotifier(notifications));

  /// The phone's notification permission as last checked; null until known
  /// or on platforms without local notifications. Screens read it to explain
  /// why a capsule will open without a notice.
  final reminderAccess = ValueNotifier<bool?>(null);
  (int, bool)? _badgeState;

  /// Synced unread notices from the cloud inbox for the launcher badge. The
  /// app sets this to the signed-in account's summary; null in guest mode.
  ({int count, Set<String> events})? Function()? remoteUnread;

  /// Cloud data for the widget snapshot, null when not paired.
  CloudWidgetFeed? Function()? cloudFeed;
  static const _activityNotification = 1200;
  Future<void>? _updating;
  bool _needsRefresh = false;
  bool initialized = false;
  final _memoryArt = <String, String>{};
  String? _avatarArtKey, _avatarArt, _avatarHugKey, _avatarHug;

  Future<String?> initialize(void Function(String) callback) async {
    if (!Platform.isAndroid && !Platform.isIOS && !onPc) return null;
    initializeCalendarZones();
    await reloadTimezone();
    final vietnamese = Platform.localeName.startsWith('vi');
    DarwinNotificationCategory category(String id, ReminderCategory kind) {
      final action = reminderAction(kind, vietnamese: vietnamese);
      return DarwinNotificationCategory(
        id,
        actions: [
          DarwinNotificationAction.plain(
            action.id,
            action.label,
            options: {DarwinNotificationActionOption.foreground},
          ),
        ],
      );
    }

    await notifications.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings(
          '@drawable/ic_miyori_notification',
        ),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
          notificationCategories: [
            category(reminderCategoryId, ReminderCategory.calendar),
            category(checkinCategoryId, ReminderCategory.checkin),
          ],
        ),
        // The GUID is in the Store package too (msix_config) and never
        // changes: Windows finds the app of an old notice by it.
        windows: const WindowsInitializationSettings(
          appName: 'Miyori',
          appUserModelId: 'WinkaStudio.Miyori',
          guid: '8c2f5b0e-3a94-4d1b-9d57-6f0b1ae4c7d3',
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        final value = notificationLink(response.payload, response.actionId);
        if (value != null) callback(value);
      },
    );
    initialized = true;
    final launch = await notifications.getNotificationAppLaunchDetails();
    final response = launch?.notificationResponse;
    return launch?.didNotificationLaunchApp == true
        ? notificationLink(response?.payload, response?.actionId)
        : null;
  }

  Future<void> reloadTimezone() async {
    if (!Platform.isAndroid && !Platform.isIOS && !onPc) return;
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
      _scheduler.reset();
    } catch (_) {}
  }

  Future<bool> permissionGranted() async {
    if (!initialized) return false;
    // Windows asks nobody: notices are on until they are turned off in its
    // own Settings, which an app cannot read.
    if (onPc) return true;
    if (Platform.isAndroid) {
      final android = notifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      return await android?.areNotificationsEnabled() ?? false;
    }
    final ios = notifications
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    final permission = await ios?.checkPermissions();
    return permission?.isEnabled == true ||
        permission?.isProvisionalEnabled == true;
  }

  Future<bool> requestPermission() async {
    if (!initialized) return false;
    if (onPc) return true;
    if (Platform.isAndroid) {
      return await notifications
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.requestNotificationsPermission() ??
          false;
    }
    return await notifications
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.requestPermissions(alert: true, sound: true) ??
        false;
  }

  /// Android's own page for this app's notifications: after two refusals the
  /// system never shows its question again.
  Future<void> openNotificationSettings() =>
      const MethodChannel('miyori/launcher')
          .invokeMethod<void>('notificationSettings');

  Future<void> update(World world) {
    if (!Platform.isIOS && !Platform.isAndroid && !onPc) return Future.value();
    _needsRefresh = true;
    return _updating ??= _refresh(world).whenComplete(() => _updating = null);
  }

  Future<void> _refresh(World world) async {
    while (_needsRefresh) {
      _needsRefresh = false;
      final now = DateTime.now();
      if (!onPc) await _widgets(world, now);
      if (!initialized) continue;
      try {
        final enabled = await permissionGranted();
        reminderAccess.value = enabled;
        final vietnamese = (world.language ?? Platform.localeName).startsWith(
          'vi',
        );
        if (Platform.isAndroid) {
          await _activityBadge(world, enabled, vietnamese);
        }
        await _scheduler.apply(
          planReminders(
            world,
            now,
            permitted: enabled,
            zone: tz.local.name,
            locale: Platform.localeName,
          ),
        );
      } catch (_) {
        // Device delivery remains optional when permissions or scheduling fail.
      }
    }
  }

  Future<void> _activityBadge(
    World world,
    bool allowed,
    bool vietnamese,
  ) async {
    final remote = remoteUnread?.call();
    final count = launcherUnread(
      world,
      allowed: allowed,
      remoteCount: remote?.count ?? 0,
      remoteEvents: remote?.events ?? const {},
    );
    final state = (count, vietnamese);
    if (state == _badgeState) return;
    try {
      if (count == 0) {
        await notifications.cancel(id: _activityNotification);
      } else {
        await notifications.show(
          id: _activityNotification,
          title: 'Miyori',
          body: vietnamese
              ? 'Có cập nhật chưa đọc.'
              : 'You have unread updates.',
          notificationDetails: NotificationDetails(
            android: AndroidNotificationDetails(
              'miyori_imported_activity',
              vietnamese ? 'Cập nhật chưa đọc' : 'Unread activity',
              importance: Importance.low,
              priority: Priority.low,
              playSound: false,
              enableVibration: false,
              showWhen: false,
              visibility: NotificationVisibility.secret,
              number: count,
            ),
          ),
          payload: AppDestination(
            Destination.activity,
            space: world.space?.id,
          ).link,
        );
      }
      _badgeState = state;
    } catch (_) {
      // Reminders remain independent from the launcher's activity indicator.
    }
  }

  Future<void> _widgets(World world, DateTime now) async {
    final pictures = await _widgetPictures(world, now);
    final snapshot = jsonEncode(
      widgetSnapshot(world, now, pictures: pictures, cloud: cloudFeed?.call()),
    );
    if (snapshot == _widgetState) return;
    try {
      await widgetChannel.invokeMethod<void>('update', {'snapshot': snapshot});
      _widgetState = snapshot;
    } catch (_) {
      // A widget refresh can be retried without changing reminders.
    }
  }

  Future<Map<String, String>> _widgetPictures(World world, DateTime now) async {
    if (!widgetVisualsAllowed(world)) {
      _memoryArt.clear();
      _avatarArtKey = _avatarArt = null;
      return {};
    }
    final entries =
        Platform.isAndroid && world.preferences['widgetMemoryRotate'] == true
        ? widgetMemoryRotation(widgetMemories(world))
        : [?widgetMemory(world, now)];
    final sources = {
      for (final entry in entries) entry.id: ?entry.media.firstOrNull,
    };
    final names = sources.values.toSet();
    _memoryArt.removeWhere((name, _) => !names.contains(name));
    for (final name in names) {
      if (_memoryArt.containsKey(name)) continue;
      try {
        final thumb = world.vault.thumbnail(name);
        if (!await thumb.exists()) continue;
        final decoded = await ui.instantiateImageCodec(
          await thumb.readAsBytes(),
          targetWidth: 128,
          allowUpscaling: false,
        );
        try {
          final image = await _encodeWidgetImage(
            (await decoded.getNextFrame()).image,
            maxBytes: 72 * 1024,
          );
          if (image != null) _memoryArt[name] = image;
        } finally {
          decoded.dispose();
        }
      } catch (_) {
        // Missing or corrupt previews leave the text widget usable.
      }
    }
    final mine = Json.from(myAvatar(world) ?? {});
    final theirs = Json.from(partnerAvatar(world) ?? {'clothes': 1, 'skin': 2});
    final pose = world.preferences['widgetAvatarPose'] as String? ?? 'Hugging';
    final style = jsonEncode([mine, theirs, pose]);
    if (style != _avatarArtKey) {
      try {
        _avatarArt = await _encodeWidgetImage(
          await renderAvatarImage(mine, theirs, pose, size: 144),
        );
        _avatarArtKey = _avatarArt == null ? null : style;
      } catch (_) {
        _avatarArt = _avatarArtKey = null;
      }
    }
    // The hug the widget plays when tapped (in place, no app).
    final hugKey = jsonEncode([mine, theirs, 'Big hug']);
    if (hugKey != _avatarHugKey) {
      try {
        _avatarHug = await _encodeWidgetImage(
          await renderAvatarImage(mine, theirs, 'Big hug', size: 144),
        );
        _avatarHugKey = _avatarHug == null ? null : hugKey;
      } catch (_) {
        _avatarHug = _avatarHugKey = null;
      }
    }
    return {
      for (final entry in sources.entries)
        'memory/${entry.key}': ?_memoryArt[entry.value],
      if (_avatarArt case final String image) 'avatar': image,
      if (_avatarHug case final String image) 'avatarHug': image,
    };
  }

  Future<String?> _encodeWidgetImage(
    ui.Image image, {
    int maxBytes = 100 * 1024,
  }) async {
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null || data.lengthInBytes > maxBytes) return null;
      return base64Encode(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  }
}

/// Schedules [ReminderPlan] items with flutter_local_notifications. Alarms
/// are absolute instants, and the plugin's boot receiver restores them after
/// a reboot, so a capsule notice arrives while the app is closed.
class _PluginNotifier implements ReminderNotifier {
  _PluginNotifier(this.notifications);
  final FlutterLocalNotificationsPlugin notifications;

  @override
  Future<void> cancelPending() async {
    if (!onPc) return notifications.cancelAllPendingNotifications();
    // Windows' side of the plugin has no such call.
    for (final item in await notifications.pendingNotificationRequests()) {
      await notifications.cancel(id: item.id);
    }
  }

  @override
  Future<void> cancelDelivered() => notifications.cancelAll();

  @override
  Future<Set<int>> waiting() async => {
    for (final item in await notifications.pendingNotificationRequests())
      item.id,
  };

  @override
  Future<void> show(PlannedReminder item, ReminderPlan plan) =>
      notifications.show(
        id: item.id,
        title: item.title,
        body: item.body,
        payload: item.payload,
        notificationDetails: _details(item, plan),
      );

  @override
  Future<void> schedule(PlannedReminder item, ReminderPlan plan) =>
      notifications.zonedSchedule(
        id: item.id,
        scheduledDate: reminderTime(item.reminder.at, tz.local),
        notificationDetails: _details(item, plan),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: item.title,
        body: item.body,
        payload: item.payload,
      );

  NotificationDetails _details(
    PlannedReminder item,
    ReminderPlan plan,
  ) => NotificationDetails(
    android: AndroidNotificationDetails(
      'miyori_local_${plan.sounds ? 'sound' : 'quiet'}_${plan.vibrate ? 'vibrate' : 'still'}',
      plan.vietnamese ? 'Lời nhắc Miyori' : 'Miyori reminders',
      playSound: plan.sounds,
      enableVibration: plan.vibrate,
      channelShowBadge: false,
      visibility: NotificationVisibility.private,
      actions: [
        AndroidNotificationAction(
          item.actionId,
          item.actionLabel,
          showsUserInterface: true,
        ),
      ],
    ),
    iOS: DarwinNotificationDetails(
      presentSound: plan.sounds,
      categoryIdentifier: item.actionId == reminderCheckinAction
          ? checkinCategoryId
          : reminderCategoryId,
    ),
    windows: WindowsNotificationDetails(
      audio: plan.sounds ? null : WindowsNotificationAudio.silent(),
      actions: [
        WindowsAction(content: item.actionLabel, arguments: item.payload),
      ],
    ),
  );
}
