import 'drag_panel.dart';
import '../services/l10n.dart';
import 'package:flutter/material.dart';
import 'anim_sheet.dart';
import 'package:photo_manager/photo_manager.dart';
import '../models/fx.dart';
import '../models/item.dart';
import '../screens/picker_screen.dart';
import '../services/editor_controller.dart';
import '../services/media_service.dart';
import '../theme.dart';
import 'asset_thumb.dart';

Future<void> _sheet(BuildContext c, EditorController ctl, Widget Function(BuildContext) b,
    {double? height, double? drag}) {
  return showModalBottomSheet(
    context: c,
    backgroundColor: kPanel,
    isScrollControlled: true,
    barrierColor: Colors.black26,
    builder: (ctx) {
      final body = ListenableBuilder(listenable: ctl, builder: (ctx, _) => b(ctx));
      return SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              16, drag == null ? 12 : 0, 16, 12 + MediaQuery.of(ctx).viewInsets.bottom),
          child: drag == null
              ? SingleChildScrollView(child: body)
              : DragPanel(min: drag, child: body),
        ),
      );
    },
  );
}

Widget _title(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Tx(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)));

Widget _slider(EditorController ctl, String label, double v, double min, double max,
    void Function(double) set,
    {String Function(double)? show}) {
  return Row(children: [
    SizedBox(width: 86, child: Tx(label, style: const TextStyle(fontSize: 13))),
    Expanded(
      child: Slider(
        value: v.clamp(min, max).toDouble(),
        min: min,
        max: max,
        activeColor: kCyan,
        onChangeStart: (_) => ctl.begin(),
        onChanged: (x) => ctl.touch(() => set(x)),
      ),
    ),
    SizedBox(
        width: 44,
        child: Tx(show != null ? show(v) : v.toStringAsFixed(2),
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 12, color: Colors.white60))),
  ]);
}

Widget _chips(List<List<String>> opts, String cur, void Function(String) on) => Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final o in opts)
          ChoiceChip(
            label: Tx(o[1]),
            selected: cur == o[0],
            selectedColor: alpha(kPurple, .6),
            onSelected: (_) => on(o[0]),
          ),
      ],
    );

/// Selected item, or the main clip under the playhead (and selects it).
Item? target(BuildContext c, EditorController ctl,
    {bool visual = false, bool mainOnly = false, bool anim = false}) {
  var it = ctl.selected;
  if (it == null) {
    it = ctl.project.mainAt(ctl.now);
    if (it != null) ctl.select(it.id);
  }
  if (it == null) {
    snack(c, 'Add a clip first');
    return null;
  }
  if (it.kind == Kind.audio) {
    snack(c, 'Select a video, photo, text or sticker');
    return null;
  }
  if (visual && !it.isVisual) {
    snack(c, 'This tool works on videos and photos');
    return null;
  }
  if (mainOnly && !it.isMain) {
    snack(c, 'This tool works on main-track clips');
    return null;
  }
  return it;
}

// ---------------------------------------------------------------- Adjust
void showAdjust(BuildContext c, EditorController ctl) {
  final it = target(c, ctl, visual: true);
  if (it == null) return;
  _sheet(c, ctl, (_) => Column(mainAxisSize: MainAxisSize.min, children: [
        _title('Adjust'),
        _slider(ctl, 'Brightness', it.brightness, -.5, .5, (v) => it.brightness = v,
            show: (v) => (v * 100).round().toString()),
        _slider(ctl, 'Contrast', it.contrast, .5, 1.6, (v) => it.contrast = v),
        _slider(ctl, 'Saturation', it.saturation, 0, 2, (v) => it.saturation = v),
        _slider(ctl, 'Warmth', it.warmth, -1, 1, (v) => it.warmth = v,
            show: (v) => (v * 100).round().toString()),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
              onPressed: () => ctl.commit(() {
                    it.brightness = 0;
                    it.contrast = 1;
                    it.saturation = 1;
                    it.warmth = 0;
                  }),
              child: const Tx('Reset')),
        ),
      ]));
}

// --------------------------------------------------------------- Filters
void showFilters(BuildContext c, EditorController ctl) {
  final it = target(c, ctl, visual: true);
  if (it == null) return;
  _sheet(c, ctl, (_) => Column(mainAxisSize: MainAxisSize.min, children: [
        _title('Filters'),
        SizedBox(
          height: 104,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: kFilters.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (_, i) {
              final f = kFilters[i];
              final sel = it.filter == f.id;
              return GestureDetector(
                onTap: () => ctl.commit(() => it.filter = f.id),
                child: Column(children: [
                  Container(
                    width: 70,
                    height: 70,
                    decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: sel ? kCyan : Colors.transparent, width: 2)),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: ColorFiltered(
                        colorFilter: ColorFilter.matrix(
                            Aff(f.m, const [0, 0, 0]).matrix()),
                        child: AssetThumb(assetId: it.assetId, size: 140),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Tx(f.name, style: const TextStyle(fontSize: 11)),
                ]),
              );
            },
          ),
        ),
      ]));
}

