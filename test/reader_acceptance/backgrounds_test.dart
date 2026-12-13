import 'dart:ui' show ImageByteFormat;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import '../support/hosts.dart';

void main() {
  for (final scroll in [false, true]) {
    final reader = scroll ? 'HtmlEmailScrollView' : 'HtmlEmailView';
    for (final (repeat, size) in [
      ('round no-repeat', '120px auto'),
      ('no-repeat round', 'auto 48px'),
    ]) {
      testWidgets('$reader keeps the fallback banner shaded with $repeat', (
        tester,
      ) async {
        final key = GlobalKey();
        const url = 'https://offer.example.test/details';
        final html =
            '<div style="height:128px;background-color:white;'
            'background-image:url(https://images.example.test/hero.png),'
            'linear-gradient(90deg,#143993,#2259d7);'
            'background-size:cover,$size;background-repeat:no-repeat,$repeat">'
            '<a href="$url" style="color:white">Offer</a></div>';
        final taps = <String>[];
        final reports = <HtmlImageReport>[];
        final config = HtmlRenderConfig(
          overflow: HtmlOverflowStrategy.fitToWidth,
          onImageReport: reports.add,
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
            width: 320,
            scrollable: !scroll,
          ),
        );
        await tester.pumpAndSettle();
        expect(reports.last.blockedBackgrounds, 1);
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = boundary.toImageSync();
        addTearDown(image.dispose);
        final rgba = await tester.runAsync(
          () => image.toByteData(format: ImageByteFormat.rawRgba),
        );
        // Three tiles fill the repeated axis. Sample across the two
        // fractional joins as well as the far edge. Neither should show
        // a white stripe through the dark fallback behind the link.
        for (final x in [48, 106, 155, 213, 303]) {
          for (final y in [24, 42, 64, 85, 120]) {
            final offset = (y * image.width + x) * 4;
            expect(rgba!.getUint8(offset), lessThan(64), reason: 'at $x, $y');
            expect(rgba.getUint8(offset + 2), greaterThan(100));
          }
        }
        await checkLinkFragments(
          tester,
          visibleWordRects(tester, 'Offer'),
          taps,
          url,
        );
      });
    }
  }
}
