// Memory limits that hold whatever an image declares: an animation is never
// shown at more than the decoded limits (the engine ignores the decode size
// of an animation's frames), and an image with too many source pixels is
// refused from its header, before the bitmap is allocated.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:html_email_renderer/src/images/image_sniff.dart';
import 'package:flutter_test/flutter_test.dart';

/// A GIF of [frames] red one-pixel frames on a canvas of [width] x [height].
Uint8List _gif(int width, int height, {int frames = 2}) => Uint8List.fromList([
  ...ascii.encode('GIF89a'),
  width & 0xFF, width >> 8, height & 0xFF, height >> 8, //
  0x80, 0, 0, // a global table of two colours
  0xFF, 0, 0, 0, 0, 0xFF,
  for (var i = 0; i < frames; i++) ...[
    0x21, 0xF9, 4, 0, 10, 0, 0, 0, // 100 ms
    0x2C, 0, 0, 0, 0, 1, 0, 1, 0, 0,
    2, 2, 0x44, 0x01, 0, // one pixel of colour 0
  ],
  0x3B,
]);

int _crc(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc ^= byte;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
    }
  }
  return crc ^ 0xFFFFFFFF;
}

List<int> _uint32(int value) => [
  value >> 24 & 0xFF, value >> 16 & 0xFF, value >> 8 & 0xFF, value & 0xFF, //
];

/// A black 1-bit greyscale PNG; with [pixels] false its image data is
/// missing, so it fails as soon as anything decodes it.
Uint8List _png(int width, int height, {bool pixels = true}) {
  List<int> chunk(String type, List<int> data) {
    final body = [...ascii.encode(type), ...data];
    return [..._uint32(data.length), ...body, ..._uint32(_crc(body))];
  }

  return Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
    ...chunk('IHDR', [..._uint32(width), ..._uint32(height), 1, 0, 0, 0, 0]),
    ...chunk(
      'IDAT',
      pixels ? zlib.encode(Uint8List((width + 7) ~/ 8 * height + height)) : [],
    ),
    ...chunk('IEND', []),
  ]);
}

/// A grey one-component JPEG, sequential or only marked [progressive].
Uint8List _jpeg(int width, int height, {bool progressive = false}) {
  final blocks = ((width + 7) ~/ 8) * ((height + 7) ~/ 8);
  return Uint8List.fromList([
    0xFF, 0xD8, //
    0xFF, 0xE0, 0, 16, ...ascii.encode('JFIF'), 0, 1, 1, 0, 0, 1, 0, 1, 0, 0,
    0xFF, 0xDB, 0, 67, 0, ...List.filled(64, 1),
    0xFF, progressive ? 0xC2 : 0xC0, 0, 11, 8, //
    height >> 8, height & 0xFF, width >> 8, width & 0xFF, 1, 1, 0x11, 0,
    // One code each: a zero difference, and the end of the block.
    0xFF, 0xC4, 0, 20, 0x00, 1, ...List.filled(15, 0), 0,
    0xFF, 0xC4, 0, 20, 0x10, 1, ...List.filled(15, 0), 0,
    0xFF, 0xDA, 0, 8, 1, 1, 0, 0, 63, 0,
    ...List.filled(blocks ~/ 4 + 1, 0),
    0xFF, 0xD9,
  ]);
}

ImageCache get _cache => PaintingBinding.instance.imageCache;

