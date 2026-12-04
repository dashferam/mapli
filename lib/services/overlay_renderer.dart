import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../models/item.dart';
import 'apple_emoji.dart';
import 'font_registry.dart';

/// Text / sticker look. The same style functions feed the live preview
/// ([textWidget]) and the export ([renderPng]: transparent PNG laid over the
/// video by FFmpeg), so both match. Persian, emoji etc. need no font handling
/// inside FFmpeg.
class OverlayRenderer {
  static final Map<String, Paint> _strokePaints = {};

  static Paint _strokePaint(double w, int color) {
    if (_strokePaints.length > 48) _strokePaints.clear();
    return _strokePaints.putIfAbsent(
        '${w.toStringAsFixed(1)}_$color',
        () => Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..color = Color(color));
  }

  static TextDirection dirOf(String s) {
    for (final r in s.runes) {
      if ((r >= 0x0590 && r <= 0x08FF) || (r >= 0xFB1D && r <= 0xFEFC)) {
        return TextDirection.rtl;
      }
      if ((r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A)) {
        return TextDirection.ltr;
      }
    }
    return TextDirection.ltr;
  }

  static String? _family(Item it) =>
      (it.kind == Kind.text && it.font.isNotEmpty) ? it.font : null;

  static List<Shadow>? _shadows(Item it, double fs) {
    if (it.kind != Kind.text) return null;
    if (it.glow > 0) {
      final g = Color(it.glowColor);
      return [
        Shadow(color: g, blurRadius: fs * .12 * it.glow),
        Shadow(color: g.withAlpha(225), blurRadius: fs * .35 * it.glow),
        Shadow(color: g.withAlpha(150), blurRadius: fs * .85 * it.glow),
      ];
    }
    if (it.strokeW > 0) return null;
    return const [
      Shadow(color: Color(0x99000000), blurRadius: 4, offset: Offset(0, 1))
    ];
  }

  /// fill layer (with the bloom shadows)
  static TextStyle styleFor(Item it, double canvasW) {
    final fs = it.size * canvasW;
    return TextStyle(
      color: Color(it.color),
      fontSize: fs,
      fontFamily: _family(it),
      decoration: TextDecoration.none,
      fontWeight: it.bold ? FontWeight.w700 : FontWeight.w400,
      shadows: _shadows(it, fs),
    );
  }

  /// outline layer, painted over the fill; null when the item has no outline
  static TextStyle? strokeStyleFor(Item it, double canvasW) {
    if (it.kind != Kind.text || it.strokeW <= 0) return null;
    final fs = it.size * canvasW;
    return TextStyle(
      fontSize: fs,
      fontFamily: _family(it),
      decoration: TextDecoration.none,
      fontWeight: it.bold ? FontWeight.w700 : FontWeight.w400,
      foreground: _strokePaint(it.strokeW * fs, it.strokeColor),
    );
  }

  /// Live preview widget.
  static Widget textWidget(Item it, double canvasW) {
    final dir = dirOf(it.text);
    final key = ValueKey('${it.font}_${FontRegistry.loadedGen}');
    final runs = AppleEmoji.split(it.text);
    final emo = AppleEmoji.hasEmoji(runs); // emoji -> iPhone-style images
    final fillStyle = styleFor(it, canvasW);
    final fill = emo
        ? Text.rich(AppleEmoji.previewSpan(runs, fillStyle),
            key: key, textAlign: TextAlign.center, textDirection: dir)
        : Text(it.text,
            key: key,
            textAlign: TextAlign.center,
            textDirection: dir,
            style: fillStyle);
    final st = strokeStyleFor(it, canvasW);
    Widget w = fill;
    if (st != null) {
      w = Stack(clipBehavior: Clip.none, children: [
        fill,
        emo
            ? Text.rich(AppleEmoji.previewSpan(runs, st, paint: false),
                textAlign: TextAlign.center, textDirection: dir)
            : Text(it.text,
                textAlign: TextAlign.center, textDirection: dir, style: st),
      ]);
    }
    // the blurred glow is rasterised once and reused while the playhead moves
    return it.glow > 0 ? RepaintBoundary(child: w) : w;
  }

  static Future<File> renderPng(Item it, double canvasW, String path) async {
    await FontRegistry.ensureLoaded(it.font, it.fontPath);
    final dir = dirOf(it.text);
    final runs = await AppleEmoji.prepare(it.text);
    final emo = AppleEmoji.hasEmoji(runs);
    TextPainter mk(TextStyle s) {
      final tp = TextPainter(
          text: emo
              ? AppleEmoji.exportSpan(runs, s)
              : TextSpan(text: it.text, style: s),
          textDirection: dir,
          textAlign: TextAlign.center);
      if (emo) tp.setPlaceholderDimensions(AppleEmoji.dims(runs, s.fontSize ?? 40));
      return tp..layout();
    }
    final style = styleFor(it, canvasW);
    final tp = mk(style);
    final st = strokeStyleFor(it, canvasW);
    final tps = st == null ? null : mk(st);
    final fs = style.fontSize ?? 40.0;
    final extra = (it.kind == Kind.text ? it.glow * fs * .9 : 0.0) + it.strokeW * fs;
    final pad = (fs * .15 + extra).ceilToDouble() + 4;
    var w = (tp.width + pad * 2).ceil();
    var h = (tp.height + pad * 2).ceil();
    if (w.isOdd) w++;
    if (h.isOdd) h++;
    final rec = ui.PictureRecorder();
    final cv = Canvas(rec);
    tp.paint(cv, Offset(pad, pad));
    if (emo) AppleEmoji.paintImages(cv, tp, runs, Offset(pad, pad));
    tps?.paint(cv, Offset(pad, pad));
    final img = await rec.endRecording().toImage(w, h);
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    final f = File(path);
    await f.writeAsBytes(bd!.buffer.asUint8List(), flush: true);
    img.dispose();
    return f;
  }
}
