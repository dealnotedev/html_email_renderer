import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../config/html_color_transform.dart';
import 'css_background_values.dart';
import 'html_style.dart';

/// The part of an element's background that `background-clip: text` paints
/// through its text: the layers and, when the bottom layer is clipped so,
/// the background colour.
///
/// The box painters draw it behind the text, which covers it where its own
/// colour is opaque. Where that is not possible (a table row, a box past
/// the nesting budget) or not wanted (high contrast, a gradient that would
/// be hard to read on an adapted canvas), [solid] gives the text one of its
/// colours instead, so transparent text never disappears with it.
@immutable
final class CssTextBackground {
  const CssTextBackground._({
    required this.color,
    required this.gradients,
    required this.hasImage,
  });

  /// The background colour painted through the text, or null.
  final Color? color;

  /// The gradients painted through the text, top layer first.
  final List<CssGradient> gradients;

  /// Whether a URL image is painted through the text.
  final bool hasImage;

  /// The background [style] paints through its text, or null for none.
  static CssTextBackground? of(HtmlStyle style) {
    final layers = _layersOf(style);
    if (layers == null) return null;
    final color = style.backgroundColor;
    final clipsColor =
        layers.last.clip == CssBackgroundBox.text &&
        color != null &&
        color.a > 0;
    final images = [
      for (final layer in layers)
        if (layer.clip == CssBackgroundBox.text) ?layer.image,
    ];
    if (!clipsColor && images.isEmpty) return null;
    return CssTextBackground._(
      color: clipsColor ? color : null,
      gradients: List.unmodifiable(images.whereType<CssGradient>()),
      hasImage: images.any((image) => image is CssUrlImage),
    );
  }

  /// Whether [style] paints nothing of its background outside its text.
  static bool clipsWhole(HtmlStyle style) {
    final layers = _layersOf(style);
    return layers != null &&
        layers.every(
          (layer) =>
              layer.clip == CssBackgroundBox.text ||
              (layer.image == null && !identical(layer, layers.last)),
        );
  }

  /// The background layers of [style] when one is clipped to the text (one
  /// layer without an image for only a background colour), else null.
  static List<CssBackgroundLayer>? _layersOf(HtmlStyle style) {
    final lists = style.backgroundLayers;
    if (lists == null ||
        !(lists.clips?.contains(CssBackgroundBox.text) ?? false)) {
      return null;
    }
    final legacy = style.backgroundImage;
    final images =
        lists.images ?? [if (legacy != null) CssUrlImage(legacy) else null];
    return lists.layers(images.isEmpty ? const [null] : images);
  }

  /// The colours painted through the text.
  Iterable<Color> get colors => [
    for (final gradient in gradients) ...gradient.colors,
    ?color,
  ];

  /// The colour of [colors], passed through [adapt], that reads best on
  /// [backdrop], or null without a visible one (only an image).
  Color? _readableColorOn(Color backdrop, Color Function(Color color) adapt) {
    Color? best;
    var contrast = 0.0;
    for (final color in colors) {
      if (color.a == 0) continue;
      final own = adapt(color);
      final ratio = HtmlOklabColorTransform.contrast(own, backdrop);
      if (ratio > contrast) {
        best = own;
        contrast = ratio;
      }
    }
    return best;
  }

  /// [style], a style with a background clipped to its text, without that
  /// background and with its transparent text in one solid colour: the one
  /// of this background that reads best on [backdrop], passed through
  /// [adapt] and raised to [contrast]. Transparent text of descendants
  /// takes the colour too ([HtmlStyle.solidTextColor]).
  HtmlStyle solid(
    HtmlStyle style, {
    required Color backdrop,
    double contrast = 1,
    Color Function(Color color) adapt = _unchanged,
  }) {
    final color = _reach(
      // Opaque: text translucent like its gradient would be harder to read.
      Color.alphaBlend(
        _readableColorOn(backdrop, adapt) ??
            substituteColor(style.color, backdrop),
        backdrop,
      ),
      backdrop,
      contrast,
    );
    return drawTransparentText(
      _without(style).merge(HtmlStyle(solidTextColor: color)),
      color,
    );
  }

  static Color _unchanged(Color color) => color;

  /// [color], raised to [contrast] on [backdrop] when it has less.
  static Color _reach(Color color, Color backdrop, double contrast) =>
      HtmlOklabColorTransform.contrast(color, backdrop) >= contrast
      ? color
      : htmlRaiseColorContrast(color, backdrop, contrast);

  /// The colour that stands for an image painted through text on
  /// [backdrop] while it is not there: the text's CSS [color] when it can
  /// be seen, else black or white.
  static Color substituteColor(Color? color, Color backdrop) =>
      color != null &&
          color.a > 0 &&
          HtmlOklabColorTransform.contrast(color, backdrop) >= 1.2
      ? color
      : backdrop.computeLuminance() > 0.18
      ? const Color(0xff000000)
      : const Color(0xffffffff);

