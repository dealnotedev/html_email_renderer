import 'package:html_email_renderer/html_email_renderer.dart'
    show HtmlNormalizedUrl;

final _thisMessage = Uri.parse('thismessage:/');

/// One lookup key for a MIME resource or a URL referencing it. Relative
/// locations without an HTTP base remain local to the message.
String? mimeLocationKey(String raw, Uri? base) {
  final value = HtmlNormalizedUrl.parse(raw);
  if (value.isEmpty || value.isFragment) return null;
  final url = value.resolveAgainst(base ?? _thisMessage).uri;
  return url?.removeFragment().normalizePath().toString();
}
