import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:video_player/video_player.dart';
import '../models/fx.dart';
import '../models/item.dart';
import '../services/editor_controller.dart';
import '../services/lottie_source.dart';
import '../services/stock_source.dart';
import '../theme.dart';
import 'asset_thumb.dart';

/// Effects sheet. Top: source pills (Mapli / LottieFiles / Pexels / Pixabay).
/// Under them: category tabs. Then a grid. Lag-free by design:
///  - built-in effects loop on ONE shared controller (cheap transforms only),
///  - online sources show still thumbnails and only the selected tile plays
///    (one live Lottie or one muted video at a time).
Future<void> showEffectsPanel(BuildContext c, EditorController ctl, Item it) {
  return showModalBottomSheet(
    context: c,
    backgroundColor: kPanel,
    isScrollControlled: true,
    barrierColor: Colors.transparent, // the preview above stays visible
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (_) => SizedBox(
      height: MediaQuery.of(c).size.height * .56,
      child: SafeArea(child: _EffectsPanel(ctl: ctl, it: it)),
    ),
  );
}

enum _Src { mapli, lottie, pexels, pixabay }

const _srcName = {
  _Src.mapli: 'Mapli',
  _Src.lottie: 'LottieFiles',
  _Src.pexels: 'Pexels',
  _Src.pixabay: 'Pixabay',
};
const _srcIcon = {
  _Src.mapli: Icons.auto_awesome,
  _Src.lottie: Icons.animation,
  _Src.pexels: Icons.movie_filter,
  _Src.pixabay: Icons.video_library,
};

// tab label -> search words (empty = featured / default)
const _lottieTabs = [
  ['Trending', ''], ['Glow', 'glow'], ['Glitch', 'glitch'], ['Sparkle', 'sparkle'],
  ['Flash', 'flash'], ['Light', 'light'], ['Fire', 'fire'], ['Burst', 'burst'],
  ['Smoke', 'smoke'], ['Shake', 'shake'],
];
const _stockTabs = [
  ['Trending', 'overlay black background'], ['Glitch', 'glitch effect'],
  ['Sparks', 'sparks black background'], ['Light leak', 'light leak'],
  ['Smoke', 'smoke black background'], ['Fire', 'fire black background'],
  ['Bokeh', 'bokeh'], ['Dust', 'dust particles'], ['Film', 'film burn'],
];

class _EffectsPanel extends StatefulWidget {
  final EditorController ctl;
  final Item it;
  const _EffectsPanel({required this.ctl, required this.it});
  @override
  State<_EffectsPanel> createState() => _EffectsPanelState();
}

class _EffectsPanelState extends State<_EffectsPanel> with SingleTickerProviderStateMixin {
  late final AnimationController _loop =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  final _scroll = ScrollController();
  final _search = TextEditingController();
  final _keyCtl = TextEditingController();

  _Src _src = _Src.mapli;
  int _tab = 0;
  String _q = ''; // free text search
  bool _searching = false;
  bool _checking = false, _online = true, _loading = false, _busy = false, _needKey = false;
  String? _next, _err;
  int _page = 1;
  bool _keyOn = true;

  final List<LAnim> _lot = [];
  final List<StockClip> _stock = [];
  List<LAnim> _dl = [];
  String? _selId;
  VideoPlayerController? _vp;

  Item get it => widget.it;

  @override
  void initState() {
    super.initState();
    _loop.repeat();
    _scroll.addListener(() {
      if (_scroll.hasClients && _scroll.position.pixels > _scroll.position.maxScrollExtent - 300) _more();
    });
    LottieSource.downloaded().then((d) => _dl = d);
    StockKeys.load();
  }

