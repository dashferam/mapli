import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:google_mlkit_translation/google_mlkit_translation.dart';
import 'package:path_provider/path_provider.dart';
import 'fa.dart';

/// App settings and UI language.
class L {
  static final rev = ValueNotifier(0);
  static String lang = 'en'; // en | fa | auto
  static bool vpinch = false;
  static Map<String, String> _map = {};

  static String tr(String s) => _map[s] ?? s;

  static Future<File> _file(String n) async =>
      File('${(await getApplicationDocumentsDirectory()).path}/$n');

  static Future<void> init() async {
    try {
      final j = jsonDecode(await (await _file('settings.json')).readAsString());
      vpinch = j['vpinch'] == true;
      lang = j['lang'] as String? ?? 'en';
    } catch (_) {}
    apply(); // not awaited: never delays startup
  }

  static Future<void> save() async => (await _file('settings.json'))
      .writeAsString(jsonEncode({'lang': lang, 'vpinch': vpinch}));

  /// Returns false if the language pack could not be downloaded.
  static Future<bool> apply() async {
    final want = lang;
    final code = want == 'auto' ? PlatformDispatcher.instance.locale.languageCode : want;
    var map = <String, String>{};
    var ok = true;
    if (code == 'fa') {
      map = faStrings;
    } else if (code != 'en') {
      try {
        final cache = await _file('l10n_$code.json');
        if (await cache.exists()) {
          map = Map<String, String>.from(jsonDecode(await cache.readAsString()));
        }
        final missing = faStrings.keys.where((k) => !map.containsKey(k)).toList();
        final to = TranslateLanguage.values.where((l) => l.bcpCode == code);
        if (missing.isNotEmpty && to.isNotEmpty) {
          final models = OnDeviceTranslatorModelManager();
          await models.downloadModel(to.first.bcpCode, isWifiRequired: false);
          final t = OnDeviceTranslator(sourceLanguage: TranslateLanguage.english, targetLanguage: to.first);
          try {
            for (final k in missing) {
              map[k] = await t.translateText(k);
            }
          } finally {
            t.close();
          }
          await cache.writeAsString(jsonEncode(map));
        }
      } catch (_) {
        ok = false;
      }
    }
    if (want == lang) {
      _map = map;
      rev.value++;
    }
    return ok;
  }
}

/// Translated Text; const-friendly and rebuilds when the language changes.
class Tx extends StatelessWidget {
  final String s;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextDirection? textDirection;
  final bool? softWrap;
  const Tx(this.s, {super.key, this.style, this.textAlign, this.maxLines, this.overflow, this.textDirection, this.softWrap});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
      valueListenable: L.rev,
      builder: (_, __, ___) => Text(L.tr(s),
          style: style, textAlign: textAlign, maxLines: maxLines, overflow: overflow, textDirection: textDirection, softWrap: softWrap));
}
