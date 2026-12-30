import '../services/l10n.dart';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/item.dart';
import '../services/editor_controller.dart';
import '../services/snap.dart';
import '../theme.dart';
import 'asset_thumb.dart';

class TimelineView extends StatefulWidget {
  final EditorController ctl;
  final VoidCallback onAddMain;
  const TimelineView({super.key, required this.ctl, required this.onAddMain});
  @override
  State<TimelineView> createState() => _TimelineViewState();
}

class _TimelineViewState extends State<TimelineView> {
  final sc = ScrollController();
  double pps = 60; // pixels per second
  bool user = false;
  double get ppm => pps / 1000;

  // ---- snapping (magnet) ---------------------------------------------------
  /// time (ms) of the yellow guide line while a drag is snapped, else null
  final ValueNotifier<int?> snapLine = ValueNotifier(null);
  SnapPoints? _snapPts;
  double _raw = 0; // un-snapped drag distance in ms
  int _s0 = 0, _e0 = 0; // start / end of the dragged clip when the drag began
  int? _lastLine;

  int get _thr => (9 / ppm).round(); // ~9 px

  void _dragStart(Item it) {
    final ctl = widget.ctl;
    ctl.begin();
    _snapPts = snapPointsFor(ctl.project, it, ctl.engine.time.value);
    _raw = 0;
    _s0 = ctl.project.startOf(it);
    _e0 = ctl.project.endOf(it);
    _lastLine = null;
  }

  void _dragEnd() {
    _snapPts = null;
    _lastLine = null;
    snapLine.value = null;
  }

  void _setLine(int? t) {
    if (t != null && t != _lastLine) HapticFeedback.selectionClick();
    _lastLine = t;
    snapLine.value = t;
  }

  void _moveUpdate(Item it, double dx) {
    if (_d0 != null) return;
    final pts = _snapPts;
    if (pts == null) return;
    _raw += dx / ppm;
    final want = _s0 + _raw.round();
    var start = want;
    int? line;
    final a = pts.nearest(want, _thr);
    final b = pts.nearest(want + it.durMs, _thr);
    if (a != null || b != null) {
      final da = a == null ? 1 << 30 : (a - want).abs();
      final db = b == null ? 1 << 30 : (b - (want + it.durMs)).abs();
      if (da <= db) {
        start = a!;
        line = a;
      } else {
        start = b! - it.durMs;
        line = b;
      }
    }
    if (start < 0) {
      start = 0;
      line = null;
    }
    widget.ctl.moveToAbs(it, start);
    _setLine(line);
  }

  void _trimUpdate(Item it, bool left, double dx) {
    if (_d0 != null) return;
    final pts = _snapPts;
    if (pts == null) return;
    final ctl = widget.ctl;
    _raw += dx / ppm;
    // floating clip, left handle: the start edge moves. Every other case: the
    // end edge moves (a main clip keeps its start; trimming its left side
    // shortens it, so the end moves the opposite way).
    final useStart = left && !it.isMain;
    final sign = (left && it.isMain) ? -1 : 1;
    final edge0 = useStart ? _s0 : _e0;
    final want = edge0 + (sign * _raw).round();
    final hit = pts.nearest(want, _thr);
    final target = hit ?? want;
    final current = useStart ? ctl.project.startOf(it) : ctl.project.endOf(it);
    final dms = sign * (target - current);
    if (dms != 0) {
      if (left) {
        ctl.trimLeft(it, dms);
      } else {
        ctl.trimRight(it, dms);
      }
    }
    _setLine(hit);
  }

  @override
  void initState() {
    super.initState();
    widget.ctl.engine.time.addListener(_follow);
  }

  @override
  void dispose() {
    widget.ctl.engine.time.removeListener(_follow);
    snapLine.dispose();
    sc.dispose();
    super.dispose();
  }

