import 'item.dart';

/// A ready-made text look (a bundle of colour / outline / bloom values).
/// Add a new preset by appending one entry to [kTextFx].
class TextFxPreset {
  final String id, label;
  final void Function(Item) apply;
  TextFxPreset(this.id, this.label, this.apply);
}

final List<TextFxPreset> kTextFx = [
  TextFxPreset('none', 'None', (it) {
    it.strokeW = 0;
    it.glow = 0;
  }),
  // purple text, white outline, purple bloom
  TextFxPreset('violet_bloom', 'Violet Bloom', (it) {
    it.color = 0xFF8B5CF6;
    it.strokeColor = 0xFFFFFFFF;
    it.strokeW = .045;
    it.glowColor = 0xFFA855F7;
    it.glow = 1;
    it.bold = true;
  }),
];
