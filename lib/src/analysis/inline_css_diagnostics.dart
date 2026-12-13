import 'package:html/dom.dart' as dom;

import '../css/css_parser.dart';
import '../parsing/html_email_parser.dart';

/// Counts ignored declarations in the sanitized body's style attributes.
/// Analysis supplies its existing DOM walk. A render report can collect
/// these facts without resolving styles or building offscreen chunks.
final class InlineCssDiagnostics {
  InlineCssDiagnostics._();

  static final _features = Expando<List<HtmlUnsupportedFeature>>();

  /// An existing DOM walk only needs to collect styles on the first pass.
  static InlineCssDiagnostics? start(ParsedEmail email) =>
      _features[email] == null ? InlineCssDiagnostics._() : null;

  /// Only the bounded result stays with the parsed document. Its counts
  /// are independent of the viewport, theme and order of chunk creation.
  static List<HtmlUnsupportedFeature> forDocument(
    ParsedEmail email, {
    InlineCssDiagnostics? collected,
  }) {
    final cached = _features[email];
    if (cached != null) return cached;
    if (collected == null) {
      collected = InlineCssDiagnostics._();
      final pending = <dom.Element>[email.root];
      while (pending.isNotEmpty) {
        final element = pending.removeLast();
        collected.visit(element);
        pending.addAll(element.children);
      }
    }
    return _features[email] = collected._merge(email.facts.unsupportedFeatures);
  }

  // Parse the same declarations once even in a long table of equal cells.
  final _occurrences = <String, int>{};

  void visit(dom.Element element) {
    final style = element.attributes['style'];
    if (style == null || style.isEmpty) return;
    _occurrences[style] = (_occurrences[style] ?? 0) + 1;
  }

  List<HtmlUnsupportedFeature> _merge(List<HtmlUnsupportedFeature> authored) {
    if (_occurrences.isEmpty) return authored;
    final counts = <(HtmlUnsupportedFeatureKind, String), int>{
      for (final feature in authored)
        (feature.kind, feature.name): feature.count,
    };
    void add(
      HtmlUnsupportedFeatureKind kind,
      Map<String, int> entries,
      int times,
    ) {
      for (final MapEntry(:key, :value) in entries.entries) {
        counts[(kind, key)] = (counts[(kind, key)] ?? 0) + value * times;
      }
    }

    for (final MapEntry(key: style, value: times) in _occurrences.entries) {
      final diagnostics = CssParseDiagnostics();
      CssParser.parseInlineDeclarations(style, diagnostics: diagnostics);
      add(
        HtmlUnsupportedFeatureKind.cssProperty,
        diagnostics.unknownProperties,
        times,
      );
      add(
        HtmlUnsupportedFeatureKind.cssValue,
        diagnostics.rejectedValues,
        times,
      );
    }
    return HtmlUnsupportedFeature.listOf(counts);
  }
}
