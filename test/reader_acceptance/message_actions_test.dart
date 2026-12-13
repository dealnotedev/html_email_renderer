import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fixtures.dart';
import '../support/hosts.dart';
import '../support/test_images.dart';

const _widths = [320.0, 360.0, 390.0, 430.0, 680.0];

Iterable<(double, double)> _viewports(String fixture) sync* {
  for (final width in _widths) {
    yield (width, 1);
  }
  if (fixture.startsWith('reader_acceptance/')) yield (320, 2);
}

Future<void> _setSmallScreen(WidgetTester tester, double width) async {
  await tester.binding.setSurfaceSize(Size(width, 480));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

Widget _host(
  String html,
  HtmlRenderConfig config, {
  required bool scroll,
  required double width,
  double textScale = 1,
  HtmlEmailController? controller,
}) => htmlEmailTestHost(
  scroll
      ? HtmlEmailScrollView(html: html, config: config, controller: controller)
      : HtmlEmailView(html: html, config: config, controller: controller),
  width: width,
  textScale: textScale,
  scrollable: !scroll,
);

// Choose unique pieces of text and link labels so that the search result,
// the visible glyphs and the tap all refer to the same content.
const _messages = <String, ({List<String> text, Map<String, String> links})>{
  'reader_acceptance/sign_in_code.html': (
    text: ['084217', '10 minutes'],
    links: {'Review sign-in': 'https://account.example.test/security/new'},
  ),
  'reader_acceptance/receipt.html': (
    text: ['INV-3048', 'EUR 163.20', '12 June 2026'],
    links: {
      'Receipt PDF': 'https://billing.example.test/3048?file=pdf&lang=en',
    },
  ),
  'reader_acceptance/appointment_rtl.html': (
    text: ['موعد الزيارة', 'B-17', '13:30'],
    links: {'تأكيد الموعد': 'https://calendar.example.test/visit/17'},
  ),
  'reader_acceptance/boarding_pass.html': (
    text: ['FL 801', 'Gate 14', 'Seat 22A'],
    links: {'Show pass': 'https://travel.example.test/pass/801'},
  ),
  'synthetic/quotes_and_replies.html': (
    text: [
      'Thanks for the field report.',
      'Earlier observation',
      'Notes from Tuesday',
    ],
    links: {},
  ),
  'synthetic/newsletter_full.html': (
    text: ['Weekly field guide', 'Friday field workshop', '次の散歩は日曜日です。'],
    links: {
      'Read the route': 'https://example.test/walk',
      'View the calendar': 'https://example.test/calendar',
      'the organizers': 'mailto:help@example.test',
    },
  ),
  'synthetic/bulletproof_buttons.html': (
    text: [],
    links: {
      'Open guide': 'https://example.test/start',
      'Read details': 'https://example.test/details',
    },
  ),
};

void main() {
  for (final scroll in [false, true]) {
    const invitation = 'reader_acceptance/image_invitation.html';
    for (final (width, scale) in _viewports(invitation)) {
      final reader = scroll ? 'HtmlEmailScrollView' : 'HtmlEmailView';
      final suffix = scale == 1 ? '' : ' with 200% text';
      testWidgets('image invitation in $reader at ${width.toInt()} px$suffix', (
        tester,
      ) async {
        if (scale > 1) await _setSmallScreen(tester, width);
        final taps = <String>[];
        final config = HtmlRenderConfig(
          overflow: HtmlOverflowStrategy.fitToWidth,
          links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
          imageResolver: DefaultHtmlImageResolver(
            inlineAttachments: {
              'invitation@example.test': base64Decode(
                kEncoded4By2Png.split(',').last,
              ),
            },
          ),
        );
        await tester.pumpWidget(
          _host(
            readFixture(invitation),
            config,
            width: width,
            textScale: scale,
            scroll: scroll,
          ),
        );
        await settle(tester);
        final image = find.byType(RawImage);
        final decoded = tester.widget<RawImage>(image).image;
        expect((decoded?.width, decoded?.height), (4, 2));
        final bounds = tester.getRect(image);
        expect(bounds.left, greaterThanOrEqualTo(-0.1));
        expect(bounds.right, lessThanOrEqualTo(width + 0.1));
        expect(bounds.width, closeTo(width.clamp(0, 600), 0.1));
        await tester.tapAt(bounds.center);
        await tester.pumpAndSettle();
        expect(taps, ['https://events.example.test/invitations/17']);
      });
    }

    testWidgets('Tab reveals the boarding pass before Enter activates it in '
        '${scroll ? 'the scrolling view' : 'the box view'}', (tester) async {
      final html = readFixture('reader_acceptance/boarding_pass.html');
      final activated = <String>[];
      final config = HtmlRenderConfig(
        overflow: HtmlOverflowStrategy.fitToWidth,
        links: HtmlLinkCallbacks(onTap: (link) => activated.add(link.url)),
      );
      await tester.pumpWidget(_host(html, config, scroll: scroll, width: 360));
      await tester.pumpAndSettle();
      expect(textRect(tester, 'Show pass').left, greaterThan(360));
      // The scrolling view can receive focus on its selection region
      // before the first link. Allow either entry path.
      for (var stop = 0; stop < 2; stop++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        if (textRect(tester, 'Show pass').right <= 360.1) break;
      }
      expect(textRect(tester, 'Show pass').right, lessThanOrEqualTo(360.1));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(activated, ['https://travel.example.test/pass/801']);
    });
  }

  for (final entry in _messages.entries) {
    final html = readFixture(entry.key);
    for (final scroll in [false, true]) {
      for (final (width, scale) in _viewports(entry.key)) {
        final reader = scroll ? 'HtmlEmailScrollView' : 'HtmlEmailView';
        final suffix = scale == 1 ? '' : ' with 200% text';
        testWidgets('${entry.key} in $reader at ${width.toInt()} px$suffix', (
          tester,
        ) async {
          if (scale > 1) await _setSmallScreen(tester, width);
          final controller = HtmlEmailController();
          addTearDown(controller.dispose);
          final taps = <String>[];
          final config = HtmlRenderConfig(
            overflow: HtmlOverflowStrategy.fitToWidth,
            links: HtmlLinkCallbacks(onTap: (info) => taps.add(info.url)),
          );
          await tester.pumpWidget(
            _host(
              html,
              config,
              width: width,
              textScale: scale,
              scroll: scroll,
              controller: controller,
            ),
          );
          await tester.pumpAndSettle();

          final message = entry.value;
          final viewport = Rect.fromLTWH(
            0,
            0,
            width,
            tester.getSize(find.byType(Scaffold)).height,
          );
          for (final text in [...message.text, ...message.links.keys]) {
            final result = await controller.find(text, caseSensitive: true);
            await tester.pumpAndSettle();
            expect(result.matchCount, 1, reason: text);
            final words = visibleWordRects(tester, text);
            expect(words, isNotEmpty, reason: text);
            if (text == 'Receipt PDF' && scale > 1) {
              // The second line was below the fold even after a successful find.
              expect(words.last.top, greaterThan(words.first.top));
            }
            for (final bounds in words) {
              expect(
                viewport.inflate(0.1).intersect(bounds),
                bounds,
                reason: text,
              );
            }
            if (message.links[text] case final url?) {
              await checkLinkFragments(tester, words, taps, url);
            }
          }
        });
      }
    }
  }
}
