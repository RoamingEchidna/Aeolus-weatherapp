import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:weather_gov/ui/zoomable_map.dart';

Future<List<double>> _pump(WidgetTester tester, {double maxScale = 4.0}) async {
  final scales = <double>[];
  await tester.pumpWidget(MaterialApp(
    home: Center(
      child: SizedBox(
        width: 400,
        height: 400,
        child: ZoomableMap(
          maxScale: maxScale,
          builder: (context, scale) {
            scales.add(scale);
            return const ColoredBox(color: Colors.blue);
          },
        ),
      ),
    ),
  ));
  return scales;
}

Future<void> _doubleTap(WidgetTester tester, Offset at) async {
  await tester.tapAt(at);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.tapAt(at);
  await tester.pumpAndSettle();
}

Future<void> _pinchOut(WidgetTester tester) async {
  final c = tester.getCenter(find.byType(ZoomableMap));
  final a = await tester.startGesture(c - const Offset(20, 0));
  final b = await tester.startGesture(c + const Offset(20, 0));
  await tester.pump();
  await a.moveTo(c - const Offset(120, 0));
  await b.moveTo(c + const Offset(120, 0));
  await tester.pump();
  await a.up();
  await b.up();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('starts at scale 1', (tester) async {
    final scales = await _pump(tester);
    expect(scales.last, closeTo(1.0, 1e-6));
  });

  testWidgets('pinching out zooms in', (tester) async {
    final scales = await _pump(tester);
    await _pinchOut(tester);
    expect(scales.last, greaterThan(1.5));
  });

  testWidgets('zoom never goes past the maximum', (tester) async {
    final scales = await _pump(tester, maxScale: 3.0);
    await _pinchOut(tester);
    await _pinchOut(tester);
    await _pinchOut(tester);
    expect(scales.last, lessThanOrEqualTo(3.0 + 1e-6));
    expect(scales.last, closeTo(3.0, 1e-3));
  });

  testWidgets('double-tap zooms in, a second double-tap resets', (tester) async {
    final scales = await _pump(tester);
    final c = tester.getCenter(find.byType(ZoomableMap));
    await _doubleTap(tester, c);
    expect(scales.last, closeTo(2.5, 1e-3));
    await _doubleTap(tester, c);
    expect(scales.last, closeTo(1.0, 1e-3));
  });

  testWidgets('double-tap keeps the tapped point under the finger',
      (tester) async {
    await _pump(tester);
    final box = tester.getTopLeft(find.byType(ZoomableMap));
    final tap = box + const Offset(300, 100);
    // Before zoom, the child's point under the finger is (300, 100).
    await _doubleTap(tester, tap);
    final viewer = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer));
    final m = viewer.transformationController!.value;
    final inv = Matrix4.inverted(m);
    final p = MatrixUtils.transformPoint(inv, const Offset(300, 100));
    expect(p.dx, closeTo(300, 0.5));
    expect(p.dy, closeTo(100, 0.5));
  });

  testWidgets('zoomed content is clipped to the map area', (tester) async {
    await _pump(tester);
    // Our own clip wraps the viewer (the viewer has another one inside).
    expect(
      find.ancestor(
          of: find.byType(InteractiveViewer),
          matching: find.byType(ClipRect)),
      findsOneWidget,
    );
  });
}
