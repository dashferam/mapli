import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show Size;

enum Kind { video, photo, text, sticker, audio }

int _idc = 0;
String newId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${(_idc++).toRadixString(36)}';

double _d(dynamic v, double d) => (v as num?)?.toDouble() ?? d;
int _i(dynamic v, int d) => (v as num?)?.toInt() ?? d;

/// One element on the timeline. track: main | overlay | text | audio
class Item {
  String id;
  Kind kind;
  String track;
  String path = '';
  String assetId = '';
  String name = '';
  int w = 0, h = 0;
  int srcDurMs = 0, inMs = 0, outMs = 3000, startMs = 0;
  String? linkId; // main clip id; startMs becomes an offset from that clip
  double volume = 1;
  double brightness = 0, contrast = 1, saturation = 1, warmth = 0, opacity = 1;
  String filter = 'none', effect = 'none', mask = 'none';
  String animIn = 'none', animOut = 'none';
  // downloaded Lottie animation layered on the clip ('' = none); slot = 'in' | 'out'
  String lottiePath = '', lottieName = '', lottieSlot = 'in'; // slot: in | out | fx
  bool keyBlack = false; // overlay footage on black: drop the black (screen-like)
  double cropL = 0, cropT = 0, cropR = 0, cropB = 0;
  int rot = 0;
  bool flipH = false, flipV = false, fill = false;
  double scale = 1;
  double ox = .5, oy = .5, oscale = .4;
  String text = '';
  int color = 0xFFFFFFFF;
  double size = .08;
  bool bold = true;
  String font = ''; // font family ('' = default font)
  String fontPath = ''; // file of a user-added font ('' for bundled fonts)
  String txtFx = 'none'; // id of the chosen effect preset (UI highlight only)
  double strokeW = 0; // outline width as a fraction of the font size
  int strokeColor = 0xFFFFFFFF;
  double glow = 0; // bloom strength 0..1
  int glowColor = 0xFF8B5CF6;

  Item(this.id, this.kind, this.track);

  int get durMs => outMs - inMs;
  bool get isMain => track == 'main';
  bool get isVisual => kind == Kind.video || kind == Kind.photo;
  bool get isPlayable => kind == Kind.video || kind == Kind.audio;
  bool get isFloating => !isMain && kind != Kind.audio; // movable on canvas

  Map<String, dynamic> toJson() => {
        'id': id, 'kind': kind.index, 'track': track, 'path': path,
        'assetId': assetId, 'name': name, 'w': w, 'h': h,
        'srcDurMs': srcDurMs, 'inMs': inMs, 'outMs': outMs, 'startMs': startMs,
        'linkId': linkId, 'volume': volume, 'brightness': brightness,
        'contrast': contrast, 'saturation': saturation, 'warmth': warmth,
        'opacity': opacity, 'filter': filter, 'effect': effect, 'mask': mask,
        'animIn': animIn, 'animOut': animOut, 'lottiePath': lottiePath,
        'lottieName': lottieName, 'lottieSlot': lottieSlot, 'keyBlack': keyBlack, 'cropL': cropL, 'cropT': cropT,
        'cropR': cropR, 'cropB': cropB, 'rot': rot, 'flipH': flipH,
        'flipV': flipV, 'fill': fill, 'scale': scale, 'ox': ox, 'oy': oy,
        'oscale': oscale, 'text': text, 'color': color, 'size': size,
        'bold': bold, 'font': font, 'fontPath': fontPath, 'txtFx': txtFx,
        'strokeW': strokeW, 'strokeColor': strokeColor, 'glow': glow,
        'glowColor': glowColor,
      };

