import 'package:flutter/material.dart';
import '../services/l10n.dart';

const _langs = {'en': 'English', 'fa': 'فارسی', 'auto': 'Auto'};

Widget settingsButton(BuildContext context) => IconButton(
    icon: const Icon(Icons.settings),
    onPressed: () => showModalBottomSheet(context: context, builder: (_) => const _Settings()));

class _Settings extends StatefulWidget {
  const _Settings();
  @override
  State<_Settings> createState() => _S();
}

class _S extends State<_Settings> {
  bool busy = false, failed = false;

  Future<void> _pick(String v) async {
    setState(() { L.lang = v; busy = true; failed = false; });
    await L.save();
    final ok = await L.apply();
    if (mounted) setState(() { busy = false; failed = !ok; });
  }

  @override
  Widget build(BuildContext context) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        CheckboxListTile(
            title: const Tx('Up and down'),
            subtitle: const Tx('You can zoom by moving two fingers up and down'),
            value: L.vpinch,
            onChanged: (v) {
              setState(() => L.vpinch = v ?? false);
              L.save();
            }),
        PopupMenuButton<String>(
            onSelected: _pick,
            itemBuilder: (_) => [for (final e in _langs.entries) PopupMenuItem(value: e.key, child: Text(e.value))],
            child: ListTile(
                title: const Tx('Language'),
                subtitle: failed
                    ? const Tx('Connect to the internet to download this language')
                    : L.lang == 'auto' ? const Text('Translated by Google') : null,
                trailing: busy
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator())
                    : Text(_langs[L.lang] ?? 'English'))),
      ]));
}
