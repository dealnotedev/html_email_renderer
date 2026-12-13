// Compare the reading tasks in the reviewed inbox, independently of font
// rasterization and exact line wrapping. Do not load personal mail here.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:integration_test/integration_test.dart';

import '../../../test/reader_acceptance/inbox_layout.dart';
import '../../../test/support/reader_links.dart';
import '../inbox_paths.dart';
import 'platform_reader.dart';

// Check each text fragment, not the empty space in the centre of a wrapped
// link. The CSP blocks the two remote photos. Nothing navigates on a hit.
const _probe = r'''
(() => {
  const id = document.querySelector('meta[name=sample]')?.content;
  if (!id || document.readyState !== 'complete' ||
      document.fonts.status !== 'loaded' ||
      [...document.images].some(image => !image.complete)) return '';
  const root = document.documentElement;
  const links = Array.from(document.links, link => {
    const label = link.innerText.replace(/\s+/g, ' ').trim();
    const top = link.getBoundingClientRect().top + scrollY;
    link.scrollIntoView({block:'center',inline:'center',behavior:'instant'});
    const range = document.createRange();
    range.selectNodeContents(link);
    const boxes = [...range.getClientRects()].filter(b => b.width && b.height);
    const hit = boxes.length > 0 && boxes.every(b =>
      document.elementFromPoint(b.left + b.width/2, b.top + b.height/2)
        ?.closest('a') === link);
    return {label, href:link.href, hit, top};
  });
  return JSON.stringify({id, links, width:root.clientWidth,
    overflow:root.scrollWidth - root.clientWidth,
    blocked:[...document.images].filter(image => !image.naturalWidth).length,
    text:document.body.innerText.replace(/\s+/g,' ')});
})()
''';

const _frame = Duration(milliseconds: 16);

typedef _Case = ({
  String id,
  String html,
  List<String> markers,
  String action,
  Map<String, dynamic> browser,
});

Future<_Case> _load(
  String id,
  Future<Map<String, dynamic>> Function(String html) measure,
) async {
  final source = await rootBundle.loadString('fixtures/$id.html');
  final header = const LineSplitter().convert(source).first;
  final data = jsonDecode(header.substring(5, header.length - 4)) as Map;
  final html = document(source, id);
  return (
    id: id,
    html: html,
    markers: (data['markers'] as List).cast<String>(),
    action: data['action'] as String,
    browser: await measure(html),
  );
}

Future<void> _check(
  WidgetTester tester,
  _Case sample,
  double width,
  double scale, {
  required bool scroll,
}) async {
  final id = sample.id;
  final browser = sample.browser;
  final links = (browser['links'] as List).cast<Map<String, dynamic>>();
  final primary = links.singleWhere(
    (l) => l['href'] == 'https://example.test/$id',
  );
  expect(primary['label'], sample.action);
  expect(browser['width'], closeTo(width, 1));
  final blocked = id == 'price_watch' || id == 'recipe_letter' ? 1 : 0;
  expect(browser['blocked'], blocked);
  for (final marker in sample.markers) {
    expect(browser['text'], contains(marker));
  }
  for (final link in links) {
    expect(link['hit'], isTrue, reason: 'WebView hit: $link');
  }

  final controller = HtmlEmailController();
  final taps = <String>[];
  HtmlRenderReport? report;
  var images = HtmlImageReport.empty;
  final config = HtmlRenderConfig(
    baseFontSize: 16,
    overflow: HtmlOverflowStrategy.fitToWidth,
    colorMode: HtmlEmailColorMode.original,
    selection: const HtmlSelectionConfig(enabled: false),
    links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
    onRenderReport: (value) => report = value,
    onImageReport: (value) => images = value,
  );
  try {
    await tester.pumpWidget(
      readerHost(
        width,
        scroll
            ? HtmlEmailScrollView(
                html: sample.html,
                controller: controller,
                config: config,
              )
            : SingleChildScrollView(
                child: HtmlEmailView(
                  html: sample.html,
                  controller: controller,
                  config: config,
                ),
              ),
        scale: scale,
      ),
    );
    await tester.pumpAndSettle(_frame);
    expect(report?.outcome, HtmlRenderOutcome.rendered);
    expect(report?.isPartial, isFalse);
    expect(report?.fitOverflow.horizontal, lessThan(.5));
    expect(report?.fitScale, closeTo(1, .001));
    expect(images.blockedImages, blocked);
    Rect bounds(String label) => textBounds(tester, label).selection;
    if (scale == 1) checkInboxLayout(bounds, id, width, controller);
    final top = bounds(sample.action).top;
    final viewport = Rect.fromLTWH(0, 0, width, readerHeight).inflate(.5);
    Future<List<Rect>> reveal(String label) async {
      final found = controller.find(label, caseSensitive: true);
      await tester.pumpAndSettle(_frame);
      expect((await found).matchCount, 1, reason: label);
      final words = visibleWordRects(tester, label);
      for (final word in words) {
        expect(viewport.intersect(word), word, reason: label);
      }
      return words;
    }

    for (final marker in sample.markers) {
      await reveal(marker);
    }
    for (final link in links) {
      final words = await reveal(link['label'] as String);
      await checkLinkFragments(
        tester,
        words,
        taps,
        link['href'] as String,
        frame: _frame,
      );
    }
    final row = {
      'id': id,
      'reader': scroll ? 'scroll' : 'box',
      'width': width.toInt(),
      'text': scale.toInt(),
      'links': links.length,
      'taps': taps.length,
      'blocked': blocked,
      'webOverflow': browser['overflow'],
      'webTop': rounded(primary['top'] as num),
      'flutterTop': rounded(top),
      'fit': rounded(report!.fitScale),
    };
    debugPrint('READER_INBOX ${jsonEncode(row)}');
  } finally {
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const filter = String.fromEnvironment('READER_SAMPLES');
  final ids = inboxPaths.map((path) => path.split('/').last).toSet();
  if (filter.isNotEmpty) {
    final requested = filter.split(',').toSet();
    if (!ids.containsAll(requested)) {
      throw ArgumentError('Unknown sample in $filter');
    }
    ids.retainAll(requested);
  }
  for (final width in [320.0, 390.0, if (!phoneOnly) 680.0]) {
    testWidgets('inbox at $width px', (tester) async {
      final web = await mountBrowser(tester, width);
      final samples = <_Case>[];
      for (final id in ids) {
        samples.add(
          await _load(
            id,
            (html) => reference(tester, web, id, html, probe: _probe),
          ),
        );
      }
      final failures = <String>[];
      for (final sample in samples) {
        for (final scale in [1.0, if (width == 320) 2.0]) {
          for (final scroll in [false, true]) {
            try {
              await _check(tester, sample, width, scale, scroll: scroll);
            } catch (error, stack) {
              final key =
                  '${sample.id} ${width.toInt()} ${scale.toInt()}x ${scroll ? 'scroll' : 'box'}';
              failures.add(key);
              debugPrint('READER_FAILED $key $error\n$stack');
            }
          }
        }
      }
      expect(
        failures,
        isEmpty,
        reason: 'See READER_FAILED for the individual checks',
      );
    }, timeout: const Timeout(Duration(minutes: 15)));
  }
}
