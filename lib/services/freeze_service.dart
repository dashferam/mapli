import 'dart:async';
import 'dart:io';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:path_provider/path_provider.dart';

/// Extracts a single video frame to a PNG in the app's private folder
/// (fully offline, FFmpeg only).
class FreezeService {
  static Future<Directory> _dir() async {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/freeze_frames');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  static Future<bool> _grab(String video, int atMs, String out) async {
    final c = Completer<bool>();
    final secs = (atMs / 1000).toStringAsFixed(3);
    await FFmpegKit.executeWithArgumentsAsync(
        ['-y', '-ss', secs, '-i', video, '-an', '-frames:v', '1', out],
        (session) async {
      final rc = await session.getReturnCode();
      if (!c.isCompleted) c.complete(ReturnCode.isSuccess(rc));
    });
    final ok = await c.future;
    if (!ok) return false;
    final f = File(out);
    return f.existsSync() && f.lengthSync() > 0;
  }

  /// Returns the PNG path, or null if the frame could not be extracted.
  static Future<String?> extractFrame(String videoPath, int atMs, String id) async {
    try {
      if (!File(videoPath).existsSync()) return null;
      final out = '${(await _dir()).path}/$id.png';
      if (await _grab(videoPath, atMs, out)) return out;
      // container durations are sometimes rounded: retry a little earlier
      if (atMs > 200 && await _grab(videoPath, atMs - 150, out)) return out;
      return null;
    } catch (_) {
      return null;
    }
  }

  static void deleteFrame(String path) {
    try {
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }
}
