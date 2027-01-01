import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:html_email_renderer/src/images/image_size_memory.dart';
import 'package:html_email_renderer/src/preparation/preparation_worker.dart'
    show PreparationScheduler;
import 'package:material_ui/material_ui.dart';

import 'support/fake_images.dart';

const _viewport = Size(400, 800);

/// Holds the images of `https://example.test/late/` back until completed.
final _late = <String, Completer<void>>{};

/// Serves the images of `https://example.test/`, once they may load.
class _PhotoResolver extends DefaultHtmlImageResolver {
  const _PhotoResolver({super.remoteImages});

  @override
  HtmlImageResolution resolveRequest(HtmlImageRequest request) {
    if (!request.src.startsWith('https://example.test/')) {
      return super.resolveRequest(request);
    }
    return effectiveRemoteImages.mode == HtmlRemoteImageMode.block
        ? const HtmlImageResolution.blocked()
        : HtmlImageResolution.image(
            CountingImageProvider(
              request.src,
              gate: request.src.contains('/late/')
                  ? _late.putIfAbsent(request.src, Completer<void>.new)
                  : null,
            ),
          );
  }
}

const _allowed = _PhotoResolver(remoteImages: HtmlRemoteImagePolicy.allowAll);

/// Words that make paragraphs of one to several lines.
String _words(int index) => 'word ' * (3 + index * 7 % 40);

String _prose(int count, {String tag = 'Paragraph'}) =>
    [for (var i = 0; i < count; i++) '<p>$tag $i ${_words(i)}</p>'].join();

String _tables(int count, {String tag = 'Paragraph'}) => [
  for (var i = 0; i < count; i++)
    '<table width="100%" cellpadding="8"><tr>'
        '<td>$tag $i ${_words(i)}</td></tr></table>',
].join();

String _oneTable(int count, {String tag = 'Paragraph'}) =>
    '<table width="100%" cellpadding="4">${[for (var i = 0; i < count; i++) '<tr><td>$tag $i ${_words(i)}</td></tr>'].join()}</table>';

/// A newsletter: a photo after every second paragraph, with declared sizes
/// or (as many senders do) only a width.
String _photos(int count, {String tag = 'Paragraph', bool declared = true}) => [
  for (var i = 0; i < count; i++) ...[
    '<p>$tag $i ${_words(i)}</p>',
    if (i.isOdd)
      '<p><img src="https://example.test/$tag-$i.png" width="300"'
          '${declared ? ' height="200"' : ''} alt=""></p>',
  ],
].join();

final _shapes = <String, String Function(int count, {String tag})>{
  'prose': _prose,
  'sibling tables': _tables,
  'one table': _oneTable,
  'photos': _photos,
  'photos without a height': (count, {tag = 'Paragraph'}) =>
      _photos(count, tag: tag, declared: false),
};

typedef _Reading = ({int id, double y});

/// The first paragraph of [tag] with a visible part, and its top in the
/// viewport; null when none is on screen.
_Reading? _reading(WidgetTester tester, {String tag = 'Paragraph'}) {
  final pattern = RegExp('$tag (\\d+)');
  final view = tester.getRect(find.byType(CustomScrollView));
  _Reading? first;
  for (final box in tester.renderObjectList<RenderParagraph>(
    find.textContaining(tag, findRichText: true),
  )) {
    final y = box.localToGlobal(Offset.zero).dy - view.top;
    if (y + box.size.height <= 1 || y >= view.height) continue;
    final match = pattern.firstMatch(box.text.toPlainText());
    if (match == null || first != null && first.y <= y) continue;
    first = (id: int.parse(match.group(1)!), y: y);
  }
  return first;
}

void _setView(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = _viewport;
  addTearDown(tester.view.reset);
}

Widget _app(
  Widget child, {
  Brightness brightness = Brightness.light,
  double textScale = 1,
  PageStorageBucket? bucket,
}) => MaterialApp(
  theme: ThemeData(brightness: brightness),
  home: MediaQuery(
    data: MediaQueryData(
      size: _viewport,
      platformBrightness: brightness,
      textScaler: TextScaler.linear(textScale),
    ),
    child: Material(
      child: bucket == null ? child : PageStorage(bucket: bucket, child: child),
    ),
  ),
);

