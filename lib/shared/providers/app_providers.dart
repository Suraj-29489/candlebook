import 'dart:async';
import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:candlebook/backend/google_drive/google_drive_auth_client.dart';
import 'package:candlebook/backend/google_drive/google_drive_models.dart';
import 'package:candlebook/backend/google_drive/google_drive_service.dart';
import 'package:candlebook/backend/local/app_database.dart';
import 'package:candlebook/backend/local/local_journal_store.dart';
import 'package:candlebook/backend/repositories/journal_repository.dart';
import 'package:candlebook/backend/supabase/supabase_service.dart';
import 'package:candlebook/core/config/app_config.dart';
import 'package:candlebook/core/utilities/android_background_bridge.dart';
import 'package:candlebook/core/utilities/date_utils.dart';
import 'package:candlebook/core/utilities/network_status_service.dart';
import 'package:candlebook/shared/models/app_preferences_model.dart';
import 'package:candlebook/shared/models/journal_entry_model.dart';
import 'package:candlebook/shared/models/journal_image_model.dart';
import 'package:candlebook/shared/models/journal_tag_model.dart';
import 'package:candlebook/shared/models/user_profile_model.dart';

/// Database singleton provider (overrideable in tests with in-memory executor).
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final localJournalStoreProvider = Provider<LocalJournalStore>((ref) {
  return LocalJournalStore(ref.watch(appDatabaseProvider));
});

final supabaseServiceProvider = Provider<SupabaseService>((ref) {
  return SupabaseService.instance;
});

final googleAuthGatewayProvider = Provider<GoogleSignInDriveAuthGateway>((ref) {
  return GoogleSignInDriveAuthGateway();
});

final googleDriveServiceProvider = Provider<GoogleDriveService>((ref) {
  return GoogleDriveService(
    authGateway: ref.watch(googleAuthGatewayProvider),
  );
});

final journalRepositoryProvider = Provider<JournalRepository>((ref) {
  final repo = JournalRepository(
    localStore: ref.watch(localJournalStoreProvider),
    supabase: ref.watch(supabaseServiceProvider),
    connectivity: Connectivity(),
  );
  final drive = ref.read(googleDriveServiceProvider);
  repo.onResolveRemoteImage = (imageId) => drive.downloadImageById(
        imageId: imageId,
        interactiveAuthIfNeeded: false,
      );
  ref.onDispose(repo.dispose);
  return repo;
});

/// Tracks whether a Supabase passwordRecovery event requires the user to set a new password.
class PasswordRecoveryNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void setPending(bool value) {
    state = value;
  }
}

final passwordRecoveryPendingProvider =
    NotifierProvider<PasswordRecoveryNotifier, bool>(
  PasswordRecoveryNotifier.new,
);

class CachedAvatarBytesNotifier extends Notifier<Uint8List?> {
  @override
  Uint8List? build() => null;

  void setBytes(Uint8List? bytes) {
    state = bytes;
  }
}

final cachedAvatarBytesProvider =
    NotifierProvider<CachedAvatarBytesNotifier, Uint8List?>(
  CachedAvatarBytesNotifier.new,
);

/// Real-time verified internet status (uses native Android NetworkMonitor +
/// NetworkCapabilities + generate_204 reachability check).
class OnlineStatusNotifier extends Notifier<bool> {
  StreamSubscription<bool>? _sub;
  bool _previous = true;

  @override
  bool build() {
    _sub?.cancel();
    _sub = NetworkStatusService.instance.watchOnlineStatus().listen((online) {
      final transitionedOnline = !_previous && online;
      _previous = online;
      if (state != online) state = online;
      if (transitionedOnline) {
        unawaited(_onBecameOnline());
      }
    });
    ref.onDispose(() => _sub?.cancel());
    Future.microtask(refresh);
    return true;
  }

  Future<bool> refresh() async {
    final online = await NetworkStatusService.instance.checkOnline();
    final transitioned = !_previous && online;
    _previous = online;
    if (state != online) state = online;
    if (transitioned) {
      unawaited(_onBecameOnline());
    }
    return online;
  }

  Future<void> _onBecameOnline() async {
    await ref.read(googleDriveBackupProvider.notifier).flushPendingQueue();
    final user = ref.read(activeUserProvider);
    if (!user.isLocalOnly) {
      unawaited(
        ref.read(syncControllerProvider.notifier).syncNow(interactive: false),
      );
    }
  }
}

final onlineStatusProvider = NotifierProvider<OnlineStatusNotifier, bool>(
  OnlineStatusNotifier.new,
);

/// Background sync & daily IST notification toggles persisted in LocalAppPreferences
/// and synchronized to Android native WorkManager/AlarmManager SharedPreferences.
class BackgroundSettingsState {
  const BackgroundSettingsState({
    this.notificationsEnabled = true,
    this.backgroundSyncEnabled = true,
  });

  final bool notificationsEnabled;
  final bool backgroundSyncEnabled;

  BackgroundSettingsState copyWith({
    bool? notificationsEnabled,
    bool? backgroundSyncEnabled,
  }) =>
      BackgroundSettingsState(
        notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
        backgroundSyncEnabled:
            backgroundSyncEnabled ?? this.backgroundSyncEnabled,
      );
}

class BackgroundSettingsNotifier extends Notifier<BackgroundSettingsState> {
  static const _prefNotif = 'ist_notifications_enabled';
  static const _prefBgSync = 'android_background_sync_enabled';
  bool _hydrated = false;

  @override
  BackgroundSettingsState build() {
    if (!_hydrated) {
      _hydrated = true;
      Future.microtask(_load);
    }
    return const BackgroundSettingsState();
  }

  Future<void> _load() async {
    final repo = ref.read(journalRepositoryProvider);
    final notifRaw = await repo.getPreference(_prefNotif);
    final bgRaw = await repo.getPreference(_prefBgSync);
    final userId = ref.read(activeUserProvider).id;
    final next = BackgroundSettingsState(
      notificationsEnabled: notifRaw != 'false',
      backgroundSyncEnabled: bgRaw != 'false',
    );
    state = next;
    await AndroidBackgroundBridge.instance.configure(
      userId: userId,
      notificationsEnabled: next.notificationsEnabled,
      backgroundSyncEnabled: next.backgroundSyncEnabled,
    );
  }