  void _follow() {
    if (user || !sc.hasClients) return;
    final target = widget.ctl.engine.time.value * ppm;
    final max = sc.position.maxScrollExtent;
    if ((sc.offset - target).abs() > .5) sc.jumpTo(target.clamp(0.0, max).toDouble());
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.horizontal || _d0 != null) return false;
    final eng = widget.ctl.engine;
    if (n is ScrollStartNotification && n.dragDetails != null) {
      user = true;
      if (eng.playing) eng.pause();
    } else if (n is ScrollUpdateNotification && user) {
      eng.seek((n.metrics.pixels / ppm).round());
    } else if (n is ScrollEndNotification) {
      user = false;
    }
    return false;
  }

  final _pts = <int, Offset>{};
  double? _d0; // finger distance when the pinch began
  double _pps0 = 60;
  bool _vert = false;

  Offset get _gap => _pts.values.first - _pts.values.last;

  void _down(PointerDownEvent e) {
    _pts[e.pointer] = e.localPosition;
    if (_pts.length != 2) return;
    _vert = _gap.dy.abs() > _gap.dx.abs();
    if (_vert && !L.vpinch) return;
    user = false;
    _pps0 = pps;
    setState(() => _d0 = math.max((_vert ? _gap.dy : _gap.dx).abs(), 40.0));
  }

  void _move(PointerMoveEvent e) {
    if (!_pts.containsKey(e.pointer)) return;
    _pts[e.pointer] = e.localPosition;
    if (_d0 == null || _pts.length != 2) return;
    final d = math.max((_vert ? _gap.dy : _gap.dx).abs(), 20.0);
    _zoom(_pps0 * d / _d0! / pps);
  }

  void _up(PointerEvent e) {
    _pts.remove(e.pointer);
    if (_pts.length < 2 && _d0 != null) setState(() => _d0 = null);
  }

  void _zoom(double f) {
    setState(() => pps = (pps * f).clamp(12.0, 400.0).toDouble());
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
  }

  @override
  Widget build(BuildContext context) {
    final ctl = widget.ctl;
    return AnimatedBuilder(
      animation: ctl,
      builder: (context, _) => LayoutBuilder(builder: (context, box) {
        final vw = box.maxWidth;
        final total = ctl.project.totalMs;
        final contentW = vw + total * ppm;
        return Listener(
            onPointerDown: _down,
            onPointerMove: _move,
            onPointerUp: _up,
            onPointerCancel: _up,
            child: Stack(children: [
          NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: SingleChildScrollView(
              controller: sc,
              scrollDirection: Axis.horizontal,
              physics: _d0 != null ? const NeverScrollableScrollPhysics() : const ClampingScrollPhysics(),
              child: SizedBox(
                width: contentW,
                height: box.maxHeight,
                child: Stack(fit: StackFit.expand, children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => ctl.select(null),
                    child: SingleChildScrollView(
                        physics: _d0 != null ? const NeverScrollableScrollPhysics() : null,
                        child: _tracks(vw, total)),
                  ),
                  // yellow snap guide (rebuilds only when the snap changes)
                  ValueListenableBuilder<int?>(
                    valueListenable: snapLine,
                    builder: (_, t, __) => t == null
                        ? const SizedBox.shrink()
                        : Positioned(
                            left: vw / 2 + t * ppm - 1,
                            top: 0,
                            bottom: 0,
                            width: 2,
                            child: const IgnorePointer(child: ColoredBox(color: kYellow))),
                  ),
                ]),
              ),
            ),
          ),
          Positioned(
              left: vw / 2 - 1,
              top: 0,
              bottom: 0,
              child: IgnorePointer(child: Container(width: 2, color: Colors.white))),
          Positioned(
            right: 4,
            top: 0,
            child: Row(children: [
              _zb(Icons.remove, () => _zoom(.7)),
              _zb(Icons.add, () => _zoom(1.4)),
            ]),
          ),
        ]));
      }),
    );
  }

  Widget _zb(IconData i, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Container(
          width: 26,
          height: 20,
          margin: const EdgeInsets.only(left: 3),
          decoration: BoxDecoration(
              color: alpha(Colors.black, .5), borderRadius: BorderRadius.circular(5)),
          child: Icon(i, size: 14, color: Colors.white70),
        ),
      );

  Widget _tracks(double vw, int total) {
    final p = widget.ctl.project;
    final rows = <Widget>[
      SizedBox(
          height: 18,
          child: CustomPaint(
              size: Size(vw + total * ppm, 18),
              painter: _RulerPainter(vw / 2, ppm, total))),
      SizedBox(height: 56, child: _mainTrack(vw, total)),
    ];
    for (final tr in ['overlay', 'text', 'audio']) {
      final its = p.items.where((e) => e.track == tr).toList();
      if (its.isEmpty) continue;
      rows.add(const SizedBox(height: 4));
      rows.add(SizedBox(
          height: 28,
          child: Stack(children: [
            for (final it in its)
              if (p.startOf(it) < total) _bar(it, vw, total),
          ])));
    }
    rows.add(const SizedBox(height: 8));
    return Column(children: rows);
  }

  Widget _mainTrack(double vw, int total) {
    final ctl = widget.ctl;
    final p = ctl.project;
    final kids = <Widget>[];
    for (final it in p.main) {
      final left = vw / 2 + p.startOf(it) * ppm;
      final w = math.max(8.0, it.durMs * ppm);
      final sel = ctl.selectedId == it.id;
      kids.add(Positioned(
        left: left,
        width: w,
        top: 0,
        bottom: 0,
        child: GestureDetector(
          onTap: () => ctl.select(it.id),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 1),
            decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: sel ? kCyan : Colors.transparent, width: 2)),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Stack(fit: StackFit.expand, children: [
                _thumb(it),
                if (it.name == 'Freeze')
                  const Positioned(
                      left: 4,
                      top: 3,
                      child: Icon(Icons.pause_circle_filled, size: 14, color: kYellow)),
                Positioned(
                    left: 6,
                    bottom: 3,
                    child: Tx(fmtMs(it.durMs),
                        style: const TextStyle(fontSize: 10, shadows: [
                          Shadow(blurRadius: 3, color: Colors.black)
                        ]))),
                if (it.kind == Kind.video && it.volume == 0)
                  const Positioned(
                      right: 4, top: 3, child: Icon(Icons.volume_off, size: 12)),
                if (sel) ..._handles(it),
              ]),
            ),
          ),
        ),
      ));
    }
    kids.add(Positioned(
      left: vw / 2 + total * ppm + 8,
      top: 6,
      bottom: 6,
      width: 46,
      child: GestureDetector(
        onTap: widget.onAddMain,
        child: Container(
          decoration: BoxDecoration(color: kPanel, borderRadius: BorderRadius.circular(8)),
          child: const Icon(Icons.add, color: kYellow),
        ),
      ),
    ));
    return Stack(children: kids);
  }

  Widget _thumb(Item it) {
    // freeze frames are plain files, not gallery assets
    if (it.assetId.isEmpty && it.kind == Kind.photo && it.path.isNotEmpty) {
      return Image.file(File(it.path),
          fit: BoxFit.cover,
          cacheWidth: 240,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFF1B1B30)));
    }
    return AssetThumb(assetId: it.assetId, size: 160);
  }

  List<Widget> _handles(Item it) => [
        Positioned(left: 0, top: 0, bottom: 0, child: _handle(it, true)),
        Positioned(right: 0, top: 0, bottom: 0, child: _handle(it, false)),
      ];

  Widget _handle(Item it, bool left) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) => _dragStart(it),
      onHorizontalDragUpdate: (d) => _trimUpdate(it, left, d.delta.dx),
      onHorizontalDragEnd: (_) => _dragEnd(),
      onHorizontalDragCancel: _dragEnd,
      child: Container(
        width: 14,
        decoration: BoxDecoration(
            color: kYellow,
            borderRadius: BorderRadius.horizontal(
                left: Radius.circular(left ? 6 : 0), right: Radius.circular(left ? 0 : 6))),
        child: Icon(left ? Icons.chevron_left : Icons.chevron_right,
            size: 14, color: Colors.black),
      ),
    );
  }

  Widget _bar(Item it, double vw, int total) {
    final ctl = widget.ctl;
    final p = ctl.project;
    final s = p.startOf(it);
    final dur = math.min(it.durMs, total - s);
    final sel = ctl.selectedId == it.id;
    Color c;
    IconData ic;
    String label;
    switch (it.kind) {
      case Kind.audio:
        c = kCyan;
        ic = Icons.music_note;
        label = it.name;
        break;
      case Kind.text:
        c = kYellow;
        ic = Icons.title;
        label = it.text;
        break;
      case Kind.sticker:
        c = kYellow;
        ic = Icons.emoji_emotions_outlined;
        label = it.text;
        break;
      default:
        c = kPurple;
        ic = Icons.layers_outlined;
        label = fmtMs(it.durMs);
    }
    final dark = c == kYellow || c == kCyan;
    return Positioned(
      left: vw / 2 + s * ppm,
      width: math.max(26.0, dur * ppm),
      top: 0,
      bottom: 0,
      child: GestureDetector(
        onTap: () => ctl.select(it.id),
        onHorizontalDragStart: (_) {
          ctl.select(it.id);
          _dragStart(it);
        },
        onHorizontalDragUpdate: (d) => _moveUpdate(it, d.delta.dx),
        onHorizontalDragEnd: (_) => _dragEnd(),
        onHorizontalDragCancel: _dragEnd,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 1),
          decoration: BoxDecoration(
              color: alpha(c, .85),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: sel ? Colors.white : Colors.transparent, width: 1.5)),
          child: Stack(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                Icon(ic, size: 13, color: dark ? Colors.black : Colors.white),
                const SizedBox(width: 3),
                Expanded(
                    child: Tx(label,
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: TextStyle(
                            fontSize: 11, color: dark ? Colors.black : Colors.white))),
                if (it.linkId != null)
                  Icon(Icons.link, size: 12, color: dark ? Colors.black : Colors.white),
              ]),
            ),
            if (sel) Positioned(left: 0, top: 0, bottom: 0, child: _handle(it, true)),
            if (sel) Positioned(right: 0, top: 0, bottom: 0, child: _handle(it, false)),
          ]),
        ),
      ),
    );
  }
}

class _RulerPainter extends CustomPainter {
  final double x0, ppm;
  final int total;
  _RulerPainter(this.x0, this.ppm, this.total);

  @override
  void paint(Canvas canvas, Size size) {
    const steps = [1, 2, 5, 10, 30, 60, 300, 600];
    var step = 600;
    for (final s in steps) {
      if (s * 1000 * ppm >= 56) {
        step = s;
        break;
      }
    }
    final paint = Paint()
      ..color = Colors.white38
      ..strokeWidth = 1;
    for (var s = 0; s * 1000 <= total; s += step) {
      final x = x0 + s * 1000 * ppm;
      canvas.drawLine(Offset(x, 12), Offset(x, 18), paint);
      final tp = TextPainter(
          text: TextSpan(
              text: fmt(s),
              style: const TextStyle(fontSize: 9, color: Colors.white54)),
          textDirection: TextDirection.ltr)
        ..layout();
      tp.paint(canvas, Offset(x + 3, 1));
    }
  }

  @override
  bool shouldRepaint(_RulerPainter o) =>
      o.ppm != ppm || o.total != total || o.x0 != x0;
}