/// Scrolls down in the steps of a drag, one frame each, to [offset].
Future<void> _scrollTo(
  WidgetTester tester,
  ScrollController controller,
  double offset, {
  double step = 400,
}) async {
  for (
    var frame = 0;
    frame < 500 &&
        controller.offset < offset - 0.5 &&
        controller.offset < controller.position.maxScrollExtent - 0.5;
    frame++
  ) {
    controller.jumpTo(
      (controller.offset + step).clamp(
        0,
        offset.clamp(0, controller.position.maxScrollExtent),
      ),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// Scrolls on in small steps until paragraph [id] of [tag] is the first on
/// screen.
Future<_Reading> _scrollToParagraph(
  WidgetTester tester,
  ScrollController controller,
  int id, {
  String tag = 'Paragraph',
}) async {
  for (var step = 0; step < 1500; step++) {
    final reading = _reading(tester, tag: tag);
    if (reading?.id == id) return reading!;
    controller.jumpTo(controller.offset + (reading == null ? 300 : 40));
    await tester.pump();
  }
  throw TestFailure('$tag $id was never the first paragraph on screen');
}

/// Pumps the frames of a change, expecting a paragraph on screen and no
/// overscroll in each, and settles.
Future<void> _settleWithoutBlank(
  WidgetTester tester,
  ScrollController controller, {
  String tag = 'Paragraph',
  String reason = '',
}) async {
  for (var frame = 0; frame < 20; frame++) {
    expect(
      _reading(tester, tag: tag),
      isNotNull,
      reason: '$reason frame $frame: blank at ${controller.offset}',
    );
    final position = controller.position;
    expect(
      controller.offset,
      inInclusiveRange(
        position.minScrollExtent - 0.5,
        position.maxScrollExtent + 0.5,
      ),
      reason: '$reason frame $frame',
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pumpAndSettle();
}

/// Waits for the background preparation of the shown message.
Future<void> _waitForPreparation(WidgetTester tester) async {
  final scheduler = PreparationScheduler.instance;
  for (var i = 0; i < 500; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
    if (scheduler.debugActiveJobs == 0 && scheduler.debugQueuedJobs == 0) {
      await tester.pump();
      return;
    }
  }
}

void main() {
  setUpAll(FakeImages.init);
  setUp(() {
    CountingImageProvider.reset();
    HtmlImageSizeMemory.instance.clear();
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  group('the reader stays at their paragraph', () {
    for (final MapEntry(key: shape, value: build) in _shapes.entries) {
      for (final (size, count, offsets) in const [
        ('small', 40, [300.0, 900.0]),
        ('large', 300, [2900.0, 7000.0]),
      ]) {
        testWidgets('memory pressure and a theme change: $size $shape', (
          tester,
        ) async {
          _setView(tester);
          for (final offset in offsets) {
            final controller = ScrollController();
            addTearDown(controller.dispose);
            Widget app(Brightness brightness) => _app(
              brightness: brightness,
              HtmlEmailScrollView(
                key: ValueKey(offset),
                html: build(count),
                scrollController: controller,
                config: const HtmlRenderConfig(imageResolver: _allowed),
              ),
            );
            await tester.pumpWidget(app(Brightness.light));
            await tester.pumpAndSettle();
            await _scrollTo(tester, controller, offset);
            final before = _reading(tester)!;

            tester.binding.handleMemoryPressure();
            await tester.pumpAndSettle();
            var after = _reading(tester)!;
            expect(after.id, before.id, reason: 'pressure at $offset');
            expect(after.y, closeTo(before.y, 1), reason: 'pressure $offset');

            await tester.pumpWidget(app(Brightness.dark));
            await tester.pumpAndSettle();
            after = _reading(tester)!;
            expect(after.id, before.id, reason: 'theme at $offset');
            expect(after.y, closeTo(before.y, 1), reason: 'theme at $offset');
          }
        });

        testWidgets('a text style, text scale and gutter change: $size '
            '$shape', (tester) async {
          _setView(tester);
          for (final offset in offsets) {
            final controller = ScrollController();
            addTearDown(controller.dispose);
            Future<void> show(
              HtmlRenderConfig config, {
              double textScale = 1,
            }) => tester.pumpWidget(
              _app(
                textScale: textScale,
                HtmlEmailScrollView(
                  key: ValueKey(offset),
                  html: build(count),
                  scrollController: controller,
                  config: config,
                ),
              ),
            );
            const plain = HtmlRenderConfig(imageResolver: _allowed);
            await show(plain);
            await tester.pumpAndSettle();
            await _scrollTo(tester, controller, offset);
            for (final (name, config, scale) in [
              ('font size', plain.copyWith(baseFontSize: 18), 1.0),
              ('back', plain, 1.0),
              ('text scale', plain, 1.3),
              ('back', plain, 1.0),
              ('gutters', plain.copyWith(fallbackHorizontalPadding: 16), 1.0),
              ('overflow', plain.copyWith(maxDomDepth: 40), 1.0),
            ]) {
              final before = _reading(tester)!;
              await show(config, textScale: scale);
              await _settleWithoutBlank(
                tester,
                controller,
                reason: '$name at $offset',
              );
              expect(
                _reading(tester)!.id,
                before.id,
                reason: '$name at $offset',
              );
            }
          }
        });
      }
    }

    testWidgets('memory pressure with blocked images', (tester) async {
      _setView(tester);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _app(
          HtmlEmailScrollView(
            scrollController: controller,
            html: [
              for (var i = 0; i < 120; i++) ...[
                '<p>Paragraph $i ${_words(i)}</p>',
                if (i % 6 == 0)
                  '<img src="https://example.test/$i.png" width="300" '
                      'height="200">',
              ],
            ].join(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _scrollTo(tester, controller, 2900);
      final before = _reading(tester)!;
      for (var i = 0; i < 3; i++) {
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'flutter/system',
          const JSONMessageCodec().encodeMessage(const {
            'type': 'memoryPressure',
          }),
          (_) {},
        );
        await tester.pumpAndSettle();
        final after = _reading(tester)!;
        expect(after.id, before.id);
        expect(after.y, closeTo(before.y, 1));
      }
    });

    for (final (name, placeholder, mode) in const [
      ('hidden', HtmlBlockedImagePlaceholder.hidden, HtmlEmailColorMode.auto),
      (
        'hidden, dark',
        HtmlBlockedImagePlaceholder.hidden,
        HtmlEmailColorMode.dark,
      ),
      (
        'default',
        HtmlBlockedImagePlaceholder.declaredBox,
        HtmlEmailColorMode.auto,
      ),
      (
        'default, dark',
        HtmlBlockedImagePlaceholder.declaredBox,
        HtmlEmailColorMode.dark,
      ),
    ]) {
      testWidgets('image consent with $name placeholders', (tester) async {
        _setView(tester);
        for (final declared in const [true, false]) {
          for (final (count, offset) in const [(40, 700.0), (300, 7200.0)]) {
            final scroll = ScrollController();
            final controller = HtmlEmailController();
            addTearDown(scroll.dispose);
            addTearDown(controller.dispose);
            await tester.pumpWidget(
              _app(
                HtmlEmailScrollView(
                  key: ValueKey((declared, count)),
                  html:
                      '<div style="background:#fff '
                      'url(https://example.test/frame.png)">'
                      '${_photos(count, declared: declared)}</div>',
                  scrollController: scroll,
                  controller: controller,
                  config: HtmlRenderConfig(
                    imageResolver: const _PhotoResolver(),
                    blockedImagePlaceholder: placeholder,
                    colorMode: mode,
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            await _scrollTo(tester, scroll, offset);
            final before = _reading(tester)!;
            expect(controller.loadRemoteImages(), isTrue);
            await _settleWithoutBlank(tester, scroll);
            final after = _reading(tester)!;
            expect(after.id, before.id, reason: '$declared $count');
            expect(after.y, closeTo(before.y, 1), reason: '$declared $count');
          }
        }
      });
    }

    testWidgets('quote expansion above and below the reader', (tester) async {
      _setView(tester);
      for (final count in const [30, 200]) {
        final scroll = ScrollController();
        final controller = HtmlEmailController();
        addTearDown(scroll.dispose);
        addTearDown(controller.dispose);
        String quote(int index) =>
            '<div class="gmail_quote"><div class="gmail_attr">On Monday, '
            'Pat $index wrote:</div><blockquote>${_prose(12, tag: 'Quoted')}'
            '</blockquote></div>';
        await tester.pumpWidget(
          _app(
            HtmlEmailScrollView(
              key: ValueKey(count),
              html:
                  '${_prose(12, tag: 'Before')}${quote(0)}'
                  '${_prose(count)}${quote(1)}${_prose(4, tag: 'After')}',
              scrollController: scroll,
              controller: controller,
              config: const HtmlRenderConfig(
                quotedText: HtmlQuotedTextConfig(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // The first quote is just above the viewport.
        final before = await _scrollToParagraph(tester, scroll, 2);
        for (final expand in const [true, false, true]) {
          if (expand) {
            controller.quotedText.expandAll();
          } else {
            controller.quotedText.collapseAll();
          }
          await tester.pumpAndSettle();
          final after = _reading(tester)!;
          expect(after.id, before.id, reason: 'expand $expand, $count');
          expect(after.y, closeTo(before.y, 1), reason: '$expand, $count');
        }
      }
    });

    testWidgets('a section above shown in the dark only', (tester) async {
      _setView(tester);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Widget app(Brightness brightness) => _app(
        brightness: brightness,
        HtmlEmailScrollView(
          html:
              '<style>.dark { display: none }</style>'
              '<style>@media (prefers-color-scheme: dark) {'
              ' .light { display: none } .dark { display: block } }</style>'
              '${_prose(30, tag: 'Light').replaceAll('<p>', '<p class="light">')}'
              '${_prose(9, tag: 'Dark').replaceAll('<p>', '<p class="dark">')}'
              '${_prose(200)}',
          scrollController: controller,
        ),
      );
      await tester.pumpWidget(app(Brightness.light));
      final before = await _scrollToParagraph(tester, controller, 40);
      for (final brightness in [Brightness.dark, Brightness.light]) {
        await tester.pumpWidget(app(brightness));
        await tester.pumpAndSettle();
        final after = _reading(tester)!;
        expect(after.id, before.id, reason: '$brightness');
        expect(after.y, closeTo(before.y, 1), reason: '$brightness');
      }
    });

    testWidgets('another width', (tester) async {
      _setView(tester);
      for (final shape in ['prose', 'one table', 'photos']) {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final view = HtmlEmailScrollView(
          html: _shapes[shape]!(150),
          scrollController: controller,
        );
        Widget app(Size size) => _app(
          Align(
            key: ValueKey(shape),
            alignment: Alignment.topLeft,
            child: SizedBox.fromSize(size: size, child: view),
          ),
        );
        await tester.pumpWidget(app(_viewport));
        await _scrollTo(tester, controller, 4000);
        final before = _reading(tester)!;
        await tester.pumpWidget(app(const Size(330, 600)));
        await tester.pumpAndSettle();
        expect(_reading(tester)!.id, before.id, reason: shape);
        await tester.pumpWidget(app(_viewport));
        await tester.pumpAndSettle();
        expect(_reading(tester)!.id, before.id, reason: shape);
        expect(_reading(tester)!.y, closeTo(before.y, 1), reason: shape);
      }
    });

    testWidgets('another width, with texts that are there many times', (
      tester,
    ) async {
      _setView(tester);
      // One piece on a phone, in chunks when its wrapper fits.
      final html =
          '<div style="display:none">${_words(40)}</div>'
          '<div style="width:600px;margin:0 auto">${[for (var i = 0; i < 80; i++) '<h3>Paragraph $i</h3><p>Teaser $i ${_words(i)}</p>'
                '<p>\$19.99</p><p>Read more</p>'].join()}</div>';
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _app(HtmlEmailScrollView(html: html, scrollController: controller)),
      );
      String text(RenderParagraph box) => box.text.toPlainText();
      double top(RenderParagraph box) => box.localToGlobal(Offset.zero).dy;
      double bottom(RenderParagraph box) =>
          box.localToGlobal(box.size.bottomLeft(Offset.zero)).dy;
      for (final offset in const [1374.0, 2685.0, 4433.0, 7055.0]) {
        await _scrollTo(tester, controller, offset);
        // Starts at a text that tells nothing.
        final repeated = tester
            .renderObjectList<RenderParagraph>(
              find.textContaining(
                RegExp(r'^(\$19.99|Read more)$'),
                findRichText: true,
              ),
            )
            .firstWhere((box) => top(box) > 0);
        controller.jumpTo(controller.offset + top(repeated) - 5);
        await tester.pumpAndSettle();
        List<String> onScreen() => [
          for (final box in tester.renderObjectList<RenderParagraph>(
            find.byType(RichText),
          ))
            if (bottom(box) > 1 && top(box) < 200) text(box),
        ];
        final before = onScreen();
        expect(before.join(), contains('Paragraph'));
        for (final width in const [700.0, 400.0]) {
          tester.view.physicalSize = Size(width, 800);
          await tester.pumpAndSettle();
          expect(
            onScreen().take(3),
            before.take(3),
            reason: '$offset at $width',
          );
        }
      }
    });

    testWidgets('a text size change beside a higher table cell', (
      tester,
    ) async {
      _setView(tester);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Widget app(double fontSize) => _app(
        HtmlEmailScrollView(
          html:
              '<table width="100%">${[for (var i = 0; i < 60; i++) //
              '<tr><td>Paragraph $i</td><td>${'tall $i ' * 40}</td></tr>'].join()}</table>',
          scrollController: controller,
          config: HtmlRenderConfig(baseFontSize: fontSize),
        ),
      );
      await tester.pumpWidget(app(14));
      await tester.pumpAndSettle();
      // The row starts just above the viewport, its first cell's text (in the
      // middle of the row) is on screen.
      await _scrollToParagraph(tester, controller, 20);
      final beside = find.textContaining('tall 20 ', findRichText: true);
      controller.jumpTo(controller.offset + tester.getTopLeft(beside).dy + 20);
      await tester.pumpAndSettle();
      final before = _reading(tester)!;
      expect(before.id, 20);
      expect(before.y, greaterThan(20));
      for (final fontSize in const [18.0, 14.0]) {
        await tester.pumpWidget(app(fontSize));
        await _settleWithoutBlank(tester, controller);
        final after = _reading(tester)!;
        expect(after.id, before.id, reason: '$fontSize px');
        expect(after.y, closeTo(before.y, 1), reason: '$fontSize px');
      }
    });

    testWidgets('near the end, with images on their way', (tester) async {
      _setView(tester);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _app(
          HtmlEmailScrollView(
            html:
                '${_prose(40)}<p><img src="https://example.test/late/a.png" '
                'width="300" alt=""></p>',
            scrollController: controller,
            config: const HtmlRenderConfig(imageResolver: _allowed),
          ),
        ),
      );
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pumpAndSettle();
      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pumpAndSettle();
      final before = _reading(tester)!;
      // The message is shorter now: room is left below it for the image.
      tester.view.physicalSize = const Size(700, 800);
      await tester.pumpAndSettle();
      var last = _reading(tester)!;
      expect(last.id, before.id);

      final paragraph = tester.renderObject<RenderParagraph>(
        find.textContaining('Paragraph ${last.id + 1} ', findRichText: true),
      );
      double top() => paragraph.localToGlobal(Offset.zero).dy;
      final gesture = await tester.startGesture(const Offset(200, 300));
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump();
      for (var step = 0; step < 12; step++) {
        final was = top();
        await gesture.moveBy(const Offset(0, 20));
        await tester.pump();
        expect(top(), closeTo(was + 20, 1), reason: 'step $step');
      }
      await gesture.up();
      await tester.pumpAndSettle();
      _late.remove('https://example.test/late/a.png')!.complete();
      await tester.pumpAndSettle();
      expect(
        controller.offset,
        lessThanOrEqualTo(controller.position.maxScrollExtent),
      );
    });

    testWidgets('while they drag, zoomed in and in plain text', (tester) async {
      _setView(tester);
      final controller = ScrollController();
      final zoom = HtmlZoomController();
      addTearDown(controller.dispose);
      addTearDown(zoom.dispose);
      await tester.pumpWidget(
        _app(
          HtmlEmailScrollView.plainText(
            [
              for (var i = 0; i < 300; i++) 'Paragraph $i ${_words(i)}\n',
            ].join('\n'),
            scrollController: controller,
            zoomController: zoom,
            keepAlive: HtmlSliverKeepAlive.visited,
            config: const HtmlRenderConfig(zoom: HtmlZoomConfig()),
          ),
        ),
      );
      await _scrollTo(tester, controller, 5000);
      await zoom.zoomTo(1.5, duration: Duration.zero);
      await tester.pumpAndSettle();
      final drag = await tester.startGesture(const Offset(200, 600));
      await drag.moveBy(const Offset(0, -60));
      await tester.pump();
      double top() => tester
          .getTopLeft(
            find.textContaining('Paragraph ', findRichText: true).first,
          )
          .dy;
      final offset = controller.offset;
      final before = top();
      tester.binding.handleMemoryPressure();
      for (var i = 1; i <= 5; i++) {
        await drag.moveBy(const Offset(0, -10));
        await tester.pump();
        expect(controller.offset, closeTo(offset + 10 * i, 0.5));
        expect(top(), closeTo(before - 10 * i, 0.5));
      }
      await drag.up();
      await tester.pumpAndSettle();
    });

    testWidgets('at the end of the message too', (tester) async {
      _setView(tester);
      for (final MapEntry(key: shape, value: build) in _shapes.entries) {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _app(
            HtmlEmailScrollView(
              key: ValueKey(shape),
              html: build(90),
              scrollController: controller,
              config: const HtmlRenderConfig(imageResolver: _allowed),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _scrollTo(tester, controller, double.infinity);
        final before = _reading(tester)!;
        tester.binding.handleMemoryPressure();
        await _settleWithoutBlank(tester, controller, reason: shape);
        final after = _reading(tester)!;
        expect(after.id, before.id, reason: shape);
        expect(after.y, closeTo(before.y, 1), reason: shape);
      }
    });

    testWidgets('near the end in a lower view', (tester) async {
      _setView(tester);
      for (final shape in ['prose', 'one table']) {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        tester.view.physicalSize = _viewport;
        await tester.pumpWidget(
          _app(
            HtmlEmailScrollView(
              key: ValueKey(shape),
              html: _shapes[shape]!(90),
              scrollController: controller,
            ),
          ),
        );
        await _scrollTo(tester, controller, double.infinity);
        final before = _reading(tester)!;
        // Landscape: the message is shorter, and so is the viewport.
        tester.view.physicalSize = const Size(800, 400);
        await _settleWithoutBlank(tester, controller, reason: shape);
        final after = _reading(tester)!;
        expect(after.id, before.id, reason: shape);
        expect(after.y, lessThan(30), reason: shape);
      }
    });

    testWidgets('that they zoom in on, near the end too', (tester) async {
      _setView(tester);
      for (final footer in const [0.0, 60.0]) {
        for (final back in const [0.0, 500.0]) {
          final scroll = ScrollController();
          final zoom = HtmlZoomController();
          addTearDown(scroll.dispose);
          addTearDown(zoom.dispose);
          await tester.pumpWidget(
            _app(
              HtmlEmailScrollView(
                key: ValueKey((footer, back)),
                html: _prose(90),
                scrollController: scroll,
                zoomController: zoom,
                footer: SizedBox(height: footer),
                config: const HtmlRenderConfig(zoom: HtmlZoomConfig()),
              ),
            ),
          );
          await _scrollTo(tester, scroll, double.infinity);
          scroll.jumpTo(scroll.offset - back);
          await tester.pumpAndSettle();
          final reading = _reading(tester)!;
          final word = tester.renderObject<RenderBox>(
            find.textContaining(
              'Paragraph ${reading.id + 2} ',
              findRichText: true,
            ),
          );
          double top() => word.localToGlobal(Offset.zero).dy;
          final focus = Offset(200, top());
          for (final scale in const [2.0, 1.0, 3.0]) {
            zoom.zoomTo(scale, focalPoint: focus);
            await tester.pumpAndSettle();
            expect(top(), closeTo(focus.dy, 1), reason: '$footer $back $scale');
          }
        }
      }
    });

    testWidgets('that they zoom in on at once, after a jump', (tester) async {
      _setView(tester);
      // The paragraphs above were never laid out: the shown ones may only
      // move with the zoom, not to where the estimates have them.
      for (final part in const [0.15, 0.5, 0.85]) {
        final scroll = ScrollController();
        final zoom = HtmlZoomController();
        addTearDown(scroll.dispose);
        addTearDown(zoom.dispose);
        await tester.pumpWidget(
          _app(
            HtmlEmailScrollView(
              key: ValueKey(part),
              html: _prose(110),
              scrollController: scroll,
              zoomController: zoom,
              config: const HtmlRenderConfig(zoom: HtmlZoomConfig()),
            ),
          ),
        );
        scroll.jumpTo(scroll.position.maxScrollExtent * part);
        await tester.pumpAndSettle();
        final word = tester.renderObject<RenderBox>(
          find.textContaining(
            'Paragraph ${_reading(tester)!.id + 3} ',
            findRichText: true,
          ),
        );
        double top() => word.localToGlobal(Offset.zero).dy;
        final before = top();
        zoom.zoomTo(3, focalPoint: const Offset(200, 400));
        await tester.pumpAndSettle();
        expect(top(), closeTo(400 + (before - 400) * 3, 1), reason: '$part');
      }
    });

    testWidgets('without building more chunks than before', (tester) async {
      _setView(tester);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _app(
          HtmlEmailScrollView(html: _prose(1000), scrollController: controller),
        ),
      );
      await _scrollTo(tester, controller, 9000);
      final builds = SliverHtmlEmail.debugChunkBuildCount;
      tester.binding.handleMemoryPressure();
      await tester.pumpAndSettle();
      // The chunks laid out (viewport and cache extent), each once, and the
      // one before them, for its gap.
      expect(SliverHtmlEmail.debugChunkBuildCount - builds, lessThan(40));
    });
  });

  group('a requested offset is kept', () {
    for (final MapEntry(key: shape, value: build) in _shapes.entries) {
      for (final (size, count, offset) in const [
        ('small', 60, 400.0),
        ('large', 300, 3000.0),
      ]) {
        testWidgets('initialScrollOffset and jumpTo: $size $shape', (
          tester,
        ) async {
          _setView(tester);
          const config = HtmlRenderConfig(imageResolver: _allowed);
          final html = build(count);
          final expected = await _boxReading(tester, html, offset, config);
          for (final prepared in const [false, true]) {
            final controller = ScrollController(initialScrollOffset: offset);
            addTearDown(controller.dispose);
            await tester.pumpWidget(
              _app(
                prepared
                    ? HtmlEmailScrollView.prepared(
                        key: UniqueKey(),
                        prepared: prepareHtmlEmailSync(html, config: config),
                        config: config,
                        scrollController: controller,
                      )
                    : HtmlEmailScrollView(
                        key: UniqueKey(),
                        html: html,
                        config: config,
                        scrollController: controller,
                      ),
              ),
            );
            expect(controller.offset, closeTo(offset, 1));
            await _settleWithoutBlank(tester, controller, reason: shape);
            expect(controller.offset, closeTo(offset, 1));
            // Every image is loaded at once here, or declares its size: the
            // offset shows what a page of the whole message shows there.
            if (shape != 'photos without a height') {
              expect(_reading(tester)!.id, expected.id);
            }

            for (final target in [offset / 2, offset * 1.5, offset]) {
              controller.jumpTo(target);
              await _settleWithoutBlank(tester, controller, reason: shape);
              expect(controller.offset, closeTo(target, 1), reason: '$target');
            }
          }
        });
      }
    }

    testWidgets('near the end of a long message', (tester) async {
      _setView(tester);
      const config = HtmlRenderConfig(imageResolver: _allowed);
      for (final MapEntry(key: shape, value: build) in _shapes.entries) {
        if (shape == 'photos without a height') continue;
        final html = build(300);
        await _boxReading(tester, html, 0, config);
        final extent = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .maxScrollExtent;
        for (final fraction in const [0.5, 0.9]) {
          final offset = (extent * fraction).roundToDouble();
          final controller = ScrollController(initialScrollOffset: offset);
          addTearDown(controller.dispose);
          await tester.pumpWidget(
            _app(
              HtmlEmailScrollView(
                key: UniqueKey(),
                html: html,
                config: config,
                scrollController: controller,
              ),
            ),
          );
          final reason = '$shape at $fraction';
          await _settleWithoutBlank(tester, controller, reason: reason);
          expect(controller.offset, closeTo(offset, 1), reason: reason);
        }
      }
    });

    testWidgets('jumping to the end shows the end at once', (tester) async {
      _setView(tester);
      for (final MapEntry(key: shape, value: build) in _shapes.entries) {
        final controller = ScrollController();
        final email = HtmlEmailController();
        addTearDown(controller.dispose);
        addTearDown(email.dispose);
        await tester.pumpWidget(
          _app(
            HtmlEmailScrollView(
              key: ValueKey(shape),
              html: build(400).replaceFirstMapped(
                RegExp('(<p|<table|<tr)(?=[^P]*Paragraph 370 )'),
                (match) => '${match[0]} id="target"',
              ),
              config: const HtmlRenderConfig(imageResolver: _allowed),
              scrollController: controller,
              controller: email,
            ),
          ),
        );
        final end = controller.position.maxScrollExtent;
        controller.jumpTo(end);
        await tester.pump();
        expect(controller.offset, closeTo(end, 1), reason: shape);
        expect(
          find.textContaining('Paragraph 399 ', findRichText: true),
          findsOneWidget,
          reason: shape,
        );
        await _settleWithoutBlank(tester, controller, reason: shape);
        // The chunks above, laid out from the end now, are still found.
        final found = email.scrollToFragment('target');
        await tester.pumpAndSettle();
        expect(await found, isTrue, reason: shape);
        expect(_reading(tester)!.id, 370, reason: shape);
      }
    });

    testWidgets('jumping near the end shows what follows the message', (
      tester,
    ) async {
      _setView(tester);
      const footer = Key('footer');
      for (final (height, back) in const [(60.0, 20.0), (300.0, 40.0)]) {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _app(
            HtmlEmailScrollView(
              key: ValueKey(height),
              html: _prose(300),
              scrollController: controller,
              footer: SizedBox(key: footer, height: height),
            ),
          ),
        );
        controller.jumpTo(controller.position.maxScrollExtent - back);
        await _settleWithoutBlank(tester, controller, reason: '$height');
        // As far down as the estimates allow.
        expect(
          tester.getTopLeft(find.byKey(footer)).dy,
          lessThan(_viewport.height - height + back + 40),
          reason: '$height',
        );
      }
    });

    testWidgets('while a message is prepared or awaited', (tester) async {
      _setView(tester);
      for (final placeholder in const [0.0, 60.0, 900.0]) {
        for (final (count, offset) in const [(60, 400.0), (300, 3000.0)]) {
          final html = _prose(count);
          final expected = await _boxReading(
            tester,
            html,
            offset,
            const HtmlRenderConfig(),
          );
          for (final background in const [false, true]) {
            final reason = '$placeholder $count background: $background';
            final completer = Completer<PreparedHtmlEmail>();
            final controller = ScrollController(initialScrollOffset: offset);
            addTearDown(controller.dispose);
            Widget waiting(BuildContext context) =>
                SizedBox(height: placeholder, child: const Text('Loading'));
            await tester.pumpWidget(
              _app(
                background
                    ? HtmlEmailScrollView(
                        key: ValueKey(reason),
                        html: html,
                        scrollController: controller,
                        config: HtmlRenderConfig(
                          preparation: HtmlPreparationConfig(
                            minCharacters: 64,
                            placeholderBuilder: waiting,
                          ),
                        ),
                      )
                    : HtmlEmailScrollView.future(
                        key: ValueKey(reason),
                        future: completer.future,
                        placeholderBuilder: waiting,
                        scrollController: controller,
                      ),
              ),
            );
            expect(find.text('Loading'), findsOneWidget, reason: reason);
            expect(controller.offset, offset, reason: reason);
            // The reader sees the placeholder, not a blank page.
            if (placeholder > 0) {
              expect(tester.getRect(find.text('Loading')).top, 0);
            }
            await tester.pump(const Duration(milliseconds: 600));
            expect(controller.offset, offset, reason: reason);
            if (background) {
              await _waitForPreparation(tester);
            } else {
              completer.complete(prepareHtmlEmailSync(html));
              await tester.pump();
              await tester.pump();
            }
            await _settleWithoutBlank(tester, controller, reason: reason);
            expect(controller.offset, closeTo(offset, 1), reason: reason);
            expect(_reading(tester)!.id, expected.id, reason: reason);
          }
        }
      }
    });

    testWidgets('a placeholder scrolled a little does not move the message', (
      tester,
    ) async {
      _setView(tester);
      for (final offset in const [50.0, 90.0]) {
        final completer = Completer<PreparedHtmlEmail>();
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _app(
            HtmlEmailScrollView.future(
              key: ValueKey(offset),
              future: completer.future,
              placeholderBuilder: (_) => const SizedBox(height: 900),
              scrollController: controller,
            ),
          ),
        );
        controller.jumpTo(offset);
        await tester.pumpAndSettle();
        expect(controller.offset, offset);
        completer.complete(prepareHtmlEmailSync(_prose(300)));
        await tester.pump();
        await tester.pump();
        await _settleWithoutBlank(tester, controller);
        expect(controller.offset, offset);
        expect(_reading(tester)!.id, lessThan(4));
      }
    });
  });

  testWidgets('bounces at both ends', (tester) async {
    _setView(tester);
    const physics = BouncingScrollPhysics(
      parent: AlwaysScrollableScrollPhysics(),
    );
    for (final count in const [2, 60]) {
      for (final thread in const [false, true]) {
        final reason = '$count, thread $thread';
        final controller = ScrollController();
        addTearDown(controller.dispose);
        final html = _prose(count);
        await tester.pumpWidget(
          _app(
            thread
                ? CustomScrollView(
                    key: ValueKey((count, thread)),
                    controller: controller,
                    physics: physics,
                    slivers: [
                      const SliverToBoxAdapter(child: SizedBox(height: 40)),
                      for (var i = 0; i < 3; i++) SliverHtmlEmail(html: html),
                    ],
                  )
                : HtmlEmailScrollView(
                    key: ValueKey((count, thread)),
                    html: html,
                    scrollController: controller,
                    physics: physics,
                  ),
          ),
        );
        await tester.pumpAndSettle();
        final top = _reading(tester)!.y;
        final gesture = await tester.startGesture(const Offset(200, 300));
        for (var step = 0; step < 5; step++) {
          await gesture.moveBy(const Offset(0, 40));
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(controller.offset, lessThan(-60), reason: reason);
        expect(
          _reading(tester)!.y,
          closeTo(top - controller.offset, 0.1),
          reason: reason,
        );
        await gesture.up();
        await tester.pumpAndSettle();
        expect(controller.offset, 0, reason: reason);

        controller.jumpTo(controller.position.maxScrollExtent);
        await tester.pumpAndSettle();
        final end = controller.offset;
        await tester.fling(
          find.byType(CustomScrollView),
          const Offset(0, -200),
          2000,
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(controller.offset, greaterThan(end + 20), reason: reason);
        await tester.pumpAndSettle();
        expect(controller.offset, closeTo(end, 1), reason: reason);
      }
    }
  });

  group('leaving and coming back', () {
    /// Shows the message of [build], reads to [offset], leaves and comes
    /// back: the same paragraph is at the same place.
    Future<void> roundTrip(
      WidgetTester tester,
      double offset,
      Widget Function(ScrollController controller) build, {
      required String reason,
      Future<void> Function()? arrive,
      Future<void> Function()? beforeLeaving,
    }) async {
      final bucket = PageStorageBucket();
      final first = ScrollController();
      addTearDown(first.dispose);
      await tester.pumpWidget(_app(const SizedBox()));
      await tester.pumpWidget(_app(bucket: bucket, build(first)));
      await arrive?.call();
      await tester.pumpAndSettle();
      await _scrollTo(tester, first, offset);
      await beforeLeaving?.call();
      final before = _reading(tester)!;
      final left = first.offset;
      await tester.pumpWidget(_app(bucket: bucket, const SizedBox()));
      await tester.pumpAndSettle();

      final second = ScrollController();
      addTearDown(second.dispose);
      await tester.pumpWidget(_app(bucket: bucket, build(second)));
      await arrive?.call();
      await _settleWithoutBlank(tester, second, reason: reason);
      final after = _reading(tester)!;
      expect(after.id, before.id, reason: reason);
      expect(after.y, closeTo(before.y, 1), reason: reason);
      expect(second.offset, closeTo(left, 1), reason: reason);
    }

    for (final MapEntry(key: shape, value: build) in _shapes.entries) {
      for (final (size, count, offsets) in const [
        ('small', 40, [500.0, double.infinity]),
        ('large', 300, [5000.0, 17000.0]),
      ]) {
        testWidgets('$size $shape', (tester) async {
          _setView(tester);
          final html = build(count);
          const config = HtmlRenderConfig(imageResolver: _allowed);
          for (final offset in offsets) {
            await roundTrip(
              tester,
              reason: 'html at $offset',
              offset,
              (controller) => HtmlEmailScrollView(
                key: const PageStorageKey('message'),
                html: html,
                config: config,
                scrollController: controller,
              ),
            );
            // A prepared message made again from the same HTML.
            await roundTrip(
              tester,
              reason: 'prepared at $offset',
              offset,
              (controller) => HtmlEmailScrollView.prepared(
                key: const PageStorageKey('message'),
                prepared: prepareHtmlEmailSync(html, config: config),
                config: config,
                scrollController: controller,
                header: const SizedBox(height: 120),
                footer: const SizedBox(height: 90),
              ),
            );
          }
        });
      }
    }

    testWidgets('a message awaited or prepared in the background', (
      tester,
    ) async {
      _setView(tester);
      for (final shape in ['prose', 'photos', 'one table']) {
        final html = _shapes[shape]!(200);
        late Completer<PreparedHtmlEmail> completer;
        await roundTrip(
          tester,
          reason: 'future $shape',
          5000,
          (controller) {
            completer = Completer();
            return HtmlEmailScrollView.future(
              key: const PageStorageKey('message'),
              future: completer.future,
              placeholderBuilder: (_) => const Text('Loading'),
              config: const HtmlRenderConfig(imageResolver: _allowed),
              scrollController: controller,
            );
          },
          arrive: () async {
            expect(find.text('Loading'), findsOneWidget);
            await tester.pump(const Duration(milliseconds: 300));
            completer.complete(prepareHtmlEmailSync(html));
            await tester.pump();
            await tester.pump();
          },
        );
        await roundTrip(
          tester,
          reason: 'background $shape',
          5000,
          (controller) => HtmlEmailScrollView(
            key: const PageStorageKey('message'),
            html: html,
            config: const HtmlRenderConfig(
              imageResolver: _allowed,
              preparation: HtmlPreparationConfig(minCharacters: 64),
            ),
            scrollController: controller,
          ),
          arrive: () => _waitForPreparation(tester),
        );
      }
    });

    testWidgets('images that arrive after the message', (tester) async {
      _setView(tester);
      for (final build in [_photos, _oneTable]) {
        for (final offset in const [2500.0, double.infinity]) {
          final html = build == _photos
              ? _photos(60, declared: false)
              : _oneTable(60).replaceAll(
                  '</td>',
                  '<img src="https://example.test/IMG.png" width="300"></td>',
                );
          var index = 0;
          final message = html.replaceAllMapped(
            RegExp('example.test/[^"]*'),
            (_) => 'example.test/late/${index++}.png',
          );
          Future<void> arrive() async {
            // The last ones requested come first, one at a time.
            for (final gate in _late.values.toList().reversed) {
              if (gate.isCompleted) continue;
              gate.complete();
              await tester.pump(const Duration(milliseconds: 16));
            }
          }

          _late.clear();
          final reason = '${build == _photos} $offset';
          final bucket = PageStorageBucket();
          Future<ScrollController> show() async {
            final controller = ScrollController();
            addTearDown(controller.dispose);
            await tester.pumpWidget(_app(const SizedBox()));
            await tester.pumpWidget(
              _app(
                bucket: bucket,
                HtmlEmailScrollView(
                  key: const PageStorageKey('message'),
                  html: message,
                  config: const HtmlRenderConfig(imageResolver: _allowed),
                  scrollController: controller,
                ),
              ),
            );
            return controller;
          }

          final first = await show();
          for (var i = 0; i < 100 && first.offset < offset; i++) {
            final at = first.offset;
            await _scrollTo(tester, first, (at + 400).clamp(0, offset));
            await arrive();
            await tester.pumpAndSettle();
            if (first.offset == at) break;
          }
          final before = _reading(tester)!;

          PaintingBinding.instance.imageCache
            ..clear()
            ..clearLiveImages();
          HtmlImageSizeMemory.instance.clear();
          _late.clear();
          final second = await show();
          await _settleWithoutBlank(tester, second, reason: reason);
          expect(_reading(tester)!.id, before.id, reason: 'waiting $reason');
          await arrive();
          await _settleWithoutBlank(tester, second, reason: reason);
          final after = _reading(tester)!;
          expect(after.id, before.id, reason: reason);
          expect(after.y, closeTo(before.y, 1), reason: reason);
        }
      }
    });

    testWidgets('a thread', (tester) async {
      _setView(tester);
      for (final keyed in const [false, true]) {
        for (final offset in const [2500.0, 9000.0, 14000.0]) {
          await roundTrip(
            tester,
            reason: 'keyed: $keyed at $offset',
            offset,
            (controller) => CustomScrollView(
              key: const PageStorageKey('thread'),
              controller: controller,
              slivers: [
                for (var i = 0; i < 12; i++) ...[
                  SliverToBoxAdapter(
                    child: SizedBox(height: 40, child: Text('Header $i')),
                  ),
                  SliverHtmlEmail(
                    key: keyed ? ValueKey(i) : null,
                    html: '<div class="m$i">${_prose(i.isEven ? 6 : 60)}</div>',
                  ),
                ],
              ],
            ),
          );
        }
      }
    });

    testWidgets('to what follows the message', (tester) async {
      _setView(tester);
      for (final (count, awaited) in const [
        (1, false),
        (40, false),
        (300, false),
        (40, true),
        (300, true),
      ]) {
        final bucket = PageStorageBucket();
        Widget app(
          ScrollController controller,
          Future<PreparedHtmlEmail>? future,
        ) {
          const key = PageStorageKey('message');
          const header = SizedBox(height: 120);
          const footer = SizedBox(key: Key('footer'), height: 1600);
          return _app(
            bucket: bucket,
            future == null
                ? HtmlEmailScrollView(
                    key: key,
                    html: _prose(count),
                    scrollController: controller,
                    header: header,
                    footer: footer,
                  )
                : HtmlEmailScrollView.future(
                    key: key,
                    future: future,
                    scrollController: controller,
                    header: header,
                    footer: footer,
                  ),
          );
        }

        Future<ScrollController> open() async {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          final completer = awaited ? Completer<PreparedHtmlEmail>() : null;
          await tester.pumpWidget(app(controller, completer?.future));
          if (completer != null) {
            await tester.pump();
            completer.complete(prepareHtmlEmailSync(_prose(count)));
            await tester.pump();
            await tester.pump();
          }
          return controller;
        }

        double top() => tester.getTopLeft(find.byKey(const Key('footer'))).dy;
        await tester.pumpWidget(_app(const SizedBox()));
        final first = await open();
        await _scrollTo(tester, first, double.infinity);
        first.jumpTo(first.offset - 100);
        await tester.pumpAndSettle();
        final left = first.offset;
        final before = top();
        expect(before, closeTo(-700, 100), reason: '$count $awaited');

        await tester.pumpWidget(_app(bucket: bucket, const SizedBox()));
        final second = await open();
        for (var frame = 0; frame < 3; frame++) {
          expect(second.offset, closeTo(left, 1), reason: '$count $awaited');
          expect(top(), closeTo(before, 1), reason: '$count $awaited');
          await tester.pump();
        }
      }
    });

    testWidgets('after the layout moved the offset', (tester) async {
      _setView(tester);
      final email = HtmlEmailController();
      addTearDown(email.dispose);
      await roundTrip(
        tester,
        reason: 'consent',
        2500,
        (controller) => HtmlEmailScrollView(
          key: const PageStorageKey('message'),
          html: _oneTable(120).replaceAllMapped(
            RegExp(r'Paragraph (\d+) '),
            (match) =>
                '<img src="https://example.test/${match[1]}.png" width="40" '
                'height="50"><br>${match[0]}',
          ),
          controller: email,
          config: const HtmlRenderConfig(
            imageResolver: _PhotoResolver(),
            blockedImagePlaceholder: HtmlBlockedImagePlaceholder.hidden,
          ),
          scrollController: controller,
        ),
        beforeLeaving: () async {
          tester.binding.handleMemoryPressure();
          await tester.pumpAndSettle();
        },
      );
    });

    for (final overflow in const [
      HtmlOverflowStrategy.horizontalScroll,
      HtmlOverflowStrategy.scrollableBlocks,
    ]) {
      testWidgets('a table scrolled sideways, ${overflow.name}', (
        tester,
      ) async {
        _setView(tester);
        final html = [
          for (var i = 0; i < 60; i++) ...[
            '<p>Paragraph $i ${_words(i)}</p>',
            if (i % 3 == 0)
              '<table><tr>${'<td>1234567.89</td>' * 12}</tr></table>',
          ],
        ].join();
        final config = HtmlRenderConfig(overflow: overflow);
        for (final box in const [false, true]) {
          final bucket = PageStorageBucket();
          var controller = ScrollController();
          Future<void> show({bool shown = true}) => tester.pumpWidget(
            _app(
              bucket: bucket,
              !shown
                  ? const SizedBox()
                  : CustomScrollView(
                      key: const PageStorageKey('message'),
                      controller: controller,
                      slivers: [
                        if (box)
                          SliverToBoxAdapter(
                            child: HtmlEmailView(html: html, config: config),
                          )
                        else
                          SliverHtmlEmail(html: html, config: config),
                      ],
                    ),
            ),
          );
          final cells = find.text('1234567.89', findRichText: true);
          double left() => tester.getTopLeft(cells.hitTestable().first).dx;
          await show();
          await tester.pumpAndSettle();
          await _scrollTo(tester, controller, 1500);
          // Tables scrolled to on the way start at their first column.
          expect(left(), inInclusiveRange(0, 20), reason: 'box $box');
          await tester.drag(cells.hitTestable().first, const Offset(-150, 0));
          await tester.pumpAndSettle();
          expect(controller.offset, 1500);

          await show(shown: false);
          controller.dispose();
          controller = ScrollController();
          await show();
          await tester.pumpAndSettle();
          expect(controller.offset, 1500, reason: 'box $box');
          expect(left(), inInclusiveRange(0, 20), reason: 'box $box');
          await show(shown: false);
          controller.dispose();
        }
      });
    }

    testWidgets('another message under the same key keeps the offset only', (
      tester,
    ) async {
      _setView(tester);
      final bucket = PageStorageBucket();
      Future<ScrollController> show(String html) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(_app(bucket: bucket, const SizedBox()));
        await tester.pumpWidget(
          _app(
            bucket: bucket,
            HtmlEmailScrollView(
              key: const PageStorageKey('message'),
              html: html,
              scrollController: controller,
            ),
          ),
        );
        return controller;
      }

      final first = await show(_prose(300));
      await _scrollTo(tester, first, 5000);
      final second = await show(_prose(250, tag: 'Other'));
      await _settleWithoutBlank(tester, second, tag: 'Other');
      expect(second.offset, closeTo(5000, 1));
      // A message shorter than the offset is shown at its end.
      final third = await show(_prose(30, tag: 'Third'));
      await _settleWithoutBlank(tester, third, tag: 'Third');
      expect(third.offset, closeTo(third.position.maxScrollExtent, 1));
    });

    testWidgets('restoring builds the chunks on screen only', (tester) async {
      _setView(tester);
      final bucket = PageStorageBucket();
      final html = _prose(2000);
      late ScrollController controller;
      Future<void> show() async {
        controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          _app(
            bucket: bucket,
            HtmlEmailScrollView(
              key: const PageStorageKey('message'),
              html: html,
              scrollController: controller,
            ),
          ),
        );
      }

      await show();
      controller.jumpTo(40000);
      await tester.pumpAndSettle();
      await tester.pumpWidget(_app(bucket: bucket, const SizedBox()));
      final builds = SliverHtmlEmail.debugChunkBuildCount;
      await show();
      await tester.pumpAndSettle();
      expect(controller.offset, 40000);
      expect(SliverHtmlEmail.debugChunkBuildCount - builds, lessThan(60));
    });
  });

  group('another message in the same view', () {
    for (final MapEntry(key: shape, value: build) in _shapes.entries) {
      testWidgets('starts at the top: $shape', (tester) async {
        _setView(tester);
        for (final (from, to, offset) in const [
          (300, 280, 6000.0),
          (300, 280, 300.0),
          (12, 60, 500.0),
          (30, 30, 300.0),
          (300, 4, 9000.0),
        ]) {
          for (final source in const ['html', 'prepared', 'future']) {
            final reason = '$source $from to $to from $offset';
            final controller = ScrollController();
            addTearDown(controller.dispose);
            Widget app(String tag, int count) => _app(switch (source) {
              'html' => HtmlEmailScrollView(
                key: ValueKey(reason),
                html: build(count, tag: tag),
                scrollController: controller,
                header: const SizedBox(height: 70),
              ),
              'prepared' => HtmlEmailScrollView.prepared(
                key: ValueKey(reason),
                prepared: prepareHtmlEmailSync(build(count, tag: tag)),
                scrollController: controller,
              ),
              _ => HtmlEmailScrollView.future(
                key: ValueKey(reason),
                future: SynchronousFuture(
                  prepareHtmlEmailSync(build(count, tag: tag)),
                ),
                scrollController: controller,
              ),
            });
            await tester.pumpWidget(app('Old', from));
            await tester.pumpAndSettle();
            await _scrollTo(tester, controller, offset, step: 1000);
            expect(controller.offset, greaterThan(0), reason: reason);

            await tester.pumpWidget(app('New', to));
            for (var frame = 0; frame < 40; frame++) {
              expect(controller.offset, 0, reason: '$reason frame $frame');
              final top = _reading(tester, tag: 'New');
              expect(top?.id, 0, reason: '$reason frame $frame');
              await tester.pump(const Duration(milliseconds: 16));
            }
            expect(_reading(tester, tag: 'Old'), isNull);
          }
        }
      });
    }

    testWidgets('stops a fling and tells the listeners', (tester) async {
      _setView(tester);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final offsets = <double>[];
      controller.addListener(() => offsets.add(controller.offset));
      Widget app(String tag) => _app(
        // A listener that rebuilds the host, as a "back to top" button does.
        ListenableBuilder(
          listenable: controller,
          builder: (context, child) => child!,
          child: HtmlEmailScrollView(
            html: _prose(300, tag: tag),
            scrollController: controller,
          ),
        ),
      );
      await tester.pumpWidget(app('Old'));
      await tester.fling(
        find.byType(HtmlEmailScrollView),
        const Offset(0, -500),
        6000,
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(controller.offset, greaterThan(300));
      await tester.pumpWidget(app('New'));
      for (var frame = 0; frame < 30; frame++) {
        expect(controller.offset, 0, reason: 'frame $frame');
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(offsets.last, 0);
      expect(_reading(tester, tag: 'New')!.id, 0);
    });

    testWidgets('starts at the top with a header of its own', (tester) async {
      _setView(tester);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      Widget app(String tag, {Widget? header}) => _app(
        HtmlEmailScrollView(
          html: _prose(300, tag: tag),
          scrollController: controller,
          header: header,
        ),
      );
      await tester.pumpWidget(app('Old'));
      await _scrollTo(tester, controller, 5000);
      // A header of the same message keeps the reader in it.
      await tester.pumpWidget(app('Old', header: const SizedBox(height: 90)));
      await tester.pumpAndSettle();
      expect(controller.offset, 5000);
      expect(_reading(tester, tag: 'Old'), isNotNull);
      await tester.pumpWidget(app('New'));
      await _settleWithoutBlank(tester, controller, tag: 'New');
      expect(controller.offset, 0);
      await _scrollTo(tester, controller, 5000);
      await tester.pumpWidget(app('Third', header: const SizedBox(height: 90)));
      await _settleWithoutBlank(tester, controller, tag: 'Third');
      expect(controller.offset, 0);
      expect(_reading(tester, tag: 'Third')!.id, 0);
    });

    testWidgets('is remembered as read from the top', (tester) async {
      _setView(tester);
      final bucket = PageStorageBucket();
      Widget app(String tag) => _app(
        bucket: bucket,
        HtmlEmailScrollView(
          key: const PageStorageKey('reader'),
          html: _prose(300, tag: tag),
          primary: false,
        ),
      );
      await tester.pumpWidget(app('Old'));
      ScrollPosition position() =>
          tester.state<ScrollableState>(find.byType(Scrollable)).position;
      position().jumpTo(6000);
      await tester.pumpAndSettle();
      await tester.pumpWidget(app('New'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(_app(bucket: bucket, const SizedBox()));
      await tester.pumpWidget(app('New'));
      await tester.pumpAndSettle();
      expect(position().pixels, 0);
    });

    testWidgets('equal content keeps the offset', (tester) async {
      _setView(tester);
      for (final MapEntry(key: shape, value: build) in _shapes.entries) {
        for (final (count, offset) in const [(40, 500.0), (300, 6000.0)]) {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          final prepared = prepareHtmlEmailSync(build(count));
          for (final fromHtml in const [true, false]) {
            Widget app() => _app(
              fromHtml
                  ? HtmlEmailScrollView(
                      key: ValueKey((shape, count, fromHtml)),
                      html: build(count),
                      scrollController: controller,
                    )
                  : HtmlEmailScrollView.prepared(
                      key: ValueKey((shape, count, fromHtml)),
                      prepared: prepared,
                      scrollController: controller,
                    ),
            );
            await tester.pumpWidget(app());
            await _scrollTo(tester, controller, offset);
            final before = _reading(tester)!;
            final at = controller.offset;
            await tester.pumpWidget(app());
            await tester.pumpAndSettle();
            expect(controller.offset, at, reason: '$shape $count');
            expect(_reading(tester), before, reason: '$shape $count');
            await tester.pumpWidget(_app(const SizedBox()));
          }
        }
      }
    });

    testWidgets('a host scroll view is neither moved nor left past the end', (
      tester,
    ) async {
      _setView(tester);
      for (final MapEntry(key: shape, value: build) in _shapes.entries) {
        for (final (to, offset, kept) in const [
          (280, 3000.0, true),
          (280, 300.0, true),
          (5, 6000.0, false),
        ]) {
          final reason = '$shape $to from $offset';
          final controller = ScrollController();
          addTearDown(controller.dispose);
          Widget app(String tag, int count) => _app(
            CustomScrollView(
              key: ValueKey(reason),
              controller: controller,
              slivers: [SliverHtmlEmail(html: build(count, tag: tag))],
            ),
          );
          await tester.pumpWidget(app('Old', 300));
          await _scrollTo(tester, controller, offset, step: 1000);
          await tester.pumpWidget(app('New', to));
          await _settleWithoutBlank(
            tester,
            controller,
            tag: 'New',
            reason: reason,
          );
          if (kept) {
            expect(controller.offset, closeTo(offset, 1), reason: reason);
          } else {
            expect(
              controller.offset,
              controller.position.maxScrollExtent,
              reason: reason,
            );
          }
        }
      }
    });
  });

  group('the selection of the old message is cleared', () {
    for (final view in const ['scroll view', 'view', 'sliver']) {
      testWidgets('in a $view', (tester) async {
        _setView(tester);
        final controller = HtmlEmailController();
        addTearDown(controller.dispose);
        final changes = <String?>[];
        late StateSetter rebuildHost;
        var builds = 0;
        var tag = 'Old';
        await tester.pumpWidget(
          _app(
            StatefulBuilder(
              builder: (context, setState) {
                rebuildHost = setState;
                builds++;
                final config = HtmlRenderConfig(
                  selection: HtmlSelectionConfig(
                    // A host that rebuilds on every change.
                    onSelectionChanged: (content) =>
                        setState(() => changes.add(content?.plainText)),
                  ),
                );
                final html = _prose(40, tag: tag);
                return switch (view) {
                  'scroll view' => HtmlEmailScrollView(
                    html: html,
                    controller: controller,
                    config: config,
                  ),
                  'view' => SingleChildScrollView(
                    child: HtmlEmailView(
                      html: html,
                      controller: controller,
                      config: config,
                    ),
                  ),
                  _ => SelectionArea(
                    onSelectionChanged: (content) =>
                        setState(() => changes.add(content?.plainText)),
                    child: CustomScrollView(
                      slivers: [SliverHtmlEmail(html: html)],
                    ),
                  ),
                };
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        final word = find.textContaining('Old 2 ', findRichText: true);
        await tester.longPressAt(tester.getTopLeft(word) + const Offset(10, 8));
        await tester.pumpAndSettle();
        expect(changes.last, 'Old');

        rebuildHost(() => tag = 'New');
        await tester.pump();
        final region = tester.state<SelectableRegionState>(
          find.byType(SelectableRegion),
        );
        for (var frame = 0; frame < 3; frame++) {
          for (final paragraph in tester.renderObjectList<RenderParagraph>(
            find.textContaining('New', findRichText: true),
          )) {
            expect(paragraph.selections, isEmpty, reason: 'frame $frame');
          }
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(changes.last, isNull);
        expect(builds, greaterThan(2));
        expect(region.selectionOverlay, isNull);
        if (view != 'sliver') expect(controller.selectedText, isNull);

        // The new message can be selected, and keeps it when rebuilt.
        final next = find.textContaining('New 2 ', findRichText: true);
        await tester.longPressAt(tester.getTopLeft(next) + const Offset(10, 8));
        await tester.pumpAndSettle();
        expect(changes.last, 'New');
        rebuildHost(() {});
        await tester.pumpAndSettle();
        expect(changes.last, 'New');
      });
    }
  });

  // Sequences found by running thousands of these.
  for (var seed = 0; seed < 16; seed++) {
    testWidgets('a reader session, seed $seed', (tester) async {
      _setView(tester);
      await _readerSession(tester, seed);
    });
    testWidgets('a thread session, seed $seed', (tester) async {
      _setView(tester);
      await _threadSession(tester, seed);
    });
  }

  group('in a thread', () {
    /// Messages of [counts] paragraphs, tagged `M<index>`.
    Widget thread(
      ScrollController controller,
      List<int> counts, {
      HtmlRenderConfig config = const HtmlRenderConfig(),
      Brightness brightness = Brightness.light,
      String Function(int index)? tag,
      String Function(int count, {String tag}) build = _prose,
    }) => _app(
      brightness: brightness,
      CustomScrollView(
        controller: controller,
        slivers: [
          for (final (i, count) in counts.indexed) ...[
            SliverToBoxAdapter(
              child: SizedBox(height: 40, child: Text('Header $i')),
            ),
            SliverHtmlEmail(
              html: build(count, tag: tag?.call(i) ?? 'M$i'),
              config: config,
            ),
          ],
        ],
      ),
    );

    for (final MapEntry(key: shape, value: build) in _shapes.entries) {
      testWidgets('changes above the viewport do not move the text: $shape', (
        tester,
      ) async {
        _setView(tester);
        final controller = ScrollController();
        addTearDown(controller.dispose);
        const config = HtmlRenderConfig(imageResolver: _allowed);
        final counts = [4, 40, 60, 5, 50, 30];
        await tester.pumpWidget(
          thread(controller, counts, config: config, build: build),
        );
        await tester.pumpAndSettle();
        // Into the fifth message, past every message above it.
        await _scrollToParagraph(tester, controller, 12, tag: 'M4');
        await tester.pumpAndSettle();
        final before = _reading(tester, tag: 'M4')!;
        Future<void> check(String reason, {bool exact = true}) async {
          await tester.pumpAndSettle();
          final after = _reading(tester, tag: 'M4');
          expect(after?.id, before.id, reason: reason);
          if (exact) expect(after!.y, closeTo(before.y, 1), reason: reason);
        }

        tester.binding.handleMemoryPressure();
        await check('memory pressure');
        await tester.pumpWidget(
          thread(
            controller,
            counts,
            config: config,
            build: build,
            brightness: Brightness.dark,
          ),
        );
        await check('theme');
        // The messages above are replaced by a longer and a shorter one.
        await tester.pumpWidget(
          thread(
            controller,
            [4, 90, 8, 5, 50, 30],
            config: config,
            build: build,
            brightness: Brightness.dark,
          ),
        );
        await check('other messages above');
        await tester.pumpWidget(
          thread(
            controller,
            [4, 90, 8, 5, 50, 30],
            config: config.copyWith(baseFontSize: 17),
            build: build,
          ),
        );
        await check('text style', exact: false);
      });
    }

    testWidgets('short messages passed in one step do not move the text', (
      tester,
    ) async {
      _setView(tester);
      for (final step in const [300.0, 500.0, 700.0]) {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(_app(const SizedBox()));
        await tester.pumpWidget(
          thread(
            controller,
            [
              for (var i = 0; i < 40; i++) const [1, 3, 30][i % 3],
            ],
            tag: (_) => 'M',
            build: _tables,
          ),
        );
        for (var i = 0; i < 2; i++) {
          controller.jumpTo(controller.position.maxScrollExtent);
          await tester.pump();
        }
        Map<RenderObject, double> tops() => {
          for (final box in tester.renderObjectList<RenderBox>(
            find.textContaining('M ', findRichText: true),
          ))
            if (box.localToGlobal(Offset.zero).dy case final y
                when y >= 0 && y < _viewport.height)
              box: y,
        };
        var checked = 0;
        for (var i = 0; i < 60 && controller.offset > step; i++) {
          final before = tops();
          controller.jumpTo(controller.offset - step);
          await tester.pump();
          final after = tops();
          for (final MapEntry(key: box, value: y) in before.entries) {
            if (after[box] case final now?) {
              expect(now - y, closeTo(step, 0.5), reason: '$step $i');
              checked++;
            }
          }
        }
        expect(checked, greaterThan(20));
      }
    });

    testWidgets('an offset the thread opens or jumps to is kept', (
      tester,
    ) async {
      _setView(tester);
      final counts = List.filled(10, 30);
      for (final offset in const [900.0, 3000.0, 5200.0]) {
        final controller = ScrollController(initialScrollOffset: offset);
        addTearDown(controller.dispose);
        await tester.pumpWidget(_app(const SizedBox()));
        await tester.pumpWidget(thread(controller, counts, tag: (_) => 'M'));
        await _settleWithoutBlank(tester, controller, tag: 'M');
        expect(controller.offset, closeTo(offset, 1));
        controller.jumpTo(offset + 2000);
        await _settleWithoutBlank(tester, controller, tag: 'M');
        expect(controller.offset, closeTo(offset + 2000, 1));
      }
    });

    testWidgets('heights that add up with rounding errors', (tester) async {
      _setView(tester);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      double space(int message, int index) =>
          (message * 37 + index * 91) % 400 + (message + index) % 7 * 0.82;
      await tester.pumpWidget(
        _app(
          CustomScrollView(
            controller: controller,
            slivers: [
              for (var m = 0; m < 30; m++)
                SliverHtmlEmail(
                  html: [
                    for (var i = 0; i < 4; i++)
                      '<p style="padding-bottom:${space(m, i)}px">'
                          'M$m $i ${_words(i)}</p>',
                  ].join(),
                ),
            ],
          ),
        ),
      );
      await _scrollTo(tester, controller, double.infinity, step: 700);
      while (controller.offset > 0) {
        controller.jumpTo(math.max(0, controller.offset - 500));
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('jumping to the end shows the end', (tester) async {
      _setView(tester);
      // A long message (its estimate is short) before a one-line reply.
      for (final counts in const [
        [30, 200, 1],
        [30, 60, 60],
      ]) {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(_app(const SizedBox()));
        await tester.pumpWidget(thread(controller, counts, build: _tables));
        controller.jumpTo(controller.position.maxScrollExtent);
        await tester.pumpAndSettle();
        final last = counts.last - 1;
        expect(
          find.textContaining('M2 $last ', findRichText: true),
          findsOneWidget,
          reason: '$counts',
        );
      }
    });
  });
}

/// A reader's session of 20 random actions on one message in an
/// [HtmlEmailScrollView]: scrolling, jumping, changes in place, leaving and
/// coming back, other messages.
Future<void> _readerSession(WidgetTester tester, int seed) async {
  final random = math.Random(seed);
  final email = HtmlEmailController();
  addTearDown(email.dispose);
  final bucket = PageStorageBucket();
  final header = seed.isEven ? 90.0 : 0.0;
  late ScrollController controller;
  var tag = 'M0';
  var html = '';
  var dark = false;
  var fontSize = 14.0;
  void write() {
    final build = _shapes.values.elementAt(random.nextInt(_shapes.length));
    html = build(const [4, 25, 90, 260][random.nextInt(4)], tag: tag);
  }

  Widget app({bool shown = true}) => _app(
    brightness: dark ? Brightness.dark : Brightness.light,
    bucket: bucket,
    !shown
        ? const SizedBox()
        : HtmlEmailScrollView(
            key: const PageStorageKey('message'),
            html: html,
            controller: email,
            scrollController: controller,
            header: header == 0 ? null : SizedBox(height: header),
            footer: seed % 3 == 0 ? const SizedBox(height: 60) : null,
            config: HtmlRenderConfig(
              baseFontSize: fontSize,
              imageResolver: _allowed,
            ),
          ),
  );
  Future<void> open() async {
    controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(app());
  }

  write();
  await open();
  await tester.pumpAndSettle();
  final log = <String>[];
  for (var step = 0; step < 20; step++) {
    final before = _reading(tester, tag: tag);
    final offset = controller.offset;
    final max = controller.position.maxScrollExtent;
    // Header and trailing space aside, the reader is in the message.
    final inside = before != null && offset > header && offset < max - 1;
    String reason() => 'seed $seed: ${log.join(', ')}';
    Future<void> settle() =>
        _settleWithoutBlank(tester, controller, tag: tag, reason: reason());
    final action = random.nextInt(10);
    switch (action) {
      case 0 || 1 || 2:
        final to = (offset + random.nextInt(900) - 400).clamp(0.0, max);
        log.add('scroll $offset to $to');
        controller.jumpTo(to);
        await tester.pump();
        await settle();
      case 3:
        final to = (random.nextDouble() * max).roundToDouble().clamp(0.0, max);
        log.add('jump to $to of $max');
        controller.jumpTo(to);
        await tester.pump();
        await settle();
        if ((to - offset).abs() >= _viewport.height &&
            to < controller.position.maxScrollExtent) {
          expect(controller.offset, closeTo(to, 1), reason: reason());
        }
      case 4:
        log.add('top');
        controller.jumpTo(0);
        await tester.pump();
        await settle();
        expect(controller.offset, 0, reason: reason());
        expect(_reading(tester, tag: tag)!.id, 0, reason: reason());
      case 5:
        log.add('memory pressure');
        tester.binding.handleMemoryPressure();
        await tester.pump();
        await settle();
        if (inside) {
          final after = _reading(tester, tag: tag)!;
          expect(after.id, before.id, reason: reason());
          expect(after.y, closeTo(before.y, 1), reason: reason());
        }
      case 6:
        dark = !dark;
        if (random.nextBool()) fontSize = fontSize == 14 ? 18 : 14;
        log.add('dark $dark, $fontSize px');
        await tester.pumpWidget(app());
        await settle();
        if (inside && offset < controller.position.maxScrollExtent - 1) {
          expect(_reading(tester, tag: tag)!.id, before.id, reason: reason());
        }
      case 7 || 8:
        log.add('leave at $offset');
        await tester.pumpWidget(app(shown: false));
        await open();
        await settle();
        final after = _reading(tester, tag: tag)!;
        if (inside) {
          expect(after.id, before.id, reason: reason());
          expect(after.y, closeTo(before.y, 1), reason: reason());
        }
      default:
        tag = 'M${step + 1}';
        write();
        log.add('another message');
        await tester.pumpWidget(app());
        expect(controller.offset, 0, reason: reason());
        await settle();
        expect(controller.offset, 0, reason: reason());
        expect(_reading(tester, tag: tag)!.id, 0, reason: reason());
    }
  }
  await tester.pumpWidget(const SizedBox());
}

/// 20 random actions in a thread, whose scroll view is the host's.
Future<void> _threadSession(WidgetTester tester, int seed) async {
  final random = math.Random(seed);
  final count = 3 + random.nextInt(8);
  final bucket = PageStorageBucket();
  late ScrollController controller;
  final messages = <String>[];
  String write(int index, int version) {
    final build = _shapes.values.elementAt(random.nextInt(_shapes.length));
    return build(
      const [1, 4, 25, 80][random.nextInt(4)],
      tag: 'M${index}v$version p',
    );
  }

  for (var i = 0; i < count; i++) {
    messages.add(write(i, 0));
  }
  var dark = false;
  Widget app({bool shown = true}) => _app(
    brightness: dark ? Brightness.dark : Brightness.light,
    bucket: bucket,
    !shown
        ? const SizedBox()
        : CustomScrollView(
            key: const PageStorageKey('thread'),
            controller: controller,
            slivers: [
              for (var i = 0; i < count; i++) ...[
                const SliverToBoxAdapter(child: SizedBox(height: 40)),
                SliverHtmlEmail(
                  key: ValueKey(i),
                  html: messages[i],
                  config: const HtmlRenderConfig(imageResolver: _allowed),
                ),
              ],
            ],
          ),
  );
  Future<void> open() async {
    controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(app());
  }

  /// The paragraphs on screen, by their tag and number, and their tops.
  Map<String, double> onScreen() {
    final tops = <String, double>{};
    for (final box in tester.renderObjectList<RenderParagraph>(
      find.textContaining(' p ', findRichText: true),
    )) {
      final y = box.localToGlobal(Offset.zero).dy;
      if (y + box.size.height <= 1 || y >= _viewport.height) continue;
      final id = RegExp(r'M\d+v\d+ p \d+').stringMatch(box.text.toPlainText());
      if (id != null) tops[id] = y;
    }
    return tops;
  }

  await open();
  await tester.pumpAndSettle();
  final log = <String>[];
  for (var step = 0; step < 20; step++) {
    final before = onScreen();
    final offset = controller.offset;
    final max = controller.position.maxScrollExtent;
    String reason() => 'seed $seed: ${log.join(', ')}';
    Future<void> settle() async {
      final position = controller.position;
      expect(
        controller.offset,
        inInclusiveRange(-0.5, position.maxScrollExtent + 0.5),
        reason: reason(),
      );
      await tester.pumpAndSettle();
    }

    /// Expects the first paragraph on screen where it was.
    void expectInPlace() {
      if (before.isEmpty || offset <= 0 || offset >= max - 1) return;
      if (controller.offset >= controller.position.maxScrollExtent - 1) return;
      final first = before.entries.reduce((a, b) => b.value < a.value ? b : a);
      expect(
        onScreen()[first.key],
        closeTo(first.value, 1),
        reason: '${reason()}: ${first.key}',
      );
    }

    switch (random.nextInt(8)) {
      case 0 || 1 || 2:
        final by = random.nextInt(1100) - 700;
        final to = (offset + by).clamp(0.0, max);
        log.add('scroll $offset to $to');
        controller.jumpTo(to);
        await tester.pump();
        if (to > 0 && to < max - 1 && (to - offset).abs() < 700) {
          // What stays on screen moves by the scroll.
          final after = onScreen();
          for (final MapEntry(key: id, value: y) in before.entries) {
            if (y <= 0 || !after.containsKey(id)) continue;
            expect(
              after[id],
              closeTo(y - (to - offset), 1),
              reason: '${reason()}: $id',
            );
          }
        }
        await settle();
      case 3:
        final to = (random.nextDouble() * max).roundToDouble().clamp(0.0, max);
        log.add('jump to $to of $max');
        controller.jumpTo(to);
        await tester.pump();
        await settle();
        if ((to - offset).abs() >= _viewport.height &&
            to < controller.position.maxScrollExtent) {
          expect(controller.offset, closeTo(to, 1), reason: reason());
        }
      case 4:
        log.add('end of $max');
        controller.jumpTo(max);
        await tester.pump();
        await settle();
      case 5:
        dark = !dark;
        log.add('dark $dark');
        tester.binding.handleMemoryPressure();
        await tester.pumpWidget(app());
        await settle();
        expectInPlace();
      case 6:
        final index = random.nextInt(count);
        log.add('replace $index');
        messages[index] = write(index, step + 1);
        await tester.pumpWidget(app());
        await settle();
        if (before.isEmpty) break;
        final first = before.entries
            .reduce((a, b) => b.value < a.value ? b : a)
            .key;
        if (!first.startsWith('M${index}v')) expectInPlace();
      default:
        log.add('leave at $offset');
        await tester.pumpWidget(app(shown: false));
        await open();
        await settle();
        expectInPlace();
    }
    expect(tester.takeException(), isNull, reason: reason());
  }
  await tester.pumpWidget(const SizedBox());
}

/// What a page of the whole message (the box view) shows at [offset].
Future<_Reading> _boxReading(
  WidgetTester tester,
  String html,
  double offset,
  HtmlRenderConfig config,
) async {
  final controller = ScrollController(initialScrollOffset: offset);
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    _app(
      CustomScrollView(
        key: UniqueKey(),
        controller: controller,
        slivers: [
          SliverToBoxAdapter(
            child: HtmlEmailView(html: html, config: config),
          ),
        ],
      ),
    ),
  );
  await tester.pumpAndSettle();
  return _reading(tester)!;
}
