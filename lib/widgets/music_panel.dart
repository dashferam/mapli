import '../services/l10n.dart';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import '../models/item.dart';
import '../services/editor_controller.dart';
import '../services/media_service.dart';
import '../services/music_player.dart';
import '../theme.dart';

// ======================================================================
// Small round bubble in the corner of the editor
// ======================================================================
class MusicBubble extends StatelessWidget {
  final MusicPlayer music;
  final VoidCallback onTap;
  const MusicBubble({super.key, required this.music, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 52,
        height: 52,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: kGrad,
          boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 8, offset: Offset(0, 2))],
        ),
        child: Stack(alignment: Alignment.center, children: [
          // thin progress ring (repaints only this small circle)
          RepaintBoundary(
            child: ValueListenableBuilder<int>(
              valueListenable: music.posMs,
              builder: (_, p, __) {
                final d = music.dur.value;
                final f = d <= 0 ? 0.0 : (p / d).clamp(0.0, 1.0).toDouble();
                return CustomPaint(size: const Size(52, 52), painter: _RingPainter(f));
              },
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: music.playing,
            builder: (_, pl, __) => Icon(pl ? Icons.graphic_eq : Icons.music_note,
                color: Colors.white, size: 24),
          ),
        ]),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double f;
  _RingPainter(this.f);
  @override
  void paint(Canvas canvas, Size size) {
    if (f <= 0) return;
    final r = Rect.fromLTWH(3, 3, size.width - 6, size.height - 6);
    canvas.drawArc(
        r,
        -math.pi / 2,
        2 * math.pi * f,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..color = Colors.white);
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.f != f;
}

// ======================================================================
// Progress bar of the mini player: white line = whole song, coloured part =
// played part with a very light glow (translucent shapes + one gradient,
// no blur and no saveLayer, so it never lags the editor)
// ======================================================================
class MusicBar extends StatelessWidget {
  final MusicPlayer mp;
  const MusicBar({super.key, required this.mp});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      void seekAt(double dx) {
        if (mp.dur.value <= 0 || w <= 0 || !w.isFinite) return;
        mp.seekFrac((dx / w).clamp(0.0, 1.0).toDouble());
      }

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => seekAt(d.localPosition.dx),
        onHorizontalDragUpdate: (d) => seekAt(d.localPosition.dx),
        child: SizedBox(
          height: 28,
          child: RepaintBoundary(
            child: ValueListenableBuilder<int>(
              valueListenable: mp.posMs,
              builder: (_, p, __) {
                final d = mp.dur.value;
                final f = d <= 0 ? 0.0 : (p / d).clamp(0.0, 1.0).toDouble();
                return CustomPaint(size: Size.infinite, painter: _BarPainter(f));
              },
            ),
          ),
        ),
      );
    });
  }
}

class _BarPainter extends CustomPainter {
  final double f;
  _BarPainter(this.f);
  static const _col = kPurple;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final cy = size.height / 2;
    const th = 3.0;
    // white line: the whole song
    canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(0, cy - th / 2, w, th), const Radius.circular(2)),
        Paint()..color = const Color(0xE6FFFFFF));
    final x = f * w;
    if (x <= 0.5) return;
    final band = Rect.fromLTWH(0, cy - 9, x, 18);
    canvas.drawRect(
        band,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_col.withAlpha(0), _col.withAlpha(55), _col.withAlpha(0)],
          ).createShader(band));
    canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(0, cy - 3, x, 6), const Radius.circular(3)),
        Paint()..color = _col.withAlpha(50));
    canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(0, cy - th / 2 - .5, x, th + 1), const Radius.circular(2)),
        Paint()..color = _col);
    canvas.drawCircle(Offset(x, cy), 7, Paint()..color = _col.withAlpha(60));
    canvas.drawCircle(Offset(x, cy), 4, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_BarPainter o) => o.f != f;
}

// ======================================================================
// Music panel (bottom sheet): mini player card + list of all songs
// ======================================================================
void showMusicPanel(BuildContext context, EditorController ctl, MusicPlayer mp) {
  ctl.engine.pause();
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: kPanel,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (_) => SizedBox(
      height: MediaQuery.of(context).size.height * .8,
      child: _MusicPanel(ctl: ctl, mp: mp),
    ),
  );
}

class _MusicPanel extends StatefulWidget {
  final EditorController ctl;
  final MusicPlayer mp;
  const _MusicPanel({required this.ctl, required this.mp});
  @override
  State<_MusicPanel> createState() => _MusicPanelState();
}

class _MusicPanelState extends State<_MusicPanel> {
  final pager = MediaPager(RequestType.audio);
  final sc = ScrollController();
  bool? granted;
  String? msg;
  MusicPlayer get mp => widget.mp;

  @override
  void initState() {
    super.initState();
    sc.addListener(() {
      if (sc.position.extentAfter < 800) {
        pager.loadMore().then((a) {
          if (a && mounted) setState(() {});
        });
      }
    });
    _init();
  }

  Future<void> _init() async {
    await mp.loadImports();
    final ok = await MediaService.request(RequestType.audio);
    if (!ok) {
      if (mounted) setState(() => granted = false);
      return;
    }
    await pager.init();
    await pager.loadMore();
    if (mounted) setState(() => granted = true);
  }

  @override
  void dispose() {
    sc.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    final err = await mp.importFromFiles();
    if (!mounted) return;
    setState(() => msg = err);
  }

  Future<void> _play(MusicTrack t) async {
    final err = await mp.select(t);
    if (mounted) setState(() => msg = err);
  }

