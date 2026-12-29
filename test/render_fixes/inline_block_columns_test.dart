import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/src/rendering/layout/css_table/render_css_table.dart';

import '../support/render_fixes_helpers.dart';
import '../support/test_images.dart';

void main() {
  testWidgets('percent-width inline-block columns lay out side by side', (
    tester,
  ) async {
    // MJML `mj-column-per-50` pattern: width:100% capped by max-width:50% —
    // the effective 50% columns sit side by side, not stacked.
    await tester.pumpWidget(
      renderFixHost(
        '<div>'
        '<div style="display:inline-block;width:100%;max-width:50%">L col</div>'
        '<div style="display:inline-block;width:100%;max-width:50%">R col</div>'
        '</div>',
        width: 600,
      ),
    );
    final l = find.byWidget(renderFixRichContaining(tester, 'L col')!);
    final r = find.byWidget(renderFixRichContaining(tester, 'R col')!);
    expect(tester.getTopLeft(l).dy, closeTo(tester.getTopLeft(r).dy, 2));
    expect(tester.getTopLeft(r).dx, greaterThan(tester.getTopLeft(l).dx));
  });

  for (final width in [404, 180]) {
    testWidgets(
      'mixed-width inline-blocks wrap at their container width ($width)',
      (tester) async {
        await tester.pumpWidget(
          renderFixHost(
            '<div style="width:${width}px;font-size:0;line-height:0">'
            '<div style="display:inline-block;width:43px;height:20px;'
            'vertical-align:middle;background:#80868b"></div>\n'
            '<div style="display:inline-block;width:77%;vertical-align:middle;'
            'font-size:14px;line-height:21px">'
            '<table width="100%" cellpadding="0" cellspacing="0">'
            '<tr><td>Footer link</td></tr></table></div>'
            '</div>',
            width: 480,
          ),
        );

        final iconBox = find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).color ==
                  const Color(0xFF80868B),
        );
        final icon = tester.getRect(iconBox);
        final label = tester.getRect(
          find.byWidget(renderFixRichContaining(tester, 'Footer link')!),
        );
        expect(label.width, closeTo(width * 0.77, 0.1));
        if (width == 404) {
          expect(label.left, closeTo(icon.right, 1));
          expect(label.center.dy, closeTo(icon.center.dy, 1));
        } else {
          expect(label.left, closeTo(icon.left, 0.5));
          expect(label.top, greaterThanOrEqualTo(icon.bottom));
        }

        final row = tester.renderObject<RenderParagraph>(
          find.ancestor(of: iconBox, matching: find.byType(RichText)),
        );
        expect(row.getMaxIntrinsicHeight(double.infinity).isFinite, isTrue);
      },
    );
  }

  testWidgets('direction:rtl reverses the column order', (tester) async {
    // With direction:rtl, the first column in source goes on the right (the
    // email trick for an image-first source rendering image-on-right).
    await tester.pumpWidget(
      renderFixHost(
        '<div style="direction:rtl">'
        '<div style="display:inline-block;width:50%;direction:ltr">first</div>'
        '<div style="display:inline-block;width:50%;direction:ltr">second</div>'
        '</div>',
        width: 600,
      ),
    );
    final f = find.byWidget(renderFixRichContaining(tester, 'first')!);
    final s = find.byWidget(renderFixRichContaining(tester, 'second')!);
    expect(tester.getTopLeft(f).dy, closeTo(tester.getTopLeft(s).dy, 2));
    expect(tester.getTopLeft(f).dx, greaterThan(tester.getTopLeft(s).dx));
  });

  testWidgets('full-width inline-block columns stack (do not row)', (
    tester,
  ) async {
    // Two width:100% columns (mobile layout) must stack, not squeeze into a row.
    await tester.pumpWidget(
      renderFixHost(
        '<div>'
        '<div style="display:inline-block;width:100%">top</div>'
        '<div style="display:inline-block;width:100%">bottom</div>'
        '</div>',
        width: 600,
      ),
    );
    final t = find.byWidget(renderFixRichContaining(tester, 'top')!);
    final b = find.byWidget(renderFixRichContaining(tester, 'bottom')!);
    expect(tester.getTopLeft(b).dy, greaterThan(tester.getTopLeft(t).dy + 5));
  });

  testWidgets('inline-block icon-only <a> button is square (round)', (
    tester,
  ) async {
    // A Substack like/comment/share button: a single icon image in an
    // inline-block <a> with width:38px, vertical padding and border-radius:9999.
    // A block image has no inline baseline gap, keeping the padded box square.
    // An inline image legitimately includes the text descent below its bottom.
    const png = kEncodedPixelPngbf780;
    await tester.pumpWidget(
      renderFixHost(
        '<a style="display:inline-block;border:1px solid rgb(0,0,0,.1);'
        'border-radius:9999px;padding:9px 0;width:38px;box-sizing:border-box;'
        'font-size:12px;line-height:1"><img style="display:block" width="18" height="18" src="$png"></a>',
        width: 600,
      ),
    );
    final box = tester
        .widgetList<Container>(find.byType(Container))
        .firstWhere(
          (c) =>
              c.decoration is BoxDecoration &&
              (c.decoration as BoxDecoration).border != null,
        );
    final s = tester.getSize(find.byWidget(box));
    expect(s.width, 38);
    expect(
      s.height,
      closeTo(s.width, 1),
    ); // square -> the radius makes a circle
  });

  testWidgets('inline span padding contributes to inline-block button width', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<a style="display:inline-block;background:#735aff;border-radius:8px;'
        'color:#fff;text-decoration:none;font-size:15px;font-weight:bold">'
        '<span style="padding:0 24px;line-height:44px">Review Document</span>'
        '</a>',
        width: 400,
      ),
    );

    final label = renderFixRichContaining(tester, 'Review Document')!;
    final button = tester
        .widgetList<Container>(find.byType(Container))
        .map((container) => find.byWidget(container))
        .firstWhere((finder) {
          final widget = tester.widget<Container>(finder);
          return widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).color ==
                  const Color(0xff735aff);
        });

    final paragraph = tester.renderObject<RenderParagraph>(
      find.byWidget(label),
    );
    final start = paragraph.text
        .toPlainText(includeSemanticsLabels: false)
        .indexOf('Review Document');
    final ink = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: start, extentOffset: start + 15),
    );
    expect(ink, hasLength(1));
    expect(
      tester.getSize(button).width - ink.single.toRect().width,
      greaterThan(44),
    );
    expect(tester.getSize(button).height, closeTo(44, 1));
    expect(
      paragraph.localToGlobal(ink.single.toRect().center).dy,
      closeTo(tester.getRect(button).center.dy, 2),
    );
  });

  testWidgets('inline-block <a> is a content-sized tappable box', (
    tester,
  ) async {
    String? tapped;
    await tester.pumpWidget(
      renderFixHost(
        '<a href="https://x.test" style="display:inline-block;padding:24px 12px;'
        'background-color:#a0d4b4;border-radius:8px">Check activity</a>',
        width: 1000,
        config: HtmlRenderConfig(
          pauseOffscreenImageAnimations: false,
          links: HtmlLinkCallbacks(onTap: (link) => tapped = link.url),
        ),
      ),
    );
    final box = tester
        .widgetList<Container>(find.byType(Container))
        .firstWhere(
          (c) =>
              c.decoration is BoxDecoration &&
              (c.decoration as BoxDecoration).color == const Color(0xFFA0D4B4),
        );
    final size = tester.getSize(find.byWidget(box));
    expect(size.height, greaterThan(40)); // 24+24 padding + text
    expect(size.width, lessThan(300)); // sized to content, not full width
    await tester.tap(find.byWidget(box));
    expect(tapped, 'https://x.test');
  });

  testWidgets('inline-block <a> with width:100% fills width', (tester) async {
    await tester.pumpWidget(
      renderFixHost(
        '<a href="x" style="display:inline-block;width:100%;padding:10px;'
        'background-color:#a0d4b4">Full</a>',
        width: 500,
      ),
    );
    final box = tester
        .widgetList<Container>(find.byType(Container))
        .firstWhere(
          (c) =>
              c.decoration is BoxDecoration &&
              (c.decoration as BoxDecoration).color == const Color(0xFFA0D4B4),
        );
    expect(tester.getSize(find.byWidget(box)).width, 500);
  });

  testWidgets('inline-block <a> with a block child stays content-sized', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<a href="x" style="display:inline-block;padding:14px 20px;'
        'background-color:#1a73e8">'
        '<span style="display:block;color:#fff">Accept invite</span></a>',
        width: 800,
      ),
    );
    final box = tester
        .widgetList<Container>(find.byType(Container))
        .firstWhere(
          (c) =>
              c.decoration is BoxDecoration &&
              (c.decoration as BoxDecoration).color == const Color(0xFF1A73E8),
        );
    // Sized to "Accept invite" + padding, not stretched across the 800px line.
    expect(tester.getSize(find.byWidget(box)).width, lessThan(300));
  });

  testWidgets('links around display:block pictures stay in one line', (
    tester,
  ) async {
    // Social icons and logos in most templates. Chrome (400px): four 32px
    // icons in the middle of the line, and only they are the links.
    final taps = <String>[];
    String link(String style, String picture, [int id = 0]) =>
        '<a href="https://example.com/$id" style="display:inline-block;$style">'
        '<img src="$kBlack12By12Png" style="display:block;$picture"></a>';
    Future<List<Rect>> pictures(String html) async {
      await tester.pumpWidget(
        renderFixHost(
          html,
          width: 400,
          config: HtmlRenderConfig(
            links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
          ),
        ),
      );
      final origin = tester.getTopLeft(find.byType(HtmlEmailView));
      return [
        for (final image in find.byType(RawImage).evaluate())
          tester.getRect(find.byWidget(image.widget)).shift(-origin),
      ];
    }

    const icon = 'width:32px;height:32px';
    final icons = await pictures(
      '<div style="text-align:center;font-size:0">'
      '${[for (var i = 0; i < 4; i++) link('margin:0 6px', icon, i)].join()}'
      '</div>',
    );
    expect(icons, [
      for (final left in [118.0, 162.0, 206.0, 250.0])
        Rect.fromLTWH(left, icons.first.top, 32, 32),
    ]);
    final origin = tester.getTopLeft(find.byType(HtmlEmailView));
    await tester.tapAt(origin + icons[2].center);
    await tester.tapAt(origin + Offset(20, icons.first.center.dy));
    expect(taps, ['https://example.com/2']);
    // A label makes the link as wide as it is, the icon in its middle.
    final labelled = await pictures(
      '<div style="text-align:center"><a href="https://example.com/" '
      'style="display:inline-block"><img src="$kBlack12By12Png" '
      'style="display:block;$icon"><span style="display:block">'
      'A label below</span></a></div>',
    );
    expect(labelled.single.left, inExclusiveRange(100, 180));
    // A banner still fills a narrow view.
    final banner = await pictures(link('', 'width:600px;max-width:100%'));
    expect(banner.single.width, 400);
  });

  for (final overflow in HtmlOverflowStrategy.values) {
    testWidgets('a linked banner in a table cell fits a narrow view '
        '(${overflow.name})', (tester) async {
      // Like the banner without the link around it: a picture asks a table
      // for no width, or it is cut, and `fitToWidth` shrinks the text to it.
      const image =
          '<img src="$kBlack12By12Png" width="600" height="200" '
          'style="display:block">';
      Future<(Size, double)> sizes(String content) async {
        await tester.pumpWidget(
          renderFixHost(
            '<table width="100%" cellpadding="0" cellspacing="0"><tr><td>'
            '$content</td></tr></table><p>Text below</p>',
            width: 320,
            config: HtmlRenderConfig(overflow: overflow),
          ),
        );
        return (
          tester.getRect(find.byType(RawImage)).size,
          tester
              .getRect(
                find.byWidget(renderFixRichContaining(tester, 'Text below')!),
              )
              .height,
        );
      }

      final plain = await sizes(image);
      expect(plain.$1.width, 320);
      for (final inner in [image, '<div>$image</div>']) {
        final linked = await sizes(
          '<a href="https://example.com/" style="display:inline-block">'
          '$inner</a>',
        );
        expect(linked.$1.width, 320, reason: inner);
        expect(linked.$2, closeTo(plain.$2, 0.01), reason: inner);
      }
    });
  }

  testWidgets('a responsive picture above a label keeps its width in a link', (
    tester,
  ) async {
    // Chrome (400px): the link is as wide as the 12px picture or the label.
    Future<Size> picture(String style, String below) async {
      await tester.pumpWidget(
        renderFixHost(
          '<div><a href="https://example.com/" style="display:inline-block">'
          '<img src="$kBlack12By12Png" style="display:block;$style">'
          '$below</a></div>',
          width: 400,
        ),
      );
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
      }
      return tester.getSize(find.byType(RawImage));
    }

    for (final style in [
      'max-width:100%',
      'max-width:100%;height:auto',
      'width:100%',
    ]) {
      for (final below in [
        '',
        '<br>',
        '<div></div>',
        '<div style="font-size:8px">.</div>',
      ]) {
        expect(
          await picture(style, below),
          const Size(12, 12),
          reason: '$style $below',
        );
      }
    }
    expect(
      (await picture('width:100%', '<div>A label below</div>')).width,
      inExclusiveRange(30, 200),
    );
  });

  testWidgets('a link shrinks to its blocks within its min-width', (
    tester,
  ) async {
    Future<double> widthOf(String style, String content) async {
      await tester.pumpWidget(
        renderFixHost(
          '<div><a href="https://example.com/" style="display:inline-block;'
          'background:#0066cc;$style">$content</a></div>',
          width: 400,
        ),
      );
      final box = find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).color ==
                const Color(0xFF0066CC),
      );
      return tester.getSize(box).width;
    }

    const lines = '<div>One</div><div>Two more</div>';
    final natural = await widthOf('', lines);
    expect(natural, inExclusiveRange(20, 150));
    expect(await widthOf('min-width:200px', lines), 200);
    // The cap is no reason to give up the minimum.
    expect(await widthOf('min-width:200px;max-width:300px', lines), 200);
    // A share of the line, which the box takes as a whole.
    expect(await widthOf('min-width:100%', lines), 400);
    // Two equal columns, both as wide as the wider item, and three where one
    // counts twice.
    String grid(String columns, String items) =>
        '<div style="display:grid;grid-template-columns:$columns">$items</div>';
    final two = await widthOf('', grid('1fr 1fr', lines));
    expect(two, closeTo(natural * 2, 1));
    expect(
      await widthOf('', grid('1fr 2fr', '<div>One</div>$lines')),
      greaterThan(natural),
    );
    expect(
      await widthOf('', grid('50% 50%', '<div>Two more</div>' * 2)),
      closeTo(natural * 2, 1),
    );
  });

  testWidgets('links side by side are copied one after the other', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    String card(String name) =>
        '<a href="https://example.com/" style="display:inline-block">'
        '<div>$name title</div><div>$name text</div></a>';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            child: HtmlEmailView(
              html: '<div>${card('First')} ${card('Second')}</div>',
              controller: controller,
            ),
          ),
        ),
      ),
    );
    controller.selectAll();
    await tester.pump();
    expect(
      controller.selectedText,
      'First title\nFirst text Second title\nSecond text',
    );
  });

  testWidgets('fixed-width column does not collapse the auto column', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table style="width:100%"><tbody><tr>'
        '<td style="width:400px">Title</td>'
        '<td>16.06.2026 18:47</td>'
        '</tr></tbody></table>',
        width: 360,
      ),
    );
    final rich = renderFixRichContaining(tester, '16.06.2026');
    expect(rich, isNotNull);
    // The date keeps its single-line content width instead of being squeezed
    // to ~1 char (which would wrap it to a tall char-per-line column).
    expect(tester.getSize(find.byWidget(rich!)).height, lessThan(40));
  });

  testWidgets('cells with display:inline-block;width:100% stack vertically', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table style="width:100%"><tbody><tr>'
        '<th style="display:inline-block;width:100%">TITLE</th>'
        '<th style="display:inline-block;width:100%">DATE</th>'
        '</tr></tbody></table>',
        width: 400,
      ),
    );
    final title = renderFixRichContaining(tester, 'TITLE')!;
    final date = renderFixRichContaining(tester, 'DATE')!;
    final ty = tester.getTopLeft(find.byWidget(title)).dy;
    final dy = tester.getTopLeft(find.byWidget(date)).dy;
    expect(dy, greaterThan(ty), reason: 'second cell stacks below the first');
  });

  testWidgets('inline-block cell shrinks to content at the column start', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table style="width:100%"><tbody><tr>'
        '<th style="display:inline-block;text-align:center">L</th>'
        '<th>rest of the row content here</th>'
        '</tr></tbody></table>',
        width: 400,
      ),
    );
    final l = renderFixRichContaining(tester, 'L')!;
    final rest = renderFixRichContaining(tester, 'rest of the row')!;
    // The inline-block cell is content-sized (not a half-width centered column),
    // so "L" sits left of the following cell.
    expect(
      tester.getTopLeft(find.byWidget(l)).dx,
      lessThan(tester.getTopLeft(find.byWidget(rest)).dx),
    );
  });

  testWidgets('empty gutter columns collapse so centred content stays centred', (
    tester,
  ) async {
    // A centred content cell flanked by empty gutter cells (no width) must get
    // the full remaining width — the empty gutters collapse instead of each
    // claiming an equal flex share and squeezing the content off-centre.
    await tester.pumpWidget(
      renderFixHost(
        '<table style="width:100%"><tbody><tr>'
        '<td style="width:28px">&nbsp;</td>'
        '<td></td>'
        '<td style="text-align:center">Centred</td>'
        '<td></td>'
        '<td style="width:28px">&nbsp;</td>'
        '</tr></tbody></table>',
        width: 600,
      ),
    );
    expect(tester.takeException(), isNull);
    final rt = renderFixRichContaining(tester, 'Centred')!;
    final contentCenter =
        tester.getTopLeft(find.byWidget(rt)).dx +
        tester.getSize(find.byWidget(rt)).width / 2;
    final table = find.byType(CssTable);
    final tableCenter =
        tester.getTopLeft(table).dx + tester.getSize(table).width / 2;
    // The content cell fills the row (gutters collapsed), so its text centres on
    // the table centre rather than sitting in a narrow off-centre box.
    expect(contentCenter, closeTo(tableCenter, 2));
  });

  testWidgets('inline-block flows inline and does not break the line', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div><span>A</span>'
        '<span style="display:inline-block;width:1px;height:13px;background:#000"></span>'
        '<span>B</span></div>',
      ),
    );
    // A, the divider (WidgetSpan U+FFFC) and B stay in one paragraph.
    final oneLine = tester.widgetList<RichText>(find.byType(RichText)).where((
      rt,
    ) {
      final t = rt.text.toPlainText();
      return t.contains('A') && t.contains('B');
    });
    expect(oneLine, isNotEmpty);
  });

  testWidgets('widthless inline-block wrapper keeps block underline to text', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<div style="background:#06160e;padding:40px">'
        '<div style="display:inline-block;color:rgba(92,255,164,.96)">'
        '<a style="text-decoration:none;color:rgba(92,255,164,.96)">'
        'Why this email?</a>'
        '<div style="height:1px;background-color:rgba(18,255,140,.24)"></div>'
        '</div>'
        '</div>',
        width: 390,
      ),
    );

    final link = find.byWidget(
      renderFixRichContaining(tester, 'Why this email?')!,
    );
    final line = find.byWidgetPredicate(
      (widget) =>
          widget is Container &&
          widget.decoration is BoxDecoration &&
          (widget.decoration as BoxDecoration).color == const Color(0x3d12ff8c),
    );

    final linkRect = tester.getRect(link);
    final lineRect = tester.getRect(line.first);
    final viewRect = tester.getRect(find.byType(HtmlEmailView));

    expect(lineRect.width, closeTo(linkRect.width, 2));
    expect(lineRect.width, lessThan(viewRect.width - 80));
  });

  testWidgets('inline-block CTA column leaves the copy column its width', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table style="width:100%;padding:8px;border:1px solid #b1d3ff">'
        '<tr><td><p>Get this report for all projects that matter to you</p></td>'
        '<td style="text-align:right"><a style="display:inline-block">'
        'Subscribe To More Projects</a></td></tr></table>',
        width: 850,
      ),
    );
    final copy = find.byWidget(
      renderFixRichContaining(
        tester,
        'Get this report for all projects that matter to you',
      )!,
    );
    final tableRect = tester.getRect(find.byType(CssTable));
    expect(tester.getRect(copy).right, greaterThan(tableRect.center.dx + 50));
  });

  testWidgets('column width is shared across rows that omit it', (
    tester,
  ) async {
    await tester.pumpWidget(
      renderFixHost(
        '<table cellspacing="3" width="600"><tbody>'
        '<tr><td width="150" bgcolor="#eeeeee">L1</td><td bgcolor="#eeeeee">V1</td></tr>'
        '<tr><td bgcolor="#eeeeee">Label two</td><td bgcolor="#eeeeee">V2</td></tr>'
        '</tbody></table>',
        width: 600,
      ),
    );
    // Row 2's first cell omits width but inherits the 150px column, so the
    // value cells start at the same x in both rows.
    final v1 = renderFixRichContaining(tester, 'V1')!;
    final v2 = renderFixRichContaining(tester, 'V2')!;
    expect(
      tester.getTopLeft(find.byWidget(v1)).dx,
      closeTo(tester.getTopLeft(find.byWidget(v2)).dx, 0.5),
    );
  });

  testWidgets(
    'percent column reserves its share and auto column gets remainder',
    (tester) async {
      await tester.pumpWidget(
        renderFixHost(
          '<table style="width:100%"><tbody><tr>'
          '<td style="width:6%">axis</td>'
          '<td style="background:#123456">content</td>'
          '</tr></tbody></table>',
          width: 500,
        ),
      );
      expect(tester.takeException(), isNull);
      Rect? content;
      for (final c in tester.widgetList<Container>(find.byType(Container))) {
        final d = c.decoration;
        if (d is BoxDecoration && d.color == const Color(0xFF123456)) {
          content = tester.getRect(find.byWidget(c));
        }
      }
      expect(content, isNotNull);
      expect(content!.width, greaterThan(430));
    },
  );
}