// --------------------------------------------------------------- Opacity
void showOpacity(BuildContext c, EditorController ctl) {
  final it = target(c, ctl);
  if (it == null) return;
  _sheet(c, ctl, (_) => Column(mainAxisSize: MainAxisSize.min, children: [
        _title('Opacity'),
        _slider(ctl, 'Opacity', it.opacity, 0, 1, (v) => it.opacity = v,
            show: (v) => '${(v * 100).round()}%'),
      ]));
}

// ------------------------------------------------------------------ Crop
void showCrop(BuildContext c, EditorController ctl) {
  final it = target(c, ctl, visual: true);
  if (it == null) return;
  _sheet(c, ctl, (_) => Column(mainAxisSize: MainAxisSize.min, children: [
        _title('Crop'),
        _slider(ctl, 'Left', it.cropL, 0, .45, (v) => it.cropL = v,
            show: (v) => '${(v * 100).round()}%'),
        _slider(ctl, 'Right', it.cropR, 0, .45, (v) => it.cropR = v,
            show: (v) => '${(v * 100).round()}%'),
        _slider(ctl, 'Top', it.cropT, 0, .45, (v) => it.cropT = v,
            show: (v) => '${(v * 100).round()}%'),
        _slider(ctl, 'Bottom', it.cropB, 0, .45, (v) => it.cropB = v,
            show: (v) => '${(v * 100).round()}%'),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
              onPressed: () => ctl.commit(() {
                    it.cropL = it.cropR = it.cropT = it.cropB = 0;
                  }),
              child: const Tx('Reset')),
        ),
      ]));
}

// ------------------------------------------------------------- Transform
void showTransform(BuildContext c, EditorController ctl) {
  final it = target(c, ctl, visual: true);
  if (it == null) return;
  _sheet(c, ctl, (_) => Column(mainAxisSize: MainAxisSize.min, children: [
        _title('Transform'),
        Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          _tb(Icons.rotate_90_degrees_cw, 'Rotate', () => ctl.commit(() => it.rot = (it.rot + 1) % 4)),
          _tb(Icons.flip, 'Flip H', () => ctl.commit(() => it.flipH = !it.flipH),
              on: it.flipH),
          _tb(Icons.flip, 'Flip V', () => ctl.commit(() => it.flipV = !it.flipV),
              on: it.flipV, turns: 1),
          if (it.isMain)
            _tb(Icons.fit_screen, 'Fill', () => ctl.commit(() => it.fill = !it.fill),
                on: it.fill),
        ]),
        if (it.isMain)
          _slider(ctl, 'Scale', it.scale, .5, 2.5, (v) => it.scale = v,
              show: (v) => '${(v * 100).round()}%'),
      ]));
}

Widget _tb(IconData i, String l, VoidCallback f, {bool on = false, int turns = 0}) =>
    GestureDetector(
      onTap: f,
      child: Column(children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
              color: on ? alpha(kPurple, .7) : Colors.white10,
              borderRadius: BorderRadius.circular(12)),
          child: RotatedBox(quarterTurns: turns, child: Icon(i)),
        ),
        const SizedBox(height: 4),
        Tx(l, style: const TextStyle(fontSize: 11)),
      ]),
    );

// ------------------------------------------------------------------ Mask
void showMask(BuildContext c, EditorController ctl) {
  final it = target(c, ctl, visual: true, mainOnly: true);
  if (it == null) return;
  _sheet(c, ctl, (_) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title('Mask'),
        _chips(kMasks, it.mask, (v) => ctl.commit(() => it.mask = v)),
        const SizedBox(height: 6),
        const Tx('Circle mask is slow to export (see README).',
            style: TextStyle(fontSize: 11, color: Colors.white38)),
      ]));
}

// ------------------------------------------------------------- Animations
void showAnimations(BuildContext c, EditorController ctl) {
  final it = target(c, ctl);
  if (it == null) return;
  _sheet(c, ctl, (_) => AnimSheet(ctl, it), drag: 318);
}

// --------------------------------------------------------------- Effects
void showEffects(BuildContext c, EditorController ctl) {
  final it = target(c, ctl, visual: true, mainOnly: true);
  if (it == null) return;
  _sheet(
      c,
      ctl,
      (_) => SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _title('Effects'),
            _chips(kEffects, it.effect, (v) => ctl.commit(() => it.effect = v)),
          ])),
      drag: 170);
}

// ---------------------------------------------------------- Aspect ratio
void showAspect(BuildContext c, EditorController ctl) {
  _sheet(c, ctl, (_) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title('Aspect ratio'),
        _chips([for (final a in kAspects) [a.id, a.label]], ctl.project.aspect,
            (v) => ctl.commit(() => ctl.project.aspect = v)),
      ]));
}

