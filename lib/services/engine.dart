import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';
import '../models/item.dart';

/// Timeline playback. A single clock (Stopwatch) drives the playhead; video
/// controllers are created lazily for the items that are active at the
/// playhead (main clip, overlay videos, audio tracks) and the next main clip
/// is pre-loaded so clips play back to back.
class PlaybackEngine extends ChangeNotifier {
  Project project;
  PlaybackEngine(this.project);

  final ValueNotifier<int> time = ValueNotifier(0);
  final Map<String, VideoPlayerController> ctrls = {};
  final Set<String> _started = {};
  bool playing = false;
  bool _disposed = false;
  Timer? _timer;
  final Stopwatch _sw = Stopwatch();
  int _base = 0;
  int _lastSeekAt = 0;

  VideoPlayerController? ctrlOf(String id) {
    final c = ctrls[id];
    return (c != null && c.value.isInitialized) ? c : null;
  }

  int get total => project.totalMs;

  Future<void> play() async {
    if (total == 0) return;
    if (time.value >= total - 20) time.value = 0;
    playing = true;
    _base = time.value;
    _sw
      ..reset()
      ..start();
    _started.clear();
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 33), (_) => _tick());
    _sync();
    notifyListeners();
  }

  void pause() {
    playing = false;
    _timer?.cancel();
    _sw.stop();
    for (final c in ctrls.values) {
      if (c.value.isInitialized && c.value.isPlaying) c.pause();
    }
    _started.clear();
    notifyListeners();
  }

  void toggle() => playing ? pause() : play();

  void _tick() {
    var t = _base + _sw.elapsedMilliseconds;
    if (t >= total) {
      time.value = total;
      pause();
      return;
    }
    time.value = t;
    _sync();
  }

  void seek(int ms) {
    final t = ms.clamp(0, total).toInt();
    time.value = t;
    if (playing) {
      _base = t;
      _sw
        ..reset()
        ..start();
      _started.clear();
    }
    _sync(scrub: true);
    notifyListeners();
  }

  /// Call after the project was edited.
  void refresh() {
    if (time.value > total) time.value = total;
    _started.clear();
    if (playing) {
      _base = time.value;
      _sw
        ..reset()
        ..start();
    }
    _sync(scrub: true, force: true);
    notifyListeners();
  }

  bool _activeAt(Item it, int t) {
    final s = project.startOf(it);
    return t >= s && t < s + it.durMs;
  }

  void _sync({bool scrub = false, bool force = false}) {
    final t = time.value;
    final need = <String>{};
    final preload = <String>{};
    final main = project.mainAt(t);
    for (final it in project.items) {
      if (!it.isPlayable) continue;
      if (it.isMain) {
        if (main != null && it.id == main.id) need.add(it.id);
        final end = project.endOf(it);
        if (t < end && end - t < 1500) {
          // pre-load the following main clip
          final ms = project.main;
          final i = ms.indexWhere((e) => e.id == it.id);
          if (i >= 0 && i + 1 < ms.length && ms[i + 1].isPlayable) {
            preload.add(ms[i + 1].id);
          }
        }
      } else if (_activeAt(it, t)) {
        need.add(it.id);
      }
    }
    // drop controllers that are no longer needed
    for (final id in ctrls.keys.toList()) {
      if (!need.contains(id) && !preload.contains(id)) _drop(id);
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final id in {...need, ...preload}) {
      final it = project.byId(id);
      if (it == null) continue;
      final c = ctrls[id];
      if (c == null) {
        _create(it);
        continue;
      }
      if (!c.value.isInitialized) continue;
      c.setVolume(it.isMain || it.kind == Kind.audio ? it.volume : 0);
      if (!need.contains(id)) {
        if (!_started.contains('pre$id')) {
          _started.add('pre$id');
          c.seekTo(Duration(milliseconds: it.inMs));
        }
        continue;
      }
      _started.remove('pre$id');
      final target = it.inMs + (t - project.startOf(it));
      if (playing) {
        if (!_started.contains(id)) {
          _started.add(id);
          c.seekTo(Duration(milliseconds: target)).then((_) {
            if (playing && !_disposed) c.play();
          });
        }
      } else if (scrub && (force || now - _lastSeekAt > 70)) {
        if (it.kind != Kind.audio) {
          c.seekTo(Duration(milliseconds: target));
          _lastSeekAt = now;
        }
      }
    }
  }

  Future<void> _create(Item it) async {
    if (!File(it.path).existsSync()) return;
    final c = VideoPlayerController.file(File(it.path),
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
    ctrls[it.id] = c;
    try {
      await c.initialize();
      await c.setLooping(false);
    } catch (_) {
      if (ctrls[it.id] == c) ctrls.remove(it.id);
      try {
        c.dispose();
      } catch (_) {}
      return;
    }
    if (_disposed || ctrls[it.id] != c) {
      try {
        c.dispose();
      } catch (_) {}
      return;
    }
    notifyListeners();
    _sync(scrub: true, force: true);
  }

  void _drop(String id) {
    _started.remove(id);
    _started.remove('pre$id');
    final c = ctrls.remove(id);
    if (c != null) {
      try {
        c.dispose();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    for (final c in ctrls.values) {
      try {
        c.dispose();
      } catch (_) {}
    }
    ctrls.clear();
    time.dispose();
    super.dispose();
  }
}
