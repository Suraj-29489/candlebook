import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:candlebook/core/theme/app_colors.dart';
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/shared/providers/app_providers.dart';

/// Displays the user's Google profile picture (via offline cached bytes or network
/// image) and falls back to the user's initial letter ONLY if the URL/cache is
/// empty or loading fails.
class UserAvatar extends ConsumerStatefulWidget {
  const UserAvatar({
    super.key,
    required this.avatarUrl,
    required this.displayName,
    this.radius = 20,
    this.fontSize = 15,
    this.fallbackInitial,
  });

  final String? avatarUrl;
  final String displayName;
  final double radius;
  final double fontSize;
  final String? fallbackInitial;

  @override
  ConsumerState<UserAvatar> createState() => _UserAvatarState();
}

class _UserAvatarState extends ConsumerState<UserAvatar> {
  String? _failedUrl;

  @override
  void didUpdateWidget(covariant UserAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.avatarUrl != widget.avatarUrl) {
      _failedUrl = null;
    }
  }

  String _normalizeUrl(String? raw) {
    final clean = raw?.trim() ?? '';
    if (clean.startsWith('//')) return 'https:$clean';
    return clean;
  }

  @override
  Widget build(BuildContext context) {
    final cachedBytes = ref.watch(cachedAvatarBytesProvider);
    final url = _normalizeUrl(widget.avatarUrl);
    final diameter = widget.radius * 2;
    final letter = (widget.fallbackInitial ??
            (widget.displayName.trim().isNotEmpty
                ? widget.displayName.trim()[0]
                : 'S'))
        .toUpperCase();

    Widget fallbackWidget() {
      return Container(
        width: diameter,
        height: diameter,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          color: AppColors.deepBrown,
          shape: BoxShape.circle,
        ),
        child: Text(
          letter,
          style: AppTheme.serifStyle(
            fontSize: widget.fontSize,
            color: AppColors.notebookWhite,
          ),
        ),
      );
    }

    if (cachedBytes != null && cachedBytes.isNotEmpty) {
      return ClipOval(
        child: Image.memory(
          cachedBytes,
          width: diameter,
          height: diameter,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          frameBuilder: (_, child, frame, wasSynchronouslyLoaded) {
            if (wasSynchronouslyLoaded || frame != null) return child;
            return fallbackWidget();
          },
          errorBuilder: (_, _, _) => fallbackWidget(),
        ),
      );
    }

    if (url.isNotEmpty && _failedUrl != url) {
      return ClipOval(
        child: Image.network(
          url,
          width: diameter,
          height: diameter,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          headers: const {'Accept': 'image/*'},
          frameBuilder: (_, child, frame, wasSynchronouslyLoaded) {
            if (wasSynchronouslyLoaded || frame != null) return child;
            return fallbackWidget();
          },
          errorBuilder: (_, _, _) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _failedUrl != url) {
                setState(() => _failedUrl = url);
              }
            });
            return fallbackWidget();
          },
        ),
      );
    }

    return fallbackWidget();
  }
}
