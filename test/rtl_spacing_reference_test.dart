import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import 'support/fixtures.dart';
import 'support/hosts.dart';

void main() {
  for (final width in [375.0, 680.0]) {
    testWidgets(
      'RTL inline-start padding paints like right padding at $width px',
      (tester) async {
        const key = ValueKey('message');
        final message = find.byKey(key);
        Future<void> render(String html) async {
          await tester.pumpWidget(
            htmlEmailTestHost(
              RepaintBoundary(
                key: key,
                child: ColoredBox(
                  color: const Color(0xffffffff),
                  child: HtmlEmailView(html: html),
                ),
              ),
              width: width,
            ),
          );
          await tester.pumpAndSettle();
        }

        final logical = readSyntheticFixture('rtl_document.html');
        const padding = 'padding-inline-start:12px';
        expect(logical, contains(padding));
        // Render both versions on the same engine so glyph rasterization
        // differences between platforms cannot hide a one-pixel shift.
        await render(logical.replaceFirst(padding, 'padding-right:12px'));
        final reference = tester
            .renderObject<RenderRepaintBoundary>(message)
            .toImageSync();
        addTearDown(reference.dispose);
        expect(reference.width, width.toInt());
        await render(logical);
        await expectLater(message, matchesReferenceImage(reference));
      },
    );
  }
}
