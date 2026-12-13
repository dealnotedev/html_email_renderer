import 'dart:ui' show TextDirection;

/// Mappings for the renderer's horizontal writing mode. Sizes and block
/// edges are known while parsing, even when direction is inherited.
abstract final class CssLogicalProperties {
  static String physical(String property) => switch (property) {
    'inline-size' => 'width',
    'min-inline-size' => 'min-width',
    'max-inline-size' => 'max-width',
    'block-size' => 'height',
    'min-block-size' => 'min-height',
    'max-block-size' => 'max-height',
    'margin-block-start' => 'margin-top',
    'margin-block-end' => 'margin-bottom',
    'padding-block-start' => 'padding-top',
    'padding-block-end' => 'padding-bottom',
    'border-block-start-width' => 'border-top-width',
    'border-block-end-width' => 'border-bottom-width',
    'border-block-start-style' => 'border-top-style',
    'border-block-end-style' => 'border-bottom-style',
    'border-block-start-color' => 'border-top-color',
    'border-block-end-color' => 'border-bottom-color',
    _ => property,
  };

  // Each pair holds the LTR and RTL names of one inline edge.
  static const _inline = {
    'margin-inline-start': ('margin-left', 'margin-right'),
    'margin-inline-end': ('margin-right', 'margin-left'),
    'padding-inline-start': ('padding-left', 'padding-right'),
    'padding-inline-end': ('padding-right', 'padding-left'),
    'border-inline-start-width': ('border-left-width', 'border-right-width'),
    'border-inline-end-width': ('border-right-width', 'border-left-width'),
    'border-inline-start-style': ('border-left-style', 'border-right-style'),
    'border-inline-end-style': ('border-right-style', 'border-left-style'),
    'border-inline-start-color': ('border-left-color', 'border-right-color'),
    'border-inline-end-color': ('border-right-color', 'border-left-color'),
  };

  /// Bound the number of lookups even for large custom property scopes.
  static bool hasInlineEdges(Map<String, String> values) =>
      values.isNotEmpty &&
      (values.length < _inline.length
          ? values.keys.any(_inline.containsKey)
          : _inline.keys.any(values.containsKey));

  static String inlineEdge(String property, TextDirection direction) {
    final pair = _inline[property];
    if (pair == null) return property;
    return direction == TextDirection.rtl ? pair.$2 : pair.$1;
  }
}