  Future<void> setNotificationsEnabled(bool enabled) async {
    if (enabled) {
      await AndroidBackgroundBridge.instance.requestNotificationPermission();
    }
    state = state.copyWith(notificationsEnabled: enabled);
    await ref
        .read(journalRepositoryProvider)
        .setPreference(_prefNotif, enabled ? 'true' : 'false');
    await AndroidBackgroundBridge.instance.configure(
      userId: ref.read(activeUserProvider).id,
      notificationsEnabled: enabled,
      backgroundSyncEnabled: state.backgroundSyncEnabled,
    );
  }

  Future<void> setBackgroundSyncEnabled(bool enabled) async {
    state = state.copyWith(backgroundSyncEnabled: enabled);
    await ref
        .read(journalRepositoryProvider)
        .setPreference(_prefBgSync, enabled ? 'true' : 'false');
    await AndroidBackgroundBridge.instance.configure(
      userId: ref.read(activeUserProvider).id,
      notificationsEnabled: state.notificationsEnabled,
      backgroundSyncEnabled: enabled,
    );
  }
}

final backgroundSettingsProvider =
    NotifierProvider<BackgroundSettingsNotifier, BackgroundSettingsState>(
  BackgroundSettingsNotifier.new,
);

/// Authentication & Active User Profile state (Google Sign-In + Supabase).
class AuthNotifier extends Notifier<UserProfile> {
  static const _prefGoogleId = 'google_auth_user_id';
  static const _prefGoogleEmail = 'google_auth_email';
  static const _prefGoogleName = 'google_auth_name';
  static const _prefGoogleAvatar = 'google_auth_avatar';
  static const _prefGoogleAvatarB64 = 'google_auth_avatar_b64';

  StreamSubscription<AuthState>? _sub;
  bool _restoringLocalGoogle = false;

  @override
  UserProfile build() {
    final supa = ref.watch(supabaseServiceProvider);
    _sub?.cancel();

    if (supa.isAvailable) {
      _sub = supa.authStateChanges.listen((authState) async {
        if (authState.event == AuthChangeEvent.passwordRecovery) {
          ref.read(passwordRecoveryPendingProvider.notifier).setPending(true);
        }
        if (authState.session?.user != null) {
          final profile = await supa.fetchOrCreateProfile();
          await ref
              .read(journalRepositoryProvider)
              .migrateGuestDataToUser(profile.id);
          state = profile;
          unawaited(ref.read(journalRepositoryProvider).syncAll(profile.id));
        } else {
          await _restoreLocalGoogleSessionIfAny();
        }
      });
      ref.onDispose(() => _sub?.cancel());

      final existing = supa.currentProfileFromSession();
      if (existing != null) {
        Future.microtask(() async {
          final synced = await supa.fetchOrCreateProfile();
          await ref
              .read(journalRepositoryProvider)
              .migrateGuestDataToUser(synced.id);
          state = synced;
          unawaited(ref.read(journalRepositoryProvider).syncAll(synced.id));
        });
        return existing;
      }
    }

    if (!_restoringLocalGoogle) {
      _restoringLocalGoogle = true;
      Future.microtask(_restoreLocalGoogleSessionIfAny);
    }

    return UserProfile.guest;
  }

  Future<void> _restoreLocalGoogleSessionIfAny() async {
    final repo = ref.read(journalRepositoryProvider);
    final savedId = (await repo.getPreference(_prefGoogleId))?.trim() ?? '';
    final savedEmail =
        (await repo.getPreference(_prefGoogleEmail))?.trim() ?? '';
    final savedName = (await repo.getPreference(_prefGoogleName))?.trim() ?? '';
    final savedAvatar = await repo.getPreference(_prefGoogleAvatar);
    final savedAvatarB64 = await repo.getPreference(_prefGoogleAvatarB64);
    if (savedAvatarB64 != null && savedAvatarB64.isNotEmpty) {
      try {
        ref
            .read(cachedAvatarBytesProvider.notifier)
            .setBytes(base64Decode(savedAvatarB64));
      } catch (_) {}
    }

    if (savedId.isNotEmpty && savedEmail.isNotEmpty) {
      final restoredUrl = (savedAvatar != null && savedAvatar.trim().isNotEmpty)
          ? savedAvatar.trim()
          : null;
      state = UserProfile(
        id: savedId,
        displayName:
            savedName.isNotEmpty ? savedName : savedEmail.split('@').first,
        email: savedEmail,
        avatarUrl: restoredUrl,
        isLocalOnly: false,
      );
      if (restoredUrl != null &&
          (savedAvatarB64 == null || savedAvatarB64.isEmpty)) {
        unawaited(_cacheAvatarBytesFromUrl(restoredUrl));
      }

      // Refresh lightweight Google Sign-In state silently only for signed-in users
      // so guests never get an unexpected One-Tap sheet on cold launch.
      final refreshed =
          await ref.read(googleAuthGatewayProvider).attemptRestoreSession();
      if (refreshed != null) {
        final profile = await _adoptGoogleAccount(refreshed);
        state = profile;
        unawaited(
          ref.read(syncControllerProvider.notifier).syncNow(interactive: false),
        );
      } else {
        unawaited(
          ref.read(syncControllerProvider.notifier).syncNow(interactive: false),
        );
      }
    } else {
      state = UserProfile.guest;
    }
  }

