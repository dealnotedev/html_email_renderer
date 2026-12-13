import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import '../support/hosts.dart';

// Two opaque bars on a transparent background. The two placements of the
// same image need different backing colours for the appropriate bar to show.
Future<String> _transparentLogo() async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  for (final (x, color) in [(8.0, 0xff111111), (40.0, 0xfffafafa)]) {
    canvas.drawRect(Rect.fromLTWH(x, 4, 16, 16), Paint()..color = Color(color));
  }
  final picture = recorder.endRecording();
  final image = picture.toImageSync(64, 24);
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return 'data:image/png;base64,${base64Encode(data!.buffer.asUint8List())}';
  } finally {
    image.dispose();
    picture.dispose();
  }
}

Future<Color Function(Offset)> _capture(
  WidgetTester tester,
  GlobalKey key,
) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = boundary.toImageSync();
  final width = image.width;
  try {
    final rgba = await tester.runAsync(() => image.toByteData());
    return (point) {
      final p = boundary.globalToLocal(point);
      final i = (p.dy.floor() * width + p.dx.floor()) * 4;
      return Color.fromARGB(
        rgba!.getUint8(i + 3),
        rgba.getUint8(i),
        rgba.getUint8(i + 1),
        rgba.getUint8(i + 2),
      );
    };
  } finally {
    image.dispose();
  }
}

void main() {
  late String logo;
  setUpAll(() async => logo = await _transparentLogo());
  for (final scroll in [false, true]) {
    final reader = scroll ? 'HtmlEmailScrollView' : 'HtmlEmailView';
    Future<Color Function(Offset)> render(
      WidgetTester tester,
      String html,
      List<String> taps, {
      bool withImages = false,
      HtmlEmailColorMode mode = HtmlEmailColorMode.dark,
    }) async {
      final key = GlobalKey();
      final config = HtmlRenderConfig(
        colorMode: mode,
        darkImageTreatment: HtmlDarkImageTreatment.recommended,
        links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
      );
      await tester.pumpWidget(
        htmlEmailTestHost(
          RepaintBoundary(
            key: key,
            child: scroll
                ? HtmlEmailScrollView(html: html, config: config)
                : HtmlEmailView(html: html, config: config),
          ),
          brightness: Brightness.dark,
          width: 320,
          scrollable: !scroll,
        ),
      );
      if (withImages) await settle(tester);
      await tester.pumpAndSettle();
      return _capture(tester, key);
    }

    testWidgets('$reader preserves logo ink on dark and adapted light panels', (
      tester,
    ) async {
      const url = 'https://example.test/home';
      final html =
          '<body style="background:#fff">'
          '<div style="background:#101828"><img style="display:block" src="$logo" width="64" height="24" alt="Header"></div>'
          '<a href="$url"><img style="display:block" src="$logo" width="64" height="24" alt="Visit site"></a></body>';
      final taps = <String>[];
      final pixel = await render(tester, html, taps, withImages: true);
      final logos = tester
          .renderObjectList<RenderImage>(find.byType(RawImage))
          .toList();
      expect(logos, hasLength(2));
      for (final image in logos) {
        expect(image.size, const Size(64, 24));
        expect(
          pixel(image.localToGlobal(const Offset(16, 12))),
          const Color(0xff111111),
        );
        expect(
          pixel(image.localToGlobal(const Offset(48, 12))),
          const Color(0xfffafafa),
        );
      }
      const gap = Offset(32, 12);
      final header = pixel(logos.first.localToGlobal(gap));
      expect(header, pixel(logos.first.localToGlobal(const Offset(88, 12))));
      expect(
        HtmlOklabColorTransform.contrast(const Color(0xfffafafa), header),
        greaterThan(12),
      );
      expect(pixel(logos.last.localToGlobal(gap)), const Color(0xfff2f2f2));
      await tester.tapAt(logos.last.localToGlobal(gap));
      await tester.pumpAndSettle();
      expect(taps, [url]);
    });

    testWidgets(
      '$reader switches to author button colours without inverting them',
      (tester) async {
        const url = 'https://example.test/invoice';
        const html =
            '''
<meta name="color-scheme" content="light dark">
<style>
a {display:block;padding:16px;color:#fff;background:#103060}
@media (prefers-color-scheme:dark) {
  a {color:#103060;background:#fff}
}
</style>
<a href="$url">Pay</a>
''';
        const navy = Color(0xff103060);
        const white = Color(0xffffffff);
        final taps = <String>[];
        for (final (mode, foreground, background) in [
          (HtmlEmailColorMode.original, white, navy),
          (HtmlEmailColorMode.dark, navy, white),
        ]) {
          final pixel = await render(tester, html, taps, mode: mode);
          final label = textRect(tester, 'P');
          expect(pixel(label.center), foreground);
          expect(pixel(label.topCenter - const Offset(0, 6)), background);
          await checkLinkFragments(
            tester,
            visibleWordRects(tester, 'Pay'),
            taps,
            url,
          );
        }
      },
    );

    for (final gradient in ['#fff,#ffeb3b', '#ffeb3b,#fff', '#fff,#777']) {
      testWidgets(
        '$reader keeps a gradient button readable on a dark canvas $gradient',
        (tester) async {
          const url = 'https://example.test/order';
          final html =
              '<body>'
              '<a href="$url" style="display:block;text-align:center;'
              'background:linear-gradient(90deg,$gradient);'
              'color:#111;font-size:16px;padding:16px">Check order now</a></body>';
          final taps = <String>[];
          final pixel = await render(tester, html, taps);
          // Sample the centres of the block test glyphs and the matching
          // x-coordinates above the label. Avoid edges and the underline.
          final labels = [
            for (final word in ['C', 'o', 'w']) textRect(tester, word),
          ];
          for (final label in labels) {
            final fg = pixel(label.center);
            final bg = pixel(label.topCenter - const Offset(0, 6));
            expect(
              HtmlOklabColorTransform.contrast(fg, bg),
              greaterThanOrEqualTo(4.5),
              reason: '$fg on $bg at $label',
            );
          }
          await checkLinkFragments(
            tester,
            visibleWordRects(tester, 'Check order now'),
            taps,
            url,
          );
        },
      );
    }
  }
}
