import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/painting.dart';

/// One eraser stroke, in IMAGE pixel coordinates. [r] is the brush diameter.
class Stroke {
  final List<Offset> pts;
  final double r;
  Stroke(this.pts, this.r);
}

class KeyArgs {
  final Uint8List rgba; // straight (un-premultiplied) RGBA
  final int w, h, kr, kg, kb;
  final double tol, soft;
  const KeyArgs(this.rgba, this.w, this.h, this.kr, this.kg, this.kb, this.tol, this.soft);
}

class AutoArgs {
  final Uint8List rgba;
  final int w, h;
  final double tol;
  const AutoArgs(this.rgba, this.w, this.h, this.tol);
}

// ---------------------------------------------------------------------------
// These two run in a background isolate (compute) and return PREMULTIPLIED
// RGBA, ready for decodeImageFromPixels.
// ---------------------------------------------------------------------------

/// Removes one colour (green screen etc.). Works on the colour (chroma) plane
/// so shadows / brightness changes of the screen are still removed; the
/// brightness counts more when the key colour is grey or white.
Uint8List chromaKeyPremul(KeyArgs a) {
  final src = a.rgba;
  final out = Uint8List(src.length);
  double cb(num r, num g, num b) => -0.168736 * r - 0.331264 * g + 0.5 * b;
  double cr(num r, num g, num b) => 0.5 * r - 0.418688 * g - 0.081312 * b;
  double yy(num r, num g, num b) => 0.299 * r + 0.587 * g + 0.114 * b;
  final kcb = cb(a.kr, a.kg, a.kb), kcr = cr(a.kr, a.kg, a.kb), ky = yy(a.kr, a.kg, a.kb);
  final kChroma = math.sqrt(kcb * kcb + kcr * kcr);
  final wy = (1 - (kChroma / 80).clamp(0.0, 1.0).toDouble()) + 0.15;
  final greenKey = a.kg > a.kr && a.kg > a.kb;
  final blueKey = a.kb > a.kr && a.kb > a.kg;
  final t0 = a.tol;
  final t1 = a.tol + math.max(1.0, a.soft);
  for (var i = 0; i + 3 < src.length; i += 4) {
    final al = src[i + 3];
    if (al == 0) continue;
    var r = src[i], g = src[i + 1], b = src[i + 2];
    final dcb = cb(r, g, b) - kcb;
    final dcr = cr(r, g, b) - kcr;
    final dy = (yy(r, g, b) - ky) * wy;
    final d = math.sqrt(dcb * dcb + dcr * dcr + dy * dy);
    double k;
    if (d <= t0) {
      continue; // fully keyed out: stays 0,0,0,0
    } else if (d >= t1) {
      k = 1;
    } else {
      k = (d - t0) / (t1 - t0);
      // edge pixels: remove the green / blue colour spill
      if (greenKey) g = math.min(g, math.max(r, b));
      if (blueKey) b = math.min(b, math.max(r, g));
    }
    final na = al * k;
    out[i] = (r * na / 255).round();
    out[i + 1] = (g * na / 255).round();
    out[i + 2] = (b * na / 255).round();
    out[i + 3] = na.round();
  }
  return out;
}

