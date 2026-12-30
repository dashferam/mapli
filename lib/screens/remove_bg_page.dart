import '../services/l10n.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import '../models/item.dart';
import '../services/remove_bg.dart';
import '../theme.dart';

/// Remove background for a photo. Three options:
///  - Color: remove one colour (green screen ...)
///  - Auto:  removes a plain background connected to the photo border (no AI)
///  - Eraser: erase by finger, with a zoom circle above the finger
/// Pops the path of the new transparent PNG, or null (cancel / no change).
class RemoveBgPage extends StatefulWidget {
  final String path;
  const RemoveBgPage({super.key, required this.path});
  @override
  State<RemoveBgPage> createState() => _RemoveBgPageState();
}

class _St {
  final ui.Image base;
  final List<Stroke> strokes;
  _St(this.base, this.strokes);
}

/// repaint trigger for the eraser (so only the painters redraw, not the page)
class _Live extends ChangeNotifier {
  Stroke? live;
  Offset? finger;
  void ping() => notifyListeners();
}

class _RemoveBgPageState extends State<RemoveBgPage> {
  static const _zoom = 2.5;
  ui.Image? _checker;
  _St? cur;
  final List<_St> _undo = [], _redo = [];
  ui.Image? _tmp; // live preview of Color / Auto, not applied yet
  int tab = -1; // -1 = the three options, 0 color, 1 auto, 2 eraser
  Uint8List? _bytes;
  ui.Image? _bytesFor;
  int _gen = 0;
  Timer? _deb;
  bool busy = false, saving = false;
  String? error;
  // color
  int keyRgb = 0x00B140;
  double tol = 35, soft = 25;
  // auto
  double autoTol = 40;
  // eraser
  double brush = 50;
  final model = _Live();
  Size _view = Size.zero;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final img = await RbImage.load(widget.path);
      final ch = await RbImage.checker();
      if (!mounted) return;
      setState(() {
        _checker = ch;
        cur = _St(img, const []);
      });
    } catch (_) {
      if (mounted) setState(() => error = 'Could not open this photo');
    }
  }

  @override
  void dispose() {
    _deb?.cancel();
    _gen++;
    model.dispose();
    _tmp?.dispose();
    super.dispose();
  }

  // ---- geometry ---------------------------------------------------------------
  Rect _fit(Size s, ui.Image img) {
    final iw = img.width.toDouble(), ih = img.height.toDouble();
    final sc = math.min(s.width / iw, s.height / ih);
    return Rect.fromLTWH((s.width - iw * sc) / 2, (s.height - ih * sc) / 2, iw * sc, ih * sc);
  }

  Offset _toImg(Offset local) {
    final img = cur!.base;
    final r = _fit(_view, img);
    final sc = r.width / img.width;
    return Offset((local.dx - r.left) / sc, (local.dy - r.top) / sc);
  }

  // ---- history ----------------------------------------------------------------
  void _push(_St n) {
    _undo.add(cur!);
    if (_undo.length > 12) _undo.removeAt(0);
    _redo.clear();
    setState(() => cur = n);
  }

  void _doUndo() {
    if (_undo.isEmpty) return;
    _closeTab();
    _redo.add(cur!);
    setState(() => cur = _undo.removeLast());
  }

  void _doRedo() {
    if (_redo.isEmpty) return;
    _closeTab();
    _undo.add(cur!);
    setState(() => cur = _redo.removeLast());
  }

  // ---- tabs / live preview ----------------------------------------------------
  void _openTab(int i) {
    _tmp?.dispose();
    _tmp = null;
    setState(() => tab = i);
    if (i < 2) _schedule();
  }

  void _closeTab() {
    _deb?.cancel();
    _gen++;
    _tmp?.dispose();
    if (mounted) {
      setState(() {
        _tmp = null;
        tab = -1;
        busy = false;
      });
    }
  }

  void _schedule() {
    _deb?.cancel();
    setState(() => busy = true);
    _deb = Timer(const Duration(milliseconds: 130), _preview);
  }

  Future<Uint8List?> _bytesOf(ui.Image img) async {
    if (_bytes != null && identical(_bytesFor, img)) return _bytes;
    final b = await RbImage.straight(img);
    _bytes = b;
    _bytesFor = img;
    return b;
  }

  Future<void> _preview() async {
    final gen = ++_gen;
    final st = cur;
    if (st == null || tab < 0 || tab > 1) return;
    final img = st.base;
    final bytes = await _bytesOf(img);
    if (bytes == null || gen != _gen) return;
    final Uint8List out;
    if (tab == 0) {
      out = await compute(chromaKeyPremul,
          KeyArgs(bytes, img.width, img.height, (keyRgb >> 16) & 255, (keyRgb >> 8) & 255, keyRgb & 255, tol, soft));
    } else {
      out = await compute(autoBgPremul, AutoArgs(bytes, img.width, img.height, autoTol));
    }
    if (gen != _gen) return;
    final res = await RbImage.fromPremul(out, img.width, img.height);
    if (gen != _gen || !mounted) {
      res.dispose();
      return;
    }
    setState(() {
      _tmp?.dispose();
      _tmp = res;
      busy = false;
    });
  }

  void _apply() {
    final t = _tmp;
    if (t == null) return;
    _tmp = null; // now owned by the history
    _push(_St(t, cur!.strokes));
    _closeTab();
  }

  Future<void> _pick(Offset local) async {
    if (tab != 0 || cur == null) return;
    final img = cur!.base;
    final r = _fit(_view, img);
    if (!r.contains(local)) return;
    final b = await _bytesOf(img);
    if (b == null) return;
    final x = ((local.dx - r.left) / r.width * img.width).floor().clamp(0, img.width - 1).toInt();
    final y = ((local.dy - r.top) / r.height * img.height).floor().clamp(0, img.height - 1).toInt();
    final i = (y * img.width + x) * 4;
    if (b[i + 3] < 10) return;
    setState(() => keyRgb = (b[i] << 16) | (b[i + 1] << 8) | b[i + 2]);
    _schedule();
  }

  // ---- eraser -----------------------------------------------------------------
  void _down(PointerDownEvent e) {
    if (tab != 2 || cur == null || saving) return;
    model.live = Stroke([_toImg(e.localPosition)], brush);
    model.finger = e.localPosition;
    model.ping();
  }

  void _move(PointerMoveEvent e) {
    final s = model.live;
    if (s == null) return;
    final p = _toImg(e.localPosition);
    if ((p - s.pts.last).distance > 1.0) s.pts.add(p);
    model.finger = e.localPosition;
    model.ping();
  }

  void _up(PointerEvent e) {
    final s = model.live;
    model.live = null;
    model.finger = null;
    model.ping();
    if (s != null && cur != null) _push(_St(cur!.base, [...cur!.strokes, s]));
  }

  // ---- finish -----------------------------------------------------------------
  Future<void> _done() async {
    if (saving || cur == null) return;
    if (_tmp != null) _apply();
    if (_undo.isEmpty) {
      Navigator.pop(context);
      return;
    }
    setState(() => saving = true);
    try {
      final base = await getApplicationDocumentsDirectory();
      final dir = Directory('${base.path}/removebg');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final out = '${dir.path}/${newId()}.png';
      final ok = await RbImage.bake(cur!.base, cur!.strokes, out);
      if (!mounted) return;
      if (ok) {
        Navigator.pop(context, out);
      } else {
        setState(() {
          saving = false;
          error = 'Could not save the result';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          error = 'Could not save the result';
        });
      }
    }
  }

  // ---- UI ---------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      body: SafeArea(
        child: Column(children: [
          _topBar(),
          Expanded(child: _canvas()),
          if (error != null)
            Padding(
                padding: const EdgeInsets.all(6),
                child: Tx(error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12))),
          _bottom(),
        ]),
      ),
    );
  }

  Widget _topBar() {
    final canU = _undo.isNotEmpty, canR = _redo.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(children: [
        // leave Remove BG without changes
        IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.pop(context)),
        const Tx('Remove BG', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        const Spacer(),
        // faint when there is nothing to undo / redo
        IconButton(
            icon: Icon(Icons.undo, color: canU ? Colors.white : Colors.white24),
            onPressed: canU ? _doUndo : null),
        IconButton(
            icon: Icon(Icons.redo, color: canR ? Colors.white : Colors.white24),
            onPressed: canR ? _doRedo : null),
        const SizedBox(width: 6),
        GestureDetector(
          onTap: _done,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            decoration: BoxDecoration(gradient: kGrad, borderRadius: BorderRadius.circular(10)),
            child: saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Tx('Done', style: TextStyle(fontWeight: FontWeight.w600)),
          ),
        ),
      ]),
    );
  }

  Widget _canvas() {
    final st = cur;
    final ch = _checker;
    if (st == null || ch == null) {
      return Center(
          child: error != null
              ? const SizedBox.shrink()
              : const CircularProgressIndicator(color: kCyan));
    }
    return LayoutBuilder(builder: (context, box) {
      _view = Size(box.maxWidth, box.maxHeight);
      final show = _tmp ?? st.base;
      return Stack(children: [
        Positioned.fill(
          child: Listener(
            onPointerDown: _down,
            onPointerMove: _move,
            onPointerUp: _up,
            onPointerCancel: _up,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => _pick(d.localPosition),
              child: RepaintBoundary(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _CanvasPainter(
                      img: show, checker: ch, strokes: st.strokes, view: _view, model: model),
                ),
              ),
            ),
          ),
        ),
        if (busy)
          const Positioned(
              top: 8,
              right: 8,
              child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: kCyan))),
        // zoom circle above the finger while erasing
        AnimatedBuilder(
          animation: model,
          builder: (_, __) {
            final f = model.finger;
            if (f == null || tab != 2) return const SizedBox.shrink();
            const sz = 112.0;
            var top = f.dy - 150;
            if (top < 4) top = f.dy + 64;
            final left = (f.dx - sz / 2).clamp(4.0, math.max(4.0, _view.width - sz - 4)).toDouble();
            final scale = _fit(_view, show).width / show.width;
            return Positioned(
              left: left,
              top: top,
              child: IgnorePointer(
                child: Container(
                  width: sz,
                  height: sz,
                  decoration: BoxDecoration(
                      shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                  child: ClipOval(
                    child: CustomPaint(
                      size: const Size(sz, sz),
                      foregroundPainter: _RingPainter(brush * scale * _zoom / 2),
                      painter: _CanvasPainter(
                          img: show,
                          checker: ch,
                          strokes: st.strokes,
                          view: _view,
                          model: model,
                          zoom: _zoom,
                          focus: f),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ]);
    });
  }

  Widget _bottom() {
    return Container(
      width: double.infinity,
      color: kPanel,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: SafeArea(
        top: false,
        child: tab < 0 ? _options() : _controls(),
      ),
    );
  }

  Widget _options() => Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        _opt(Icons.colorize, 'Color', 0),
        _opt(Icons.auto_fix_high, 'Auto', 1),
        _opt(Icons.cleaning_services, 'Eraser', 2),
      ]);

  Widget _opt(IconData ic, String name, int i) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: cur == null ? null : () => _openTab(i),
        child: SizedBox(
          width: 90,
          height: 64,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(ic, size: 28, color: kCyan),
            const SizedBox(height: 6),
            Tx(name, style: const TextStyle(fontSize: 12)),
          ]),
        ),
      );

  Widget _controls() {
    final title = const ['Color', 'Auto', 'Eraser'][tab];
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        // back to the three options (a not-applied preview is dropped)
        GestureDetector(
          onTap: _closeTab,
          child: Container(
            width: 30,
            height: 34,
            decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(8)),
            child: const Icon(Icons.chevron_left, color: kYellow),
          ),
        ),
        const SizedBox(width: 10),
        Tx(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        const Spacer(),
        if (tab < 2)
          ElevatedButton.icon(
            onPressed: _tmp == null ? null : _apply,
            icon: const Icon(Icons.check, size: 18),
            label: const Tx('Apply'),
          ),
      ]),
      const SizedBox(height: 6),
      if (tab == 0) ..._colorControls(),
      if (tab == 1) ..._autoControls(),
      if (tab == 2) ..._eraserControls(),
    ]);
  }

  Widget _sw(int rgb) => GestureDetector(
        onTap: () {
          setState(() => keyRgb = rgb);
          _schedule();
        },
        child: Container(
          width: 30,
          height: 30,
          margin: const EdgeInsets.only(right: 8),
          decoration: BoxDecoration(
              color: Color(0xFF000000 | rgb),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white24, width: 2)),
        ),
      );

  Widget _sl(String label, double v, double min, double max, ValueChanged<double> on) =>
      Row(children: [
        SizedBox(width: 74, child: Tx(label, style: const TextStyle(fontSize: 12))),
        Expanded(
            child: Slider(value: v.clamp(min, max).toDouble(), min: min, max: max, activeColor: kCyan, onChanged: on)),
        SizedBox(
            width: 30,
            child: Tx(v.round().toString(),
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 12, color: Colors.white60))),
      ]);

  List<Widget> _colorControls() => [
        Row(children: [
          _sw(0x00B140),
          _sw(0x0047BB),
          const SizedBox(width: 6),
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
                color: Color(0xFF000000 | keyRgb),
                shape: BoxShape.circle,
                border: Border.all(color: kCyan, width: 2)),
          ),
          const SizedBox(width: 10),
          const Expanded(
              child: Tx('Tap the photo to pick the colour to remove',
                  style: TextStyle(fontSize: 12, color: Colors.white54))),
        ]),
        _sl('Tolerance', tol, 5, 110, (v) {
          setState(() => tol = v);
          _schedule();
        }),
        _sl('Softness', soft, 0, 80, (v) {
          setState(() => soft = v);
          _schedule();
        }),
      ];

  List<Widget> _autoControls() => [
        const Tx(
            'Removes the plain background that touches the photo edges. Works best on one-colour backgrounds.',
            style: TextStyle(fontSize: 12, color: Colors.white54)),
        _sl('Tolerance', autoTol, 5, 140, (v) {
          setState(() => autoTol = v);
          _schedule();
        }),
      ];

  List<Widget> _eraserControls() => [
        const Tx('Drag on the photo. The circle above your finger shows the exact spot.',
            style: TextStyle(fontSize: 12, color: Colors.white54)),
        _sl('Brush', brush, 10, 160, (v) => setState(() => brush = v)),
      ];
}

