import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Cross-platform reliable connectivity detector.
/// On Android, delegates to native `NetworkMonitor` (`ConnectivityManager` +
/// `NetworkCapabilities.NET_CAPABILITY_INTERNET` + `NET_CAPABILITY_VALIDATED` +
/// HTTPS generate_204 reachability probe) so saving & auto-sync never stall
/// due to stale `connectivity_plus` state.
class NetworkStatusService {
  NetworkStatusService._();

  static final NetworkStatusService instance = NetworkStatusService._();

  static const MethodChannel _method =
      MethodChannel('com.candlebook.candlebook/network');
  static const EventChannel _events =
      EventChannel('com.candlebook.candlebook/network_events');

  bool get _isAndroidNative =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<bool> checkOnline() async {
    if (_isAndroidNative) {
      try {
        final ok = await _method.invokeMethod<bool>('checkOnline');
        if (ok != null) return ok;
      } on MissingPluginException {
        // Fallback inside unit tests without native Android bindings
      } catch (_) {}
    }

    try {
      final results = await Connectivity().checkConnectivity();
      return results.any((r) => r != ConnectivityResult.none);
    } on MissingPluginException {
      return true;
    } catch (_) {
      return true;
    }
  }

  Stream<bool> watchOnlineStatus() async* {
    if (_isAndroidNative) {
      var hasNative = false;
      try {
        await _method.invokeMethod<bool>('checkOnline');
        hasNative = true;
      } on MissingPluginException {
        hasNative = false;
      } catch (_) {
        hasNative = false;
      }
      if (hasNative) {
        yield* _events
            .receiveBroadcastStream()
            .map((event) => event == true)
            .handleError((_) {});
        return;
      }
    }

    try {
      await Connectivity().checkConnectivity();
      yield* Connectivity()
          .onConnectivityChanged
          .map((results) => results.any((r) => r != ConnectivityResult.none))
          .handleError((_) {});
    } on MissingPluginException {
      // No platform connectivity plugin registered (e.g., headless Dart tests).
    } catch (_) {}
  }
}
