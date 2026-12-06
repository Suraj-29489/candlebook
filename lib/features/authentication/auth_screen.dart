import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:candlebook/backend/google_drive/google_drive_models.dart';
import 'package:candlebook/core/config/app_config.dart';
import 'package:candlebook/core/constants/app_constants.dart';
import 'package:candlebook/core/theme/app_colors.dart';
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/shared/providers/app_providers.dart';
import 'package:candlebook/shared/widgets/app_brand_icon.dart';
import 'package:candlebook/shared/widgets/paper_background.dart';

/// Paper-styled Google Sign-In screen following Candlebook's editorial theme.
/// Uses Google's official OAuth flow for Android and Website with persistent
/// sessions, cancellation handling, and clear privacy disclosures.
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({
    super.key,
    this.initialMode,
  });

  final String? initialMode;

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  bool _googleLoading = false;
  String? _statusMessage;
  bool _isError = false;

  String _friendlyError(Object err) {
    if (err is GoogleDriveException) return err.message;
    if (err is AuthException) return err.message;
    if (err is StateError) return err.message;
    return err.toString().replaceFirst('Exception: ', '');
  }

  Future<void> _handleGoogleSignIn() async {
    setState(() {
      _googleLoading = true;
      _statusMessage = null;
      _isError = false;
    });

    try {
      final signedIn =
          await ref.read(activeUserProvider.notifier).signInWithGoogle();
      if (!mounted) return;
      if (!signedIn) {
        setState(() {
          _statusMessage =
              'Could not launch Google Sign-In. Please allow the sign-in window and try again.';
          _isError = true;
        });
        return;
      }

      if (!ref.read(activeUserProvider).isLocalOnly) {
        final isWebLayout =
            isWebsitePlatformLayout(MediaQuery.sizeOf(context).width);
        context.go(isWebLayout ? '/calendar' : '/journal');
      } else {
        setState(() {
          _statusMessage =
              'Complete Google sign-in in the browser window to finish connecting your account.';
          _isError = false;
        });
      }
    } on GoogleDriveException catch (e) {
      if (!mounted) return;
      if (e.kind == GoogleDriveErrorKind.canceled) {
        setState(() {
          _statusMessage = 'Google sign-in was canceled. No changes were made.';
          _isError = false;
        });
      } else {
        setState(() {
          _statusMessage = e.message;
          _isError = true;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = _friendlyError(e);
        _isError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _googleLoading = false);
      }
    }
  }

  void _continueToApp() {
    final isWebLayout =
        isWebsitePlatformLayout(MediaQuery.sizeOf(context).width);
    context.go(isWebLayout ? '/calendar' : '/journal');
  }

  @override
  Widget build(BuildContext context) {
    final activeUser = ref.watch(activeUserProvider);
    final prefs = ref.watch(appPreferencesProvider);
    final width = MediaQuery.sizeOf(context).width;
    final webNeedsClientId = kIsWeb &&
        !AppConfig.isSupabaseConfigured &&
        !AppConfig.isGoogleWebClientConfigured;

    return Scaffold(
      backgroundColor: prefs.paperThemeTone.canvasColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: Navigator.of(context).canPop()
            ? IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => context.pop(),
              )
            : null,
      ),
      body: PaperBackground(
        backgroundColor: prefs.paperThemeTone.canvasColor,
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: width < 420 ? 14 : 20,
              vertical: 20,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: NotebookPageCard(
                color: prefs.paperThemeTone.pageColor,
                padding: EdgeInsets.all(width < 420 ? 20 : 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const AppBrandIcon(size: 48),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                AppConstants.productName,
                                style: AppTheme.serifStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                'One trading journal across phone & web',
                                style: AppTheme.sansStyle(
                                  fontSize: 13,
                                  color: AppColors.mutedInk,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),

                    if (!activeUser.isLocalOnly)
                      _ConnectedGoogleBanner(
                        displayName: activeUser.displayName,
                        email: activeUser.email,
                        avatarUrl: activeUser.avatarUrl,
                        onContinue: _continueToApp,
                        onSignOut: () async {
                          await ref.read(activeUserProvider.notifier).signOut();
                          if (!mounted) return;
                          setState(() {
                            _statusMessage = 'Signed out cleanly.';
                            _isError = false;
                          });
                        },
                      )
                    else ...[
                      Text(
                        'Sign in with Google',
                        style: AppTheme.serifStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Connect your Google account to identify your Candlebook journal, preserve your notes without duplicates, and synchronize across Android and the website.',
                        style: AppTheme.sansStyle(
                          fontSize: 13.5,
                          height: 1.45,
                          color: AppColors.textBrown,
                        ),
                      ),
                      const SizedBox(height: 18),

                      if (webNeedsClientId)
                        Container(
                          padding: const EdgeInsets.all(12),
                          margin: const EdgeInsets.only(bottom: 16),
                          decoration: BoxDecoration(
                            color: AppColors.paperBeige.withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.subtleBorder),
                          ),
                          child: Text(
                            'Google Web Client ID is not configured yet in .env (GOOGLE_WEB_CLIENT_ID). Configure Google Cloud OAuth credentials to enable web sign-in.',
                            style: AppTheme.sansStyle(
                              fontSize: 12.5,
                              height: 1.4,
                              color: AppColors.textBrown,
                            ),
                          ),
                        ),

                      if (_statusMessage != null)
                        Container(
                          padding: const EdgeInsets.all(12),
                          margin: const EdgeInsets.only(bottom: 16),
                          decoration: BoxDecoration(
                            color: (_isError
                                    ? AppColors.terracottaAlert
                                    : AppColors.sageInk)
                                .withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: (_isError
                                      ? AppColors.terracottaAlert
                                      : AppColors.sageInk)
                                  .withValues(alpha: 0.35),
                            ),
                          ),
                          child: Text(
                            _statusMessage!,
                            style: AppTheme.sansStyle(
                              fontSize: 13,
                              color: _isError
                                  ? AppColors.terracottaAlert
                                  : AppColors.sageInk,
                            ),
                          ),
                        ),

                      FilledButton(
                        onPressed: _googleLoading ? null : _handleGoogleSignIn,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 15,
                          ),
                        ),
                        child: _googleLoading
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: AppColors.notebookWhite,
                                ),
                              )
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    width: 24,
                                    height: 24,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: AppColors.notebookWhite,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      'G',
                                      style: AppTheme.serifStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.deepBrown,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  const Flexible(
                                    child: Text(
                                      'Continue with Google',
                                      overflow: TextOverflow.ellipsis,
                                      maxLines: 1,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                      const SizedBox(height: 18),

                      // Clear Privacy Information
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.warmCream.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.subtleBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.shield_outlined,
                                  size: 17,
                                  color: AppColors.deepBrown,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Privacy & Security',
                                  style: AppTheme.sansStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.darkEspresso,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '• Uses official Google OAuth — Candlebook never sees your password.\n'
                              '• Google Drive backup is requested separately with least-privilege drive.file permission only if you enable it.\n'
                              '• Existing offline entries merge safely without overwriting or duplicating dates.',
                              style: AppTheme.sansStyle(
                                fontSize: 12,
                                height: 1.45,
                                color: AppColors.mutedInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 16),
                    const Divider(),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: _continueToApp,
                      icon: const Icon(Icons.edit_note_rounded, size: 19),
                      label: const Text('Continue Offline (Local Notebook)'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ConnectedGoogleBanner extends StatelessWidget {
  const _ConnectedGoogleBanner({
    required this.displayName,
    required this.email,
    this.avatarUrl,
    required this.onContinue,
    required this.onSignOut,
  });

  final String displayName;
  final String email;
  final String? avatarUrl;
  final VoidCallback onContinue;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.paperBeige.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.subtleBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: AppColors.deepBrown,
                backgroundImage:
                    (avatarUrl != null && avatarUrl!.isNotEmpty)
                        ? NetworkImage(avatarUrl!)
                        : null,
                child: (avatarUrl == null || avatarUrl!.isEmpty)
                    ? Text(
                        displayName.isNotEmpty
                            ? displayName[0].toUpperCase()
                            : 'C',
                        style: AppTheme.serifStyle(
                          fontSize: 18,
                          color: AppColors.notebookWhite,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayName,
                      style: AppTheme.sansStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.darkEspresso,
                      ),
                    ),
                    Text(
                      email,
                      style: AppTheme.sansStyle(
                        fontSize: 12.5,
                        color: AppColors.mutedInk,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.verified_user_outlined,
                size: 20,
                color: AppColors.sageInk,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Your Google session stays persisted across restarts.',
            style: AppTheme.sansStyle(
              fontSize: 12,
              color: AppColors.mutedInk,
            ),
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: onContinue,
            child: const Text('Return to Journal'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: onSignOut,
            child: const Text('Sign Out'),
          ),
        ],
      ),
    );
  }
}
