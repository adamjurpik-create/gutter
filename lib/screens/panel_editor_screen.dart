import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../services/library.dart';
import '../services/panel_detector.dart';

/// Lets the reader fix panel detection by hand:
/// - drag on empty space to draw a new panel
/// - tap a panel to select it; drag it to move, drag a corner to resize
/// - delete, re-sort into reading order, or clear everything
/// Returns the edited [PagePanels] when saved.
class PanelEditorScreen extends StatefulWidget {
  const PanelEditorScreen({
    super.key,
    required this.image,
    required this.panels,
    required this.rightToLeft,
    required this.pageLabel,
  });

  final ImageProvider image;
  final PagePanels panels;
  final bool rightToLeft;
  final String pageLabel;

  @override
  State<PanelEditorScreen> createState() => _PanelEditorScreenState();
}

enum _Drag { none, create, move, corner }

class _PanelEditorScreenState extends State<PanelEditorScreen> {
  late List<PanelRect> _rects = [...widget.panels.rects];
  int? _selected;
  bool _dirty = false;

  _Drag _drag = _Drag.none;
  Offset _dragStart = Offset.zero; // normalized
  PanelRect _dragOrig = PanelRect.full;
  int _corner = 0; // 0 TL, 1 TR, 2 BR, 3 BL

  double get aspect => widget.panels.aspect;

  /// On-screen rectangle of the page, fitted inside [size].
  Rect _pageRect(Size size) {
    final s = math.min(size.width / aspect, size.height);
    final w = s * aspect, h = s;
    return Rect.fromLTWH((size.width - w) / 2, (size.height - h) / 2, w, h);
  }

  Offset _toNorm(Offset local, Rect page) => Offset(
    ((local.dx - page.left) / page.width).clamp(0.0, 1.0),
    ((local.dy - page.top) / page.height).clamp(0.0, 1.0),
  );

  Rect _toScreen(PanelRect r, Rect page) => Rect.fromLTRB(
    page.left + r.left * page.width,
    page.top + r.top * page.height,
    page.left + r.right * page.width,
    page.top + r.bottom * page.height,
  );

  int? _hit(Offset n) {
    // Last drawn is on top; prefer the smallest panel containing the point.
    int? best;
    for (var i = 0; i < _rects.length; i++) {
      final r = _rects[i];
      if (n.dx >= r.left && n.dx <= r.right && n.dy >= r.top && n.dy <= r.bottom) {
        if (best == null || r.area < _rects[best].area) best = i;
      }
    }
    return best;
  }

  void _onPanStart(DragStartDetails d, Rect page) {
    final n = _toNorm(d.localPosition, page);
    _dragStart = n;
    if (_selected != null) {
      final sr = _toScreen(_rects[_selected!], page);
      final corners = [sr.topLeft, sr.topRight, sr.bottomRight, sr.bottomLeft];
      for (var i = 0; i < 4; i++) {
        if ((corners[i] - d.localPosition).distance < 28) {
          _drag = _Drag.corner;
          _corner = i;
          _dragOrig = _rects[_selected!];
          return;
        }
      }
      final r = _rects[_selected!];
      if (n.dx >= r.left && n.dx <= r.right && n.dy >= r.top && n.dy <= r.bottom) {
        _drag = _Drag.move;
        _dragOrig = r;
        return;
      }
    }
    _drag = _Drag.create;
    setState(() {
      _rects.add(PanelRect(n.dx, n.dy, n.dx, n.dy));
      _selected = _rects.length - 1;
    });
  }

  void _onPanUpdate(DragUpdateDetails d, Rect page) {
    final n = _toNorm(d.localPosition, page);
    final i = _selected;
    if (i == null) return;
    setState(() {
      _dirty = true;
      switch (_drag) {
        case _Drag.create:
          _rects[i] = PanelRect(_dragStart.dx, _dragStart.dy, n.dx, n.dy);
        case _Drag.move:
          final o = _dragOrig;
          final dx = (n.dx - _dragStart.dx).clamp(-o.left, 1 - o.right);
          final dy = (n.dy - _dragStart.dy).clamp(-o.top, 1 - o.bottom);
          _rects[i] = PanelRect(o.left + dx, o.top + dy, o.right + dx, o.bottom + dy);
        case _Drag.corner:
          final o = _dragOrig;
          _rects[i] = switch (_corner) {
            0 => PanelRect(n.dx, n.dy, o.right, o.bottom),
            1 => PanelRect(o.left, n.dy, n.dx, o.bottom),
            2 => PanelRect(o.left, o.top, n.dx, n.dy),
            _ => PanelRect(n.dx, o.top, o.right, n.dy),
          };
        case _Drag.none:
          break;
      }
    });
  }

