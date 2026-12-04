import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:video_player/video_player.dart';
import '../models/fx.dart';
import '../models/item.dart';
import '../services/editor_controller.dart';
import '../services/overlay_renderer.dart';
import '../theme.dart';

class _PointLayout extends SingleChildLayoutDelegate {
  final double ox, oy;
  _PointLayout(this.ox, this.oy);
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) => const BoxConstraints();
  @override
  Offset getPositionForChild(Size size, Size child) =>
      Offset(ox * size.width - child.width / 2, oy * size.height - child.height / 2);
  @override
  bool shouldRelayout(_PointLayout o) => o.ox != ox || o.oy != oy;
}

class _MaskClipper extends CustomClipper<Path> {
  final String mask;
  _MaskClipper(this.mask);
  @override
  Path getClip(Size s) {
    final p = Path();
    switch (mask) {
      case 'circle':
        p.addOval(Rect.fromCircle(
            center: s.center(Offset.zero), radius: math.min(s.width, s.height) / 2));
        break;
      case 'rect':
        p.addRect(Rect.fromLTRB(s.width * .12, s.height * .12, s.width * .88, s.height * .88));
        break;
      case 'cinema':
        p.addRect(Rect.fromLTRB(0, s.height * .125, s.width, s.height * .875));
        break;
      case 'tall':
        p.addRect(Rect.fromLTRB(s.width * .18, 0, s.width * .82, s.height));
        break;
      default:
        p.addRect(Offset.zero & s);
    }
    return p;
  }

  @override
  bool shouldReclip(_MaskClipper o) => o.mask != mask;
}

class _Framed {
  final Widget w;
  final Size s;
  _Framed(this.w, this.s);
}

/// crop -> rotate -> flip of the raw source; returns widget + its natural size
_Framed? framed(Item it, VideoPlayerController? c) {
  Size src;
  Widget sw;
  if (it.kind == Kind.video) {
    if (c == null || !c.value.isInitialized || c.value.size.isEmpty) return null;
    src = c.value.size;
    sw = VideoPlayer(c);
  } else {
    src = Size(it.w > 0 ? it.w.toDouble() : 1600, it.h > 0 ? it.h.toDouble() : 900);
    sw = Image.file(File(it.path),
        fit: BoxFit.fill,
        cacheWidth: 1280,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.black26));
  }
  final l = it.cropL, t = it.cropT, r = it.cropR, b = it.cropB;
  final wf = 1 - l - r, hf = 1 - t - b;
  final ax = (l + r) == 0 ? 0.0 : 2 * l / (l + r) - 1;
  final ay = (t + b) == 0 ? 0.0 : 2 * t / (t + b) - 1;
  Widget w = SizedBox(
      width: src.width * wf,
      height: src.height * hf,
      child: ClipRect(
          child: OverflowBox(
              alignment: Alignment(ax, ay),
              minWidth: src.width,
              maxWidth: src.width,
              minHeight: src.height,
              maxHeight: src.height,
              child: sw)));
  var s = Size(src.width * wf, src.height * hf);
  final q = it.rot % 4;
  if (q != 0) {
    w = RotatedBox(quarterTurns: q, child: w);
    if (q.isOdd) s = Size(s.height, s.width);
  }
  if (it.flipH || it.flipV) {
    w = Transform.flip(flipX: it.flipH, flipY: it.flipV, child: w);
  }
  if (hasColor(it) || it.effect == 'negative') {
    w = ColorFiltered(colorFilter: ColorFilter.matrix(previewAff(it).matrix()), child: w);
  }
  return _Framed(w, s);
}

