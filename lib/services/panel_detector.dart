import 'dart:math' as math;
import 'dart:typed_data';

/// A panel rectangle in normalized page coordinates (0..1 on both axes).
class PanelRect {
  final double left, top, right, bottom;
  const PanelRect(this.left, this.top, this.right, this.bottom);

  static const full = PanelRect(0, 0, 1, 1);

  double get width => right - left;
  double get height => bottom - top;
  double get area => width * height;
  double get cx => (left + right) / 2;
  double get cy => (top + bottom) / 2;

  PanelRect inflate(double dx, double dy) =>
      PanelRect(math.max(0, left - dx), math.max(0, top - dy), math.min(1, right + dx), math.min(1, bottom + dy));

  PanelRect normalized() => PanelRect(
    math.min(left, right).clamp(0.0, 1.0),
    math.min(top, bottom).clamp(0.0, 1.0),
    math.max(left, right).clamp(0.0, 1.0),
    math.max(top, bottom).clamp(0.0, 1.0),
  );

  List<double> toJson() => [left, top, right, bottom].map((v) => double.parse(v.toStringAsFixed(4))).toList();
  factory PanelRect.fromJson(List<dynamic> j) =>
      PanelRect((j[0] as num).toDouble(), (j[1] as num).toDouble(), (j[2] as num).toDouble(), (j[3] as num).toDouble());

  @override
  String toString() =>
      'PanelRect(${left.toStringAsFixed(3)}, ${top.toStringAsFixed(3)}, ${right.toStringAsFixed(3)}, ${bottom.toStringAsFixed(3)})';
}

/// Input to [detectPanels]: a (usually downscaled) RGBA bitmap.
class PanelDetectInput {
  final Uint8List rgba;
  final int width, height;
  final bool rightToLeft;
  const PanelDetectInput(this.rgba, this.width, this.height, {this.rightToLeft = false});
}