  factory Item.fromJson(Map<String, dynamic> j) {
    final it = Item(j['id'] as String, Kind.values[_i(j['kind'], 0)],
        (j['track'] as String?) ?? 'main');
    it.path = (j['path'] as String?) ?? '';
    it.assetId = (j['assetId'] as String?) ?? '';
    it.name = (j['name'] as String?) ?? '';
    it.w = _i(j['w'], 0);
    it.h = _i(j['h'], 0);
    it.srcDurMs = _i(j['srcDurMs'], 0);
    it.inMs = _i(j['inMs'], 0);
    it.outMs = _i(j['outMs'], 3000);
    it.startMs = _i(j['startMs'], 0);
    it.linkId = j['linkId'] as String?;
    it.volume = _d(j['volume'], 1);
    it.brightness = _d(j['brightness'], 0);
    it.contrast = _d(j['contrast'], 1);
    it.saturation = _d(j['saturation'], 1);
    it.warmth = _d(j['warmth'], 0);
    it.opacity = _d(j['opacity'], 1);
    it.filter = (j['filter'] as String?) ?? 'none';
    it.effect = (j['effect'] as String?) ?? 'none';
    it.mask = (j['mask'] as String?) ?? 'none';
    it.animIn = (j['animIn'] as String?) ?? 'none';
    it.animOut = (j['animOut'] as String?) ?? 'none';
    it.lottiePath = (j['lottiePath'] as String?) ?? '';
    it.lottieName = (j['lottieName'] as String?) ?? '';
    it.lottieSlot = (j['lottieSlot'] as String?) ?? 'in';
    it.keyBlack = (j['keyBlack'] as bool?) ?? false;
    it.cropL = _d(j['cropL'], 0);
    it.cropT = _d(j['cropT'], 0);
    it.cropR = _d(j['cropR'], 0);
    it.cropB = _d(j['cropB'], 0);
    it.rot = _i(j['rot'], 0);
    it.flipH = (j['flipH'] as bool?) ?? false;
    it.flipV = (j['flipV'] as bool?) ?? false;
    it.fill = (j['fill'] as bool?) ?? false;
    it.scale = _d(j['scale'], 1);
    it.ox = _d(j['ox'], .5);
    it.oy = _d(j['oy'], .5);
    it.oscale = _d(j['oscale'], .4);
    it.text = (j['text'] as String?) ?? '';
    it.color = _i(j['color'], 0xFFFFFFFF);
    it.size = _d(j['size'], .08);
    it.bold = (j['bold'] as bool?) ?? true;
    it.font = (j['font'] as String?) ?? '';
    it.fontPath = (j['fontPath'] as String?) ?? '';
    it.txtFx = (j['txtFx'] as String?) ?? 'none';
    it.strokeW = _d(j['strokeW'], 0);
    it.strokeColor = _i(j['strokeColor'], 0xFFFFFFFF);
    it.glow = _d(j['glow'], 0);
    it.glowColor = _i(j['glowColor'], 0xFF8B5CF6);
    return it;
  }

  Item dup() => Item.fromJson(toJson())..id = newId();
}

class AspectOpt {
  final String id, label;
  final double? ratio;
  const AspectOpt(this.id, this.label, this.ratio);
}

const kAspects = [
  AspectOpt('orig', 'Original', null),
  AspectOpt('16:9', '16:9', 16 / 9),
  AspectOpt('9:16', '9:16', 9 / 16),
  AspectOpt('1:1', '1:1', 1),
  AspectOpt('4:5', '4:5', 4 / 5),
  AspectOpt('4:3', '4:3', 4 / 3),
  AspectOpt('3:4', '3:4', 3 / 4),
  AspectOpt('21:9', '21:9', 21 / 9),
];

class Project {
  String id;
  String name;
  String aspect = 'orig';
  int updated;
  List<Item> items;

  Project(this.id, this.name, this.updated, this.items);

  List<Item> get main => items.where((e) => e.isMain).toList();
  int get totalMs => items.where((e) => e.isMain).fold(0, (a, e) => a + e.durMs);

  Item? byId(String? id) {
    if (id == null) return null;
    for (final e in items) {
      if (e.id == id) return e;
    }
    return null;
  }

  int startOf(Item it) {
    if (it.isMain) {
      var s = 0;
      for (final e in items) {
        if (e.id == it.id) return s;
        if (e.isMain) s += e.durMs;
      }
      return s;
    }
    final l = byId(it.linkId);
    if (l != null) return startOf(l) + it.startMs;
    return it.startMs;
  }

  int endOf(Item it) => startOf(it) + it.durMs;

  Item? mainAt(int t) {
    var s = 0;
    Item? last;
    for (final e in items) {
      if (!e.isMain) continue;
      last = e;
      if (t < s + e.durMs) return e;
      s += e.durMs;
    }
    return last;
  }

  String? get thumbAssetId {
    for (final e in items) {
      if (e.isMain && e.assetId.isNotEmpty) return e.assetId;
    }
    return null;
  }

  Size canvas({int short = 1080}) {
    double r = 16 / 9;
    final opt = kAspects.firstWhere((a) => a.id == aspect,
        orElse: () => kAspects.first);
    if (opt.ratio != null) {
      r = opt.ratio!;
    } else {
      final m = main;
      if (m.isNotEmpty && m.first.w > 0 && m.first.h > 0) {
        final f = m.first;
        final sw = f.rot.isOdd ? f.h : f.w;
        final sh = f.rot.isOdd ? f.w : f.h;
        r = sw / sh;
      }
    }
    r = r.clamp(0.4, 2.5).toDouble();
    double w, h;
    if (r >= 1) {
      h = short.toDouble();
      w = (short * r / 2).round() * 2.0;
    } else {
      w = short.toDouble();
      h = (short / r / 2).round() * 2.0;
    }
    return Size(math.min(w, (short * 7 / 3 / 2).floorToDouble() * 2), h);
  }

  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'aspect': aspect, 'updated': updated,
        'items': items.map((e) => e.toJson()).toList(),
      };

  factory Project.fromJson(Map<String, dynamic> j) {
    final p = Project(
        j['id'] as String,
        (j['name'] as String?) ?? 'Project',
        _i(j['updated'], 0),
        ((j['items'] as List?) ?? [])
            .map((e) => Item.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList());
    p.aspect = (j['aspect'] as String?) ?? 'orig';
    return p;
  }

  String snapshot() => jsonEncode(toJson());
}
