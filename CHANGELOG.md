# Changelog

## Unreleased

- Reflow desktop newsletters in both readers under `fitToWidth`. Wrap
  wide text blocks, stack independent article cards at narrow widths,
  and keep banners, buttons and enlarged text inside their cells.
- Compare two [offline corpus runs](packages/html_email_renderer_mime/test/corpus/README.md)
  by message ID to identify new layout warnings and lost taps.
- Ignore empty inline text after whitespace collapses beside a float.
  Wrap percentage columns when their combined minimum widths exceed the
  line. Preserve the width and tap targets of fixed tables revealed by
  mobile styles inside a zero-width wrapper.
- Let responsive cells grow when enlarged text would put a link on top
  of the next action.
- Add an opt-in [offline corpus check](packages/html_email_renderer_mime/test/corpus/README.md)
  for EML and HTML messages with numeric layout and link diagnostics.
- Compare both readers against Android WebView on 54 more inbox templates,
  including secondary actions, blocked photos and enlarged Flutter text.
  Add a phone-sized test mode and side-by-side Android previews.
- Build long newsletters near the viewport even when several plain block
  wrappers surround the content. Reuse measured heights during scrolling
  and refresh search highlights in just the chunks that changed when
  matches stay in place.
- Avoid repeatedly copying runs of fixed-height blocks during planning and
  summing earlier row heights during table layout.
- With a decoded image budget, remember the cost of released banners so
  small scrolls do not immediately decode and evict them again.
- Preserve visible labels and fixed-height spacers in zero-font wrappers.
  Collapse source spaces before forced breaks and honour `word-break:break-all`
  beside inline images.
- Keep labels readable across adapted gradients with light and dark stops.
- Limit nested quote indentation in `fitToWidth`. Keep the visible reply in
  place when built quotes or signatures above the viewport change, and
  keep the tapped toggle in view on first expansion in the scrolling reader.
- Keep body text readable in fitted, fixed-width presentation wrappers
  and legacy tables with flexible text columns. Preserve the desktop width
  when space permits.
- Apply text scaling once to inline buttons, badges and sub/superscripts.
  Keep inline logos, pixel indents and tab stops at their CSS dimensions.
