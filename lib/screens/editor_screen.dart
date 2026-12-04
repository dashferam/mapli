import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import '../models/item.dart';
import '../services/editor_controller.dart';
import '../services/media_service.dart';
import '../theme.dart';
import '../services/font_registry.dart';
import '../services/music_player.dart';
import 'remove_bg_page.dart';
import '../widgets/music_panel.dart';
import '../widgets/preview_view.dart';
import '../widgets/progress_line.dart';
import '../widgets/text_panel.dart';
import '../widgets/timeline_view.dart';
import '../widgets/tool_sheets.dart';
import '../widgets/export_settings_sheet.dart';
import 'export_dialog.dart';
import 'picker_screen.dart';

class Tool {
  final IconData icon;
  final String name;
  const Tool(this.icon, this.name);
}

const mainTools = [
  Tool(Icons.emoji_emotions_outlined, 'Stickers'),
  Tool(Icons.tune, 'Adjust'),
  Tool(Icons.filter_vintage_outlined, 'Filters'),
  Tool(Icons.crop_free, 'Aspect ratio'),
  Tool(Icons.auto_awesome, 'Effects'),
  Tool(Icons.layers_outlined, 'Overlay'),
  Tool(Icons.title, 'Text'),
  Tool(Icons.music_note, 'Audio'),
  Tool(Icons.content_cut, 'Edit'),
];

// No AI tools, by design.
const editTools = [
  Tool(Icons.vertical_split, 'Split'),
  Tool(Icons.pause_circle_outline, 'Freeze'),
  Tool(Icons.auto_fix_high, 'Remove BG'),
  Tool(Icons.animation, 'Animations'),
  Tool(Icons.auto_awesome, 'Effects'),
  Tool(Icons.delete_outline, 'Delete'),
  Tool(Icons.crop, 'Crop'),
  Tool(Icons.copy, 'Duplicate'),
  Tool(Icons.swap_horiz, 'Replace'),
  Tool(Icons.layers_outlined, 'Overlay'),
  Tool(Icons.tune, 'Adjust'),
  Tool(Icons.filter_vintage_outlined, 'Filters'),
  Tool(Icons.opacity, 'Opacity'),
  Tool(Icons.transform, 'Transform'),
  Tool(Icons.circle_outlined, 'Mask'),
  Tool(Icons.link, 'Link'),
];

class EditorPage extends StatefulWidget {
  final Project project;
  const EditorPage({super.key, required this.project});
  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  late final EditorController ctl;
  bool inEdit = false;
  final _sk = GlobalKey<ScaffoldState>();
  PersistentBottomSheetController? _panel;
  final music = MusicPlayer();

  @override
  void initState() {
    super.initState();
    ctl = EditorController(widget.project);
    ctl.engine.refresh();
    music.loadImports();
    ctl.engine.addListener(_syncMusic);
    // user-added fonts used by saved texts: load them, then redraw the preview
    FontRegistry.preload(widget.project.items).then((_) {
      if (mounted) ctl.refreshUi();
    });
  }

  // the timeline and the music preview never play together
  void _syncMusic() {
    if (ctl.engine.playing && music.playing.value) music.pause();
  }

  void _openMusic() => showMusicPanel(context, ctl, music);

  void _text() {
    if (_panel != null) return;
    final sk = _sk.currentState;
    if (sk == null) return;
    final pc = showTextPanel(sk, ctl);
    _panel = pc;
    pc.closed.whenComplete(() => _panel = null);
  }

  @override
  void dispose() {
    ctl.engine.removeListener(_syncMusic);
    music.dispose();
    ctl.save();
    ctl.dispose();
    super.dispose();
  }

  Future<List<AssetEntity>?> _pick({bool single = false}) {
    ctl.engine.pause();
    return Navigator.push<List<AssetEntity>>(
        context, MaterialPageRoute(builder: (_) => PickerPage(single: single)));
  }

  Future<void> _addMain() async {
    final l = await _pick();
    if (l == null || l.isEmpty) return;
    final items = <Item>[];
    for (final a in l) {
      final it = await MediaService.toItem(a, 'main');
      if (it != null) items.add(it);
    }
    ctl.addMain(items);
  }

  Future<void> _overlay() async {
    final l = await _pick();
    if (l == null || l.isEmpty) return;
    for (final a in l) {
      final it = await MediaService.toItem(a, 'overlay');
      if (it != null) ctl.addFloating(it);
    }
  }

  Future<void> _replace() async {
    final src = ctl.selected;
    if (src == null || !src.isVisual) {
      snack(context, 'Select a video or photo clip first');
      return;
    }
    final l = await _pick(single: true);
    if (l == null || l.isEmpty) return;
    final it = await MediaService.toItem(l.first, src.track);
    if (it != null) ctl.replace(src, it);
  }

  Future<void> _removeBg() async {
    final it = ctl.selected;
    if (it == null || it.kind != Kind.photo) {
      snack(context, 'Select a photo or a freeze frame first');
      return;
    }
    ctl.engine.pause();
    final out = await Navigator.push<String>(
        context, MaterialPageRoute(builder: (_) => RemoveBgPage(path: it.path)));
    if (out == null || !mounted) return;
    // the cut-out is a new PNG; the original photo file is never touched
    ctl.commit(() {
      it.path = out;
      it.assetId = '';
    });
  }

