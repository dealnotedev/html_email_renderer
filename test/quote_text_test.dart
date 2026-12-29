import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/client_messages.dart';

void main() {
  group('quoteDepth and stripQuoteMarkers', () {
    test('count leading markers with spaces between them', () {
      expect(HtmlQuoteText.quoteDepth('> a'), 1);
      expect(HtmlQuoteText.quoteDepth('>> a'), 2);
      expect(HtmlQuoteText.quoteDepth('> > a'), 2);
      expect(HtmlQuoteText.quoteDepth('  >>> a'), 3);
      expect(HtmlQuoteText.quoteDepth('a > b'), 0);
      expect(HtmlQuoteText.quoteDepth(''), 0);
    });

    test('strip the markers and the one space after them', () {
      expect(HtmlQuoteText.stripQuoteMarkers('> a'), 'a');
      expect(HtmlQuoteText.stripQuoteMarkers('> >  a'), ' a');
      expect(HtmlQuoteText.stripQuoteMarkers('>>a'), 'a');
      expect(HtmlQuoteText.stripQuoteMarkers('plain'), 'plain');
    });
  });

  group('isSignatureDelimiter (RFC 3676 section 4.3)', () {
    test('accepts dash dash space, no-break space or nothing', () {
      expect(HtmlQuoteText.isSignatureDelimiter('-- '), isTrue);
      expect(HtmlQuoteText.isSignatureDelimiter('-- '), isTrue);
      expect(HtmlQuoteText.isSignatureDelimiter('--'), isTrue);
      expect(HtmlQuoteText.isSignatureDelimiter('-- \r'), isTrue);
    });

    test('rejects other rules and text after the dashes', () {
      expect(HtmlQuoteText.isSignatureDelimiter('---'), isFalse);
      expect(HtmlQuoteText.isSignatureDelimiter('-- text'), isFalse);
      expect(HtmlQuoteText.isSignatureDelimiter(' -- '), isFalse);
      expect(HtmlQuoteText.isSignatureDelimiter('-'), isFalse);
    });
  });

  group('isAttribution', () {
    const attributions = {
      'English': 'On Mon, 3 Mar 2025 at 10:00, Ann Example wrote:',
      'German': 'Am 03.03.2025 um 10:00 schrieb Ann Example:',
      'French': 'Le lun. 3 mars 2025 à 10:00, Ann Example a écrit :',
      'Spanish': 'El lun, 3 mar 2025 a las 10:00, Ann Example escribió:',
      'Italian': 'Il giorno lun 3 mar 2025 alle 10:00 Ann Example ha scritto:',
      'Portuguese': 'Em seg., 3 de mar. de 2025 às 10:00, Ann escreveu:',
      'Dutch': 'Op ma 3 mrt 2025 om 10:00 schreef Ann Example:',
      'Swedish': 'Den 3 mars 2025 kl. 10:00 skrev Ann Example:',
      'Polish': 'W dniu 3.03.2025 o 10:00, Ann Example napisał(a):',
      'Russian': '3 марта 2025 г., в 10:00, Ann Example написал(а):',
      'Russian (пишет)':
          'Понедельник, 3 марта 2025, 10:00 +01:00 от Ann пишет:',
      'Czech': 'Dne 3. 3. 2025 10:00 Ann Example napsal(a):',
      'Japanese': '2025年3月3日(月) 10:00 Ann Example のメッセージ:',
      'Chinese': 'Ann Example 于2025年3月3日周一 10:00写道：',
      'Gmail (any locale)':
          '2025-03-03 10:00 GMT+01:00 Ann Example <ann@example.com>:',
    };
    for (final MapEntry(key: language, value: line) in attributions.entries) {
      test(language, () {
        expect(HtmlQuoteText.isAttribution(line), isTrue, reason: line);
      });
    }

    test('names in quotes are tolerated', () {
      expect(
        HtmlQuoteText.isAttribution(
          'On Mon, Mar 3, 2025 at 10:00 AM "Ann Example" '
          '<ann@example.com> wrote:',
        ),
        isTrue,
      );
    });

    test('sentences that are not attributions', () {
      expect(
        HtmlQuoteText.isAttribution('On Monday we wrote the plan.'),
        isFalse,
      );
      expect(HtmlQuoteText.isAttribution('Here is what she wrote'), isFalse);
      expect(HtmlQuoteText.isAttribution('Contact: ann@example.com'), isFalse);
      expect(HtmlQuoteText.isAttribution('Meeting at 10:00:'), isFalse);
      expect(HtmlQuoteText.isAttribution(''), isFalse);
    });

    test('lines over 1000 characters are rejected before matching', () {
      final line = 'On ${'a' * 1000} wrote:';
      expect(HtmlQuoteText.isAttribution(line), isFalse);
    });
  });

  group('attributionLength', () {
    test('a one-line attribution', () {
      expect(
        HtmlQuoteText.attributionLength([
          'Hi',
          'On Mon, Mar 3, 2025 at 10:00 AM Ann <ann@example.com> wrote:',
        ], 1),
        1,
      );
    });

    test('the attribution Gmail wraps onto two lines', () {
      final lines = [
        'On Mon, Mar 3, 2025 at 10:00 AM Ann Example <ann@',
        'example.com> wrote:',
        '> quoted',
      ];
      expect(HtmlQuoteText.attributionLength(lines, 0), 2);
      expect(HtmlQuoteText.attributionLength(lines, 2), 0);
    });

    test('no attribution', () {
      expect(HtmlQuoteText.attributionLength(['Hello', 'world'], 0), 0);
      expect(HtmlQuoteText.attributionLength(const [], 0), 0);
    });
  });

  group('separators and headers', () {
    test('forward separators', () {
      for (final line in [
        '---------- Forwarded message ---------',
        '-------- Forwarded Message --------',
        'Begin forwarded message:',
        '---------- Weitergeleitete Nachricht ---------',
      ]) {
        expect(HtmlQuoteText.isForwardSeparator(line), isTrue, reason: line);
      }
      for (final line in [
        ...appleForwardPhrases,
        '----- Forwarded Message -----',
        '------- Forwarded Message -------',
        '‐‐‐‐‐‐‐ Forwarded Message ‐‐‐‐‐‐‐',
        '----- Message transmis -----',
        '-------- Message transféré --------',
        '-------- Messaggio inoltrato --------',
        '-------- Mensaje reenviado --------',
        '-------- Mensagem encaminhada --------',
        '-------- Doorgestuurd bericht --------',
        '-------- Treść przekazanej wiadomości --------',
        '-------- Пересылаемое сообщение --------',
        '----- Перенаправлене повідомлення -----',
        '-------- İletilmiş İleti --------',
        '-------- 転送メッセージ --------',
        '-------- 转发的消息 --------',
      ]) {
        expect(HtmlQuoteText.isForwardSeparator(line), isTrue, reason: line);
      }
      expect(
        HtmlQuoteText.isForwardSeparator(
          '-------- Конец пересылаемого сообщения --------',
        ),
        isFalse,
      );
      expect(HtmlQuoteText.isForwardSeparator('Forwarded to you'), isFalse);
      expect(HtmlQuoteText.isForwardSeparator('---'), isFalse);
    });

    test('original message separators', () {
      for (final line in [
        '-----Original Message-----',
        '-------- Original Message --------',
        '-----Ursprüngliche Nachricht-----',
        "-----Message d'origine-----",
      ]) {
        expect(
          HtmlQuoteText.isOriginalMessageSeparator(line),
          isTrue,
          reason: line,
        );
      }
      expect(
        HtmlQuoteText.isOriginalMessageSeparator('Original message'),
        isFalse,
      );
    });

    test('header labels in every listed language', () {
      for (final label in [
        'From:',
        'Von:',
        'De :',
        'Da:',
        'Van:',
        'Od:',
        'От:',
        'Från:',
        'Fra:',
        'Lähettäjä:',
        '发件人:',
        '寄件者:',
        '差出人:',
        '보낸 사람:',
        'Від:',
        'Kimden:',
        'Gönderen:',
        '寄件人:',
        '*From:* Ann',
      ]) {
        expect(
          HtmlQuoteText.isHeaderLabel('$label Ann Example'),
          isTrue,
          reason: label,
        );
      }
      expect(HtmlQuoteText.isHeaderLabel('Subject: Hello'), isFalse);
      expect(HtmlQuoteText.isHeaderLabel('Frogs: green'), isFalse);
    });

    test('header blocks', () {
      expect(
        HtmlQuoteText.isHeaderBlock([
          'From: Ann Example <ann@example.com>',
          'Sent: Monday, March 3, 2025 10:00 AM',
          'To: Bob Example',
          'Subject: Plans',
        ], 0),
        isTrue,
      );
      expect(
        HtmlQuoteText.isHeaderBlock([
          'Von: Ann Example',
          'Gesendet: Montag, 3. März 2025 10:00',
          'An: Bob',
          'Betreff: Pläne',
        ], 0),
        isTrue,
      );
      expect(
        HtmlQuoteText.isHeaderBlock(['From: Ann', 'Nothing else here'], 0),
        isFalse,
      );
    });
  });

  group('isForwardedBySubject', () {
    test('forward prefixes', () {
      for (final subject in [
        'FW: Budget',
        'Fwd: Budget',
        'fwd:Budget',
        ' FW : Budget',
        'WG: Budget',
        'TR : Budget',
        'RV: Budget',
        'ENC: Budget',
        'I: Budget',
        'PD: Budget',
        'Doorst: Budget',
        'İLT: Budget',
        'Пересл: Бюджет',
        'Переслано: Бюджет',
        '転送: 予算',
        '转发：预算',
        'FW: RE: Budget',
        'Fwd[2]: Budget',
        '[Fwd: Budget]',
        '[EXTERNAL] FW: Budget',
        '[team] [EXTERNAL] Fwd: Budget',
      ]) {
        expect(
          HtmlQuoteText.isForwardedBySubject(subject),
          isTrue,
          reason: subject,
        );
      }
    });

    test('reply prefixes', () {
      for (final subject in [
        'Re: Budget',
        'RE : Budget',
        'Re[2]: Budget',
        'Re(3): Budget',
        'Re^2: Budget',
        'AW: Budget',
        'Antw: Budget',
        'SV: Budget',
        'RES: Budget',
        'R: Budget',
        'Odp: Budget',
        'YNT: Budget',
        'Отв: Бюджет',
        'Відповідь: Бюджет',
        '返信: 予算',
        '答复: 转发: 预算',
        'RE: FW: Budget',
        '[EXTERNAL] Re: Budget',
      ]) {
        expect(
          HtmlQuoteText.isForwardedBySubject(subject),
          isFalse,
          reason: subject,
        );
      }
    });

    test('no prefix', () {
      for (final subject in [
        null,
        '',
        'Budget',
        'Budget: FW',
        'Forward planning',
        'Report: Re: Budget',
        '[Budget: 2025] plan',
        '[unclosed FW: Budget',
        '[]',
      ]) {
        expect(
          HtmlQuoteText.isForwardedBySubject(subject),
          isNull,
          reason: subject,
        );
      }
    });
  });

  group('isCoveringNote', () {
    test('next to no text, or a short text that points at the message', () {
      for (final note in [
        '',
        'FYI',
        'Ok.',
        '👍👍👍👍👍👍',
        'FYI, see below.',
        'Hi Bob, please see below. Ann',
        'Forwarding this to you.',
        'Zur Info',
        'Siehe unten.',
        'Voir ci-dessous.',
        'Para tu información.',
        'Vedi sotto, grazie.',
        'Segue abaixo.',
        'Zie hieronder.',
        'Zobacz poniżej.',
        'Bilginize.',
        'См. ниже.',
        'Дивіться нижче.',
        'ご参考まで。',
        '请见下面，供参考。',
      ]) {
        expect(HtmlQuoteText.isCoveringNote(note), isTrue, reason: note);
      }
    });

    test('a reply', () {
      for (final note in [
        'Thanks!',
        'Reply text',
        'Sounds good, see you on Friday.',
        'Looking forward to it.',
        'Danke, bis Freitag.',
        'Спасибо, договорились.',
        'わかりました。',
        // A phrase inside another word: "fyi", "ter info", "ниже".
        'Thanks for clarifying!',
        'Do you have better info?',
        'Согласен на снижение цены.',
        'The dates below do not work: ${'we need two more weeks. ' * 5}',
      ]) {
        expect(HtmlQuoteText.isCoveringNote(note), isFalse, reason: note);
      }
    });
  });

  group('adversarial lines finish within 100 ms', () {
    final lines = {
      'On + a×100k': 'On ${'a' * 100000}',
      '>×100k': '>' * 100000,
      '-×100k': '-' * 100000,
      'x@×50k': 'x@' * 50000,
      'x@×50k with colon': '${'x@' * 50000}:',
      'digits and colons': '${'1:' * 50000}:',
    };
    for (final MapEntry(key: name, value: line) in lines.entries) {
      test(name, () {
        final watch = Stopwatch()..start();
        HtmlQuoteText.quoteDepth(line);
        HtmlQuoteText.stripQuoteMarkers(line);
        HtmlQuoteText.isSignatureDelimiter(line);
        HtmlQuoteText.isAttribution(line);
        HtmlQuoteText.attributionLength([line, line], 0);
        HtmlQuoteText.isForwardSeparator(line);
        HtmlQuoteText.isOriginalMessageSeparator(line);
        HtmlQuoteText.isForwardedBySubject(line);
        HtmlQuoteText.isForwardedBySubject('[' * 1000);
        HtmlQuoteText.isCoveringNote(line);
        HtmlQuoteText.isHeaderLabel(line);
        HtmlQuoteText.isHeaderBlock([line, line, line], 0);
        HtmlTrackerHeuristics.isTrackingUrl(
          Uri(scheme: 'https', host: 'example.com', path: '/$line'),
        );
        expect(watch.elapsedMilliseconds, lessThan(100));
      });
    }
  });
}
