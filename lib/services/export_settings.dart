import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:path_provider/path_provider.dart';

/// Export quality chosen with the gear button. Saved silently, used by every
/// export until changed. Default: 720P / 30 FPS.
class ExportSettings {
  // "P" = short side of the video (same rule CapCut uses for portrait/landscape).
  static const resShort = [400, 720, 1024, 1440, 2160];
  static const resLabels = ['400P', '720P', '1024P', '2K', '4K'];
  static const fpsList = [24, 30, 40, 60, 90, 120];
  static final fpsLabels = fpsList.map((e) => '${e}FPS').toList();

  static int resIdx = 1, fpsIdx = 1;
  static bool _loaded = false;

  static int get short => resShort[resIdx];
  static int get fps => fpsList[fpsIdx];
  static String get label => '${resLabels[resIdx]} · ${fps}FPS';

  static Future<File> _file() async {
    final d = await getApplicationDocumentsDirectory();
    return File('${d.path}/export_settings.json');
  }

  static Future<void> load() async {
    if (_loaded) return;
    try {
      final f = await _file();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        resIdx = ((j['res'] as num?) ?? 1).toInt().clamp(0, resShort.length - 1);
        fpsIdx = ((j['fps'] as num?) ?? 1).toInt().clamp(0, fpsList.length - 1);
      }
    } catch (_) {}
    _loaded = true;
  }

  /// Silent save (no messages).
  static Future<void> save() async {
    try {
      await (await _file()).writeAsString(jsonEncode({'res': resIdx, 'fps': fpsIdx}));
    } catch (_) {}
  }

  /// Rough size guess for the project length. CRF output size depends on the
  /// footage, so this is only an estimate (~, within about +-50%).
  static double estimateMb(int totalMs, double aspect) {
    final h = short.toDouble();
    final w = h * aspect; // aspect = long/short
    final px = w * h;
    final mbps = 8.0 * (px / (1920 * 1080)) * math.pow(fps / 30.0, 0.7);
    final sec = totalMs / 1000.0;
    return (mbps * sec / 8.0) + 0.024 * sec; // + audio 192 kbps
  }

  static String fmtMb(double mb) =>
      mb >= 1024 ? '${(mb / 1024).toStringAsFixed(1)} GB' : '${mb < 10 ? mb.toStringAsFixed(1) : mb.round()} MB';

  /// Very heavy combinations on a phone.
  static bool get heavy => short * fps >= 1440 * 60 && !(short <= 1440 && fps <= 60);
}
