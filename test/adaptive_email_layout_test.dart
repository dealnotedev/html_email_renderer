import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:html_email_renderer/src/rendering/layout/css_table/render_css_table.dart';

import 'support/hosts.dart';

const _copy =
    'Your weekly digest includes news from the team and a short guide to '
    'the latest events in your area.';
const _url = 'https://example.test/story';

String _articles(String role, int count) {
  final cells = StringBuffer();
  for (var n = 1; n <= count; n++) {
    cells.write(
      '<td width="${600 ~/ count}" valign="top" style="font-size:16px">'
      '<div>Story $n</div><p>$_copy</p>'
      '<a href="$_url/$n">Details $n</a></td>',
    );
  }
  return '<table role="$role" width="600" cellspacing="0" cellpadding="0">'
      '<tr>$cells</tr></table>';
}

void main() {
  testWidgets('a heading can borrow a little padding to keep a word whole', (
    tester,
  ) async {
    await pumpHtmlEmail(
      tester,
      '<table role="presentation" width="600" cellspacing="0" cellpadding="0">'
      '<tr><td style="padding:0 24px;font-size:18px">Saturday plans</td></tr>'
      '<tr><td style="padding:0 24px;font-size:14px">Short</td></tr></table>',
      width: 320,
      textScale: 2,
      config: const HtmlRenderConfig(overflow: HtmlOverflowStrategy.fitToWidth),
    );
    final word = textRect(tester, 'Saturday');
    expect(word.height, closeTo(36, .5));
    expect(word.left, greaterThanOrEqualTo(12));
    expect(word.right, lessThanOrEqualTo(308));
    expect(textRect(tester, 'Short').left, closeTo(24, .5));
  });

  testWidgets('mobile cell text stays above the next row at double size', (
    tester,
  ) async {
    await pumpHtmlEmail(
      tester,
      '<table width="640" cellpadding="0" cellspacing="0">'
      '<tr><td style="display:block;height:40px;width:200px;font-size:10px">'
      '$_copy</td></tr><tr><td>Next row</td></tr></table>',
      width: 320,
      textScale: 2,
      config: const HtmlRenderConfig(overflow: HtmlOverflowStrategy.fitToWidth),
    );
    expect(
      textRect(tester, 'Next row').top,
      greaterThanOrEqualTo(textRect(tester, _copy).bottom),
    );
  });

  testWidgets('full-width tables leave room for their margins', (tester) async {
    HtmlRenderReport? report;
    await pumpHtmlEmail(
      tester,
      '<table style="width:100%;margin:0 10px" cellspacing="0" cellpadding="0">'
      '<tr><td align="right">Right</td></tr></table>',
      width: 320,
      textScale: 2,
      config: HtmlRenderConfig(
        overflow: HtmlOverflowStrategy.fitToWidth,
        onRenderReport: (value) => report = value,
      ),
    );
    expect(report?.fitOverflow, EdgeInsets.zero);
    expect(textRect(tester, 'Right').right, closeTo(310, .5));
  });

  testWidgets(
    'a percentage wrapper with a real minimum keeps the far link hittable',
    (tester) async {
      HtmlRenderReport? report;
      final taps = <String>[];
      await pumpHtmlEmail(
        tester,
        '<table style="width:100%;min-width:600px" cellspacing="0" cellpadding="0">'
        '<tr><td align="right"><a href="$_url">Right</a></td></tr></table>',
        width: 320,
        textScale: 2,
        config: HtmlRenderConfig(
          overflow: HtmlOverflowStrategy.fitToWidth,
          links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
          onRenderReport: (value) => report = value,
        ),
      );
      expect(report?.fitOverflow, EdgeInsets.zero);
      expect(textRect(tester, 'Right').right, closeTo(320, .5));
      await checkLinkFragments(
        tester,
        visibleWordRects(tester, 'Right'),
        taps,
        _url,
      );
    },
  );

  testWidgets('fixed actions fit the narrowed cells and can grow in height', (
    tester,
  ) async {
    HtmlRenderReport? report;
    final taps = <String>[];
    await pumpHtmlEmail(
      tester,
      '<div style="font-size:14px">$_copy</div>'
      '<table width="600" cellspacing="0" cellpadding="0" style="font-size:14px">'
      '<tr><td width="300"><a href="$_url" style="display:block;width:300px">Visit</a></td>'
      '<td width="300"><a href="$_url" style="display:block;width:300px;text-align:right">Apply</a></td>'
      '</tr><tr><td colspan="2"><p style="height:20px;margin:0">'
      '<a href="$_url">Early event offer</a></p><div>After</div></td></tr></table>',
      width: 320,
      textScale: 2,
      config: HtmlRenderConfig(
        overflow: HtmlOverflowStrategy.fitToWidth,
        links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
        onRenderReport: (value) => report = value,
      ),
    );
    expect(report?.fitScale, 1);
    expect(report?.fitOverflow, EdgeInsets.zero);
    expect(textRect(tester, 'Apply').right, closeTo(320, .5));
    expect(
      textRect(tester, 'After').top,
      greaterThanOrEqualTo(textRect(tester, 'offer').bottom),
    );
    for (final label in ['Visit', 'Apply', 'Early event offer']) {
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await checkLinkFragments(
        tester,
        visibleWordRects(tester, label),
        taps,
        _url,
      );
    }
  });

  testWidgets('asymmetric padding cannot consume a linked cell', (
    tester,
  ) async {
    final taps = <String>[];
    await pumpHtmlEmail(
      tester,
      '<table width="620" cellspacing="0" cellpadding="0" style="font-size:12px">'
      '<tr><td colspan="3">$_copy</td></tr>'
      '<tr><td style="padding:0 11px 0 198px"><a href="$_url">One</a></td>'
      '<td>Mid</td><td style="padding:0 198px 0 11px"><a href="$_url">Two</a></td></tr></table>',
      width: 320,
      textScale: 2,
      config: HtmlRenderConfig(
        overflow: HtmlOverflowStrategy.fitToWidth,
        links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
      ),
    );
    final middle = textRect(tester, 'Mid');
    expect(textRect(tester, 'One').right, lessThanOrEqualTo(middle.left));
    expect(textRect(tester, 'Two').left, greaterThanOrEqualTo(middle.right));
    for (final label in ['One', 'Two']) {
      await checkLinkFragments(
        tester,
        visibleWordRects(tester, label),
        taps,
        _url,
      );
    }
  });

  testWidgets('larger text stacks three articles in source order', (
    tester,
  ) async {
    final view = HtmlEmailScrollView(
      html: _articles('presentation', 3),
      config: const HtmlRenderConfig(overflow: HtmlOverflowStrategy.fitToWidth),
    );
    for (final scale in [1.0, 2.0, 1.0]) {
      await tester.pumpWidget(
        htmlEmailTestHost(
          view,
          width: 720,
          textScale: scale,
          scrollable: false,
        ),
      );
      await tester.pumpAndSettle();
      for (final n in [1, 2]) {
        final next = textRect(tester, 'Story ${n + 1}');
        if (scale == 1) {
          expect(next.left, greaterThan(textRect(tester, 'Story $n').right));
        } else {
          expect(
            next.top,
            greaterThanOrEqualTo(textRect(tester, 'Details $n').bottom),
          );
        }
      }
    }
  });

  for (final role in ['presentation', 'table']) {
    testWidgets('two linked articles in a $role grid on resize', (
      tester,
    ) async {
      final taps = <String>[];
      HtmlRenderReport? report;
      final reader = HtmlEmailView(
        html: _articles(role, 2),
        config: HtmlRenderConfig(
          overflow: HtmlOverflowStrategy.fitToWidth,
          links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
          onRenderReport: (value) => report = value,
        ),
      );
      for (final width in [720.0, 320.0, 390.0, 720.0]) {
        await tester.pumpWidget(htmlEmailTestHost(reader, width: width));
        await tester.pumpAndSettle();
        final first = textRect(tester, 'Story 1');
        final second = textRect(tester, 'Story 2');
        if (width < 600 && role == 'presentation') {
          expect(
            second.top,
            greaterThanOrEqualTo(textRect(tester, 'Details 1').bottom),
          );
          expect(second.left, closeTo(first.left, .5));
          expect(report?.fitScale, 1);
          expect(first.height, closeTo(16, .5));
        } else {
          expect(second.top, closeTo(first.top, .5));
          expect(second.left, greaterThan(first.right));
        }
        for (final n in [1, 2]) {
          await tester.ensureVisible(find.text('Details $n'));
          await tester.pumpAndSettle();
          await tester.tapAt(textRect(tester, 'Details $n').center);
          await tester.pumpAndSettle();
          expect(taps.removeLast(), '$_url/$n');
        }
      }
    });
  }

  for (final scroll in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'legacy newsletter wraps at the phone width (scroll=$scroll, text=$scale)',
        (tester) async {
          const html =
              '<table width="640" cellspacing="0" cellpadding="0" '
              'style="table-layout:fixed;font-size:16px">'
              '<tr><td width="640"></td></tr>'
              '<tr><td width="640"><table width="600" cellspacing="0" cellpadding="0">'
              '<tr><td width="16"></td><td width="568">'
              '<div>Weekly</div><p>$_copy</p>'
              '<a href="$_url">Story details</a>'
              '</td><td width="16"></td></tr></table></td></tr>'
              '</table>';
          final taps = <String>[];
          HtmlRenderReport? report;
          final config = HtmlRenderConfig(
            overflow: HtmlOverflowStrategy.fitToWidth,
            links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
            onRenderReport: (value) => report = value,
          );
          final view = scroll
              ? HtmlEmailScrollView(html: html, config: config)
              : HtmlEmailView(html: html, config: config);
          for (final width in [720.0, 320.0, 390.0, 720.0]) {
            await tester.pumpWidget(
              htmlEmailTestHost(
                view,
                width: width,
                scrollable: !scroll,
                textScale: scale,
              ),
            );
            await tester.pumpAndSettle();
            expect(report?.fitScale, 1, reason: 'width $width');
            expect(report?.fitOverflow, EdgeInsets.zero);
            final outer = tester.getRect(find.byType(CssTable).first);
            expect(outer.width, width.clamp(0, 640));
            final title = textRect(tester, 'Weekly');
            expect(title.height, greaterThan(12 * scale));
            // Side gutters may narrow along with the table.
            expect(
              title.left,
              width >= 600 ? closeTo(16, .5) : inExclusiveRange(0, 16),
            );
            final body = textRect(tester, _copy);
            expect(body.top, greaterThanOrEqualTo(title.bottom));
            for (final word in visibleWordRects(tester, _copy)) {
              expect(word.right, lessThanOrEqualTo(outer.right + .5));
            }
            final action = textRect(tester, 'Story details');
            expect(action.top, greaterThanOrEqualTo(body.bottom));
            await tester.ensureVisible(find.text('Story details'));
            await tester.pumpAndSettle();
            await checkLinkFragments(
              tester,
              visibleWordRects(tester, 'Story details'),
              taps,
              _url,
            );
          }
        },
      );
    }
  }

  testWidgets('a padded desktop article is bounded by its parent', (
    tester,
  ) async {
    for (final width in [320.0, 720.0]) {
      HtmlRenderReport? report;
      await pumpHtmlEmail(
        tester,
        '<div style="padding:0 10px"><div style="width:600px;'
        'padding:0 16px;margin:0 auto;font-size:16px">'
        '<div>Weekly</div><p>$_copy</p>'
        '<div style="text-align:right">End</div></div></div>',
        width: width,
        config: HtmlRenderConfig(
          overflow: HtmlOverflowStrategy.fitToWidth,
          onRenderReport: (value) => report = value,
        ),
      );
      expect(report?.fitScale, 1);
      final start = textRect(tester, 'Weekly');
      final end = textRect(tester, 'End');
      final inset = width == 320 ? 26.0 : 60.0;
      expect(start.left, closeTo(inset, .5));
      expect(end.right, closeTo(width - inset, .5));
      expect(end.top, greaterThanOrEqualTo(textRect(tester, _copy).bottom));
    }
  });

  for (final (attributes, expected) in [
    ('width="600"', 1.0),
    ('style="width:600px;min-width:480px"', .75),
    ('role="table" width="600"', .6),
  ]) {
    testWidgets('article respects table constraints $attributes', (
      tester,
    ) async {
      HtmlRenderReport? report;
      await pumpHtmlEmail(
        tester,
        '<table $attributes cellspacing="0" cellpadding="0">'
        '<tr><td width="600">$_copy</td></tr></table>',
        width: 360,
        config: HtmlRenderConfig(
          overflow: HtmlOverflowStrategy.fitToWidth,
          onRenderReport: (value) => report = value,
        ),
      );
      expect(report?.fitScale, closeTo(expected, .001));
    });
  }
}
