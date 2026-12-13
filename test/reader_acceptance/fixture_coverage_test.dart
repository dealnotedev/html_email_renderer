import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fixtures.dart';
import '../support/hosts.dart';

class _Sample {
  const _Sample(this.path, this.markers, {this.action, this.darkTreatment});

  final String path;
  final List<String> markers;
  final ({String label, String url})? action;
  final HtmlEmailColorTreatment? darkTreatment;
}

const _samples = [
  _Sample('synthetic/responsive_columns', ['Supply plan', 'Field notes']),
  _Sample('synthetic/preheader_and_hr', ['Opening section', 'Closing section']),
  _Sample('synthetic/international_text', [
    'שלום עולם',
    'أهلاً بالعالم',
    '折り返しの位置',
    '👩‍💻',
    'e\u0301',
  ]),
  _Sample('synthetic/rtl_document', ['Station 24', '٢٠٢٦', 'ימין', 'ABC 11']),
  _Sample('synthetic/tables_layout', [
    'Delivery forecast',
    'Station',
    'Daily total',
    'North',
    'South',
  ]),
  _Sample('synthetic/tables_collapsed_borders', [
    'Stations',
    'West',
    'Eighteen',
    'Thirty',
  ]),
  _Sample(
    'synthetic/dark_author_theme',
    ['Night observations', 'Preferred author colours.'],
    action: (label: 'Read notes', url: 'https://example.test/notes'),
    darkTreatment: HtmlEmailColorTreatment.authorDark,
  ),
  _Sample(
    'synthetic/dark_light_newsletter',
    ['Community report', 'Saturday'],
    action: (label: 'View activity', url: 'https://example.org/activity'),
    // Auto mode preserves the designed newsletter's light background.
    darkTreatment: HtmlEmailColorTreatment.original,
  ),
  _Sample(
    'calibration/01_paragraphs',
    ['lazy dog', 'fixed line height', 'semibold'],
    action: (label: 'a link', url: 'https://example.com'),
  ),
  _Sample(
    'calibration/03_centered_table',
    ['Monthly update', 'product roadmap'],
    action: (label: 'Read more', url: 'https://example.com'),
  ),
  _Sample('calibration/04_two_columns', [
    'Left column',
    'Right column',
    'A centered div',
  ]),
  _Sample('calibration/05_default_fonts', [
    'Segoe UI',
    'monospace code',
    'cell four',
  ]),
];

void _checkGeometry(WidgetTester tester, String id, double width) {
  Rect bounds(String text) => textRect(tester, text);

  void columns(String left, String right, {required double breakpoint}) {
    final first = bounds(left);
    final second = bounds(right);
    if (width <= breakpoint) {
      expect(second.top, greaterThan(first.bottom));
    } else {
      expect(second.left, greaterThan(first.right));
      expect(second.top, closeTo(first.top, 1));
    }
  }

  switch (id) {
    case 'synthetic/responsive_columns':
      columns('Supply plan', 'Field notes', breakpoint: 600);
    case 'calibration/04_two_columns':
      columns('Left column', 'Right column', breakpoint: 480);
    case 'synthetic/preheader_and_hr':
      expect(
        bounds('Closing section').top,
        greaterThan(bounds('Opening section').bottom),
      );
    case 'synthetic/rtl_document':
      expect(bounds('ימין').left, greaterThan(bounds('ABC 11').right));
      // One pixel each for the section border and the default cell
      // padding, plus 12px of padding at the start of the RTL section.
      expect(bounds('ימין').right, closeTo(width - 14, .1));
    case 'synthetic/tables_layout':
      expect(bounds('North').left, greaterThan(bounds('Station').right));
      expect(bounds('South').left, greaterThan(bounds('North').right));
      expect(bounds('North').top, greaterThan(bounds('Daily total').bottom));
    case 'synthetic/tables_collapsed_borders':
      expect(bounds('Thirty').top, greaterThan(bounds('Eighteen').bottom));
      expect(bounds('West').right, lessThan(bounds('Eighteen').left));
    case 'calibration/03_centered_table':
      expect(bounds('Read more').center.dx, closeTo(width / 2, 1));
    case 'calibration/05_default_fonts':
      expect(bounds('cell four').top, greaterThan(bounds('cell one').bottom));
  }
}

