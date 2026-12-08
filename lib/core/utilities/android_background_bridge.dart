import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Bridge to native Android WorkManager background sync and IST AlarmManager
/// notification scheduler (8:00 AM Morning Greeting + 10:00 PM Missing-Entry Check).
class AndroidBackgroundBridge {
  AndroidBackgroundBridge._();

  static final AndroidBackgroundBridge instance = AndroidBackgroundBridge._();

  static const MethodChannel _channel =
      MethodChannel('com.candlebook.candlebook/background');

  String? _cachedDbPath;
  bool _listenerRegistered = false;
  void Function(String route)? _onOpenRoute;

  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  void setRouteListener(void Function(String route) listener) {
    _onOpenRoute = listener;
    if (!isSupported || _listenerRegistered) return;
    _listenerRegistered = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onOpenRoute' && call.arguments is String) {
        _onOpenRoute?.call(call.arguments as String);
      }
    });
  }

  Future<String?> getInitialNotificationRoute() async {
    if (!isSupported) return null;
    try {
      return await _channel.invokeMethod<String>('getInitialRoute');
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> configure({
    String? userId,
    bool? notificationsEnabled,
    bool? backgroundSyncEnabled,
  }) async {
    if (!isSupported) return;
    try {
      _cachedDbPath ??= await _resolveDbPath();
      await _channel.invokeMethod<bool>('configure', {
        'userId': ?userId,
        'dbPath': ?_cachedDbPath,
        'notificationsEnabled': ?notificationsEnabled,
        'backgroundSyncEnabled': ?backgroundSyncEnabled,
      });
    } on MissingPluginException {
      // Safe no-op in pure unit/widget tests
    } catch (_) {}
  }

  Future<bool> requestNotificationPermission() async {
    if (!isSupported) return true;
    try {
      return (await _channel.invokeMethod<bool>(
            'requestNotificationPermission',
          )) ??
          false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> scheduleNotifications() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<bool>('scheduleNotifications');
    } catch (_) {}
  }

  Future<void> triggerImmediateSync() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<bool>('triggerImmediateSync');
    } catch (_) {}
  }

  Future<String?> _resolveDbPath() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      return p.join(dir.path, 'candlebook_journal_db.sqlite');
    } catch (_) {
      return null;
    }
  }
}
