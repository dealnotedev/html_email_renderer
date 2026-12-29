import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' as rendering show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pumpMaterial(
  WidgetTester tester,
  String html,
  HtmlEmailController controller, {
  HtmlRenderConfig config = const HtmlRenderConfig(),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: HtmlEmailView(
            html: html,
            config: config,
            controller: controller,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  late HtmlEmailController controller;

  setUp(() => controller = HtmlEmailController());
  tearDown(() => controller.dispose());

  testWidgets('select all gives the structured copy', (tester) async {
    await _pumpMaterial(tester, '<p>One</p><p>Two</p>', controller);
    expect(controller.selectedText, isNull);
    expect(controller.selectAll(), isTrue);
    await tester.pump();
    // Chrome copies a blank line between paragraphs.
    expect(controller.selectedText, 'One\n\nTwo');
    // No toolbar is shown for a programmatic select-all.
    expect(find.text('Copy'), findsNothing);

    await _pumpMaterial(
      tester,
      '<table><tr><td>A</td><td>B</td></tr><tr><td>C</td><td>D</td></tr>'
      '</table>',
      controller,
    );
    controller.selectAll();
    await tester.pump();
    expect(controller.selectedText, 'A\tB\nC\tD');
  });

  testWidgets('text painted with its background is ordinary text', (
    tester,
  ) async {
    const clipped =
        'background:linear-gradient(90deg,#f00,#00f);'
        '-webkit-background-clip:text;color:transparent';
    final semantics = tester.ensureSemantics();
    final links = <HtmlLinkInfo>[];
    await _pumpMaterial(
      tester,
      '<h1 style="$clipped">Big sale</h1><p>Only <span style="$clipped">today'
      '</span> at <a href="https://example.com/" style="$clipped">our shop</a>'
      '</p>',
      controller,
      config: HtmlRenderConfig(links: HtmlLinkCallbacks(onTap: links.add)),
    );
    controller.selectAll();
    await tester.pump();
    expect(controller.selectedText, 'Big sale\n\nOnly today at our shop');
    controller.clearSelection();
    expect((await controller.find('sale')).matchCount, 1);
    expect((await controller.find('only today')).matchCount, 1);
    expect(find.bySemanticsLabel('Big sale'), findsOneWidget);
    tester.semantics.tap(find.semantics.byLabel('our shop'));
    expect(links.single.text, 'our shop');
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('copySelection writes the clipboard and keeps the selection', (
    tester,
  ) async {
    final clipboard = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') clipboard.add(call.arguments);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await _pumpMaterial(tester, '<p>One</p><p>Two</p>', controller);
    expect(await controller.copySelection(), isFalse);
    expect(clipboard, isEmpty);
    controller.selectAll();
    await tester.pump();
    expect(await controller.copySelection(), isTrue);
    expect(clipboard.single, {'text': 'One\n\nTwo'});
    expect(controller.selectedText, 'One\n\nTwo');

    controller.clearSelection();
    await tester.pump();
    expect(controller.selectedText, isNull);
    expect(await controller.copySelection(), isFalse);
  });

  testWidgets('no selection when it is disabled', (tester) async {
    await _pumpMaterial(
      tester,
      '<p>One</p>',
      controller,
      config: const HtmlRenderConfig(
        selection: HtmlSelectionConfig(enabled: false),
      ),
    );
    expect(controller.selectAll(), isFalse);
    expect(controller.selectedText, isNull);
    // The plain text does not need the selection.
    expect(controller.plainText, 'One');
  });

  testWidgets('copies the full sliver without building or selecting its tail', (
    tester,
  ) async {
    final clipboard = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboard.add(call.arguments);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    expect(await controller.copyDocumentText(), isFalse);
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(0),
          slivers: [
            SliverHtmlEmail(
              html:
                  '<p>First section</p>${'<p>Filler</p>' * 100}'
                  '<p>Last section</p>',
              controller: controller,
              config: const HtmlRenderConfig(
                selection: HtmlSelectionConfig(enabled: false),
              ),
            ),
          ],
        ),
      ),
    );
    expect(find.text('Last section'), findsNothing);
    expect(await controller.copyDocumentText(), isTrue);
    final copied = (clipboard.single as Map)['text'] as String;
    expect(copied, startsWith('First section'));
    expect(copied, endsWith('Last section'));
    expect(controller.selectedText, isNull);
    expect(find.text('Last section'), findsNothing);
  });

  testWidgets('works in a CupertinoApp and a WidgetsApp', (tester) async {
    await tester.pumpWidget(
      CupertinoApp(
        home: SingleChildScrollView(
          child: HtmlEmailView(
            html: '<p>One</p><p>Two</p>',
            controller: controller,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(controller.selectAll(), isTrue);
    await tester.pump();
    expect(controller.selectedText, 'One\n\nTwo');

    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xff000000),
        onGenerateRoute: (settings) => PageRouteBuilder<void>(
          pageBuilder: (context, _, _) => SingleChildScrollView(
            child: HtmlEmailView(
              html: '<p>Three</p><p>Four</p>',
              controller: controller,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(controller.selectAll(), isTrue);
    await tester.pump();
    expect(controller.selectedText, 'Three\n\nFour');

    // No Overlay: no selection.
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SingleChildScrollView(
          child: HtmlEmailView(html: '<p>Five</p>', controller: controller),
        ),
      ),
    );
    await tester.pump();
    expect(controller.selectAll(), isFalse);
  });

  testWidgets('plainText is the analysis plain text', (tester) async {
    const html =
        '<h1>Title</h1><p>Hello <b>world</b>.</p><ul><li>one</li><li>two</li>'
        '</ul><table><tr><td>a</td><td>b</td></tr></table>'
        '<p style="display:none">hidden</p>';
    const config = HtmlRenderConfig(
      selection: HtmlSelectionConfig(enabled: false),
    );
    await _pumpMaterial(tester, html, controller, config: config);
    final expected = analyzeHtmlEmail(html, config: config).plainText;
    expect(expected, isNotEmpty);
    expect(controller.plainText, expected);
    // Computed once per message.
    expect(identical(controller.plainText, controller.plainText), isTrue);
  });

  testWidgets('plainText of a rejected message is its fallback text', (
    tester,
  ) async {
    await _pumpMaterial(
      tester,
      '<p>${'word ' * 100}</p>',
      controller,
      config: const HtmlRenderConfig(maxHtmlCharacters: 50),
    );
    expect(controller.plainText, startsWith('word word'));
  });
}
