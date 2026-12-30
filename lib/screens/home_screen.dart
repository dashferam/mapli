import 'settings.dart';
import '../services/l10n.dart';
import 'package:flutter/material.dart';
import '../models/item.dart';
import '../services/media_service.dart';
import '../services/project_store.dart';
import '../theme.dart';
import '../widgets/asset_thumb.dart';
import 'editor_screen.dart';
import 'picker_screen.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int tab = 0;
  List<Project> projects = [];
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final l = await ProjectStore.list();
    if (mounted) {
      setState(() {
        projects = l;
        loaded = true;
      });
    }
  }

  Future<void> _newVideo() async {
    final picked = await Navigator.push<List<dynamic>>(
        context, MaterialPageRoute(builder: (_) => const PickerPage()));
    if (picked == null || picked.isEmpty || !mounted) return;
    showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator(color: kCyan)));
    final items = <Item>[];
    for (final a in picked) {
      final it = await MediaService.toItem(a, 'main');
      if (it != null) items.add(it);
    }
    if (!mounted) return;
    Navigator.pop(context); // progress dialog
    if (items.isEmpty) {
      snack(context, 'Could not read the selected files');
      return;
    }
    final d = DateTime.now();
    final p = Project(newId(), 'Project ${d.day}/${d.month} ${d.hour}:${d.minute.toString().padLeft(2, '0')}',
        d.millisecondsSinceEpoch, items);
    await ProjectStore.save(p);
    await _open(p);
  }

  Future<void> _open(Project p) async {
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => EditorPage(project: p)));
    _reload();
  }

  Future<void> _delete(Project p) async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              backgroundColor: kPanel,
              title: const Tx('Delete project?'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Tx('Cancel')),
                TextButton(onPressed: () => Navigator.pop(c, true), child: const Tx('Delete')),
              ],
            ));
    if (ok == true) {
      await ProjectStore.delete(p.id);
      _reload();
    }
  }

  Widget _home() => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: const [
            Icon(Icons.eco, color: kYellow, size: 30),
            SizedBox(width: 8),
            Tx('Mapli', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
          ]),
          const Spacer(),
          const Tx('Get started',
              style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: _newVideo,
            child: Container(
              height: 120,
              width: double.infinity,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), gradient: kGrad),
              child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.add_circle, size: 40),
                SizedBox(height: 8),
                Tx('New video', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              ]),
            ),
          ),
          const SizedBox(height: 60),
        ]),
      );

  Widget _projects() {
    if (!loaded) return const Center(child: CircularProgressIndicator(color: kCyan));
    if (projects.isEmpty) {
      return const Center(child: Tx('No projects yet', style: TextStyle(color: Colors.white54)));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: projects.length,
      itemBuilder: (_, i) {
        final p = projects[i];
        final n = p.main.length;
        return Card(
          color: alpha(kPanel, .9),
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            contentPadding: const EdgeInsets.all(8),
            leading: SizedBox(
              width: 64,
              height: 64,
              child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: AssetThumb(assetId: p.thumbAssetId, size: 128)),
            ),
            title: Tx(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Tx('${fmtMs(p.totalMs)}  •  $n clip${n == 1 ? '' : 's'}',
                style: const TextStyle(color: Colors.white54)),
            trailing: IconButton(
                icon: const Icon(Icons.delete_outline), onPressed: () => _delete(p)),
            onTap: () => _open(p),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1D4ED8), kPurple, kBg],
            stops: [0, .45, .85],
          ),
        ),
        child: SafeArea(
            child: Stack(children: [
          tab == 0 ? _home() : _projects(),
          if (tab == 0) Positioned(top: 4, right: 4, child: settingsButton(context)),
        ])),
      ),
      bottomNavigationBar: ValueListenableBuilder(
        valueListenable: L.rev,
        builder: (_, __, ___) => NavigationBar(
        backgroundColor: kPanel,
        indicatorColor: alpha(kPurple, .4),
        selectedIndex: tab,
        onDestinationSelected: (i) {
          setState(() => tab = i);
          if (i == 1) _reload();
        },
        destinations: [
          NavigationDestination(icon: Icon(Icons.content_cut), label: L.tr('Edit')),
          NavigationDestination(icon: Icon(Icons.folder_outlined), label: L.tr('Projects')),
        ],
      )),
    );
  }
}