// ============================================================================
class _CanvasPainter extends CustomPainter {
  final ui.Image img;
  final ui.Image checker;
  final List<Stroke> strokes;
  final Size view; // size of the main canvas (the image is fitted into it)
  final _Live model;
  final double zoom;
  final Offset? focus;
  _CanvasPainter({
    required this.img,
    required this.checker,
    required this.strokes,
    required this.view,
    required this.model,
    this.zoom = 1,
    this.focus,
  }) : super(repaint: model);

  @override
  void paint(Canvas canvas, Size size) {
    final iw = img.width.toDouble(), ih = img.height.toDouble();
    final sc = math.min(view.width / iw, view.height / ih);
    final rect = Rect.fromLTWH((view.width - iw * sc) / 2, (view.height - ih * sc) / 2, iw * sc, ih * sc);
    canvas.save();
    if (focus != null) {
      // loupe: the touched point is moved to the centre and scaled up
      canvas.translate(size.width / 2, size.height / 2);
      canvas.scale(zoom);
      canvas.translate(-focus!.dx, -focus!.dy);
    } else {
      canvas.clipRect(Offset.zero & size);
    }
    canvas.drawRect(
        rect,
        Paint()
          ..shader = ui.ImageShader(checker, ui.TileMode.repeated, ui.TileMode.repeated,
              Float64List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1])));
    canvas.saveLayer(rect, Paint());
    canvas.drawImageRect(img, Rect.fromLTWH(0, 0, iw, ih), rect, Paint()..filterQuality = FilterQuality.medium);
    RbImage.paintStrokes(canvas, strokes, sc, rect.topLeft);
    final live = model.live;
    if (live != null) RbImage.paintStrokes(canvas, [live], sc, rect.topLeft);
    canvas.restore(); // saveLayer
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CanvasPainter o) =>
      o.img != img || o.strokes != strokes || o.view != view || o.focus != focus || o.zoom != zoom;
}

class _RingPainter extends CustomPainter {
  final double radius;
  _RingPainter(this.radius);
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    canvas.drawCircle(c, radius, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = Colors.black54);
    canvas.drawCircle(c, radius, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = Colors.white);
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.radius != radius;
}
