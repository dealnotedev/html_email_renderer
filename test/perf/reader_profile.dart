// Opt-in measurements. Run this file alone on an idle host.
// The Flutter test engine uses debug builds and no device raster thread.
@Tags(['perf'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import '../support/hosts.dart';
import '../support/synthetic_emails.dart';

const _width = 375.0;
const _height = 600.0;

int _percentile(List<int> samples, double fraction) {
  final sorted = samples.toList()..sort();
  return sorted[(sorted.length * fraction).ceil() - 1];
}

void main() {
  final results = <Map<String, Object?>>[];
  for (final (name, html) in [
    ('digest', syntheticWrappedDigest(400)),
    ('fixed', syntheticFixedBlocks(5000)),
    ('thread', syntheticThread(5000)),
  ]) {
    testWidgets(name, (tester) async {
      await tester.binding.setSurfaceSize(const Size(_width, _height));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final open = <int>[];
      final build = <int>[];
      HtmlRenderReport? report;
      HtmlMemoryUsage? usage;
      final controller = HtmlEmailController();
      final scroll = ScrollController();
      addTearDown(controller.dispose);
      addTearDown(scroll.dispose);

      for (var i = 0; i <= 5; i++) {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        report = null;
        usage = null;
        final host = htmlEmailTestHost(
          HtmlEmailScrollView(
            html: html,
            controller: controller,
            scrollController: scroll,
            config: HtmlRenderConfig(
              onRenderReport: (value) => report = value,
              memoryBudget: HtmlMemoryBudget(onUsage: (value) => usage = value),
            ),
          ),
          width: _width,
          scrollable: false,
        );
        final timer = Stopwatch()..start();
        await tester.pumpWidget(host);
        timer.stop();
        await tester.pumpAndSettle();
        expect(report?.outcome, HtmlRenderOutcome.rendered);
        expect(report?.isPartial, isFalse);
        if (i > 0) {
          open.add(timer.elapsedMicroseconds);
          build.add(report!.timings.build.inMicroseconds);
        }
      }
      final result = <String, Object?>{
        'scenario': name,
        'width': _width,
        'height': _height,
        'openUs': _percentile(open, .5),
        'samplesUs': open,
        'buildUs': _percentile(build, .5),
        'chunks': report!.chunkCount,
        'reason': report!.singleChunkReason?.name,
        'renderObjects': tester.allRenderObjects.length,
        'paragraphs': find
            .byType(RichText, skipOffstage: false)
            .evaluate()
            .length,
        'initialAlive': usage?.aliveChunks,
      };
      if (name == 'thread') {
        for (final search in [false, true]) {
          scroll.jumpTo(0);
          if (search) {
            final match = await controller.find('paragraph');
            expect(match.matchCount, greaterThan(4000));
          }
          await tester.pumpAndSettle();
          final samples = <int>[];
          var peakCached = 0;
          for (var frame = 0; frame < 70; frame++) {
            final timer = Stopwatch()..start();
            scroll.jumpTo(scroll.offset + 120);
            await tester.pump(const Duration(milliseconds: 16));
            timer.stop();
            if (frame >= 10) samples.add(timer.elapsedMicroseconds);
            final cached = usage!.cachedChunks;
            if (cached > peakCached) peakCached = cached;
          }
          final metric = search ? 'search' : 'scroll';
          result[metric] = {
            'medianUs': _percentile(samples, .5),
            'p95Us': _percentile(samples, .95),
            'peakCached': peakCached,
            'samplesUs': samples,
          };
        }
      }
      expect(tester.takeException(), isNull);
      results.add(result);
      await tester.pumpWidget(const SizedBox());
    });
  }
  tearDownAll(() {
    if (results.isEmpty) return;
    final file = File('build/reader-profile.json');
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));
  });
}
