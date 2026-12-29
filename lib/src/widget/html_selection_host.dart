import 'dart:async';

import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'html_selection_controls.dart';

/// The selection region shared by the box and self-scrolling views.
class HtmlSelectionHost {
  final _key = GlobalKey<SelectableRegionState>();

  SelectableRegionState? get region => _key.currentState;

  /// Clears the selection, as another message replaces the one it was made
  /// in.
  void clearAfterFrame() => clearRegionAfterFrame(region);

  /// Clears the selection of [region] once this frame is done. It remembers
  /// where on screen its selection starts and ends, and selects the words of
  /// the next message there when it takes its text in, after the frame:
  /// this follows, before anything is painted. It cannot be done at once, as
  /// `onSelectionChanged` may rebuild the host.
  static void clearRegionAfterFrame(SelectableRegionState? region) {
    if (region == null) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      scheduleMicrotask(() {
        if (region.mounted) region.clearSelection();
      });
    });
  }

  Widget build({
    required FocusNode focusNode,
    required SelectableRegionContextMenuBuilder? contextMenuBuilder,
    required ValueChanged<SelectedContent?>? onSelectionChanged,
    required Color? selectionColor,
    required TextSelectionControls? selectionControls,
    required Widget child,
  }) {
    final region = SelectableRegion(
      key: _key,
      focusNode: focusNode,
      selectionControls: selectionControls ?? htmlTextSelectionControls,
      contextMenuBuilder: contextMenuBuilder ?? buildHtmlSelectionMenu,
      onSelectionChanged: onSelectionChanged,
      child: child,
    );
    return selectionColor == null
        ? region
        : DefaultSelectionStyle.merge(
            selectionColor: selectionColor,
            child: region,
          );
  }
}
