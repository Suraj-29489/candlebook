import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:candlebook/core/config/app_config.dart';
import 'package:candlebook/shared/models/journal_entry_model.dart';
import 'package:candlebook/shared/models/journal_image_model.dart';
import 'package:candlebook/shared/models/journal_tag_model.dart';
import 'package:candlebook/shared/models/user_profile_model.dart';

class _CachedSignedUrl {
  const _CachedSignedUrl(this.url, this.expiresAt);
  final String url;
  final DateTime expiresAt;
}

/// Thin wrapper around Supabase Auth, PostgreSQL, and Storage.
/// Only active when [AppConfig.isSupabaseConfigured] is true.
class SupabaseService {
  SupabaseService._();

  static final SupabaseService instance = SupabaseService._();

  bool _initialized = false;
  final Map<String, _CachedSignedUrl> _signedUrlCache = {};
  final Map<String, Uint8List> _downloadedBytesCache = {};

  bool get isAvailable => _initialized && AppConfig.isSupabaseConfigured;

  SupabaseClient? get client => _initialized ? Supabase.instance.client : null;

  User? get currentUser => client?.auth.currentUser;

  bool get isEmailVerified => currentUser?.emailConfirmedAt != null;

  Stream<AuthState> get authStateChanges =>
      client?.auth.onAuthStateChange ?? const Stream.empty();

