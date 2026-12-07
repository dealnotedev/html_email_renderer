import 'dart:convert';
import 'dart:typed_data';

import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:flutter_test/flutter_test.dart';

class _AttributeResolver extends DefaultHtmlImageResolver {
  @override
  HtmlImageResolution resolveRequest(HtmlImageRequest request) =>
      request.attributes['blocked'] == 'true'
      ? const HtmlImageResolution.blocked()
      : const HtmlImageResolution.unavailable();
}

void main() {
  test('one document reuses data URI providers and decoded bytes', () {
    final resolver = const DefaultHtmlImageResolver().forDocument();
    const uri = 'data:image/png;base64,AQID';
    final first = resolver
        .resolveRequest(const HtmlImageRequest(src: uri))
        .provider;
    expect(first, isNotNull);
    expect(
      identical(
        first,
        resolver.resolveRequest(const HtmlImageRequest(src: uri)).provider,
      ),
      isTrue,
    );
  });

  test('image cache evicts old entries at its entry limit', () {
    final resolver = const DefaultHtmlImageResolver().forDocument();
    String uri(int index) =>
        'data:image/png;base64,${base64Encode([index & 255, index >> 8])}';
    final first = resolver
        .resolveRequest(HtmlImageRequest(src: uri(0)))
        .provider;
    for (var i = 1; i <= 256; i++) {
      resolver.resolveRequest(HtmlImageRequest(src: uri(i)));
    }
    expect(
      identical(
        first,
        resolver.resolveRequest(HtmlImageRequest(src: uri(0))).provider,
      ),
      isFalse,
    );
  });

  test('image cache also bounds retained payload bytes', () {
    final resolver = const DefaultHtmlImageResolver().forDocument();
    String uri(int byte) =>
        'data:image/png;base64,${base64Encode(Uint8List(2 * 1024 * 1024)..fillRange(0, 2 * 1024 * 1024, byte))}';
    final a = uri(1);
    final first = resolver.resolveRequest(HtmlImageRequest(src: a)).provider;
    expect(first, isNotNull);
    expect(
      resolver.resolveRequest(HtmlImageRequest(src: uri(2))).hasImage,
      isTrue,
    );
    expect(
      identical(
        first,
        resolver.resolveRequest(HtmlImageRequest(src: a)).provider,
      ),
      isFalse,
    );
  });

  test('document caches do not share remote-image consent', () {
    final allowed = const DefaultHtmlImageResolver(
      allowRemoteImages: true,
    ).forDocument();
    final blocked = const DefaultHtmlImageResolver().forDocument();
    const uri = 'https://example.test/image.png';
    expect(
      allowed.resolveRequest(const HtmlImageRequest(src: uri)).hasImage,
      isTrue,
    );
    expect(
      blocked.resolveRequest(const HtmlImageRequest(src: uri)).blockedRemote,
      isTrue,
    );
  });

  test('custom resolvers retain attribute-dependent results', () {
    final source = _AttributeResolver();
    final resolver = source.forDocument();
    // A DefaultHtmlImageResolver subclass gets the per-document cache too;
    // its key is the whole request, attributes included.
    expect(identical(source, resolver), isFalse);
    expect(
      resolver
          .resolveRequest(
            const HtmlImageRequest(
              src: 'same',
              attributes: {'blocked': 'true'},
            ),
          )
          .blockedRemote,
      isTrue,
    );
    expect(
      resolver
          .resolveRequest(const HtmlImageRequest(src: 'same'))
          .blockedRemote,
      isFalse,
    );
  });

  test('non-base64 image data decodes binary percent escapes', () {
    const resolver = DefaultHtmlImageResolver(maxInlineImageBytes: 3);
    final result = resolver.resolveRequest(
      const HtmlImageRequest(src: 'data:image/png,%89%50%FF'),
    );
    // Inline images decode lazily, keyed by the URI text.
    final provider =
        (result.provider! as HtmlBoundedImage).imageProvider
            as HtmlDataUriImage;
    expect(decodeHtmlDataUri(provider.uri, provider.maxBytes), [
      0x89,
      0x50,
      0xff,
    ]);
    expect(
      resolver
          .resolveRequest(
            const HtmlImageRequest(src: 'data:image/png,%89%50%FF%01'),
          )
          .hasImage,
      isFalse,
    );
  });
}