Widget _animate(Item it, int local, Widget child) {
  double op = 1, zs = 1;
  if (it.animIn != 'none') {
    final p = (local / 500).clamp(0.0, 1.0);
    if (it.animIn == 'fade') op *= p;
    if (it.animIn == 'zoom') zs += .3 * (1 - p);
  }
  if (it.animOut != 'none') {
    final q = ((it.durMs - local) / 500).clamp(0.0, 1.0);
    if (it.animOut == 'fade') op *= q;
    if (it.animOut == 'zoom') zs += .3 * (1 - q);
  }
  if (zs != 1) child = Transform.scale(scale: zs, child: child);
  if (op < 1) child = Opacity(opacity: op, child: child);
  return _lottieOverlay(it, local, child);
}

/// Downloaded Lottie animation layered over the clip during its first
/// (slot "in") or last (slot "out") 1.5 s. Preview only for now.
const _lottieMs = 1500;
Widget _lottieOverlay(Item it, int local, Widget child) {
  if (it.lottiePath.isEmpty) return child;
  double p;
  if (it.lottieSlot == 'fx') {
    p = (local % 2000) / 2000.0; // loops for the whole clip
  } else if (it.lottieSlot == 'in') {
    if (local >= _lottieMs) return child;
    p = local / _lottieMs;
  } else {
    final st = it.durMs - _lottieMs;
    if (local < st) return child;
    p = (local - st) / _lottieMs;
  }
  final f = File(it.lottiePath);
  if (!f.existsSync()) return child;
  return Stack(alignment: Alignment.center, children: [
    child,
    Positioned.fill(
        child: IgnorePointer(
            child: Lottie.file(f,
                controller: AlwaysStoppedAnimation(p.clamp(0.0, 1.0)),
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const SizedBox.shrink()))),
  ]);
}

class PreviewView extends StatefulWidget {
  final EditorController ctl;
  const PreviewView({super.key, required this.ctl});
  @override
  State<PreviewView> createState() => _PreviewViewState();
}

class _PreviewViewState extends State<PreviewView> {
  double _s0 = 1;

