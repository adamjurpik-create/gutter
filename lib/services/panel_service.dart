import 'dart:isolate';
import 'dart:ui' as ui;

import 'library.dart';
import 'panel_detector.dart';

/// Width the page is shrunk to before detection. Gutters survive this easily
/// and it keeps detection to a few milliseconds per page.
const _detectWidth = 480;

/// Returns the panels of page [index], from the comic's cache or by running
/// detection (and caching the result).
Future<PagePanels> panelsFor(Comic comic, int index, {required bool rightToLeft}) async {
  final cached = comic.panels[index];
  if (cached != null && (cached.edited || cached.rightToLeft == rightToLeft)) return cached;

  final bytes = await comic.pageFile(index).readAsBytes();
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final descriptor = await ui.ImageDescriptor.encoded(buffer);
  final aspect = descriptor.width / descriptor.height;
  final targetW = descriptor.width > _detectWidth ? _detectWidth : descriptor.width;
  final codec = await descriptor.instantiateCodec(targetWidth: targetW);
  final frame = await codec.getNextFrame();
  final img = frame.image;
  final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
  final w = img.width, h = img.height;
  img.dispose();
  codec.dispose();
  descriptor.dispose();
  buffer.dispose();

  final rgba = data!.buffer.asUint8List();
  final rects = await Isolate.run(() => detectPanels(PanelDetectInput(rgba, w, h, rightToLeft: rightToLeft)));
  final result = PagePanels(aspect, rects, rightToLeft: rightToLeft);
  comic.panels[index] = result;
  await comic.save();
  return result;
}