  @override
  void dispose() {
    _loop.dispose();
    _scroll.dispose();
    _search.dispose();
    _keyCtl.dispose();
    _vp?.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------- loading
  String get _query {
    if (_q.isNotEmpty) return _q;
    final tabs = _src == _Src.lottie ? _lottieTabs : _stockTabs;
    return tabs[_tab.clamp(0, tabs.length - 1)][1];
  }

  Future<void> _pickSource(_Src s) async {
    if (s == _src) return;
    _vp?.dispose();
    _vp = null;
    setState(() {
      _src = s;
      _tab = 0;
      _q = '';
      _search.clear();
      _searching = false;
      _selId = null;
      _err = null;
    });
    if (s == _Src.mapli) {
      _loop.repeat();
    } else {
      _loop.stop();
      await _reload();
    }
  }

  Future<void> _reload() async {
    if (_src == _Src.mapli) return;
    _vp?.dispose();
    _vp = null;
    _selId = null;
    _lot.clear();
    _stock.clear();
    _next = null;
    _page = 1;
    _err = null;
    _needKey = false;
    setState(() => _checking = true);
    final host = _src == _Src.lottie
        ? Uri.parse(LottieSource.endpoint).host
        : StockApi.hosts[_src.name]!;
    _online = await StockApi.reachable(host);
    if (!mounted) return;
    if (!_online) {
      if (_src == _Src.lottie) _lot.addAll(await LottieSource.cachedPage(_query));
      if (mounted) setState(() => _checking = false);
      return;
    }
    try {
      if (_src == _Src.lottie) {
        final p = await LottieSource.fetch(query: _query);
        _lot.addAll(p.items);
        _next = p.next;
      } else {
        await StockKeys.load();
        if (StockKeys.get(_src.name).isEmpty) {
          _needKey = true;
        } else {
          final l = await StockApi.search(_src.name, _query, 1);
          _stock.addAll(l);
          _next = l.length >= 30 ? 'more' : null;
        }
      }
    } on HttpException catch (e) {
      if (e.message == 'KEY') {
        _needKey = true;
        _err = 'The API key was rejected. Paste a valid key.';
      } else {
        _err = 'Could not load. Try again.';
      }
    } catch (_) {
      _err = 'Could not load. Try again.';
    }
    if (mounted) setState(() => _checking = false);
  }

  Future<void> _more() async {
    if (_loading || _next == null || !_online || _src == _Src.mapli || _checking) return;
    setState(() => _loading = true);
    try {
      if (_src == _Src.lottie) {
        final p = await LottieSource.fetch(query: _query, after: _next);
        _lot.addAll(p.items.where((a) => !_lot.any((x) => x.id == a.id)));
        _next = p.next;
      } else {
        _page++;
        final l = await StockApi.search(_src.name, _query, _page);
        _stock.addAll(l.where((a) => !_stock.any((x) => x.id == a.id)));
        _next = l.length >= 30 ? 'more' : null;
      }
    } catch (_) {
      _next = null;
    }
    if (mounted) setState(() => _loading = false);
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 2)));
  }

  // ------------------------------------------------------------- selecting
  Future<void> _selectStock(StockClip c) async {
    _vp?.dispose();
    final v = VideoPlayerController.networkUrl(Uri.parse(c.previewUrl));
    _vp = v;
    setState(() => _selId = c.id);
    try {
      await v.initialize();
      await v.setLooping(true);
      await v.setVolume(0);
      await v.play();
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _useLottie(LAnim a) async {
    setState(() => _busy = true);
    try {
      final d = await LottieSource.download(a);
      _dl = await LottieSource.downloaded();
      final path = d.localPath!;
      widget.ctl.commit(() {
        it.lottiePath = path;
        it.lottieName = d.name;
        it.lottieSlot = 'fx';
      });
      if (mounted) Navigator.pop(context);
      return;
    } catch (_) {
      _toast('Download failed. Check your connection.');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _useStock(StockClip c) async {
    setState(() => _busy = true);
    try {
      final path = await StockApi.download(c);
      final o = Item(newId(), Kind.video, 'overlay');
      o.path = path;
      o.name = c.name;
      o.w = c.w;
      o.h = c.h;
      o.srcDurMs = c.durMs;
      o.inMs = 0;
      o.outMs = c.durMs > 0 ? c.durMs : 3000;
      o.volume = 0;
      o.oscale = 1.0;
      o.keyBlack = _keyOn;
      widget.ctl.addFloating(o);
      if (mounted) Navigator.pop(context);
      return;
    } catch (_) {
      _toast('Download failed. Check your connection.');
    }
    if (mounted) setState(() => _busy = false);
  }

  void _applyBuiltIn(String id) {
    if (!it.isMain || !it.isVisual) {
      _toast('Built-in effects work on main-track videos and photos');
      return;
    }
    widget.ctl.commit(() => it.effect = id);
    setState(() {});
  }

  // ------------------------------------------------------------------ UI
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      _header(),
      _sources(),
      _tabs(),
      Expanded(child: _body()),
      if (_src != _Src.mapli && _selId != null) _actionBar(),
    ]);
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 4, 0),
      child: Row(children: [
        Expanded(
          child: _searching
              ? TextField(
                  controller: _search,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                      isDense: true, hintText: 'Search effects', border: InputBorder.none),
                  onChanged: (v) {
                    if (_src == _Src.mapli) setState(() => _q = v.trim().toLowerCase());
                  },
                  onSubmitted: (v) {
                    _q = v.trim();
                    if (_src != _Src.mapli) _reload();
                  },
                )
              : const Text('Effects', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        ),
        IconButton(
            icon: Icon(_searching ? Icons.search_off : Icons.search),
            onPressed: () {
              setState(() {
                _searching = !_searching;
                if (!_searching) {
                  _q = '';
                  _search.clear();
                  if (_src != _Src.mapli) _reload();
                }
              });
            }),
        IconButton(icon: const Icon(Icons.check), onPressed: () => Navigator.pop(context)),
      ]),
    );
  }

  Widget _sources() {
    return SizedBox(
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          for (final s in _Src.values)
            Padding(
              padding: const EdgeInsets.only(right: 8, top: 4, bottom: 4),
              child: GestureDetector(
                onTap: () => _pickSource(s),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    gradient: _src == s ? kGrad : null,
                    color: _src == s ? null : Colors.white10,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(children: [
                    Icon(_srcIcon[s], size: 16),
                    const SizedBox(width: 6),
                    Text(_srcName[s]!, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<String> get _tabNames => _src == _Src.mapli
      ? kFxCats
      : (_src == _Src.lottie ? _lottieTabs : _stockTabs).map((e) => e[0]).toList();

  Widget _tabs() {
    final names = _tabNames;
    return SizedBox(
      height: 38,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        itemCount: names.length,
        itemBuilder: (_, i) => GestureDetector(
          onTap: () {
            if (i == _tab) return;
            setState(() {
              _tab = i;
              _q = '';
              _search.clear();
            });
            if (_src != _Src.mapli) _reload();
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
                border: Border(
                    bottom: BorderSide(
                        color: i == _tab ? kCyan : Colors.transparent, width: 2))),
            child: Text(names[i],
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: i == _tab ? FontWeight.w700 : FontWeight.w400,
                    color: i == _tab ? Colors.white : Colors.white54)),
          ),
        ),
      ),
    );
  }

  Widget _body() {
    if (_src == _Src.mapli) return _mapliGrid();
    if (_checking) {
      return const Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        CircularProgressIndicator(color: kCyan),
        SizedBox(height: 10),
        Text('Checking connection…', style: TextStyle(color: Colors.white70)),
      ]));
    }
    if (!_online && _lot.isEmpty) {
      return _message(Icons.wifi_off, 'No connection', retry: true);
    }
    if (_needKey) return _keyForm();
    if (_err != null) return _message(Icons.error_outline, _err!, retry: true);
    return Column(children: [
      if (!_online)
        const Padding(
            padding: EdgeInsets.all(6),
            child: Text('No connection. Showing the last loaded list.',
                style: TextStyle(color: Colors.white54, fontSize: 12))),
      Expanded(child: _src == _Src.lottie ? _lottieGrid() : _stockGrid()),
      Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Text(
            _src == _Src.lottie
                ? 'Lottie effects show in preview only for now'
                : 'Footage provided by ${_srcName[_src]} · check each license',
            style: const TextStyle(color: Colors.white30, fontSize: 10)),
      ),
    ]);
  }

  Widget _message(IconData i, String t, {bool retry = false}) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(i, color: Colors.white38, size: 32),
          const SizedBox(height: 8),
          Text(t, style: const TextStyle(color: Colors.white70)),
          if (retry) TextButton(onPressed: _reload, child: const Text('Retry')),
        ]),
      );

  Widget _keyForm() {
    final name = _srcName[_src]!;
    final url = _src == _Src.pexels ? 'pexels.com/api' : 'pixabay.com/api/docs';
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$name needs a free API key',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
        const SizedBox(height: 4),
        Text('Get one for free at $url and paste it here. It is stored only on this phone.',
            style: const TextStyle(color: Colors.white60, fontSize: 12)),
        if (_err != null)
          Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_err!, style: const TextStyle(color: kYellow, fontSize: 12))),
        const SizedBox(height: 10),
        TextField(
          controller: _keyCtl,
          decoration: InputDecoration(
              isDense: true,
              hintText: 'API key',
              filled: true,
              fillColor: Colors.black26,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none)),
        ),
        const SizedBox(height: 10),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: kPurple),
          onPressed: () async {
            if (_keyCtl.text.trim().isEmpty) return;
            await StockKeys.set(_src.name, _keyCtl.text);
            _keyCtl.clear();
            _reload();
          },
          child: const Text('Save and load'),
        ),
      ]),
    );
  }

  // ---------------------------------------------------------- Mapli grid
  Widget _mapliGrid() {
    final cat = kFxCats[_tab.clamp(0, kFxCats.length - 1)];
    var list = kFxDefs.where((f) => cat == 'Trending' || f.cat == cat).toList();
    if (_q.isNotEmpty) list = list.where((f) => f.name.toLowerCase().contains(_q)).toList();
    final n = list.length + 1; // + "None"
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4, mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: .78),
      itemCount: n,
      itemBuilder: (_, i) {
        final id = i == 0 ? 'none' : list[i - 1].id;
        final name = i == 0 ? 'None' : list[i - 1].name;
        final on = it.effect == id;
        return GestureDetector(
          onTap: () => _applyBuiltIn(id),
          child: Column(children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: on ? kCyan : Colors.transparent, width: 2)),
                clipBehavior: Clip.antiAlias,
                child: id == 'none'
                    ? const ColoredBox(
                        color: Colors.black26,
                        child: Center(child: Icon(Icons.block, color: Colors.white54, size: 28)))
                    : RepaintBoundary(child: _fxPreview(id)),
              ),
            ),
            const SizedBox(height: 3),
            Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: on ? Colors.white : Colors.white60)),
          ]),
        );
      },
    );
  }

  Widget _sample() => it.assetId.isNotEmpty
      ? AssetThumb(assetId: it.assetId, size: 140)
      : const DecoratedBox(
          decoration: BoxDecoration(
              gradient: LinearGradient(
                  colors: [kCyan, kPurple], begin: Alignment.topLeft, end: Alignment.bottomRight)));

  /// Looping preview of one built-in effect on a sample frame.
  Widget _fxPreview(String id) {
    final img = _sample();
    switch (id) {
      case 'blur':
        return ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: 3, sigmaY: 3), child: img);
      case 'vignette':
        return Stack(fit: StackFit.expand, children: [
          img,
          const DecoratedBox(
              decoration: BoxDecoration(
                  gradient: RadialGradient(
                      colors: [Color(0x00000000), Color(0xCC000000)], stops: [.45, 1]))),
        ]);
      case 'negative':
        return ColorFiltered(
            colorFilter: const ColorFilter.matrix(
                <double>[-1, 0, 0, 0, 255, 0, -1, 0, 0, 255, 0, 0, -1, 0, 255, 0, 0, 0, 1, 0]),
            child: img);
      case 'shake':
        return AnimatedBuilder(
          animation: _loop,
          child: img,
          builder: (_, ch) {
            final t = _loop.value * 2 * math.pi;
            return Transform.translate(
                offset: Offset(4 * math.sin(t * 3), 4 * math.cos(t * 4)),
                child: Transform.scale(scale: 1.15, child: ch));
          },
        );
      case 'zoompunch':
        return AnimatedBuilder(
          animation: _loop,
          child: img,
          builder: (_, ch) => Transform.scale(
              scale: 1 + .22 * (.5 + .5 * math.sin(_loop.value * 2 * math.pi)), child: ch),
        );
      case 'flash':
        return AnimatedBuilder(
          animation: _loop,
          child: img,
          builder: (_, ch) {
            final a = .75 * math.pow(math.max(0.0, math.sin(_loop.value * 2 * math.pi)), 6).toDouble();
            return Stack(fit: StackFit.expand, children: [
              ch!,
              ColoredBox(color: Colors.white.withOpacity(a.clamp(0.0, 1.0))),
            ]);
          },
        );
    }
    return img;
  }

  // ----------------------------------------------------------- online grids
  SliverGridDelegate get _gd => const SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 4, mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: .78);

  Widget _tileBox(bool sel, Widget child, String name, {Widget? badge}) => Column(children: [
        Expanded(
          child: Container(
            decoration: BoxDecoration(
                color: Colors.black26,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: sel ? kCyan : Colors.transparent, width: 2)),
            clipBehavior: Clip.antiAlias,
            child: Stack(fit: StackFit.expand, children: [child, if (badge != null) badge]),
          ),
        ),
        const SizedBox(height: 3),
        Text(name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10, color: Colors.white60)),
      ]);

  Widget _thumb(String url) => url.isEmpty
      ? const Icon(Icons.animation, color: Colors.white24)
      : Image.network(url,
          fit: BoxFit.cover,
          cacheWidth: 200,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => const Icon(Icons.animation, color: Colors.white24));

  Widget _lottieGrid() {
    if (_lot.isEmpty) return const Center(child: Text('No results', style: TextStyle(color: Colors.white54)));
    return GridView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      gridDelegate: _gd,
      itemCount: _lot.length + (_loading ? 1 : 0),
      itemBuilder: (_, i) {
        if (i >= _lot.length) {
          return const Center(child: CircularProgressIndicator(strokeWidth: 2, color: kCyan));
        }
        final a = _lot[i];
        final sel = _selId == a.id;
        final saved = LottieSource.isDownloaded(a, _dl);
        Widget child;
        if (sel) {
          final local = saved ? _dl.firstWhere((d) => d.id == a.id).localPath : null;
          child = local != null
              ? Lottie.file(File(local),
                  key: ValueKey('f${a.id}'), repeat: true, frameRate: FrameRate(30), fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => _thumb(a.imageUrl))
              : Lottie.network(a.jsonUrl,
                  key: ValueKey('n${a.id}'), repeat: true, frameRate: FrameRate(30), fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => _thumb(a.imageUrl));
        } else {
          child = _thumb(a.imageUrl);
        }
        return GestureDetector(
          onTap: () => setState(() => _selId = a.id),
          child: _tileBox(sel, child, a.name,
              badge: saved
                  ? const Positioned(
                      right: 3, top: 3, child: Icon(Icons.offline_pin, size: 14, color: kCyan))
                  : null),
        );
      },
    );
  }

  Widget _stockGrid() {
    if (_stock.isEmpty) return const Center(child: Text('No results', style: TextStyle(color: Colors.white54)));
    return GridView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      gridDelegate: _gd,
      itemCount: _stock.length + (_loading ? 1 : 0),
      itemBuilder: (_, i) {
        if (i >= _stock.length) {
          return const Center(child: CircularProgressIndicator(strokeWidth: 2, color: kCyan));
        }
        final c = _stock[i];
        final sel = _selId == c.id;
        final v = _vp;
        final live = sel && v != null && v.value.isInitialized;
        final child = live
            ? FittedBox(
                fit: BoxFit.cover,
                clipBehavior: Clip.hardEdge,
                child: SizedBox(
                    width: v.value.size.width, height: v.value.size.height, child: VideoPlayer(v)))
            : _thumb(c.thumb);
        return GestureDetector(
          onTap: () => _selectStock(c),
          child: _tileBox(sel, child, '${(c.durMs / 1000).round()}s',
              badge: const Positioned(
                  right: 3, top: 3, child: Icon(Icons.movie, size: 13, color: Colors.white70))),
        );
      },
    );
  }

  // ------------------------------------------------------------ action bar
  Widget _actionBar() {
    final isLot = _src == _Src.lottie;
    LAnim? la;
    StockClip? sc;
    if (isLot) {
      for (final a in _lot) {
        if (a.id == _selId) la = a;
      }
    } else {
      for (final c in _stock) {
        if (c.id == _selId) sc = c;
      }
    }
    if (la == null && sc == null) return const SizedBox.shrink();
    final LAnim? la0 = la;
    final StockClip? sc0 = sc;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
      color: Colors.black26,
      child: Row(children: [
        Expanded(
          child: isLot
              ? Text(la0!.name, maxLines: 1, overflow: TextOverflow.ellipsis)
              : Row(children: [
                  const Text('Remove black', style: TextStyle(fontSize: 12)),
                  Switch(
                      value: _keyOn,
                      activeColor: kCyan,
                      onChanged: (v) => setState(() => _keyOn = v)),
                ]),
        ),
        if (_busy)
          const SizedBox(
              width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2, color: kCyan))
        else
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kPurple),
            onPressed: () => isLot ? _useLottie(la0!) : _useStock(sc0!),
            child: const Text('Use'),
          ),
      ]),
    );
  }
}