  Future<void> _cacheAvatarBytesFromUrl(String? url) async {
    var clean = url?.trim();
    if (clean == null || clean.isEmpty) return;
    if (clean.startsWith('//')) clean = 'https:$clean';
    try {
      final res = await http.get(
        Uri.parse(clean),
        headers: const {'Accept': 'image/*'},
      ).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
        ref.read(cachedAvatarBytesProvider.notifier).setBytes(res.bodyBytes);
        await ref
            .read(journalRepositoryProvider)
            .setPreference(_prefGoogleAvatarB64, base64Encode(res.bodyBytes));
      }
    } catch (_) {}
  }

  Future<void> updateAvatarIfMissing(String? avatarUrl) async {
    var clean = avatarUrl?.trim();
    if (clean == null || clean.isEmpty) return;
    if (clean.startsWith('//')) clean = 'https:$clean';
    if (state.avatarUrl == null || state.avatarUrl!.isEmpty) {
      state = state.copyWith(avatarUrl: clean);
    }
    final repo = ref.read(journalRepositoryProvider);
    final existing = (await repo.getPreference(_prefGoogleAvatar))?.trim();
    if (existing == null || existing.isEmpty) {
      await repo.setPreference(_prefGoogleAvatar, clean);
    }
    unawaited(_cacheAvatarBytesFromUrl(clean));
  }

  Future<UserProfile> _adoptGoogleAccount(GoogleAuthAccountResult account) async {
    final repo = ref.read(journalRepositoryProvider);
    final userId = 'google:${account.googleId}';
    await repo.migrateGuestDataToUser(userId);
    final savedAvatar = (await repo.getPreference(_prefGoogleAvatar))?.trim();
    final incomingAvatar = account.avatarUrl?.trim();
    final effectiveAvatar = (incomingAvatar != null && incomingAvatar.isNotEmpty)
        ? incomingAvatar
        : ((savedAvatar != null && savedAvatar.isNotEmpty) ? savedAvatar : null);

    // Persist ONLY non-sensitive profile metadata; never store OAuth tokens.
    await repo.setPreference(_prefGoogleId, userId);
    await repo.setPreference(_prefGoogleEmail, account.email);
    await repo.setPreference(_prefGoogleName, account.displayName);
    if (effectiveAvatar != null && effectiveAvatar.isNotEmpty) {
      await repo.setPreference(_prefGoogleAvatar, effectiveAvatar);
      unawaited(_cacheAvatarBytesFromUrl(effectiveAvatar));
    }

    return UserProfile(
      id: userId,
      displayName: account.displayName,
      email: account.email,
      avatarUrl: effectiveAvatar,
      isLocalOnly: false,
    );
  }

  Future<void> signIn(String email, String password) async {
    final supa = ref.read(supabaseServiceProvider);
    final profile = await supa.signIn(email: email, password: password);
    await ref.read(journalRepositoryProvider).migrateGuestDataToUser(profile.id);
    state = profile;
    await ref.read(journalRepositoryProvider).syncAll(profile.id);
  }

  Future<bool> signUp({
    required String email,
    required String password,
    required String displayName,
  }) async {
    final supa = ref.read(supabaseServiceProvider);
    final profile = await supa.signUp(
      email: email,
      password: password,
      displayName: displayName,
    );
    if (profile != null) {
      await ref.read(journalRepositoryProvider).migrateGuestDataToUser(profile.id);
      state = profile;
      await ref.read(journalRepositoryProvider).syncAll(profile.id);
      return true;
    }
    return false;
  }

  /// Signs in via Google's official OAuth flow.
  /// Uses Supabase Google OAuth / native ID-token exchange when Supabase is configured,
  /// or Google Sign-In directly on Android/Web when running without Supabase credentials.
  Future<bool> signInWithGoogle() async {
    final supa = ref.read(supabaseServiceProvider);
    final google = ref.read(googleAuthGatewayProvider);

    if (supa.isAvailable) {
      if (kIsWeb) {
        return await supa.signInWithGoogle();
      }
      try {
        final account = await google.signInWithGoogleAccount();
        if (account.idToken != null && account.idToken!.isNotEmpty) {
          final profile = await supa.signInWithGoogleIdToken(
            idToken: account.idToken!,
            accessToken: account.accessToken,
          );
          final resolvedProfile = (profile.avatarUrl == null ||
                      profile.avatarUrl!.isEmpty) &&
                  account.avatarUrl != null &&
                  account.avatarUrl!.isNotEmpty
              ? profile.copyWith(avatarUrl: account.avatarUrl)
              : profile;
          if (resolvedProfile.avatarUrl != null &&
              resolvedProfile.avatarUrl!.isNotEmpty) {
            unawaited(_cacheAvatarBytesFromUrl(resolvedProfile.avatarUrl));
          }
          await ref
              .read(journalRepositoryProvider)
              .migrateGuestDataToUser(resolvedProfile.id);
          state = resolvedProfile;
          unawaited(
            ref.read(journalRepositoryProvider).syncAll(resolvedProfile.id),
          );
          return true;
        }
        return await supa.signInWithGoogle();
      } on GoogleDriveException catch (e) {
        if (e.kind == GoogleDriveErrorKind.canceled) rethrow;
        // Fallback to browser OAuth when native serverClientId isn't configured.
        return await supa.signInWithGoogle();
      }
    }

    final account = await google.signInWithGoogleAccount();
    final profile = await _adoptGoogleAccount(account);
    state = profile;
    unawaited(
      ref.read(syncControllerProvider.notifier).syncNow(interactive: false),
    );
    return true;
  }

  Future<void> resendVerificationEmail(String email) async {
    await ref.read(supabaseServiceProvider).resendVerificationEmail(email);
  }

  Future<void> sendPasswordReset(String email) async {
    await ref.read(supabaseServiceProvider).sendPasswordReset(email);
  }

  Future<void> updatePassword(String newPassword) async {
    await ref.read(supabaseServiceProvider).updatePassword(newPassword);
    ref.read(passwordRecoveryPendingProvider.notifier).setPending(false);
  }

  Future<void> updateDisplayName(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final supa = ref.read(supabaseServiceProvider);
    if (!state.isLocalOnly && supa.isAvailable && supa.currentUser != null) {
      await supa.updateDisplayName(trimmed);
    } else if (!state.isLocalOnly) {
      await ref
          .read(journalRepositoryProvider)
          .setPreference(_prefGoogleName, trimmed);
    }
    state = state.copyWith(displayName: trimmed);
  }

  Future<void> signOut() async {
    final repo = ref.read(journalRepositoryProvider);
    await ref.read(supabaseServiceProvider).signOut();
    await ref.read(googleAuthGatewayProvider).signOutGoogleAccount();
    await repo.setPreference(_prefGoogleId, '');
    await repo.setPreference(_prefGoogleEmail, '');
    await repo.setPreference(_prefGoogleName, '');
    await repo.setPreference(_prefGoogleAvatar, '');
    await repo.setPreference(_prefGoogleAvatarB64, '');
    ref.read(cachedAvatarBytesProvider.notifier).setBytes(null);
    ref.read(passwordRecoveryPendingProvider.notifier).setPending(false);
    state = UserProfile.guest;
  }
}