// ------------------------------------------------------------------ Text
const _palette = [
  0xFFFFFFFF, 0xFF000000, 0xFFFACC15, 0xFF22D3EE, 0xFF3B82F6, 0xFF8B5CF6,
  0xFFF43F5E, 0xFF22C55E, 0xFFFB923C,
];

void showText(BuildContext c, EditorController ctl) {
  var it = ctl.selected;
  final editing = it != null && it.kind == Kind.text;
  final draft = editing ? it! : (Item(newId(), Kind.text, 'text')..text = '');
  if (!editing) {
    draft.inMs = 0;
    draft.outMs = 3000;
  }
  final tc = TextEditingController(text: draft.text);
  _sheet(c, ctl, (ctx) => Column(mainAxisSize: MainAxisSize.min, children: [
        _title(editing ? 'Edit text' : 'Add text'),
        TextField(
          controller: tc,
          autofocus: true,
          maxLines: 3,
          minLines: 1,
          decoration: const InputDecoration(hintText: 'Type here...', border: OutlineInputBorder()),
          onChanged: (v) {
            draft.text = v;
            if (editing) ctl.touch(() {});
          },
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, children: [
          for (final col in _palette)
            GestureDetector(
              onTap: () {
                draft.color = col;
                ctl.touch(() {});
              },
              child: Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                    color: Color(col),
                    shape: BoxShape.circle,
                    border: Border.all(
                        color: draft.color == col ? kCyan : Colors.white24, width: 2)),
              ),
            ),
        ]),
        _slider(ctl, 'Size', draft.size, .03, .3, (v) {
          draft.size = v;
        }, show: (v) => (v * 100).round().toString()),
        Row(children: [
          const Tx('Bold'),
          Switch(
              value: draft.bold,
              activeColor: kCyan,
              onChanged: (v) {
                draft.bold = v;
                ctl.touch(() {});
              }),
          const Spacer(),
          if (!editing)
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: kBlue, foregroundColor: Colors.white),
              onPressed: () {
                if (draft.text.trim().isEmpty) return;
                draft.oy = .5;
                ctl.addFloating(draft);
                Navigator.pop(ctx);
              },
              child: const Tx('Add'),
            ),
          if (editing)
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Tx('Done')),
        ]),
      ]));
}

// -------------------------------------------------------------- Stickers
const _emoji = [
  '😀', '😂', '😍', '😎', '🥳', '😭', '😡', '🤔', '👍', '👏', '🙏', '💪',
  '❤️', '🔥', '⭐', '✨', '🎉', '🎵', '🎬', '📷', '💯', '👑', '🌈', '☀️',
  '🌙', '⚡', '🍕', '🍔', '☕', '🎂', '🐶', '🐱', '🦋', '🌹', '🚀', '✅',
  '❌', '➡️', '⬅️', '⬆️',
];

void showStickers(BuildContext c, EditorController ctl) {
  _sheet(c, ctl, (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title('Stickers'),
        GridView.count(
          crossAxisCount: 8,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (final e in _emoji)
              InkWell(
                onTap: () {
                  final it = Item(newId(), Kind.sticker, 'text')
                    ..text = e
                    ..size = .16
                    ..inMs = 0
                    ..outMs = 3000;
                  ctl.addFloating(it);
                  Navigator.pop(ctx);
                },
                child: Center(child: Tx(e, style: const TextStyle(fontSize: 26))),
              ),
          ],
        ),
      ]));
}

// ----------------------------------------------------------------- Audio
void showAudio(BuildContext c, EditorController ctl) {
  final sel = ctl.selected;
  final volTarget = sel != null && (sel.kind == Kind.audio || (sel.isMain && sel.kind == Kind.video))
      ? sel
      : null;
  _sheet(c, ctl, (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title('Audio'),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.library_music, color: kCyan),
          title: const Tx('Add audio from phone'),
          onTap: () async {
            Navigator.pop(ctx);
            final a = await Navigator.push<AssetEntity>(
                c, MaterialPageRoute(builder: (_) => const AudioPickerPage()));
            if (a == null) return;
            final it = await MediaService.audioItem(a);
            if (it != null) ctl.addFloating(it);
          },
        ),
        if (volTarget != null) ...[
          _slider(ctl, 'Volume', volTarget.volume, 0, 2, (v) => volTarget.volume = v,
              show: (v) => '${(v * 100).round()}%'),
          if (volTarget.kind == Kind.video)
            TextButton.icon(
                onPressed: () => ctl.commit(() => volTarget.volume = volTarget.volume == 0 ? 1 : 0),
                icon: Icon(volTarget.volume == 0 ? Icons.volume_up : Icons.volume_off),
                label: Tx(volTarget.volume == 0 ? 'Unmute clip' : 'Mute clip')),
        ] else
          const Tx('Select a video clip or an audio track to change its volume.',
              style: TextStyle(fontSize: 12, color: Colors.white38)),
      ]));
}
