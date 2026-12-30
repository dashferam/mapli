import '../services/l10n.dart';
import 'package:flutter/material.dart';
import '../models/item.dart';
import '../services/editor_controller.dart';
import '../services/font_registry.dart';
import '../theme.dart';

/// Font picker: English / Persian / My fonts / All, favourites (stars) first.
/// Lists are lazy (ListView.builder with a fixed row height) so even a long
/// font list stays light.
class FontTab extends StatefulWidget {
  final EditorController ctl;
  final Item item;
  const FontTab({super.key, required this.ctl, required this.item});
  @override
  State<FontTab> createState() => _FontTabState();
}

class _FontTabState extends State<FontTab> {
  static const _names = ['English', 'فارسی', 'My fonts', 'All'];
  int sub = 0;
  bool ready = false;
  String? msg;

  @override
  void initState() {
    super.initState();
    FontRegistry.init().then((_) => FontRegistry.loadAllUser()).then((_) {
      if (mounted) setState(() => ready = true);
    });
  }

  List<FontEntry> _entries() {
    final all = FontRegistry.all();
    final Iterable<FontEntry> base;
    switch (sub) {
      case 0:
        base = all.where((e) => e.en && !e.user);
        break;
      case 1:
        base = all.where((e) => e.fa);
        break;
      case 2:
        base = all.where((e) => e.user);
        break;
      default:
        base = all;
    }
    final fav = base.where((e) => FontRegistry.isFav(e.family)).toList();
    final rest = base.where((e) => !FontRegistry.isFav(e.family)).toList();
    return [if (sub == 3) FontRegistry.defaultEntry, ...fav, ...rest];
  }

  Future<void> _add() async {
    final err = await FontRegistry.addUserFont();
    if (!mounted) return;
    setState(() => msg = err);
  }

  void _pick(FontEntry e) {
    widget.ctl.touch(() {
      widget.item.font = e.family;
      widget.item.fontPath = e.path;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Row(children: [
          for (var i = 0; i < _names.length; i++)
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() {
                  sub = i;
                  msg = null;
                }),
                child: Container(
                  height: 30,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: sub == i ? alpha(kCyan, .2) : Colors.white10,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: sub == i ? kCyan : Colors.transparent),
                  ),
                  child: Tx(_names[i],
                      style: TextStyle(
                          fontSize: 12, color: sub == i ? kCyan : Colors.white70)),
                ),
              ),
            ),
        ]),
      ),
      if (sub == 2)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 2),
          child: Row(children: [
            OutlinedButton.icon(
              onPressed: _add,
              icon: const Icon(Icons.add, size: 18, color: kYellow),
              label: const Tx('Add font', style: TextStyle(color: Colors.white)),
            ),
            const SizedBox(width: 10),
            Expanded(
                child: Tx(msg ?? '.ttf / .otf',
                    style: TextStyle(
                        fontSize: 12,
                        color: msg == null ? Colors.white38 : Colors.redAccent))),
          ]),
        ),
      Expanded(
        child: !ready
            ? const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))
            : ValueListenableBuilder<int>(
                valueListenable: FontRegistry.changed,
                builder: (_, __, ___) {
                  final list = _entries();
                  if (list.isEmpty) {
                    return const Center(
                        child: Tx('No fonts here yet',
                            style: TextStyle(color: Colors.white38)));
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemExtent: 58,
                    itemCount: list.length,
                    itemBuilder: (_, i) => _row(list[i]),
                  );
                },
              ),
      ),
    ]);
  }

  Widget _row(FontEntry e) {
    final sel = widget.item.font == e.family;
    final fav = FontRegistry.isFav(e.family);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _pick(e),
        child: Container(
          padding: const EdgeInsets.only(left: 14),
          decoration: BoxDecoration(
            color: sel ? alpha(kCyan, .12) : Colors.white10,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: sel ? kCyan : Colors.transparent, width: 1.5),
          ),
          child: Row(children: [
            Expanded(
              child: Tx(e.label,
                  key: ValueKey('${e.family}_${FontRegistry.loadedGen}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontFamily: e.family.isEmpty ? null : e.family,
                      fontSize: 22,
                      color: Colors.white)),
            ),
            if (e.family.isNotEmpty)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => FontRegistry.toggleFav(e.family),
                child: SizedBox(
                  width: 48,
                  height: 52,
                  child: Center(
                    // pre-rendered images: no blur / bloom work at runtime
                    child: Image.asset(
                        fav ? 'assets/images/star_on.png' : 'assets/images/star_off.png',
                        width: 34,
                        height: 34,
                        filterQuality: FilterQuality.medium),
                  ),
                ),
              )
            else
              const SizedBox(width: 12),
          ]),
        ),
      ),
    );
  }
}
