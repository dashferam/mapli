import '../services/l10n.dart';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import '../services/media_service.dart';
import '../theme.dart';
import '../widgets/asset_thumb.dart';

/// Returns the selected assets (in selection order).
/// [single]: pick exactly one and return immediately on "Add".
class PickerPage extends StatefulWidget {
  final bool single;
  const PickerPage({super.key, this.single = false});
  @override
  State<PickerPage> createState() => _PickerPageState();
}

class _PickerPageState extends State<PickerPage> {
  final List<AssetEntity> sel = [];
  final photos = MediaPager(RequestType.image);
  final videos = MediaPager(RequestType.video);
  bool? granted;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final ok = await MediaService.request(RequestType.common);
    if (!mounted) return;
    if (!ok) {
      setState(() => granted = false);
      return;
    }
    await Future.wait([photos.init(), videos.init()]);
    await Future.wait([photos.loadMore(), videos.loadMore()]);
    if (mounted) setState(() => granted = true);
  }

  void toggle(AssetEntity a) => setState(() {
        final i = sel.indexWhere((e) => e.id == a.id);
        if (i >= 0) {
          sel.removeAt(i);
        } else {
          if (widget.single) sel.clear();
          sel.add(a);
        }
      });

  Widget _grid(MediaPager pg, bool video) {
    return _PagedGrid(
        pager: pg, video: video, sel: sel, onTap: toggle, single: widget.single);
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      initialIndex: 1,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: kBg,
          title: const Tx('Select'),
          bottom: const TabBar(
              indicatorColor: kCyan,
              tabs: [Tab(text: 'Photos'), Tab(text: 'Videos')]),
        ),
        body: granted == null
            ? const Center(child: CircularProgressIndicator(color: kCyan))
            : granted == false
                ? Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Tx(
                          'Mapli needs access to your photos and videos.',
                          textAlign: TextAlign.center),
                    ),
                    ElevatedButton(
                        onPressed: PhotoManager.openSetting,
                        child: const Tx('Open settings')),
                  ]))
                : TabBarView(children: [_grid(photos, false), _grid(videos, true)]),
        bottomNavigationBar: Container(
          height: 96,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          color: kPanel,
          child: Row(children: [
            Expanded(
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: sel.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (_, i) => Center(
                  child: SizedBox(
                    width: 60,
                    height: 60,
                    child: Stack(children: [
                      Positioned.fill(
                          child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: AssetThumb(asset: sel[i], size: 120))),
                      Positioned(
                          right: 0,
                          top: 0,
                          child: GestureDetector(
                            onTap: () => toggle(sel[i]),
                            child: const Icon(Icons.cancel,
                                size: 20, color: Colors.white70),
                          )),
                    ]),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: kBlue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14)),
              onPressed: sel.isEmpty ? null : () => Navigator.pop(context, sel),
              child: Tx(widget.single ? 'Select' : 'Add (${sel.length})'),
            ),
          ]),
        ),
      ),
    );
  }
}

class _PagedGrid extends StatefulWidget {
  final MediaPager pager;
  final bool video, single;
  final List<AssetEntity> sel;
  final void Function(AssetEntity) onTap;
  const _PagedGrid(
      {required this.pager,
      required this.video,
      required this.sel,
      required this.onTap,
      required this.single});
  @override
  State<_PagedGrid> createState() => _PagedGridState();
}

class _PagedGridState extends State<_PagedGrid>
    with AutomaticKeepAliveClientMixin {
  final sc = ScrollController();
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    sc.addListener(() {
      if (sc.position.extentAfter < 900 && !widget.pager.end) {
        widget.pager.loadMore().then((added) {
          if (added && mounted) setState(() {});
        });
      }
    });
  }

  @override
  void dispose() {
    sc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final items = widget.pager.items;
    if (items.isEmpty) {
      return Center(
          child: Tx(widget.pager.end ? 'Nothing found' : 'Loading...',
              style: const TextStyle(color: Colors.white54)));
    }
    return GridView.builder(
      controller: sc,
      padding: const EdgeInsets.all(3),
      cacheExtent: 600,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3, mainAxisSpacing: 3, crossAxisSpacing: 3),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final a = items[i];
        final n = widget.sel.indexWhere((e) => e.id == a.id);
        return GestureDetector(
          key: ValueKey(a.id),
          onTap: () => widget.onTap(a),
          child: Stack(fit: StackFit.expand, children: [
            AssetThumb(asset: a, size: 220),
            if (n >= 0) Container(color: alpha(kBlue, .4)),
            if (widget.video)
              Positioned(
                right: 5,
                bottom: 4,
                child: Tx(fmt(a.duration),
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        shadows: [Shadow(blurRadius: 4, color: Colors.black)])),
              ),
            Positioned(
              right: 5,
              top: 5,
              child: CircleAvatar(
                radius: 11,
                backgroundColor: n >= 0 ? kBlue : Colors.black38,
                child: n >= 0 && !widget.single
                    ? Tx('${n + 1}', style: const TextStyle(fontSize: 12))
                    : (n >= 0 ? const Icon(Icons.check, size: 14) : null),
              ),
            ),
          ]),
        );
      },
    );
  }
}

/// Lists audio files from the phone (MediaStore). Returns one AssetEntity.
class AudioPickerPage extends StatefulWidget {
  const AudioPickerPage({super.key});
  @override
  State<AudioPickerPage> createState() => _AudioPickerPageState();
}

class _AudioPickerPageState extends State<AudioPickerPage> {
  final pager = MediaPager(RequestType.audio);
  final sc = ScrollController();
  bool? granted;

  @override
  void initState() {
    super.initState();
    sc.addListener(() {
      if (sc.position.extentAfter < 600) {
        pager.loadMore().then((a) {
          if (a && mounted) setState(() {});
        });
      }
    });
    _init();
  }

  Future<void> _init() async {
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(backgroundColor: kBg, title: const Tx('Audio')),
      body: granted == null
          ? const Center(child: CircularProgressIndicator(color: kCyan))
          : granted == false
              ? Center(
                  child: ElevatedButton(
                      onPressed: PhotoManager.openSetting,
                      child: const Tx('Allow audio access')))
              : pager.items.isEmpty
                  ? const Center(
                      child: Tx('No audio files found',
                          style: TextStyle(color: Colors.white54)))
                  : ListView.builder(
                      controller: sc,
                      itemCount: pager.items.length,
                      itemBuilder: (_, i) {
                        final a = pager.items[i];
                        return ListTile(
                          leading: const Icon(Icons.music_note, color: kCyan),
                          title: Tx(a.title ?? 'Audio ${i + 1}',
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          trailing: Tx(fmt(a.duration),
                              style: const TextStyle(color: Colors.white60)),
                          onTap: () => Navigator.pop(context, a),
                        );
                      },
                    ),
    );
  }
}
