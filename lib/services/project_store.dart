import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../models/item.dart';

class ProjectStore {
  static Future<Directory> _dir() async {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/projects');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<List<Project>> list() async {
    final d = await _dir();
    final out = <Project>[];
    await for (final f in d.list()) {
      if (f is File && f.path.endsWith('.json')) {
        try {
          final j = jsonDecode(await f.readAsString());
          out.add(Project.fromJson(Map<String, dynamic>.from(j as Map)));
        } catch (_) {}
      }
    }
    out.sort((a, b) => b.updated.compareTo(a.updated));
    return out;
  }

  static Future<void> save(Project p) async {
    p.updated = DateTime.now().millisecondsSinceEpoch;
    final d = await _dir();
    final tmp = File('${d.path}/${p.id}.tmp');
    await tmp.writeAsString(p.snapshot(), flush: true);
    await tmp.rename('${d.path}/${p.id}.json');
  }

  static Future<void> delete(String id) async {
    final d = await _dir();
    final f = File('${d.path}/$id.json');
    if (await f.exists()) await f.delete();
  }
}