/// Shows [bytes] as an attachment 100 px wide and returns the bitmap on
/// screen, or the error reported for the image.
Future<Object> _show(
  WidgetTester tester,
  Uint8List bytes, {
  DefaultHtmlImageResolver resolver = const DefaultHtmlImageResolver(),
  String attributes = 'width="100" height="100"',
}) async {
  _cache
    ..clear()
    ..clearLiveImages();
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(400, 800);
  addTearDown(tester.view.reset);
  final errors = <Object>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: HtmlEmailView(
          html: '<img src="cid:i" alt="Alt" $attributes>',
          config: HtmlRenderConfig(
            imageResolver: resolver.copyWith(inlineAttachments: {'i': bytes}),
            selection: const HtmlSelectionConfig(enabled: false),
            onImageError: (_, error) => errors.add(error),
          ),
        ),
      ),
    ),
  );
  final raw = find.byType(RawImage);
  for (var i = 0; i < 400; i++) {
    if (errors.isNotEmpty) break;
    if (raw.evaluate().isNotEmpty &&
        tester.widget<RawImage>(raw).image != null) {
      break;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  if (errors.isNotEmpty) return errors.single;
  final image = tester.widget<RawImage>(raw).image!;
  final size = Size(image.width.toDouble(), image.height.toDouble());
  await tester.pumpWidget(const SizedBox());
  return size;
}

Matcher _refused(String text) => isA<HtmlImageLoadException>()
    .having((e) => e.failure, 'failure', HtmlImageLoadFailure.tooLarge)
    .having((e) => e.message, 'message', contains(text));

void main() {
  group('an animation', () {
    testWidgets('within the decoded limits plays at its own size', (
      tester,
    ) async {
      expect(await _show(tester, _gif(300, 200)), const Size(300, 200));
    });

    testWidgets('above maxDecodedImagePixels shows its first frame, scaled '
        'like a still image', (tester) async {
      const resolver = DefaultHtmlImageResolver(maxDecodedImagePixels: 1000000);
      final animated = await _show(
        tester,
        _gif(2000, 1000),
        resolver: resolver,
      );
      expect(animated, const Size(128, 64));
      expect(
        await _show(tester, _gif(2000, 1000, frames: 1), resolver: resolver),
        animated,
      );
    });

    testWidgets('above maxDecodedImageDimension shows its first frame', (
      tester,
    ) async {
      final size =
          await _show(
                tester,
                _gif(3000, 30),
                resolver: const DefaultHtmlImageResolver(
                  maxDecodedImageDimension: 1000,
                  decodeAtLayoutSize: false,
                ),
              )
              as Size;
      expect(size, const Size(1000, 10));
    });

    testWidgets('keeps its intrinsic size when its frame is scaled', (
      tester,
    ) async {
      await _show(
        tester,
        _gif(300, 200),
        attributes: '',
        resolver: const DefaultHtmlImageResolver(maxDecodedImagePixels: 15000),
      );
      // Checked while the message is still mounted.
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: HtmlEmailView(
              html: '<img src="cid:i" style="display:block">',
              config: HtmlRenderConfig(
                imageResolver: DefaultHtmlImageResolver(
                  inlineAttachments: {'i': _gif(300, 200)},
                  maxDecodedImagePixels: 15000,
                ),
                selection: const HtmlSelectionConfig(enabled: false),
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
      }
      expect(tester.getSize(find.byType(RawImage)), const Size(300, 200));
      expect(
        tester.widget<RawImage>(find.byType(RawImage)).image!.width,
        lessThanOrEqualTo(150),
      );
    });

    testWidgets('above maxSourceImagePixels is refused', (tester) async {
      expect(
        await _show(
          tester,
          _gif(2000, 1000),
          resolver: const DefaultHtmlImageResolver(
            maxSourceImagePixels: 1000000,
          ),
        ),
        _refused('2000x1000'),
      );
    });

    testWidgets('is refused above half of it when its frame must be scaled', (
      tester,
    ) async {
      // The scaled frame takes a second bitmap of the full size.
      for (final (decoded, matcher) in [
        (1000000, _refused('2000x1000')),
        (2000000, equals(const Size(2000, 1000))),
      ]) {
        expect(
          await _show(
            tester,
            _gif(2000, 1000),
            resolver: DefaultHtmlImageResolver(
              maxDecodedImagePixels: decoded,
              maxSourceImagePixels: 3999999,
            ),
          ),
          matcher,
        );
      }
    });
  });

  group('an image with too many source pixels', () {
    const resolver = DefaultHtmlImageResolver(maxSourceImagePixels: 1000000);

    testWidgets('is refused before its pixels are decoded', (tester) async {
      // The missing pixels would make it undecodable.
      expect(
        await _show(tester, _png(2000, 1000, pixels: false)),
        isNot(_refused('')),
      );
      expect(
        await _show(
          tester,
          _png(2000, 1000, pixels: false),
          resolver: resolver,
        ),
        _refused('2000x1000'),
      );
    });

    testWidgets('fits up to the limit', (tester) async {
      expect(
        await _show(tester, _png(1000, 1000), resolver: resolver),
        const Size(128, 128),
      );
      expect(
        await _show(tester, _png(1001, 1000), resolver: resolver),
        _refused('1001x1000'),
      );
    });

    testWidgets('may be four times as large as a sequential JPEG, which '
        'decodes at a reduced size', (tester) async {
      expect(
        await _show(tester, _jpeg(2000, 2000), resolver: resolver),
        const Size(128, 128),
      );
      expect(
        await _show(tester, _jpeg(2001, 2000), resolver: resolver),
        _refused('2001x2000'),
      );
      // A progressive one is held whole while it decodes.
      expect(
        await _show(
          tester,
          _jpeg(2000, 2000, progressive: true),
          resolver: resolver,
        ),
        _refused('2000x2000'),
      );
    });

    testWidgets('is refused as a provider of the host too', (tester) async {
      final errors = <Object>[];
      final image = HtmlBoundedImage(
        MemoryImage(_png(2000, 1000, pixels: false)),
        maxDimension: 4096,
        maxPixels: 1 << 24,
        maxSourcePixels: 1000000,
      );
      image
          .resolve(ImageConfiguration.empty)
          .addListener(
            ImageStreamListener(
              (_, _) {},
              onError: (error, _) => errors.add(error),
            ),
          );
      for (var i = 0; i < 100 && errors.isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
      }
      expect(errors.single, _refused('2000x1000'));
    });
  });

  test('the default source limit admits photos of 64 megapixels', () {
    const limit = 9248 * 6944;
    expect(
      const DefaultHtmlImageResolver().maxSourceImagePixels,
      greaterThanOrEqualTo(limit),
    );
    // And a 200-megapixel phone photo as a JPEG.
    expect(
      const DefaultHtmlImageResolver().maxSourceImagePixels * 4,
      greaterThanOrEqualTo(16320 * 12240),
    );
  });

  test('the source limit takes part in equality and copies', () {
    const a = HtmlBoundedImage(
      AssetImage('a'),
      maxDimension: 10,
      maxPixels: 10,
      maxSourcePixels: 20,
    );
    const b = HtmlBoundedImage(
      AssetImage('a'),
      maxDimension: 10,
      maxPixels: 10,
      maxSourcePixels: 30,
    );
    expect(a, isNot(b));
    expect(a.withTargetWidth(128).maxSourcePixels, 20);
    expect(a.withScale(2).maxSourcePixels, 20);
    const resolver = DefaultHtmlImageResolver(maxSourceImagePixels: 5);
    expect(resolver.copyWith().maxSourceImagePixels, 5);
    expect(resolver.copyWith(maxSourceImagePixels: 6).maxSourceImagePixels, 6);
    expect(resolver.allowingRemoteImages().maxSourceImagePixels, 5);
    expect(
      () => DefaultHtmlImageResolver(maxSourceImagePixels: 0),
      throwsAssertionError,
    );
  });

  test('which JPEGs decode at a reduced size', () {
    expect(htmlDecodesReduced(_jpeg(16, 16)), isTrue);
    expect(htmlDecodesReduced(_jpeg(16, 16, progressive: true)), isFalse);
    expect(htmlDecodesReduced(_png(16, 16)), isFalse);
    // Two components in separate scans.
    final jpeg = _jpeg(16, 16);
    final components = jpeg.indexOf(0xC0) + 8;
    expect(
      htmlDecodesReduced(Uint8List.fromList(jpeg)..[components] = 2),
      isFalse,
    );
    // Truncated anywhere, it is not one.
    for (var length = 0; length < jpeg.indexOf(0xDA); length++) {
      expect(htmlDecodesReduced(jpeg.sublist(0, length)), isFalse);
    }
  });
}
