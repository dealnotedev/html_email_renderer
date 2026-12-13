import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:integration_test/integration_test.dart';

import '../../../test/reader_acceptance/extended_samples.dart';
import '../../../test/support/test_images.dart' show kEncoded4By2Png;

import 'platform_reader.dart';

typedef _Sample = ({List<String> visible, String? label, String url});
const _samples = <String, _Sample>{
  'sign_in_code': (
    visible: ['084217', '10 minutes'],
    label: 'Review sign-in',
    url: 'https://account.example.test/security/new',
  ),
  'receipt': (
    visible: ['INV-3048', 'EUR 163.20', '12 June 2026'],
    label: 'Receipt PDF',
    url: 'https://billing.example.test/3048?file=pdf&lang=en',
  ),
  'appointment_rtl': (
    visible: ['موعد الزيارة', 'B-17', '13:30'],
    label: 'تأكيد الموعد',
    url: 'https://calendar.example.test/visit/17',
  ),
  'boarding_pass': (
    visible: ['FL 801', 'Gate 14', 'Seat 22A'],
    label: 'Show pass',
    url: 'https://travel.example.test/pass/801',
  ),
  'image_invitation': (
    visible: [],
    label: null,
    url: 'https://events.example.test/invitations/17',
  ),
  ...extendedSamples,
};

// Measure only after the requested document, fonts and local images are ready.
// Capture the unscrolled box, then test whether the action can be reached.
const _probe = r'''
(() => {
  const id = document.querySelector('meta[name=sample]')?.content;
  if (!id || document.readyState !== 'complete' ||
      document.fonts.status !== 'loaded' ||
      Array.from(document.images).some(i => !i.complete)) return '';
  const link = document.querySelector('a');
  const image = link.querySelector('img');
  const target = image || link;
  const range = document.createRange();
  range.selectNodeContents(link);
  const box = (image || range).getBoundingClientRect();
  const x = box.left + scrollX, y = box.top + scrollY;
  const parent = link.parentElement;
  const p = !image && parent.tagName === 'P' &&
    parent.textContent.trim() === link.textContent.trim()
      ? parent.getBoundingClientRect() : null;
  const paragraph = p ? [p.top + scrollY, p.height] : null;
  target.scrollIntoView({block:'nearest', inline:'nearest'});
  const b = target.getBoundingClientRect();
  const hit = document.elementFromPoint(b.left+b.width/2,b.top+b.height/2);
  return JSON.stringify({
    id, width: document.documentElement.clientWidth,
    height: document.documentElement.clientHeight,
    visualWidth: window.visualViewport.width,
    visualScale: window.visualViewport.scale,
    text: document.body.innerText.replace(/\s+/g,' '), href: link.href,
    hit: hit?.closest('a') === link,
    imageWidth: target.naturalWidth || 0,
    box: [x,y,box.width,box.height], paragraph
  });
})()
''';