/// Non-AI "auto" removal: finds the most common colour along the photo border
/// and removes everything of a similar colour that is connected to the border
/// (flood fill), then softens the cut edge by one pixel.
Uint8List autoBgPremul(AutoArgs a) {
  final w = a.w, h = a.h, src = a.rgba, n = w * h;
  final bins = Int32List(32768);
  int binOf(int p) {
    final i = p * 4;
    return ((src[i] >> 3) << 10) | ((src[i + 1] >> 3) << 5) | (src[i + 2] >> 3);
  }

  void border(void Function(int) f) {
    for (var x = 0; x < w; x++) {
      f(x);
      f((h - 1) * w + x);
    }
    for (var y = 0; y < h; y++) {
      f(y * w);
      f(y * w + w - 1);
    }
  }

  border((p) {
    if (src[p * 4 + 3] >= 10) bins[binOf(p)]++;
  });
  var best = 0, bc = -1;
  for (var i = 0; i < 32768; i++) {
    if (bins[i] > bc) {
      bc = bins[i];
      best = i;
    }
  }
  var sr = 0, sg = 0, sb = 0, sn = 0;
  border((p) {
    if (src[p * 4 + 3] >= 10 && binOf(p) == best) {
      sr += src[p * 4];
      sg += src[p * 4 + 1];
      sb += src[p * 4 + 2];
      sn++;
    }
  });
  final out = Uint8List(n * 4);
  if (sn == 0) {
    // border is already transparent: keep the picture as it is
    for (var i = 0; i < n * 4; i += 4) {
      final al = src[i + 3];
      out[i] = (src[i] * al / 255).round();
      out[i + 1] = (src[i + 1] * al / 255).round();
      out[i + 2] = (src[i + 2] * al / 255).round();
      out[i + 3] = al;
    }
    return out;
  }
  final br = sr / sn, bg = sg / sn, bb = sb / sn;
  final tol2 = a.tol * a.tol;
  bool isBg(int p) {
    final i = p * 4;
    if (src[i + 3] < 10) return true;
    final dr = src[i] - br, dg = src[i + 1] - bg, db = src[i + 2] - bb;
    return dr * dr + dg * dg + db * db <= tol2;
  }

  final mask = Uint8List(n); // 1 = background
  final q = Int32List(n);
  var head = 0, tail = 0;
  void seed(int p) {
    if (mask[p] == 0 && isBg(p)) {
      mask[p] = 1;
      q[tail++] = p;
    }
  }

  border(seed);
  while (head < tail) {
    final p = q[head++];
    final x = p % w, y = p ~/ w;
    if (x > 0) seed(p - 1);
    if (x < w - 1) seed(p + 1);
    if (y > 0) seed(p - w);
    if (y < h - 1) seed(p + w);
  }
  // soften: a kept pixel next to background gets the share of kept pixels in
  // its 3x3 neighbourhood as opacity
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final p = y * w + x;
      if (mask[p] == 1) continue;
      final i = p * 4;
      var al = src[i + 3].toDouble();
      var kept = 0, cnt = 0;
      for (var dy = -1; dy <= 1; dy++) {
        final yy = y + dy;
        if (yy < 0 || yy >= h) continue;
        for (var dx = -1; dx <= 1; dx++) {
          final xx = x + dx;
          if (xx < 0 || xx >= w) continue;
          cnt++;
          if (mask[yy * w + xx] == 0) kept++;
        }
      }
      if (kept < cnt) al = al * kept / cnt;
      out[i] = (src[i] * al / 255).round();
      out[i + 1] = (src[i + 1] * al / 255).round();
      out[i + 2] = (src[i + 2] * al / 255).round();
      out[i + 3] = al.round();
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// image helpers (all native decoding / encoding, nothing heavy on the UI thread)
// ---------------------------------------------------------------------------
class RbImage {
  /// Decodes [path] (EXIF rotation applied by the engine), limited to
  /// [maxSide] px so editing stays light.
  static Future<ui.Image> load(String path, {int maxSide = 1280}) async {
    final bytes = await File(path).readAsBytes();
    final buf = await ui.ImmutableBuffer.fromUint8List(bytes);
    final desc = await ui.ImageDescriptor.encoded(buf);
    final big = math.max(desc.width, desc.height) > maxSide;
    final codec = await desc.instantiateCodec(
        targetWidth: big && desc.width >= desc.height ? maxSide : null,
        targetHeight: big && desc.width < desc.height ? maxSide : null);
    final fr = await codec.getNextFrame();
    codec.dispose();
    desc.dispose();
    buf.dispose();
    return fr.image;
  }

  static Future<ui.Image> fromPremul(Uint8List b, int w, int h) {
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(b, w, h, ui.PixelFormat.rgba8888, c.complete);
    return c.future;
  }

  /// straight (un-premultiplied) RGBA bytes of an image
  static Future<Uint8List?> straight(ui.Image img) async {
    final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    return bd?.buffer.asUint8List();
  }

  static Future<ui.Image> checker() {
    const s = 10.0;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.drawRect(const Rect.fromLTWH(0, 0, s * 2, s * 2), Paint()..color = const Color(0xFF2A2A3D));
    final p = Paint()..color = const Color(0xFF3A3A52);
    c.drawRect(const Rect.fromLTWH(0, 0, s, s), p);
    c.drawRect(const Rect.fromLTWH(s, s, s, s), p);
    return rec.endRecording().toImage(20, 20);
  }

  /// Draws the eraser strokes (they punch transparent holes). Used for both
  /// the on-screen canvas and the final PNG, so what you see is what you get.
  static void paintStrokes(Canvas c, List<Stroke> ss, double scale, Offset origin) {
    for (final s in ss) {
      if (s.pts.isEmpty) continue;
      final p = Paint()
        ..blendMode = BlendMode.clear
        ..isAntiAlias = true
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = s.r * scale;
      if (s.pts.length == 1) {
        p.style = PaintingStyle.fill;
        c.drawCircle(origin + s.pts.first * scale, s.r * scale / 2, p);
      } else {
        p.style = PaintingStyle.stroke;
        final path = Path();
        final f = origin + s.pts.first * scale;
        path.moveTo(f.dx, f.dy);
        for (var i = 1; i < s.pts.length; i++) {
          final o = origin + s.pts[i] * scale;
          path.lineTo(o.dx, o.dy);
        }
        c.drawPath(path, p);
      }
    }
  }

  /// Renders image + strokes to a transparent PNG file.
  static Future<bool> bake(ui.Image base, List<Stroke> strokes, String outPath) async {
    final w = base.width, h = base.height;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.saveLayer(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint());
    c.drawImage(base, Offset.zero, Paint());
    paintStrokes(c, strokes, 1.0, Offset.zero);
    c.restore();
    final img = await rec.endRecording().toImage(w, h);
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    if (bd == null) return false;
    await File(outPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);
    return true;
  }
}
