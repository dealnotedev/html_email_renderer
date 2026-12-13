# HTML Email Renderer API guide

Import `package:html_email_renderer/html_email_renderer.dart` for the public
API. The exports cover Flutter views, rendering configuration, preparation,
message analysis, and extension points.

## Views and controllers

| API | When to use it |
| --- | --- |
| `HtmlEmailView(html: ...)` | Embed a width-bounded message body in a reader that owns its scroll view. |
| `HtmlEmailScrollView(html: ...)` | Display a single long message in its own scroll view, optionally with a `header` and `footer`. Supply bounded height, for example inside `Expanded`. |
| `SliverHtmlEmail(html: ...)` | Put a message in a `CustomScrollView`. In a thread, give each message a stable key and its own controller. Wrap the scroll view in a `SelectionArea` to share selection across messages. |
| `.plainText` on any view | Display decoded `text/plain`. Supply the format and `delsp` options if the source uses `format=flowed`. |
| `HtmlEmailView.document` | Reuse a synchronously parsed `ParsedEmail`. |
| `.prepared` on any view | Reuse a `PreparedHtmlEmail`. |
| `.future` | Render a pending `Future<PreparedHtmlEmail>`. Use `placeholderBuilder` while it completes. |

Keep each `HtmlEmailController` in its owning `State`, attach it to one
message view at a time, and dispose it with the owner.

- Wait for `waitForLayout()` before layout-dependent work. It returns
  `false` if the view detaches, is disposed, replaces the message, or
  preparation is cancelled. Cancellation keeps the placeholder visible.
  Pending calls to `find()` return `HtmlFindResult.none` and
  `scrollToFragment()` returns `false`.
- Call `find(query)`, `findNext()`, and `findPrevious()` for in-message search.
  Sliver search includes chunks outside the viewport.
- Read `currentMatchRects` after layout to anchor an overlay to the active
  search result. Each rectangle covers a highlight fragment in global
  logical pixels, including scrolling, fit and zoom. A wrapped or
  bidirectional match can have several fragments. The immutable snapshot
  is empty when the current match has no laid-out fragments. Read it again
  after scrolling or relayout and intersect with your viewport if needed.
- Use `layoutPlainText` or `copyDocumentText()` for the full message at the
  current width, including the author's color scheme and your user styles.
  These APIs include offscreen content and folded quotes. They do not
  mirror interactive quote or `<details>` expansion. Before layout they use
  the canonical text. For a stable value across viewport changes, use
  `plainText` or `copyDocumentText(useLayout: false)`.
- Sliver selection works across the chunks currently built. Exact sliver
  content size becomes available once all chunks have been measured.
- Set `quotedText` to configure quote folding. Use
  `HtmlQuotedTextConfig(collapse: HtmlQuoteCollapse.all, collapseSignatures: true)`
  to fold both history and signatures. Call `controller.quotedText.expandAll()`
  or `collapseAll()` to change them together. In a downward vertical scroll
  view, the reader compensates for height changes of built sections
  entirely above the viewport. A drag or a new scroll position takes
  precedence. This correction requires mounted sections and is limited by
  the scroll extent.
- Enable visual zoom with `HtmlRenderConfig.zoom`. Use
  `HtmlZoomController` to read or reset the scale. Set
  `HtmlZoomConfig.doubleTapScale` to `null` if link taps should fire without
  waiting for the double-tap timeout.
- Use `captureImageTiles()` for image export or print. The controller disposes
  each tile after the awaited callback. For small captures,
  `captureImages()` returns images the caller owns and must dispose.

### Long newsletters

`HtmlEmailScrollView` and `SliverHtmlEmail` can build blocks near the
viewport with the default `HtmlOverflowStrategy.clip`. Several nested
block wrappers around a list of cards are fine. A table stays together,
and blocks that paint across a boundary may need to stay together too.
`fitToWidth` needs the width of the whole message. Keep it for wide
layouts where scaling matters. Check `chunkCount` and `singleChunkReason`
in `onRenderReport` to see which path a message took.

- `HtmlMemoryBudget.maxCachedChunks` controls reuse of built widgets.
  With `HtmlSliverKeepAlive.visited`, `maxAliveChunks` also limits how
  many offscreen chunks keep their layout. Observe both counts with
  `HtmlMemoryBudget.onUsage`.
- To limit decoded native images, set `HtmlImageLoading.maxDecodedBytes`.
  Visible images take priority and can exceed this target. The reader
  uses any remaining space for nearby images and remembers the last
  decoded size of a released image. This setting does not limit encoded
  bytes, Flutter's shared image cache or the process heap. It does not
  change when allowed remote images are requested.
