import 'package:flutter/painting.dart';

import '../config/html_accessibility_config.dart';
import '../config/html_color_transform.dart';

/// The text-only contrast adjustment for the reader's high-contrast mode.
class HtmlContrastFloor {
  const HtmlContrastFloor(this.config);

  final HtmlAccessibilityConfig config;

  /// The contrast text reaches, [large] or not.
  double target(bool large) => large
      ? config.highContrastLargeTextContrast
      : config.highContrastTextContrast;

  Color apply(
    Color color,
    Color background, {
    required Color sourceColor,
    required Color sourceBackground,
    required bool large,
  }) {
    if (color.a == 0 ||
        HtmlOklabColorTransform.contrast(
              Color.alphaBlend(sourceColor, sourceBackground),
              sourceBackground,
            ) <
            1.2) {
      return color;
    }
    final target = this.target(large);
    if (HtmlOklabColorTransform.contrast(
          Color.alphaBlend(color, background),
          background,
        ) >=
        target) {
      return color;
    }
    return htmlRaiseColorContrast(color, background, target);
  }
}
