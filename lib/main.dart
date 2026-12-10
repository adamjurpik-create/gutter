import 'package:material_ui/material_ui.dart';

import 'screens/library_screen.dart';
import 'services/library.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final library = await Library.open();
  runApp(GutterApp(library: library));
}

class GutterApp extends StatelessWidget {
  const GutterApp({super.key, required this.library});
  final Library library;

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFFE0533D);
    return MaterialApp(
      title: 'Gutter',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: seed)),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark),
      ),
      home: LibraryScreen(library: library),
    );
  }
}
