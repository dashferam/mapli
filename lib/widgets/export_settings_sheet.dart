import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/item.dart';
import '../services/export_settings.dart';
import '../theme.dart';

/// Gear next to Export. Two snapping "bloom" sliders (resolution, FPS).
/// Every change is saved silently; no messages.
Future<void> showExportSettings(BuildContext c, Project project) async {
  await ExportSettings.load();
  if (!c.mounted) return;
  await showModalBottomSheet(
    context: c,
    backgroundColor: kPanel,
    barrierColor: Colors.black26,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (_) => SafeArea(child: _Sheet(project: project)),
  );
}

class _Sheet extends StatefulWidget {
  final Project project;
  const _Sheet({required this.project});
  @override
  State<_Sheet> createState() => _SheetState();
}

class _SheetState extends State<_Sheet> {
  void _set({int? res, int? fps}) {
    HapticFeedback.selectionClick();
    setState(() {
      if (res != null) ExportSettings.resIdx = res;
      if (fps != null) ExportSettings.fpsIdx = fps;
    });
    ExportSettings.save(); // silent
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.project;
    final sz = p.canvas(short: ExportSettings.short);
    final aspect = sz.width >= sz.height ? sz.width / sz.height : sz.height / sz.width;
    final mb = ExportSettings.estimateMb(p.totalMs, aspect);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Export settings', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        const SizedBox(height: 14),
        const Text('Resolution', style: TextStyle(color: Colors.white60, fontSize: 13)),
        const SizedBox(height: 6),
        SnapSlider(
            labels: ExportSettings.resLabels,
            index: ExportSettings.resIdx,
            onChanged: (i) => _set(res: i)),
        const SizedBox(height: 10),
        const Text('FPS', style: TextStyle(color: Colors.white60, fontSize: 13)),
        const SizedBox(height: 6),
        SnapSlider(
            labels: ExportSettings.fpsLabels,
            index: ExportSettings.fpsIdx,
            onChanged: (i) => _set(fps: i)),
        const SizedBox(height: 12),
        Center(
          child: Text(
              '${sz.width.toInt()}×${sz.height.toInt()} · ${ExportSettings.fps} FPS',
              style: const TextStyle(color: Colors.white54, fontSize: 12)),
        ),
        const SizedBox(height: 4),
        Center(
          child: Text('≈ ${ExportSettings.fmtMb(mb)}',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: kCyan)),
        ),
        const Center(
          child: Text('Estimated size; the real size depends on your video',
              style: TextStyle(color: Colors.white38, fontSize: 11)),
        ),
        if (ExportSettings.heavy)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Center(
              child: Text('Very heavy: export can take a long time on a phone',
                  style: TextStyle(color: kYellow, fontSize: 11)),
            ),
          ),
      ]),
    );
  }
}

/// Snapping slider: drag anywhere and the glowing thumb jumps to the nearest
/// notch. Labels sit above their notch. Only the thumb/fill animate (120 ms),
/// the glow is a static shadow -> no lag.
class SnapSlider extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  const SnapSlider(
      {super.key, required this.labels, required this.index, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final n = labels.length;
    return RepaintBoundary(
      child: LayoutBuilder(builder: (_, c) {
        const pad = 26.0;
        final tw = c.maxWidth - 2 * pad;
        double xOf(int i) => pad + tw * i / (n - 1);
        void pick(double dx) {
          final i = (((dx - pad) / tw).clamp(0.0, 1.0) * (n - 1)).round();
          if (i != index) onChanged(i);
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => pick(d.localPosition.dx),
          onHorizontalDragUpdate: (d) => pick(d.localPosition.dx),
          child: SizedBox(
            height: 62,
            child: Stack(children: [
              for (var i = 0; i < n; i++)
                Positioned(
                  left: xOf(i) - 28,
                  width: 56,
                  top: 0,
                  child: Text(labels[i],
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: i == index ? FontWeight.w700 : FontWeight.w400,
                          color: i == index ? Colors.white : Colors.white38)),
                ),
              Positioned(
                  left: pad,
                  right: pad,
                  top: 36,
                  height: 4,
                  child: Container(
                      decoration: BoxDecoration(
                          color: Colors.white12, borderRadius: BorderRadius.circular(2)))),
              AnimatedPositioned(
                duration: const Duration(milliseconds: 120),
                left: pad,
                width: tw * index / (n - 1),
                top: 36,
                height: 4,
                child: Container(
                    decoration: BoxDecoration(
                        gradient: kGrad, borderRadius: BorderRadius.circular(2))),
              ),
              for (var i = 0; i < n; i++)
                Positioned(
                  left: xOf(i) - 3,
                  top: 35,
                  child: Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i <= index ? kCyan : Colors.white24)),
                ),
              AnimatedPositioned(
                duration: const Duration(milliseconds: 120),
                curve: Curves.easeOut,
                left: xOf(index) - 11,
                top: 27,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white,
                    boxShadow: [
                      BoxShadow(color: alpha(kCyan, .85), blurRadius: 14, spreadRadius: 2),
                      BoxShadow(color: alpha(kPurple, .5), blurRadius: 24, spreadRadius: 1),
                    ],
                  ),
                ),
              ),
            ]),
          ),
        );
      }),
    );
  }
}
