import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Environment configuration loaded from `--dart-define` or `.env`.
/// Never hardcode real credentials in source code.
class AppConfig {
  AppConfig._();

  static const String _defineUrl =
      String.fromEnvironment('SUPABASE_URL', defaultValue: '');
  static const String _defineAnonKey =
      String.fromEnvironment('SUPABASE_ANON_KEY', defaultValue: '');
  static const String _defineBucket =
      String.fromEnvironment('SUPABASE_STORAGE_BUCKET', defaultValue: '');
  static const String _defineGoogleWebClientId =
      String.fromEnvironment('GOOGLE_WEB_CLIENT_ID', defaultValue: '');
  static const String _defineGoogleServerClientId =
      String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID', defaultValue: '');
  static const String _defineGoogleIosClientId =
      String.fromEnvironment('GOOGLE_IOS_CLIENT_ID', defaultValue: '');

  static String _readConfig(String defineValue, String envKey) {
    if (defineValue.trim().isNotEmpty) return defineValue.trim();
    final fromEnv = dotenv.isInitialized ? (dotenv.env[envKey] ?? '') : '';
    return fromEnv.trim();
  }

  static String get supabaseUrl => _readConfig(_defineUrl, 'SUPABASE_URL');

  static String get supabaseAnonKey =>
      _readConfig(_defineAnonKey, 'SUPABASE_ANON_KEY');

  static String get storageBucket {
    final value = _readConfig(_defineBucket, 'SUPABASE_STORAGE_BUCKET');
    return value.isNotEmpty ? value : 'journal-images';
  }

  static String get googleWebClientId =>
      _readConfig(_defineGoogleWebClientId, 'GOOGLE_WEB_CLIENT_ID');

  static String get googleServerClientId =>
      _readConfig(_defineGoogleServerClientId, 'GOOGLE_SERVER_CLIENT_ID');

  static String get googleIosClientId =>
      _readConfig(_defineGoogleIosClientId, 'GOOGLE_IOS_CLIENT_ID');

  static String get authRedirectUrl =>
      kIsWeb ? Uri.base.origin : 'com.candlebook.candlebook://login-callback';

  static bool get isSupabaseConfigured =>
      supabaseUrl.isNotEmpty &&
      supabaseAnonKey.isNotEmpty &&
      !supabaseUrl.contains('your-project-id');

  static bool get isGoogleWebClientConfigured =>
      googleWebClientId.isNotEmpty && !googleWebClientId.contains('your-');

  static bool get isGoogleServerClientConfigured =>
      googleServerClientId.isNotEmpty && !googleServerClientId.contains('your-');

  /// Android Credential Manager requires a Web-type OAuth Client ID as
  /// `serverClientId` even when no website is hosted.
  static String get effectiveAndroidServerClientId {
    if (isGoogleServerClientConfigured) return googleServerClientId;
    if (isGoogleWebClientConfigured) return googleWebClientId;
    return '';
  }
}
