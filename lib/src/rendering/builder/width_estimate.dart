import 'dart:math' as math;
import 'dart:ui' show TextDirection;

import 'package:html/dom.dart' as dom;

import '../../config/html_render_config.dart' show HtmlOverflowStrategy;
import '../../css/css_length.dart';
import '../../css/css_values.dart' show CssSizingKeyword;
import '../../css/html_style.dart';
import '../../parsing/html_table_attributes.dart';
import '../layout/intrinsic_sizing.dart' show CssIntrinsicSizes;
import '../layout/paragraph_min_width.dart';
import 'build_session.dart';
import 'css_table_layout.dart';
import 'predicates.dart';
import 'text_style_application.dart' show transformText;

/// How wide a message has to be laid out so that nothing in it is cut off,
/// at most, as its styles tell before anything is built.
///
/// Under [HtmlOverflowStrategy.fitToWidth] a message that fits the view is
/// shown as it is: a sliver can then build it in parts, like any other. Only
/// a layout knows the exact width, so the estimate is on the high side, and
/// infinite for content it cannot judge (a flex row, a form control).
class HtmlWidthEstimate {
  /// Estimates elements of the message that [_session] builds.
  HtmlWidthEstimate(this._session);

  final BuildSession _session;

  /// The advance of a letter in em, with some room for other fonts.
  static const double _advance = 0.75;

  /// The advance of a space in em (of a monospaced font).
  static const double _space = 0.6;

  /// What a column takes beside its content: borders and spacing.
  static const double _columnExtra = 4;

  /// Elements whose width their style does not tell.
  static const _opaque = {
    'audio', 'button', 'canvas', 'embed', 'fieldset', 'iframe', 'input', //
    'map', 'marquee', 'math', 'meter', 'object', 'progress', 'select', 'svg',
    'textarea', 'video',
  };

  /// How deep the estimate looks into nested boxes: each level takes space
  /// on the stack.
  static const int _maxDepth = 256;

  int _depth = 0;

  late final double _available = _session.resolver.availableWidth;

  late final double _rootFontSize = _session.rootStyle.resolvedFontSize;

  /// Whether the text being measured is the label of a button
  /// ([BuildSession.inButton]), whose words stay whole.
  bool _inButton = false;

  /// Whether the pictures being measured keep their width: those in a box
  /// that is as wide as its content ([_keepsPicturesOf]).
  bool _keepsPictures = false;

  /// The width the message in [body] needs.
  double ofMessage(dom.Element body) {
    final parent = _session.resolver.documentParentStyle(body);
    if (parent.display == CssDisplay.none) return double.infinity;
    final style = _session.resolver.resolve(body, parent.inheritedOnly());
    final facts = _session.facts.of(body, style);
    return facts.hasFloat || facts.hasPositioned
        ? double.infinity
        : of(body, style);
  }

  /// The width the box of [element] with the computed [style] needs. With
  /// [oneLine] its text stays on one line, like that around it.
  double of(dom.Element element, HtmlStyle style, {bool oneLine = false}) {
    final line = _Line(oneLine: oneLine);
    if (style.display == CssDisplay.listItem &&
        style.listStylePosition == CssListStylePosition.inside) {
      line.add(2 * _session.textScaler.scale(style.resolvedFontSize));
    }
    final blocks = _contents(element, style, line);
    line.end();
    return _boxed(style, math.max(blocks, line.widest), oneLine: oneLine);
  }