- The first search still visits offscreen content. During scrolling, the
  reader refreshes the highlights of changed chunks. If the number or
  positions of matches change, it runs the search again.

## Preparing a message

Pass decoded HTML as a Dart `String`. Use `HtmlEmailParser().parse(html)`
and `.document` for reusable synchronous parsing. To prepare larger messages
ahead of rendering, use the following from the owner's state:

```dart
// When the message or its parse policy changes:
final pending = prepareHtmlEmail(emailBody, config: config, analyze: true);

// In build(), pass the same future and compatible configuration:
return HtmlEmailScrollView.future(
  future: pending,
  config: config,
  controller: controller,
  placeholderBuilder: (_) => const SizedBox(height: 48),
);
```

Treat parsed and prepared documents as immutable. Create a new document when
the input or parse policy changes so sanitization and limits apply to the
updated input. Native platforms can prepare in an isolate. On the web,
preparation yields between phases on the calling isolate.

## Links and base URLs

Use `HtmlRenderConfig.links` with `HtmlLinkCallbacks` for host-owned
navigation. `HtmlLinkInfo` exposes `rawHref`, normalized `url` and `uri`,
visible `text`, `isAutoDetected`, `isDeceptive`, and the anchor attributes.
`mailto` and `tel` provide parsed targets for compose and dialer actions.
Validate destinations and choose schemes in your callback before handing a
link to the operating system.

```dart
HtmlRenderConfig(
  links: HtmlLinkCallbacks(
    onActivate: (link) {
      if (link.hasFragmentTarget) return false;

      final uri = link.uri;
      if (uri == null || uri.scheme != 'https') return false;

      showLinkDetails(uri); // Implement this in your reader.
      return true;
    },
  ),
)
```

`onActivate` accepts a `bool` or `Future<bool>` and takes precedence over
`onTap` for taps, clicks, and accessibility activation. Returning `false`
lets the renderer follow a matching in-message fragment when the view can
scroll and fragment navigation is enabled. Additional callbacks cover long
press, secondary tap, and hover.

Set `HtmlRenderConfig.baseUri` to the message's HTTP(S) location. Relative
targets resolve using a valid HTML `<base href>` when present, with the
message URI as its base or fallback. URL resolution itself performs no
network requests.

## Images and resource policy

`DefaultHtmlImageResolver` handles `data:` and `cid:` images. Supply CID
bytes via `inlineAttachments`. Remote images start blocked. Use
`onImageReport` and `HtmlImageReport.hasBlockedRemoteContent` to drive a
per-message consent control. On user action, call
`controller.loadRemoteImages()`. This keeps trackers blocked by default.
`retryFailedImages()` retries failed requests.

Consent applies to the current message, including a pending `.future`.
It survives changes to the theme and viewport width. Replacing the message
or changing `imageResolver` or `baseUri` clears it. When distinct messages
can share the same HTML and configuration, use a stable key such as
`ValueKey((accountId, messageId, revision))` on the view. Change the revision
when attachments or policy change without changing the configuration.
If you provide a `fontLoader`, the same grant also allows eligible remote
font sources to reach it.

Use `HtmlRemoteImagePolicy` for app-managed allowlists or an image proxy.
A custom `HtmlImageResolver.resolveRequest(HtmlImageRequest)` controls
its own fetches and caching. Use `blockedImageInfoBuilder` for a custom
placeholder and `onImageInfoTap` for an image viewer.

The default `HtmlBlockedImagePlaceholder.declaredBox` uses the ratio of
the HTML width and height when CSS makes one side automatic. For example,
an image with `width="600" height="300" style="width:100%;height:auto"`
reserves 160 logical pixels of height inside a 320 pixel column. The
same estimate sizes the loading and error states. A decoded image with
different proportions can change the layout. A custom resolver can
provide an earlier size hint via `HtmlImageResolution.image` and its
`intrinsicSize` argument. Use `compact` or `hidden` to save space before
consent when a shift at load time is acceptable.

