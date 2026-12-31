import '../services/l10n.dart';
import 'package:flutter/material.dart';
import '../models/item.dart';
import '../models/text_fx.dart';
import '../services/editor_controller.dart';
import '../services/overlay_renderer.dart';
import '../theme.dart';
import 'drag_panel.dart';
import 'font_tab.dart';

const _palette = [
  0xFFFFFFFF, 0xFF000000, 0xFFFACC15, 0xFF22D3EE, 0xFF3B82F6, 0xFF8B5CF6,
  0xFFF43F5E, 0xFF22C55E, 0xFFFB923C,
];

/// Opens the text panel as a persistent bottom sheet, so the preview above it
/// stays visible and live. All edits made while it is open are ONE undo step.
/// Selecting an existing text clip edits it, otherwise a new text is added.
PersistentBottomSheetController showTextPanel(ScaffoldState sk, EditorController ctl) {
  final sel = ctl.selected;
  final editing = sel != null && sel.kind == Kind.text;
  ctl.openSession();
  final Item it;
  if (editing) {
    it = sel!;
  } else {
    it = Item(newId(), Kind.text, 'text')
      ..text = 'Text'
      ..inMs = 0
      ..outMs = 3000
      ..oy = .5;
    ctl.addFloatingQuiet(it);
  }
  late final PersistentBottomSheetController pc;
  pc = sk.showBottomSheet(
    (ctx) => _TextPanel(ctl: ctl, item: it, isNew: !editing, onClose: () => pc.close()),
    backgroundColor: kPanel,
    enableDrag: true,
  );
  pc.closed.whenComplete(() {
    final empty = it.text.trim().isEmpty;
    if (empty) ctl.dropItem(it); // nothing typed: no empty clip is left behind
    ctl.closeSession(discard: empty && !editing);
  });
  return pc;
}

class _TextPanel extends StatefulWidget {
  final EditorController ctl;
  final Item item;
  final bool isNew;
  final VoidCallback onClose;
  const _TextPanel(
      {required this.ctl, required this.item, required this.isNew, required this.onClose});
  @override
  State<_TextPanel> createState() => _TextPanelState();
}

class _TextPanelState extends State<_TextPanel> {
  static const _tabs = ['Keyboard', 'Custom style', 'Effects', 'Animation', 'Font'];
  int tab = 0;
  bool _first = true;
  late final TextEditingController tc;

  Item get it => widget.item;
  EditorController get ctl => widget.ctl;

  @override
  void initState() {
    super.initState();
    tc = TextEditingController(text: it.text);
    if (widget.isNew) {
      tc.selection = TextSelection(baseOffset: 0, extentOffset: tc.text.length);
    }
  }

  @override
  void dispose() {
    tc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: DragPanel(
        min: 310,
        child: Column(children: [
          SizedBox(
            height: 42,
            child: Row(children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.keyboard_arrow_down, color: kYellow),
                onPressed: widget.onClose,
              ),
              Expanded(
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (var i = 0; i < _tabs.length; i++) _tabBtn(i),
                ]),
              ),
            ]),
          ),
          const Divider(height: 1, color: Colors.white12),
          Expanded(
            child: ListenableBuilder(listenable: ctl, builder: (_, __) => _body()),
          ),
        ]),
      ),
    );
  }

  Widget _tabBtn(int i) {
    final on = tab == i;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() {
        tab = i;
        _first = false;
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
            border: Border(
                bottom: BorderSide(color: on ? kCyan : Colors.transparent, width: 2))),
        child: Tx(_tabs[i],
            style: TextStyle(
                fontSize: 13,
                fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                color: on ? kCyan : Colors.white70)),
      ),
    );
  }

  Widget _body() {
    switch (tab) {
      case 0:
        return _keyboard();
      case 1:
        return _style();
      case 2:
        return _effects();
      case 3:
        return const Center(
            child: Tx('Animations: coming soon', style: TextStyle(color: Colors.white38)));
      default:
        return FontTab(ctl: ctl, item: it);
    }
  }

  Widget _keyboard() => Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(
          controller: tc,
          autofocus: widget.isNew && _first,
          maxLines: 5,
          minLines: 3,
          style: const TextStyle(fontSize: 18),
          decoration: const InputDecoration(
              hintText: 'Type here...', border: OutlineInputBorder()),
          onChanged: (v) => ctl.touch(() => it.text = v),
        ),
      );

  // basic look (the old text dialog's controls); more options come later
  Widget _style() => SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final col in _palette)
              GestureDetector(
                onTap: () => ctl.touch(() => it.color = col),
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                      color: Color(col),
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: it.color == col ? kCyan : Colors.white24, width: 2)),
                ),
              ),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            const SizedBox(width: 56, child: Tx('Size', style: TextStyle(fontSize: 13))),
            Expanded(
              child: Slider(
                value: it.size.clamp(.03, .3).toDouble(),
                min: .03,
                max: .3,
                activeColor: kCyan,
                onChanged: (v) => ctl.touch(() => it.size = v),
              ),
            ),
            SizedBox(
                width: 32,
                child: Tx((it.size * 100).round().toString(),
                    textAlign: TextAlign.right,
                    style: const TextStyle(fontSize: 12, color: Colors.white60))),
          ]),
          Row(children: [
            const Tx('Bold'),
            Switch(
                value: it.bold,
                activeColor: kCyan,
                onChanged: (v) => ctl.touch(() => it.bold = v)),
          ]),
        ]),
      );

  Widget _effects() => SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Wrap(spacing: 12, runSpacing: 12, children: [
          for (final p in kTextFx) _fxTile(p),
        ]),
      );

  Widget _fxTile(TextFxPreset p) {
    final s = Item('fx_${p.id}', Kind.text, 'text')
      ..text = 'Aa'
      ..size = .16;
    p.apply(s);
    final sel = it.txtFx == p.id;
    return GestureDetector(
      onTap: () => ctl.touch(() {
        p.apply(it);
        it.txtFx = p.id;
      }),
      child: Column(children: [
        Container(
          width: 76,
          height: 76,
          alignment: Alignment.center,
          decoration: BoxDecoration(
              color: kBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: sel ? kCyan : Colors.white24, width: 2)),
          child: OverlayRenderer.textWidget(s, 190),
        ),
        const SizedBox(height: 4),
        Tx(p.label, style: const TextStyle(fontSize: 11)),
      ]),
    );
  }
}