  void _onPanEnd() {
    final i = _selected;
    if (i != null) {
      final r = _rects[i].normalized();
      if (r.width < 0.03 || r.height < 0.02) {
        // Too small to be a deliberate panel: treat as a mis-drag.
        setState(() {
          _rects.removeAt(i);
          _selected = null;
        });
      } else {
        setState(() => _rects[i] = r);
      }
    }
    _drag = _Drag.none;
  }

  void _delete() {
    if (_selected == null) return;
    setState(() {
      _rects.removeAt(_selected!);
      _selected = null;
      _dirty = true;
    });
  }

  void _sort() => setState(() {
    _rects = sortReadingOrder(_rects, rightToLeft: widget.rightToLeft);
    _selected = null;
    _dirty = true;
  });

  void _clear() => setState(() {
    _rects = [];
    _selected = null;
    _dirty = true;
  });

  void _save() => Navigator.of(context).pop(PagePanels(aspect, _rects, edited: true, rightToLeft: widget.rightToLeft));

  /// Discards manual edits so the page is detected automatically again.
  /// (Signalled to the reader by a result that is not marked edited.)
  void _resetToAuto() => Navigator.of(context).pop(PagePanels(aspect, const []));

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final discard = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Discard changes?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep editing')),
              TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Discard')),
            ],
          ),
        );
        if (discard == true && context.mounted) Navigator.of(context).pop();
      },
      child: Theme(
        data: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: Theme.of(context).colorScheme.primary,
            brightness: Brightness.dark,
          ),
        ),
        child: Scaffold(
          backgroundColor: const Color(0xFF111111),
          appBar: AppBar(
            title: Text('Panels · ${widget.pageLabel}'),
            actions: [
              if (widget.panels.edited)
                IconButton(
                  tooltip: 'Back to automatic detection',
                  icon: const Icon(Icons.auto_fix_high),
                  onPressed: _resetToAuto,
                ),
              IconButton(tooltip: 'Save', icon: const Icon(Icons.check), onPressed: _save),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final page = _pageRect(Size(box.maxWidth, box.maxHeight));
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (d) => setState(() => _selected = _hit(_toNorm(d.localPosition, page))),
                      onPanStart: (d) => _onPanStart(d, page),
                      onPanUpdate: (d) => _onPanUpdate(d, page),
                      onPanEnd: (_) => _onPanEnd(),
                      child: Stack(
                        children: [
                          Positioned.fromRect(
                            rect: page,
                            child: Image(image: widget.image, fit: BoxFit.fill),
                          ),
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _PanelsPainter([for (final r in _rects) _toScreen(r, page)], _selected),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _rects.isEmpty
                            ? 'No panels: this page is shown whole. Drag on the page to draw a panel.'
                            : 'Drag to draw a panel. Tap one to select it, then drag it or its corners.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: _selected == null ? null : _delete,
                            icon: const Icon(Icons.delete),
                            label: const Text('Delete'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: _rects.length < 2 ? null : _sort,
                            icon: const Icon(Icons.sort),
                            label: const Text('Re-order'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: _rects.isEmpty ? null : _clear,
                            icon: const Icon(Icons.layers_clear),
                            label: const Text('Clear'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PanelsPainter extends CustomPainter {
  _PanelsPainter(this.rects, this.selected);
  final List<Rect> rects;
  final int? selected;

  static const _colors = [
    Color(0xFF2196F3),
    Color(0xFFFF9800),
    Color(0xFF4CAF50),
    Color(0xFFE91E63),
    Color(0xFF9C27B0),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < rects.length; i++) {
      final r = Rect.fromLTRB(
        math.min(rects[i].left, rects[i].right),
        math.min(rects[i].top, rects[i].bottom),
        math.max(rects[i].left, rects[i].right),
        math.max(rects[i].top, rects[i].bottom),
      );
      final c = _colors[i % _colors.length];
      final sel = i == selected;
      canvas.drawRect(r, Paint()..color = c.withValues(alpha: sel ? 0.28 : 0.14));
      canvas.drawRect(
        r,
        Paint()
          ..color = c
          ..style = PaintingStyle.stroke
          ..strokeWidth = sel ? 3 : 2,
      );
      // Reading-order number badge.
      final tp = TextPainter(
        text: TextSpan(
          text: '${i + 1}',
          style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final badge = Rect.fromLTWH(r.left + 4, r.top + 4, tp.width + 12, tp.height + 4);
      canvas.drawRRect(RRect.fromRectAndRadius(badge, const Radius.circular(10)), Paint()..color = c);
      tp.paint(canvas, badge.topLeft + const Offset(6, 2));
      if (sel) {
        for (final p in [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft]) {
          canvas.drawCircle(p, 9, Paint()..color = Colors.white);
          canvas.drawCircle(p, 6, Paint()..color = c);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_PanelsPainter old) => true;
}
