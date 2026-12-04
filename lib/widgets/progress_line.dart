import 'package:flutter/material.dart';
import '../services/engine.dart';
import '../theme.dart';

/// Thin progress line under the preview. Only this widget rebuilds on every
/// playhead tick (ValueListenableBuilder on engine.time). The glow is drawn
/// with plain translucent shapes and a gradient: no blur, no saveLayer.
class ProgressLine extends StatelessWidget {
  final PlaybackEngine engine;
  const ProgressLine({super.key, required this.engine});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      void seekAt(double dx) {
        final total = engine.total;
        if (total <= 0 || w <= 0 || !w.isFinite) return;
        engine.seek((dx / w * total).round());
      }

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => seekAt(d.localPosition.dx),
        onHorizontalDragStart: (d) {
          if (engine.playing) engine.pause();
          seekAt(d.localPosition.dx);
        },
        onHorizontalDragUpdate: (d) => seekAt(d.localPosition.dx),
        child: SizedBox(
          height: 24,
          width: double.infinity,
          child: RepaintBoundary(
            child: ValueListenableBuilder<int>(
              valueListenable: engine.time,
              builder: (_, t, __) {
                final total = engine.total;
                final f = total <= 0 ? 0.0 : (t / total).clamp(0.0, 1.0).toDouble();
                return CustomPaint(painter: _ProgressPainter(f));
              },
            ),
          ),
        ),
      );
    });
  }
}

class _ProgressPainter extends CustomPainter {
  final double f;
  _ProgressPainter(this.f);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final cy = size.height / 2;
    const th = 3.0;
    // grey track
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(0, cy - th / 2, w, th), const Radius.circular(th / 2)),
        Paint()..color = const Color(0x2EFFFFFF));
    final x = f * w;
    if (x <= 0.5) return;
    // soft glow: vertical gradient band (transparent -> cyan -> transparent)
    final glowRect = Rect.fromLTWH(0, cy - 10, x, 20);
    canvas.drawRect(
        glowRect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [kCyan.withAlpha(0), kCyan.withAlpha(80), kCyan.withAlpha(0)],
          ).createShader(glowRect));
    // wider translucent line
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(0, cy - 3.5, x, 7), const Radius.circular(3.5)),
        Paint()..color = kCyan.withAlpha(60));
    // core line
    final core = Rect.fromLTWH(0, cy - th / 2 - .25, x, th + .5);
    canvas.drawRRect(
        RRect.fromRectAndRadius(core, const Radius.circular(2)),
        Paint()
          ..shader = LinearGradient(colors: [kCyan.withAlpha(190), kCyan])
              .createShader(core));
    // playhead dot with two translucent halos
    canvas.drawCircle(Offset(x, cy), 9, Paint()..color = kCyan.withAlpha(36));
    canvas.drawCircle(Offset(x, cy), 6, Paint()..color = kCyan.withAlpha(80));
    canvas.drawCircle(Offset(x, cy), 3.5, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_ProgressPainter o) => o.f != f;
}