void main() {
  // Opt in with --dart-define=HTML_EMAIL_RENDERER_FIXTURE_REPORT=true.
  // One fresh report per run. Keep fixture contents, URLs and errors out.
  const record = bool.fromEnvironment('HTML_EMAIL_RENDERER_FIXTURE_REPORT');
  final rows = <String>[];
  if (record) {
    tearDownAll(() {
      final file = File('build/reader-fixtures.jsonl');
      file.parent.createSync(recursive: true);
      file.writeAsStringSync('${rows.join('\n')}\n');
    });
  }
  for (final sample in _samples) {
    final id = sample.path;
    final html = readFixture('$id.html');
    for (final scroll in [false, true]) {
      final reader = scroll ? 'HtmlEmailScrollView' : 'HtmlEmailView';
      for (final width in [320.0, 360.0, 390.0, 430.0, 680.0]) {
        testWidgets('$id in $reader at ${width.toInt()} px', (tester) async {
          final controller = HtmlEmailController();
          addTearDown(controller.dispose);
          HtmlRenderReport? report;
          final taps = <String>[];
          var stage = 'render';
          var visible = 0;
          if (record) {
            addTearDown(() {
              final last = report;
              rows.add(
                jsonEncode({
                  'fixture': id,
                  'reader': reader,
                  'width': width.toInt(),
                  'stage': stage,
                  'visibleMarkers': visible,
                  'linkExpected': sample.action != null,
                  'taps': taps.length,
                  'outcome': last?.outcome.name,
                  'partial': last?.isPartial,
                  'fitScale': last?.fitScale,
                  'overflow': last?.fitOverflow.horizontal,
                  'limits': last?.limitsApplied.length,
                  'unsupported': last?.unsupportedFeatures.length,
                  'colorReason': last?.colorDecision?.reason.name,
                }),
              );
            });
          }
          final config = HtmlRenderConfig(
            overflow: HtmlOverflowStrategy.fitToWidth,
            colorMode: sample.darkTreatment == null
                ? HtmlEmailColorMode.original
                : HtmlEmailColorMode.auto,
            onRenderReport: (next) => report = next,
            links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
          );
          await tester.pumpWidget(
            htmlEmailTestHost(
              scroll
                  ? HtmlEmailScrollView(
                      html: html,
                      config: config,
                      controller: controller,
                    )
                  : HtmlEmailView(
                      html: html,
                      config: config,
                      controller: controller,
                    ),
              width: width,
              brightness: sample.darkTreatment == null
                  ? Brightness.light
                  : Brightness.dark,
              scrollable: !scroll,
            ),
          );
          await tester.pumpAndSettle();
          expect(report?.outcome, HtmlRenderOutcome.rendered);

          stage = 'layout';
          if (sample.darkTreatment case final treatment?) {
            expect(report?.colorDecision?.treatment, treatment);
            if (treatment == HtmlEmailColorTreatment.original) {
              expect(
                report?.colorDecision?.reason,
                HtmlEmailColorReason.complexMessage,
              );
            }
          }
          _checkGeometry(tester, id, width);
          final mobile = width <= 600;
          final markers = [
            ...sample.markers,
            if (id == 'synthetic/responsive_columns')
              mobile ? 'Mobile route' : 'Desktop route',
          ];
          final hidden = switch (id) {
            'synthetic/preheader_and_hr' => 'Hidden preview marker',
            'synthetic/responsive_columns' =>
              mobile ? 'Desktop route' : 'Mobile route',
            _ => null,
          };
          if (hidden != null) {
            stage = 'hiddenText';
            for (final text in markers) {
              expect(controller.layoutPlainText, contains(text));
            }
            expect(controller.layoutPlainText, isNot(contains(hidden)));
            expect((await controller.find(hidden)).matchCount, 0);
          }
          stage = 'find';
          final viewport = Rect.fromLTWH(
            0,
            0,
            width,
            tester.getSize(find.byType(Scaffold)).height,
          ).inflate(0.1);
          for (final marker in [...markers, ?sample.action?.label]) {
            final result = await controller.find(marker, caseSensitive: true);
            await tester.pumpAndSettle();
            expect(result.matchCount, 1, reason: marker);
            final words = visibleWordRects(tester, marker);
            expect(words, isNotEmpty, reason: marker);
            for (final word in words) {
              expect(viewport.intersect(word), word, reason: marker);
            }
            visible++;
          }
          if (sample.action case final action?) {
            stage = 'tap';
            await checkLinkFragments(
              tester,
              visibleWordRects(tester, action.label),
              taps,
              action.url,
            );
          }
          stage = 'report';
          expect(tester.takeException(), isNull);
          expect(report?.outcome, HtmlRenderOutcome.rendered);
          expect(report?.isPartial, isFalse);
          expect(report?.limitsApplied, isEmpty);
          expect(report?.unsupportedFeatures, isEmpty);
          stage = 'complete';
        });
      }
    }
  }
}
