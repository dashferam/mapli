import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

/// One animation from the online library (LottieFiles) or from disk.
class LAnim {
  final String id, name, jsonUrl, imageUrl;
  String? localPath; // set once downloaded (works offline)
  LAnim(this.id, this.name, this.jsonUrl, this.imageUrl, {this.localPath});

  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'jsonUrl': jsonUrl, 'imageUrl': imageUrl,
        'localPath': localPath,
      };
  factory LAnim.fromJson(Map<String, dynamic> j) => LAnim(
        '${j['id']}',
        (j['name'] as String?) ?? 'Animation',
        (j['jsonUrl'] as String?) ?? '',
        (j['imageUrl'] as String?) ?? '',
        localPath: j['localPath'] as String?,
      );
}

class LPage {
  final List<LAnim> items;
  final String? next; // cursor for the next page (null = end)
  LPage(this.items, this.next);
}

/// Talks to LottieFiles' public GraphQL endpoint.
/// NOTE: written from the public schema (searchPublicAnimations /
/// featuredPublicAnimations) without being able to run it here.
/// If LottieFiles is blocked on a user's network, change [endpoint] to your
/// own mirror/proxy that returns the same JSON.
class LottieSource {
  static String endpoint = 'https://graphql.lottiefiles.com/2022-08';
  static const _timeout = Duration(seconds: 12);

  static Future<Directory> _dir() async {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/lottie');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// Quick reachability test: DNS + a tiny request to the endpoint host.
  static Future<bool> checkConnection() async {
    try {
      final host = Uri.parse(endpoint).host;
      final r = await InternetAddress.lookup(host).timeout(const Duration(seconds: 4));
      if (r.isEmpty || r.first.rawAddress.isEmpty) return false;
      final s = await Socket.connect(host, 443, timeout: const Duration(seconds: 5));
      s.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  static const _fields =
      'pageInfo{hasNextPage endCursor} edges{node{id name jsonUrl imageUrl}}';

  /// [query] empty -> featured animations, otherwise search.
  static Future<LPage> fetch({String query = '', String? after, int count = 30}) async {
    final q = query.trim();
    final gql = q.isEmpty
        ? 'query(\$first:Int,\$after:String){featuredPublicAnimations(first:\$first,after:\$after){$_fields}}'
        : 'query(\$first:Int,\$after:String,\$query:String!){searchPublicAnimations(query:\$query,first:\$first,after:\$after){$_fields}}';
    final vars = <String, dynamic>{'first': count, 'after': after};
    if (q.isNotEmpty) vars['query'] = q;

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.postUrl(Uri.parse(endpoint)).timeout(_timeout);
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({'query': gql, 'variables': vars}));
      final res = await req.close().timeout(_timeout);
      final body = await res.transform(utf8.decoder).join().timeout(_timeout);
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      final j = jsonDecode(body) as Map<String, dynamic>;
      if (j['errors'] != null) throw const HttpException('API error');
      final data = (j['data'] as Map<String, dynamic>);
      final conn = (data['featuredPublicAnimations'] ?? data['searchPublicAnimations'])
          as Map<String, dynamic>;
      final list = <LAnim>[];
      for (final e in (conn['edges'] as List)) {
        final n = (e as Map<String, dynamic>)['node'] as Map<String, dynamic>;
        final url = (n['jsonUrl'] as String?) ?? '';
        if (url.isEmpty) continue;
        list.add(LAnim('${n['id']}', (n['name'] as String?) ?? 'Animation', url,
            (n['imageUrl'] as String?) ?? ''));
      }
      final pi = conn['pageInfo'] as Map<String, dynamic>;
      final more = (pi['hasNextPage'] as bool?) ?? false;
      final page = LPage(list, more ? pi['endCursor'] as String? : null);
      if (after == null) await _saveFirstPage(q, list); // offline fallback
      return page;
    } finally {
      client.close(force: true);
    }
  }

  static String _key(String q) => q.isEmpty ? 'featured' : q.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_');

  static Future<void> _saveFirstPage(String q, List<LAnim> l) async {
    try {
      final f = File('${(await _dir()).path}/page_${_key(q)}.json');
      await f.writeAsString(jsonEncode(l.map((e) => e.toJson()).toList()));
    } catch (_) {}
  }

  /// Last first page that loaded OK (shown when offline).
  static Future<List<LAnim>> cachedPage(String q) async {
    try {
      final f = File('${(await _dir()).path}/page_${_key(q.trim())}.json');
      if (!await f.exists()) return [];
      return (jsonDecode(await f.readAsString()) as List)
          .map((e) => LAnim.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  // ---------------------------------------------------------- downloads
  static Future<File> _metaFile() async => File('${(await _dir()).path}/downloaded.json');

  static Future<List<LAnim>> downloaded() async {
    try {
      final f = await _metaFile();
      if (!await f.exists()) return [];
      final l = (jsonDecode(await f.readAsString()) as List)
          .map((e) => LAnim.fromJson(e as Map<String, dynamic>))
          .where((a) => a.localPath != null && File(a.localPath!).existsSync())
          .toList();
      return l;
    } catch (_) {
      return [];
    }
  }

  static bool isDownloaded(LAnim a, List<LAnim> dl) => dl.any((d) => d.id == a.id);

  /// Downloads the Lottie JSON once; afterwards it is used offline forever.
  static Future<LAnim> download(LAnim a) async {
    final dir = await _dir();
    final out = File('${dir.path}/${a.id}.json');
    if (!await out.exists()) {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
      try {
        final req = await client.getUrl(Uri.parse(a.jsonUrl)).timeout(_timeout);
        final res = await req.close().timeout(const Duration(seconds: 25));
        if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
        final body = await res.transform(utf8.decoder).join();
        jsonDecode(body); // make sure it really is JSON before saving
        await out.writeAsString(body);
      } finally {
        client.close(force: true);
      }
    }
    a.localPath = out.path;
    final all = await downloaded();
    all.removeWhere((d) => d.id == a.id);
    all.insert(0, a);
    await (await _metaFile()).writeAsString(jsonEncode(all.map((e) => e.toJson()).toList()));
    return a;
  }

  static Future<void> remove(LAnim a) async {
    try {
      if (a.localPath != null) await File(a.localPath!).delete();
    } catch (_) {}
    final all = await downloaded();
    all.removeWhere((d) => d.id == a.id);
    await (await _metaFile()).writeAsString(jsonEncode(all.map((e) => e.toJson()).toList()));
  }
}
