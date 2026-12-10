import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../services/panel_detector.dart';

PanelRect lerpPanel(PanelRect a, PanelRect b, double t) => PanelRect(
  a.left + (b.left - a.left) * t,
  a.top + (b.top - a.top) * t,
  a.right + (b.right - a.right) * t,
  a.bottom + (b.bottom - a.bottom) * t,
);

/// Shows a page zoomed so that [focus] (normalized page coordinates) fills
/// the screen, animating smoothly whenever [focus] changes. Focus on
/// [PanelRect.full] shows the whole page.
class PanelStage extends StatefulWidget {
  const PanelStage({
    super.key,
    required this.image,
    required this.aspect,
    required this.focus,
    this.dimOutside = true,
    this.duration = const Duration(milliseconds: 320),
  });

  final ImageProvider image;
  final double aspect; // page width / height
  final PanelRect focus;
  final bool dimOutside;
  final Duration duration;

  @override
  State<PanelStage> createState() => _PanelStageState();
}

class _PanelStageState extends State<PanelStage> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(vsync: this, duration: widget.duration, value: 1);
  late PanelRect _from = widget.focus;
  late PanelRect _to = widget.focus;

  PanelRect get _current => lerpPanel(_from, _to, Curves.easeInOutCubic.transform(_ctrl.value));

  @override
  void didUpdateWidget(PanelStage old) {
    super.didUpdateWidget(old);
    if (old.focus != widget.focus) {
      _from = _current;
      _to = widget.focus;
      _ctrl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final vw = box.maxWidth, vh = box.maxHeight;
        return AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) {
            final f = _current;
            final a = widget.aspect;
            // Leave a little breathing room around a panel; none around a full page.
            final margin = f.area > 0.98 ? 1.0 : 0.94;
            // Scale = on-screen pixels per page-width unit.
            final s = math.min(vw * margin / f.width, vh * margin / (f.height / a));
            final imgW = s, imgH = s / a;
            final left = vw / 2 - s * f.cx;
            final top = vh / 2 - imgH * f.cy;
            final hole = Rect.fromLTWH(left + f.left * imgW, top + f.top * imgH, f.width * imgW, f.height * imgH);
            final dim = widget.dimOutside ? 0.88 * ((1 - f.area) / 0.25).clamp(0.0, 1.0) : 0.0;
            return Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned(
                  left: left,
                  top: top,
                  width: imgW,
                  height: imgH,
                  child: Image(
                    image: widget.image,
                    fit: BoxFit.fill,
                    filterQuality: FilterQuality.medium,
                    gaplessPlayback: true,
                  ),
                ),
                if (dim > 0) Positioned.fill(child: CustomPaint(painter: _DimPainter(hole, dim))),
              ],
            );
          },
        );
      },
    );
  }
}

class _DimPainter extends CustomPainter {
  _DimPainter(this.hole, this.alpha);
  final Rect hole;
  final double alpha;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRect(hole);
    canvas.drawPath(path, Paint()..color = Colors.black.withValues(alpha: alpha));
  }

  @override
  bool shouldRepaint(_DimPainter old) => old.hole != hole || old.alpha != alpha;
}