- Add 54 synthetic inbox examples with reader checks and an offline
  [layout gallery](test/reader_acceptance/README.md#offline-gallery).
- Keep responsive banners and inline logos in place through image consent,
  pending frames, missing attachments and retries when the message supplies
  an aspect ratio. Preserve the proportions of auto-height images under
  CSS and host height limits, including framed logos.
- Support `object-position` keywords, zero and percentages from 0% to 100%
  for raster images. Avoid uncovered edges and light seams on gradient
  backgrounds tiled with `background-repeat: round`.
- Reserve space for nested payment buttons and linked images in fitted
  tables. Let long references wrap across merged cells while keeping
  neighbouring times and short actions together where space permits.
- Extend `HtmlLinkHitArea.buttonCells` to cells that responsive styles
  turn into blocks or inline-blocks. Margins stay outside the tap area.
- Keep wrapped text buttons tall enough for their labels and hit areas.
  Lay out adjacent percentage-width buttons in reading order, including
  RTL rows with a width cap and large text.
- In `fitToWidth`, redistribute fixed table columns when a cell would
  lose its contents. Preserve space for image links and short labels.
  Allow a squeezed `nowrap` cell to wrap without changing copied order
  numbers or search matches.
- Support logical sizes, margins, padding and borders on both axes in
  horizontal writing. Resolve inline edges using each element's direction,
  including in cascade layers and container queries. Count only visible
  border widths when evaluating a container's content width.
- Clamp percentage block widths to the specified minimum and maximum.
  Preserve `!important` across overlapping declarations from
  `customStylesBuilder` and roll back the full inline layer on `revert-layer`.
- Calculate percentage padding from the containing width before fixed
  insets reduce it. Add the padding outside content-box widths, caps
  and heights. Recalculate fallback gutters when host media rules or
  container queries change on resize.
- Expose `HtmlEmailController.currentMatchRects` for overlays anchored to
  search results. Keep highlights within the specified line height when
  fallback glyphs extend into another line. Follow relatively positioned
  text when highlighting and scrolling to a result.
- Copy selected cells in the reading order of right-to-left tables,
  including nested tables and cells spanning rows. Exclude hidden text
  from copied links and their spoken labels. Keep generated bidirectional
  controls out of the clipboard.
- Snap collapsed table borders to the device pixel grid and recalculate
  them when the density changes. Keep bold amounts on the same explicit
  line height as regular text of the same size and family.
- Keep a wrapped search result visible across lines and styled spans.
  If the result exceeds the viewport, reveal its beginning, including
  for right-to-left text.
- Keep the specified line height for uniform text when fallback fonts
  have different metrics. Mixed-size spans and inline widgets can still
  expand a line.
- Align auto-width blocks with a fixed `max-width` to the start of the
  containing block. To center a capped block use `margin: 0 auto`.
  The document inset estimate follows the same rule.
- Include accessible image names in link labels from `aria-labelledby`.
  Skip decorative images and avoid circular references.
- Add Russian, Ukrainian and Arabic strings to
  `DefaultHtmlEmailLocalizations.delegate`. Use `forLocale` for a single
  reader or the existing const constructor for English.
- Add `HtmlResourceReference.fontStatus` and `fontStatusFor(policy)` for
  inspecting font candidates without running loaders or URL rewriters.
  `hasRemoteContent` now includes eligible remote font candidates.
- Include ignored inline styles throughout the message in render reports.
  Distinguish supported container queries, font faces and caption positions
  from unsupported syntax. Report automatic grid repeats and skipped
  selectors. Add `HtmlUnsupportedFeatureKind.cssSelector` to exhaustive
  switches on `HtmlUnsupportedFeatureKind`.
- Skip font sources with unsupported trailing syntax and keep analyzing
  messages that contain a malformed percent-encoded Content-ID.
- Make `copyDocumentText()` follow the current layout's media queries,
  color scheme and user styles. Read the same text with `layoutPlainText`.
  Use `copyDocumentText(useLayout: false)` for the previous behavior.
- Report late chunk failures in `HtmlRenderReport.isPartial` and
  `failedChunkIndices`. Keep earlier reports unchanged as readers scroll.
- Add a shared `maxTableGridSlots` allowance and report
  `tableGridSlotsUsed`. Handle the new `HtmlContentLimit.tableGridSlots`
  case in exhaustive switches on `HtmlContentLimit`.
- Clear deferred resources when switching messages and withdraw consent
  when the image resolver or base URI changes. Apply remote font consent
  consistently to box and sliver views.
- Let readers pan to content beyond the minimum fit scale and reveal it
  through search. Expose the remaining pan range in
  `HtmlRenderReport.fitOverflow`. Respect CSS width caps on blocks and tables.
- Handle preparation errors for offscreen slivers and complete pending
  layout, search and fragment requests on cancellation. Show the affected
  fragment's visible text when a lazy element handler fails.
- Bound grid repetitions and sparse table dimensions before allocation,
  and index row and column groups when resolving collapsed borders.
- Retry an incomplete CSS cascade when the selector budget changes.

## 0.1.2

- Preserve fixed-width email content inside narrow containers, including
  zero-width floats, so text wraps at its intended width.
- Keep links in visible overflow tappable while respecting clipping and
  paint order.

## 0.1.1

- Add Twitch and Google Photos email screenshots to the README and the
  pub.dev package page.

## 0.1.0

Initial release of HTML Email Renderer.

- Render decoded HTML and plain-text email in embedded, scrolling, or sliver
  views. Supports responsive CSS, email tables, dark appearance, and localized
  text selection.
- Block remote images by default, resolve local inline attachments, and let
  the host handle external links.
- Prepare and analyze messages, search and copy text, fold quotes, zoom,
  and capture long messages in tiles.
- Include an API guide, a runnable Flutter example, and a MIME companion in
  the source repository.
