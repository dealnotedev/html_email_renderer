@TestOn('browser')
@Tags(['web'])
library;

import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:html_email_renderer/src/images/image_report_recorder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

// JavaScript numbers are exact up to 2^53 and shift 32 bits, so the ranges
// of sections that end the message need arithmetic that stays within both.

const _replies = {
  'Gmail':
      '<div dir="ltr">Sounds good, see you on Friday.</div><br>'
      '<div class="gmail_quote"><div dir="ltr" class="gmail_attr">On Mon, '
      'Jan 5, 2026 at 9:00 AM Jane &lt;<a href="mailto:jane@example.com">'
      'jane@example.com</a>&gt; wrote:<br></div><blockquote '
      'class="gmail_quote" style="margin:0 0 0 .8ex;border-left:1px solid '
      '#ccc;padding-left:1ex">Original question text</blockquote></div>',
  'Apple Mail':
      '<html><body>Sounds good, see you on Friday.<br><div><br>'
      '<blockquote type="cite"><div>On Jan 5, 2026, at 9:00 AM, Jane '
      '&lt;jane@example.com&gt; wrote:</div><br><div>Original question text'
      '</div></blockquote></div></body></html>',
  'Outlook':
      '<div class="WordSection1"><p class="MsoNormal">Sounds good, see you '
      'on Friday.</p><div style="border:none;border-top:solid #E1E1E1 1.0pt;'
      'padding:3.0pt 0in 0in 0in"><p class="MsoNormal"><b>From:</b> Jane '
      '&lt;jane@example.com&gt;<br><b>Sent:</b> Monday, January 5, 2026 9:00 '
      'AM<br><b>To:</b> Sam &lt;sam@example.com&gt;<br><b>Subject:</b> '
      'Plan</p></div><p class="MsoNormal">Original question text</p></div>',
};

void main() {
  for (final MapEntry(key: client, value: html) in _replies.entries) {
    test('a quote that ends a reply from $client gets its range', () {
      final analysis = analyzeHtmlEmail(html);
      expect(analysis.previewText, 'Sounds good, see you on Friday.');
      expect(
        analysis.plainTextWithoutQuotes.trim(),
        'Sounds good, see you on Friday.',
      );
      expect(analysis.plainText, contains('Original question text'));
      final range = analysis.quotedSections.single.plainTextRange;
      expect(range.start, greaterThan(0));
      expect(range.end, analysis.plainText.length);
    });
  }

  test('a signature that ends the message gets its range', () {
    final analysis = analyzeHtmlEmail(
      '<div dir="ltr">See you on Friday.<br><div class="gmail_signature" '
      'data-smartmail="gmail_signature"><div dir="ltr">Sam Example<br>'
      'Sales</div></div></div>',
    );
    final range = analysis.signatures.single.plainTextRange;
    expect(range.start, greaterThan(0));
    expect(range.end, analysis.plainText.length);
  });

  test('a blocked image outside the document is reported last', () {
    final body = dom.Element.html('<div><p></p><p></p></div>');
    final [first, second] = body.children;
    final recorder = HtmlImageReportRecorder();
    void record(dom.Element owner, String name) => recorder.record(
      owner,
      HtmlImageRequest(
        src: 'https://img.example.test/$name.png',
        kind: HtmlImageKind.background,
      ),
      const HtmlImageResolution.blocked(),
    );
    // A box records its background after its children's.
    record(second, 'second');
    record(dom.Element.tag('p'), 'outside');
    record(first, 'first');
    expect(
      [
        for (final request in recorder.report.blockedRequests)
          Uri.parse(request.src).pathSegments.single,
      ],
      ['first.png', 'second.png', 'outside.png'],
    );
  });
}
