import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:candlebook/backend/google_drive/google_drive_models.dart';
import 'package:candlebook/core/config/app_config.dart';

/// Least-privilege Google Drive scope: only accesses files/folders created by Candlebook.
const String kGoogleDriveFileScope =
    'https://www.googleapis.com/auth/drive.file';

const List<String> _kGoogleIdentityScopes = [
  'openid',
  'email',
  'profile',
];

class GoogleAuthAccountResult {
  const GoogleAuthAccountResult({
    required this.googleId,
    required this.email,
    required this.displayName,
    this.avatarUrl,
    this.idToken,
    this.accessToken,
  });

  final String googleId;
  final String email;
  final String displayName;
  final String? avatarUrl;
  final String? idToken;
  final String? accessToken;
}

/// Abstracts OAuth token retrieval so Google Drive backup logic stays cleanly testable
/// without persisting tokens to disk.
abstract class GoogleDriveAuthGateway {
  /// Returns an active in-memory OAuth access token with `drive.file` scope.
  /// Prompts user consent if [interactive] is true; throws [GoogleDriveException] otherwise.
  Future<String> obtainAccessToken({bool interactive = false});

  /// Fetches authenticated account identity via Google Drive API.
  Future<GoogleDriveAccountInfo> connectInteractive();

  /// Clears any in-memory token and revokes authorization with Google Sign-In.
  Future<void> disconnect();

  /// Clears expired cached access token from memory after an HTTP 401.
  Future<void> invalidateToken();
}