  /// [content] in the box with [style], whose own width does not count
  /// unless it is [sized] by it. The width of a [table] is that of its border
  /// box, and its margins come on top of it. In text that stays on [oneLine]
  /// the box asks for its whole width, whatever its container has.
  double _boxed(
    HtmlStyle style,
    double content, {
    double cellPadding = 0,
    bool sized = true,
    bool table = false,
    bool oneLine = false,
  }) {
    if (!content.isFinite) return content;
    final inner = _insetsOf(style, cellPadding);
    final margins = _horizontal(style.margin, style);
    // A negative margin lets the box reach out of its container.
    if (!margins.isFinite || !inner.isFinite) return double.infinity;
    final indent = _px(style.textIndent?.length, style) ?? 0;
    // Right-to-left text hangs out of its box on the right (far out, it is
    // hidden there).
    if (indent < 0 &&
        -indent < _available &&
        style.textDirection == TextDirection.rtl &&
        -indent >
            (_px(style.padding?.right, style) ?? 0) +
                (_px(style.margin?.right, style) ?? 0)) {
      return double.infinity;
    }
    // All of it, with the margins.
    var needed = content + math.max(0, indent) + inner + margins;
    // What padding and borders add to a width.
    final around = table || style.boxSizing == CssBoxSizing.borderBox
        ? 0.0
        : inner;
    final width = sized ? style.width : null;
    final most = _px(width, style);
    if (width != null && width.unit == CssLengthUnit.percent) {
      if (width.value > 100) return double.infinity;
      // Its margins are a part of the width it gets.
      if (width.value > 0) needed = needed * 100 / width.value;
      if (table && margins > 0) {
        final rest = 1 - width.value / 100;
        if (rest <= 0) return double.infinity;
        needed = math.max(needed, margins / rest);
      }
    } else if (width != null && most != null) {
      final full = _at(width, style, _available) + around;
      final least = _at(width, style, 0) + around;
      final cap = style.maxWidth;
      if (!oneLine &&
          width.hasPercentage &&
          least + margins <= 0 &&
          full + margins <= _available) {
        // A part of its container (`calc(100% - 20px)`).
        if (full <= least) return double.infinity;
        needed = (needed - margins - least) * _available / (full - least);
      } else if (oneLine ||
          !staysInContainer(
            cap,
            fontSize: style.resolvedFontSize,
            rootFontSize: _rootFontSize,
          ) ||
          // What is outside of its width sticks out of the container, here or
          // in a narrower view.
          [0.0, _available].any(
            (container) =>
                _at(cap!, style, container) + around + margins > container,
          )) {
        final limit = oneLine && (cap?.hasPercentage ?? false)
            ? null
            : _px(cap, style);
        final own = math.min(most, limit ?? double.infinity);
        needed = math.max(needed, own + around + margins);
      }
    }
    if (_px(style.minWidth, style) case final least?) {
      needed = math.max(needed, least + around + margins);
    }
    if (style.maxWidth case final cap?
        when cap.unit == CssLengthUnit.percent &&
            cap.value > 0 &&
            cap.value < 100) {
      needed = needed * 100 / cap.value;
    }
    return needed;
  }

  /// The padding and borders of a box with [style] on both sides; a cell
  /// without a padding of its own has [cellPadding].
  double _insetsOf(HtmlStyle style, [double cellPadding = 0]) =>
      (style.padding == null
          ? cellPadding * 2
          : _horizontal(style.padding, style)) +
      borderExtent(style.borders, true);

  /// The most px that [length] gets in a container as wide as the view or
  /// narrower.
  double? _px(CssLength? length, HtmlStyle style) {
    if (length == null || length.isAuto) return null;
    final full = _at(length, style, _available);
    return length.hasPercentage ? math.max(full, _at(length, style, 0)) : full;
  }

  double _at(CssLength length, HtmlStyle style, double container) =>
      length.resolve(
        fontSize: style.resolvedFontSize,
        rootFontSize: _rootFontSize,
        percentBase: container,
      ) ??
      0;

  /// The left and right of [edges]; infinite when one may be negative.
  double _horizontal(CssEdges? edges, HtmlStyle style) {
    var sum = 0.0;
    for (final side in [edges?.left, edges?.right]) {
      if (side == null || side.isAuto) continue;
      if (_at(side, style, 0) < 0 || _at(side, style, _available) < 0) {
        return double.infinity;
      }
      sum += _px(side, style)!;
    }
    return sum;
  }

  /// The widest block in [parent]; its inline content goes to [line].
  double _contents(dom.Element parent, HtmlStyle style, _Line line) {
    if (_depth >= _maxDepth) return double.infinity;
    _depth++;
    final widest = _widestIn(parent, style, line);
    _depth--;
    return widest;
  }