final activeUserProvider = NotifierProvider<AuthNotifier, UserProfile>(
  AuthNotifier.new,
);

/// Synchronized Notebook, Theme, and Writing Preferences across Web & Android.
class AppPreferencesNotifier extends Notifier<AppPreferencesState> {
  static const _prefMargin = 'default_margin_line';
  static const _prefPaperTone = 'theme_paper_tone';
  static const _prefFontSize = 'writing_font_size';
  static const _prefFontFamily = 'writing_font_family';
  static const _prefAutoSave = 'auto_save_enabled';

  bool _hydrated = false;

  @override
  AppPreferencesState build() {
    final repo = ref.watch(journalRepositoryProvider);
    repo.onSettingsSynced = reload;
    ref.onDispose(() {
      if (repo.onSettingsSynced == reload) {
        repo.onSettingsSynced = null;
      }
    });

    if (!_hydrated) {
      _hydrated = true;
      Future.microtask(reload);
    }

    return const AppPreferencesState();
  }

  Future<void> reload() async {
    final repo = ref.read(journalRepositoryProvider);
    final marginRaw = await repo.getPreference(_prefMargin);
    final toneRaw = await repo.getPreference(_prefPaperTone);
    final fontSizeRaw = await repo.getPreference(_prefFontSize);
    final fontFamilyRaw = await repo.getPreference(_prefFontFamily);
    final autoSaveRaw = await repo.getPreference(_prefAutoSave);
    final updatedRaw = await repo.getPreference('settings_updated_at');

    final parsedSize = double.tryParse(fontSizeRaw ?? '') ?? 16.0;
    state = AppPreferencesState(
      defaultMarginLine: marginRaw != 'false',
      paperThemeTone: PaperThemeTone.fromId(toneRaw),
      writingFontSize: parsedSize.clamp(14.0, 18.0),
      writingFontFamily: WritingFontFamily.fromId(fontFamilyRaw),
      autoSaveEnabled: autoSaveRaw != 'false',
      updatedAt: updatedRaw != null ? DateTime.tryParse(updatedRaw) : null,
    );
  }

  Future<void> setDefaultMarginLine(bool enabled) async {
    state = state.copyWith(defaultMarginLine: enabled);
    await _saveSyncable(_prefMargin, enabled ? 'true' : 'false');
  }

  Future<void> setPaperThemeTone(PaperThemeTone tone) async {
    state = state.copyWith(paperThemeTone: tone);
    await _saveSyncable(_prefPaperTone, tone.id);
  }

  Future<void> setWritingFontSize(double fontSize) async {
    final clamped = fontSize.clamp(14.0, 18.0);
    state = state.copyWith(writingFontSize: clamped);
    await _saveSyncable(_prefFontSize, clamped.toStringAsFixed(0));
  }

  Future<void> setWritingFontFamily(WritingFontFamily family) async {
    state = state.copyWith(writingFontFamily: family);
    await _saveSyncable(_prefFontFamily, family.id);
  }

  Future<void> setAutoSaveEnabled(bool enabled) async {
    state = state.copyWith(autoSaveEnabled: enabled);
    await _saveSyncable(_prefAutoSave, enabled ? 'true' : 'false');
  }

  Future<void> _saveSyncable(String key, String value) async {
    final repo = ref.read(journalRepositoryProvider);
    final userId = ref.read(activeUserProvider).id;
    await repo.setSyncablePreference(key, value, activeUserId: userId);
  }
}

final appPreferencesProvider =
    NotifierProvider<AppPreferencesNotifier, AppPreferencesState>(
  AppPreferencesNotifier.new,
);

/// Watches all active journal entries for the current user.
final journalEntriesProvider = StreamProvider<List<JournalEntry>>((ref) {
  final user = ref.watch(activeUserProvider);
  final repo = ref.watch(journalRepositoryProvider);
  return repo.watchEntries(user.id);
});

/// Watches all active custom tags for the current user.
final journalTagsProvider = StreamProvider<List<JournalTag>>((ref) {
  final user = ref.watch(activeUserProvider);
  final repo = ref.watch(journalRepositoryProvider);
  return repo.watchTags(user.id);
});

/// Watches all uploaded/pending journal images for the current user.
final journalImagesProvider = StreamProvider<List<JournalImageRecord>>((ref) {
  final user = ref.watch(activeUserProvider);
  final repo = ref.watch(journalRepositoryProvider);
  return repo.watchImages(user.id);
});

/// Selected date across calendar & dashboard views.
class SelectedDateNotifier extends Notifier<DateTime> {
  @override
  DateTime build() => JournalDateUtils.todayIst();

  void selectDate(DateTime date) {
    state = JournalDateUtils.dateOnly(date);
  }
}

final selectedDateProvider = NotifierProvider<SelectedDateNotifier, DateTime>(
  SelectedDateNotifier.new,
);

/// Active focused month on calendars.
class FocusedMonthNotifier extends Notifier<DateTime> {
  @override
  DateTime build() {
    final now = JournalDateUtils.todayIst();
    return DateTime(now.year, now.month, 1);
  }

  void setMonth(DateTime month) {
    state = DateTime(month.year, month.month, 1);
  }

  void previousMonth() {
    state = DateTime(state.year, state.month - 1, 1);
  }

  void nextMonth() {
    state = DateTime(state.year, state.month + 1, 1);
  }
}

final focusedMonthProvider = NotifierProvider<FocusedMonthNotifier, DateTime>(
  FocusedMonthNotifier.new,
);

/// Global sync status & manual sync trigger.
class SyncStatusState {
  const SyncStatusState({
    this.isSyncing = false,
    this.lastSyncedAt,
    this.lastSummary,
  });

  final bool isSyncing;
  final DateTime? lastSyncedAt;
  final SyncSummary? lastSummary;
}

