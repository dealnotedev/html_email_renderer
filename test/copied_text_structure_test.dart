import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:flutter_test/flutter_test.dart';

Future<String?> _copyAll(
  WidgetTester tester,
  String html, {
  HtmlRenderConfig config = const HtmlRenderConfig(),
}) async {
  String? clipboard;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      clipboard = (call.arguments as Map)['text'] as String;
    }
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 600,
          child: HtmlEmailView(html: html, config: config),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  tester
      .state<SelectableRegionState>(find.byType(SelectableRegion))
      .selectAll(SelectionChangedCause.keyboard);
  Actions.invoke(
    tester.element(find.byType(RichText).first),
    CopySelectionTextIntent.copy,
  );
  await tester.pump();
  return clipboard;
}

void main() {
  group('copied text keeps the structure of the message', () {
    testWidgets('wrapping an order ID keeps every digit together on copy', (
      tester,
    ) async {
      final text = await _copyAll(
        tester,
        '<table style="width:180px;table-layout:fixed"><tr>'
        '<td nowrap width="100%">MB-2048-7163</td><td>Pay</td>'
        '</tr></table>',
        config: const HtmlRenderConfig(
          overflow: HtmlOverflowStrategy.fitToWidth,
        ),
      );
      expect(text, contains('MB-2048-7163'));
      expect(text, isNot(contains('\u200b')));
    });

    testWidgets('paragraphs are separated by a blank line', (tester) async {
      // Chrome copies "One\n\nTwo" for two <p> (their margins).
      expect(await _copyAll(tester, '<p>One</p><p>Two</p>'), 'One\n\nTwo');
    });

    testWidgets('divs and line breaks by a line feed', (tester) async {
      // Chrome: "A\nB\nC".
      expect(
        await _copyAll(tester, '<div>A</div><div>B<br>C</div>'),
        'A\nB\nC',
      );
    });

    testWidgets('indented markup adds no spaces around signature breaks', (
      tester,
    ) async {
      expect(
        await _copyAll(
          tester,
          '<div>Thanks <br>-- <br><b>Alex </b>\n<br>  Team<br>'
          '<span style="white-space:pre-wrap">Room  </span><br>West</div>',
        ),
        'Thanks\n-- \nAlex\nTeam\nRoom  \nWest',
      );
    });

    testWidgets('table cells by tabs and rows by line feeds', (tester) async {
      // Chrome: "Item\tPrice\nTea\t3".
      expect(
        await _copyAll(
          tester,
          '<table><tr><td>Item</td><td>Price</td></tr>'
          '<tr><td>Tea</td><td>3</td></tr></table>',
        ),
        'Item\tPrice\nTea\t3',
      );
    });

    testWidgets('a cell holding blocks is copied whole, then the next', (
      tester,
    ) async {
      // Chrome copies in document order, each cell's lines together, the
      // blocks' line breaks winning over the tab.
      expect(
        await _copyAll(
          tester,
          '<table width="600"><tr><td valign="top"><div>Product name</div>'
          '<div>Price 10</div><div>Buy now</div></td><td valign="top">'
          '<div>Other item</div><div>Price 20</div><div>Buy now</div></td>'
          '</tr></table>',
        ),
        'Product name\nPrice 10\nBuy now\nOther item\nPrice 20\nBuy now',
      );
      expect(
        await _copyAll(
          tester,
          '<table><tr><td><p>One</p><p>Two</p></td><td>Three</td></tr>'
          '</table>',
        ),
        'One\n\nTwo\n\nThree',
      );
    });

    testWidgets('a Gmail blank line is an empty line', (tester) async {
      expect(
        await _copyAll(tester, '<div>Hi</div><div><br></div><div>Bye</div>'),
        'Hi\n\nBye',
      );
    });

    testWidgets('list items are lines', (tester) async {
      final copied = await _copyAll(
        tester,
        '<ul style="margin:0"><li>One</li><li>Two</li></ul>',
      );
      // Chrome: "One\nTwo", the items on lines of their own and their
      // bullets not copied.
      expect(copied, 'One\nTwo');
    });
  });

  group('hidden text', () {
    testWidgets('visibility:hidden text takes space but is not copied', (
      tester,
    ) async {
      final copied = await _copyAll(
        tester,
        '<p>a<span style="visibility:hidden">secret</span>b</p>',
      );
      expect(copied, 'ab');
      // Chrome: the hidden word still takes its 6 x 14px.
      final paragraph = tester.renderObject<RenderParagraph>(
        find.byType(RichText).first,
      );
      final text = paragraph.text.toPlainText(includeSemanticsLabels: false);
      final b = paragraph
          .getBoxesForSelection(
            TextSelection(
              baseOffset: text.lastIndexOf('b'),
              extentOffset: text.lastIndexOf('b') + 1,
            ),
          )
          .single;
      expect(b.left, 14 + 6 * 14);
    });

    testWidgets('visibility:hidden text is not read by screen readers', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        const MaterialApp(
          home: HtmlEmailView(
            html: '<p>shown <span style="visibility:hidden">secret</span></p>',
          ),
        ),
      );
      expect(find.bySemanticsLabel(RegExp('secret')), findsNothing);
      expect(find.bySemanticsLabel(RegExp('shown')), findsOneWidget);
      semantics.dispose();
    });

    for (final (name, style) in [
      ('display:none', 'display:none'),
      ('max-height:0', 'max-height:0;overflow:hidden'),
      ('max-block-size:0', 'max-block-size:0;overflow:hidden'),
      ('opacity:0', 'opacity:0'),
      ('font-size:0', 'font-size:0;line-height:0'),
      ('mso-hide:all with display:none', 'display:none;mso-hide:all'),
    ]) {
      testWidgets('a hidden preheader ($name) is not copied', (tester) async {
        final copied = await _copyAll(
          tester,
          '<div style="$style">Preview text for the inbox</div>'
          '<p>Hello</p>',
        );
        expect(copied!.trim(), 'Hello');
      });
    }
  });
}
