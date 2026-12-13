import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import 'support/hosts.dart';
import 'support/test_images.dart';

const _banner =
    '<img src="$kEncoded4By2Png" width="600" height="300" '
    'style="display:block" alt="Offer">';

Future<Rect> _visibleBanner(WidgetTester tester) async {
  await settle(tester);
  final image = find.byType(RawImage);
  expect(tester.widget<RawImage>(image).image, isNotNull);
  return tester.getRect(image);
}

void main() {
  testWidgets('a distinct banner frame keeps its declared height', (
    tester,
  ) async {
    await pumpHtmlEmail(
      tester,
      '<table role="presentation" width="600" height="360" cellspacing="0" cellpadding="0">'
      '<tr><td>$_banner</td></tr></table><div>Next</div>',
      width: 320,
      config: const HtmlRenderConfig(overflow: HtmlOverflowStrategy.fitToWidth),
    );
    final image = await _visibleBanner(tester);
    expect(image.height, closeTo(160, .5));
    expect(textRect(tester, 'Next').top, greaterThanOrEqualTo(360));
  });

  testWidgets('a banner table follows the scaled height of its only image', (
    tester,
  ) async {
    const url = 'https://example.test/story';
    final taps = <String>[];
    for (final width in [320.0, 720.0]) {
      await pumpHtmlEmail(
        tester,
        '<table role="presentation" width="600" height="300" cellspacing="0" cellpadding="0">'
        '<tr><td><a href="$url">$_banner</a></td></tr></table><div>Next</div>',
        width: width,
        config: HtmlRenderConfig(
          overflow: HtmlOverflowStrategy.fitToWidth,
          pauseOffscreenImageAnimations: false,
          links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
        ),
      );
      final image = await _visibleBanner(tester);
      expect(image.top, closeTo(0, .5));
      expect(image.height, closeTo(width.clamp(0, 600) / 2, .5));
      expect(
        textRect(tester, 'Next').top - image.bottom,
        inInclusiveRange(0, 5),
      );
      await tester.tapAt(image.center);
      expect(taps.removeLast(), url);
    }
  });

  testWidgets('a banner stays inside its tappable inline link', (tester) async {
    var tapped = false;
    await pumpHtmlEmail(
      tester,
      '<a href="https://example.test/offer" style="display:inline-block;width:280px">'
      '$_banner</a>'
      '<div style="font-size:16px">Details</div>',
      width: 320,
      config: HtmlRenderConfig(
        overflow: HtmlOverflowStrategy.fitToWidth,
        pauseOffscreenImageAnimations: false,
        links: HtmlLinkCallbacks(onTap: (_) => tapped = true),
      ),
    );
    final banner = await _visibleBanner(tester);
    await tester.tapAt(banner.bottomRight - const Offset(4, 4));
    expect(tapped, isTrue);
    expect(banner.size, const Size(280, 140));
    expect(textRect(tester, 'Details').height, closeTo(16, .1));
  });

  testWidgets('a blocked spacer preserves enlarged text size', (tester) async {
    const text = '<div style="font-size:16px">Details</div>';
    const config = HtmlRenderConfig(overflow: HtmlOverflowStrategy.fitToWidth);
    await pumpHtmlEmail(tester, text, config: config, width: 320, textScale: 2);
    final original = textRect(tester, 'Details');
    await pumpHtmlEmail(
      tester,
      '<table role="presentation" width="640" cellspacing="0" cellpadding="0">'
      '<tr><td width="640"><img style="display:block" alt="" '
      'src="https://example.test/spacer" width="640" height="1"></td></tr>'
      '</table>$text',
      config: config,
      width: 320,
      textScale: 2,
    );
    final details = textRect(tester, 'Details');
    expect(details.size, original.size);
    expect(details.top - original.top, inInclusiveRange(0, 1));
  });

  for (final width in [320.0, 390.0]) {
    testWidgets('linked banner fits its padded cell at $width', (tester) async {
      final taps = <String>[];
      await pumpHtmlEmail(
        tester,
        '<table role="presentation" width="640" cellpadding="0" cellspacing="0">'
        '<tr><td width="600" style="padding:0 20px">'
        '<a href="https://example.test/offer">$_banner</a></td></tr>'
        '<tr><td width="640" style="font-size:16px">Details</td></tr>'
        '</table>',
        width: width,
        config: HtmlRenderConfig(
          overflow: HtmlOverflowStrategy.fitToWidth,
          pauseOffscreenImageAnimations: false,
          links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
        ),
      );
      final banner = await _visibleBanner(tester);
      expect(banner.left, closeTo(20, .5));
      expect(banner.right, closeTo(width - 20, .5));
      expect(banner.height, closeTo((width - 40) / 2, .5));
      final details = textRect(tester, 'Details');
      expect(details.top, greaterThanOrEqualTo(banner.bottom));
      expect(details.height, closeTo(16, .1));
      await tester.tapAt(banner.bottomRight - const Offset(4, 4));
      expect(taps, ['https://example.test/offer']);
    });
  }
}
