import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

/// Optional full-message capture for manual inspection of the box reader.
Future<List<File>> writeReaderPreview(
  WidgetTester tester,
  HtmlEmailController controller,
  String name,
) async {
  final files = <File>[];
  await tester.runAsync(() async {
    final images = await controller.captureImages(pixelRatio: 2);
    try {
      for (final (index, image) in images.indexed) {
        final suffix = index == 0 ? '' : '-part${index + 1}';
        final bytes = await image.toByteData(format: ImageByteFormat.png);
        files.add(
          File('build/$name$suffix.png')
            ..writeAsBytesSync(bytes!.buffer.asUint8List()),
        );
      }
    } finally {
      for (final image in images) {
        image.dispose();
      }
    }
  });
  expect(files, isNotEmpty);
  return files;
}
