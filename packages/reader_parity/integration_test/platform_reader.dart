import 'dart:convert';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../test/support/test_images.dart' show kEncoded4By2Png;

// These are reviewed synthetic messages, never user mail. The browser gets a
// local image in place of the CID, no network access and no navigation.
const invitationCid = 'invitation@example.test';
const readerHeight = 480.0;
const phoneOnly = bool.fromEnvironment('READER_PHONE');

String document(String source, String id) {
  final header =
      '''
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width,initial-scale=1">
  <meta http-equiv="Content-Security-Policy"
      content="default-src 'none'; style-src 'unsafe-inline'; img-src data:; form-action 'none'">
  <meta name="sample" content="$id">
  <style>html,body{margin:0;padding:0;font:16px/1.25 sans-serif;
    -webkit-text-size-adjust:100%;text-size-adjust:100%}</style>
  ''';
  final head = RegExp(
    r'<head\b[^>]*>',
    caseSensitive: false,
  ).firstMatch(source);
  if (head != null) return source.replaceRange(head.end, head.end, header);
  final body = RegExp(r'<body\b', caseSensitive: false).firstMatch(source);
  if (body == null) throw FormatException('Missing body in $id');
  return source.replaceRange(body.start, body.start, '<head>$header</head>');
}

Future<Map<String, dynamic>> reference(
  WidgetTester tester,
  WebViewController controller,
  String id,
  String html, {
  required String probe,
}) async {
  await controller.loadHtmlString(
    html.replaceAll('cid:$invitationCid', kEncoded4By2Png),
  );
  for (var step = 0; step < 100; step++) {
    await tester.pump(const Duration(milliseconds: 80));
    final result = await controller.runJavaScriptReturningResult(probe);
    if (result is! String || result.isEmpty) continue;
    final value = jsonDecode(result);
    if (value == '') continue;
    final map =
        (value is String ? jsonDecode(value) : value) as Map<String, dynamic>;
    if (map['id'] == id) return map;
  }
  throw StateError('No complete reference document for $id');
}

Widget readerHost(double width, Widget body, {double scale = 1}) => WidgetsApp(
  color: const Color(0xffffffff),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: width, height: readerHeight, child: body),
    ),
  ),
);

Future<WebViewController> createBrowser() async {
  final web = WebViewController();
  await web.setJavaScriptMode(JavaScriptMode.unrestricted);
  await web.setNavigationDelegate(
    NavigationDelegate(
      onNavigationRequest: (request) =>
          request.url.startsWith('about:') || request.url.startsWith('data:')
          ? NavigationDecision.navigate
          : NavigationDecision.prevent,
    ),
  );
  return web;
}

Future<WebViewController> mountBrowser(
  WidgetTester tester,
  double width,
) async {
  final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
  expect(
    screen.width >= width && screen.height >= readerHeight,
    isTrue,
    reason:
        'Need at least $width × $readerHeight logical pixels. '
        'Use --dart-define=READER_PHONE=true on a phone at least 390 px wide.',
  );
  final web = await createBrowser();
  await tester.pumpWidget(readerHost(width, WebViewWidget(controller: web)));
  await tester.pumpAndSettle();
  expect(tester.getSize(find.byType(WebViewWidget)), Size(width, readerHeight));
  return web;
}

({Rect selection, Rect paragraph}) textBounds(
  WidgetTester tester,
  String text,
) {
  for (final paragraph in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    final plain = paragraph.text.toPlainText(includeSemanticsLabels: false);
    final start = plain.indexOf(text);
    if (start < 0) continue;
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: start, extentOffset: start + text.length),
    );
    if (boxes.isEmpty) continue;
    final transform = paragraph.getTransformTo(null);
    return (
      selection: MatrixUtils.transformRect(
        transform,
        boxes.map((b) => b.toRect()).reduce((a, b) => a.expandToInclude(b)),
      ),
      paragraph: MatrixUtils.transformRect(
        transform,
        Offset.zero & paragraph.size,
      ),
    );
  }
  throw TestFailure('No painted glyphs for a required marker');
}

double rounded(num n) => (n * 100).round() / 100;
