import 'dart:io';
import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import '../models/fx.dart';
import '../models/item.dart';
import '../services/editor_controller.dart';
import '../services/lottie_source.dart';
import '../theme.dart';

/// CapCut-style animation sheet: slides up, checks the connection, loads the
/// online library, shows ONE looping live preview (lag-free: the grid itself
/// only holds still thumbnails), lets you download for offline use forever.
Future<void> showAnimationPanel(BuildContext c, EditorController ctl, Item it) {
  return showModalBottomSheet(
    context: c,
    backgroundColor: kPanel,
    isScrollControlled: true,
    barrierColor: Colors.black26,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (_) => SizedBox(
      height: MediaQuery.of(c).size.height * .72,
      child: SafeArea(child: _AnimPanel(ctl: ctl, it: it)),
    ),
  );
}

const _chipsKw = ['Featured', 'glow', 'glitch', 'zoom', 'fall', 'shake', 'flash',
  'sparkle', 'light', 'fire', 'smoke', 'transition', 'burst'];

class _AnimPanel extends StatefulWidget {
  final EditorController ctl;
  final Item it;
  const _AnimPanel({required this.ctl, required this.it});
  @override
  State<_AnimPanel> createState() => _AnimPanelState();
}

class _AnimPanelState extends State<_AnimPanel> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  final _scroll = ScrollController();
  final _search = TextEditingController();

  String _slot = 'in';
  String _kw = '';
  bool _checking = true, _online = false, _loading = false, _busy = false;
  bool _fromCache = false;
  String? _next, _error;
  final List<LAnim> _list = [];
  List<LAnim> _dl = [];
  LAnim? _sel;

  Item get it => widget.it;

  @override
  void initState() {
    super.initState();
    _slot = it.lottieSlot == 'out' ? 'out' : 'in';
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) _more();
    });
    _boot();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    _dl = await LottieSource.downloaded();
    await _connectAndLoad();
  }

  /// "Wait, check the connection, then fetch everything."
  Future<void> _connectAndLoad() async {
    if (!mounted) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    final ok = await LottieSource.checkConnection();
    if (!mounted) return;
    _online = ok;
    _list.clear();
    _next = null;
    _fromCache = false;
    if (ok) {
      try {
        final p = await LottieSource.fetch(query: _kw);
        _list.addAll(p.items);
        _next = p.next;
      } catch (_) {
        _online = false;
      }
    }
    if (!_online) {
      _list.addAll(await LottieSource.cachedPage(_kw));
      _fromCache = _list.isNotEmpty;
    }
    if (!mounted) return;
    setState(() => _checking = false);
  }

  Future<void> _more() async {
    if (_loading || _next == null || !_online) return;
    setState(() => _loading = true);
    try {
      final p = await LottieSource.fetch(query: _kw, after: _next);
      _list.addAll(p.items.where((a) => !_list.any((x) => x.id == a.id)));
      _next = p.next;
    } catch (_) {
      _next = null;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _download(LAnim a) async {
    setState(() => _busy = true);
    try {
      final d = await LottieSource.download(a);
      _dl = await LottieSource.downloaded();
      _sel = d;
    } catch (_) {
      _toast('Download failed. Check your connection.');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _use(LAnim a) async {
    var x = a;
    if (x.localPath == null) {
      await _download(a);
      x = _sel ?? a;
      if (x.localPath == null) return;
    }
    final path = x.localPath!;
    widget.ctl.commit(() {
      it.lottiePath = path;
      it.lottieName = x.name;
      it.lottieSlot = _slot;
    });
    if (mounted) Navigator.pop(context);
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 2)));
  }

  // ------------------------------------------------------------------ UI
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
        child: Row(children: [
          const Text('Animations',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          const Spacer(),
          IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
        ]),
      ),
      _slotRow(),
      _preview(),
      TabBar(
        controller: _tabs,
        indicatorColor: kCyan,
        labelColor: Colors.white,
        unselectedLabelColor: Colors.white54,
        tabs: const [Tab(text: 'Online'), Tab(text: 'Downloaded')],
      ),
      Expanded(
        child: TabBarView(controller: _tabs, children: [_onlineTab(), _downloadedTab()]),
      ),
    ]);
  }

  Widget _slotRow() {
    final basic = _slot == 'in' ? it.animIn : it.animOut;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (final s in const [['in', 'In'], ['out', 'Out']])
          ChoiceChip(
            label: Text(s[1]),
            selected: _slot == s[0],
            selectedColor: alpha(kCyan, .35),
            onSelected: (_) => setState(() => _slot = s[0]),
          ),
        const SizedBox(width: 6),
        for (final a in kAnims)
          ChoiceChip(
            label: Text(a[1]),
            selected: basic == a[0] && (a[0] != 'none' || it.lottiePath.isEmpty || it.lottieSlot != _slot),
            selectedColor: alpha(kPurple, .6),
            onSelected: (_) => widget.ctl.commit(() {
              if (_slot == 'in') {
                it.animIn = a[0];
              } else {
                it.animOut = a[0];
              }
              if (a[0] == 'none' && it.lottieSlot == _slot) {
                it.lottiePath = '';
                it.lottieName = '';
              }
            }),
          ),
      ]),
    );
  }

  Widget _preview() {
    final a = _sel;
    return Container(
      height: 128,
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(12)),
      child: a == null
          ? Center(
              child: Text(
                  it.lottiePath.isEmpty
                      ? 'Tap an animation to preview it here'
                      : 'Current: ${it.lottieName} (${it.lottieSlot})',
                  style: const TextStyle(color: Colors.white54, fontSize: 13)))
          : Row(children: [
              SizedBox(
                width: 128,
                child: ClipRRect(
                  borderRadius: const BorderRadius.horizontal(left: Radius.circular(12)),
                  // One live looping preview only, capped at 30 fps -> no lag.
                  child: a.localPath != null
                      ? Lottie.file(File(a.localPath!),
                          key: ValueKey('f${a.id}'),
                          repeat: true,
                          frameRate: FrameRate(30),
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const Icon(Icons.broken_image))
                      : Lottie.network(a.jsonUrl,
                          key: ValueKey('n${a.id}'),
                          repeat: true,
                          frameRate: FrameRate(30),
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const Icon(Icons.broken_image)),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(a.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    const Spacer(),
                    if (_busy)
                      const LinearProgressIndicator(color: kCyan)
                    else
                      Row(children: [
                        if (a.localPath == null)
                          OutlinedButton.icon(
                              onPressed: () => _download(a),
                              icon: const Icon(Icons.download, size: 18),
                              label: const Text('Download'))
                        else
                          const Icon(Icons.offline_pin, color: kCyan, size: 20),
                        const SizedBox(width: 8),
                        FilledButton(
                            style: FilledButton.styleFrom(backgroundColor: kPurple),
                            onPressed: () => _use(a),
                            child: Text('Use (${_slot == 'in' ? 'In' : 'Out'})')),
                      ]),
                  ]),
                ),
              ),
            ]),
    );
  }

  Widget _onlineTab() {
    if (_checking) {
      return const Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        CircularProgressIndicator(color: kCyan),
        SizedBox(height: 12),
        Text('Checking connection…', style: TextStyle(color: Colors.white70)),
      ]));
    }
    return Column(children: [
      if (_online) _searchBar(),
      if (!_online)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(children: [
            const Icon(Icons.wifi_off, size: 18, color: Colors.white54),
            const SizedBox(width: 8),
            Expanded(
                child: Text(
                    _fromCache
                        ? 'No connection. Showing the last loaded list.'
                        : 'No connection. Check your internet and retry.',
                    style: const TextStyle(color: Colors.white70, fontSize: 13))),
            TextButton(onPressed: _connectAndLoad, child: const Text('Retry')),
          ]),
        ),
      Expanded(child: _grid(_list, showMore: true)),
    ]);
  }

  Widget _searchBar() {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: TextField(
          controller: _search,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Search animations',
            prefixIcon: const Icon(Icons.search, size: 20),
            filled: true,
            fillColor: Colors.black26,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
          ),
          onSubmitted: (v) {
            _kw = v.trim();
            _connectAndLoad();
          },
        ),
      ),
      SizedBox(
        height: 40,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            for (final k in _chipsKw)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                child: ChoiceChip(
                  label: Text(k),
                  selected: (k == 'Featured' ? '' : k) == _kw,
                  selectedColor: alpha(kCyan, .35),
                  onSelected: (_) {
                    _kw = k == 'Featured' ? '' : k;
                    _search.text = _kw;
                    _connectAndLoad();
                  },
                ),
              ),
          ],
        ),
      ),
    ]);
  }

  Widget _downloadedTab() {
    if (_dl.isEmpty) {
      return const Center(
          child: Text('Nothing downloaded yet.\nDownloaded animations work offline.',
              textAlign: TextAlign.center, style: TextStyle(color: Colors.white54)));
    }
    return _grid(_dl, showMore: false, deletable: true);
  }

  Widget _grid(List<LAnim> l, {required bool showMore, bool deletable = false}) {
    if (l.isEmpty) {
      return Center(
          child: Text(_online ? 'No results' : '',
              style: const TextStyle(color: Colors.white54)));
    }
    return GridView.builder(
      controller: showMore ? _scroll : null,
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4, mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: .8),
      itemCount: l.length + (showMore && _loading ? 1 : 0),
      itemBuilder: (_, i) {
        if (i >= l.length) {
          return const Center(child: CircularProgressIndicator(strokeWidth: 2, color: kCyan));
        }
        final a = l[i];
        final saved = LottieSource.isDownloaded(a, _dl);
        final sel = _sel?.id == a.id;
        final cur = it.lottiePath.isNotEmpty && a.localPath == it.lottiePath;
        return GestureDetector(
          onTap: () => setState(() => _sel = saved ? _dl.firstWhere((d) => d.id == a.id) : a),
          onLongPress: deletable
              ? () async {
                  await LottieSource.remove(a);
                  _dl = await LottieSource.downloaded();
                  if (_sel?.id == a.id) _sel = null;
                  if (mounted) setState(() {});
                }
              : null,
          child: Column(children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: sel ? kCyan : (cur ? kYellow : Colors.transparent), width: 2),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(fit: StackFit.expand, children: [
                  a.imageUrl.isEmpty
                      ? const Icon(Icons.animation, color: Colors.white24)
                      : Image.network(a.imageUrl,
                          fit: BoxFit.contain,
                          cacheWidth: 160,
                          gaplessPlayback: true,
                          errorBuilder: (_, __, ___) =>
                              const Icon(Icons.animation, color: Colors.white24)),
                  if (saved)
                    const Positioned(
                        right: 3, top: 3, child: Icon(Icons.offline_pin, size: 14, color: kCyan)),
                ]),
              ),
            ),
            const SizedBox(height: 2),
            Text(a.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10, color: Colors.white60)),
          ]),
        );
      },
    );
  }
}