  void _use() {
    final t = mp.track;
    final d = mp.dur.value;
    if (t == null || t.path.isEmpty || d <= 0) return;
    final it = Item(newId(), Kind.audio, 'audio')
      ..path = t.path
      ..assetId = t.asset?.id ?? ''
      ..name = t.title
      ..srcDurMs = d
      ..inMs = 0
      ..outMs = d;
    mp.pause();
    Navigator.pop(context);
    widget.ctl.addFloating(it);
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      const SizedBox(height: 8),
      Container(
          width: 38,
          height: 4,
          decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2))),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 6, 0),
        child: Row(children: [
          const Tx('Music', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          const Spacer(),
          IconButton(
            tooltip: 'Add a song from Files',
            icon: const Icon(Icons.folder_open, color: kYellow),
            onPressed: _import,
          ),
          IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
        ]),
      ),
      ValueListenableBuilder<MusicTrack?>(
        valueListenable: mp.current,
        builder: (_, t, __) => t == null ? _emptyCard() : _card(t),
      ),
      if (msg != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Tx(msg!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
        ),
      const Divider(height: 1, color: Colors.white12),
      Expanded(child: _list()),
    ]);
  }

  Widget _coverBox(String? path) {
    Widget placeholder() => Container(
          width: 84,
          height: 84,
          decoration: BoxDecoration(
              color: kPanel,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white12)),
          child: const Icon(Icons.music_note, size: 38, color: Colors.white38),
        );
    if (path == null) return placeholder();
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.file(File(path),
          width: 84,
          height: 84,
          fit: BoxFit.cover,
          cacheWidth: 200,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => placeholder()),
    );
  }

  Widget _emptyCard() => Container(
        margin: const EdgeInsets.fromLTRB(14, 8, 14, 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: kBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white12)),
        child: Row(children: [
          _coverBox(null),
          const SizedBox(width: 12),
          const Expanded(
              child: Tx('Pick a song from the list',
                  style: TextStyle(color: Colors.white54))),
        ]),
      );

  Widget _card(MusicTrack t) => Container(
        margin: const EdgeInsets.fromLTRB(14, 8, 14, 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: kBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white12)),
        child: Column(children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ValueListenableBuilder<String?>(
                valueListenable: mp.cover, builder: (_, p, __) => _coverBox(p)),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 84,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Tx(t.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  Row(children: [
                    _playButton(),
                    const SizedBox(width: 10),
                    Expanded(child: MusicBar(mp: mp)),
                  ]),
                ]),
              ),
            ),
          ]),
          const SizedBox(height: 4),
          Row(children: [
            // total length (left) and elapsed time (right)
            ValueListenableBuilder<int>(
              valueListenable: mp.dur,
              builder: (_, d, __) => Tx(mmss(d),
                  style: const TextStyle(fontSize: 12, color: Colors.white70)),
            ),
            const Spacer(),
            ValueListenableBuilder<int>(
              valueListenable: mp.posMs,
              builder: (_, p, __) => Tx(mmss(p),
                  style: const TextStyle(fontSize: 12, color: Colors.white70)),
            ),
          ]),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _use,
              icon: const Icon(Icons.add, size: 18),
              label: const Tx('Add to timeline'),
            ),
          ),
        ]),
      );

  Widget _playButton() => GestureDetector(
        onTap: mp.toggle,
        child: Container(
          width: 38,
          height: 38,
          decoration: const BoxDecoration(shape: BoxShape.circle, gradient: kGrad),
          child: ValueListenableBuilder<bool>(
            valueListenable: mp.loading,
            builder: (_, ld, __) => ld
                ? const Padding(
                    padding: EdgeInsets.all(10),
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : ValueListenableBuilder<bool>(
                    valueListenable: mp.playing,
                    builder: (_, pl, __) => AnimatedSwitcher(
                      duration: const Duration(milliseconds: 150),
                      child: Icon(pl ? Icons.pause_rounded : Icons.play_arrow_rounded,
                          key: ValueKey(pl), color: Colors.white, size: 26),
                    ),
                  ),
          ),
        ),
      );

  Widget _list() {
    if (granted == null) {
      return const Center(child: CircularProgressIndicator(color: kCyan));
    }
    if (granted == false) {
      return Center(
          child: ElevatedButton(
              onPressed: PhotoManager.openSetting, child: const Tx('Allow audio access')));
    }
    final n = mp.imports.length;
    final total = n + pager.items.length;
    if (total == 0) {
      return const Center(
          child: Tx('No songs found.\nUse the folder icon to add one from Files.',
              textAlign: TextAlign.center, style: TextStyle(color: Colors.white54)));
    }
    return ValueListenableBuilder<MusicTrack?>(
      valueListenable: mp.current,
      builder: (_, cur, __) => ListView.builder(
        controller: sc,
        itemExtent: 60,
        itemCount: total,
        itemBuilder: (_, i) {
          final MusicTrack t;
          if (i < n) {
            t = mp.imports[i];
          } else {
            final a = pager.items[i - n];
            t = MusicTrack(
                key: a.id,
                title: stripExt(a.title ?? 'Audio ${i + 1}'),
                durMs: a.duration * 1000,
                asset: a);
          }
          final sel = cur?.key == t.key;
          return InkWell(
            onTap: () => _play(t),
            child: Container(
              color: sel ? alpha(kCyan, .10) : null,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                      color: Colors.white10, borderRadius: BorderRadius.circular(10)),
                  child: Icon(sel ? Icons.graphic_eq : Icons.music_note,
                      color: sel ? kCyan : Colors.white54, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Tx(t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: sel ? kCyan : Colors.white)),
                ),
                if (t.durMs > 0)
                  Tx(mmss(t.durMs),
                      style: const TextStyle(color: Colors.white54, fontSize: 12)),
              ]),
            ),
          );
        },
      ),
    );
  }
}