  double _widestIn(dom.Element parent, HtmlStyle style, _Line line) {
    final inherited = style.inheritedOnly();
    var widest = 0.0;
    for (final node in parent.nodes) {
      if (node is dom.Text) {
        _text(node.data, style, line);
        continue;
      }
      if (node is! dom.Element) continue;
      final own = _session.resolver.resolve(node, inherited);
      if (own.display == CssDisplay.none) continue;
      final tag = node.localName ?? '';
      if (_opaque.contains(tag) ||
          _session.registry.customHandlerFor(node) != null ||
          !_knownDisplay(node) ||
          _keepsLines(node)) {
        return double.infinity;
      }
      final inline = own.display == null || own.display == CssDisplay.inline;
      if (!inline &&
          hidesEverything(own, own.resolvedFontSize, _rootFontSize)) {
        continue;
      }
      if (tag == 'img') {
        final oneLine = line.oneLine || style.preventsWrapping;
        final picture = _picture(
          node,
          own,
          keepsWidth:
              oneLine ||
              _keepsPictures &&
                  own.width?.unit != CssLengthUnit.percent &&
                  own.maxWidth?.unit != CssLengthUnit.percent,
        );
        if (!picture.isFinite) return picture;
        if (!oneLine) line.end();
        // The line scales it with its text.
        final size = style.resolvedFontSize;
        final grown = size > 0 ? _session.textScaler.scale(size) / size : 1.0;
        line.add(picture * math.max(1, grown));
        if (!oneLine) line.end();
        continue;
      }
      if (tag == 'br') {
        line.end();
        continue;
      }
      if (tag == 'wbr') {
        if (!style.preventsWrapping) line.mayBreak();
        continue;
      }
      switch (own.display) {
        case null || CssDisplay.inline || CssDisplay.contents:
          final insets = _insetsOf(own) + _horizontal(own.margin, own);
          if (!insets.isFinite) return insets;
          line.enter(insets);
          widest = math.max(widest, _contents(node, own, line));
          line.leave(insets);
        case CssDisplay.inlineBlock:
          // Inline boxes without a space between them may stay together.
          final oneLine = line.oneLine || style.preventsWrapping;
          final inButton = _inButton;
          final keepsPictures = _keepsPictures;
          _inButton = tag == 'a' || inButton;
          _keepsPictures = keepsPictures || _keepsPicturesOf(node, own);
          line.add(
            tag == 'table'
                ? _table(node, own, oneLine: oneLine)
                : of(node, own, oneLine: oneLine),
          );
          _inButton = inButton;
          _keepsPictures = keepsPictures;
        case CssDisplay.block || CssDisplay.listItem:
          line.end();
          widest = math.max(widest, of(node, own));
        case CssDisplay.table when tag == 'table':
          line.end();
          widest = math.max(widest, _table(node, own));
        default:
          return double.infinity;
      }
      if (!widest.isFinite) return widest;
    }
    return widest;
  }

  /// Whether [element] has a `display` whose name [HtmlStyle.display] keeps:
  /// a grid, for example, is a block there.
  bool _knownDisplay(dom.Element element) =>
      switch (_session.owner.displayKeywordFor(element)) {
        null ||
        'block' ||
        'contents' ||
        'flow-root' ||
        'inline' ||
        'inline-block' ||
        'inline-table' ||
        'list-item' ||
        'none' ||
        'table' ||
        'table-cell' ||
        'table-row' ||
        'table-row-group' ||
        'table-header-group' ||
        'table-footer-group' => true,
        _ => false,
      };

  /// Whether [element] is as wide as its text without line breaks
  /// (`max-content`).
  bool _keepsLines(dom.Element element) {
    final sizes = CssIntrinsicSizes.of(
      _session.owner.computedDeclarationsFor(element),
    );
    return sizes?.width == CssSizingKeyword.maxContent ||
        sizes?.minWidth == CssSizingKeyword.maxContent;
  }

  /// Whether the inline-block [element] is at least as wide as the pictures
  /// in it ([CssShrinkToFit]): a button with a label beside its picture, or a
  /// box around blocks.
  bool _keepsPicturesOf(dom.Element element, HtmlStyle style) {
    final facts = _session.facts.of(element, style);
    if (!facts.hasImage) return false;
    if (element.localName == 'a') {
      // A picture alone in the link narrows with the view.
      return facts.hasVisibleText ||
          element.children.length > 1 ||
          element.children.single.localName != 'img';
    }
    return (style.width?.isAuto ?? true) && _hasBlock(element, style);
  }

  /// Whether a block is in [element] or the inline elements in it.
  bool _hasBlock(dom.Element element, HtmlStyle style) {
    final open = [(element, style)];
    while (open.isNotEmpty) {
      final (parent, parentStyle) = open.removeLast();
      final inherited = parentStyle.inheritedOnly();
      for (final child in parent.children) {
        final own = _session.resolver.resolve(child, inherited);
        switch (own.display) {
          case CssDisplay.none || CssDisplay.inlineBlock:
            break;
          case null || CssDisplay.inline || CssDisplay.contents:
            open.add((child, own));
          default:
            return true;
        }
      }
    }
    return false;
  }

  /// The width [image] asks for. A picture narrows with the view, but not
  /// an icon, and not where it [keepsWidth]: in text that stays on one line.
  double _picture(
    dom.Element image,
    HtmlStyle style, {
    required bool keepsWidth,
  }) {
    final insets = _insetsOf(style) + _horizontal(style.margin, style);
    final least = _px(style.minWidth, style) ?? 0;
    final width =
        _px(style.width, style) ??
        double.tryParse(image.attributes['width']?.trim() ?? '') ??
        _px(style.maxWidth, style);
    // Its file tells how wide it is.
    if (keepsWidth && width == null) return double.infinity;
    final own = width ?? 0;
    return insets +
        (keepsWidth || own <= CssTableLayout.iconSize
            ? math.max(own, least)
            : least);
  }

