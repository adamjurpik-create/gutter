import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'panel_detector.dart';

const imageExtensions = {'.jpg', '.jpeg', '.png', '.webp', '.gif', '.bmp'};
const archiveExtensions = {'.cbz', '.zip'};

/// Detected or hand-edited panels for one page.
class PagePanels {
  final double aspect; // width / height of the page image
  final List<PanelRect> rects; // empty = read as whole page
  final bool edited; // hand-edited panels are never re-detected
  final bool rightToLeft; // reading direction the order was detected for
  const PagePanels(this.aspect, this.rects, {this.edited = false, this.rightToLeft = false});

  Map<String, dynamic> toJson() => {
    'a': aspect,
    'r': rects.map((r) => r.toJson()).toList(),
    if (edited) 'e': true,
    if (rightToLeft) 'rtl': true,
  };
  factory PagePanels.fromJson(Map<String, dynamic> j) => PagePanels(
    (j['a'] as num).toDouble(),
    (j['r'] as List).map((r) => PanelRect.fromJson(r as List)).toList(),
    edited: j['e'] == true,
    rightToLeft: j['rtl'] == true,
  );
}

class Comic {
  final String id;
  final Directory dir;
  String title;
  final List<String> pages; // file names inside [dir]
  int lastPage;
  final DateTime added;
  DateTime? lastRead;
  final Map<int, PagePanels> panels;

  Comic({
    required this.id,
    required this.dir,
    required this.title,
    required this.pages,
    this.lastPage = 0,
    required this.added,
    this.lastRead,
    Map<int, PagePanels>? panels,
  }) : panels = panels ?? {};

  File pageFile(int i) => File(p.join(dir.path, pages[i]));
  File get cover => pageFile(0);
  double get progress => pages.length <= 1 ? (lastRead == null ? 0 : 1) : lastPage / (pages.length - 1);

  Map<String, dynamic> toJson() => {
    'title': title,
    'pages': pages,
    'lastPage': lastPage,
    'added': added.toIso8601String(),
    if (lastRead != null) 'lastRead': lastRead!.toIso8601String(),
    'panels': panels.map((k, v) => MapEntry('$k', v.toJson())),
  };

  factory Comic.fromJson(Directory dir, Map<String, dynamic> j) => Comic(
    id: p.basename(dir.path),
    dir: dir,
    title: j['title'] as String,
    pages: (j['pages'] as List).cast<String>(),
    lastPage: j['lastPage'] as int? ?? 0,
    added: DateTime.parse(j['added'] as String),
    lastRead: j['lastRead'] == null ? null : DateTime.parse(j['lastRead'] as String),
    panels: ((j['panels'] as Map?) ?? {}).map(
      (k, v) => MapEntry(int.parse(k as String), PagePanels.fromJson((v as Map).cast<String, dynamic>())),
    ),
  );

  Future<void> save() async {
    final f = File(p.join(dir.path, 'meta.json'));
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(toJson()));
    await tmp.rename(f.path);
  }
}

/// App-wide reading preferences.
class Settings {
  bool rightToLeft;
  bool dimOutsidePanel;
  bool showPageBeforePanels;
  bool startInPanelMode;
  Settings({
    this.rightToLeft = false,
    this.dimOutsidePanel = true,
    this.showPageBeforePanels = false,
    this.startInPanelMode = true,
  });

  Map<String, dynamic> toJson() => {
    'rtl': rightToLeft,
    'dim': dimOutsidePanel,
    'pageFirst': showPageBeforePanels,
    'panelMode': startInPanelMode,
  };
  factory Settings.fromJson(Map<String, dynamic> j) => Settings(
    rightToLeft: j['rtl'] == true,
    dimOutsidePanel: j['dim'] != false,
    showPageBeforePanels: j['pageFirst'] == true,
    startInPanelMode: j['panelMode'] != false,
  );
}

/// Natural sort: "page2" before "page10".
int naturalCompare(String a, String b) {
  final re = RegExp(r'(\d+)|(\D+)');
  final ma = re.allMatches(a.toLowerCase()).toList(), mb = re.allMatches(b.toLowerCase()).toList();
  for (var i = 0; i < ma.length && i < mb.length; i++) {
    final x = ma[i].group(0)!, y = mb[i].group(0)!;
    final nx = int.tryParse(x), ny = int.tryParse(y);
    final c = (nx != null && ny != null) ? nx.compareTo(ny) : x.compareTo(y);
    if (c != 0) return c;
  }
  return ma.length.compareTo(mb.length);
}

bool _isImageEntry(String name) {
  final base = p.basename(name);
  if (base.startsWith('.') || name.contains('__MACOSX')) return false;
  return imageExtensions.contains(p.extension(base).toLowerCase());
}