  Widget _main(Item it, int local, Size cv) {
    final c = widget.ctl.engine.ctrlOf(it.id);
    final fr = framed(it, c);
    if (fr == null) return const SizedBox.shrink();
    Widget w = SizedBox(
        width: cv.width,
        height: cv.height,
        child: FittedBox(
            fit: it.fill ? BoxFit.cover : BoxFit.contain,
            clipBehavior: Clip.hardEdge,
            child: SizedBox.fromSize(size: fr.s, child: fr.w)));
    if (it.scale != 1) w = Transform.scale(scale: it.scale, child: w);
    switch (it.effect) {
      case 'blur':
        final sg = cv.width / 55;
        w = ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: sg, sigmaY: sg, tileMode: TileMode.clamp),
            child: w);
        break;
      case 'vignette':
        w = Stack(fit: StackFit.passthrough, children: [
          w,
          const Positioned.fill(
              child: IgnorePointer(
                  child: DecoratedBox(
                      decoration: BoxDecoration(
                          gradient: RadialGradient(radius: .85, colors: [
                            Color(0x00000000),
                            Color(0xB3000000)
                          ], stops: [
                            .5,
                            1
                          ]))))),
        ]);
        break;
      case 'zoompunch':
        final tz = widget.ctl.engine.time.value / 1000.0;
        w = Transform.scale(scale: 1 + .1 * (.5 + .5 * math.sin(tz * 8)), child: w);
        break;
      case 'flash':
        final tf = widget.ctl.engine.time.value / 1000.0;
        final fa = .6 * math.pow(math.max(0.0, math.sin(tf * 6)), 8).toDouble();
        w = Stack(fit: StackFit.passthrough, children: [
          w,
          Positioned.fill(
              child: IgnorePointer(
                  child: ColoredBox(color: Colors.white.withOpacity(fa.clamp(0.0, 1.0))))),
        ]);
        break;
      case 'shake':
        final t = widget.ctl.engine.time.value / 1000.0;
        w = Transform.translate(
            offset: Offset(-cv.width * .03 * math.sin(t * 18) / .92,
                -cv.height * .03 * math.cos(t * 23) / .92),
            child: Transform.scale(scale: 1 / .92, child: w));
        break;
    }
    if (it.mask != 'none') {
      w = ClipPath(clipper: _MaskClipper(it.mask), child: w);
    }
    return _animate(it, local, w);
  }

  Widget _floating(Item it, int local, Size cv, bool selected) {
    Widget child;
    if (it.kind == Kind.text || it.kind == Kind.sticker) {
      child = OverlayRenderer.textWidget(it, cv.width);
    } else {
      final fr = framed(it, widget.ctl.engine.ctrlOf(it.id));
      if (fr == null) return const SizedBox.shrink();
      final ow = it.oscale * cv.width;
      final oh = ow / (fr.s.width / fr.s.height);
      child = SizedBox(
          width: ow,
          height: oh,
          child: FittedBox(
              fit: BoxFit.fill, child: SizedBox.fromSize(size: fr.s, child: fr.w)));
    }
    if (it.keyBlack) {
      // alpha = brightness, so black becomes transparent (screen-like look)
      child = ColorFiltered(
          colorFilter: const ColorFilter.matrix(<double>[
            1, 0, 0, 0, 0,
            0, 1, 0, 0, 0,
            0, 0, 1, 0, 0,
            .299 * 2.2, .587 * 2.2, .114 * 2.2, 0, 0,
          ]),
          child: child);
    }
    if (it.opacity < 1) child = Opacity(opacity: it.opacity, child: child);
    child = _animate(it, local, child);
    if (selected) {
      child = DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(border: Border.all(color: kCyan, width: 1.5)),
          child: child);
    }
    return Positioned.fill(
        child: CustomSingleChildLayout(delegate: _PointLayout(it.ox, it.oy), child: child));
  }

  @override
  Widget build(BuildContext context) {
    final ctl = widget.ctl;
    return LayoutBuilder(builder: (context, box) {
      final cvs = ctl.project.canvas();
      final r = cvs.width / cvs.height;
      final cw = math.min(box.maxWidth, box.maxHeight * r);
      final cv = Size(cw, cw / r);
      return Center(
        child: AnimatedBuilder(
          animation: Listenable.merge([ctl, ctl.engine, ctl.engine.time]),
          builder: (context, _) {
            final p = ctl.project;
            final t = ctl.engine.time.value;
            final m = p.mainAt(t);
            final kids = <Widget>[];
            if (m != null) {
              kids.add(_main(m, t - p.startOf(m), cv));
            } else {
              kids.add(const Center(
                  child: Icon(Icons.movie_outlined, color: Colors.white24, size: 44)));
            }
            Item? sel = ctl.selected;
            for (final it in p.items) {
              if (it.isMain || it.kind == Kind.audio) continue;
              final s = p.startOf(it);
              if (t < s || t >= s + it.durMs) continue;
              kids.add(_floating(it, t - s, cv, sel != null && sel.id == it.id));
            }
            if (sel != null && sel.isFloating) {
              final it = sel;
              kids.add(Positioned.fill(
                  child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onScaleStart: (_) {
                  ctl.begin();
                  _s0 = it.kind == Kind.video || it.kind == Kind.photo ? it.oscale : it.size;
                },
                onScaleUpdate: (d) => ctl.touch(() {
                  it.ox = (it.ox + d.focalPointDelta.dx / cv.width).clamp(0.0, 1.0).toDouble();
                  it.oy = (it.oy + d.focalPointDelta.dy / cv.height).clamp(0.0, 1.0).toDouble();
                  if (d.scale != 1.0) {
                    if (it.kind == Kind.video || it.kind == Kind.photo) {
                      it.oscale = (_s0 * d.scale).clamp(.05, 1.5).toDouble();
                    } else {
                      it.size = (_s0 * d.scale).clamp(.02, .6).toDouble();
                    }
                  }
                }),
              )));
            }
            return Container(
              width: cv.width,
              height: cv.height,
              color: Colors.black,
              child: ClipRect(child: Stack(fit: StackFit.expand, children: kids)),
            );
          },
        ),
      );
    });
  }
}
