import 'item.dart';

/// 3x3 colour matrix + offset (0..1). Used both for the live preview
/// (ColorFilter.matrix) and for FFmpeg (eq / colorchannelmixer) so they match.
class Aff {
  final List<double> m;
  final List<double> o;
  const Aff(this.m, this.o);
  static const ident = Aff([1, 0, 0, 0, 1, 0, 0, 0, 1], [0, 0, 0]);

  /// apply this first, then [b]
  Aff then(Aff b) {
    final r = List<double>.filled(9, 0);
    final ro = List<double>.filled(3, 0);
    for (var i = 0; i < 3; i++) {
      for (var j = 0; j < 3; j++) {
        var s = 0.0;
        for (var k = 0; k < 3; k++) {
          s += b.m[i * 3 + k] * m[k * 3 + j];
        }
        r[i * 3 + j] = s;
      }
      var so = b.o[i];
      for (var k = 0; k < 3; k++) {
        so += b.m[i * 3 + k] * o[k];
      }
      ro[i] = so;
    }
    return Aff(r, ro);
  }

  List<double> matrix() => [
        m[0], m[1], m[2], 0, o[0] * 255,
        m[3], m[4], m[5], 0, o[1] * 255,
        m[6], m[7], m[8], 0, o[2] * 255,
        0, 0, 0, 1, 0,
      ];
}

const _id3 = <double>[1, 0, 0, 0, 1, 0, 0, 0, 1];

List<double> mulM(List<double> a, List<double> b) {
  final r = List<double>.filled(9, 0);
  for (var i = 0; i < 3; i++) {
    for (var j = 0; j < 3; j++) {
      var s = 0.0;
      for (var k = 0; k < 3; k++) {
        s += a[i * 3 + k] * b[k * 3 + j];
      }
      r[i * 3 + j] = s;
    }
  }
  return r;
}

List<double> diagM(double r, double g, double b) => [r, 0, 0, 0, g, 0, 0, 0, b];

List<double> satM(double s) {
  const wr = .299, wg = .587, wb = .114;
  return [
    wr * (1 - s) + s, wg * (1 - s), wb * (1 - s),
    wr * (1 - s), wg * (1 - s) + s, wb * (1 - s),
    wr * (1 - s), wg * (1 - s), wb * (1 - s) + s,
  ];
}

class FilterDef {
  final String id, name;
  final List<double> m;
  const FilterDef(this.id, this.name, this.m);
}

// Original colour grades (pure maths, no third-party assets).
final List<FilterDef> kFilters = [
  const FilterDef('none', 'Original', _id3),
  FilterDef('mono', 'Mono', satM(0)),
  FilterDef('noir', 'Noir', mulM(diagM(.85, .85, .9), satM(0))),
  const FilterDef('sepia', 'Sepia',
      [.393, .769, .189, .349, .686, .168, .272, .534, .131]),
  FilterDef('cool', 'Cool', diagM(.88, 1, 1.18)),
  FilterDef('warm', 'Warm', diagM(1.15, 1, .85)),
  FilterDef('vivid', 'Vivid', satM(1.6)),
  FilterDef('fade', 'Fade', mulM(diagM(1, 1, 1.03), satM(.55))),
  FilterDef('mint', 'Mint', mulM(diagM(.88, 1.1, 1.05), satM(1.1))),
  FilterDef('dusk', 'Dusk', mulM(diagM(1.1, .92, 1.2), satM(1.1))),
  FilterDef('peach', 'Peach', mulM(diagM(1.15, 1.02, .93), satM(1.15))),
  const FilterDef('cyber', 'Cyber',
      [.75, 0, .35, 0, 1.0, .25, .15, .1, 1.25]),
];

FilterDef filterById(String id) =>
    kFilters.firstWhere((f) => f.id == id, orElse: () => kFilters.first);

const kEffects = [
  ['none', 'None'],
  ['blur', 'Blur'],
  ['vignette', 'Vignette'],
  ['negative', 'Negative'],
  ['shake', 'Shake'],
];
class FxDef {
  final String id, name, cat;
  const FxDef(this.id, this.name, this.cat);
}

/// Built-in (Mapli) effects: pure maths, work in preview AND export.
const kFxDefs = [
  FxDef('blur', 'Blur', 'Basic'),
  FxDef('vignette', 'Vignette', 'Basic'),
  FxDef('negative', 'Negative', 'Basic'),
  FxDef('shake', 'Shake', 'Motion'),
  FxDef('zoompunch', 'Zoom Punch', 'Motion'),
  FxDef('flash', 'Flash', 'Light'),
];
const kFxCats = ['Trending', 'Basic', 'Motion', 'Light'];

const kAnims = [
  ['none', 'None'],
  ['fade', 'Fade'],
  ['zoom', 'Zoom'],
];
const kMasks = [
  ['none', 'None'],
  ['circle', 'Circle'],
  ['rect', 'Frame'],
  ['cinema', 'Cinema'],
  ['tall', 'Tall'],
];

bool _isId(List<double> m) {
  for (var i = 0; i < 9; i++) {
    if ((m[i] - _id3[i]).abs() > 1e-4) return false;
  }
  return true;
}

bool hasEq(Item it) =>
    it.brightness != 0 || it.contrast != 1 || it.saturation != 1;

List<double> mixOf(Item it) {
  var m = mulM(diagM(1 + .2 * it.warmth, 1, 1 - .2 * it.warmth),
      filterById(it.filter).m);
  if (it.isMain && it.opacity < 1) m = mulM(diagM(it.opacity, it.opacity, it.opacity), m);
  return m;
}

bool hasMix(Item it) => !_isId(mixOf(it));

bool hasColor(Item it) => hasEq(it) || hasMix(it);

/// Full colour transform for the preview.
Aff previewAff(Item it) {
  final c = it.contrast;
  final b = 0.5 - 0.5 * c + it.brightness;
  var a = Aff([c, 0, 0, 0, c, 0, 0, 0, c], [b, b, b])
      .then(Aff(satM(it.saturation), const [0, 0, 0]))
      .then(Aff(mixOf(it), const [0, 0, 0]));
  if (it.effect == 'negative') {
    a = a.then(const Aff([-1, 0, 0, 0, -1, 0, 0, 0, -1], [1, 1, 1]));
  }
  return a;
}

String _f(double v) => v.clamp(-2.0, 2.0).toStringAsFixed(4);

String? eqFilter(Item it) => hasEq(it)
    ? 'eq=brightness=${_f(it.brightness)}:contrast=${_f(it.contrast)}:saturation=${_f(it.saturation)}'
    : null;

String? mixFilter(Item it) {
  if (!hasMix(it)) return null;
  final m = mixOf(it);
  const k = ['rr', 'rg', 'rb', 'gr', 'gg', 'gb', 'br', 'bg', 'bb'];
  return 'colorchannelmixer=${List.generate(9, (i) => '${k[i]}=${_f(m[i])}').join(':')}';
}
