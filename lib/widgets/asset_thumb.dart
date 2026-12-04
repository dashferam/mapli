import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

final Map<String, Uint8List> _cache = {};
const _cacheMax = 300;

Future<Uint8List?> _load(String key, Future<AssetEntity?> Function() getAsset, int size) async {
  final k = '$key@$size';
  final hit = _cache[k];
  if (hit != null) return hit;
  final a = await getAsset();
  final d = await a?.thumbnailDataWithSize(ThumbnailSize.square(size), quality: 75);
  if (d != null) {
    if (_cache.length > _cacheMax) _cache.remove(_cache.keys.first);
    _cache[k] = d;
  }
  return d;
}

/// Real thumbnail of a gallery asset. The future is created once per State, so
/// scrolling a long grid never reloads visible cells needlessly.
class AssetThumb extends StatefulWidget {
  final AssetEntity? asset;
  final String? assetId;
  final int size;
  final BoxFit fit;
  const AssetThumb({super.key, this.asset, this.assetId, this.size = 200, this.fit = BoxFit.cover});
  @override
  State<AssetThumb> createState() => _AssetThumbState();
}

class _AssetThumbState extends State<AssetThumb> {
  late Future<Uint8List?> f;
  @override
  void initState() {
    super.initState();
    f = _make();
  }

  Future<Uint8List?> _make() {
    final a = widget.asset;
    if (a != null) return _load(a.id, () async => a, widget.size);
    final id = widget.assetId ?? '';
    if (id.isEmpty) return Future.value(null);
    return _load(id, () => AssetEntity.fromId(id), widget.size);
  }

  @override
  void didUpdateWidget(AssetThumb old) {
    super.didUpdateWidget(old);
    if (old.asset?.id != widget.asset?.id || old.assetId != widget.assetId) {
      f = _make();
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: f,
      builder: (_, s) {
        if (s.data == null) return const ColoredBox(color: Color(0xFF1B1B30));
        return Image.memory(s.data!,
            fit: widget.fit, gaplessPlayback: true, filterQuality: FilterQuality.low);
      },
    );
  }
}
