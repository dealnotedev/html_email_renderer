import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// The bounds of the pixels that [colors] cover in the painted view, in
/// logical pixels; null for a colour that is not drawn.
///
/// Boxes reported by the text engine need not be where it draws the
/// glyphs. With the default test font, whose letters fill their boxes, the
/// ink of coloured text is exactly its box.
Future<List<Rect?>> paintedInk(WidgetTester tester, List<Color> colors) async {
  final view = tester.binding.renderViews.single;
  final layer = view.debugLayer! as OffsetLayer;
  final ratio = view.flutterView.devicePixelRatio;
  final physical = Offset.zero & view.flutterView.physicalSize;
  final (data, width, height) = (await tester.runAsync(() async {
    final image = await layer.toImage(physical);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final result = (bytes!, image.width, image.height);
    image.dispose();
    return result;
  }))!;
  return [
    for (final color in colors) _bounds(data, width, height, color, ratio),
  ];
}

Rect? _bounds(ByteData data, int width, int height, Color color, double ratio) {
  final value = color.toARGB32();
  // RGBA bytes, opaque.
  final wanted = (value << 8 | 0xff) & 0xffffffff;
  int? left, top, right, bottom;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      if (data.getUint32((y * width + x) * 4) != wanted) continue;
      left = left == null || x < left ? x : left;
      right = right == null || x > right ? x : right;
      top ??= y;
      bottom = y;
    }
  }
  if (left == null) return null;
  return Rect.fromLTRB(
    left / ratio,
    top! / ratio,
    (right! + 1) / ratio,
    (bottom! + 1) / ratio,
  );
}
