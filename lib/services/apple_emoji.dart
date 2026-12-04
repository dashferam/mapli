import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// One piece of a text: plain text, or an emoji that has an Apple image.
class EmojiRun {
  final String text;
  final String? key; // non-null => emoji with an image in the index
  const EmojiRun(this.text, [this.key]);
  bool get isEmoji => key != null;
}

/// Shows every emoji in the iPhone (Apple) look, whatever phone the text was
/// typed on. The lossless WebP images live in assets/emoji/apple/ (see tools/import_apple_emoji.py).
///
/// * The folder is scanned ONE time ([init]); name -> image path is kept in memory.
/// * Emoji with no image in the folder are left as normal text, so they show in
///   the phone's own style (no crash, nothing lost).
class AppleEmoji {
  static const dir = 'assets/emoji/apple/';
  static const double scale = 1.18; // emoji box size relative to font size

  static final Map<String, String> _index = {}; // key -> asset path
  static final Map<String, ui.Image> _images = {}; // decoded, export only
  static Future<void>? _init;

  static int get count => _index.length;
  static Future<void> init() => _init ??= _build();

  static final _nameRe = RegExp(r'^(?:emoji_?)?(?:u\+?)?[0-9a-f]{2,6}(?:[_\- ]+(?:u\+?)?[0-9a-f]{2,6})*$');

  /// "1F468_200D_1F469.png", "emoji_u1f4a9.png", "1f480-fe0f.png" -> "1f468-200d-1f469" / "1f4a9" / "1f480"
  static String? keyOfFile(String path) {
    var name = path.split('/').last;
    final dot = name.lastIndexOf('.');
    if (dot > 0) name = name.substring(0, dot);
    name = name.toLowerCase();
    if (!_nameRe.hasMatch(name)) return null;
    name = name.replaceFirst(RegExp(r'^emoji_?'), '');
    final parts = <String>[];
    for (final t in name.split(RegExp(r'[_\- ]+'))) {
      final v = int.tryParse(t.replaceFirst(RegExp(r'^u\+?'), ''), radix: 16);
      if (v == null || v > 0x10FFFF) return null;
      if (v == 0xFE0F) continue;
      parts.add(v.toRadixString(16));
    }
    return parts.isEmpty ? null : parts.join('-');
  }

  static Future<void> _build() async {
    try {
      final man = await AssetManifest.loadFromAssetBundle(rootBundle);
      for (final p in man.listAssets()) {
        if (!p.startsWith(dir) || !(p.toLowerCase().endsWith('.webp') || p.toLowerCase().endsWith('.png'))) continue;
        final k = keyOfFile(p);
        if (k != null) _index.putIfAbsent(k, () => p);
      }
    } catch (_) {
      // no manifest / no images: everything falls back to the system emoji
    }
  }

  // ---- splitting a string into text + emoji runs ----

  static bool _isSkin(int c) => c >= 0x1F3FB && c <= 0x1F3FF;
  static bool _isRi(int c) => c >= 0x1F1E6 && c <= 0x1F1FF;
  static bool _isTag(int c) => c >= 0xE0020 && c <= 0xE007F;
  static bool _isKeycapBase(int c) =>
      (c >= 0x30 && c <= 0x39) || c == 0x23 || c == 0x2A;