/// Real Google Sign-In v7 coordinator + `drive.file` scoped auth gateway.
/// Ensures `GoogleSignIn.instance.initialize` is invoked at most once and keeps
/// OAuth access tokens exclusively in memory (never persisted to disk).
class GoogleSignInDriveAuthGateway implements GoogleDriveAuthGateway {
  GoogleSignInDriveAuthGateway({http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  static bool _googleInitialized = false;
  static Future<void>? _initializingFuture;
  static GoogleSignInAccount? _sharedAccount;

  final http.Client _http;
  String? _inMemoryAccessToken;
  String? _inMemoryIdentityAccessToken;

  Future<void> ensureGoogleInitialized({bool requireWebClientId = true}) async {
    if (_googleInitialized) return;
    if (_initializingFuture != null) {
      await _initializingFuture;
      return;
    }

    final completer = _initOnce(requireWebClientId: requireWebClientId);
    _initializingFuture = completer;
    try {
      await completer;
    } finally {
      _initializingFuture = null;
    }
  }

  Future<void> _initOnce({required bool requireWebClientId}) async {
    if (kIsWeb && requireWebClientId && !AppConfig.isGoogleWebClientConfigured) {
      throw const GoogleDriveException(
        GoogleDriveErrorKind.notConfigured,
        'Google OAuth is not configured for Web. Set GOOGLE_WEB_CLIENT_ID in .env (see README Google Cloud setup).',
      );
    }

    try {
      final androidServerClientId = AppConfig.effectiveAndroidServerClientId;
      await GoogleSignIn.instance.initialize(
        clientId: kIsWeb ? AppConfig.googleWebClientId : null,
        // google_sign_in_web asserts serverClientId == null on Web.
        // On Android, Credential Manager requires the Web OAuth Client ID as serverClientId.
        serverClientId: kIsWeb
            ? null
            : (androidServerClientId.isNotEmpty ? androidServerClientId : null),
      );
      _googleInitialized = true;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.clientConfigurationError) {
        throw GoogleDriveException(
          GoogleDriveErrorKind.notConfigured,
          'Google Sign-In client configuration missing: ${e.description ?? e.toString()}',
        );
      }
      throw GoogleDriveException(
        GoogleDriveErrorKind.apiError,
        e.description ?? e.toString(),
      );
    }
  }

  String? _extractPictureFromIdToken(String? idToken) {
    if (idToken == null || idToken.trim().isEmpty) return null;
    try {
      final parts = idToken.split('.');
      if (parts.length < 2) return null;
      final normalized = base64Url.normalize(parts[1]);
      final payload = jsonDecode(utf8.decode(base64Url.decode(normalized)));
      if (payload is Map<String, dynamic>) {
        final pic = (payload['picture'] as String?)?.trim();
        if (pic != null && pic.isNotEmpty) return pic;
      }
    } catch (_) {}
    return null;
  }

  String? _normalizePhotoUrl(String? raw) {
    final clean = raw?.trim();
    if (clean == null || clean.isEmpty) return null;
    if (clean.startsWith('//')) return 'https:$clean';
    return clean;
  }

  Future<String?> _resolveBestAvatarUrl({
    required String? directPhotoUrl,
    required String? idToken,
  }) async {
    final direct = _normalizePhotoUrl(directPhotoUrl);
    if (direct != null) return direct;
    final fromJwt = _normalizePhotoUrl(_extractPictureFromIdToken(idToken));
    if (fromJwt != null) return fromJwt;
    try {
      final authz = await GoogleSignIn.instance.authorizationClient
          .authorizationForScopes(_kGoogleIdentityScopes);
      if (authz != null && authz.accessToken.isNotEmpty) {
        _inMemoryIdentityAccessToken = authz.accessToken;
        final info = await _fetchUserInfoProfile(authz.accessToken);
        final resolved = _normalizePhotoUrl(info.avatarUrl);
        if (resolved != null) return resolved;
      }
    } catch (_) {}
    return null;
  }

  /// Signs into a Google account using Google's official OAuth flow on Android/iOS/Web.
  Future<GoogleAuthAccountResult> signInWithGoogleAccount() async {
    await ensureGoogleInitialized();

    try {
      if (!kIsWeb &&
          GoogleSignIn.instance.supportsAuthenticate() &&
          AppConfig.effectiveAndroidServerClientId.isNotEmpty) {
        final account = await GoogleSignIn.instance.authenticate(
          scopeHint: _kGoogleIdentityScopes,
        );
        _sharedAccount = account;
        final idToken = account.authentication.idToken;
        final avatarUrl = await _resolveBestAvatarUrl(
          directPhotoUrl: account.photoUrl,
          idToken: idToken,
        );
        return GoogleAuthAccountResult(
          googleId: account.id,
          email: account.email,
          displayName: (account.displayName ?? '').trim().isNotEmpty
              ? account.displayName!.trim()
              : account.email.split('@').first,
          avatarUrl: avatarUrl,
          idToken: idToken,
        );
      }

      // Android-only (without Web serverClientId) and Web fallback:
      // Uses Google Play Services AuthorizationClient / GIS with Android OAuth
      // client (package name + SHA-1) or Web Client ID.
      final authz = await GoogleSignIn.instance.authorizationClient
          .authorizeScopes(_kGoogleIdentityScopes);
      final token = authz.accessToken;
      if (token.isEmpty) {
        throw const GoogleDriveException(
          GoogleDriveErrorKind.apiError,
          'Google Sign-In did not return a valid access token.',
        );
      }
      _inMemoryIdentityAccessToken = token;
      return await _fetchUserInfoProfile(token);
    } on GoogleSignInException catch (e) {
      throw _mapGoogleException(e, contextLabel: 'Google Sign-In');
    }
  }

  Future<GoogleAuthAccountResult> _fetchUserInfoProfile(String token) async {
    final http.Response res;
    try {
      res = await _http.get(
        Uri.parse('https://www.googleapis.com/oauth2/v3/userinfo'),
        headers: {'Authorization': 'Bearer $token'},
      );
    } catch (e) {
      throw GoogleDriveException(
        GoogleDriveErrorKind.network,
        'Network error verifying Google profile: $e',
      );
    }
    if (res.statusCode == 401) {
      await GoogleSignIn.instance.authorizationClient
          .clearAuthorizationToken(accessToken: token);
      if (_inMemoryIdentityAccessToken == token) {
        _inMemoryIdentityAccessToken = null;
      }
      throw const GoogleDriveException(
        GoogleDriveErrorKind.authExpired,
        'Google session expired. Please tap Continue with Google again.',
      );
    }
    if (res.statusCode != 200) {
      throw GoogleDriveException(
        GoogleDriveErrorKind.apiError,
        'Could not verify Google profile (${res.statusCode}).',
      );
    }
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final email = (data['email'] as String?)?.trim() ?? '';
    final sub = (data['sub'] as String?)?.trim() ?? email;
    final name = (data['name'] as String?)?.trim() ??
        (email.isNotEmpty ? email.split('@').first : 'Trader');
    final picture = data['picture'] as String?;
    if (email.isEmpty) {
      throw const GoogleDriveException(
        GoogleDriveErrorKind.apiError,
        'Google account did not return an email address.',
      );
    }
    return GoogleAuthAccountResult(
      googleId: sub,
      email: email,
      displayName: name,
      avatarUrl: picture,
      accessToken: token,
    );
  }

  /// Attempts lightweight session restoration across app restarts.
  Future<GoogleAuthAccountResult?> attemptRestoreSession() async {
    if (kIsWeb && !AppConfig.isGoogleWebClientConfigured) return null;
    try {
      await ensureGoogleInitialized(requireWebClientId: false);
      if (!kIsWeb && AppConfig.effectiveAndroidServerClientId.isEmpty) {
        final authz = await GoogleSignIn.instance.authorizationClient
            .authorizationForScopes(_kGoogleIdentityScopes);
        if (authz == null || authz.accessToken.isEmpty) return null;
        _inMemoryIdentityAccessToken = authz.accessToken;
        return await _fetchUserInfoProfile(authz.accessToken);
      }
      final future = GoogleSignIn.instance.attemptLightweightAuthentication();
      if (future == null) return null;
      final account = await future;
      if (account == null) return null;
      _sharedAccount = account;
      final idToken = account.authentication.idToken;
      final avatarUrl = await _resolveBestAvatarUrl(
        directPhotoUrl: account.photoUrl,
        idToken: idToken,
      );
      return GoogleAuthAccountResult(
        googleId: account.id,
        email: account.email,
        displayName: (account.displayName ?? '').trim().isNotEmpty
            ? account.displayName!.trim()
            : account.email.split('@').first,
        avatarUrl: avatarUrl,
        idToken: idToken,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> signOutGoogleAccount() async {
    final idTokenAccess = _inMemoryIdentityAccessToken;
    _inMemoryIdentityAccessToken = null;
    _inMemoryAccessToken = null;
    _sharedAccount = null;
    if (!_googleInitialized) return;
    try {
      if (idTokenAccess != null && idTokenAccess.isNotEmpty) {
        await GoogleSignIn.instance.authorizationClient
            .clearAuthorizationToken(accessToken: idTokenAccess);
      }
      await GoogleSignIn.instance.signOut();
    } catch (_) {}
  }

  @override
  Future<String> obtainAccessToken({bool interactive = false}) async {
    final existing = _inMemoryAccessToken;
    if (existing != null && existing.isNotEmpty) {
      return existing;
    }

    await ensureGoogleInitialized();

    try {
      final authClient = _sharedAccount?.authorizationClient ??
          GoogleSignIn.instance.authorizationClient;

      var authorization = await authClient.authorizationForScopes(
        const [kGoogleDriveFileScope],
      );

      if (authorization == null && interactive) {
        if (_sharedAccount == null &&
            !kIsWeb &&
            GoogleSignIn.instance.supportsAuthenticate() &&
            AppConfig.effectiveAndroidServerClientId.isNotEmpty) {
          try {
            _sharedAccount = await GoogleSignIn.instance.authenticate(
              scopeHint: const [kGoogleDriveFileScope],
            );
          } on GoogleSignInException catch (e) {
            if (e.code == GoogleSignInExceptionCode.canceled ||
                e.code == GoogleSignInExceptionCode.interrupted) {
              rethrow;
            }
            // Fall through to authorizeScopes directly using Android OAuth Client ID.
          }
        }
        final activeClient = _sharedAccount?.authorizationClient ??
            GoogleSignIn.instance.authorizationClient;
        authorization = await activeClient.authorizeScopes(
          const [kGoogleDriveFileScope],
        );
      }

      if (authorization == null || authorization.accessToken.isEmpty) {
        throw const GoogleDriveException(
          GoogleDriveErrorKind.authExpired,
          'Google Drive session needs re-authorization. Tap Connect / Reconnect Drive in Settings.',
        );
      }

      _inMemoryAccessToken = authorization.accessToken;
      return authorization.accessToken;
    } on GoogleSignInException catch (e) {
      throw _mapGoogleException(e, contextLabel: 'Google Drive authorization');
    }
  }

  @override
  Future<GoogleDriveAccountInfo> connectInteractive() async {
    _inMemoryAccessToken = null;
    final token = await obtainAccessToken(interactive: true);

    try {
      final res = await _http.get(
        Uri.parse(
          'https://www.googleapis.com/drive/v3/about?fields=user(displayName,emailAddress,photoLink)',
        ),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        final user = decoded['user'] as Map<String, dynamic>?;
        final email = (user?['emailAddress'] as String?)?.trim() ??
            _sharedAccount?.email ??
            '';
        final name = (user?['displayName'] as String?)?.trim() ??
            _sharedAccount?.displayName ??
            (email.isNotEmpty ? email.split('@').first : 'Google User');
        final photoLink = _normalizePhotoUrl(user?['photoLink'] as String?);
        final resolvedAvatar =
            photoLink ?? _normalizePhotoUrl(_sharedAccount?.photoUrl);
        if (email.isNotEmpty) {
          return GoogleDriveAccountInfo(
            email: email,
            displayName: name,
            avatarUrl: resolvedAvatar,
          );
        }
      }
      if (_sharedAccount != null) {
        return GoogleDriveAccountInfo(
          email: _sharedAccount!.email,
          displayName: _sharedAccount!.displayName ?? _sharedAccount!.email,
          avatarUrl: _sharedAccount!.photoUrl,
        );
      }
      throw const GoogleDriveException(
        GoogleDriveErrorKind.apiError,
        'Connected to Google Drive, but could not verify account profile.',
      );
    } on GoogleDriveException {
      rethrow;
    } catch (e) {
      throw GoogleDriveException(
        GoogleDriveErrorKind.network,
        'Unable to reach Google Drive to verify account: $e',
      );
    }
  }

  @override
  Future<void> invalidateToken() async {
    final token = _inMemoryAccessToken;
    _inMemoryAccessToken = null;
    if (token != null && token.isNotEmpty && _googleInitialized) {
      try {
        await GoogleSignIn.instance.authorizationClient
            .clearAuthorizationToken(accessToken: token);
      } catch (_) {}
    }
  }

  @override
  Future<void> disconnect() async {
    _inMemoryAccessToken = null;
    _sharedAccount = null;
    if (!_googleInitialized) return;
    try {
      await GoogleSignIn.instance.disconnect();
    } catch (_) {}
  }

  GoogleDriveException _mapGoogleException(
    GoogleSignInException e, {
    required String contextLabel,
  }) {
    switch (e.code) {
      case GoogleSignInExceptionCode.canceled:
      case GoogleSignInExceptionCode.interrupted:
        return GoogleDriveException(
          GoogleDriveErrorKind.canceled,
          '$contextLabel was canceled.',
        );
      case GoogleSignInExceptionCode.clientConfigurationError:
        return GoogleDriveException(
          GoogleDriveErrorKind.notConfigured,
          !kIsWeb && AppConfig.effectiveAndroidServerClientId.isEmpty
              ? 'Android Google Sign-In requires a Web OAuth Client ID (GOOGLE_SERVER_CLIENT_ID) from your Google Cloud project (no hosted website needed), plus your Android OAuth Client ID for com.candlebook.candlebook.'
              : 'Google Cloud OAuth client is not configured: ${e.description ?? e.toString()}',
        );
      default:
        return GoogleDriveException(
          GoogleDriveErrorKind.apiError,
          e.description ?? e.toString(),
        );
    }
  }
}
