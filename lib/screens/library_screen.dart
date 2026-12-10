import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../services/library.dart';
import 'reader_screen.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.library});
  final Library library;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  Library get lib => widget.library;
  bool _importing = false;

  void _toast(String msg) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));

  /// Gets a local file path for a picked file, copying it out of a content URI if needed.
  Future<String> _localPath(PlatformFile f) async {
    final path = f.path;
    if (path != null) return path;
    final tmp = File(
      p.join((await getTemporaryDirectory()).path, 'import_${DateTime.now().microsecondsSinceEpoch}_${f.name}'),
    );
    final sink = tmp.openWrite();
    await sink.addStream(f.readAsByteStream());
    await sink.close();
    return tmp.path;
  }

  Future<void> _import() async {
    final picked = await FilePicker.pickFiles(dialogTitle: 'Choose comics (.cbz, .zip) or page images');
    if (picked.isEmpty) return;
    setState(() => _importing = true);
    var added = 0;
    final skipped = <String>[];
    final images = <File>[];
    try {
      for (final f in picked) {
        final ext = p.extension(f.name).toLowerCase();
        try {
          if (archiveExtensions.contains(ext)) {
            await lib.importArchive(await _localPath(f), title: p.basenameWithoutExtension(f.name));
            added++;
          } else if (imageExtensions.contains(ext)) {
            images.add(File(await _localPath(f)));
          } else {
            skipped.add(f.name);
          }
        } catch (_) {
          skipped.add(f.name);
        }
      }
      if (images.isNotEmpty) {
        final title = images.length == 1 ? p.basenameWithoutExtension(images.first.path) : 'Imported pages';
        await lib.importImages(images, title);
        added++;
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
    if (!mounted) return;
    if (skipped.isNotEmpty) {
      final rarHint = skipped.any((s) => s.toLowerCase().endsWith('.cbr'))
          ? ' (CBR/RAR isn\'t supported yet: convert to CBZ)'
          : '';
      _toast('Couldn\'t import ${skipped.join(', ')}$rarHint');
    } else if (added > 0) {
      _toast(added == 1 ? 'Comic added' : '$added comics added');
    }
  }

  Future<void> _addSample() async {
    setState(() => _importing = true);
    try {
      final pages = <List<int>>[];
      for (var i = 1; i <= 4; i++) {
        pages.add((await rootBundle.load('assets/sample/page$i.png')).buffer.asUint8List());
      }
      await lib.importBytes(pages, '.png', 'Sample: The Lighthouse Keeper');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _open(Comic c) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReaderScreen(library: lib, comic: c),
      ),
    );
    if (!mounted) return;
    setState(lib.sortComics);
  }

  Future<void> _comicMenu(Comic c) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(c.title, style: Theme.of(ctx).textTheme.titleMedium),
              subtitle: Text('${c.pages.length} pages'),
            ),
            ListTile(
              leading: const Icon(Icons.edit),
              title: const Text('Rename'),
              onTap: () => Navigator.pop(ctx, 'rename'),
            ),
            ListTile(
              leading: const Icon(Icons.restart_alt),
              title: const Text('Start over'),
              onTap: () => Navigator.pop(ctx, 'reset'),
            ),
            ListTile(
              leading: const Icon(Icons.auto_fix_high),
              title: const Text('Re-detect panels'),
              subtitle: const Text('Keeps panels you edited by hand'),
              onTap: () => Navigator.pop(ctx, 'redetect'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Delete'),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'rename':
        final ctrl = TextEditingController(text: c.title);
        final name = await showDialog<String>(
          context: context,
          builder: (d) => AlertDialog(
            title: const Text('Rename'),
            content: TextField(controller: ctrl, autofocus: true, onSubmitted: (v) => Navigator.pop(d, v)),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
              TextButton(onPressed: () => Navigator.pop(d, ctrl.text), child: const Text('Save')),
            ],
          ),
        );
        if (name != null && name.trim().isNotEmpty) {
          c.title = name.trim();
          await c.save();
        }
      case 'reset':
        c.lastPage = 0;
        c.lastRead = null;
        await c.save();
      case 'redetect':
        c.panels.removeWhere((_, v) => !v.edited);
        await c.save();
      case 'delete':
        final ok = await showDialog<bool>(
          context: context,
          builder: (d) => AlertDialog(
            title: Text('Delete "${c.title}"?'),
            content: const Text('This removes it from the app. The original file you imported is not touched.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
              TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete')),
            ],
          ),
        );
        if (ok == true) await lib.delete(c);
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final comics = lib.comics;
    return Scaffold(
      appBar: AppBar(title: const Text('Gutter')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _importing ? null : _import,
        icon: _importing
            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.add),
        label: Text(_importing ? 'Importing…' : 'Add comics'),
      ),
      body: comics.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.auto_stories_outlined, size: 72, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(height: 16),
                    Text('Your shelf is empty', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    const Text(
                      'Add .cbz or .zip comics, or a set of page images. Everything stays on this device.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton(onPressed: _importing ? null : _addSample, child: const Text('Try a sample comic')),
                  ],
                ),
              ),
            )
          : GridView.builder(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 180,
                childAspectRatio: 0.52,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
              ),
              itemCount: comics.length,
              itemBuilder: (context, i) =>
                  _ComicTile(comic: comics[i], onTap: () => _open(comics[i]), onLongPress: () => _comicMenu(comics[i])),
            ),
    );
  }
}

class _ComicTile extends StatelessWidget {
  const _ComicTile({required this.comic, required this.onTap, required this.onLongPress});
  final Comic comic;
  final VoidCallback onTap, onLongPress;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Container(
                color: scheme.surfaceContainerHighest,
                width: double.infinity,
                child: Image.file(
                  comic.cover,
                  fit: BoxFit.cover,
                  cacheWidth: (180 * dpr).round(),
                  errorBuilder: (_, _, _) => const Icon(Icons.broken_image),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          LinearProgressIndicator(value: comic.lastRead == null ? 0 : comic.progress, minHeight: 3),
          const SizedBox(height: 4),
          Text(
            comic.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          Text(
            comic.lastRead == null
                ? '${comic.pages.length} pages'
                : 'Page ${comic.lastPage + 1} of ${comic.pages.length}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