  void _text(String data, HtmlStyle style, _Line line) {
    final size = _session.textScaler.scale(style.resolvedFontSize);
    if (size <= 0) return;
    final text = transformText(data, style.textTransform);
    final letters = math.max(0.0, style.letterSpacing ?? 0);
    final space =
        size * _space + letters + math.max(0.0, style.wordSpacing ?? 0);
    double advance(int unit) => _isSpace(unit) || unit == 0xa0
        ? space
        : size * _advanceOf(unit) + letters;
    if (style.preventsWrapping || line.oneLine) {
      final keepsSpace = style.whiteSpace == CssWhiteSpace.pre;
      final tab = switch (style.tabSize) {
        CssTabSize(:final length?) => _px(length, style) ?? 0,
        final tabs => (tabs?.spaces ?? 8) * space,
      };
      var blank = false;
      for (final unit in text.codeUnits) {
        final isSpace = _isSpace(unit);
        if (keepsSpace && unit == 0x0a) {
          line.end();
        } else if (keepsSpace && unit == 0x09) {
          line.add(tab);
        } else if (keepsSpace || !isSpace || !blank) {
          line.add(advance(unit));
        }
        blank = isSpace;
      }
      return;
    }
    // Text that breaks anywhere is never too wide.
    final anywhere =
        !_inButton &&
        (style.overflowWrap == CssOverflowWrap.anywhere ||
            style.wordBreak == CssWordBreak.breakAll);
    final breaksWords =
        style.overflowWrap == CssOverflowWrap.breakWord ||
        style.wordBreak == CssWordBreak.breakWord;
    final keepsWords = style.wordBreak == CssWordBreak.keepAll;
    var start = 0;
    var width = 0.0;
    var widest = 0.0;
    void word(int end) {
      if (end == start) return;
      final inPieces =
          !_inButton &&
          (breaksWords && end - start >= longTokenMinLength ||
              isLongLinkToken(text, start, end));
      if (anywhere) {
        width = math.min(width, size + letters);
      } else if (inPieces) {
        width = math.min(width, longTokenPieceLength * widest);
      }
      line.add(width);
      start = end;
      width = widest = 0;
    }

    var last = 0;
    var unspaced = 0;
    var invisible = 0;
    for (var i = 0; i < text.length; i++) {
      final unit = text.codeUnitAt(i);
      invisible = isInvisibleUnit(unit) ? invisible + 1 : 0;
      if (_isSpace(unit) ||
          unit == 0x200b ||
          unit == 0xad ||
          invisible > maxJoiningUnits) {
        word(i);
        line.mayBreak();
        start = i + 1;
      } else if (unit == 0xa0) {
        // It joins two words: neither is the long token of a link.
        word(i);
        line.add(space);
        start = i + 1;
      } else {
        unspaced = isUnspacedScript(unit) ? unspaced + 1 : 0;
        if (!keepsWords && breaksInWord(last, unit) ||
            unspaced >= unspacedWordLength) {
          word(i);
          line.mayBreak();
          unspaced = 0;
        }
        final own = advance(unit);
        width += own;
        widest = math.max(widest, own);
      }
      last = unit;
    }
    word(text.length);
  }

  /// The advance of the character [unit] in em, at most, in usual fonts.
  static double _advanceOf(int unit) => switch (unit) {
    0x26 || 0x25 || 0x40 || 0x4d || 0x57 || 0x6d || 0x77 => 1, // &%@MWmw
    >= 0x41 && <= 0x5a => 0.85,
    // The second half of a character, a joiner, a variation selector.
    >= 0xdc00 && <= 0xdfff || >= 0xfe00 && <= 0xfe0f => 0,
    >= 0x200b && <= 0x200f => 0,
    // Emoji.
    >= 0xd800 && <= 0xdbff || >= 0x2600 && <= 0x27bf => 1.3,
    >= 0x2b00 && <= 0x2bff => 1.3,
    // Dashes, arrows, lines, ideographs.
    >= 0x2013 && <= 0x2015 || 0x2026 || >= 0x2100 => 1,
    _ => _advance,
  };

  static bool _isSpace(int unit) =>
      unit == 0x20 || unit >= 0x09 && unit <= 0x0d;