class SyncController extends Notifier<SyncStatusState> {
  bool _syncInProgress = false;
  bool _resyncQueued = false;
  bool _resyncInteractive = false;

  @override
  SyncStatusState build() {
    final repo = ref.watch(journalRepositoryProvider);
    repo.startConnectivityListener(() => ref.read(activeUserProvider).id);
    return const SyncStatusState();
  }

  Future<SyncSummary> syncNow({bool interactive = false}) async {
    if (_syncInProgress) {
      _resyncQueued = true;
      if (interactive) _resyncInteractive = true;
      return state.lastSummary ??
          const SyncSummary(
            pushedEntries: 0,
            pulledEntries: 0,
            uploadedImages: 0,
            conflictsFound: 0,
          );
    }

    _syncInProgress = true;
    var runInteractive = interactive;
    SyncSummary summary = const SyncSummary(
      pushedEntries: 0,
      pulledEntries: 0,
      uploadedImages: 0,
      conflictsFound: 0,
    );

    try {
      do {
        _resyncQueued = false;
        final user = ref.read(activeUserProvider);
        final isOnline = await ref.read(onlineStatusProvider.notifier).refresh();
        if (!isOnline && !runInteractive) {
          summary = const SyncSummary(
            pushedEntries: 0,
            pulledEntries: 0,
            uploadedImages: 0,
            conflictsFound: 0,
            errorMessage: 'Offline — saved locally until connection returns',
          );
          break;
        }
        state = SyncStatusState(
          isSyncing: true,
          lastSyncedAt: state.lastSyncedAt,
          lastSummary: state.lastSummary,
        );

        if (AppConfig.isSupabaseConfigured) {
          summary = await ref.read(journalRepositoryProvider).syncAll(user.id);
        } else if (!user.isLocalOnly) {
          try {
            final repo = ref.read(journalRepositoryProvider);
            final driveService = ref.read(googleDriveServiceProvider);
            final driveState = ref.read(googleDriveBackupProvider);

            await repo.hydrateMissingInlineImages(user.id);

            if (runInteractive && !driveState.isConnected) {
              await ref.read(googleDriveBackupProvider.notifier).connectDrive();
            }

            // Backfill Google profile photo silently via Drive /about if missing or uncached
            if (user.avatarUrl == null ||
                user.avatarUrl!.isEmpty ||
                ref.read(cachedAvatarBytesProvider) == null) {
              final silentInfo = await driveService.fetchAccountInfoSilent();
              if (silentInfo?.avatarUrl != null &&
                  silentInfo!.avatarUrl!.isNotEmpty) {
                await ref
                    .read(activeUserProvider.notifier)
                    .updateAvatarIfMissing(silentInfo.avatarUrl);
              }
            }

            final pulled = await driveService.restoreFromDrive(
              repo: repo,
              userId: user.id,
              strategy: RestoreConflictStrategy.preserveLocalMarkConflict,
              updateIfRemoteNewer: true,
              interactiveAuthIfNeeded: runInteractive,
            );

            final pushed = await driveService.backupEntries(
              repo: repo,
              userId: user.id,
              interactiveAuthIfNeeded: false,
            );

            await repo.setSyncablePreference(
              GoogleDriveBackupNotifier._prefLastBackupAt,
              pushed.completedAt.toIso8601String(),
              activeUserId: user.id,
            );
            await repo.setSyncablePreference(
              GoogleDriveBackupNotifier._prefLastStatus,
              'Synced (${pushed.backedUpEntries} backed up, ${pulled.restoredEntries} pulled)',
              activeUserId: user.id,
            );

            summary = SyncSummary(
              pushedEntries: pushed.backedUpEntries,
              pulledEntries: pulled.restoredEntries,
              uploadedImages: pushed.uploadedImages + pulled.restoredImages,
              conflictsFound: pulled.markedForReview,
            );
          } catch (e) {
            summary = SyncSummary(
              pushedEntries: 0,
              pulledEntries: 0,
              uploadedImages: 0,
              conflictsFound: 0,
              errorMessage: e.toString(),
            );
          }
        }

        await ref.read(appPreferencesProvider.notifier).reload();
        await ref.read(googleDriveBackupProvider.notifier).reloadMetadata();
        state = SyncStatusState(
          isSyncing: _resyncQueued,
          lastSyncedAt:
              summary.hasErrors ? state.lastSyncedAt : DateTime.now().toUtc(),
          lastSummary: summary,
        );

        runInteractive = _resyncInteractive;
        _resyncInteractive = false;
      } while (_resyncQueued);
    } finally {
      _syncInProgress = false;
      if (state.isSyncing) {
        state = SyncStatusState(
          isSyncing: false,
          lastSyncedAt: state.lastSyncedAt,
          lastSummary: summary,
        );
      }
    }
    return summary;
  }
}

final syncControllerProvider = NotifierProvider<SyncController, SyncStatusState>(
  SyncController.new,
);

class GoogleDriveBackupState {
  const GoogleDriveBackupState({
    this.isConnected = false,
    this.accountEmail,
    this.accountName,
    this.autoBackupOnSave = false,
    this.isConnecting = false,
    this.isBackingUp = false,
    this.isRestoring = false,
    this.progressCompleted = 0,
    this.progressTotal = 0,
    this.pendingQueueCount = 0,
    this.lastBackupAt,
    this.lastStatusMessage,
    this.lastError,
    this.history = const [],
  });

  final bool isConnected;
  final String? accountEmail;
  final String? accountName;
  final bool autoBackupOnSave;
  final bool isConnecting;
  final bool isBackingUp;
  final bool isRestoring;
  final int progressCompleted;
  final int progressTotal;
  final int pendingQueueCount;
  final DateTime? lastBackupAt;
  final String? lastStatusMessage;
  final String? lastError;
  final List<BackupHistoryItem> history;

