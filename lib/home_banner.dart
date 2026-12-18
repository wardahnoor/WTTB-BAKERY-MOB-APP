import 'dart:async';

import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart';

import 'design.dart';

class HomeBanner extends StatefulWidget {
  const HomeBanner({super.key, required this.active, required this.onShop});

  final bool active;
  final VoidCallback onShop;

  @override
  State<HomeBanner> createState() => _HomeBannerState();
}

class _HomeBannerState extends State<HomeBanner> {
  static const _photos = [
    (file: 'banner-chocolate-cake.jpg', alignment: Alignment.center),
    (file: 'banner1.jpg', alignment: Alignment.center),
    (file: 'banner4.jpg', alignment: Alignment(0, 0.16)),
    (file: 'banner2.jpg', alignment: Alignment(0, 0.2)),
  ];
  static const _interval = Duration(seconds: 5);
  static const _textShadows = [
    Shadow(color: Color(0xD916241B), blurRadius: 4, offset: Offset(0, 1.5)),
    Shadow(color: Color(0x9916241B), blurRadius: 10),
  ];

  int _current = 0;
  Timer? _rotation;
  bool _canAnimate = false;

  int get _next => (_current + 1) % _photos.length;
  int get _previous => (_current + _photos.length - 1) % _photos.length;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _canAnimate =
        !MediaQuery.disableAnimationsOf(context) &&
        ModalRoute.isCurrentOf(context) != false;
    _syncRotation();
    if (widget.active) _cacheNext();
  }

  @override
  void didUpdateWidget(covariant HomeBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _syncRotation();
  }

  void _syncRotation() {
    if (widget.active && _canAnimate) {
      _rotation ??= Timer.periodic(_interval, (_) => _showPhoto(_next));
    } else {
      _rotation?.cancel();
      _rotation = null;
    }
  }

  void _cacheNext() {
    precacheImage(AssetImage('assets/catalog/${_photos[_next].file}'), context);
  }

  void _showPhoto(int index) {
    if (index == _current) return;
    setState(() => _current = index);
    _cacheNext();
  }

  void _selectPhoto(int index) {
    _showPhoto(index);
    _rotation?.cancel();
    _rotation = null;
    _syncRotation();
  }

  @override
  void dispose() {
    _rotation?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photos[_current];
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final screen = MediaQuery.sizeOf(context);
    final wide = screen.width > 720;
    final height = (screen.height * (wide ? 0.44 : 0.36)).clamp(250.0, 420.0);
    return GestureDetector(
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        if (velocity.abs() > 80) _selectPhoto(velocity < 0 ? _next : _previous);
      },
      child: ColoredBox(
        color: forest,
        child: Semantics(
          customSemanticsActions: {
            const CustomSemanticsAction(label: 'Next photo'): () =>
                _selectPhoto(_next),
            const CustomSemanticsAction(label: 'Previous photo'): () =>
                _selectPhoto(_previous),
          },
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: ExcludeSemantics(
                  child: AnimatedSwitcher(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 600),
                    layoutBuilder: (current, previous) => Stack(
                      fit: StackFit.expand,
                      children: [...previous, ?current],
                    ),
                    child: AssetPhoto(
                      photo.file,
                      key: ValueKey(photo.file),
                      alignment: photo.alignment,
                    ),
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: height, maxWidth: 620),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 26,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'Baked for sweet occasions',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: wide ? 52 : 38,
                          height: 1.06,
                          fontWeight: FontWeight.w800,
                          shadows: _textShadows,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Cakes, cookies and more from Warda’s bakery.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: paper,
                          fontSize: 16,
                          height: 1.35,
                          shadows: _textShadows,
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: widget.onShop,
                        style: FilledButton.styleFrom(
                          backgroundColor: sage,
                          foregroundColor: forest,
                          padding: const EdgeInsets.symmetric(horizontal: 26),
                          shape: const StadiumBorder(),
                        ),
                        child: const Text('Explore menu'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
