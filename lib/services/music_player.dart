import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:video_player/video_player.dart';

/// "62:32" style time (minutes are not capped at 59).
String mmss(int ms) {
  final s = ms < 0 ? 0 : ms ~/ 1000;
  return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
}

String stripExt(String n) => n.replaceFirst(RegExp(r'\.[A-Za-z0-9]{2,5}$'), '');

class MusicTrack {
  final String key, title;
  final int durMs; // 0 = unknown until the file is opened
  final AssetEntity? asset; // null for tracks imported from Files
  String path;
  MusicTrack({required this.key, required this.title, this.durMs = 0, this.asset, this.path = ''});
}

/// One small audio player for the music panel (preview + "add to timeline").
/// The song list itself comes from MediaStore through photo_manager (native
/// Android indexer, paged, so it stays fast with thousands of songs).
class MusicPlayer {
  MusicTrack? _track;
  MusicTrack? get track => _track;
  VideoPlayerController? _c;
  int _gen = 0;
  bool _atEnd = false;

  final ValueNotifier<MusicTrack?> current = ValueNotifier(null);
  final ValueNotifier<int> posMs = ValueNotifier(0);
  final ValueNotifier<int> dur = ValueNotifier(0);
  final ValueNotifier<bool> playing = ValueNotifier(false);
  final ValueNotifier<bool> loading = ValueNotifier(false);
  final ValueNotifier<String?> cover = ValueNotifier(null);

  /// songs the person brought in from the Files app
  final List<MusicTrack> imports = [];
  bool _importsLoaded = false;
  static final Set<String> _noCover = {};

  // ---- playback -------------------------------------------------------------
  Future<void> _release() async {
    final c = _c;
    _c = null;
    if (c != null) {
      c.removeListener(_tick);
      try {
        await c.pause();
      } catch (_) {}
      await c.dispose();
    }
    playing.value = false;
  }

