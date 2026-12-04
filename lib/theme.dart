import 'package:flutter/material.dart';

const kBg = Color(0xFF0B0B14);
const kPanel = Color(0xFF16162A);
const kBlue = Color(0xFF3B82F6);
const kCyan = Color(0xFF22D3EE);
const kPurple = Color(0xFF8B5CF6);
const kYellow = Color(0xFFFACC15);
const kGrad = LinearGradient(colors: [kCyan, kBlue, kPurple]);

Color alpha(Color c, double o) =>
    c.withAlpha((o.clamp(0.0, 1.0) * 255).round());

String fmt(int s) {
  final m = (s ~/ 60).toString().padLeft(2, '0');
  final r = (s % 60).toString().padLeft(2, '0');
  return '$m:$r';
}

String fmtMs(int ms) => fmt((ms / 1000).round());

void snack(BuildContext c, String m) {
  final s = ScaffoldMessenger.of(c);
  s.hideCurrentSnackBar();
  s.showSnackBar(
      SnackBar(content: Text(m), duration: const Duration(seconds: 2)));
}
