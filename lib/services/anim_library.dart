import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

const _envApi = String.fromEnvironment('ANIM_API');
// An empty repo variable falls back to the catalog stored in this repository.
const kAnimApi = _envApi == ''
    ? 'https://raw.githubusercontent.com/dashferam/mapli/main/backend/catalog.json'
    : _envApi;
const kAnimEngine = 1;
const kAnimCats = ['All', 'Trading', 'Glitch', 'Light', 'Basic', '3D', 'Vibration', 'Mask'];
const _limits = {'fade': 1.0, 'zoom': 1.0, 'x': 1.0, 'y': 1.0, 'rot': 3.15, 'shake': .1, 'flash': .8};

class Anim {
  final Map<String, dynamic> m;
  Anim(this.m);
  String get id => m['id'] as String;
  String get name => m['name'] as String;
  String get cat => m['category'] as String;
  String get type => m['type'] as String; // in | out | combo
  double p(String k) => (((m['params']?[k] ?? 0) as num).toDouble()).clamp(-_limits[k]!, _limits[k]!);
  double get dur => ((m['params']?['dur'] ?? 500) as num).clamp(100, 2000) / 1000;
}

class AnimLibrary {
  static final downloaded = <String, Anim>{};
  static final _busy = <String>{};

  static Anim? find(String id) {
    if (id == 'fade') return Anim({'id': id, 'params': {'fade': 1}});
    if (id == 'zoom') return Anim({'id': id, 'params': {'zoom': .3}});
    return downloaded[id];
  }

  static Future<Directory> _dir() async =>
      Directory('${(await getApplicationDocumentsDirectory()).path}/anims').create(recursive: true);

  static Future<void> init() async {
    await for (final f in (await _dir()).list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      try {
        final a = Anim(jsonDecode(await f.readAsString()));
        downloaded[a.id] = a;
      } catch (_) {}
    }
  }

  static Future<HttpClientResponse> _get(HttpClient c, Uri u) async {
    final r = await (await c.getUrl(u)).close().timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw HttpException('Server error ${r.statusCode}');
    return r;
  }

  static Future<List<Map<String, dynamic>>> catalog() async {
    if (kAnimApi.isEmpty) throw const HttpException('Animation server is not configured');
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final body = await (await _get(c, Uri.parse(kAnimApi))).transform(utf8.decoder).join();
      return [
        for (final e in jsonDecode(body)['animations'] as List)
          if (e is Map<String, dynamic> &&
              RegExp(r'^[a-z0-9_]+$').hasMatch('${e['id']}') &&
              kAnimCats.contains(e['category']) &&
              ['in', 'out', 'combo'].contains(e['type']))
            e
      ];
    } finally {
      c.close();
    }
  }

  static Future<Anim?> download(Map<String, dynamic> e, void Function(double) progress) async {
    final id = e['id'] as String;
    if (!_busy.add(id)) return null;
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      if ((e['engine'] ?? 1) > kAnimEngine) throw const FormatException('Please update the app for this animation');
      final size = e['size'] as int;
      if (size > 65536) throw const FormatException('Invalid package');
      final r = await _get(c, Uri.parse(kAnimApi).resolve(e['url'] as String));
      final bytes = <int>[];
      await for (final part in r.timeout(const Duration(seconds: 15))) {
        bytes.addAll(part);
        if (bytes.length > size) break;
        progress(bytes.length / size);
      }
      if (bytes.length != size || sha256.convert(bytes).toString() != e['sha256']) {
        throw const FormatException('Download is corrupted or incomplete');
      }
      final a = Anim({...e, 'params': jsonDecode(utf8.decode(bytes))});
      a.dur;
      for (final k in _limits.keys) {
        a.p(k);
      }
      final path = '${(await _dir()).path}/$id.json';
      await File('$path.tmp').writeAsString(jsonEncode(a.m), flush: true);
      await File('$path.tmp').rename(path);
      return downloaded[id] = a;
    } finally {
      _busy.remove(id);
      c.close();
    }
  }
}

/// Preview transform; export_service builds the same curves for FFmpeg.
Widget animWrap(String inId, String outId, int ms, int durMs, Widget child) {
  double op = 1, zoom = 1, x = 0, y = 0, rot = 0, flash = 0;
  void add(Anim? a, double left) {
    if (a == null) return;
    final k = (1 - left / (a.dur * 1000)).clamp(0.0, 1.0);
    op *= 1 - a.p('fade') * k;
    zoom += a.p('zoom') * k;
    x += a.p('x') * k + a.p('shake') * k * math.sin(ms / 1000 * 50);
    y += a.p('y') * k;
    rot += a.p('rot') * k;
    flash += a.p('flash') * k;
  }

  add(AnimLibrary.find(inId), ms.toDouble());
  add(AnimLibrary.find(outId), (durMs - ms).toDouble());
  if (flash != 0) {
    final f = flash * 255;
    child = ColorFiltered(colorFilter: ColorFilter.matrix([1, 0, 0, 0, f, 0, 1, 0, 0, f, 0, 0, 1, 0, f, 0, 0, 0, 1, 0]), child: child);
  }
  if (zoom != 1) child = Transform.scale(scale: zoom, child: child);
  if (rot != 0) child = Transform.rotate(angle: rot, child: child);
  if (x != 0 || y != 0) child = FractionalTranslation(translation: Offset(x, y), child: child);
  return op < 1 ? Opacity(opacity: op.clamp(0.0, 1.0), child: child) : child;
}
