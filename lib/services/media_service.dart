import 'package:photo_manager/photo_manager.dart';
import '../models/item.dart';

class MediaService {
  /// Asks for storage/media permission (READ_MEDIA_* on Android 13+,
  /// READ_EXTERNAL_STORAGE on older versions; photo_manager picks the right one).
  static Future<bool> request(RequestType type) async {
    final ps = await PhotoManager.requestPermissionExtend(
        requestOption: PermissionRequestOption(
            androidPermission:
                AndroidPermission(type: type, mediaLocation: false)));
    return ps.hasAccess;
  }

  static Future<Item?> toItem(AssetEntity a, String track,
      {int photoMs = 3000}) async {
    final f = await a.originFile;
    if (f == null) return null;
    final isVid = a.type == AssetType.video;
    final it = Item(newId(), isVid ? Kind.video : Kind.photo, track);
    it.path = f.path;
    it.assetId = a.id;
    it.w = a.orientatedWidth;
    it.h = a.orientatedHeight;
    if (isVid) {
      it.srcDurMs = a.duration * 1000;
      it.inMs = 0;
      it.outMs = it.srcDurMs;
    } else {
      it.inMs = 0;
      it.outMs = photoMs;
    }
    return it;
  }

  static Future<Item?> audioItem(AssetEntity a) async {
    final f = await a.originFile;
    if (f == null) return null;
    final it = Item(newId(), Kind.audio, 'audio');
    it.path = f.path;
    it.assetId = a.id;
    it.name = a.title ?? 'Audio';
    it.srcDurMs = a.duration * 1000;
    it.inMs = 0;
    it.outMs = it.srcDurMs;
    return it;
  }
}

/// Lazy, paged reader of one media type.
class MediaPager {
  final RequestType type;
  MediaPager(this.type);
  static const pageSize = 80;

  AssetPathEntity? _path;
  int _page = 0;
  bool end = false, loading = false, ready = false;
  final List<AssetEntity> items = [];

  Future<void> init() async {
    final paths = await PhotoManager.getAssetPathList(type: type, onlyAll: true);
    _path = paths.isEmpty ? null : paths.first;
    ready = true;
    if (_path == null) end = true;
  }

  /// returns true if new items were added
  Future<bool> loadMore() async {
    if (end || loading || _path == null) return false;
    loading = true;
    try {
      final list = List<AssetEntity>.of(
          await _path!.getAssetListPaged(page: _page, size: pageSize));
      _page++;
      if (list.length < pageSize) end = true;
      if (type == RequestType.video) {
        list.removeWhere((e) => e.duration <= 0);
      }
      items.addAll(list);
      return list.isNotEmpty;
    } finally {
      loading = false;
    }
  }
}
