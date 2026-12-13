import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import 'support/hosts.dart';
import 'support/test_images.dart';

const _bytes = 320 * 240 * 4;

Future<String> _banner(int index) async {
  final image = await solidImage(
    Color(0xff115533 + index * 0x060301),
    width: 320,
    height: 240,
  );
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final png = base64Encode(bytes!.buffer.asUint8List());
    return '<img style="display:block" width="320" height="240" '
        'src="data:image/png;base64,$png">';
  } finally {
    image.dispose();
  }
}

void main() {
  late String html;
  setUpAll(() async {
    html = [for (var i = 0; i < 12; i++) await _banner(i)].join();
  });

  setUp(() {
    final cache = PaintingBinding.instance.imageCache;
    cache
      ..clear()
      ..clearLiveImages();
    addTearDown(cache.clear);
  });

  Future<ScrollPosition> open(
    WidgetTester tester, {
    required bool sliver,
    required int count,
    HtmlImageReportCallback? onReport,
  }) async {
    await tester.binding.setSurfaceSize(const Size(320, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final config = HtmlRenderConfig(
      overflow: HtmlOverflowStrategy.fitToWidth,
      imageLoading: HtmlImageLoading(maxDecodedBytes: count * _bytes),
      onImageReport: onReport,
    );
    await tester.pumpWidget(
      htmlEmailTestHost(
        sliver
            ? HtmlEmailScrollView(html: html, config: config)
            : HtmlEmailView(html: html, config: config),
        width: 320,
        scrollable: !sliver,
      ),
    );
    await settle(tester, frames: 32);
    return Scrollable.of(
      tester.element(find.byType(RawImage).first),
      axis: Axis.vertical,
    ).position;
  }

  List<int> decoded(WidgetTester tester) => [
    for (final (index, image)
        in tester.widgetList<RawImage>(find.byType(RawImage)).indexed)
      if (image.image != null) index,
  ];

  Future<void> closeReader(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    final cache = PaintingBinding.instance.imageCache;
    expect(cache.liveImageCount, 0);
    // Flutter drops the cache's keep-alive handles after the next frame.
    cache.clear();
    await tester.pump();
  }

  for (final sliver in [false, true]) {
    final reader = sliver ? 'HtmlEmailScrollView' : 'HtmlEmailView';
    testWidgets(
      '$reader keeps the same budget when reopening a cached newsletter',
      (tester) async {
        await open(tester, sliver: sliver, count: 3);
        expect(decoded(tester), [0, 1, 2]);
        await tester.pumpWidget(const SizedBox.shrink());
        await open(tester, sliver: sliver, count: 3);
        expect(decoded(tester), [0, 1, 2]);
        await closeReader(tester);
      },
    );
    testWidgets(
      '$reader avoids decoding evicted banners again on small scrolls',
      (tester) async {
        HtmlImageReport? report;
        final scroll = await open(
          tester,
          sliver: sliver,
          count: 3,
          onReport: (value) => report = value,
        );
        final cache = PaintingBinding.instance.imageCache;
        expect(report?.decodedBytes, 3 * _bytes);
        expect(cache.liveImageCount, 3);
        // Simulate LRU entries being reclaimed by the rest of the application.
        // The three visible banners still have live listeners.
        cache.clear();
        scroll.jumpTo(1);
        await settle(tester, frames: 24);
        expect(report?.decodedBytes, 3 * _bytes);
        expect(cache.currentSizeBytes, 0);

        // A new visible frame takes precedence even if that exceeds the cap.
        scroll.jumpTo(125);
        await settle(tester, frames: 20);
        expect(decoded(tester), [0, 1, 2, 3]);
        expect(report?.decodedBytes, 4 * _bytes);
        expect(cache.currentSizeBytes, _bytes);
        scroll.jumpTo(241);
        await settle(tester);
        expect(decoded(tester), [1, 2, 3]);
        await closeReader(tester);
      },
    );

    testWidgets(
      '$reader gives spare memory to the nearest banner after a reversal',
      (tester) async {
        final scroll = await open(tester, sliver: sliver, count: 4);
        expect(decoded(tester), [0, 1, 2, 3]);
        // At 355 px, banner 4 starts just 5 px below the viewport. At 249
        // px, banner 0 ends just 9 px above it. Neither one is visible.
        scroll.jumpTo(355);
        await settle(tester, frames: 20);
        expect(decoded(tester), [1, 2, 3, 4]);
        scroll.jumpTo(249);
        await settle(tester, frames: 20);
        expect(decoded(tester), [0, 1, 2, 3]);
        await closeReader(tester);
      },
    );
  }
}
