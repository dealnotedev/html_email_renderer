// Optional screenshots for reviewing typography, dark adaptation and folds.
// Run explicitly with flutter test test/reader_acceptance/preview_reading.dart.
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import '../support/hosts.dart';
import '../support/test_fonts.dart';
import 'inbox_samples.dart';
import 'preview.dart';

// A dark wordmark with transparent pixels around and between the letters.
Future<String> _logo() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(2);
  final painter = TextPainter(
    text: const TextSpan(
      text: 'Почтовая лавка',
      style: TextStyle(
        fontFamily: htmlTestSans,
        fontSize: 16,
        fontWeight: FontWeight.bold,
        color: Color(0xff173932),
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  painter.paint(canvas, const Offset(6, 3));
  painter.dispose();
  final picture = recorder.endRecording();
  final image = picture.toImageSync(268, 52);
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return 'data:image/png;base64,${base64Encode(bytes!.buffer.asUint8List())}';
  } finally {
    image.dispose();
    picture.dispose();
  }
}

String _order(String logo) =>
    '''
<body style="margin:0;background:#fff;color:#18322d;font:16px/1.45 sans-serif">
<div style="padding:18px">
  <img src="$logo" style="display:block" width="134" height="26" alt="Почтовая лавка">
  <h2 style="margin:22px 0 8px;font-size:22px">Заказ собран</h2>
  <div style="font-size:0;line-height:0">
    <b style="font-size:16px;line-height:24px">Заказ № 3581 </b>
    <a style="font-size:16px;line-height:24px;color:#176952" href="https://example.test/order">Чек</a>
  </div>
  <div>Заберите его до 17 мая.</div>
  <div style="font-size:0;line-height:18px">&nbsp;</div>
  <div style="padding:12px;background:#edf6f2;border-radius:10px">
    <b>Пункт выдачи </b><br>Улица Маячная,&nbsp;8<br>Ежедневно с&nbsp;9 до&nbsp;21
  </div>
  <a href="https://example.test/delivery" style="display:block;margin:18px 0;
    text-align:center;background:linear-gradient(90deg,#fff,#ffeb3b);
    border:1px solid #d8b52a;border-radius:10px;padding:12px;
    font-weight:bold;text-decoration:none;color:#111">Открыть заказ</a>
  <div style="font-size:14px">До встречи, <br><b>команда лавки</b></div>
</div></body>
''';

String _thread() {
  var reply = '<b>Анна</b><br>Встречаемся у входа в музей в 10 утра.';
  for (final (author, text) in [
    ('Марк', 'Какой вход выбрать?'),
    ('Анна', 'Главный, со стороны парка.'),
    ('Нина', 'Я возьму билеты для всей группы.'),
    ('Олег', 'Нас будет шестеро.'),
    ('Марк', 'Захвачу фотоаппарат.'),
    ('Анна', 'После экскурсии можем заглянуть в кафе.'),
    ('Олег', 'Столик на полдень забронировал.'),
  ]) {
    reply =
        '<b>$author</b><br>$text<blockquote type="cite">$reply</blockquote>';
  }
  return '''
<style>
body {margin:0;background:#fff;color:#222f3e;font-size:16px;line-height:1.4}
blockquote {margin:16px 0 0 20px;padding-left:12px;border-left:2px solid #acc2d9}
b {color:#285988}
</style>
<div style="padding:16px">
  <h2 style="font-size:21px;margin:0 0 12px">Экскурсия в субботу</h2>
  <div>Отлично! До встречи у музея.</div>
  <div class="gmail_signature">Ирина<br>Клуб городских прогулок</div>
  <blockquote type="cite">$reply</blockquote>
</div>
''';
}

void main() {
  late String order;
  setUpAll(() async => order = _order(await _logo()));
  for (final (name, dark, scale, thread) in [
    ('order', false, 1.0, false),
    ('order-large', false, 2.0, false),
    ('order-dark', true, 1.0, false),
    ('order-dark-large', true, 2.0, false),
    ('thread', false, 1.0, true),
    ('thread-dark', true, 1.0, true),
  ]) {
    testWidgets(name, (tester) async {
      final controller = HtmlEmailController();
      addTearDown(controller.dispose);
      await pumpHtmlEmail(
        tester,
        thread ? _thread() : order,
        controller: controller,
        width: 320,
        textScale: scale,
        brightness: dark ? Brightness.dark : Brightness.light,
        config: HtmlRenderConfig(
          overflow: HtmlOverflowStrategy.fitToWidth,
          defaultFontFamily: htmlTestSans,
          userStyleSheet: inboxFonts,
          colorMode: dark
              ? HtmlEmailColorMode.dark
              : HtmlEmailColorMode.original,
          darkImageTreatment: HtmlDarkImageTreatment.recommended,
          quotedText: const HtmlQuotedTextConfig(
            collapse: HtmlQuoteCollapse.all,
            collapseSignatures: true,
          ),
        ),
      );
      await settle(tester);
      await tester.pumpAndSettle();
      if (thread) {
        expect(controller.quotedText.sections, hasLength(2));
        await writeReaderPreview(tester, controller, 'reading-$name-folded');
        controller.quotedText.expandAll();
        await tester.pumpAndSettle();
        expect(renderedText(tester), contains('Встречаемся'));
      } else {
        expect(find.byType(RawImage), findsOneWidget);
      }
      await writeReaderPreview(tester, controller, 'reading-$name');
      if (!thread) {
        expect((await controller.find('Открыть заказ')).matchCount, 1);
        await tester.pumpAndSettle();
        expect(visibleWordRects(tester, 'Открыть заказ'), isNotEmpty);
      }
    });
  }
}
