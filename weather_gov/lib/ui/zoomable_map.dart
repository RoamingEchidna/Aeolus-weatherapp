import 'package:flutter/material.dart';

/// Pinch to zoom, drag to pan, double-tap to zoom in or back out.
///
/// The child is built with the current [scale] so overlays (like the location
/// dot) can stay the same size on screen while the map grows under them.
class ZoomableMap extends StatefulWidget {
  final Widget Function(BuildContext context, double scale) builder;
  final double maxScale;

  /// Zoom used by the first double-tap.
  final double doubleTapScale;

  const ZoomableMap({
    super.key,
    required this.builder,
    this.maxScale = 4.0,
    this.doubleTapScale = 2.5,
  });

  @override
  State<ZoomableMap> createState() => _ZoomableMapState();
}

class _ZoomableMapState extends State<ZoomableMap> {
  final _controller = TransformationController();
  Offset _lastTap = Offset.zero;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double get _scale => _controller.value.getMaxScaleOnAxis();

  void _onDoubleTap() {
    if (_scale > 1.01) {
      _controller.value = Matrix4.identity();
      return;
    }
    // Zoom in around the tapped point so it stays under the finger.
    final s = widget.doubleTapScale;
    final p = _lastTap;
    _controller.value = Matrix4.identity()
      ..translateByDouble(-p.dx * (s - 1), -p.dy * (s - 1), 0, 1)
      ..scaleByDouble(s, s, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: GestureDetector(
        onDoubleTapDown: (d) => _lastTap = d.localPosition,
        onDoubleTap: _onDoubleTap,
        child: InteractiveViewer(
          transformationController: _controller,
          minScale: 1.0,
          maxScale: widget.maxScale,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) => widget.builder(context, _scale),
          ),
        ),
      ),
    );
  }
}
