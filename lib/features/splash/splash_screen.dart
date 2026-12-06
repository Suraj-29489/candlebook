import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:candlebook/core/constants/app_constants.dart';
import 'package:candlebook/core/theme/app_colors.dart';
import 'package:candlebook/core/theme/app_theme.dart';
import 'package:candlebook/shared/widgets/app_brand_icon.dart';
import 'package:candlebook/shared/widgets/paper_background.dart';

/// Smooth editorial splash screen shown once at launch.
/// Website reveals the Monthly Calendar Dashboard (`/calendar`).
/// Mobile reveals the Journal Homepage (`/journal`).
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<double> _scale;
  Timer? _navTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1650),
    );

    _opacity = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(begin: 0.0, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 35,
      ),
      TweenSequenceItem(
        tween: ConstantTween(1.0),
        weight: 35,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 0.0)
            .chain(CurveTween(curve: Curves.easeInCubic)),
        weight: 30,
      ),
    ]).animate(_controller);

    _scale = Tween<double>(begin: 0.97, end: 1.01).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOut),
    );

    _controller.forward();
    _navTimer = Timer(const Duration(milliseconds: 1700), _navigateNext);
  }

  void _navigateNext() {
    if (!mounted) return;
    final width = MediaQuery.sizeOf(context).width;
    final goWebsite = kIsWeb || width >= AppConstants.desktopBreakpoint;
    context.go(goWebsite ? '/calendar' : '/journal');
  }

  @override
  void dispose() {
    _navTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.warmCream,
      body: PaperBackground(
        child: Center(
          child: FadeTransition(
            opacity: _opacity,
            child: ScaleTransition(
              scale: _scale,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const AppBrandIcon(size: 88, borderRadius: 20),
                    const SizedBox(height: 18),
                    Container(
                      width: 56,
                      height: 2,
                      decoration: BoxDecoration(
                        color: AppColors.deepBrown.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      AppConstants.productName,
                      textAlign: TextAlign.center,
                      style: AppTheme.serifStyle(
                        fontSize: 40,
                        fontWeight: FontWeight.w700,
                        color: AppColors.deepBrown,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      AppConstants.tagline,
                      textAlign: TextAlign.center,
                      style: AppTheme.handwritingStyle(
                        fontSize: 22,
                        color: AppColors.mutedInk,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Container(
                      width: 56,
                      height: 2,
                      decoration: BoxDecoration(
                        color: AppColors.deepBrown.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(2),
                      ),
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
