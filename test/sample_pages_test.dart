import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:gutter/services/panel_detector.dart';

/// Runs detection on the bundled sample comic, decoded the same way the app does.
void main() {
  Future<List<PanelRect>> detect(WidgetTester tester, String file) async {
    return (await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(File(file).readAsBytesSync(), targetWidth: 480);
      final img = (await codec.getNextFrame()).image;
      final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      return detectPanels(PanelDetectInput(data!.buffer.asUint8List(), img.width, img.height));
    }))!;
  }

  const expected = {'page1.png': 4, 'page2.png': 6, 'page3.png': 4, 'page4.png': 0};
  for (final e in expected.entries) {
    testWidgets('sample ${e.key} has ${e.value} panels', (tester) async {
      final panels = await detect(tester, 'assets/sample/${e.key}');
      expect(panels.length, e.value, reason: panels.join('\n'));
    });
  }

  testWidgets('page 3 reads tall left panel before the right stack', (tester) async {
    final p = await detect(tester, 'assets/sample/page3.png');
    expect(p[0].height, greaterThan(0.5));
    expect(p[1].left, greaterThan(0.5));
    expect(p[2].top, greaterThan(p[1].top));
    expect(p[3].width, greaterThan(0.9));
  });
}
