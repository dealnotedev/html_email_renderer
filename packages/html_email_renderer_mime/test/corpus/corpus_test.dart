import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';

import 'audit.dart';
import 'input.dart';

void main() {
  test(
    'sorts files, ignores other formats and hides arbitrary folder names',
    () {
      final root = Directory.systemTemp.createTempSync('input-');
      addTearDown(() => root.deleteSync(recursive: true));
      final private = Directory('${root.path}/confidential')..createSync();
      File('${private.path}/example.HTM').writeAsBytesSync([
        ...ascii.encode('<meta charset="windows-1251">'),
        0xd4,
      ]);
      File('${root.path}/secret.zip').writeAsStringSync('unsupported');
      File('${root.path}/1.EML').writeAsStringSync(
        'Subject: client\r\nContent-Type: text/plain\r\n\r\nText only',
      );
      final inputs = corpusFiles(root);
      expect(inputs.map((item) => item.id), [1, 2]);
      expect(inputs.map((item) => item.group), ['other', 'other']);
      expect(inputs.first.read().plainText?.text, 'Text only');
      expect(inputs.last.read().html, endsWith('Ф'));
      expect(
        () => inputs.first.read(maxBytes: 12),
        throwsA(isA<MimeEmailLimitException>()),
      );
    },
  );

  testWidgets(
    'exercises a MIME alternative without including mail in the report',
    (tester) async {
      final email = parseMimeEmail(
        utf8.encode(
          'Subject: private-subject\r\n'
          'Content-Type: multipart/alternative; boundary=alt\r\n\r\n'
          '--alt\r\nContent-Type: text/plain\r\n\r\nFallback\r\n'
          '--alt\r\nContent-Type: text/html; charset=utf-8\r\n\r\n'
          '<p>private-body</p>'
          '<a href="https://private.example/order">Check status</a>'
          '<img width=160 height=120 src="https://private.example/pixel">'
          '<div style="display:none"><a href="https://hidden.example/">hidden</a></div>'
          '\r\n--alt--\r\n',
        ),
      );
      final row = await auditMessage(tester, email, width: 320);
      expect(row['outcome'], 'rendered');
      expect(row['linksTapped'], 1);
      expect(row['links'], 1);
      expect(row['blockedImages'], 1);
      expect(row['issues'], isEmpty);
      expect(jsonEncode(row), isNot(contains('private')));
      expect(jsonEncode(row), isNot(contains('Check status')));
      expect(jsonEncode(row), isNot(contains('example')));
    },
  );

  testWidgets(
    'separates missing MIME bodies from blank layouts and image-only messages',
    (tester) async {
      Future<Map<String, Object>> inspect(String source) =>
          auditMessage(tester, MimeEmail.fromBodies(html: source), width: 320);
      expect((await inspect(''))['outcome'], 'noBody');
      expect(
        (await inspect('<div style="display:none">Secret</div>'))['issues'],
        contains('blank'),
      );
      final images = await inspect(
        '<img width=240 height=160 src="https://example.test/photo">',
      );
      expect(images['issues'], isNot(contains('blank')));
      expect(images['issues'], contains('imagesOnly'));
      final ok = await auditMessage(
        tester,
        MimeEmail.fromBodies(plainText: 'Hello world'),
        width: 390,
      );
      expect(ok['issues'], isEmpty);
      expect(ok['words'], 2);
    },
  );

  testWidgets('flags unusually wide content and long text-free gaps', (
    tester,
  ) async {
    final email = MimeEmail.fromBodies(
      html:
          '<div style="width:1000px;min-width:1000px;white-space:nowrap">'
          '${'W' * 96}</div>'
          '<div style="height:2400px"></div><div>Next</div>',
    );
    final row = await auditMessage(tester, email, width: 320);
    expect(row['issues'], containsAll(['shrink', 'pan', 'gap']));
  });
}
