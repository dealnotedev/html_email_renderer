import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/dom.dart' as dom;

Widget _host(Widget view, {double width = 400}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: width, child: view),
  ),
);

Size _viewSize(WidgetTester tester) =>
    tester.getSize(find.byType(HtmlEmailView));

/// An image whose bytes arrive when [complete] is called.
class _DelayedImage extends ImageProvider<_DelayedImage> {
  final Completer<ImageInfo> _completer = Completer();

  void complete(ui.Image image) => _completer.complete(ImageInfo(image: image));

  @override
  Future<_DelayedImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _DelayedImage key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(_completer.future);
}

class _Images extends HtmlImageResolver {
  const _Images(this.image);

  final ImageProvider image;

  @override
  HtmlImageResolution resolveRequest(HtmlImageRequest request) =>
      HtmlImageResolution.image(image);
}

class _Throwing extends HtmlElementHandler {
  @override
  Set<String> get tags => const {'x-boom'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) =>
      throw StateError('handler failed');
}

void main() {
  group('delivery', () {
    testWidgets('after the first layout, with the laid-out size', (
      tester,
    ) async {
      final reports = <HtmlRenderReport>[];
      HtmlEmailColorDecision? decision;
      await tester.pumpWidget(
        _host(
          HtmlEmailView(
            html: '<p>Hello</p><p>Second paragraph</p>',
            config: HtmlRenderConfig(
              onRenderReport: reports.add,
              onColorDecision: (value) => decision = value,
            ),
          ),
        ),
      );
      final report = reports.single;
      expect(report.outcome, HtmlRenderOutcome.rendered);
      expect(report.contentSize, _viewSize(tester));
      expect(report.layoutWidth, 400);
      expect(report.fitScale, 1);
      expect(report.naturalWidth, isNull);
      expect(report.limitsApplied, isEmpty);
      expect(report.colorDecision, decision);
      expect(report.nodeCount, greaterThan(4));
      expect(report.timings.parse, greaterThan(Duration.zero));
      expect(report.timings.build, greaterThan(Duration.zero));
      expect(report.toString(), contains('rendered'));
    });

    testWidgets('an equal-config rebuild reports nothing; a new closure '
        'gets the next report without a rebuild', (tester) async {
      final first = <HtmlRenderReport>[];
      final second = <HtmlRenderReport>[];
      Widget view(String html, void Function(HtmlRenderReport) callback) =>
          _host(
            HtmlEmailView(
              html: html,
              config: HtmlRenderConfig(onRenderReport: callback),
            ),
          );
      await tester.pumpWidget(view('<p>One</p>', first.add));
      expect(first, hasLength(1));
      final builds = HtmlEmailView.debugDocumentBuildCount;
      await tester.pumpWidget(view('<p>One</p>', second.add));
      await tester.pump();
      expect(HtmlEmailView.debugDocumentBuildCount, builds);
      expect(first, hasLength(1));
      expect(second, isEmpty);
      await tester.pumpWidget(view('<p>Two</p>', second.add));
      expect(first, hasLength(1));
      expect(second, hasLength(1));
    });

    testWidgets('a rebuild at a new width reports again', (tester) async {
      final reports = <HtmlRenderReport>[];
      final config = HtmlRenderConfig(onRenderReport: reports.add);
      const html =
          '<style>@media (max-width:300px){p{font-size:20px}}</style>'
          '<p>Responsive</p>';
      await tester.pumpWidget(_host(HtmlEmailView(html: html, config: config)));
      await tester.pumpWidget(
        _host(HtmlEmailView(html: html, config: config), width: 280),
      );
      expect(reports, hasLength(2));
      expect(reports.last.layoutWidth, 280);
      expect(reports.last.contentSize, _viewSize(tester));
    });

    testWidgets('an image that decodes reports the new height', (tester) async {
      final image = _DelayedImage();
      final reports = <HtmlRenderReport>[];
      await tester.pumpWidget(
        _host(
          HtmlEmailView(
            html: '<p>Top</p><img src="cid:photo">',
            config: HtmlRenderConfig(
              imageResolver: _Images(image),
              onRenderReport: reports.add,
              selection: HtmlSelectionConfig(enabled: false),
            ),
          ),
        ),
      );
      expect(reports, hasLength(1));
      final before = reports.single.contentSize!.height;
      final bitmap = await tester.runAsync(
        () => createTestImage(width: 200, height: 100),
      );
      image.complete(bitmap!);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
      await tester.pump();
      expect(reports, hasLength(2));
      // Chrome: the inline 200x100 image grows its line box from the strut
      // (about one line of text) to 100 px plus the baseline's descent.
      final grown = reports.last.contentSize!.height - before;
      expect(grown, greaterThan(80));
      expect(grown, lessThanOrEqualTo(100));
      expect(reports.last.timings, reports.first.timings);
      expect(reports.last.contentSize, _viewSize(tester));
    });

    testWidgets('not after the view is disposed', (tester) async {
      final reports = <HtmlRenderReport>[];
      await tester.pumpWidget(
        _host(
          HtmlEmailView(
            html: '<p>Hello</p>',
            config: HtmlRenderConfig(onRenderReport: reports.add),
          ),
        ),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(reports, hasLength(1));
    });

    testWidgets('a throwing callback reaches onError', (tester) async {
      final errors = <Object>[];
      await tester.pumpWidget(
        _host(
          HtmlEmailView(
            html: '<p>Hello</p>',
            config: HtmlRenderConfig(
              onRenderReport: (_) => throw StateError('host failed'),
              onError: (error, _) => errors.add(error),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isA<StateError>());
      expect(errors, [isA<StateError>()]);
    });
  });

  group('size and scale', () {
    const wide =
        '<table width="800" style="width:800px"><tr><td>Wide</td></tr>'
        '</table>';

    testWidgets('fit to width reports its scale and natural width', (
      tester,
    ) async {
      final reports = <HtmlRenderReport>[];
      await tester.pumpWidget(
        _host(
          HtmlEmailView(
            html: wide,
            config: HtmlRenderConfig(
              overflow: HtmlOverflowStrategy.fitToWidth,
              onRenderReport: reports.add,
            ),
          ),
        ),
      );
      final report = reports.single;
      // A mobile client lays the 800 px table out and scales it to 400 px.
      expect(report.naturalWidth, 800);
      expect(report.fitScale, closeTo(0.5, 0.001));
      expect(report.contentSize, _viewSize(tester));
      expect(report.contentSize!.width, 400);
    });

    testWidgets('horizontal scroll reports the natural width at scale 1', (
      tester,
    ) async {
      final reports = <HtmlRenderReport>[];
      await tester.pumpWidget(
        _host(
          HtmlEmailView(
            html: wide,
            config: HtmlRenderConfig(
              overflow: HtmlOverflowStrategy.horizontalScroll,
              onRenderReport: reports.add,
            ),
          ),
        ),
      );
      expect(reports.single.naturalWidth, 800);
      expect(reports.single.fitScale, 1);
    });

    testWidgets('content that does not fit is listed', (tester) async {
      final line = List.generate(40, (i) => 'word$i').join(' ');
      final html =
          '<table width="100%"><tr>${'<td>amount</td>' * 12}</tr></table>'
          '<p>Text that wraps as usual.</p><pre>$line</pre>'
          '<div style="width:600px;text-align:right">PAYNOW</div>'
          '<div style="width:600px;height:4px"></div>';
      final reports = <HtmlRenderReport>[];
      Future<List<HtmlWideContent>> wideUnder(
        HtmlOverflowStrategy overflow, {
        String? message,
      }) async {
        reports.clear();
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          _host(
            SingleChildScrollView(
              child: HtmlEmailView(
                html: message ?? html,
                config: HtmlRenderConfig(
                  overflow: overflow,
                  onRenderReport: reports.add,
                ),
              ),
            ),
          ),
        );
        return reports.single.wideContent;
      }

      final adaptive = await wideUnder(HtmlOverflowStrategy.adaptive);
      expect(
        [for (final content in adaptive) content.kind],
        [
          HtmlWideContentKind.table,
          HtmlWideContentKind.preformatted,
          HtmlWideContentKind.block,
        ],
      );
      // 12 words of 6 characters, 14px each.
      expect(adaptive.first.naturalWidth, greaterThanOrEqualTo(12 * 6 * 14));
      for (final content in adaptive) {
        expect(content.availableWidth, 400);
        expect(content.naturalWidth, greaterThan(400));
      }
      expect(adaptive.last.naturalWidth, 600);
      expect(reports.single.naturalWidth, isNull);
      expect(reports.single.toString(), contains('wide: [HtmlWideContent('));
      // The same content is out of reach under clip.
      expect(await wideUnder(HtmlOverflowStrategy.clip), adaptive);
      // The strategies that treat the message as a whole have no list.
      expect(await wideUnder(HtmlOverflowStrategy.fitToWidth), isEmpty);
      expect(await wideUnder(HtmlOverflowStrategy.horizontalScroll), isEmpty);
      // A layout table that reflows fits.
      for (final overflow in [
        HtmlOverflowStrategy.adaptive,
        HtmlOverflowStrategy.clip,
      ]) {
        expect(
          await wideUnder(
            overflow,
            message:
                '<table width="600"><tr><td>Some words</td><td>and more</td>'
                '</tr></table><p>Fits</p>',
          ),
          isEmpty,
          reason: overflow.name,
        );
      }
    });

    testWidgets('a row of flex items or a grid that is cut off is listed', (
      tester,
    ) async {
      Future<List<HtmlWideContent>> wideUnder(
        HtmlOverflowStrategy overflow,
        String html,
      ) async {
        final reports = <HtmlRenderReport>[];
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          _host(
            HtmlEmailView(
              html: html,
              config: HtmlRenderConfig(
                overflow: overflow,
                onRenderReport: reports.add,
              ),
            ),
          ),
        );
        return reports.single.wideContent;
      }

      const wide = [
        HtmlWideContent(
          kind: HtmlWideContentKind.block,
          naturalWidth: 600,
          availableWidth: 400,
        ),
      ];
      const item = 'style="flex:none;width:300px"';
      for (final overflow in [
        HtmlOverflowStrategy.adaptive,
        HtmlOverflowStrategy.clip,
      ]) {
        expect(
          await wideUnder(
            overflow,
            '<div style="display:flex"><div $item>a</div><div $item>b</div>'
            '</div>',
          ),
          wide,
          reason: 'flex, ${overflow.name}',
        );
        expect(
          await wideUnder(
            overflow,
            '<div style="display:grid;grid-template-columns:300px 300px">'
            '<div>a</div><div>b</div></div>',
          ),
          wide,
          reason: 'grid, ${overflow.name}',
        );
      }
      // What is out of view is an empty item.
      expect(
        await wideUnder(
          HtmlOverflowStrategy.clip,
          '<div style="display:flex"><div style="flex:none;width:400px">a'
          '</div><div $item></div></div>',
        ),
        isEmpty,
      );
    });

    testWidgets('scrollable blocks are listed by what they are', (
      tester,
    ) async {
      final reports = <HtmlRenderReport>[];
      await tester.pumpWidget(
        _host(
          SingleChildScrollView(
            child: HtmlEmailView(
              html:
                  '<table><tr>${'<td>amount</td>' * 12}</tr></table>'
                  '<pre>${'word ' * 40}</pre>'
                  '<div style="width:600px">wide</div>',
              config: HtmlRenderConfig(
                overflow: HtmlOverflowStrategy.scrollableBlocks,
                onRenderReport: reports.add,
              ),
            ),
          ),
        ),
      );
      expect(
        [for (final content in reports.single.wideContent) content.kind],
        [
          HtmlWideContentKind.table,
          HtmlWideContentKind.preformatted,
          HtmlWideContentKind.block,
        ],
      );
    });

    testWidgets('a table that breaks its words under clip is listed', (
      tester,
    ) async {
      final reports = <HtmlRenderReport>[];
      await tester.pumpWidget(
        _host(
          HtmlEmailView(
            html:
                '<table width="900"><tr>${'<td>amount</td>' * 12}</tr></table>',
            config: HtmlRenderConfig(
              overflow: HtmlOverflowStrategy.clip,
              onRenderReport: reports.add,
            ),
          ),
        ),
      );
      final content = reports.single.wideContent.single;
      expect(content.kind, HtmlWideContentKind.table);
      expect(content.availableWidth, 400);
      expect(content.naturalWidth, greaterThanOrEqualTo(12 * 6 * 14));
    });

    testWidgets('the list of wide content is bounded', (tester) async {
      final reports = <HtmlRenderReport>[];
      await tester.pumpWidget(
        _host(
          SingleChildScrollView(
            child: HtmlEmailView(
              html: '<div style="width:600px">wide</div>' * 30,
              config: HtmlRenderConfig(onRenderReport: reports.add),
            ),
          ),
        ),
      );
      expect(
        reports.single.wideContent,
        hasLength(HtmlRenderReport.maxWideContent),
      );
    });

    testWidgets('a sliver lists the wide content of the chunks it laid out', (
      tester,
    ) async {
      final reports = <HtmlRenderReport>[];
      await tester.pumpWidget(
        _host(
          HtmlEmailScrollView(
            html:
                '<p>first</p>${'<p>text</p>' * 200}'
                '<div style="width:600px">wide</div><p>last</p>',
            config: HtmlRenderConfig(onRenderReport: reports.add),
          ),
        ),
      );
      await tester.pump();
      expect(reports.last.chunkCount, greaterThan(100));
      expect(reports.last.wideContent, isEmpty);
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(reports.last.wideContent, const [
        HtmlWideContent(
          kind: HtmlWideContentKind.block,
          naturalWidth: 600,
          availableWidth: 400,
        ),
      ]);
      // It stays listed after the chunk scrolled away.
      position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(reports.last.wideContent, hasLength(1));
    });

    testWidgets('an unbounded width reports the fallback width', (
      tester,
    ) async {
      final reports = <HtmlRenderReport>[];
      await tester.pumpWidget(
        MaterialApp(
          home: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: HtmlEmailView(
              html: '<p>Hello</p>',
              config: HtmlRenderConfig(onRenderReport: reports.add),
            ),
          ),
        ),
      );
      // The 800 px test screen caps the fallback at 600 px.
      expect(reports.single.layoutWidth, 600);
    });
  });

  group('limits applied', () {
    Future<HtmlRenderReport> report(
      WidgetTester tester,
      String html,
      HtmlRenderConfig config,
    ) async {
      final reports = <HtmlRenderReport>[];
      await tester.pumpWidget(
        _host(
          HtmlEmailView(
            html: html,
            config: config.copyWith(onRenderReport: reports.add),
          ),
        ),
      );
      return reports.single;
    }

    testWidgets('DOM depth', (tester) async {
      final result = await report(
        tester,
        '${'<div>' * 20}deep${'</div>' * 20}',
        const HtmlRenderConfig(maxDomDepth: 8),
      );
      expect(result.limitsApplied, {HtmlContentLimit.domDepth});
    });

    testWidgets('box nesting', (tester) async {
      final result = await report(
        tester,
        '<div style="border:1px solid #000;padding:4px">'
        '<div style="border:1px solid #000;padding:4px">x</div></div>',
        const HtmlRenderConfig(maxBoxNesting: 1),
      );
      expect(result.limitsApplied, {HtmlContentLimit.boxNesting});
    });

    testWidgets('layout nesting', (tester) async {
      final result = await report(
        tester,
        '<table><tr><td><table><tr><td>inner</td></tr></table></td></tr>'
        '</table>',
        const HtmlRenderConfig(maxLayoutNesting: 1),
      );
      expect(result.limitsApplied, {HtmlContentLimit.layoutNesting});
    });

    testWidgets('selector budget', (tester) async {
      final errors = <Object>[];
      final result = await report(
        tester,
        '<style>p { color: #ff0000 } .a .b { font-weight: bold }</style>'
        '<p>Readable text</p><p>More</p>',
        HtmlRenderConfig(
          maxCssMatchVisits: 1,
          onError: (error, _) => errors.add(error),
        ),
      );
      expect(result.limitsApplied, {HtmlContentLimit.selectorBudget});
      expect(result.limitException?.limit, HtmlContentLimit.selectorBudget);
      expect(errors, isNotEmpty);
    });

    testWidgets('none for a plain message', (tester) async {
      final result = await report(
        tester,
        '<p>Plain</p>',
        const HtmlRenderConfig(),
      );
      expect(result.limitsApplied, isEmpty);
      expect(result.limitException, isNull);
    });
  });

  group('outcomes', () {
    testWidgets('a rejection gives a report, onError and the builder', (
      tester,
    ) async {
      final reports = <HtmlRenderReport>[];
      final errors = <Object>[];
      await tester.pumpWidget(
        _host(
          HtmlEmailView(
            html: '<p>${'x' * 200}</p>',
            config: HtmlRenderConfig(
              maxHtmlCharacters: 50,
              onRenderReport: reports.add,
              onError: (error, _) => errors.add(error),
              contentLimitBuilder: (context, exception) =>
                  Text('Too big: ${exception.limit.name}'),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Too big: htmlCharacters'), findsOneWidget);
      expect(errors, [isA<HtmlContentLimitException>()]);
      final report = reports.single;
      expect(report.outcome, HtmlRenderOutcome.rejected);
      expect(report.limitException?.limit, HtmlContentLimit.htmlCharacters);
      expect(report.contentSize, isNull);
      expect(report.colorDecision, isNull);
      // A parent rebuild does not report the same rejection again.
      await tester.pump();
      expect(reports, hasLength(1));
    });

    testWidgets('a failure gives a report and the error builder', (
      tester,
    ) async {
      final reports = <HtmlRenderReport>[];
      await tester.pumpWidget(
        _host(
          HtmlEmailView(
            html: '<p>Hello</p><x-boom></x-boom>',
            config: HtmlRenderConfig(
              handlers: [_Throwing()],
              onRenderReport: reports.add,
              errorBuilder: (context, error, plainText) =>
                  Text('Failed: $plainText'),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isA<StateError>());
      expect(find.text('Failed: Hello'), findsOneWidget);
      final report = reports.single;
      expect(report.outcome, HtmlRenderOutcome.failed);
      expect(report.error, isA<StateError>());
      expect(report.contentSize, isNull);
    });
  });

  testWidgets('a prepared document reports zero parse time', (tester) async {
    final reports = <HtmlRenderReport>[];
    await tester.pumpWidget(
      _host(
        HtmlEmailView.document(
          document: HtmlEmailParser().parse('<p>Prepared</p>'),
          config: HtmlRenderConfig(onRenderReport: reports.add),
        ),
      ),
    );
    expect(reports.single.timings.parse, Duration.zero);
    expect(reports.single.outcome, HtmlRenderOutcome.rendered);
  });

  testWidgets('without a callback nothing changes', (tester) async {
    const html = '<p>Same</p><p>Message</p>';
    await tester.pumpWidget(_host(const HtmlEmailView(html: html)));
    final size = _viewSize(tester);
    final builds = HtmlEmailView.debugDocumentBuildCount;
    await tester.pumpWidget(_host(const HtmlEmailView(html: html)));
    expect(HtmlEmailView.debugDocumentBuildCount, builds);
    // Adding a callback is a configuration change: one new build, same
    // layout.
    final reports = <HtmlRenderReport>[];
    await tester.pumpWidget(
      _host(
        HtmlEmailView(
          html: html,
          config: HtmlRenderConfig(onRenderReport: reports.add),
        ),
      ),
    );
    expect(HtmlEmailView.debugDocumentBuildCount, builds + 1);
    expect(_viewSize(tester), size);
    expect(reports.single.contentSize, size);
  });

  test('reports compare by value', () {
    const a = HtmlRenderReport(
      outcome: HtmlRenderOutcome.rendered,
      contentSize: Size(10, 20),
      limitsApplied: {HtmlContentLimit.boxNesting},
    );
    const b = HtmlRenderReport(
      outcome: HtmlRenderOutcome.rendered,
      contentSize: Size(10, 20),
      limitsApplied: {HtmlContentLimit.boxNesting},
    );
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(
      a,
      isNot(
        const HtmlRenderReport(
          outcome: HtmlRenderOutcome.rendered,
          contentSize: Size(10, 21),
        ),
      ),
    );
    HtmlRenderReport wide(double width) => HtmlRenderReport(
      outcome: HtmlRenderOutcome.rendered,
      wideContent: [
        HtmlWideContent(
          kind: HtmlWideContentKind.table,
          naturalWidth: width,
          availableWidth: 300,
        ),
      ],
    );
    expect(wide(500), wide(500));
    expect(wide(500).hashCode, wide(500).hashCode);
    expect(wide(500), isNot(wide(501)));
    expect(
      const HtmlRenderTimings(build: Duration(milliseconds: 1)),
      const HtmlRenderTimings(build: Duration(milliseconds: 1)),
    );
  });
}
