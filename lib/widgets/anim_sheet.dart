import '../services/l10n.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import '../models/item.dart';
import '../services/anim_library.dart';
import '../services/editor_controller.dart';

class AnimSheet extends StatefulWidget {
  final EditorController ctl;
  final Item it;
  const AnimSheet(this.ctl, this.it, {super.key});
  @override
  State<AnimSheet> createState() => _S();
}

class _S extends State<AnimSheet> {
  String cat = 'All', type = 'in';
  bool local = false;
  List<Map<String, dynamic>>? remote;
  String? error;
  final progress = <String, double>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => error = null);
    try {
      final r = await AnimLibrary.catalog();
      if (mounted) setState(() => remote = r);
    } catch (e) {
      if (mounted) {
        setState(() => error = e is SocketException ? 'Please check your internet connection.' : _msg(e));
      }
    }
  }

  String _msg(Object e) => e is HttpException
      ? e.message
      : e is FormatException
          ? e.message
          : e is FileSystemException
              ? 'Could not save. Check free storage.'
              : 'Download failed. Try again.';

  void _apply(String inId, String outId) => widget.ctl.commit(() {
        widget.it.animIn = inId;
        widget.it.animOut = outId;
      });

  void _use(Anim a) {
    _apply(a.type != 'out' ? a.id : widget.it.animIn, a.type != 'in' ? a.id : widget.it.animOut);
    setState(() {});
  }

  Future<void> _tap(Map<String, dynamic> e) async {
    final id = e['id'] as String;
    var a = AnimLibrary.downloaded[id];
    if (a == null || a.m['version'] != e['version'] && !local) {
      if (progress.containsKey(id)) return;
      setState(() => progress[id] = 0);
      try {
        a = await AnimLibrary.download(e, (v) {
          if (mounted) setState(() => progress[id] = v);
        });
      } catch (x) {
        if (mounted) showDialog(context: context, builder: (_) => AlertDialog(content: Tx(_msg(x))));
        a = null;
      }
      if (mounted) setState(() => progress.remove(id));
    }
    if (a == null || !mounted) return;
    final ok = await showDialog<bool>(context: context, builder: (_) => _Preview(a!));
    if (ok == true && mounted) _use(a);
  }

  @override
  Widget build(BuildContext context) {
    final src = local ? [for (final a in AnimLibrary.downloaded.values) a.m] : remote ?? [];
    final list = src.where((e) => e['type'] == type && (cat == 'All' || e['category'] == cat)).toList();
    Widget chips(List<String> v, String cur, void Function(String) on) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final s in v)
            Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                    label: Tx(s[0].toUpperCase() + s.substring(1)),
                    selected: cur == s,
                    onSelected: (_) => setState(() => on(s))))
        ]));
    return Column(children: [
          Row(children: [
            TextButton(onPressed: () => setState(() => local = false), child: const Tx('Library')),
            TextButton(onPressed: () => setState(() => local = true), child: const Tx('Downloads')),
            const Spacer(),
            TextButton(onPressed: () { _apply('none', 'none'); setState(() {}); }, child: const Tx('None')),
          ]),
          chips(kAnimCats, cat, (s) => cat = s),
          chips(const ['in', 'out', 'combo'], type, (s) => type = s),
          Expanded(
              child: !local && error != null
                  ? Center(
                      child: SingleChildScrollView(
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Tx(error!, textAlign: TextAlign.center),
                      TextButton(onPressed: _load, child: const Tx('Retry')),
                      FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: Colors.blue),
                          onPressed: () => setState(() => local = true),
                          child: const Tx('Downloads')),
                    ])))
                  : !local && remote == null
                      ? const Center(child: CircularProgressIndicator())
                      : list.isEmpty
                          ? const Center(child: Tx('No animations here yet'))
                          : GridView.count(crossAxisCount: 4, children: [for (final e in list) _tile(e)])),
        ]);
  }

  Widget _tile(Map<String, dynamic> e) {
    final id = e['id'] as String, p = progress[id];
    final on = widget.it.animIn == id || widget.it.animOut == id;
    final thumb = e['thumb'] as String?;
    const icon = Icon(Icons.animation);
    return InkWell(
        onTap: () => _tap(e),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox(
              width: 44,
              height: 44,
              child: p != null
                  ? Stack(alignment: Alignment.center, children: [
                      CircularProgressIndicator(value: p),
                      Tx('${(p * 100).round()}%', style: const TextStyle(fontSize: 10)),
                    ])
                  : local || thumb == null
                      ? icon
                      : Image.network(Uri.parse(kAnimApi).resolve(thumb).toString(), cacheWidth: 96, errorBuilder: (_, __, ___) => icon)),
          Tx('${e['name']}', maxLines: 1, style: TextStyle(fontSize: 11, color: on ? Colors.blue : null)),
          Icon(AnimLibrary.downloaded.containsKey(id) ? Icons.check : Icons.download, size: 12),
        ]));
  }
}

class _Preview extends StatefulWidget {
  final Anim a;
  const _Preview(this.a);
  @override
  State<_Preview> createState() => _P();
}

class _P extends State<_Preview> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Tx(widget.a.name),
        content: SizedBox(
            width: 220,
            height: 160,
            child: ClipRect(
                child: AnimatedBuilder(
                    animation: c,
                    builder: (_, __) => animWrap(
                        widget.a.type != 'out' ? widget.a.id : 'none',
                        widget.a.type != 'in' ? widget.a.id : 'none',
                        (c.value * 3000).round(),
                        3000,
                        Container(color: Colors.deepPurple, child: const Icon(Icons.movie, size: 80)))))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Tx('Close')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Tx('Apply to clip')),
        ],
      );
}