  static List<EmojiRun> split(String text) {
    if (_index.isEmpty || text.isEmpty) return [EmojiRun(text)];
    final r = text.runes.toList();
    final out = <EmojiRun>[];
    final buf = StringBuffer();
    void flush() {
      if (buf.isNotEmpty) {
        out.add(EmojiRun(buf.toString()));
        buf.clear();
      }
    }

    var i = 0;
    while (i < r.length) {
      final c = r[i];
      final nx = i + 1 < r.length ? r[i + 1] : -1;
      var j = i + 1; // end (exclusive) of the candidate cluster
      var cand = false;
      if (_isRi(c)) {
        cand = true;
        if (_isRi(nx)) j++;
      } else if (_isKeycapBase(c)) {
        if (nx == 0x20E3) {
          cand = true;
          j = i + 2;
        } else if (nx == 0xFE0F && i + 2 < r.length && r[i + 2] == 0x20E3) {
          cand = true;
          j = i + 3;
        }
      } else if (c >= 0x1F000) {
        cand = true;
      } else if (c >= 0x2190 && c <= 0x2BFF) {
        cand = true;
      } else if (c == 0xA9 || c == 0xAE || c == 0x203C || c == 0x2049 ||
          c == 0x2122 || c == 0x2139 || c == 0x3030 || c == 0x303D ||
          c == 0x3297 || c == 0x3299) {
        cand = nx == 0xFE0F; // plain ©, ® etc. stay normal text
      }
      if (!cand) {
        buf.writeCharCode(c);
        i++;
        continue;
      }
      if (!_isRi(c) && !_isKeycapBase(c)) {
        while (j < r.length) {
          final d = r[j];
          if (d == 0xFE0F || _isSkin(d) || _isTag(d) || d == 0x20E3) {
            j++;
          } else if (d == 0x200D && j + 1 < r.length) {
            j += 2;
          } else {
            break;
          }
        }
      }
      final cl = r.sublist(i, j);
      final key = cl
          .where((e) => e != 0xFE0F)
          .map((e) => e.toRadixString(16))
          .join('-');
      if (_index.containsKey(key)) {
        flush();
        out.add(EmojiRun(String.fromCharCodes(cl), key));
      } else {
        buf.write(String.fromCharCodes(cl)); // no image -> phone's own emoji
      }
      i = j;
    }
    flush();
    return out;
  }

  static bool hasEmoji(List<EmojiRun> runs) => runs.any((e) => e.isEmoji);

  // ---- preview ----

  /// [paint] false = same-size empty boxes (used by the outline layer).
  static InlineSpan previewSpan(List<EmojiRun> runs, TextStyle style, {bool paint = true}) {
    final s = (style.fontSize ?? 40) * scale;
    return TextSpan(style: style, children: [
      for (final e in runs)
        if (!e.isEmoji)
          TextSpan(text: e.text)
        else
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: SizedBox(
              width: s,
              height: s,
              child: paint
                  ? Image.asset(_index[e.key]!,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      filterQuality: FilterQuality.medium,
                      errorBuilder: (_, __, ___) => const SizedBox())
                  : null,
            ),
          ),
    ]);
  }

  // ---- export (PNG laid over the video) ----

  /// Splits the text and decodes the images it needs. Emoji whose image fails
  /// to load are dropped from the index, so they fall back to system emoji.
  static Future<List<EmojiRun>> prepare(String text) async {
    var runs = split(text);
    var bad = false;
    for (final e in runs.where((e) => e.isEmoji)) {
      if (_images.containsKey(e.key)) continue;
      try {
        final data = await rootBundle.load(_index[e.key]!);
        final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
        _images[e.key!] = (await codec.getNextFrame()).image;
      } catch (_) {
        _index.remove(e.key);
        bad = true;
      }
    }
    return bad ? split(text) : runs;
  }

  static InlineSpan exportSpan(List<EmojiRun> runs, TextStyle style) {
    final s = (style.fontSize ?? 40) * scale;
    return TextSpan(style: style, children: [
      for (final e in runs)
        if (!e.isEmoji)
          TextSpan(text: e.text)
        else
          WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: SizedBox(width: s, height: s)),
    ]);
  }

  static List<PlaceholderDimensions> dims(List<EmojiRun> runs, double fontSize) {
    final s = fontSize * scale;
    return [
      for (final e in runs)
        if (e.isEmoji)
          PlaceholderDimensions(
              size: Size(s, s), alignment: ui.PlaceholderAlignment.middle)
    ];
  }

  /// Paints the emoji images into the boxes the TextPainter reserved for them.
  static void paintImages(
      Canvas cv, TextPainter tp, List<EmojiRun> runs, Offset origin) {
    final boxes = tp.inlinePlaceholderBoxes;
    if (boxes == null) return;
    final emo = runs.where((e) => e.isEmoji).toList();
    final paint = Paint()..filterQuality = FilterQuality.high;
    for (var k = 0; k < emo.length && k < boxes.length; k++) {
      final img = _images[emo[k].key];
      if (img == null) continue;
      final b = boxes[k];
      cv.drawImageRect(
          img,
          Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
          Rect.fromLTRB(b.left, b.top, b.right, b.bottom).shift(origin),
          paint);
    }
  }
}
