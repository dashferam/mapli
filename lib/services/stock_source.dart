import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

/// One footage clip from Pexels / Pixabay.
class StockClip {
  final String src, id, name, thumb, previewUrl, fileUrl;
  final int w, h, durMs;
  StockClip(this.src, this.id, this.name, this.thumb, this.previewUrl, this.fileUrl,
      this.w, this.h, this.durMs);
}

/// Each user pastes his own free API key (never shipped inside the app).
class StockKeys {
  static final Map<String, String> _k = {};
  static bool _loaded = false;

  static Future<File> _f() async =>
      File('${(await getApplicationDocumentsDirectory()).path}/stock_keys.json');

  static Future<void> load() async {
    if (_loaded) return;
    try {
      final f = await _f();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        j.forEach((k, v) => _k[k] = '$v');
      }
    } catch (_) {}
    _loaded = true;
  }

  static String get(String src) => _k[src] ?? '';

  static Future<void> set(String src, String key) async {
    _k[src] = key.trim();
    try {
      await (await _f()).writeAsString(jsonEncode(_k));
    } catch (_) {}
  }
}

class StockApi {
  static const hosts = {'pexels': 'api.pexels.com', 'pixabay': 'pixabay.com'};
  static const _t = Duration(seconds: 12);

  static Future<bool> reachable(String host) async {
    try {
      final r = await InternetAddress.lookup(host).timeout(const Duration(seconds: 4));
      if (r.isEmpty) return false;
      final s = await Socket.connect(host, 443, timeout: const Duration(seconds: 5));
      s.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<Map<String, dynamic>> _get(Uri u, {Map<String, String>? headers}) async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await c.getUrl(u).timeout(_t);
      headers?.forEach(req.headers.set);
      final res = await req.close().timeout(_t);
      final body = await res.transform(utf8.decoder).join().timeout(_t);
      if (res.statusCode == 401 || res.statusCode == 403 || res.statusCode == 400) {
        throw const HttpException('KEY');
      }
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      return jsonDecode(body) as Map<String, dynamic>;
    } finally {
      c.close(force: true);
    }
  }

  static int _i(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

  /// [src] = 'pexels' | 'pixabay'. Throws HttpException('KEY') for a bad key.
  static Future<List<StockClip>> search(String src, String q, int page) async {
    final key = StockKeys.get(src);
    if (key.isEmpty) throw const HttpException('KEY');
    final out = <StockClip>[];
    if (src == 'pexels') {
      final u = Uri.https('api.pexels.com', '/videos/search',
          {'query': q, 'per_page': '30', 'page': '$page'});
      final j = await _get(u, headers: {'Authorization': key});
      for (final v in (j['videos'] as List? ?? [])) {
        final m = v as Map<String, dynamic>;
        final files = ((m['video_files'] as List?) ?? [])
            .cast<Map<String, dynamic>>()
            .where((f) => (f['link'] as String?)?.isNotEmpty ?? false)
            .toList()
          ..sort((a, b) => _i(a['width']).compareTo(_i(b['width'])));
        if (files.isEmpty) continue;
        final prev = files.firstWhere((f) => _i(f['width']) >= 240, orElse: () => files.first);
        final big = files.lastWhere((f) => _i(f['width']) <= 1280, orElse: () => files.first);
        out.add(StockClip('pexels', '${m['id']}', 'Pexels ${m['id']}',
            (m['image'] as String?) ?? '', prev['link'] as String, big['link'] as String,
            _i(m['width']), _i(m['height']), _i(m['duration']) * 1000));
      }
    } else {
      final u = Uri.https('pixabay.com', '/api/videos/',
          {'key': key, 'q': q, 'per_page': '30', 'page': '$page', 'safesearch': 'true'});
      final j = await _get(u);
      for (final v in (j['hits'] as List? ?? [])) {
        final m = v as Map<String, dynamic>;
        final vids = (m['videos'] as Map<String, dynamic>?) ?? {};
        Map<String, dynamic>? pick(List<String> order) {
          for (final k in order) {
            final e = vids[k];
            if (e is Map<String, dynamic> && ((e['url'] as String?)?.isNotEmpty ?? false)) return e;
          }
          return null;
        }

        final big = pick(['medium', 'small', 'large', 'tiny']);
        final prev = pick(['tiny', 'small', 'medium']);
        if (big == null || prev == null) continue;
        var th = (prev['thumbnail'] as String?) ?? '';
        if (th.isEmpty && m['picture_id'] != null) {
          th = 'https://i.vimeocdn.com/video/${m['picture_id']}_295x166.jpg';
        }
        out.add(StockClip('pixabay', '${m['id']}', 'Pixabay ${m['id']}', th,
            prev['url'] as String, big['url'] as String, _i(big['width']), _i(big['height']),
            _i(m['duration']) * 1000));
      }
    }
    return out;
  }

  /// Saves the clip once; afterwards it is a normal local file (offline).
  static Future<String> download(StockClip c) async {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/stock');
    if (!await d.exists()) await d.create(recursive: true);
    final f = File('${d.path}/${c.src}_${c.id}.mp4');
    if (await f.exists() && await f.length() > 1000) return f.path;
    final tmp = File('${f.path}.part');
    final cl = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await cl.getUrl(Uri.parse(c.fileUrl)).timeout(_t);
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      final sink = tmp.openWrite();
      await res.pipe(sink);
      await tmp.rename(f.path);
    } finally {
      cl.close(force: true);
    }
    return f.path;
  }
}