Future<Map<String, Object>> _compare(
  WidgetTester tester,
  String id,
  _Sample sample,
  String html,
  double width,
  Map<String, dynamic> browser, {
  required bool scroll,
}) async {
  final controller = HtmlEmailController();
  final actions = <String>[];
  HtmlRenderReport? report;
  final config = HtmlRenderConfig(
    baseFontSize: 16,
    overflow: HtmlOverflowStrategy.fitToWidth,
    colorMode: HtmlEmailColorMode.original,
    selection: const HtmlSelectionConfig(enabled: false),
    imageResolver: DefaultHtmlImageResolver(
      inlineAttachments: {
        invitationCid: base64Decode(kEncoded4By2Png.split(',').last),
      },
    ),
    links: HtmlLinkCallbacks(onTap: (link) => actions.add(link.url)),
    onRenderReport: (next) => report = next,
  );
  try {
    await tester.pumpWidget(
      readerHost(
        width,
        scroll
            ? HtmlEmailScrollView(
                html: html,
                controller: controller,
                config: config,
              )
            : SingleChildScrollView(
                child: HtmlEmailView(
                  html: html,
                  controller: controller,
                  config: config,
                ),
              ),
      ),
    );
    await tester.pumpAndSettle();
    expect(report?.outcome, HtmlRenderOutcome.rendered);
    expect(report?.isPartial, isFalse);
    expect(browser['width'], closeTo(width, 1), reason: 'Reference viewport');
    expect(
      browser['height'],
      closeTo(readerHeight, 1),
      reason: 'Reference height',
    );
    expect(browser['href'], sample.url);
    expect(browser['hit'], isTrue, reason: 'Reference action is obscured');
    for (final marker in sample.visible) {
      expect(browser['text'], contains(marker));
      expect(textBounds(tester, marker).selection.isEmpty, isFalse);
    }
    final label = sample.label;
    if (label == null) {
      expect(browser['imageWidth'], 4);
      final image = find.byType(RawImage);
      for (var i = 0; i < 60; i++) {
        if (image.evaluate().isNotEmpty &&
            tester.widget<RawImage>(image).image != null) {
          break;
        }
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.widget<RawImage>(image).image?.width, 4);
    } else {
      expect(browser['text'], contains(label));
    }
    Rect action() => label == null
        ? tester.getRect(find.byType(RawImage))
        : textBounds(tester, label).selection;
    final initial = action();
    final paragraph = label == null
        ? null
        : textBounds(tester, label).paragraph;
    final scale = report!.fitScale;
    if (id == 'payment_ja') {
      // A bold total mixes a Japanese currency symbol and Latin numerals.
      // Its line-height matches the one in the regular-weight receipt rows.
      expect(
        textBounds(tester, '￥3,240').paragraph.height,
        closeTo(textBounds(tester, 'JP-503').paragraph.height, 0.5),
        reason: 'The bold total stretched the final row',
      );
    }
    final viewport = Rect.fromLTWH(0, 0, width, readerHeight).inflate(1);
    for (final marker in [...sample.visible, ?label]) {
      final found = controller.find(marker, caseSensitive: true);
      await tester.pumpAndSettle();
      expect((await found).matchCount, 1);
      final bounds = textBounds(tester, marker).selection;
      expect(viewport.intersect(bounds), bounds, reason: '$id marker');
    }
    final visible = action();
    expect(viewport.intersect(visible), visible, reason: '$id action');
    Rect? highlight;
    if (label != null) {
      final fragments = controller.currentMatchRects;
      expect(fragments, isNotEmpty, reason: '$id highlight');
      // Compare in document coordinates, undoing the search scroll.
      highlight = fragments
          .reduce((a, b) => a.expandToInclude(b))
          .shift(initial.topLeft - visible.topLeft);
      expect(highlight.left, closeTo(initial.left, 0.5), reason: id);
      expect(highlight.right, closeTo(initial.right, 0.5), reason: id);
    }
    await tester.tapAt(visible.center);
    await tester.pumpAndSettle();
    expect(actions, [browser['href']]);
    final reference = (browser['box'] as List).cast<num>();
    // The draft link is nested inside indented replies in a width-capped
    // body. At tablet widths a spurious auto margin displaced it by 40 px.
    if (id == 'project_thread') {
      expect(initial.left / scale, closeTo(reference.first, 1));
    }
    final browserParagraph = (browser['paragraph'] as List?)?.cast<num>();
    // All standalone action paragraphs use the same explicit line height.
    // Fallback glyphs may extend beyond that line box.
    if (paragraph != null && browserParagraph != null) {
      if (id == 'payment_ja') {
        expect(
          paragraph.top / scale,
          closeTo(browserParagraph.first, 1),
          reason:
              'Receipt rows displaced the action at $width (scroll: $scroll)',
        );
      }
      expect(
        highlight!.top,
        greaterThanOrEqualTo(paragraph.top - 0.5),
        reason: id,
      );
      expect(
        highlight.bottom,
        lessThanOrEqualTo(paragraph.bottom + 0.5),
        reason: id,
      );
      expect(
        paragraph.height / scale,
        closeTo(browserParagraph.last, 0.5),
        reason: '$id action paragraph at $width (scroll: $scroll)',
      );
    }
    final native = [initial.left, initial.top, initial.width, initial.height];
    return {
      'id': id,
      'reader': scroll ? 'scroll' : 'box',
      'width': width.toInt(),
      'scale': rounded(scale),
      'platformBox': reference.map(rounded).toList(),
      'flutterBox': [for (final n in native) rounded(n / scale)],
      if (highlight != null)
        'highlight': [
          for (final n in [
            highlight.left,
            highlight.top,
            highlight.width,
            highlight.height,
          ])
            rounded(n / scale),
        ],
      'delta': [
        for (var i = 0; i < 4; i++) rounded(native[i] / scale - reference[i]),
      ],
      if (paragraph != null && browserParagraph != null) ...{
        'platformParagraph': browserParagraph.map(rounded).toList(),
        'flutterParagraph': [
          rounded(paragraph.top / scale),
          rounded(paragraph.height / scale),
        ],
        'paragraphDelta': [
          rounded(paragraph.top / scale - browserParagraph.first),
          rounded(paragraph.height / scale - browserParagraph.last),
        ],
      },
    };
  } finally {
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  }
}

// At 320px the cards use their percentage width, at 680px their cap.
// Even border widths occupy whole device pixels on the 1.5x Android host.
// The final line makes the second card's bottom padding and margin measurable.
const _logicalSource = '''
<!doctype html>
<html><head><style>
  .card {
    box-sizing: border-box; inline-size: 90%; max-inline-size: 480px;
    margin-inline: auto; padding-inline: 14px 20px; padding-block: 12px 8px;
    border-left: 2px solid #526;
    border-inline-start: 8px solid #346; border-inline-end: 4px solid #943;
  }
  .delivery {
    margin-block: 18px 12px; padding-block-start: 16px;
    border-left-width: 10px;
  }
</style></head><body>
  <div class="card" dir="ltr"><div class="line">Receipt</div></div>
  <div class="card delivery" dir="rtl"><div class="line">משלוח</div></div>
  <div class="line">Total</div>
</body></html>
''';