  GoogleDriveBackupState copyWith({
    bool? isConnected,
    String? accountEmail,
    String? accountName,
    bool? autoBackupOnSave,
    bool? isConnecting,
    bool? isBackingUp,
    bool? isRestoring,
    int? progressCompleted,
    int? progressTotal,
    int? pendingQueueCount,
    DateTime? lastBackupAt,
    String? lastStatusMessage,
    String? lastError,
    List<BackupHistoryItem>? history,
    bool clearAccount = false,
    bool clearError = false,
  }) {
    return GoogleDriveBackupState(
      isConnected: isConnected ?? this.isConnected,
      accountEmail: clearAccount ? null : (accountEmail ?? this.accountEmail),
      accountName: clearAccount ? null : (accountName ?? this.accountName),
      autoBackupOnSave: autoBackupOnSave ?? this.autoBackupOnSave,
      isConnecting: isConnecting ?? this.isConnecting,
      isBackingUp: isBackingUp ?? this.isBackingUp,
      isRestoring: isRestoring ?? this.isRestoring,
      progressCompleted: progressCompleted ?? this.progressCompleted,
      progressTotal: progressTotal ?? this.progressTotal,
      pendingQueueCount: pendingQueueCount ?? this.pendingQueueCount,
      lastBackupAt: lastBackupAt ?? this.lastBackupAt,
      lastStatusMessage: lastStatusMessage ?? this.lastStatusMessage,
      lastError: clearError ? null : (lastError ?? this.lastError),
      history: history ?? this.history,
    );
  }
}

class GoogleDriveBackupNotifier extends Notifier<GoogleDriveBackupState> {
  static const _prefEmail = 'gdrive_connected_email';
  static const _prefName = 'gdrive_connected_name';
  static const _prefAutoBackup = 'gdrive_auto_backup';
  static const _prefLastBackupAt = 'gdrive_last_backup_at';
  static const _prefLastStatus = 'gdrive_last_status';
  static const _prefHistory = 'gdrive_backup_history';
  static const _prefPendingQueue = 'gdrive_pending_queue';

  bool _hydrated = false;
  Future<void>? _hydrationFuture;

  @override
  GoogleDriveBackupState build() {
    final repo = ref.watch(journalRepositoryProvider);
    repo.onEntrySaved = _handleAutoBackupAfterSave;
    repo.onConnectivityRestored = flushPendingQueue;
    ref.onDispose(() {
      if (repo.onEntrySaved == _handleAutoBackupAfterSave) {
        repo.onEntrySaved = null;
      }
      if (repo.onConnectivityRestored == flushPendingQueue) {
        repo.onConnectivityRestored = null;
      }
    });

    if (!_hydrated) {
      _hydrated = true;
      _hydrationFuture = reloadMetadata();
    }

    return const GoogleDriveBackupState();
  }

  Future<void> reloadMetadata() async {
    final repo = ref.read(journalRepositoryProvider);
    final email = (await repo.getPreference(_prefEmail))?.trim() ?? '';
    final googleEmail =
        (await repo.getPreference(AuthNotifier._prefGoogleEmail))?.trim() ?? '';
    final effectiveEmail = email.isNotEmpty ? email : googleEmail;
    final name = (await repo.getPreference(_prefName))?.trim() ?? '';
    final autoRaw = await repo.getPreference(_prefAutoBackup);
    final lastAtRaw = await repo.getPreference(_prefLastBackupAt);
    final lastStatus = await repo.getPreference(_prefLastStatus);
    final historyRaw = await repo.getPreference(_prefHistory);
    final queue = await _loadPendingQueue();

    state = state.copyWith(
      isConnected: effectiveEmail.isNotEmpty,
      accountEmail: effectiveEmail.isEmpty ? null : effectiveEmail,
      accountName: name.isEmpty ? null : name,
      autoBackupOnSave:
          effectiveEmail.isNotEmpty ? (autoRaw != 'false') : (autoRaw == 'true'),
      lastBackupAt: lastAtRaw != null ? DateTime.tryParse(lastAtRaw) : null,
      lastStatusMessage: lastStatus,
      pendingQueueCount: queue.length,
      history: _decodeHistory(historyRaw),
    );
  }

  List<BackupHistoryItem> _decodeHistory(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        return list
            .map(BackupHistoryItem.tryFromJson)
            .whereType<BackupHistoryItem>()
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<void> _appendHistory(BackupHistoryItem item) async {
    final repo = ref.read(journalRepositoryProvider);
    final userId = ref.read(activeUserProvider).id;
    final updated = [item, ...state.history].take(12).toList();
    state = state.copyWith(history: updated);
    await repo.setSyncablePreference(
      _prefHistory,
      jsonEncode(updated.map((e) => e.toJson()).toList()),
      activeUserId: userId,
    );
  }

  Future<List<String>> _loadPendingQueue() async {
    final raw =
        await ref.read(journalRepositoryProvider).getPreference(_prefPendingQueue);
    if (raw == null || raw.trim().isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.map((e) => e.toString()).toList();
      }
    } catch (_) {}
    return [];
  }

  Future<void> _savePendingQueue(List<String> ids) async {
    final deduped = ids.toSet().toList();
    await ref
        .read(journalRepositoryProvider)
        .setPreference(_prefPendingQueue, jsonEncode(deduped));
    state = state.copyWith(pendingQueueCount: deduped.length);
  }

  Future<void> _enqueuePendingEntry(String entryId) async {
    final current = await _loadPendingQueue();
    if (!current.contains(entryId)) {
      await _savePendingQueue([...current, entryId]);
    }
  }

  Future<void> flushPendingQueue() => _flushPendingQueue();