  Future<void> _freeze() async {
    final err = await ctl.freeze();
    if (!mounted) return;
    if (err != null) snack(context, err);
  }

  void _res(String? err) {
    if (err != null) snack(context, err);
  }

  void _tool(String n) {
    ctl.engine.pause();
    switch (n) {
      case 'Stickers': showStickers(context, ctl); break;
      case 'Adjust': showAdjust(context, ctl); break;
      case 'Filters': showFilters(context, ctl); break;
      case 'Aspect ratio': showAspect(context, ctl); break;
      case 'Effects': showEffects(context, ctl); break;
      case 'Overlay': _overlay(); break;
      case 'Text': _text(); break;
      case 'Audio': showAudio(context, ctl); break;
      case 'Edit': setState(() => inEdit = true); break;
      case 'Split': _res(ctl.split()); break;
      case 'Freeze': _freeze(); break;
      case 'Remove BG': _removeBg(); break;
      case 'Animations': showAnimations(context, ctl); break;
      case 'Delete': _res(ctl.delete()); break;
      case 'Crop': showCrop(context, ctl); break;
      case 'Duplicate': _res(ctl.duplicate()); break;
      case 'Replace': _replace(); break;
      case 'Opacity': showOpacity(context, ctl); break;
      case 'Transform': showTransform(context, ctl); break;
      case 'Mask': showMask(context, ctl); break;
      case 'Link': _res(ctl.toggleLink()); break;
    }
  }

  Future<void> _export() async {
    _panel?.close();
    ctl.engine.pause();
    if (ctl.project.main.isEmpty) {
      snack(context, 'Add a clip first');
      return;
    }
    await ctl.save();
    if (!mounted) return;
    await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => ExportDialog(project: ctl.project));
  }

  @override
  Widget build(BuildContext context) {
    final tools = inEdit ? editTools : mainTools;
    final eng = ctl.engine;
    return Scaffold(
      key: _sk,
      body: Stack(fit: StackFit.expand, children: [
        SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(children: [
              IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
              const Spacer(),
              IconButton(
                  icon: const Icon(Icons.settings),
                  onPressed: () {
                    _panel?.close();
                    showExportSettings(context, ctl.project);
                  }),
              const SizedBox(width: 4),
              GestureDetector(
                onTap: _export,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                  decoration: BoxDecoration(gradient: kGrad, borderRadius: BorderRadius.circular(10)),
                  child: const Text('Export', style: TextStyle(fontWeight: FontWeight.w600)),
                ),
              ),
            ]),
          ),
          Expanded(child: PreviewView(ctl: ctl)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ProgressLine(engine: eng),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              SizedBox(
                width: 110,
                child: ValueListenableBuilder<int>(
                  valueListenable: eng.time,
                  builder: (_, t, __) => AnimatedBuilder(
                    animation: ctl,
                    builder: (_, __) => Text('${fmtMs(t)} / ${fmtMs(ctl.project.totalMs)}',
                        style: const TextStyle(color: Colors.white60)),
                  ),
                ),
              ),
              const Spacer(),
              AnimatedBuilder(
                animation: eng,
                builder: (_, __) => IconButton(
                  iconSize: 36,
                  icon: Icon(eng.playing ? Icons.pause : Icons.play_arrow),
                  onPressed: eng.toggle,
                ),
              ),
              const Spacer(),
              AnimatedBuilder(
                animation: ctl,
                builder: (_, __) => SizedBox(
                  width: 110,
                  child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    GestureDetector(
                        onTap: ctl.canUndo ? ctl.undo : null,
                        child: Icon(Icons.undo,
                            color: ctl.canUndo ? Colors.white70 : Colors.white24)),
                    const SizedBox(width: 16),
                    GestureDetector(
                        onTap: ctl.canRedo ? ctl.redo : null,
                        child: Icon(Icons.redo,
                            color: ctl.canRedo ? Colors.white70 : Colors.white24)),
                  ]),
                ),
              ),
            ]),
          ),
          SizedBox(height: 168, child: TimelineView(ctl: ctl, onAddMain: _addMain)),
          Container(
            height: 78,
            color: kPanel,
            child: Row(children: [
              if (inEdit)
                GestureDetector(
                  onTap: () => setState(() => inEdit = false),
                  child: Container(
                    width: 30,
                    height: 44,
                    margin: const EdgeInsets.only(left: 6),
                    decoration: BoxDecoration(
                        color: Colors.white10, borderRadius: BorderRadius.circular(8)),
                    child: const Icon(Icons.chevron_left, color: kYellow),
                  ),
                ),
              Expanded(
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: tools.length,
                  itemBuilder: (_, i) {
                    final t = tools[i];
                    return InkWell(
                      onTap: () => _tool(t.name),
                      child: SizedBox(
                        width: 78,
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Icon(t.icon, size: 26),
                          const SizedBox(height: 5),
                          Text(t.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11)),
                        ]),
                      ),
                    );
                  },
                ),
              ),
            ]),
          ),
        ]),
      ),
        // small round music bubble in the corner
        Positioned(
          right: 12,
          top: MediaQuery.of(context).padding.top + 56,
          child: MusicBubble(music: music, onTap: _openMusic),
        ),
      ]),
    );
  }
}
