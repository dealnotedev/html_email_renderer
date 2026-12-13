import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';
import 'package:material_ui/material_ui.dart';

import 'geometry.dart';
import 'links.dart';

/// Test font loaded once before the first corpus case.
const corpusFont = 'ReaderCorpusRoboto';

/// Measure a single message, using the MIME companion's normal view and
/// keeping URLs in memory only for the duration of this case.
Future<Map<String, Object>> auditMessage(
  WidgetTester tester,
  MimeEmail email, {
  required int width,
  int textScale = 1,
}) async {
  final result = <String, Object>{
    'width': width,
    'textScale': textScale,
    'body': email.bodyKind.name,
    'mimeWarnings': email.warnings.length,
  };
  final issues = <String>[];
  final controller = HtmlEmailController();
  final taps = <String>[];
  HtmlRenderReport? report;
  var images = HtmlImageReport.empty;
  final view = email.toHtmlEmailView(
    controller: controller,
    config: HtmlRenderConfig(
      defaultFontFamily: corpusFont,
      fontFamilyFallback: const [corpusFont],
      userStyleSheet: '* {font-family: $corpusFont !important}',
      overflow: HtmlOverflowStrategy.fitToWidth,
      colorMode: HtmlEmailColorMode.original,
      selection: const HtmlSelectionConfig(enabled: false),
      links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
      onRenderReport: (value) => report = value,
      onImageReport: (value) => images = value,
    ),
  );
  if (view == null) {
    controller.dispose();
    return {
      ...result,
      'outcome': 'noBody',
      'issues': ['noBody'],
    };
  }
  final size = Size(width.toDouble(), 480);
  try {
    await tester.binding.setSurfaceSize(size);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(textScale.toDouble()),
            ),
            child: SingleChildScrollView(child: view),
          ),
        ),
      ),
    );
    await tester.pump();
    // Real decodes run outside the widget test's fake clock. Keep animated
    // images from making an unbounded pumpAndSettle part of a batch.
    for (var i = 0; images.pendingImages > 0 && i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    final layout = report;
    final outcome = layout?.outcome.name ?? 'noReport';
    result['outcome'] = outcome;
    if (layout == null || layout.outcome != HtmlRenderOutcome.rendered) {
      return {
        ...result,
        'issues': [outcome],
      };
    }
    final options = HtmlAnalysisOptions(
      width: layout.layoutWidth ?? size.width,
    );
    final plain = email.plainText;
    final analysis = email.html != null
        ? analyzeHtmlEmail(email.html!, config: view.config, options: options)
        : analyzeParsedEmail(
            parsePlainTextEmail(
              plain!.text,
              format: plain.format,
              delSp: plain.delSp,
            ),
            config: view.config,
            options: options,
          );
    final geometry = inspectGeometry(
      Offset.zero & size,
      tester.renderObjectList<RenderParagraph>(find.byType(RichText)),
    );
    final links = await inspectLinks(tester, controller, taps, analysis.links);
    final overflow = layout.fitOverflow.horizontal;
    final words = geometry['words']!;
    if (layout.isPartial) issues.add('partial');
    if (layout.limitsApplied.isNotEmpty) issues.add('limit');
    if (analysis.failure != null || analysis.rejectedBy != null) {
      issues.add('analysis');
    }
    if (words == 0) {
      final onlyImages =
          analysis.plainText.trim().isEmpty &&
          (images.hasBlockedRemoteContent ||
              images.loadedImages > 0 ||
              images.pendingImages > 0);
      issues.add(onlyImages ? 'imagesOnly' : 'blank');
    }
    if (layout.fitScale < .75) issues.add('shrink');
    if (overflow > 1) issues.add('pan');
    if (geometry['tiny']! > 0 && geometry['tiny']! * 4 >= words) {
      issues.add('tiny');
    }
    if (geometry['largestGap']! >= size.height) issues.add('gap');
    for (final key in [
      'clipped',
      'overlaps',
      'linksMissing',
      'linksUnreachable',
      'linksWrongTarget',
    ]) {
      if ((links[key] ?? geometry[key]!) > 0) issues.add(key);
    }
    return {
      ...result,
      ...geometry,
      ...links,
      'fitPercent': (layout.fitScale * 100).round(),
      'panPx': overflow.ceil(),
      'blockedImages': images.blockedImages,
      'blockedTrackers': images.blockedTrackers,
      'missingCids': images.missingAttachments.length,
      'loadedImages': images.loadedImages,
      'failedImages': images.failedImages,
      'pendingImages': images.pendingImages,
      'wordHtml': analysis.facts.isWordHtml,
      'mso': analysis.facts.hasMsoConditionalComments,
      'vml': analysis.facts.hasVml,
      'issues': issues,
    };
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    await tester.binding.setSurfaceSize(null);
  }
}
