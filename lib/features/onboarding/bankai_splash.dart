import 'package:flutter/material.dart';

/// Lightweight Kurenai lotus bloom used by onboarding and the appearance
/// preview. The existing widget name stays stable for callers; the inherited
/// crescent/blade painter has been replaced by the production lotus artwork.
class BankaiSplash extends StatelessWidget {
  const BankaiSplash({super.key, required this.progress, this.size = 220});

  /// 0 → hidden mark, 1 → the finished lotus.
  final double progress;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = Curves.easeOutCubic.transform(progress.clamp(0.0, 1.0));
    return SizedBox.square(
      dimension: size,
      child: Center(
        child: Opacity(
          opacity: t,
          child: Transform.scale(
            scale: 0.72 + (0.28 * t),
            child: Image.asset(
              'assets/branding/kurenai/logo/kurenai-lotus.png',
              width: size * 0.76,
              height: size * 0.76,
              fit: BoxFit.contain,
              semanticLabel: 'Kurenai lotus',
            ),
          ),
        ),
      ),
    );
  }
}
