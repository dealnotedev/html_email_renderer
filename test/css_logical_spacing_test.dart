import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import 'support/hosts.dart';

void main() {
  for (final scroll in [false, true]) {
    final reader = scroll ? 'HtmlEmailScrollView' : 'HtmlEmailView';
    Future<void> showMessage(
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

    testWidgets('$reader follows the message direction for inline spacing', (
      tester,
    ) async {
      await showMessage(
        tester,
        '<style>.note{margin-inline:13px 4px;padding-inline:12px 5px}</style>'
        '<div class="note">Left</div>'
        '<section dir="rtl"><div class="note">Right</div>'
        '<div class="note" style="text-align:left">End</div></section>',
      );
      expect(textRect(tester, 'Left').left, closeTo(25, .01));
      expect(textRect(tester, 'Right').right, closeTo(375, .01));
      expect(textRect(tester, 'End').left, closeTo(9, .01));
    });

    testWidgets('$reader expands deferred pairs against the final direction', (
      tester,
    ) async {
      await showMessage(
        tester,
        '<style>section{--space: 7px 19px;--offset: 5px 11px;--dir: rtl}'
        'div{padding-inline:var(--space);margin-inline:var(--offset)}</style>'
        '<section><div>Start</div><div style="direction:var(--dir)">Right</div>'
        '<div dir="rtl" style="text-align:left">End</div>'
        '<div style="padding-inline:var(--invalid);margin-left:0">Unset</div></section>',
      );
      expect(textRect(tester, 'Start').left, closeTo(12, .01));
      expect(textRect(tester, 'Right').right, closeTo(388, .01));
      expect(textRect(tester, 'End').left, closeTo(30, .01));
      expect(textRect(tester, 'Unset').left, closeTo(0, .01));
    });

    testWidgets(
      '$reader rolls an inline edge back across physical layer names',
      (tester) async {
        await showMessage(
          tester,
          '<style>@layer base{.a{padding-left:8px}.b{--inset:13px 3px;'
          'padding-inline:var(--inset)}.c{margin-left:12px}}'
          '@layer theme{.a{padding-inline-start:revert-layer}'
          '.b{padding-right:revert-layer}'
          '.c{margin-inline-start:revert-layer!important}}'
          '.c{margin-left:31px!important}</style>'
          '<div class="a">First</div>'
          '<div class="b" dir="rtl">Second</div>'
          '<div class="c">Third</div>',
        );
        expect(textRect(tester, 'First').left, closeTo(8, .01));
        expect(textRect(tester, 'Second').right, closeTo(387, .01));
        expect(textRect(tester, 'Third').left, closeTo(12, .01));
      },
    );

    testWidgets('$reader uses the resolved direction for logical edges', (
      tester,
    ) async {
      await showMessage(
        tester,
        '<style>div{padding-inline-start:16px;padding-inline-end:4px}</style>'
        '<section dir="rtl">'
        '<div dir="ltr" style="direction:inherit">Inherited</div>'
        '<div dir="ltr" style="direction:unset">Unset</div>'
        '<div dir="rtl" style="direction:initial">Initial</div>'
        '<div dir="auto">مرحبا</div></section>',
      );
      expect(textRect(tester, 'Inherited').right, closeTo(384, .01));
      expect(textRect(tester, 'Unset').right, closeTo(384, .01));
      expect(textRect(tester, 'Initial').left, closeTo(16, .01));
      expect(textRect(tester, 'مرحبا').right, closeTo(384, .01));
    });

    testWidgets('$reader measures container content after mapping both edges', (
      tester,
    ) async {
      await showMessage(
        tester,
        '<style>.wrapper{display:contents;direction:rtl}'
        '.card{container-type:inline-size;margin-inline:5px;'
        'padding-inline:25px 10px;padding-right:35px}'
        '.match{display:none}'
        '@container (width = 345px){.match{display:block}}</style>'
        '<section class="wrapper"><div class="card">'
        '<div class="match">Matched</div></div></section>',
      );
      // 400 minus two 5px margins, 10px on the left and 35px on the right.
      expect(renderedText(tester), contains('Matched'));
      expect(textRect(tester, 'Matched').right, closeTo(360, .01));
    });

    testWidgets('$reader resolves competing edges by origin and importance', (
      tester,
    ) async {
      await showMessage(
        tester,
        '<style>.reset{padding-inline-start:revert}'
        '.local{padding-left:13px}'
        '.priority{padding-left:40px!important}</style>'
        '<div class="reset">Reset</div>'
        '<div class="local" style="padding-inline-start:revert-layer">Local</div>'
        '<div class="priority" style="padding-inline-start:52px!important">User</div>'
        '<div style="padding-inline:7px!important;padding-left:3px">Important</div>'
        '<div style="padding-left:10px;padding-inline:14px;padding-left:6px">Last</div>',
        config: const HtmlRenderConfig(
          userStyleSheet:
              '.reset{padding-left:8px}'
              '.priority{padding-left:17px!important; padding-inline-start:29px!important}',
        ),
      );
      expect(textRect(tester, 'Reset').left, closeTo(8, .01));
      expect(textRect(tester, 'Local').left, closeTo(13, .01));
      expect(textRect(tester, 'User').left, closeTo(29, .01));
      expect(textRect(tester, 'Important').left, closeTo(7, .01));
      expect(textRect(tester, 'Last').left, closeTo(6, .01));
    });

    testWidgets('$reader reuses a prepared message in both directions', (
      tester,
    ) async {
      final prepared = PreparedHtmlEmail.fromParsed(
        HtmlEmailParser().parse(
          '<style>.x{padding-inline:5% 11px;text-align:left}</style>'
          '<div class="x">Reused</div>',
        ),
      );
      for (final (direction, left) in [('ltr', 20), ('rtl', 11), ('ltr', 20)]) {
        final config = HtmlRenderConfig(
          userStyleSheet: 'body{direction:$direction}',
        );
        await tester.pumpWidget(
          htmlEmailTestHost(
            scroll
                ? HtmlEmailScrollView.prepared(
                    prepared: prepared,
                    config: config,
                  )
                : HtmlEmailView.prepared(prepared: prepared, config: config),
            scrollable: !scroll,
          ),
        );
        await tester.pumpAndSettle();
        expect(textRect(tester, 'Reused').left, closeTo(left, .01));
      }
    });

    testWidgets('$reader aligns auto margins and resolves mixed percentages', (
      tester,
    ) async {
      await showMessage(
        tester,
        '<div style="max-width:200px;margin-inline:auto">Centered</div>'
        '<div dir="rtl" style="margin-inline:10% 20px;padding-inline:5% 11px;'
        'border:2px solid">Right</div>'
        '<div style="padding-left:5%;padding-right:11px">Physical</div>',
      );
      expect(textRect(tester, 'Centered').left, closeTo(100, .01));
      expect(textRect(tester, 'Right').right, closeTo(338, .01));
      expect(textRect(tester, 'Physical').left, closeTo(20, .01));
    });

    testWidgets('$reader caps the content box inside percentage padding', (
      tester,
    ) async {
      await showMessage(
        tester,
        '<div style="margin-inline:auto;max-width:240px;min-height:34px;'
        'padding:5%">Capped</div><div>After</div>',
      );
      // 240px of content plus 20px on either side. The 34px minimum
      // content height also excludes both 20px padding edges.
      expect(textRect(tester, 'Capped').left, closeTo(80, .01));
      expect(textRect(tester, 'Capped').top, closeTo(20, .01));
      expect(textRect(tester, 'After').top, closeTo(74, .01));
    });

    testWidgets('$reader inherits physical values when direction changes', (
      tester,
    ) async {
      // The RTL child's start inherits the right edge and its end inherits
      // the left edge, as measured in Chrome with the same declarations.
      await showMessage(
        tester,
        '<section style="padding-inline:12px 36px;margin-inline:8px 16px">'
        '<div dir="rtl" style="padding-inline-start:inherit;'
        'margin-inline-end:inherit">Start</div>'
        '<div dir="rtl" style="padding-inline-start:inherit;'
        'margin-inline-end:inherit;text-align:left">End</div></section>',
      );
      expect(textRect(tester, 'Start').right, closeTo(312, .01));
      expect(textRect(tester, 'End').left, closeTo(28, .01));
    });

    testWidgets(
      '$reader sizes content and border boxes with percentage padding',
      (tester) async {
        await showMessage(
          tester,
          '<style>div{margin-inline:auto;padding-inline:5%}</style>'
          '<div style="width:100px">Fixed</div>'
          '<div style="width:50%">Fluid</div>'
          '<div style="box-sizing:border-box;width:50%">Outer</div>',
        );
        expect(textRect(tester, 'Fixed').left, closeTo(150, .01));
        expect(textRect(tester, 'Fluid').left, closeTo(100, .01));
        expect(textRect(tester, 'Outer').left, closeTo(120, .01));
      },
    );
  }
}
