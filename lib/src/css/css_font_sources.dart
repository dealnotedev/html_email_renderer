import 'css_tokenizer.dart';
import 'css_values.dart';

/// The source grammar shared by CSS diagnostics, analysis and font loading.
abstract final class CssFontSources {
  /// URL candidates, in source order. With [includeUnsupported], a URL
  /// followed by unsupported syntax is retained with an empty format.
  static Iterable<({String source, String? format})> parse(
    String value, {
    bool includeUnsupported = false,
  }) sync* {
    for (final group in CssValues.commaGroups(value)) {
      if (group.isEmpty) continue;
      final url = _url(group.first);
      if (url == null || url.isEmpty) continue;
      String? format;
      if (group.length > 1) {
        final hint = group[1];
        if (group.length == 2 &&
            hint is CssFunction &&
            cssEqualsIgnoreCase(hint.name, 'format')) {
          format = _argument(hint)?.toLowerCase();
        }
        if (format == null) {
          if (!includeUnsupported) continue;
          format = '';
        }
      }
      yield (source: url, format: format);
    }
  }

  /// A static check can allow compressed sources even when a particular
  /// platform cannot load them.
  static bool supportsFormat(String? hint, {required bool compressed}) {
    if (hint == null) return true;
    final format = hint.endsWith('-variations')
        ? hint.substring(0, hint.length - '-variations'.length)
        : hint;
    return switch (format) {
      'truetype' || 'opentype' || 'collection' => true,
      'woff' || 'woff2' => compressed,
      _ => false,
    };
  }

  static String? _url(CssComponentValue item) => switch (item) {
    CssUrlToken(:final value) => value,
    CssFunction(:final name) when cssEqualsIgnoreCase(name, 'url') => _argument(
      item,
    ),
    _ => null,
  };

  static String? _argument(CssFunction function) {
    final values = function.arguments.where(
      (item) => !CssValues.isWhitespace(item),
    );
    if (values.length != 1) return null;
    return switch (values.single) {
      CssStringToken(:final value) => value,
      CssIdentToken(:final value) => value,
      _ => null,
    };
  }
}
