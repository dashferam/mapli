import 'package:flutter/material.dart';
import 'screens/home_screen.dart';
import 'services/apple_emoji.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppleEmoji.init(); // scans the iPhone emoji images once
  runApp(const MapliApp());
}

class MapliApp extends StatelessWidget {
  const MapliApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Mapli',
        theme: ThemeData.dark().copyWith(scaffoldBackgroundColor: kBg),
        home: const HomePage(),
      );
}
