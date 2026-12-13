import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

String _html(String source) =>
    '<style>@font-face{font-family:Brand;src:$source}'
    'p{font-family:Brand}</style><p>ABC</p>';

class _NeverRewrite extends HtmlImageUrlRewriter {
  const _NeverRewrite();

  @override
  Uri? rewrite(Uri source, HtmlImageRequest request) =>
      fail('the static policy check invoked the host rewriter');
}

class _CustomResolver extends HtmlImageResolver {
  const _CustomResolver();

  @override
  HtmlImageResolution resolveRequest(HtmlImageRequest request) =>
      fail('analysis invoked a host resolver');
}

void main() {
  test(
    'a matching remote font is a candidate only with an opted-in loader',
    () async {
      final html = _html(
        'url(https://fonts.example.test/brand.ttf) format("truetype")',
      );
      final disabled = analyzeHtmlEmail(html);
      expect(disabled.hasRemoteContent, isFalse);
      expect(
        disabled.resources.single.fontStatusFor(HtmlRemoteImagePolicy.allowAll),
        HtmlFontSourceStatus.loaderDisabled,
      );
      final port = ReceivePort();
      addTearDown(port.close);
      final config = HtmlRenderConfig(
        fontLoader: (_) async {
          port.sendPort.send('unexpected loader call');
          fail('analysis called the loader');
        },
      );
      final analysis = analyzeHtmlEmail(html, config: config);
      expect(analysis.resources.single.rendererLoads, isTrue);
      expect(analysis.hasRemoteContent, isTrue);
      expect(await analyzeHtmlEmailInIsolate(html, config: config), analysis);
    },
  );

  test(
    'font policy can be checked after analysis without running host code',
    () {
      final analysis = analyzeHtmlEmail(
        '${_html('url(https://fonts.example.test/brand.ttf)')}'
        '<img src="https://images.example.test/logo.png">',
        config: HtmlRenderConfig(fontLoader: (_) async => null),
      );
      final [font, image] = analysis.resources;
      expect(font.fontStatus, HtmlFontSourceStatus.requiresPolicy);
      expect(
        font.fontStatusFor(HtmlRemoteImagePolicy.block),
        HtmlFontSourceStatus.blocked,
      );
      expect(
        font.fontStatusFor(HtmlRemoteImagePolicy.allowAll),
        HtmlFontSourceStatus.eligible,
      );
      expect(
        font.fontStatusFor(
          HtmlRemoteImagePolicy.allowAll.copyWith(
            blockedHosts: {'example.test'},
            urlRewriter: const _NeverRewrite(),
          ),
        ),
        HtmlFontSourceStatus.blocked,
      );
      expect(
        font.fontStatusFor(
          HtmlRemoteImagePolicy.allowAll.copyWith(
            urlRewriter: const _NeverRewrite(),
          ),
        ),
        HtmlFontSourceStatus.requiresRewrite,
      );
      expect(image.fontStatusFor(HtmlRemoteImagePolicy.block), isNull);
      expect(image.rendererLoads, isTrue);
    },
  );

  test('font policy evaluates the resolved IPv6 address', () {
    final result = analyzeHtmlEmail(
      _html(
        'url("https://[2001:db8::1]/font.ttf"), url("https://[::1]/font.ttf")',
      ),
      config: HtmlRenderConfig(fontLoader: (_) async => null),
    );
    final [public, loopback] = result.resources;
    expect(
      public.fontStatusFor(HtmlRemoteImagePolicy.allowAll),
      HtmlFontSourceStatus.eligible,
    );
    expect(public.uri, Uri.parse('https://[2001:db8::1]/font.ttf'));
    expect(
      loopback.fontStatusFor(HtmlRemoteImagePolicy.allowAll),
      HtmlFontSourceStatus.blocked,
    );
  });

  test('font candidates respect media, family and unicode range', () {
    const html =
        '<style>@media (min-width: 500px) {'
        '@font-face{font-family:Brand;src:url(//fonts.example.test/brand.ttf)}}'
        '@font-face{font-family:Unused;src:url(cid:unused)}'
        '@font-face{font-family:Brand;src:url(cid:emoji);unicode-range:U+1F6??}'
        'p{font-family:Brand}</style><p>ABC</p>';
    final config = HtmlRenderConfig(fontLoader: (_) async => null);
    final small = analyzeHtmlEmail(
      html,
      config: config,
      options: const HtmlAnalysisOptions(width: 360),
    );
    expect(small.hasRemoteContent, isFalse);
    expect(
      small.resources.map((r) => r.fontStatus),
      everyElement(HtmlFontSourceStatus.inactive),
    );
    final large = analyzeHtmlEmail(html, config: config);
    expect(large.resources.map((r) => r.fontStatus), [
      HtmlFontSourceStatus.requiresPolicy,
      HtmlFontSourceStatus.inactive,
      HtmlFontSourceStatus.inactive,
    ]);
  });

  test('font content IDs preserve escaped spaces in the attachment key', () {
    final result = analyzeHtmlEmail(
      _html('url(cid:%20logo%20), url(cid:%3Cbrand%3E)'),
      config: HtmlRenderConfig(fontLoader: (_) async => null),
    );
    expect(result.resources.map((r) => r.contentId), [' logo ', 'brand']);
  });

  test('an invalid CID does not discard a later valid alternative', () {
    final result = analyzeHtmlEmail(
      _html('url(cid:%ff),url(cid:),url(cid:valid)'),
      config: HtmlRenderConfig(fontLoader: (_) async => null),
    );
    expect(result.resources.map((r) => r.fontStatus), [
      HtmlFontSourceStatus.unsupported,
      HtmlFontSourceStatus.unsupported,
      HtmlFontSourceStatus.eligible,
    ]);
  });

  test(
    'the per-message face limit leaves extra sources visible but inactive',
    () {
      final faces = List.generate(
        HtmlFontRequest.maxFacesPerMessage + 1,
        (i) => '@font-face{font-family:Brand;src:url(cid:f$i)}',
      ).join();
      final result = analyzeHtmlEmail(
        '<style>${faces}p{font-family:Brand}</style><p>A</p>',
        config: HtmlRenderConfig(fontLoader: (_) async => null),
      );
      expect(
        result.resources.where((r) => r.rendererLoads),
        hasLength(HtmlFontRequest.maxFacesPerMessage),
      );
      expect(result.resources.last.fontStatus, HtmlFontSourceStatus.inactive);
    },
  );

  test('only valid font alternatives are eligible under a given policy', () {
    final analysis = analyzeHtmlEmail(
      _html(
        'local("Brand"), url(brand.ttf), url(ftp://fonts.example.test/file.ttf), '
        'url(cid:font) format("svg"), url(cid:wrong) format("truetype") tech(color), '
        'url(data:font/ttf;base64,AAAA) format("truetype"), url(cid:main), '
        'url(https://127.0.0.1/file.ttf), url(https://fonts.example.test:25/file.ttf)',
      ),
      config: HtmlRenderConfig(fontLoader: (_) async => null),
    );
    final resources = analysis.resources;
    expect(resources.where((r) => r.isLikelyTracker), isEmpty);
    expect(
      resources.map((r) => r.fontStatusFor(HtmlRemoteImagePolicy.allowAll)),
      [
        HtmlFontSourceStatus.unsupported,
        HtmlFontSourceStatus.unsupported,
        HtmlFontSourceStatus.unsupported,
        HtmlFontSourceStatus.unsupported,
        HtmlFontSourceStatus.eligible,
        HtmlFontSourceStatus.eligible,
        HtmlFontSourceStatus.blocked,
        HtmlFontSourceStatus.blocked,
      ],
    );
    expect(resources[4].url, 'data:font/ttf;base64');
    expect(resources[5].contentId, 'main');
    expect(resources.take(4).any((r) => r.rendererLoads), isFalse);
  });

  test(
    'analysis follows the caller platform for compressed font hints',
    () async {
      final html = _html('url(cid:compressed) format("woff2")');
      final config = HtmlRenderConfig(fontLoader: (_) async => null);
      final previous = debugDefaultTargetPlatformOverride;
      addTearDown(() => debugDefaultTargetPlatformOverride = previous);
      for (final target in [TargetPlatform.windows, TargetPlatform.android]) {
        debugDefaultTargetPlatformOverride = target;
        final result = analyzeHtmlEmail(html, config: config);
        expect(
          result.resources.single.rendererLoads,
          kIsWeb || target == TargetPlatform.android,
        );
        expect(await analyzeHtmlEmailInIsolate(html, config: config), result);
        final prepared = await prepareHtmlEmail(
          html,
          config: config,
          analyze: true,
        );
        expect(prepared.analysis, result);
      }
    },
  );

  test(
    'only the default resolver supports remote fonts and a fallback base',
    () async {
      final html = _html(
        'url(brand.ttf), url(https://fonts.example.test/brand.ttf), url(cid:local)',
      );
      final config = HtmlRenderConfig(
        imageResolver: DefaultHtmlImageResolver(
          baseUri: Uri.parse('https://fonts.example.test/app/'),
        ),
        fontLoader: (_) async => null,
      );
      final result = analyzeHtmlEmail(html, config: config);
      expect(
        result.resources.first.url,
        'https://fonts.example.test/app/brand.ttf',
      );
      expect(
        result.resources.first.fontStatus,
        HtmlFontSourceStatus.requiresPolicy,
      );
      expect(await analyzeHtmlEmailInIsolate(html, config: config), result);
      expect(
        (await prepareHtmlEmail(html, config: config, analyze: true)).analysis,
        result,
      );
      final custom = config.copyWith(imageResolver: const _CustomResolver());
      final analysis = analyzeHtmlEmail(html, config: custom);
      expect(analysis.resources.map((r) => r.rendererLoads), [
        false,
        false,
        true,
      ]);
      expect(await analyzeHtmlEmailInIsolate(html, config: custom), analysis);
    },
  );
}
