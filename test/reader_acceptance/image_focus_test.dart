import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import '../support/hosts.dart';

// The three panels make the visible part of a cropped banner unambiguous.
Future<String> _banner() async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  const panels = [0xffff0000, 0xff00ff00, 0xff0000ff];
  for (var i = 0; i < panels.length; i++) {
    canvas.drawRect(
      Rect.fromLTWH(i * 40.0, 0, 40, 40),
      Paint()..color = Color(panels[i]),
    );
  }
  final picture = recorder.endRecording();
  final image = picture.toImageSync(120, 40);
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return 'data:image/png;base64,${base64Encode(bytes!.buffer.asUint8List())}';
  } finally {
    image.dispose();
    picture.dispose();
  }
}

void main() {
  late String banner;
  setUpAll(() async => banner = await _banner());
  test(
    'diagnostics distinguish supported image positions from invalid or unsupported offsets',
    () {
      const html =
          '<style>img { object-position:0 0; object-position:bottom left; '
          'object-position:top 20% right 10%; object-position:right left; '
          'object-position:12px 0; object-position:250% }</style>';
      expect(analyzeHtmlEmail(html).unsupportedFeatures, const [
        HtmlUnsupportedFeature(
          HtmlUnsupportedFeatureKind.cssValue,
          'object-position',
          3,
        ),
      ]);
    },
  );
  const red = 0xff0000ff;
  const green = 0x00ff00ff;
  const blue = 0x0000ffff;
  for (final scroll in [false, true]) {
    final reader = scroll ? 'HtmlEmailScrollView' : 'HtmlEmailView';
    for (final (fit, position, y, left, right) in [
      ('cover', 'right center', 30, blue, blue),
      ('cover', 'var(--focus)', 30, red, green),
      ('cover', 'initial', 30, green, green),
      ('cover', 'inherit', 30, red, red),
      ('contain', 'bottom', 50, red, blue),
    ]) {
      testWidgets('$reader positions a banner with $fit and $position', (
        tester,
      ) async {
        final key = GlobalKey();
        final html =
            '<style>img { display:block;object-fit:$fit;object-position:$position }</style>'
            '<div style="--focus:25% 50%;object-position:left"><img width="60" height="60" src="$banner"></div>';
        HtmlRenderReport? report;
        final config = HtmlRenderConfig(
          overflow: HtmlOverflowStrategy.fitToWidth,
          onRenderReport: (value) => report = value,
        );
        await tester.pumpWidget(
          htmlEmailTestHost(
            RepaintBoundary(
              key: key,
              child: SizedBox(
                height: 80,
                child: scroll
                    ? HtmlEmailScrollView(html: html, config: config)
                    : HtmlEmailView(html: html, config: config),
              ),
            ),
            width: 320,
            scrollable: !scroll,
          ),
        );
        await settle(tester);
        final box =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = box.toImageSync();
        try {
          final bytes = await tester.runAsync(() => image.toByteData());
          // Only sample the interiors of two colour panels, away from
          // interpolated edges. The rest of the layout can vary.
          int rgba(int x) => bytes!.getUint32(4 * (image.width * y + x));
          expect([rgba(15), rgba(45)], [left, right]);
        } finally {
          image.dispose();
        }
        expect(report?.unsupportedFeatures, isEmpty);
      });
    }
  }
}