/// Finds comic panels by recursively cutting the page along "gutters":
/// full-length rows or columns made only of the page's background colour.
///
/// Rows are cut first (tiers, top to bottom), then columns inside each tier
/// (left to right, or right to left for manga), then rows again, and so on.
/// That order is the reading order of most comics.
///
/// Returns panels in reading order. Returns an empty list when the page has
/// no detectable panel structure (e.g. a full-bleed splash page): readers
/// should then show the whole page.
List<PanelRect> detectPanels(PanelDetectInput input) {
  final w = input.width, h = input.height;
  if (w < 8 || h < 8) return const [];
  final px = input.rgba;

  // 1. Background colour = median of each channel around the page border.
  final rs = <int>[], gs = <int>[], bs = <int>[];
  void sample(int x, int y) {
    final i = (y * w + x) * 4;
    rs.add(px[i]);
    gs.add(px[i + 1]);
    bs.add(px[i + 2]);
  }

  for (var d = 0; d < 2; d++) {
    for (var x = 0; x < w; x++) {
      sample(x, d);
      sample(x, h - 1 - d);
    }
    for (var y = 0; y < h; y++) {
      sample(d, y);
      sample(w - 1 - d, y);
    }
  }
  int median(List<int> v) => (v..sort())[v.length ~/ 2];
  final bgR = median(rs), bgG = median(gs), bgB = median(bs);

  // 2. Foreground mask: anything clearly different from the background.
  const tol = 50;
  final fg = Uint8List(w * h);
  for (var i = 0, p = 0; i < w * h; i++, p += 4) {
    final dr = (px[p] - bgR).abs(), dg = (px[p + 1] - bgG).abs(), db = (px[p + 2] - bgB).abs();
    if (dr > tol || dg > tol || db > tol) fg[i] = 1;
  }

  // Integral image so the foreground count of any rectangle is O(1).
  final ii = Int32List((w + 1) * (h + 1));
  for (var y = 0; y < h; y++) {
    var rowSum = 0;
    for (var x = 0; x < w; x++) {
      rowSum += fg[y * w + x];
      ii[(y + 1) * (w + 1) + x + 1] = ii[y * (w + 1) + x + 1] + rowSum;
    }
  }
  int count(int x0, int y0, int x1, int y1) => // half-open [x0,x1) x [y0,y1)
      ii[y1 * (w + 1) + x1] - ii[y0 * (w + 1) + x1] - ii[y1 * (w + 1) + x0] + ii[y0 * (w + 1) + x0];

  // A line counts as gutter if almost none of it is foreground (tolerates JPEG noise).
  bool rowIsGutter(int y, int x0, int x1) => count(x0, y, x1, y + 1) <= math.max(1, ((x1 - x0) * 0.006).floor());
  bool colIsGutter(int x, int y0, int y1) => count(x, y0, x + 1, y1) <= math.max(1, ((y1 - y0) * 0.006).floor());

  final minGapY = math.max(2, (h * 0.004).round());
  final minGapX = math.max(2, (w * 0.004).round());
  final leaves = <List<int>>[]; // [x0,y0,x1,y1]

  // Splits [a,b) into content runs separated by gutter runs of at least minGap.
  List<List<int>> split(int a, int b, bool Function(int) isGutter, int minGap) {
    final runs = <List<int>>[];
    int? start;
    var gap = 0;
    for (var i = a; i < b; i++) {
      if (isGutter(i)) {
        gap++;
        if (start != null && gap >= minGap) {
          runs.add([start, i - gap + 1]);
          start = null;
        }
      } else {
        start ??= i;
        gap = 0;
      }
    }
    if (start != null) {
      var end = b;
      while (end > start && isGutter(end - 1)) {
        end--;
      }
      runs.add([start, end]);
    }
    return runs;
  }

  void cut(int x0, int y0, int x1, int y1, int depth) {
    // Trim surrounding background.
    while (y0 < y1 && rowIsGutter(y0, x0, x1)) {
      y0++;
    }
    while (y1 > y0 && rowIsGutter(y1 - 1, x0, x1)) {
      y1--;
    }
    while (x0 < x1 && colIsGutter(x0, y0, y1)) {
      x0++;
    }
    while (x1 > x0 && colIsGutter(x1 - 1, y0, y1)) {
      x1--;
    }
    if (x1 - x0 < 2 || y1 - y0 < 2) return;

    if (depth < 12) {
      final rows = split(y0, y1, (y) => rowIsGutter(y, x0, x1), minGapY);
      if (rows.length > 1) {
        for (final r in rows) {
          cut(x0, r[0], x1, r[1], depth + 1);
        }
        return;
      }
      final cols = split(x0, x1, (x) => colIsGutter(x, y0, y1), minGapX);
      if (cols.length > 1) {
        final ordered = input.rightToLeft ? cols.reversed : cols;
        for (final c in ordered) {
          cut(c[0], y0, c[1], y1, depth + 1);
        }
        return;
      }
    }
    leaves.add([x0, y0, x1, y1]);
  }

  cut(0, 0, w, h, 0);

  // 3. Drop specks (page numbers, stray marks) and normalize.
  final panels = <PanelRect>[];
  for (final l in leaves) {
    final r = PanelRect(l[0] / w, l[1] / h, l[2] / w, l[3] / h);
    if (r.area < 0.012 || r.width < 0.06 || r.height < 0.04) continue;
    panels.add(r.inflate(0.006, 0.006 * w / h));
  }

  // A page with a single panel is read as a whole page.
  if (panels.length <= 1) return const [];
  return panels;
}

/// Sorts panels into reading order: rows of overlapping panels top to
/// bottom, each row left to right (or right to left). Used after manual edits.
List<PanelRect> sortReadingOrder(List<PanelRect> panels, {bool rightToLeft = false}) {
  final rest = [...panels]..sort((a, b) => a.top.compareTo(b.top));
  final out = <PanelRect>[];
  while (rest.isNotEmpty) {
    final first = rest.removeAt(0);
    final row = [first];
    var rowBottom = first.bottom;
    // A panel belongs to the row if its top starts above the row's vertical middle.
    rest.removeWhere((p) {
      final inRow = p.top < first.top + (rowBottom - first.top) * 0.5;
      if (inRow) {
        row.add(p);
        rowBottom = math.max(rowBottom, p.bottom);
      }
      return inRow;
    });
    row.sort((a, b) => rightToLeft ? b.cx.compareTo(a.cx) : a.cx.compareTo(b.cx));
    out.addAll(row);
  }
  return out;
}
