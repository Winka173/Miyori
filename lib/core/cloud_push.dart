import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

const _apiKey = String.fromEnvironment('MIYORI_FCM_API_KEY');
const _appId = String.fromEnvironment('MIYORI_FCM_APP_ID');
const _sender = String.fromEnvironment('MIYORI_FCM_SENDER_ID');
const _project = String.fromEnvironment('MIYORI_FCM_PROJECT_ID');

class CloudPush {
  CloudPush({
    required this.onMessage,
    required this.onOpen,
    required this.onToken,
  });
  final void Function() onMessage;

  /// A push was tapped. The id is the notice's, null when Android lost it.
  final void Function(String? notice) onOpen;
  final void Function(String) onToken;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  FirebaseMessaging? _messaging;

  static bool get available =>
      Platform.isAndroid &&
      [_apiKey, _appId, _sender, _project].every((value) => value.isNotEmpty);

  Future<String?> start({required bool requestPermission}) async {
    if (!available) return null;
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: _apiKey,
          appId: _appId,
          messagingSenderId: _sender,
          projectId: _project,
        ),
      );
    }
    final messaging = FirebaseMessaging.instance;
    _messaging = messaging;
    bool handles(RemoteMessage message) =>
        message.data['miyori'] == 'partner_updates';
    if (_subscriptions.isEmpty) {
      _subscriptions.addAll([
        // HTTP v1 sends to registration tokens. Installation IDs use the v2 API.
        // ignore: deprecated_member_use
        messaging.onTokenRefresh.listen(onToken),
        FirebaseMessaging.onMessage.listen((message) {
          if (handles(message)) onMessage();
        }),
        FirebaseMessaging.onMessageOpenedApp.listen((message) {
          if (handles(message)) onOpen(_notice(message));
        }),
      ]);
    }
    final launch = await messaging.getInitialMessage();
    if (launch != null && handles(launch)) onOpen(_notice(launch));
    final native = FlutterLocalNotificationsPlugin()
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await native?.createNotificationChannel(
      const AndroidNotificationChannel(
        'miyori_partner_updates',
        'Miyori',
        importance: Importance.defaultImportance,
        showBadge: false,
      ),
    );
    final setting = requestPermission
        ? await messaging.requestPermission(
            alert: true,
            badge: false,
            sound: true,
          )
        : await messaging.getNotificationSettings();
    if (setting.authorizationStatus != AuthorizationStatus.authorized &&
        setting.authorizationStatus != AuthorizationStatus.provisional) {
      return null;
    }
    // ignore: deprecated_member_use
    final token = await messaging.getToken();
    return token == null || token.isEmpty ? null : token;
  }

  /// The dispatcher tags every push with its notice's id.
  static String? _notice(RemoteMessage message) =>
      message.notification?.android?.tag;

  /// Takes a notice that was read, or that belongs to a space or account this
  /// phone has left, out of the notification shade.
  static Future<void> withdraw(String notice) async {
    if (!available) return;
    await FlutterLocalNotificationsPlugin().cancel(id: 0, tag: notice);
  }

  Future<void> stop({bool revoke = false}) async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    final messaging = _messaging;
    _messaging = null;
    if (revoke && messaging != null) {
      await messaging.setAutoInitEnabled(false);
      // ignore: deprecated_member_use
      await messaging.deleteToken();
    }
  }
}
