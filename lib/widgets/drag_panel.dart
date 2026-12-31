import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Starts [min] tall and can be pulled up by its handle (never full screen).
class DragPanel extends StatefulWidget {
  final double min;
  final Widget child;
  const DragPanel({super.key, required this.min, required this.child});
  @override
  State<DragPanel> createState() => _DragPanelState();
}

class _DragPanelState extends State<DragPanel> {
  double? _h;
  bool _drag = false;

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.of(context).size.height;
    final view = View.of(context);
    final keyboard = view.viewInsets.bottom / view.devicePixelRatio;
    final max = math.max(widget.min, (screen - keyboard) * .7);
    double fit(double v) => v.clamp(widget.min, max).toDouble();
    void snap(double v) {
      final h = fit(_h ?? widget.min);
      final up = v < -300 || (v <= 300 && h > (widget.min + max) / 2);
      setState(() {
        _drag = false;
        _h = up ? max : widget.min;
      });
    }

    return AnimatedContainer(
      duration: _drag ? Duration.zero : const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      height: fit(_h ?? widget.min),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: (_) => _drag = true,
          onVerticalDragUpdate: (d) =>
              setState(() => _h = fit((_h ?? widget.min) - d.delta.dy)),
          onVerticalDragEnd: (d) => snap(d.primaryVelocity ?? 0),
          onVerticalDragCancel: () => _drag = false,
          child: SizedBox(
            height: 18,
            child: Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                    color: Colors.white38,
                    borderRadius: BorderRadius.circular(2)),
              ),
            ),
          ),
        ),
        Expanded(child: widget.child),
      ]),
    );
  }
}
