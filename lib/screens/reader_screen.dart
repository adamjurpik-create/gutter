import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/library.dart';
import '../services/panel_detector.dart';
import '../services/panel_service.dart';
import '../widgets/panel_stage.dart';
import 'panel_editor_screen.dart';

enum ReadMode { page, panel }

class ReaderScreen extends StatefulWidget {
  const ReaderScreen({super.key, required this.library, required this.comic});
  final Library library;
  final Comic comic;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  Comic get comic => widget.comic;
  Settings get settings => widget.library.settings;
  int get lastPage => comic.pages.length - 1;

  late int _page = comic.lastPage.clamp(0, lastPage);
  late ReadMode _mode = settings.startInPanelMode ? ReadMode.panel : ReadMode.page;
  int _step = 0; // index into the current page's panel sequence
  bool _chrome = false; // toolbars visible
  bool _busy = false;
  bool _pageZoomed = false;
  PageController? _pageCtrl;
  Timer? _saveTimer;
  final Map<int, PagePanels> _loaded = {};

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    if (_mode == ReadMode.page) _pageCtrl = PageController(initialPage: _page);
    _ensurePanels(_page).then((_) => _prefetch(_page));
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _persistProgress();
    _pageCtrl?.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  // ---- data ---------------------------------------------------------------

  Future<PagePanels> _ensurePanels(int i) async {
    final cached = _loaded[i];
    if (cached != null) return cached;
    PagePanels result;
    try {
      result = await panelsFor(comic, i, rightToLeft: settings.rightToLeft);
    } catch (_) {
      result = const PagePanels(2 / 3, []); // undecodable page: just show it whole
    }
    _loaded[i] = result;
    if (mounted) setState(() {});
    return result;
  }

  /// The focus rectangles visited on page [i] in panel mode.
  List<PanelRect> _sequence(int i) {
    final pp = _loaded[i];
    if (pp == null || pp.rects.isEmpty) return const [PanelRect.full];
    return [if (settings.showPageBeforePanels) PanelRect.full, ...pp.rects];
  }

  void _prefetch(int i) {
    for (final j in [i + 1, i - 1]) {
      if (j < 0 || j > lastPage || !mounted) continue;
      precacheImage(FileImage(comic.pageFile(j)), context);
      _ensurePanels(j);
    }
  }

