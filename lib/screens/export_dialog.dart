import '../services/l10n.dart';
import 'package:flutter/material.dart';
import '../models/item.dart';
import '../services/export_service.dart';
import '../theme.dart';

class ExportDialog extends StatefulWidget {
  final Project project;
  const ExportDialog({super.key, required this.project});
  @override
  State<ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<ExportDialog> {
  final svc = ExportService();
  double progress = 0;
  String stage = 'Starting...';
  String? error;
  bool done = false;

  @override
  void initState() {
    super.initState();
    _go();
  }

  Future<void> _go() async {
    final err = await svc.run(widget.project, (p) {
      if (mounted) setState(() => progress = p.clamp(0.0, 1.0).toDouble());
    }, (s) {
      if (mounted) setState(() => stage = s);
    });
    if (!mounted) return;
    if (err == null) {
      setState(() => done = true);
    } else if (err == 'Cancelled') {
      Navigator.pop(context);
    } else {
      setState(() => error = err);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: kPanel,
      title: Tx(error != null ? 'Export failed' : done ? 'Saved' : 'Exporting 1080p'),
      content: error != null
          ? SingleChildScrollView(
              child: Tx(error!, style: const TextStyle(fontSize: 12, color: Colors.white70)))
          : done
              ? const Tx('The video was saved to your gallery (Movies/Mapli).')
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  LinearProgressIndicator(value: progress, color: kCyan, backgroundColor: Colors.white12),
                  const SizedBox(height: 12),
                  Tx('$stage  ${(progress * 100).round()}%'),
                ]),
      actions: [
        if (!done && error == null)
          TextButton(onPressed: svc.cancel, child: const Tx('Cancel')),
        if (done || error != null)
          TextButton(onPressed: () => Navigator.pop(context), child: const Tx('OK')),
      ],
    );
  }
}