  /// [style] with its text in [color] where its own colour is (all but)
  /// transparent.
  static HtmlStyle drawTransparentText(HtmlStyle style, Color color) {
    if ((style.textColor?.a ?? 1) > 0.1) return style;
    // The property the text was transparent by, so that a descendant's own
    // `color` still wins over an inherited one.
    return style.merge(
      style.textFillColor != null
          ? HtmlStyle(textFillColor: color)
          : HtmlStyle(color: color),
    );
  }

  /// [style] without what it paints through its text.
  static HtmlStyle _without(HtmlStyle style) {
    final layers = _layersOf(style)!;
    final kept = [
      for (final layer in layers)
        if (layer.clip != CssBackgroundBox.text) layer,
    ];
    final images = kept.any((layer) => layer.image != null);
    return style.merge(
      HtmlStyle(
        resets: {
          if (layers.last.clip == CssBackgroundBox.text) 'background-color',
          if (!images) 'background-image',
        },
        backgroundImage: images ? style.backgroundImage : null,
        backgroundLayers: CssBackgroundLayers(
          images: images ? [for (final layer in kept) layer.image] : null,
          positions: [
            for (final layer in kept) layer.position,
            if (kept.isEmpty) CssBackgroundPosition.topLeft,
          ],
          sizes: [
            for (final layer in kept) layer.size,
            if (kept.isEmpty) CssBackgroundSize.auto,
          ],
          repeats: [
            for (final layer in kept) layer.repeat,
            if (kept.isEmpty) CssBackgroundRepeatStyle.repeat,
          ],
          origins: [
            for (final layer in kept) layer.origin,
            if (kept.isEmpty) CssBackgroundBox.paddingBox,
          ],
          clips: [
            for (final layer in kept) layer.clip,
            if (kept.isEmpty) CssBackgroundBox.borderBox,
          ],
        ),
      ),
    );
  }

  /// [style] with this background (its own, or that of its original
  /// presentation) painted through its text, adapted like text on
  /// [backdrop]: every colour passed through [adapt] and raised until it,
  /// and the colours gradients mix between their stops, reach [contrast].
  /// Null when a gradient cannot or has too many stops to tell, or when an
  /// image is painted through the text.
  HtmlStyle? adapted(
    HtmlStyle style, {
    required Color backdrop,
    required double contrast,
    required Color Function(Color color) adapt,
  }) {
    if (hasImage) return null;
    final originals = gradients.iterator;
    final images = <CssImage?>[];
    for (final layer in _layersOf(style)!) {
      if (layer.clip != CssBackgroundBox.text || layer.image == null) {
        images.add(layer.image);
        continue;
      }
      if (!originals.moveNext() ||
          originals.current.stops.length > _maxCheckedStops) {
        return null;
      }
      CssGradient? result;
      // Two readable stops may mix to a darker colour between them (red and
      // blue): lighter stops raise the middle too.
      for (final boost in const [1.0, 1.25, 1.6, 2.0]) {
        final mapped = originals.current.mapColors(
          (color) => _reach(adapt(color), backdrop, contrast * boost),
        );
        if (_reaches(mapped, backdrop, contrast)) {
          result = mapped;
          break;
        }
      }
      if (result == null) return null;
      images.add(result);
    }
    final color = this.color;
    return style.merge(
      HtmlStyle(
        backgroundColor: color == null
            ? null
            : _reach(adapt(color), backdrop, contrast),
        backgroundImage: style.backgroundImage,
        backgroundLayers: style.backgroundLayers!.images == null
            ? null
            : CssBackgroundLayers(images: List.unmodifiable(images)),
      ),
    );
  }

  /// The most stops of a gradient that is adapted: every mixed colour is
  /// checked.
  static const int _maxCheckedStops = 64;

  /// Whether every colour of [gradient], between its stops too, has at
  /// least [contrast] on [backdrop].
  static bool _reaches(CssGradient gradient, Color backdrop, double contrast) {
    // Mixed in premultiplied colour, a composited gradient is a straight
    // line between its composited stops.
    final stops = [
      for (final color in gradient.colors) Color.alphaBlend(color, backdrop),
    ];
    const steps = 12;
    for (var i = 0; i < stops.length; i++) {
      final next = stops[i + 1 < stops.length ? i + 1 : i];
      for (var k = 0; k <= steps; k++) {
        final mixed = Color.lerp(stops[i], next, k / steps)!;
        if (HtmlOklabColorTransform.contrast(mixed, backdrop) < contrast) {
          return false;
        }
      }
    }
    return true;
  }
}