  void _onPageShown(int i) {
    _page = i;
    comic.lastPage = i;
    comic.lastRead = DateTime.now();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 1), _persistProgress);
    _prefetch(i);
  }

  void _persistProgress() {
    comic.save();
  }

  // ---- navigation ---------------------------------------------------------

  Future<void> _forward() async {
    if (_mode == ReadMode.page) {
      if (_page < lastPage) {
        _pageCtrl?.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      } else {
        _endOfBook();
      }
      return;
    }
    if (_busy) return;
    if (_step < _sequence(_page).length - 1) {
      setState(() => _step++);
      return;
    }
    if (_page >= lastPage) return _endOfBook();
    _busy = true;
    await _ensurePanels(_page + 1);
    _busy = false;
    if (!mounted) return;
    setState(() {
      _step = 0;
      _onPageShown(_page + 1);
    });
  }

  Future<void> _back() async {
    if (_mode == ReadMode.page) {
      if (_page > 0) _pageCtrl?.previousPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      return;
    }
    if (_busy) return;
    if (_step > 0) {
      setState(() => _step--);
      return;
    }
    if (_page == 0) return;
    _busy = true;
    await _ensurePanels(_page - 1);
    _busy = false;
    if (!mounted) return;
    setState(() {
      _onPageShown(_page - 1);
      _step = _sequence(_page).length - 1;
    });
  }

  Future<void> _jumpTo(int page) async {
    await _ensurePanels(page);
    if (!mounted) return;
    setState(() {
      _step = 0;
      _onPageShown(page);
    });
    _pageCtrl?.jumpToPage(page);
  }

  void _endOfBook() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('End of comic'), duration: Duration(seconds: 1)));
  }

  void _setMode(ReadMode m) {
    if (m == _mode) return;
    setState(() {
      _mode = m;
      _step = 0;
      _pageZoomed = false;
      _pageCtrl?.dispose();
      _pageCtrl = m == ReadMode.page ? PageController(initialPage: _page) : null;
    });
  }

  void _onTap(TapUpDetails d, double width) {
    final x = d.localPosition.dx / width;
    final rtl = settings.rightToLeft;
    if (x > 0.3 && x < 0.7) {
      setState(() => _chrome = !_chrome);
      SystemChrome.setEnabledSystemUIMode(_chrome ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky);
      return;
    }
    final rightSide = x >= 0.7;
    (rightSide != rtl) ? _forward() : _back();
  }

  void _onSwipe(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    if (v.abs() < 150) return;
    final towardsLeft = v < 0; // finger moved right-to-left
    (towardsLeft != settings.rightToLeft) ? _forward() : _back();
  }

  Future<void> _editPanels() async {
    final pp = await _ensurePanels(_page);
    if (!mounted) return;
    final result = await Navigator.of(context).push<PagePanels>(
      MaterialPageRoute(
        builder: (_) => PanelEditorScreen(
          image: FileImage(comic.pageFile(_page)),
          panels: pp,
          rightToLeft: settings.rightToLeft,
          pageLabel: 'Page ${_page + 1}',
        ),
      ),
    );
    if (result == null) return;
    if (result.edited) {
      comic.panels[_page] = result;
      _loaded[_page] = result;
      await comic.save();
    } else {
      // Back to automatic detection.
      comic.panels.remove(_page);
      _loaded.remove(_page);
      await _ensurePanels(_page);
    }
    if (mounted) setState(() => _step = 0);
  }

  Future<void> _openSettings() async {
    final s = settings;
    final oldRtl = s.rightToLeft;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                title: const Text('Right-to-left (manga)'),
                subtitle: const Text('Reverses page and panel order'),
                value: s.rightToLeft,
                onChanged: (v) => set(() => s.rightToLeft = v),
              ),
              SwitchListTile(
                title: const Text('Dim around the current panel'),
                value: s.dimOutsidePanel,
                onChanged: (v) => set(() => s.dimOutsidePanel = v),
              ),
              SwitchListTile(
                title: const Text('Show whole page before its panels'),
                value: s.showPageBeforePanels,
                onChanged: (v) => set(() => s.showPageBeforePanels = v),
              ),
              SwitchListTile(
                title: const Text('Open comics in panel mode'),
                value: s.startInPanelMode,
                onChanged: (v) => set(() => s.startInPanelMode = v),
              ),
            ],
          ),
        ),
      ),
    );
    await widget.library.saveSettings();
    if (oldRtl != s.rightToLeft) {
      _loaded.clear(); // panel order depends on reading direction
      await _ensurePanels(_page);
    }
    if (mounted) setState(() => _step = 0);
  }

  // ---- UI -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(child: _mode == ReadMode.panel ? _panelView() : _pageView()),
          _topBar(),
          _bottomBar(),
        ],
      ),
    );
  }

  Widget _panelView() {
    final pp = _loaded[_page];
    if (pp == null) return const Center(child: CircularProgressIndicator());
    final seq = _sequence(_page);
    final focus = seq[_step.clamp(0, seq.length - 1)];
    return LayoutBuilder(
      builder: (context, box) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => _onTap(d, box.maxWidth),
        onHorizontalDragEnd: _onSwipe,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: PanelStage(
            key: ValueKey(_page),
            image: FileImage(comic.pageFile(_page)),
            aspect: pp.aspect,
            focus: focus,
            dimOutside: settings.dimOutsidePanel,
          ),
        ),
      ),
    );
  }

  Widget _pageView() {
    return LayoutBuilder(
      builder: (context, box) => GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTapUp: (d) => _pageZoomed ? setState(() => _chrome = !_chrome) : _onTap(d, box.maxWidth),
        child: PageView.builder(
          controller: _pageCtrl,
          reverse: settings.rightToLeft,
          physics: _pageZoomed ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
          itemCount: comic.pages.length,
          onPageChanged: (i) => setState(() => _onPageShown(i)),
          itemBuilder: (context, i) => _ZoomablePage(
            image: FileImage(comic.pageFile(i)),
            onZoomChanged: (z) {
              if (z != _pageZoomed) setState(() => _pageZoomed = z);
            },
          ),
        ),
      ),
    );
  }

  Widget _topBar() {
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 200),
      top: _chrome ? 0 : -120,
      left: 0,
      right: 0,
      child: Material(
        color: Colors.black.withValues(alpha: 0.85),
        child: SafeArea(
          bottom: false,
          child: Row(
            children: [
              const BackButton(color: Colors.white),
              Expanded(
                child: Text(
                  comic.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 16),
                ),
              ),
              SegmentedButton<ReadMode>(
                style: SegmentedButton.styleFrom(
                  foregroundColor: Colors.white70,
                  selectedForegroundColor: Colors.black,
                  selectedBackgroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                ),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: ReadMode.panel,
                    icon: Icon(Icons.view_quilt_outlined),
                    tooltip: 'Panel by panel',
                  ),
                  ButtonSegment(value: ReadMode.page, icon: Icon(Icons.crop_portrait), tooltip: 'Whole page'),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => _setMode(s.first),
              ),
              PopupMenuButton<String>(
                iconColor: Colors.white,
                onSelected: (v) => v == 'edit' ? _editPanels() : _openSettings(),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'edit',
                    child: ListTile(leading: Icon(Icons.edit), title: Text('Edit panels on this page')),
                  ),
                  PopupMenuItem(
                    value: 'settings',
                    child: ListTile(leading: Icon(Icons.tune), title: Text('Reading settings')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bottomBar() {
    final seq = _sequence(_page);
    final panelInfo = _mode == ReadMode.panel && seq.length > 1 ? '  ·  panel ${_step + 1}/${seq.length}' : '';
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 200),
      bottom: _chrome ? 0 : -140,
      left: 0,
      right: 0,
      child: Material(
        color: Colors.black.withValues(alpha: 0.85),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (comic.pages.length > 1)
                  Directionality(
                    textDirection: settings.rightToLeft ? TextDirection.rtl : TextDirection.ltr,
                    child: Slider(
                      value: _page.toDouble(),
                      max: lastPage.toDouble(),
                      divisions: lastPage,
                      label: '${_page + 1}',
                      onChanged: (v) => _jumpTo(v.round()),
                    ),
                  ),
                Text(
                  'Page ${_page + 1} of ${comic.pages.length}$panelInfo',
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A page in whole-page mode: fits the screen, pinch to zoom.
class _ZoomablePage extends StatefulWidget {
  const _ZoomablePage({required this.image, required this.onZoomChanged});
  final ImageProvider image;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomablePage> createState() => _ZoomablePageState();
}

class _ZoomablePageState extends State<_ZoomablePage> {
  final _tc = TransformationController();
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _tc.addListener(() {
      final z = _tc.value.getMaxScaleOnAxis() > 1.01;
      if (z != _zoomed) {
        _zoomed = z;
        widget.onZoomChanged(z);
      }
    });
  }

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return InteractiveViewer(
      transformationController: _tc,
      maxScale: 5,
      child: SizedBox.expand(
        child: Image(
          image: widget.image,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
        ),
      ),
    );
  }
}
