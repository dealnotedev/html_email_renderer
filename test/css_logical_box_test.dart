import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import 'support/hosts.dart';

void main() {
  for (final scroll in [false, true]) {
    final reader = scroll ? 'HtmlEmailScrollView' : 'HtmlEmailView';

    Future<void> render(
      WidgetTester tester,
      String html, {
      HtmlRenderConfig config = const HtmlRenderConfig(),
    }) async {
      await tester.pumpWidget(
        htmlEmailTestHost(
          scroll
              ? HtmlEmailScrollView(html: html, config: config)
              : HtmlEmailView(html: html, config: config),
          scrollable: !scroll,
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('$reader sizes a centered receipt with logical dimensions', (
      tester,
    ) async {
      await render(
        tester,
        '<div style="inline-size:80%;max-inline-size:240px;margin-inline:auto;'
        'block-size:50px;min-block-size:60px">Receipt</div>'
        '<div style="inline-size:20%;min-inline-size:120px;text-align:right;'
        'block-size:80px;max-block-size:40px">Total</div>'
        '<div>After</div>',
      );
      expect(textRect(tester, 'Receipt').left, closeTo(80, .01));
      expect(textRect(tester, 'Total').right, closeTo(120, .01));
      expect(textRect(tester, 'Total').top, closeTo(60, .01));
      expect(textRect(tester, 'After').top, closeTo(100, .01));
    });

    testWidgets('$reader places block spacing and deferred borders in RTL', (
      tester,
    ) async {
      await render(
        tester,
        '<style>div{font:16px/20px sans-serif}'
        '.item{--gaps:6px 10px;--line:solid #163;--thickness:2px 4px;'
        'padding-block:var(--gaps);margin-block:8px 16px;'
        'border-block:var(--line);border-block-width:var(--thickness)}'
        '</style><section dir="rtl"><div>Before</div>'
        '<div class="item">Middle</div><div>After</div></section>',
      );
      final first = textRect(tester, 'Before');
      final middle = textRect(tester, 'Middle');
      final last = textRect(tester, 'After');
      expect(middle.top - first.top, closeTo(36, .01));
      expect(last.top - middle.top, closeTo(50, .01));
    });

    testWidgets('$reader maps deferred inline borders in both directions', (
      tester,
    ) async {
      await render(
        tester,
        '<style>.card{--line:solid #124;--width:8px 4px;'
        'border-left:2px solid;border-inline:var(--line);'
        'border-inline-width:var(--width)}'
        '.end{text-align:left;border-left-width:10px}</style>'
        '<div class="card">Receipt</div>'
        '<section dir="rtl"><div class="card">Delivery</div>'
        '<div class="card end">Total</div></section>',
      );
      expect(textRect(tester, 'Receipt').left, closeTo(8, .01));
      expect(textRect(tester, 'Delivery').right, closeTo(392, .01));
      expect(textRect(tester, 'Total').left, closeTo(10, .01));
    });

    testWidgets(
      '$reader keeps a linked full-width table tappable at its edge',
      (tester) async {
        final taps = <String>[];
        await render(
          tester,
          '<style>.card{--span:100%;inline-size:var(--span)}</style>'
          '<a href="https://example.test/order" style="display:inline-block">'
          '<table class="card" cellpadding="0" cellspacing="0"><tr>'
          '<td style="text-align:right">Open</td></tr></table></a>',
          config: HtmlRenderConfig(
            links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
          ),
        );
        final label = textRect(tester, 'Open');
        expect(label.right, closeTo(400, .01));
        await tester.tapAt(Offset(8, label.center.dy));
        await tester.pumpAndSettle();
        expect(taps, ['https://example.test/order']);
      },
    );

    testWidgets('$reader preserves important sizes in custom styles', (
      tester,
    ) async {
      await render(
        tester,
        '<div class="amount" style="margin-inline:auto">Amount</div>',
        config: HtmlRenderConfig(
          customStylesBuilder: (element) => element.className == 'amount'
              ? const {'inline-size': '160px !important', 'width': '100px'}
              : null,
        ),
      );
      expect(textRect(tester, 'Amount').left, closeTo(120, .01));
    });

    testWidgets(
      '$reader restores deferred borders across logical layer resets',
      (tester) async {
        await render(
          tester,
          '<style>@layer base{.card{--line:6px solid #163;'
          'border-inline-start:var(--line);border-inline-end:3px solid}}'
          '@layer theme{.card{border-inline:22px solid;'
          'border-left:revert-layer;border-right:revert-layer}}'
          '</style><div class="card">LTR</div>'
          '<div dir="rtl" class="card" style="text-align:left">RTL</div>',
        );
        expect(textRect(tester, 'LTR').left, closeTo(6, .01));
        expect(textRect(tester, 'RTL').left, closeTo(3, .01));
      },
    );

    testWidgets('$reader matches container widths using visible border edges', (
      tester,
    ) async {
      await render(
        tester,
        '<style>.card{container-type:inline-size;--edge:12px solid;'
        'border-inline:var(--edge);border-left-style:none}'
        '.plain{container-type:inline-size;border-inline:solid}'
        '.match{display:none}'
        '@container (width = 388px){.card .match{display:block}}'
        '@container (width = 394px){.plain .match{display:block}}</style>'
        '<section dir="rtl"><div class="card">'
        '<div class="match">Receipt</div></div></section>'
        '<div class="plain"><div class="match">Total</div></div>',
      );
      expect(renderedText(tester), contains('Receipt'));
      expect(renderedText(tester), contains('Total'));
      expect(textRect(tester, 'Receipt').right, closeTo(388, .01));
      expect(textRect(tester, 'Total').left, closeTo(3, .01));
    });

    testWidgets('$reader rolls back the entire inline layer from custom styles', (
      tester,
    ) async {
      await render(
        tester,
        '<style>@layer base{.item{--edge:8px solid;'
        'border-inline-start:var(--edge)}}</style>'
        '<div class="item" style="border-left:14px solid">Normal</div>'
        '<div class="item" style="border-left:14px solid!important">Priority</div>',
        config: HtmlRenderConfig(
          customStylesBuilder: (element) => element.className == 'item'
              ? const {'border-inline-start': 'revert-layer'}
              : null,
        ),
      );
      expect(textRect(tester, 'Normal').left, closeTo(8, .01));
      expect(textRect(tester, 'Priority').left, closeTo(14, .01));
    });
  }
}
