import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';

// Outlook marks a reply and a forward alike, and the header it writes has
// the subject of the original message.
const _html =
    '<div>Could you check these numbers for me?</div>'
    '<div id="appendonsend"></div><hr><div id="divRplyFwdMsg"><b>From:</b> '
    'Ann Example<br><b>Sent:</b> Monday, March 3, 2025 10:00<br><b>To:</b> '
    'Bob Example<br><b>Subject:</b> Budget</div><div>Original text</div>';

const _text =
    'Could you check these numbers for me?\r\n\r\n'
    '________________________________\r\nFrom: Ann Example\r\n'
    'Sent: Monday, March 3, 2025 10:00\r\nTo: Bob Example\r\n'
    'Subject: Budget\r\n\r\nOriginal text\r\n';

MimeEmail _message(String subject) => parseMimeEmail(
  Uint8List.fromList(
    utf8.encode(
      'Subject: $subject\r\n'
      'Content-Type: multipart/alternative; boundary=alt\r\n\r\n'
      '--alt\r\nContent-Type: text/plain; charset=utf-8\r\n\r\n$_text'
      '\r\n--alt\r\nContent-Type: text/html; charset=utf-8\r\n\r\n$_html'
      '\r\n--alt--\r\n',
    ),
  ),
);

const _folding = HtmlRenderConfig(quotedText: HtmlQuotedTextConfig());

void main() {
  testWidgets('every view tells a forward from a reply by the subject', (
    tester,
  ) async {
    for (final (subject, forward) in [
      ('FW: Budget', true),
      ('=?UTF-8?Q?WG=3A_Pl=C3=A4ne?=', true),
      ('RE: Budget', false),
      ('Re: FW: Budget', false),
    ]) {
      final email = _message(subject);
      for (final preferPlainText in [false, true]) {
        for (final view in <Widget>[
          SingleChildScrollView(
            child: email.toHtmlEmailView(
              config: _folding,
              preferPlainText: preferPlainText,
            ),
          ),
          CustomScrollView(
            slivers: [
              email.toSliverHtmlEmail(
                config: _folding,
                preferPlainText: preferPlainText,
              )!,
            ],
          ),
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: KeyedSubtree(key: UniqueKey(), child: view),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final reason =
              '$subject, ${view.runtimeType}, preferPlainText=$preferPlainText';
          expect(
            find.byType(HtmlQuoteToggle),
            forward ? findsNothing : findsOneWidget,
            reason: reason,
          );
          expect(
            find.textContaining('Original text', findRichText: true),
            forward ? findsOneWidget : findsNothing,
            reason: reason,
          );
        }
      }
    }
  });

  test('a subject the host configured is kept', () {
    final email = _message('FW: Budget');
    const own = HtmlRenderConfig(
      quotedText: HtmlQuotedTextConfig(messageSubject: 'Re: Budget'),
    );
    expect(
      email.toHtmlEmailView(config: own)!.config.quotedText!.messageSubject,
      'Re: Budget',
    );
    // Without folding there is nothing to pass.
    const plain = HtmlRenderConfig();
    expect(email.toHtmlEmailView(config: plain)!.config, same(plain));
    expect(
      email
          .analysisOptions(
            const HtmlAnalysisOptions(messageSubject: 'Re: Budget'),
          )
          .messageSubject,
      'Re: Budget',
    );
    const options = HtmlAnalysisOptions(previewLength: 50);
    expect(
      MimeEmail.fromBodies(html: _html).analysisOptions(options),
      same(options),
    );
  });

  test('analysisOptions make the analysis agree with the views', () {
    for (final (subject, kind) in [
      ('FW: Budget', HtmlMessageSectionKind.forward),
      ('RE: Budget', HtmlMessageSectionKind.quote),
    ]) {
      final email = _message(subject);
      final options = email.analysisOptions(
        const HtmlAnalysisOptions(previewLength: 10),
      );
      expect(options.previewLength, 10);
      final html = analyzeHtmlEmail(email.html!, options: options);
      expect(html.quotedSections.single.kind, kind);
      final text = analyzeParsedEmail(
        parsePlainTextEmail(email.plainText!.text),
        options: options,
      );
      expect(text.quotedSections.single.kind, kind);
    }
  });
}
