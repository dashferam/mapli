import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import '../models/item.dart';

class FontEntry {
  final String family; // Flutter font family ('' = app default)
  final String label; // shown in the list, drawn in the font itself
  final bool fa, en, user;
  final String path; // user fonts only
  const FontEntry(this.family, this.label,
      {this.fa = false, this.en = false, this.user = false, this.path = ''});
}

/// Bundled fonts (assets/fonts/, registered in pubspec.yaml), the fonts the
/// person added from the phone, and the starred favourites.
class FontRegistry {
  static const defaultEntry = FontEntry('', 'Default');

  static const builtIn = <FontEntry>[
    FontEntry('fa_baran', 'باران', fa: true),
    FontEntry('fa_hamed', 'حامد', fa: true),
    FontEntry('fa_arab_style', 'عرب استایل', fa: true),
    FontEntry('fa_farnaz', 'فارناز', fa: true),
    FontEntry('fa_fantezi', 'فانتزی', fa: true),
    FontEntry('fa_plasma', 'پلاسما', fa: true),
    FontEntry('fa_kolak', 'کولاک', fa: true, en: true),
    FontEntry('en_base9', 'Base9', en: true),
    FontEntry('en_base9sc', 'Base9 SC', en: true),
    FontEntry('en_base9sc_i', 'Base9 SC Italic', en: true),
    FontEntry('en_helvetica_ext', 'Helvetica Extended', en: true),
    FontEntry('en_hoefler', 'Hoefler Text', en: true),
    FontEntry('en_klavika', 'Klavika Caps', en: true),
    FontEntry('en_minecraft', 'Minecraft', en: true),
    FontEntry('en_qlm', 'QLM', en: true),
  ];

  static final List<FontEntry> user = [];
  static final Set<String> favs = {};
  static final Set<String> _loaded = {};

  /// bumped when favourites / user fonts change
  static final ValueNotifier<int> changed = ValueNotifier(0);

  /// bumped every time a font file is loaded at runtime. Text widgets use it
  /// in their key so they re-layout with the real glyphs.
  static int loadedGen = 0;

  static bool _inited = false;

  static List<FontEntry> all() => [...builtIn, ...user];
  static bool isFav(String family) => favs.contains(family);

  // ---- persistence --------------------------------------------------------
  static Future<File> _prefsFile() async {
    final base = await getApplicationDocumentsDirectory();
    return File('${base.path}/font_prefs.json');
  }

  static Future<Directory> _userDir() async {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/user_fonts');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  static Future<void> init() async {
    if (_inited) return;
    _inited = true;
    try {
      final f = await _prefsFile();
      if (!f.existsSync()) return;
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      favs
        ..clear()
        ..addAll(((j['favs'] as List?) ?? []).map((e) => e.toString()));
      user.clear();
      for (final e in ((j['user'] as List?) ?? [])) {
        final m = Map<String, dynamic>.from(e as Map);
        final path = (m['path'] as String?) ?? '';
        final family = (m['family'] as String?) ?? '';
        if (family.isEmpty || !File(path).existsSync()) continue;
        user.add(FontEntry(family, (m['label'] as String?) ?? family,
            user: true, path: path));
      }
      changed.value++;
    } catch (_) {}
  }

  static Future<void> _save() async {
    try {
      final f = await _prefsFile();
      await f.writeAsString(
          jsonEncode({
            'favs': favs.toList(),
            'user': [
              for (final e in user)
                {'family': e.family, 'label': e.label, 'path': e.path}
            ],
          }),
          flush: true);
    } catch (_) {}
  }

  static Future<void> toggleFav(String family) async {
    if (family.isEmpty) return;
    if (!favs.remove(family)) favs.add(family);
    changed.value++;
    await _save();
  }

  // ---- loading user fonts ---------------------------------------------------
  static Future<bool> _load(String family, String path) async {
    try {
      final bytes = await File(path).readAsBytes();
      final loader = FontLoader(family)
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
      _loaded.add(family);
      loadedGen++;
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Loads a user font once. Never throws; a missing file just means the text
  /// falls back to the default font.
  static Future<void> ensureLoaded(String family, String path) async {
    if (family.isEmpty || path.isEmpty || _loaded.contains(family)) return;
    if (!File(path).existsSync()) return;
    await _load(family, path);
  }

  static Future<void> loadAllUser() async {
    for (final e in user) {
      await ensureLoaded(e.family, e.path);
    }
  }

  /// Loads the user fonts that [items] refer to (when a project is opened).
  static Future<void> preload(Iterable<Item> items) async {
    for (final it in items) {
      if (it.fontPath.isNotEmpty) await ensureLoaded(it.font, it.fontPath);
    }
  }

  // ---- Add font -------------------------------------------------------------
  /// Lets the person pick a .ttf/.otf, copies it into the app folder and loads
  /// it. Returns an error message or null (also null when cancelled).
  static Future<String?> addUserFont() async {
    try {
      // works with both file_picker result shapes (list or object with .files)
      final dynamic r = await FilePicker.platform.pickFiles(type: FileType.any);
      final List files = r == null ? const [] : (r is List ? r : r.files as List);
      if (files.isEmpty) return null;
      final dynamic pf = files.first;
      final src = pf.path;
      if (src == null) return 'Could not read the file';
      final dot = pf.name.lastIndexOf('.');
      final ext = dot < 0 ? '' : pf.name.substring(dot + 1).toLowerCase();
      if (ext != 'ttf' && ext != 'otf') return 'Choose a .ttf or .otf font file';
      final label = pf.name.substring(0, dot);
      var slug = label.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
      if (slug.isEmpty || slug == '_') slug = 'font';
      final family = 'u_${slug}_${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
      final dst = '${(await _userDir()).path}/$family.$ext';
      await File(src).copy(dst);
      if (!await _load(family, dst)) {
        try {
          File(dst).deleteSync();
        } catch (_) {}
        return 'This font file could not be loaded';
      }
      user.add(FontEntry(family, label, user: true, path: dst));
      changed.value++;
      await _save();
      return null;
    } catch (_) {
      return 'Could not add the font';
    }
  }
}
