import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';

MimeEmail _parse(String message, {bool decodeAttachments = true}) =>
    parseMimeEmail(
      Uint8List.fromList(utf8.encode(message)),
      options: MimeEmailParseOptions(decodeAttachments: decodeAttachments),
    );

String _part(String type, String body) => 'Content-Type: $type\n\n$body';

String _multipart(String type, Iterable<String> parts) => _part(
  'multipart/$type; boundary=separate',
  'Preamble\n--separate\n${parts.join('\n--separate\n')}\n'
      '--separate--\nIgnored epilogue',
);

void main() {
  test('decoded whitespace-only HTML yields to the authored text', () {
    final email = MimeEmail.fromBodies(html: ' \t\n', plainText: 'Greetings');
    expect(email.bodyKind, MimeEmailBodyKind.plainText);
    expect(email.html, isNull);
    expect(email.root.contentType.mediaType, 'text/plain');
    expect(email.root.encodedLength, 'Greetings'.length);
    expect(email.toHtmlEmailView()?.plainText, 'Greetings');
    expect(email.toSliverHtmlEmail()?.html, isNull);
    expect(MimeEmail.fromBodies(html: '').bodyKind, MimeEmailBodyKind.none);
    expect(MimeEmail.fromBodies(html: ' <p>A</p> ').html, ' <p>A</p> ');
  });

  test('uses the last supported alternative and retains calendar data', () {
    final email = _parse(
      _multipart('alternative', [
        _part('text/html', '<p>First</p>'),
        _part('text/plain', 'Plain alternative'),
        _part('text/x-amp-html', '<p>AMP</p>'),
        _part('text/watch-html', '<p>Watch</p>'),
        _part('text/html', '<p>Last</p>'),
        _part('text/calendar', 'BEGIN:VCALENDAR'),
      ]),
    );
    expect(email.html, '<p>Last</p>');
    expect(email.plainText?.text, 'Plain alternative');
    expect(email.attachments.last.kind, MimeEmailAttachmentKind.calendar);
    expect(email.root.children.map((part) => part.path), [
      '1',
      '2',
      '3',
      '4',
      '5',
      '6',
    ]);

    final fallback = _parse(
      _multipart('alternative', [
        _part('text/plain', 'With fallback'),
        _part('text/html', ' \t '),
      ]),
    );
    expect(fallback.bodyKind, MimeEmailBodyKind.plainText);
    expect(
      fallback.warnings.map((warning) => warning.kind),
      contains(MimeEmailWarningKind.emptyHtmlBody),
    );
  });

  test('keeps signed, reported, encrypted and digest message structure', () {
    final signed = _parse(
      _multipart('signed', [
        _part('text/plain', 'Signed content'),
        _part('application/pkcs7-signature', 'Signature'),
      ]),
    );
    expect(signed.isSigned, isTrue);
    expect(signed.plainText?.text, 'Signed content');
    expect(signed.attachments.single.kind, MimeEmailAttachmentKind.signature);

    final reported = _parse(
      _multipart('report', [
        _part('text/plain', 'Explanation'),
        _part('message/delivery-status', 'Action: failed'),
      ]),
    );
    expect(reported.plainText?.text, 'Explanation');
    expect(reported.attachments.single.mediaType, 'message/delivery-status');

    final encrypted = _parse(_part('application/pkcs7-mime', 'Encrypted'));
    expect(encrypted.isEncrypted, isTrue);
    expect(encrypted.bodyKind, MimeEmailBodyKind.none);
    expect(encrypted.warnings.single.kind, MimeEmailWarningKind.encrypted);

    final digest = _parse(
      _multipart('digest', [
        '\nSubject: Nested synthetic message\n\nBody\n--separateX\nEnd',
      ]),
      decodeAttachments: false,
    );
    expect(digest.attachments.single.kind, MimeEmailAttachmentKind.message);
    expect(digest.attachments.single.bytes, isNull);
    expect(digest.attachments.single.size, greaterThan(30));
    expect(digest.root.children.single.path, '1');
  });

  test('an attached .p7m file leaves the mixed body readable', () {
    for (final type in ['application/pkcs7-mime', 'application/x-pkcs7-mime']) {
      final file =
          'Content-Type: $type\n'
          'Content-Disposition: attachment; filename="file.p7m"\n\nEXAMPLE';
      final email = _parse(
        _multipart('mixed', [_part('text/plain', 'Body text'), file]),
      );
      expect(email.plainText?.text, 'Body text');
      expect(email.attachments.single.fileName, 'file.p7m');
      expect(email.attachments.single.bytes, ascii.encode('EXAMPLE'));
      expect(email.isEncrypted, isFalse);
      expect(email.warnings, isEmpty);

      // An S/MIME envelope at the message root can itself be marked attached.
      expect(_parse(file).isEncrypted, isTrue);
    }
  });

  test('warns on a missing root and keeps the first CID without network', () {
    final email = _parse(
      _part(
        'multipart/related; boundary=sep; start="<absent>"',
        '--sep\n${_part('text/html', '<img src="cid:logo">')}\n'
            '--sep\nContent-Type: image/png\nContent-ID: <LOGO>\n\nfirst\n'
            '--sep\nContent-Type: image/png\nContent-ID: <logo>\n\nsecond\n'
            '--sep\nContent-Type: image/png\nContent-ID: <unused>\n\nunused\n'
            '--sep--',
      ),
    );
    expect(email.inlineParts, hasLength(2));
    expect(email.inlineImageBytes('cid:logo')?.bytes, ascii.encode('first'));
    expect(email.attachments.single.isInline, isTrue);
    expect(
      email.warnings.map((warning) => warning.kind),
      containsAll([
        MimeEmailWarningKind.duplicateContentId,
        MimeEmailWarningKind.missingRelatedRoot,
      ]),
    );
  });
}