/// Extracts the images of a CBZ/ZIP into [outDir] as 0001.jpg, 0002.png, ...
/// Runs in a background isolate. Returns the written file names in order.
Future<List<String>> _extractArchive(String archivePath, String outDir) => Isolate.run(() {
  final input = InputFileStream(archivePath);
  try {
    final archive = ZipDecoder().decodeStream(input);
    final entries = archive.files.where((f) => f.isFile && _isImageEntry(f.name)).toList()
      ..sort((a, b) => naturalCompare(a.name, b.name));
    final names = <String>[];
    for (var i = 0; i < entries.length; i++) {
      final name = '${(i + 1).toString().padLeft(4, '0')}${p.extension(entries[i].name).toLowerCase()}';
      File(p.join(outDir, name)).writeAsBytesSync(entries[i].content);
      names.add(name);
    }
    return names;
  } finally {
    input.closeSync();
  }
});

class Library {
  Library._(this.root);
  final Directory root;
  final List<Comic> comics = [];
  Settings settings = Settings();

  static Future<Library> open() async {
    final docs = await getApplicationSupportDirectory();
    final lib = Library._(Directory(p.join(docs.path, 'comics')));
    await lib.root.create(recursive: true);
    await lib._load();
    return lib;
  }

  File get _settingsFile => File(p.join(root.path, 'settings.json'));

  Future<void> _load() async {
    comics.clear();
    await for (final e in root.list()) {
      if (e is! Directory) continue;
      final meta = File(p.join(e.path, 'meta.json'));
      if (!await meta.exists()) {
        await e.delete(recursive: true); // leftover from an interrupted import
        continue;
      }
      try {
        comics.add(Comic.fromJson(e, jsonDecode(await meta.readAsString()) as Map<String, dynamic>));
      } catch (_) {
        /* skip a corrupt entry rather than failing the whole library */
      }
    }
    sortComics();
    if (await _settingsFile.exists()) {
      try {
        settings = Settings.fromJson(jsonDecode(await _settingsFile.readAsString()) as Map<String, dynamic>);
      } catch (_) {}
    }
  }

  void sortComics() => comics.sort((a, b) => (b.lastRead ?? b.added).compareTo(a.lastRead ?? a.added));

  Future<void> saveSettings() => _settingsFile.writeAsString(jsonEncode(settings.toJson()));

  Future<Directory> _newComicDir() async {
    final d = Directory(p.join(root.path, 'c${DateTime.now().microsecondsSinceEpoch}'));
    await d.create();
    return d;
  }

  Future<Comic> _finish(Directory dir, String title, List<String> pages) async {
    if (pages.isEmpty) {
      await dir.delete(recursive: true);
      throw const FormatException('No images found');
    }
    final c = Comic(id: p.basename(dir.path), dir: dir, title: title, pages: pages, added: DateTime.now());
    await c.save();
    comics.insert(0, c);
    return c;
  }

  /// Imports a .cbz/.zip archive.
  Future<Comic> importArchive(String path, {String? title}) async {
    final dir = await _newComicDir();
    try {
      final pages = await _extractArchive(path, dir.path);
      return await _finish(dir, title ?? p.basenameWithoutExtension(path), pages);
    } catch (e) {
      if (await dir.exists()) await dir.delete(recursive: true);
      rethrow;
    }
  }

  /// Imports loose image files as one comic, in natural name order.
  Future<Comic> importImages(List<File> files, String title) async {
    final dir = await _newComicDir();
    final sorted = [...files]..sort((a, b) => naturalCompare(p.basename(a.path), p.basename(b.path)));
    final pages = <String>[];
    for (var i = 0; i < sorted.length; i++) {
      final name = '${(i + 1).toString().padLeft(4, '0')}${p.extension(sorted[i].path).toLowerCase()}';
      await sorted[i].copy(p.join(dir.path, name));
      pages.add(name);
    }
    return _finish(dir, title, pages);
  }

  /// Imports in-memory pages (used for the bundled sample comic).
  Future<Comic> importBytes(List<List<int>> images, String ext, String title) async {
    final dir = await _newComicDir();
    final pages = <String>[];
    for (var i = 0; i < images.length; i++) {
      final name = '${(i + 1).toString().padLeft(4, '0')}$ext';
      await File(p.join(dir.path, name)).writeAsBytes(images[i]);
      pages.add(name);
    }
    return _finish(dir, title, pages);
  }

  Future<void> delete(Comic c) async {
    comics.remove(c);
    if (await c.dir.exists()) await c.dir.delete(recursive: true);
  }
}