  Future<void> _flushPendingQueue() async {
    await (_hydrationFuture ?? Future<void>.value());
    if (!state.isConnected || !state.autoBackupOnSave || state.isBackingUp) {
      return;
    }
    final isOnline = await ref.read(onlineStatusProvider.notifier).refresh();
    if (!isOnline) {
      return;
    }
    final queue = await _loadPendingQueue();
    if (queue.isEmpty) return;

    final repo = ref.read(journalRepositoryProvider);
    final drive = ref.read(googleDriveServiceProvider);
    final userId = ref.read(activeUserProvider).id;

    final entriesToUpload = <JournalEntry>[];
    for (final id in queue) {
      final entry = await repo.getEntryById(id);
      if (entry != null && !entry.isDeleted) {
        entriesToUpload.add(entry);
      }
    }
    if (entriesToUpload.isEmpty) {
      await _savePendingQueue(const []);
      return;
    }

    state = state.copyWith(
      isBackingUp: true,
      progressCompleted: 0,
      progressTotal: entriesToUpload.length,
      clearError: true,
    );
    try {
      final summary = await drive.backupEntries(
        repo: repo,
        userId: userId,
        subset: entriesToUpload,
        interactiveAuthIfNeeded: false,
        onProgress: (done, total) {
          state = state.copyWith(
            progressCompleted: done,
            progressTotal: total,
          );
        },
      );
      await _savePendingQueue(const []);
      final msg =
          'Synced ${summary.backedUpEntries} queued page(s) to Candlebook/ (${summary.uploadedImages} image(s))';
      await repo.setSyncablePreference(
        _prefLastBackupAt,
        summary.completedAt.toIso8601String(),
        activeUserId: userId,
      );
      await repo.setSyncablePreference(
        _prefLastStatus,
        msg,
        activeUserId: userId,
      );
      state = state.copyWith(
        isBackingUp: false,
        lastBackupAt: summary.completedAt,
        lastStatusMessage: msg,
        clearError: true,
      );
      await _appendHistory(
        BackupHistoryItem(
          timestamp: DateTime.now().toUtc(),
          kind: 'auto',
          summary: msg,
        ),
      );
      final remaining = await _loadPendingQueue();
      if (remaining.isNotEmpty) {
        unawaited(_flushPendingQueue());
      }
    } on GoogleDriveException catch (e) {
      state = state.copyWith(
        isBackingUp: false,
        lastError: e.message,
      );
    } catch (e) {
      state = state.copyWith(
        isBackingUp: false,
        lastError: e.toString(),
      );
    }
  }

  Future<void> _handleAutoBackupAfterSave(JournalEntry savedEntry) async {
    await (_hydrationFuture ?? reloadMetadata());
    if (!state.isConnected || !state.autoBackupOnSave) {
      return;
    }
    final isOnline = await ref.read(onlineStatusProvider.notifier).refresh();
    if (!isOnline) {
      await _enqueuePendingEntry(savedEntry.id);
      state = state.copyWith(
        lastStatusMessage:
            'Offline — ${savedEntry.entryDateKey} saved locally & queued for auto-sync.',
        lastError: null,
      );
      unawaited(AndroidBackgroundBridge.instance.triggerImmediateSync());
      return;
    }
    if (state.isBackingUp) {
      await _enqueuePendingEntry(savedEntry.id);
      return;
    }
    try {
      final repo = ref.read(journalRepositoryProvider);
      final drive = ref.read(googleDriveServiceProvider);
      final userId = ref.read(activeUserProvider).id;
      state = state.copyWith(
        isBackingUp: true,
        progressCompleted: 0,
        progressTotal: 1,
        clearError: true,
      );
      final summary = await drive.backupEntries(
        repo: repo,
        userId: savedEntry.userId,
        subset: [savedEntry],
        interactiveAuthIfNeeded: false,
        onProgress: (done, total) {
          state = state.copyWith(
            progressCompleted: done,
            progressTotal: total,
          );
        },
      );
      final queue = await _loadPendingQueue();
      if (queue.contains(savedEntry.id)) {
        await _savePendingQueue(
          queue.where((id) => id != savedEntry.id).toList(),
        );
      }
      final msg =
          'Synced ${savedEntry.entryDateKey} to Google Drive (${summary.uploadedImages} image(s))';
      await repo.setSyncablePreference(
        _prefLastBackupAt,
        summary.completedAt.toIso8601String(),
        activeUserId: userId,
      );
      await repo.setSyncablePreference(
        _prefLastStatus,
        msg,
        activeUserId: userId,
      );
      state = state.copyWith(
        isBackingUp: false,
        lastBackupAt: summary.completedAt,
        lastStatusMessage: msg,
        clearError: true,
      );
      await _appendHistory(
        BackupHistoryItem(
          timestamp: DateTime.now().toUtc(),
          kind: 'auto',
          summary: msg,
        ),
      );
      final remaining = await _loadPendingQueue();
      if (remaining.isNotEmpty) {
        unawaited(_flushPendingQueue());
      }
    } on GoogleDriveException catch (e) {
      await _enqueuePendingEntry(savedEntry.id);
      unawaited(AndroidBackgroundBridge.instance.triggerImmediateSync());
      state = state.copyWith(
        isBackingUp: false,
        lastError: e.kind == GoogleDriveErrorKind.network
            ? 'Offline — ${savedEntry.entryDateKey} queued for Google Drive retry when back online.'
            : e.message,
      );
    } catch (e) {
      await _enqueuePendingEntry(savedEntry.id);
      unawaited(AndroidBackgroundBridge.instance.triggerImmediateSync());
      state = state.copyWith(
        isBackingUp: false,
        lastError: e.toString(),
      );
    }
  }

  Future<GoogleDriveAccountInfo?> connectDrive() async {
    state = state.copyWith(isConnecting: true, clearError: true);
    try {
      final drive = ref.read(googleDriveServiceProvider);
      final repo = ref.read(journalRepositoryProvider);
      final userId = ref.read(activeUserProvider).id;
      final info = await drive.connect();
      if (info.avatarUrl != null && info.avatarUrl!.isNotEmpty) {
        unawaited(
          ref
              .read(activeUserProvider.notifier)
              .updateAvatarIfMissing(info.avatarUrl),
        );
      }
      await repo.setSyncablePreference(
        _prefEmail,
        info.email,
        activeUserId: userId,
      );
      await repo.setSyncablePreference(
        _prefName,
        info.displayName,
        activeUserId: userId,
      );
      final msg = 'Connected to Google Drive (${info.email})';
      await repo.setSyncablePreference(
        _prefLastStatus,
        msg,
        activeUserId: userId,
      );
      state = state.copyWith(
        isConnected: true,
        isConnecting: false,
        accountEmail: info.email,
        accountName: info.displayName,
        lastStatusMessage: msg,
        clearError: true,
      );
      unawaited(
        ref.read(syncControllerProvider.notifier).syncNow(interactive: false),
      );
      return info;
    } on GoogleDriveException catch (e) {
      state = state.copyWith(
        isConnecting: false,
        lastError: e.kind == GoogleDriveErrorKind.canceled ? null : e.message,
      );
      if (e.kind == GoogleDriveErrorKind.canceled) return null;
      rethrow;
    } catch (e) {
      state = state.copyWith(
        isConnecting: false,
        lastError: e.toString(),
      );
      rethrow;
    }
  }

