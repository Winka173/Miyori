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
  final void Function() onOpen;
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
          if (handles(message)) onOpen();
        }),
      ]);
    }
    final launch = await messaging.getInitialMessage();
    if (launch != null && handles(launch)) onOpen();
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