const _logicalProbe = r'''
(() => {
  const id = document.querySelector('meta[name=sample]')?.content;
  if (!id || document.readyState !== 'complete' ||
      document.fonts.status !== 'loaded') return '';
  const boxes = {};
  for (const line of document.querySelectorAll('.line')) {
    const rect = line.getBoundingClientRect();
    boxes[line.textContent] = [rect.left, rect.top, rect.width, rect.height];
  }
  return JSON.stringify({
    id, width: document.documentElement.clientWidth,
    height: document.documentElement.clientHeight, boxes
  });
})()
''';

Future<void> _compareLogicalLayout(WidgetTester tester, double width) async {
  const id = 'logical_edges';
  final html = document(_logicalSource, id);
  final web = await mountBrowser(tester, width);
  final browser = await reference(tester, web, id, html, probe: _logicalProbe);
  expect(browser['width'], closeTo(width, 1));
  expect(browser['height'], closeTo(readerHeight, 1));
  final boxes = browser['boxes'] as Map<String, dynamic>;
  expect(boxes.keys, unorderedEquals(['Receipt', 'משלוח', 'Total']));
  for (final scroll in [false, true]) {
    final reader = scroll ? 'scroll' : 'box';
    HtmlRenderReport? report;
    final config = HtmlRenderConfig(
      baseFontSize: 16,
      overflow: HtmlOverflowStrategy.fitToWidth,
      colorMode: HtmlEmailColorMode.original,
      selection: const HtmlSelectionConfig(enabled: false),
      onRenderReport: (next) => report = next,
    );
    await tester.pumpWidget(
      readerHost(
        width,
        scroll
            ? HtmlEmailScrollView(html: html, config: config)
            : SingleChildScrollView(
                child: HtmlEmailView(html: html, config: config),
              ),
      ),
    );
    await tester.pumpAndSettle();
    expect(report?.outcome, HtmlRenderOutcome.rendered);
    expect(report?.isPartial, isFalse);
    expect(report?.fitScale, closeTo(1, .001));
    for (final entry in boxes.entries) {
      final reference = (entry.value as List).cast<num>();
      final rect = textBounds(tester, entry.key).paragraph;
      final actual = [rect.left, rect.top, rect.width, rect.height];
      const fields = ['left', 'top', 'width', 'height'];
      for (var i = 0; i < fields.length; i++) {
        expect(
          actual[i],
          closeTo(reference[i], .5),
          reason: '$id ${entry.key} ${fields[i]} at $width px ($reader)',
        );
      }
      final row = {
        'id': id,
        'reader': reader,
        'width': width.toInt(),
        'line': entry.key,
        'platformBox': reference.map(rounded).toList(),
        'flutterBox': actual.map(rounded).toList(),
        'delta': [
          for (var i = 0; i < fields.length; i++)
            rounded(actual[i] - reference[i]),
        ],
      };
      debugPrint('READER_LOGICAL ${jsonEncode(row)}');
    }
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const widths = [
    320.0,
    360.0,
    390.0,
    if (!phoneOnly) ...[430.0, 680.0],
  ];
  for (final width in widths) {
    testWidgets('platform email comparison at $width px', (tester) async {
      final web = await mountBrowser(tester, width);
      final inputs = <String, String>{};
      final references = <String, Map<String, dynamic>>{};
      for (final id in _samples.keys) {
        final source = await rootBundle.loadString('fixtures/$id.html');
        final html = inputs[id] = document(source, id);
        references[id] = await reference(tester, web, id, html, probe: _probe);
        if (id == _samples.keys.first) {
          // CSS media queries use the layout viewport. The visual viewport
          // can differ on Android at a fractional device pixel ratio.
          final metrics = references[id]!;
          final sizes = {
            'width': width.toInt(),
            'layout': metrics['width'],
            'visual': metrics['visualWidth'],
            'scale': metrics['visualScale'],
          };
          debugPrint('READER_VIEWPORT ${jsonEncode(sizes)}');
        }
      }
      for (final entry in _samples.entries) {
        final id = entry.key;
        for (final scroll in [false, true]) {
          final row = await _compare(
            tester,
            id,
            entry.value,
            inputs[id]!,
            width,
            references[id]!,
            scroll: scroll,
          );
          debugPrint('READER_PARITY ${jsonEncode(row)}');
        }
      }
    });
  }
  for (final width in [320.0, if (!phoneOnly) 680.0]) {
    testWidgets('logical CSS box geometry at $width px', (tester) async {
      await _compareLogicalLayout(tester, width);
    });
  }
}
