import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:material_ui/material_ui.dart' show MemoryImage, RawImage;

import '../support/fixtures.dart';
import '../support/hosts.dart';
import '../support/test_fonts.dart';
import 'preview.dart';

/// The consent transition uses a local 2:1 illustration and no network.
class _LakeImages extends HtmlImageResolver {
  const _LakeImages(this.image, {this.allowed = false});

  final MemoryImage image;
  final bool allowed;

  @override
  HtmlImageResolution resolveRequest(HtmlImageRequest request) => allowed
      ? HtmlImageResolution.image(image)
      : const HtmlImageResolution.blocked();

  @override
  HtmlImageResolver? allowingRemoteImages() =>
      allowed ? null : _LakeImages(image, allowed: true);
}

Future<MemoryImage> _lake() async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  const bounds = ui.Rect.fromLTWH(0, 0, 600, 300);
  final paint = ui.Paint()
    ..shader = ui.Gradient.linear(
      ui.Offset.zero,
      const ui.Offset(0, 300),
      const [
        ui.Color(0xffef9a74),
        ui.Color(0xffffe5aa),
        ui.Color(0xff7bb8b2),
        ui.Color(0xff257984),
      ],
      const [0, .56, .61, 1],
    );
  canvas.drawRect(bounds, paint);
  paint
    ..shader = null
    ..color = const ui.Color(0xfffff1c6);
  canvas.drawCircle(const ui.Offset(370, 94), 52, paint);
  void layer(int color, List<(int, int)> points) {
    final path = ui.Path()
      ..moveTo(points.first.$1.toDouble(), points.first.$2.toDouble());
    for (final (x, y) in points.skip(1)) {
      path.lineTo(x.toDouble(), y.toDouble());
    }
    canvas.drawPath(path..close(), paint..color = ui.Color(color));
  }

  layer(0xffaa7775, [
    (0, 174),
    (0, 115),
    (77, 65),
    (184, 128),
    (280, 74),
    (371, 132),
    (486, 58),
    (600, 127),
    (600, 174),
  ]);
  layer(0xff516d79, [
    (0, 178),
    (0, 66),
    (112, 112),
    (212, 105),
    (322, 151),
    (469, 121),
    (600, 74),
    (600, 178),
  ]);
  layer(0xff215562, [
    (0, 189),
    (0, 96),
    (115, 133),
    (244, 165),
    (278, 178),
    (510, 166),
    (600, 128),
    (600, 179),
    (270, 179),
  ]);
  for (var i = 0; i < 12; i++) {
    final width = 12.0 + (i * 31 % 67);
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        ui.Rect.fromCenter(
          center: ui.Offset(356.0 + (i * 29 % 44), 183.0 + i * 7),
          width: width,
          height: 2,
        ),
        const ui.Radius.circular(1),
      ),
      paint..color = const ui.Color(0xfff5da99),
    );
  }
  layer(0xff103e45, [(0, 300), (0, 216), (86, 249), (185, 268), (274, 300)]);
  layer(0xff103e45, [
    (600, 300),
    (600, 195),
    (549, 229),
    (490, 244),
    (401, 300),
  ]);
  for (final (x, y, h) in [
    (36, 255, 140),
    (92, 265, 108),
    (136, 281, 63),
    (514, 250, 78),
    (561, 233, 121),
  ]) {
    for (var i = 0; i < 3; i++) {
      final base = y - i * h ~/ 4, half = (5 - i) * h ~/ 22;
      layer(0xff103e45, [
        (x - half, base),
        (x, base - h ~/ 2),
        (x + half, base),
      ]);
    }
  }
  final picture = recorder.endRecording();
  final image = picture.toImageSync(600, 300);
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return MemoryImage(bytes!.buffer.asUint8List());
  } finally {
    image.dispose();
    picture.dispose();
  }
}

void main() {
  final html = readFixture('reader_acceptance/lake_route.html');
  const preview = bool.fromEnvironment('HTML_EMAIL_RENDERER_LAKE_PREVIEWS');
  late MemoryImage image;
  setUpAll(() async => image = await _lake());
  for (final scroll in [false, true]) {
    final reader = scroll ? 'HtmlEmailScrollView' : 'HtmlEmailView';
    for (final (width, scale) in [(320, 1), (320, 2), (390, 1), (680, 1)]) {
      testWidgets(
        '$reader lake newsletter at $width px with ${scale * 100}% text',
        (tester) async {
          await tester.binding.setSurfaceSize(ui.Size(width.toDouble(), 600));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final controller = HtmlEmailController();
          addTearDown(controller.dispose);
          final taps = <String>[];
          final config = HtmlRenderConfig(
            imageResolver: _LakeImages(image),
            defaultFontFamily: htmlTestSans,
            overflow: HtmlOverflowStrategy.fitToWidth,
            links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
          );
          await tester.pumpWidget(
            htmlEmailTestHost(
              scroll
                  ? HtmlEmailScrollView(
                      html: html,
                      config: config,
                      controller: controller,
                    )
                  : HtmlEmailView(
                      html: html,
                      config: config,
                      controller: controller,
                    ),
              width: width.toDouble(),
              textScale: scale.toDouble(),
              scrollable: !scroll,
            ),
          );
          await tester.pumpAndSettle();
          const host = 'https://walk.example.test/lake';
          final title = textRect(tester, 'Тропа к озеру');
          final meta = textRect(tester, 'Пешком');
          final bottom = ui.Offset(width / 2, meta.top - 32);
          expect(find.byType(RawImage), findsNothing);
          if (preview && !scroll) {
            await writeReaderPreview(
              tester,
              controller,
              'lake-$width-${scale}x-blocked',
            );
          }
          await tester.tapAt(bottom);
          await tester.pumpAndSettle();
          expect(taps, ['$host/photo']);
          expect(controller.loadRemoteImages(), isTrue);
          await settle(tester);
          final photo = tester.getRect(find.byType(RawImage));
          expect(
            tester.widget<RawImage>(find.byType(RawImage)).image,
            isNotNull,
          );
          expect(photo.width, closeTo(width > 540 ? 540 : width, .1));
          expect(photo.height, closeTo(photo.width / 2, .1));
          expect(photo.center.dx, closeTo(width / 2, .1));
          expect(photo.contains(bottom), isTrue);
          expect(photo.bottom, lessThan(meta.top));
          expect(textRect(tester, 'Пешком'), meta);
          expect(textRect(tester, 'Тропа к озеру'), title);
          await tester.tapAt(bottom);
          await tester.pumpAndSettle();
          expect(taps, ['$host/photo', '$host/photo']);
          if (preview && !scroll) {
            await writeReaderPreview(
              tester,
              controller,
              'lake-$width-${scale}x-loaded',
            );
          }
          final result = await controller.find('Карта тропы');
          await tester.pumpAndSettle();
          expect(result.matchCount, 1);
          await checkLinkFragments(
            tester,
            visibleWordRects(tester, 'Карта тропы'),
            taps,
            '$host/map',
          );
        },
      );
    }
  }
}
