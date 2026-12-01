import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'customer_profile_repository.dart';

class PushNotificationService {
  PushNotificationService._();

  static final PushNotificationService instance = PushNotificationService._();
  static const _enabledKeyPrefix = 'enertech_push_notifications_enabled_';
  static const channelId = 'enertech_updates';
  static const channelName = 'EnerTech updates';

  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  final StreamController<String> _notificationTaps =
      StreamController<String>.broadcast();
  StreamSubscription<String>? _registrationSubscription;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  Completer<void>? _pendingRegistration;
  Future<void>? _initializing;
  bool _initialized = false;

  Stream<String> get notificationTaps => _notificationTaps.stream;

  /// Bumped whenever notifications are switched on or off, so screens such
  /// as Account can refresh their toggle.
  final ValueNotifier<int> settingChanges = ValueNotifier<int>(0);

  Future<bool> get isEnabled async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return false;
    final preferences = await SharedPreferences.getInstance();
    if (!(preferences.getBool('$_enabledKeyPrefix$uid') ?? false)) return false;
    return isNotificationPermissionGranted;
  }

  static const _askedKeyPrefix = 'enertech_push_default_asked_';

  /// True when this signed-in customer has never chosen a notification
  /// setting, so the app should turn notifications on by default (asking for
  /// Android's permission where required). A customer who switched them off
  /// in Account is never asked again.
  Future<bool> shouldEnableByDefault() async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return false;
    final preferences = await SharedPreferences.getInstance();
    if (preferences.getBool('$_askedKeyPrefix$uid') == true) return false;
    return preferences.getBool('$_enabledKeyPrefix$uid') == null;
  }

  Future<void> markDefaultHandled() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool('$_askedKeyPrefix$uid', true);
  }

  Future<bool> get isNotificationPermissionGranted async {
    final settings = await _messaging.getNotificationSettings();
    return settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
  }

  Future<void> initializeForSignedInUser() async {
    if (_initialized) {
      await _registerIfEnabled();
      return;
    }
    _initializing ??= _initializeForSignedInUser();
    try {
      await _initializing;
    } finally {
      _initializing = null;
    }
  }

  Future<void> _initializeForSignedInUser() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;

    const androidSettings = AndroidInitializationSettings(
      '@drawable/ic_notification',
    );
    await _localNotifications.initialize(
      settings: const InitializationSettings(android: androidSettings),
      onDidReceiveNotificationResponse: (response) {
        final destination = response.payload;
        if (destination != null && destination.isNotEmpty) {
          _notificationTaps.add(destination);
        }
      },
    );
    await _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(
          const AndroidNotificationChannel(
            channelId,
            channelName,
            description: 'Customer updates and announcements from EnerTech.',
            importance: Importance.high,
          ),
        );

    _registrationSubscription ??= _messaging.onRegistered.listen(_onRegistered);
    _foregroundSubscription ??= FirebaseMessaging.onMessage.listen(
      _showForegroundNotification,
    );
    _openedSubscription ??= FirebaseMessaging.onMessageOpenedApp.listen(
      _handleMessageTap,
    );
    _initialized = true;

    final localLaunch = await _localNotifications
        .getNotificationAppLaunchDetails();
    final localPayload = localLaunch?.notificationResponse?.payload;
    if (localLaunch?.didNotificationLaunchApp == true &&
        localPayload != null &&
        localPayload.isNotEmpty) {
      _notificationTaps.add(localPayload);
    }
    final initialMessage = await _messaging.getInitialMessage();
    if (initialMessage != null) _handleMessageTap(initialMessage);

    await _registerIfEnabled();
  }

  Future<void> _registerIfEnabled() async {
    if (await isEnabled) {
      await _messaging.register();
    } else {
      final preferences = await SharedPreferences.getInstance();
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid != null &&
          preferences.getBool('$_enabledKeyPrefix$uid') == true) {
        await unregisterFromServer();
      }
    }
  }

  Future<bool> enableNotifications() async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    await initializeForSignedInUser();
    final settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    final permitted =
        settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
    if (!permitted) return false;

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return false;
    final preferences = await SharedPreferences.getInstance();
    final preferenceKey = '$_enabledKeyPrefix$uid';
    await preferences.setBool(preferenceKey, true);

    final registered = Completer<void>();
    _pendingRegistration = registered;
    try {
      await _messaging.register();
      await registered.future.timeout(const Duration(seconds: 20));
      settingChanges.value++;
      return true;
    } catch (_) {
      await preferences.setBool(preferenceKey, false);
      try {
        await unregisterFromServer();
      } catch (_) {}
      rethrow;
    } finally {
      _pendingRegistration = null;
    }
  }

  Future<void> _onRegistered(String installationId) async {
    try {
      await _saveDeviceRegistration(installationId);
      final pending = _pendingRegistration;
      if (pending != null && !pending.isCompleted) pending.complete();
    } catch (error, stack) {
      final pending = _pendingRegistration;
      if (pending != null && !pending.isCompleted) {
        pending.completeError(error, stack);
      } else {
        debugPrint('Could not update notification registration: $error');
      }
    }
  }

  Future<void> disableNotifications() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final preferences = await SharedPreferences.getInstance();
    if (uid != null) await preferences.setBool('$_enabledKeyPrefix$uid', false);
    await unregisterFromServer();
    await _messaging.unregister();
    settingChanges.value++;
  }

  Future<void> unregisterFromServer() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final base = Uri.tryParse(CustomerProfileRepository.effectiveBaseUrl);
    if (base == null || !base.hasScheme || !base.hasAuthority) return;
    final root = base.path.endsWith('/')
        ? base
        : base.replace(path: '${base.path}/');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.deleteUrl(
        root.resolve('notifications/device'),
      );
      final token = await user.getIdToken();
      if (token == null || token.isEmpty) return;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      await response.drain<void>();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'Could not unregister this device (${response.statusCode}).',
        );
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _saveDeviceRegistration(String installationId) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || !(await isEnabled)) return;
    final base = Uri.tryParse(CustomerProfileRepository.effectiveBaseUrl);
    if (base == null || !base.hasScheme || !base.hasAuthority) return;
    final root = base.path.endsWith('/')
        ? base
        : base.replace(path: '${base.path}/');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.postUrl(
        root.resolve('notifications/device'),
      );
      final token = await user.getIdToken();
      if (token == null || token.isEmpty) return;
      request.headers
        ..set(HttpHeaders.acceptHeader, 'application/json')
        ..contentType = ContentType.json
        ..set(HttpHeaders.authorizationHeader, 'Bearer $token');
      request.write(
        jsonEncode({'installation_id': installationId, 'platform': 'android'}),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      await response.drain<void>();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'Could not register this device (${response.statusCode}).',
        );
      }
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _showForegroundNotification(RemoteMessage message) async {
    final title = message.notification?.title;
    final body = message.notification?.body;
    if (title == null && body == null) return;
    await _localNotifications.show(
      id: message.hashCode & 0x7fffffff,
      title: title ?? 'EnerTech',
      body: body ?? '',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          channelName,
          channelDescription:
              'Customer updates and announcements from EnerTech.',
          importance: Importance.high,
          priority: Priority.high,
          icon: '@drawable/ic_notification',
        ),
      ),
      payload: _validDestination(message.data['screen']?.toString()),
    );
  }

  void _handleMessageTap(RemoteMessage message) {
    _notificationTaps.add(_validDestination(message.data['screen']?.toString()));
  }

  String _validDestination(String? value) =>
      const {
        'home',
        'products',
        'requests',
        'support',
        'account',
      }.contains(value)
      ? value!
      : 'home';
}