  /// The width of the `<table>` [table]: its columns side by side, each as
  /// wide as its widest cell.
  double _table(dom.Element table, HtmlStyle style, {bool oneLine = false}) {
    if (style.tableLayoutFixed == true) return double.infinity;
    final cellPadding = parseHtmlCellPadding(table.attributes['cellpadding']);
    final spacing = math.max(
      _session.config.defaultTableCellSpacing,
      math.max(
        style.borderSpacingH ?? 0,
        double.tryParse(table.attributes['cellspacing'] ?? '') ?? 0,
      ),
    );
    final columns = <double>[];
    final spanned = <(int, int, double, double)>[];
    final designed = <double>[];
    var captions = 0.0;

    bool visit(dom.Element parent, HtmlStyle parentStyle) {
      final inherited = parentStyle.inheritedOnly();
      var column = 0;
      for (final child in parent.children) {
        var own = _session.resolver.resolve(child, inherited);
        if (own.display == CssDisplay.none) continue;
        switch (child.localName) {
          case 'thead' || 'tbody' || 'tfoot'
              when own.display == CssDisplay.tableRowGroup:
          case 'tr' when own.display == CssDisplay.tableRow:
            if (!visit(child, own)) return false;
          case 'caption':
            captions = math.max(captions, of(child, own));
          case 'colgroup' || 'col':
            break;
          case 'td' || 'th' when own.display == CssDisplay.tableCell:
            // Rows that reach into others shift the columns.
            if ((int.tryParse(child.attributes['rowspan'] ?? '') ?? 1) != 1) {
              return false;
            }
            if (child.attributes.containsKey('nowrap') &&
                _session.owner.authoredValueFor(child, 'white-space') == null) {
              own = own.merge(
                const HtmlStyle(whiteSpace: CssWhiteSpace.nowrap),
              );
            }
            final line = _Line();
            final blocks = _contents(child, own, line);
            line.end();
            // A share of the row is not one the cell has to fit.
            final needed = _boxed(
              own,
              math.max(blocks, line.widest),
              cellPadding: cellPadding,
              sized: false,
            );
            if (!needed.isFinite) return false;
            final span = math.max(
              1,
              int.tryParse(child.attributes['colspan'] ?? '') ?? 1,
            );
            final width = own.width?.unit == CssLengthUnit.percent
                ? 0.0
                : _px(own.width, own) ?? 0;
            final fixed = width > 0
                ? width +
                      (own.boxSizing == CssBoxSizing.borderBox
                          ? 0
                          : _insetsOf(own, cellPadding)) +
                      _columnExtra
                : 0.0;
            if (span > 1) {
              spanned.add((column, span, needed, fixed));
            } else {
              while (columns.length <= column) {
                columns.add(0);
                designed.add(0);
              }
              columns[column] = math.max(columns[column], needed);
              designed[column] = math.max(designed[column], fixed);
            }
            column += span;
          default:
            return false;
        }
      }
      return true;
    }

    if (!visit(table, style)) return double.infinity;
    double sum(List<double> widths, int from, int to) {
      var total = 0.0;
      for (var i = from; i < to && i < widths.length; i++) {
        total += widths[i];
      }
      return total;
    }

    // Columns of a fixed width side by side keep it.
    final keepsWidths = designed.where((width) => width > 0).length > 1;
    if (keepsWidths) {
      for (var i = 0; i < columns.length; i++) {
        columns[i] = math.max(columns[i], designed[i]);
      }
    }
    var needed = sum(columns, 0, columns.length);
    for (final (column, span, content, fixed) in spanned) {
      final width = keepsWidths ? math.max(content, fixed) : content;
      needed += math.max(0, width - sum(columns, column, column + span));
    }
    needed += (columns.length + 1) * (spacing + _columnExtra);
    return _boxed(
      style,
      math.max(needed, captions),
      table: true,
      oneLine: oneLine,
    );
  }
}

/// The inline content of a block while it is added up: the widest run
/// without a place to break.
class _Line {
  _Line({this.oneLine = false});

  /// Whether the text only breaks where it has to.
  final bool oneLine;

  double widest = 0;
  double _run = 0;

  /// The padding and borders of the inline boxes that are open: each may
  /// have both on one line.
  double _open = 0;

  void enter(double insets) {
    _open += insets;
    add(insets);
  }

  void leave(double insets) => _open -= insets;

  void add(double width) {
    _run += width;
    if (_run > widest) widest = _run;
  }

  /// A place where the line may break.
  void mayBreak() {
    if (!oneLine) end();
  }

  /// The end of the line.
  void end() => _run = _open;
}