  Future<void> initialize() async {
    if (_initialized || !AppConfig.isSupabaseConfigured) return;
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabaseAnonKey,
    );
    _initialized = true;
  }

  UserProfile? currentProfileFromSession() {
    final user = currentUser;
    if (user == null) return null;
    final meta = user.userMetadata ?? const <String, dynamic>{};
    final name = (meta['display_name'] as String?)?.trim() ??
        (meta['full_name'] as String?)?.trim() ??
        (meta['name'] as String?)?.trim();
    final avatar =
        (meta['avatar_url'] as String?) ?? (meta['picture'] as String?);
    return UserProfile(
      id: user.id,
      displayName: (name != null && name.isNotEmpty)
          ? name
          : (user.email?.split('@').first ?? 'Trader'),
      email: user.email ?? '',
      avatarUrl: avatar,
      isLocalOnly: false,
    );
  }

  Future<UserProfile> signIn({
    required String email,
    required String password,
  }) async {
    final c = client;
    if (c == null) {
      throw StateError('Supabase is not configured. Check .env settings.');
    }
    final res = await c.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
    if (res.user == null) {
      throw const AuthException('Unable to sign in. Please verify credentials.');
    }
    return fetchOrCreateProfile();
  }

  Future<UserProfile?> signUp({
    required String email,
    required String password,
    required String displayName,
  }) async {
    final c = client;
    if (c == null) {
      throw StateError('Supabase is not configured. Check .env settings.');
    }
    final res = await c.auth.signUp(
      email: email.trim(),
      password: password,
      data: {'display_name': displayName.trim()},
      emailRedirectTo: AppConfig.authRedirectUrl,
    );
    if (res.session == null) {
      return null; // Email confirmation required.
    }
    return fetchOrCreateProfile();
  }

  Future<bool> signInWithGoogle() async {
    final c = client;
    if (c == null) {
      throw StateError('Supabase is not configured. Check .env settings.');
    }
    return c.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: AppConfig.authRedirectUrl,
      authScreenLaunchMode:
          kIsWeb ? LaunchMode.platformDefault : LaunchMode.externalApplication,
    );
  }

  Future<UserProfile> signInWithGoogleIdToken({
    required String idToken,
    String? accessToken,
  }) async {
    final c = client;
    if (c == null) {
      throw StateError('Supabase is not configured. Check .env settings.');
    }
    final res = await c.auth.signInWithIdToken(
      provider: OAuthProvider.google,
      idToken: idToken,
      accessToken: accessToken,
    );
    if (res.user == null) {
      throw const AuthException('Google authentication failed to create a session.');
    }
    return fetchOrCreateProfile();
  }

  Future<void> resendVerificationEmail(String email) async {
    final c = client;
    if (c == null) {
      throw StateError('Supabase is not configured. Check .env settings.');
    }
    await c.auth.resend(
      type: OtpType.signup,
      email: email.trim(),
      emailRedirectTo: AppConfig.authRedirectUrl,
    );
  }

  Future<void> sendPasswordReset(String email) async {
    final c = client;
    if (c == null) throw StateError('Supabase is not configured.');
    await c.auth.resetPasswordForEmail(
      email.trim(),
      redirectTo: AppConfig.authRedirectUrl,
    );
  }

  Future<void> updatePassword(String newPassword) async {
    final c = client;
    if (c == null || currentUser == null) {
      throw StateError('Sign in or open a valid password reset link first.');
    }
    await c.auth.updateUser(UserAttributes(password: newPassword));
  }

  Future<void> signOut() async {
    _signedUrlCache.clear();
    _downloadedBytesCache.clear();
    await client?.auth.signOut();
  }

  Future<UserProfile> fetchOrCreateProfile() async {
    final c = client;
    final user = currentUser;
    if (c == null || user == null) return UserProfile.guest;

    final row = await c
        .from('profiles')
        .select()
        .eq('id', user.id)
        .maybeSingle();

    final fallback = currentProfileFromSession() ?? UserProfile.guest;
    if (row != null) {
      final rowAvatar = (row['avatar_url'] as String?)?.trim();
      final resolvedAvatar =
          (rowAvatar != null && rowAvatar.isNotEmpty) ? rowAvatar : fallback.avatarUrl;
      return UserProfile(
        id: user.id,
        displayName: (row['display_name'] as String?)?.trim().isNotEmpty == true
            ? (row['display_name'] as String).trim()
            : fallback.displayName,
        email: (row['email'] as String?) ?? user.email ?? '',
        avatarUrl: resolvedAvatar,
        isLocalOnly: false,
      );
    }

    await c.from('profiles').upsert({
      'id': user.id,
      'display_name': fallback.displayName,
      'email': fallback.email,
      if (fallback.avatarUrl != null && fallback.avatarUrl!.isNotEmpty)
        'avatar_url': fallback.avatarUrl,
    });
    return fallback;
  }

  Future<void> updateDisplayName(String displayName) async {
    final c = client;
    final user = currentUser;
    if (c == null || user == null) return;
    await c.auth.updateUser(
      UserAttributes(data: {'display_name': displayName.trim()}),
    );
    await c.from('profiles').upsert({
      'id': user.id,
      'display_name': displayName.trim(),
      'email': user.email ?? '',
    });
  }

  // --------------------------------------------------------------------------
  // Tags Sync
  // --------------------------------------------------------------------------

  Future<List<Map<String, dynamic>>> fetchRemoteTags(String userId) async {
    final c = client;
    if (c == null) return const [];
    final data = await c
        .from('journal_tags')
        .select()
        .eq('user_id', userId)
        .order('name');
    return List<Map<String, dynamic>>.from(data);
  }

  Future<void> upsertRemoteTag(JournalTag tag) async {
    final c = client;
    if (c == null) return;
    await c.from('journal_tags').upsert({
      'id': tag.id,
      'user_id': tag.userId,
      'name': tag.name,
      'color': tag.colorHex,
      'created_at': tag.createdAt.toUtc().toIso8601String(),
    });
  }

  Future<void> deleteRemoteTag(String tagId) async {
    final c = client;
    if (c == null) return;
    await c.from('journal_tags').delete().eq('id', tagId);
  }

  // --------------------------------------------------------------------------
  // Entries Sync
  // --------------------------------------------------------------------------

  Future<List<Map<String, dynamic>>> fetchRemoteEntries(String userId) async {
    final c = client;
    if (c == null) return const [];
    final data = await c
        .from('journal_entries')
        .select('*, entry_tags(tag_id)')
        .eq('user_id', userId)
        .order('entry_date', ascending: false);
    return List<Map<String, dynamic>>.from(data);
  }

  Future<Map<String, dynamic>?> fetchRemoteEntryByIdOrDate({
    required String userId,
    required String id,
    required String entryDateKey,
  }) async {
    final c = client;
    if (c == null) return null;
    final byId = await c
        .from('journal_entries')
        .select('*, entry_tags(tag_id)')
        .eq('id', id)
        .maybeSingle();
    if (byId != null) return byId;

    return c
        .from('journal_entries')
        .select('*, entry_tags(tag_id)')
        .eq('user_id', userId)
        .eq('entry_date', entryDateKey)
        .isFilter('deleted_at', null)
        .maybeSingle();
  }

  Future<DateTime> upsertRemoteEntry(JournalEntry entry) async {
    final c = client;
    if (c == null) return entry.updatedAt.toUtc();

    final decodedJson = _decodeContentJsonSafe(entry.contentJson);
    final res = await c
        .from('journal_entries')
        .upsert({
          'id': entry.id,
          'user_id': entry.userId,
          'entry_date': entry.entryDateKey,
          'title': entry.title,
          'content_json': decodedJson,
          'plain_text': entry.plainText,
          'mood': entry.mood,
          'show_margin_line': entry.showMarginLine,
          'created_at': entry.createdAt.toUtc().toIso8601String(),
          'deleted_at': entry.deletedAt?.toUtc().toIso8601String(),
        })
        .select('updated_at')
        .single();

    // Sync entry_tags join rows.
    await c.from('entry_tags').delete().eq('entry_id', entry.id);
    if (entry.tagIds.isNotEmpty) {
      await c.from('entry_tags').insert(
            entry.tagIds
                .toSet()
                .map(
                  (tagId) => {
                    'user_id': entry.userId,
                    'entry_id': entry.id,
                    'tag_id': tagId,
                  },
                )
                .toList(),
          );
    }

    return DateTime.tryParse((res['updated_at'] as String?) ?? '')?.toUtc() ??
        DateTime.now().toUtc();
  }

  Future<void> softDeleteRemoteEntry(String entryId) async {
    final c = client;
    if (c == null) return;
    await c.from('journal_entries').update({
      'deleted_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', entryId);
  }

  // --------------------------------------------------------------------------
  // Images & Storage
  // --------------------------------------------------------------------------

  Future<List<Map<String, dynamic>>> fetchRemoteImages(String userId) async {
    final c = client;
    if (c == null) return const [];
    final data = await c
        .from('journal_images')
        .select()
        .eq('user_id', userId)
        .isFilter('deleted_at', null);
    return List<Map<String, dynamic>>.from(data);
  }

  Future<void> uploadImage({
    required JournalImageRecord image,
    required Uint8List bytes,
  }) async {
    final c = client;
    if (c == null) throw StateError('Supabase not initialized.');

    await c.storage.from(AppConfig.storageBucket).uploadBinary(
          image.storagePath,
          bytes,
          fileOptions: const FileOptions(
            contentType: 'image/png',
            upsert: true,
          ),
        );

    await c.from('journal_images').upsert({
      'id': image.id,
      'user_id': image.userId,
      'entry_id': image.entryId,
      'storage_path': image.storagePath,
      'original_filename': image.originalFilename,
      'width': image.width,
      'height': image.height,
      'display_width': image.displayWidth,
      'created_at': image.createdAt.toUtc().toIso8601String(),
    });
  }

  Future<void> deleteRemoteImage(JournalImageRecord image) async {
    final c = client;
    if (c == null) return;
    await c.from('journal_images').update({
      'deleted_at': DateTime.now().toUtc().toIso8601String(),
    }).eq('id', image.id);
    if (image.storagePath.isNotEmpty) {
      try {
        await c.storage.from(AppConfig.storageBucket).remove([image.storagePath]);
      } catch (_) {}
    }
  }

  Future<String?> getSignedImageUrl(String storagePath) async {
    if (storagePath.isEmpty || client == null) return null;
    final cached = _signedUrlCache[storagePath];
    if (cached != null && cached.expiresAt.isAfter(DateTime.now().add(const Duration(minutes: 2)))) {
      return cached.url;
    }
    try {
      final signed = await client!.storage
          .from(AppConfig.storageBucket)
          .createSignedUrl(storagePath, 3600);
      _signedUrlCache[storagePath] = _CachedSignedUrl(
        signed,
        DateTime.now().add(const Duration(minutes: 55)),
      );
      return signed;
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> downloadImageBytes(String storagePath) async {
    if (storagePath.isEmpty || client == null) return null;
    final cached = _downloadedBytesCache[storagePath];
    if (cached != null) return cached;
    try {
      final bytes = await client!.storage
          .from(AppConfig.storageBucket)
          .download(storagePath);
      _downloadedBytesCache[storagePath] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  // --------------------------------------------------------------------------
  // Synchronized User Settings
  // --------------------------------------------------------------------------

  Future<({Map<String, String> settings, DateTime updatedAt})?>
      fetchUserSettings(String userId) async {
    final c = client;
    if (c == null) return null;
    try {
      final row = await c
          .from('user_settings')
          .select('settings_json, updated_at')
          .eq('user_id', userId)
          .maybeSingle();
      if (row == null) return null;
      final rawMap = row['settings_json'];
      final settings = <String, String>{};
      if (rawMap is Map) {
        for (final entry in rawMap.entries) {
          if (entry.value != null) {
            settings[entry.key.toString()] = entry.value.toString();
          }
        }
      }
      final updatedAt =
          DateTime.tryParse((row['updated_at'] as String?) ?? '')?.toUtc() ??
              DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
      return (settings: settings, updatedAt: updatedAt);
    } catch (_) {
      // Gracefully skip if user_settings migration has not been applied yet.
      return null;
    }
  }

  Future<void> upsertUserSettings({
    required String userId,
    required Map<String, String> settings,
  }) async {
    final c = client;
    if (c == null) return;
    try {
      await c.from('user_settings').upsert({
        'user_id': userId,
        'settings_json': settings,
      });
    } catch (_) {
      // Gracefully skip if user_settings table is not yet deployed.
    }
  }

  dynamic _decodeContentJsonSafe(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List || decoded is Map) return decoded;
    } catch (_) {}
    return [
      {'insert': '\n'}
    ];
  }
}
