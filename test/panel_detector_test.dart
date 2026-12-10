import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gutter/services/panel_detector.dart';

/// Tiny canvas for drawing synthetic comic pages.
class Canvas {
  final int w, h;
  final Uint8List px;
  Canvas(this.w, this.h, int bg) : px = Uint8List(w * h * 4) {
    fill(0, 0, w, h, bg);
  }
  void fill(int x0, int y0, int x1, int y1, int v) {
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        final i = (y * w + x) * 4;
        px[i] = px[i + 1] = px[i + 2] = v;
        px[i + 3] = 255;
      }
    }
  }

  /// A bordered panel with some "art" inside.
  void panel(int x0, int y0, int x1, int y1, {int border = 0, int inside = 200}) {
    fill(x0, y0, x1, y1, border);
    fill(x0 + 3, y0 + 3, x1 - 3, y1 - 3, inside);
    fill(x0 + 10, y0 + 10, x0 + 20, y0 + 20, 30);
  }

  PanelDetectInput input({bool rtl = false}) => PanelDetectInput(px, w, h, rightToLeft: rtl);
}

void expectNear(PanelRect r, double l, double t, double rr, double b) {
  const e = 0.03;
  expect(r.left, closeTo(l, e), reason: '$r');
  expect(r.top, closeTo(t, e), reason: '$r');
  expect(r.right, closeTo(rr, e), reason: '$r');
  expect(r.bottom, closeTo(b, e), reason: '$r');
}

/// Layout: two tiers of two panels, then one wide panel.
Canvas classicPage({int bg = 255, int border = 0}) {
  final c = Canvas(400, 600, bg);
  c.panel(20, 20, 190, 200, border: border);
  c.panel(210, 20, 380, 200, border: border);
  c.panel(20, 220, 120, 400, border: border);
  c.panel(140, 220, 380, 400, border: border);
  c.panel(20, 420, 380, 580, border: border);
  return c;
}

void main() {
  test('finds panels of a classic grid in reading order', () {
    final p = detectPanels(classicPage().input());
    expect(p.length, 5);
    expectNear(p[0], 0.05, 0.033, 0.475, 0.333);
    expectNear(p[1], 0.525, 0.033, 0.95, 0.333);
    expectNear(p[2], 0.05, 0.367, 0.3, 0.667);
    expectNear(p[3], 0.35, 0.367, 0.95, 0.667);
    expectNear(p[4], 0.05, 0.7, 0.95, 0.967);
  });

  test('right-to-left reverses order within a tier', () {
    final p = detectPanels(classicPage().input(rtl: true));
    expect(p.length, 5);
    expect(p[0].left, greaterThan(p[1].left));
    expect(p[2].left, greaterThan(p[3].left));
  });

  test('works with black gutters', () {
    final p = detectPanels(classicPage(bg: 0, border: 255).input());
    expect(p.length, 5);
  });

  test('ignores a page number in the margin', () {
    final c = classicPage();
    c.fill(195, 588, 205, 596, 0);
    expect(detectPanels(c.input()).length, 5);
  });

  test('tier with a nested vertical stack', () {
    final c = Canvas(400, 600, 255);
    c.panel(20, 20, 380, 180); // wide top
    c.panel(20, 200, 240, 580); // tall left
    c.panel(260, 200, 380, 380); // right top
    c.panel(260, 400, 380, 580); // right bottom
    final p = detectPanels(c.input());
    expect(p.length, 4);
    expect(p[1].height, greaterThan(0.5));
    expect(p[2].top, lessThan(p[3].top));
  });

  test('full-bleed splash page returns no panels', () {
    final c = Canvas(400, 600, 120);
    c.fill(50, 50, 350, 550, 40);
    expect(detectPanels(c.input()), isEmpty);
  });

  test('sortReadingOrder orders rows then columns', () {
    final shuffled = [
      const PanelRect(0.5, 0.0, 1.0, 0.3),
      const PanelRect(0.0, 0.7, 1.0, 1.0),
      const PanelRect(0.0, 0.02, 0.48, 0.3),
      const PanelRect(0.0, 0.35, 1.0, 0.65),
    ];
    final s = sortReadingOrder(shuffled);
    expect(s.map((r) => r.left).toList(), [0.0, 0.5, 0.0, 0.0]);
    expect(s.map((r) => r.top).toList(), [0.02, 0.0, 0.35, 0.7]);
  });
}