  Future<void> disconnectDrive() async {
    final drive = ref.read(googleDriveServiceProvider);
    final repo = ref.read(journalRepositoryProvider);
    final userId = ref.read(activeUserProvider).id;
    await drive.disconnect();
    await repo.setSyncablePreference(_prefEmail, '', activeUserId: userId);
    await repo.setSyncablePreference(_prefName, '', activeUserId: userId);
    await repo.setSyncablePreference(
      _prefAutoBackup,
      'false',
      activeUserId: userId,
    );
    await repo.setSyncablePreference(
      _prefLastStatus,
      'Disconnected from Google Drive',
      activeUserId: userId,
    );
    await _savePendingQueue(const []);
    state = state.copyWith(
      isConnected: false,
      clearAccount: true,
      autoBackupOnSave: false,
      lastStatusMessage: 'Disconnected from Google Drive',
      clearError: true,
    );
  }

  Future<void> setAutoBackup(bool enabled) async {
    final repo = ref.read(journalRepositoryProvider);
    final userId = ref.read(activeUserProvider).id;
    await repo.setSyncablePreference(
      _prefAutoBackup,
      enabled ? 'true' : 'false',
      activeUserId: userId,
    );
    state = state.copyWith(autoBackupOnSave: enabled, clearError: true);
    if (enabled) {
      unawaited(_flushPendingQueue());
    }
  }

  Future<DriveBackupSummary> backupAllNow() async {
    final repo = ref.read(journalRepositoryProvider);
    final drive = ref.read(googleDriveServiceProvider);
    final user = ref.read(activeUserProvider);

    state = state.copyWith(
      isBackingUp: true,
      progressCompleted: 0,
      progressTotal: 0,
      clearError: true,
    );
    try {
      final summary = await drive.backupEntries(
        repo: repo,
        userId: user.id,
        interactiveAuthIfNeeded: true,
        onProgress: (done, total) {
          state = state.copyWith(
            progressCompleted: done,
            progressTotal: total,
          );
        },
      );
      await _savePendingQueue(const []);
      final msg =
          'Backed up ${summary.backedUpEntries} entry page(s) and ${summary.uploadedImages} image(s) to Candlebook/';
      await repo.setSyncablePreference(
        _prefLastBackupAt,
        summary.completedAt.toIso8601String(),
        activeUserId: user.id,
      );
      await repo.setSyncablePreference(
        _prefLastStatus,
        msg,
        activeUserId: user.id,
      );
      state = state.copyWith(
        isBackingUp: false,
        lastBackupAt: summary.completedAt,
        lastStatusMessage: msg,
        clearError: true,
      );
      await _appendHistory(
        BackupHistoryItem(
          timestamp: DateTime.now(),
          kind: 'backup',
          summary: msg,
        ),
      );
      return summary;
    } catch (e) {
      state = state.copyWith(
        isBackingUp: false,
        lastError: e.toString(),
      );
      await _appendHistory(
        BackupHistoryItem(
          timestamp: DateTime.now().toUtc(),
          kind: 'error',
          summary: 'Backup failed: $e',
          isError: true,
        ),
      );
      rethrow;
    }
  }

  Future<DriveRestoreSummary> restoreFromDrive({
    RestoreConflictStrategy strategy = RestoreConflictStrategy.skipExisting,
  }) async {
    final repo = ref.read(journalRepositoryProvider);
    final drive = ref.read(googleDriveServiceProvider);
    final user = ref.read(activeUserProvider);

    state = state.copyWith(isRestoring: true, clearError: true);
    try {
      final summary = await drive.restoreFromDrive(
        repo: repo,
        userId: user.id,
        strategy: strategy,
        interactiveAuthIfNeeded: true,
      );
      if (!user.isLocalOnly) {
        unawaited(repo.syncAll(user.id));
      }
      final msg =
          'Restored ${summary.restoredEntries} entry page(s), ${summary.restoredImages} image(s) (${summary.skippedExisting} unchanged/existing kept, ${summary.markedForReview} flagged)';
      await repo.setSyncablePreference(
        _prefLastStatus,
        msg,
        activeUserId: user.id,
      );
      state = state.copyWith(
        isRestoring: false,
        lastStatusMessage: msg,
        clearError: true,
      );
      await _appendHistory(
        BackupHistoryItem(
          timestamp: DateTime.now().toUtc(),
          kind: 'restore',
          summary: msg,
        ),
      );
      return summary;
    } catch (e) {
      state = state.copyWith(
        isRestoring: false,
        lastError: e.toString(),
      );
      rethrow;
    }
  }

  Future<Uint8List> buildExportBytes() async {
    final repo = ref.read(journalRepositoryProvider);
    final drive = ref.read(googleDriveServiceProvider);
    final user = ref.read(activeUserProvider);
    return drive.buildExportArchive(repo: repo, userId: user.id);
  }

  Future<DriveRestoreSummary> importArchiveBytes(
    Uint8List bytes, {
    RestoreConflictStrategy strategy = RestoreConflictStrategy.skipExisting,
  }) async {
    final repo = ref.read(journalRepositoryProvider);
    final drive = ref.read(googleDriveServiceProvider);
    final user = ref.read(activeUserProvider);
    return drive.importExportArchive(
      repo: repo,
      userId: user.id,
      jsonBytes: bytes,
      strategy: strategy,
    );
  }
}

final googleDriveBackupProvider =
    NotifierProvider<GoogleDriveBackupNotifier, GoogleDriveBackupState>(
  GoogleDriveBackupNotifier.new,
);

/// Helper identifying whether the app should use the Website flow vs Mobile flow.
bool isWebsitePlatformLayout(double viewportWidth) {
  if (kIsWeb) {
    return true;
  }
  return viewportWidth >= 920.0;
}
