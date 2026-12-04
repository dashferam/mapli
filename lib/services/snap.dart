import '../models/item.dart';

/// Magnet points of the timeline (ms). Built once when a drag starts and then
/// only searched, so dragging stays cheap.
class SnapPoints {
  final List<int> t;
  SnapPoints(this.t);

  /// The point closest to [v] within [maxMs], or null.
  int? nearest(int v, int maxMs) {
    int? best;
    var bd = maxMs + 1;
    for (final e in t) {
      final d = (e - v).abs();
      if (d < bd) {
        bd = d;
        best = e;
      }
    }
    return best;
  }
}

/// Edges of the other clips, the playhead and zero.
/// While a main-track clip is trimmed, everything after it shifts, so only the
/// playhead, zero and free (unlinked) overlay/text/audio edges are used.
SnapPoints snapPointsFor(Project p, Item it, int playhead) {
  final pts = <int>{0, playhead};
  for (final o in p.items) {
    if (o.id == it.id) continue;
    if (it.isMain && (o.isMain || o.linkId != null)) continue;
    final s = p.startOf(o);
    pts
      ..add(s)
      ..add(s + o.durMs);
  }
  return SnapPoints(pts.toList());
}
