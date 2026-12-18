import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Branded launch screen. Always sage green (even in dark mode) so it matches
/// the native Android splash it takes over from; the cake gently bobs.
class WttbSplash extends StatefulWidget {
  const WttbSplash({super.key});

  static const sage = Color(0xFFD5E2CD);

  @override
  State<WttbSplash> createState() => _WttbSplashState();
}

class _WttbSplashState extends State<WttbSplash>
    with SingleTickerProviderStateMixin {
  // Same size as the native splash image (220dp wide, 475x437 source).
  static const _width = 220.0;
  static const _scale = _width / 475;
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: WttbSplash.sage,
    child: Center(
      child: SizedBox(
        width: _width,
        height: 437 * _scale,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              width: _width,
              height: 119 * _scale,
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, child) => Transform.translate(
                  offset: Offset(0, -4 * math.sin(_controller.value * 2 * math.pi)),
                  child: child,
                ),
                child: Image.asset('assets/splash-cake.png', fit: BoxFit.fill),
              ),
            ),
            Positioned(
              left: 0,
              top: 119 * _scale,
              width: _width,
              height: (437 - 119) * _scale,
              child: Image.asset('assets/splash-text.png', fit: BoxFit.fill),
            ),
          ],
        ),
      ),
    ),
  );
}