  /// Opens [t] and starts playing. Returns an error message or null.
  Future<String?> select(MusicTrack t) async {
    final gen = ++_gen;
    await _release();
    _track = t;
    current.value = t;
    posMs.value = 0;
    dur.value = t.durMs;
    cover.value = null;
    loading.value = true;
    _atEnd = false;
    try {
      var p = t.path;
      if (p.isEmpty && t.asset != null) p = (await t.asset!.originFile)?.path ?? '';
      if (gen != _gen) return null;
      if (p.isEmpty || !File(p).existsSync()) {
        loading.value = false;
        return 'Could not open this file';
      }
      t.path = p;
      final c = VideoPlayerController.file(File(p),
          videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
      await c.initialize();
      if (gen != _gen) {
        await c.dispose();
        return null;
      }
      _c = c;
      dur.value = c.value.duration.inMilliseconds;
      c.addListener(_tick);
      loading.value = false;
      await c.play();
      unawaited(_loadCover(t, gen));
      return null;
    } catch (_) {
      if (gen == _gen) loading.value = false;
      return 'This audio file cannot be played';
    }
  }

  void _tick() {
    final c = _c;
    if (c == null) return;
    final v = c.value;
    final d = dur.value;
    var p = v.position.inMilliseconds;
    var pl = v.isPlaying;
    if (d > 0 && p >= d - 40 && pl) {
      // reached the end: switch off by itself
      c.pause();
      pl = false;
      _atEnd = true;
      p = d;
    }
    if (d > 0 && p > d) p = d;
    if (p < 0) p = 0;
    if (p != posMs.value) posMs.value = p;
    if (pl != playing.value) playing.value = pl;
  }

  Future<void> toggle() async {
    final c = _c;
    if (c == null) return;
    if (c.value.isPlaying) {
      await c.pause();
      playing.value = false;
      return;
    }
    if (_atEnd || (dur.value > 0 && c.value.position.inMilliseconds >= dur.value - 60)) {
      await c.seekTo(Duration.zero);
      posMs.value = 0;
      _atEnd = false;
    }
    await c.play();
  }

  Future<void> seekFrac(double f) async {
    final c = _c;
    if (c == null || dur.value <= 0) return;
    final ms = (f.clamp(0.0, 1.0) * dur.value).round();
    posMs.value = ms;
    _atEnd = false;
    await c.seekTo(Duration(milliseconds: ms));
  }

  void pause() {
    final c = _c;
    if (c != null && c.value.isPlaying) {
      c.pause();
      playing.value = false;
    }
  }

  // ---- cover art (embedded in the file; offline, cached) ----------------------
  Future<void> _loadCover(MusicTrack t, int gen) async {
    final p = await extractCover(t.path, t.key);
    if (gen == _gen) cover.value = p;
  }

  static Future<String?> extractCover(String path, String key) async {
    if (_noCover.contains(key)) return null;
    try {
      final base = await getApplicationDocumentsDirectory();
      final dir = Directory('${base.path}/music_covers');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final out = '${dir.path}/${key.hashCode.toUnsigned(32).toRadixString(36)}.png';
      final f = File(out);
      if (f.existsSync() && f.lengthSync() > 0) return out;
      final done = Completer<bool>();
      await FFmpegKit.executeWithArgumentsAsync(
          ['-y', '-i', path, '-an', '-map', '0:v:0', '-frames:v', '1', '-vf', 'scale=320:-2', out],
          (s) async {
        final rc = await s.getReturnCode();
        if (!done.isCompleted) done.complete(ReturnCode.isSuccess(rc));
      });
      final ok = await done.future && f.existsSync() && f.lengthSync() > 0;
      if (!ok) {
        _noCover.add(key); // song has no picture: show the music icon instead
        try {
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
        return null;
      }
      return out;
    } catch (_) {
      return null;
    }
  }

  // ---- songs brought in from the Files app ------------------------------------
  Future<File> _importsFile() async {
    final base = await getApplicationDocumentsDirectory();
    return File('${base.path}/music_imports.json');
  }

  Future<void> loadImports() async {
    if (_importsLoaded) return;
    _importsLoaded = true;
    try {
      final f = await _importsFile();
      if (!f.existsSync()) return;
      final list = jsonDecode(await f.readAsString()) as List;
      for (final e in list) {
        final m = Map<String, dynamic>.from(e as Map);
        final p = (m['path'] as String?) ?? '';
        if (p.isEmpty || !File(p).existsSync()) continue;
        imports.add(MusicTrack(key: 'f:$p', title: (m['title'] as String?) ?? 'Audio', path: p));
      }
    } catch (_) {}
  }

  /// Opens the phone's Files picker and copies the chosen song into the app.
  /// Returns an error message or null (also null when cancelled).
  Future<String?> importFromFiles() async {
    try {
      // works with both file_picker result shapes (list or object with .files)
      final dynamic r = await FilePicker.platform.pickFiles(type: FileType.audio);
      final List files = r == null ? const [] : (r is List ? r : r.files as List);
      if (files.isEmpty) return null;
      final dynamic pf = files.first;
      final src = pf.path;
      if (src == null) return 'Could not read the file';
      final base = await getApplicationDocumentsDirectory();
      final dir = Directory('${base.path}/music_imports');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final safe = pf.name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      final dst = '${dir.path}/${DateTime.now().millisecondsSinceEpoch}_$safe';
      await File(src).copy(dst);
      final t = MusicTrack(key: 'f:$dst', title: stripExt(pf.name), path: dst);
      imports.insert(0, t);
      final f = await _importsFile();
      await f.writeAsString(
          jsonEncode([for (final e in imports) {'path': e.path, 'title': e.title}]),
          flush: true);
      return null;
    } catch (_) {
      return 'Could not import the file';
    }
  }

  void dispose() {
    _gen++;
    _release();
  }
}