Use [`object-position`](https://www.w3.org/TR/css-images-3/#the-object-position)
with `object-fit: cover` to keep a subject visible when cropping a raster
image. For instance, `object-position: right center` aligns the right edge.
The renderer supports keywords, zero and percentages from 0% to 100%.
Other offsets such as `12px` appear in `unsupportedFeatures` as an
unsupported CSS value.

| Platform | Built-in transport after consent |
| --- | --- |
| Android, iOS, Linux, macOS, Windows | The native client enforces response size, redirects, private-network filtering, timeouts, and concurrency limits. |
| Web | The browser loads approved sources, with an image-element fallback for some non-CORS images. Use a host-controlled proxy if you require server-side bounds. Use a no-referrer policy on the host page. |

`HtmlRenderConfig` bounds HTML, DOM nodes and nesting, CSS size and rule
count, selector work, and layout nesting. The default image resolver bounds
inline payloads and decoded dimensions. Define `contentLimitBuilder` and
`onRenderReport` to surface limits in the UI.

`maxTableGridSlots` defaults to 1,000,000 for one document build. It counts
the full rectangle of each grid, including gaps, or the sum of cell areas
when overlapping spans cost more. A table that exceeds the remaining
allowance falls back to stacked cells. Smaller tables can still use the
remaining slots. Set the allowance to zero to stack all tables. Individual
tables also have hard caps of 1,000 columns and 1,000,000 slots.
Slivers reserve slots in build order, including during measurement. Reopening
an evicted chunk keeps its reservation until the plan changes.

The default `HtmlSanitizer` is meant for native rendering. Use
`HtmlSanitizer.forSerialization()` when preparing HTML to serialize in a reply
or pass to a browser. Installed and app-bundled fonts work by default.
A `fontLoader` lets the host opt in to trusted `@font-face` sources.
Remote fonts require consent and the bounded built-in remote font transport
is available on native platforms.

## Appearance, selection, and accessibility

| Setting on `HtmlRenderConfig` | Behavior |
| --- | --- |
| `colorMode: HtmlEmailColorMode.auto` | Follows brightness, honors author schemes, and adapts simple messages in dark appearance. |
| `colorMode: HtmlEmailColorMode.original` | Uses the light media query and preserves author colors. |
| `colorMode: HtmlEmailColorMode.dark` | Requests dark author styles and otherwise adapts message colors while preserving image pixels. |
| `darkImageTreatment: HtmlDarkImageTreatment.recommended` | Adds a light backing behind images on darkened surfaces and dims JPEG photos by 15%. The default is `none`. |
| `brightness`, `darkBackgroundColor` | Match the host theme and dark canvas. Pass the app theme brightness when it differs from platform brightness. |
| `overflow: HtmlOverflowStrategy.fitToWidth` | Fits content after responsive styles and width limits apply. At `fitToWidthMinScale`, readers can pan to either edge. Use `report.fitOverflow.horizontal > 0` in `onRenderReport` to show a scroll hint. |
| `fallbackHorizontalPadding` | Adds padding to sides without an authored text gutter. The default is zero. |
| `selection`, `accessibility`, `localizations` | Configure selection controls, keyboard behavior, motion preferences, and localized message UI. |

The built-in dark color transform considers the lightest and darkest
stops of an adapted gradient to keep a single label readable across it.
It cannot infer contrast over a photograph. Author-provided dark styles
keep their own colors and skip the optional image treatment.

The box and scrolling views use Flutter's `SelectableRegion`. Register
Flutter's `GlobalWidgetsLocalizations.delegate` for localized selection menus.
Use `HtmlSelectionConfig(enabled: false)` to disable selection.

When a search result wraps, the reader scrolls to show all its lines.
For a match taller or wider than the viewport it prioritizes the beginning
in reading order. With `fitToWidth`, leave
`HtmlAccessibilityConfig.textScaleLimitsFitToWidth` enabled to preserve
the reader's larger text settings.

With larger system text, inline buttons and badges enlarge their labels
once. A logo with explicit pixel dimensions keeps its CSS size. Buttons
can still grow vertically when a label wraps.

In `fitToWidth`, nested block quotes share up to a third of the available
width for positive horizontal margins and padding. Narrower indents stay
as written. This leaves room to read older replies on a phone. The rule
preserves border widths and the relative indentation on each side.

In `fitToWidth`, both readers try to wrap newsletter text at the available
width before scaling the message. A desktop width remains a preference
for single-column presentation tables, percentage wrappers and simple
legacy text columns. In a longer message, automatic layout tables can
also narrow their fixed cells, including banner rows and spacers. A
desktop article block at least 400 px wide can use its width as a cap.
The heuristic looks for at least 80 non-whitespace characters outside
`display:none` subtrees. Explicit minimum widths still inform fitting.

On a narrow screen a single row of two or three independent articles
can stack in source order. Each cell must contain a block, a link and
enough text for an article. The reader checks for less than 14 em per
article using the system text scale. Widening the view can restore the
original row. Data tables, explicit column tracks, spanning cells,
multi-row grids and `table-layout:fixed` keep their grid structure.

Links in a narrow cell can give up some side padding to stay tappable.
An image in a narrower inline link scales with its hit area. A table
that repeats the dimensions of its only banner can follow the scaled
image height. The usual fit scale and horizontal panning still apply to
content that cannot reflow. Use `onRenderReport` to inspect `fitScale`
and `fitOverflow`.

In `fitToWidth`, fixed tables start with the column widths specified by
the message. A nested table can reserve room for a payment link or a
linked image even if the neighbouring column asks for 100%. Fixed tables
with custom widgets that cannot report intrinsic dimensions fall back
to their authored column widths.

When space runs out, both fixed and automatic tables try to keep short
values together. A long reference spanning two columns can wrap before
the time in the row below it does. The reader can wrap `white-space: nowrap`
text inside a cell, including a block link, and reduce symmetric side
padding around a centred text button. Search and copy retain the original
reference, including hyphens. Explicit clipping and ellipsis still apply.

Use `linkHitArea: HtmlLinkHitArea.buttonCells` to make the padding around
a cell's only link tappable. This also works when mobile CSS changes the
cell to `display: block` or `inline-block`. Margins and gaps between
buttons remain outside the target. The default is `HtmlLinkHitArea.borderBox`.

A block or inline-block text link with visible overflow and no height
cap can grow beyond its positive CSS height when the label wraps.
The background and tap area grow with the label. An explicit
`overflow: hidden` or `max-height` still constrains the link.

### Message controls in the app's language

`DefaultHtmlEmailLocalizations.delegate` supplies English, Russian,
Ukrainian and Arabic. Regional variants use the same language. Other
languages fall back to English. These strings cover folding controls,
image status, content limits and screen reader actions for links. The
message's own language and writing direction stay independent.

This example uses Flutter widgets without Material. Add the Flutter SDK
package `flutter_localizations` to the host app for the selection menu
and the ambient writing direction.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

Widget reader(String html) => WidgetsApp(
  color: const Color(0xffffffff),
  supportedLocales: DefaultHtmlEmailLocalizations.supportedLocales,
  localizationsDelegates: const [
    GlobalWidgetsLocalizations.delegate,
    DefaultHtmlEmailLocalizations.delegate,
  ],
  builder: (context, _) => HtmlEmailScrollView(html: html),
);
```

In an existing app, keep its supported locales and add the reader delegate
to its delegates. For a single reader, set `HtmlRenderConfig.localizations`
to `DefaultHtmlEmailLocalizations.forLocale(const Locale('uk', 'UA'))`
or supply your own subclass of `HtmlEmailLocalizations`. This override takes
priority over the delegate. The const `DefaultHtmlEmailLocalizations()`
constructor always selects English.

## Analysis and custom rendering

`analyzeHtmlEmail()`, `analyzeHtmlEmailInIsolate()`, and
`analyzeParsedEmail()` return message data such as preview text, links,
resource references, suspected trackers, quotes, signatures, and unsupported
features. Use `extractHtmlPlainText()` for text extraction.
`estimateHtmlDocumentInsets()` reports per-side spacing estimates, with
`null` for an unknown side. `hasNoHtmlPageLayout()` helps hosts identify
messages that may benefit from host-owned spacing. Pass the render width and
matching config to layout-aware analysis.

### Font candidates and consent

Pass the reader's `HtmlRenderConfig` when analyzing a message. For a
resource of kind `HtmlResourceKind.font`, `fontStatus` describes how the
renderer would treat a source in the message's own CSS. This prediction
excludes host stylesheet overrides. For images the value is `null`.

| Status | Meaning |
| --- | --- |
| `loaderDisabled` | The config has no font loader. |
| `unsupported` | The renderer cannot use this source, format, URI or resolver. |
| `inactive` | The face does not apply to this message or viewport, or exceeds the font budget. |
| `eligible` | The source is a candidate for the loader. A cached face or earlier alternative may satisfy the request first. |
| `requiresPolicy` | The remote source also needs consent under the current remote image policy. |

For a remote candidate, `resource.fontStatusFor(policy)` returns
`blocked`, `eligible`, or `requiresRewrite` when a host callback must
decide the final URL. All other statuses stay the same. The check never
calls a rewriter or loader and makes no requests. `analysis.hasRemoteContent`
includes remote font candidates even while consent is pending. Use
`onImageReport` for the reader's actual image decisions.

### Render reports

`onRenderReport` reports layout timings, content limits, image and color
decisions, and sliver chunk counts. A lazy view can deliver another
snapshot as the reader scrolls. Keep these signals distinct.

| Signal | Meaning |
| --- | --- |
| `report.outcome` | The whole message rendered, was rejected, or failed to build. |
| `report.isPartial` | A rendered sliver needed a fallback in one or more chunks. `failedChunkIndices` contains the zero-based indices in the current plan. The original error reaches `onError`. |
| `report.limitsApplied.contains(HtmlContentLimit.tableGridSlots)` | The renderer stacked cells of a table that exceeded a grid limit. `tableGridSlotsUsed` counts the slots reserved by accepted grids. |
| `report.contentSize == null` | A rendered sliver may still be waiting for all chunk measurements. This alone says nothing about failures. |

When a lazy chunk fails to build, `errorBuilder` receives the visible text
of that chunk. The default fallback shows this text. If visibility cannot
be determined, the renderer supplies an empty string to keep hidden text
private. `HtmlMemoryBudget` tunes retained sliver chunks. `HtmlImageLoading`
configures image loading and memory use.

For custom elements, implement `HtmlElementHandler` and register it through
`HtmlRenderConfig.handlers`. Specify supported `tags` and optionally
`matches()`. The `HtmlRenderContext` lets the handler build children or
delegate to the default renderer with `buildDefault()`. Use
`userStyleSheet` for user-origin CSS or `customStylesBuilder` to add
declarations to individual elements. Supply `svgBuilder` to render sanitized
inline SVG with an app-selected renderer.

## HTML and CSS coverage

| Area | Coverage |
| --- | --- |
| Typography | Block and inline flow, headings, lists, whitespace modes, RTL, auto-link detection, and text selection. |
| Tables | Fixed and automatic layout, presentational HTML attributes, captions, collapsed borders, and row and column spans. |
| CSS cascade | Embedded and inline styles, user CSS, specificity, `!important`, cascade layers, inherited custom properties, common structural selectors, and supported `@supports` queries. |
| Logical sizes | In horizontal writing, `inline-size` sets width and `block-size` sets height. Their `min-` and `max-` variants set the corresponding limits. |
| Logical spacing | `margin-inline`, `padding-inline`, `margin-block`, `padding-block` and their `-start` and `-end` longhands. The block axis runs from top to bottom. A single value sets both sides. |
| Logical borders | `border-inline`, `border-block`, individual edges such as `border-inline-start`, and their width, style and color properties. |
| Responsive layout | Width and color-scheme media queries, floats and clearing, and flex row and column directions, wrapping, gaps, order, and alignment. |
| Grid and container queries | Explicit column tracks with row-by-row placement and width-based container queries when layout can resolve the container width. Named areas, manual placement and auto-fill grids use block flow. |
| Position and paint | Relative offsets, a subset of absolute positioning and translations, backgrounds, gradients, borders, and opacity. |
| Images | Raster images, `data:` and `cid:` sources, `picture`, `srcset`, `object-fit`, common `object-position` values and optional inline SVG. |

For example, `padding-inline: 12px 4px` puts 12 px on the right and
4 px on the left in an RTL block. A nested LTR block with the same rule
gets 12 px on the left. An explicit `padding-right` competes with the
declaration for that edge in the normal cascade. Similarly,
`border-inline-start: 4px solid` adds a right border in RTL and a left
border in LTR. The renderer supports horizontal writing only.

The renderer targets static mail. JavaScript, form submission, plugins, iframes,
CSS animation, external stylesheets, and Outlook VML are outside its scope.
Flutter and browser text shaping and layout can differ. Use the
`unsupportedFeatures` fields on `HtmlEmailAnalysis` and `HtmlRenderReport`
to inspect ignored features. Both include inline styles from the entire
sanitized body, even before the reader scrolls to a lazy chunk. Set
`HtmlAnalysisOptions.inlineCssDiagnostics` to `false` to skip the inline
checks during analysis. `HtmlDocumentFacts` always omits those checks.

`HtmlUnsupportedFeatureKind.cssSelector` reports a known pseudo-class or
pseudo-element (such as `:hover` or `::before`), `invalid-list`, or `limit`.
The report omits the original selector text. Counts describe the source
markup. A fallback declaration, inactive media query or hidden element can
make an ignored feature irrelevant to the visible message. Check the
render outcome, content limits and partial failures separately.
