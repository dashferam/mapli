import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import '../models/item.dart';
import 'engine.dart';
import 'freeze_service.dart';
import 'project_store.dart';

/// Holds the project being edited, selection, undo/redo and all edit operations.
int _cl(int v, int lo, int hi) => hi < lo ? lo : (v < lo ? lo : (v > hi ? hi : v));

class EditorController extends ChangeNotifier {
  final Project project;
  late final PlaybackEngine engine;
  String? selectedId;
  final List<String> _undo = [];
  final List<String> _redo = [];
  Timer? _saveTimer;

  EditorController(this.project) {
    engine = PlaybackEngine(project);
  }

  Item? get selected => project.byId(selectedId);
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  int get now => engine.time.value;

  void select(String? id) {
    selectedId = id;
    notifyListeners();
  }

  // ---- history -----------------------------------------------------------
  /// Call once before a series of [mutate] calls (e.g. slider drag start).
  void begin() {
    _undo.add(project.snapshot());
    if (_undo.length > 60) _undo.removeAt(0);
    _redo.clear();
  }

  void mutate(void Function() fn) {
    fn();
    _changed();
  }

  /// Light update (no player re-sync): colour / placement edits.
  void touch(void Function() fn) {
    fn();
    notifyListeners();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 700), save);
  }

  /// begin + mutate
  void commit(void Function() fn) {
    begin();
    mutate(fn);
  }

  void _changed() {
    engine.refresh();
    notifyListeners();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 700), save);
  }

  Future<void> save() async {
    _saveTimer?.cancel();
    if (project.items.isEmpty) return;
    await ProjectStore.save(project);
  }

  void _restore(String snap) {
    final p = Project.fromJson(jsonDecode(snap) as Map<String, dynamic>);
    project.items
      ..clear()
      ..addAll(p.items);
    project.aspect = p.aspect;
    if (project.byId(selectedId) == null) selectedId = null;
    _changed();
  }

  void undo() {
    if (_undo.isEmpty) return;
    _redo.add(project.snapshot());
    _restore(_undo.removeLast());
  }

  void redo() {
    if (_redo.isEmpty) return;
    _undo.add(project.snapshot());
    _restore(_redo.removeLast());
  }

  // ---- adding -------------------------------------------------------------
  void addMain(List<Item> items) {
    if (items.isEmpty) return;
    commit(() => project.items.addAll(items));
  }

  void addFloating(Item it) => commit(() => _placeFloating(it));

  /// Same as [addFloating] but records no history (used by editing sessions).
  void addFloatingQuiet(Item it) => mutate(() => _placeFloating(it));

  void _placeFloating(Item it) {
    final total = project.totalMs;
    it.startMs = math.min(engine.time.value, math.max(0, total - 500));
    final room = total - it.startMs;
    if (it.durMs > room && room > 300) it.outMs = it.inMs + room;
    project.items.add(it);
    selectedId = it.id;
  }

  // ---- editing sessions (text panel): many live edits = one undo step ----
  String? _sessSnap, _sessItems;
  bool _disposed = false;

  String _itemsSnap() => jsonEncode(project.items.map((e) => e.toJson()).toList());

  void openSession() {
    _sessSnap = project.snapshot();
    _sessItems = _itemsSnap();
  }

  void closeSession({bool discard = false}) {
    if (_disposed) return;
    final snap = _sessSnap;
    if (!discard && snap != null && _sessItems != _itemsSnap()) {
      _undo.add(snap);
      if (_undo.length > 60) _undo.removeAt(0);
      _redo.clear();
      notifyListeners();
    }
    _sessSnap = null;
    _sessItems = null;
  }

  /// Removes an item without recording history.
  void dropItem(Item it) {
    if (_disposed) return;
    mutate(() {
      project.items.removeWhere((e) => e.id == it.id);
      if (selectedId == it.id) selectedId = null;
    });
  }

  /// Rebuild the UI (e.g. after a font finished loading).
  void refreshUi() {
    if (!_disposed) notifyListeners();
  }

  // ---- edit tools ---------------------------------------------------------
  Item? _target() => selected ?? project.mainAt(engine.time.value);

  /// returns an error message or null
  String? split() {
    final it = _target();
    if (it == null) return 'Nothing to split';
    final s = project.startOf(it);
    final local = engine.time.value - s;
    if (local < 250 || it.durMs - local < 250) {
      return 'Move the playhead inside the selected clip';
    }
    commit(() => _splitAt(it, local));
    return null;
  }

  /// Cuts [it] at [local] ms. The second part is inserted right after [it]
  /// and returned. Must be called inside [commit].
  Item _splitAt(Item it, int local) {
    final b = it.dup();
    if (it.isMain) {
      b.inMs = it.inMs + local;
      it.outMs = it.inMs + local;
      // linked items that sit after the cut follow the second part
      for (final o in project.items) {
        if (o.linkId == it.id && o.startMs >= local) {
          o.linkId = b.id;
          o.startMs -= local;
        }
      }
    } else {
      b.inMs = it.inMs + local;
      b.startMs = it.startMs + local;
      it.outMs = it.inMs + local;
    }
    final i = project.items.indexOf(it);
    project.items.insert(i + 1, b);
    return b;
  }

  // ---- freeze frame -------------------------------------------------------
  static const freezeMs = 3000;
  bool freezing = false;

  /// Splits the main-track video under the playhead and puts a 3 s photo of
  /// that exact frame in between. The photo's length can be changed later
  /// with the trim handles. Returns an error message or null.
  Future<String?> freeze() async {
    if (freezing) return 'Freeze is already running';
    final it = _target();
    if (it == null) return 'Nothing to freeze';
    if (!it.isMain || it.kind != Kind.video) {
      return 'Put the playhead on a main-track video clip';
    }
    final local = engine.time.value - project.startOf(it);
    if (local < 250 || it.durMs - local < 250) {
      return 'Move the playhead inside the video clip';
    }
    freezing = true;
    final fid = newId();
    String? path;
    try {
      path = await FreezeService.extractFrame(it.path, it.inMs + local, fid);
    } finally {
      freezing = false;
    }
    if (path == null) return 'Could not extract the frame';
    // the project may have been edited while FFmpeg was running
    final stillOk = project.byId(it.id) != null &&
        it.isMain &&
        it.kind == Kind.video &&
        local >= 250 &&
        it.durMs - local >= 250;
    if (!stillOk) {
      FreezeService.deleteFrame(path);
      return 'The clip changed, try again';
    }
    final framePath = path;
    commit(() {
      final fz = it.dup()
        ..id = newId()
        ..kind = Kind.photo
        ..path = framePath
        ..assetId = ''
        ..name = 'Freeze'
        ..linkId = null
        ..startMs = 0
        ..srcDurMs = 0
        ..inMs = 0
        ..outMs = freezeMs
        ..animIn = 'none'
        ..animOut = 'none';
      final b = _splitAt(it, local);
      project.items.insert(project.items.indexOf(b), fz);
      selectedId = fz.id;
    });
    return null;
  }

  String? delete() {
    final it = selected;
    if (it == null) return 'Select a clip first';
    commit(() {
      project.items.removeWhere((e) => e.id == it.id || e.linkId == it.id);
      selectedId = null;
    });
    return null;
  }

  String? duplicate() {
    final it = selected;
    if (it == null) return 'Select a clip first';
    commit(() {
      final c = it.dup();
      final i = project.items.indexOf(it);
      if (!it.isMain) {
        c.startMs = it.startMs + it.durMs;
      }
      project.items.insert(i + 1, c);
      selectedId = c.id;
    });
    return null;
  }

  void replace(Item src, Item newMedia) {
    commit(() {
      final keep = src.durMs;
      src.kind = newMedia.kind;
      src.path = newMedia.path;
      src.assetId = newMedia.assetId;
      src.w = newMedia.w;
      src.h = newMedia.h;
      src.srcDurMs = newMedia.srcDurMs;
      src.name = '';
      src.inMs = 0;
      src.outMs = newMedia.kind == Kind.video
          ? math.min(keep, newMedia.srcDurMs)
          : keep;
      if (src.outMs < 300) src.outMs = newMedia.durMs;
    });
  }

  /// Link: the selected floating/audio item follows the main clip under it.
  /// If a main clip is selected, every item starting inside it is linked.
  String? toggleLink() {
    final it = selected;
    if (it == null) return 'Select a clip first';
    commit(() {
      if (it.isMain) {
        final s = project.startOf(it), e = s + it.durMs;
        for (final o in project.items) {
          if (o.isMain || o.linkId != null) continue;
          if (o.startMs >= s && o.startMs < e) {
            o.linkId = it.id;
            o.startMs -= s;
          }
        }
      } else if (it.linkId != null) {
        it.startMs = project.startOf(it);
        it.linkId = null;
      } else {
        final m = project.mainAt(it.startMs);
        if (m != null) {
          it.startMs = math.max(0, it.startMs - project.startOf(m));
          it.linkId = m.id;
        }
      }
    });
    return null;
  }

  // ---- trimming / moving (used by timeline handles) ----------------------
  void trimLeft(Item it, int dms) {
    if (!it.isPlayable) {
      // duration based items
      final d = _cl(it.durMs - dms, 500, 120000);
      final real = it.durMs - d;
      it.outMs = it.inMs + d;
      if (!it.isMain) it.startMs = math.max(0, it.startMs + real);
    } else {
      final nIn = _cl(it.inMs + dms, 0, it.outMs - 300);
      final real = nIn - it.inMs;
      it.inMs = nIn;
      if (!it.isMain) it.startMs = math.max(0, it.startMs + real);
    }
    _changed();
  }

  void trimRight(Item it, int dms) {
    if (!it.isPlayable) {
      it.outMs = it.inMs + _cl(it.durMs + dms, 500, 120000);
    } else {
      it.outMs = _cl(it.outMs + dms, it.inMs + 300, it.srcDurMs);
    }
    _changed();
  }

  void moveBy(Item it, int dms) {
    if (it.isMain) return;
    it.startMs = math.max(0, it.startMs + dms);
    _changed();
  }

  /// Moves a floating item so it starts at [absMs] on the timeline (used by
  /// the snapping drag).
  void moveToAbs(Item it, int absMs) {
    if (it.isMain) return;
    final l = project.byId(it.linkId);
    final base = l == null ? 0 : project.startOf(l);
    final ns = math.max(0, absMs - base);
    if (ns == it.startMs) return;
    it.startMs = ns;
    _changed();
  }

  @override
  void dispose() {
    _disposed = true;
    _saveTimer?.cancel();
    engine.dispose();
    super.dispose();
  }
}
