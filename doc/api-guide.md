# HTML Email Renderer API guide

Import `package:html_email_renderer/html_email_renderer.dart` for the public
API. The exports cover Flutter views, rendering configuration, preparation,
message analysis, and extension points.

## Views and controllers

| API | When to use it |
| --- | --- |
| `HtmlEmailView(html: ...)` | Embed a width-bounded message body in a reader that owns its scroll view. |
| `HtmlEmailScrollView(html: ...)` | Display a single long message in its own scroll view, optionally with a `header` and `footer`. Supply bounded height, for example inside `Expanded`. Another message in the same view starts at the top. Give the view a `PageStorageKey` per message to return to the paragraph the reader left. |
| `SliverHtmlEmail(html: ...)` | Put a message in a `CustomScrollView`. In a thread, give each message a stable key and its own controller. Wrap the scroll view in a `SelectionArea` to share selection across messages. With a `PageStorageKey` on the scroll view, the thread returns to the paragraph the reader left. |
| `.plainText` on any view | Display decoded `text/plain`. Supply the format and `delsp` options if the source uses `format=flowed`. |
| `HtmlEmailView.document` | Reuse a synchronously parsed `ParsedEmail`. |
| `.prepared` on any view | Reuse a `PreparedHtmlEmail`. |
| `.future` | Render a pending `Future<PreparedHtmlEmail>`. Use `placeholderBuilder` while it completes. |

Keep each `HtmlEmailController` in its owning `State`, attach it to one
message view at a time, and dispose it with the owner.

- Wait for `waitForLayout()` before layout-dependent work. It returns
  `false` if the view detaches, is disposed, or replaces the message before
  layout completes.
- Call `find(query)`, `findNext()`, and `findPrevious()` for in-message search.
  Sliver search includes chunks outside the viewport.
- Use `copyDocumentText()` to copy the full message text. Sliver selection
  works across the chunks currently built. Exact sliver content size becomes
  available once all chunks have been measured.
- Set `quotedText` to configure quote folding. A `HtmlQuotedTextController`
  can expose that state to the host. Forwarded messages stay visible by
  default. Outlook marks replies and forwards alike, so pass the message's own
  subject as `HtmlQuotedTextConfig.messageSubject`: `FW:` keeps the message
  visible and `RE:` folds the history. Without a subject, the message stays
  visible when the text above it is only a short note such as "FYI".
- Enable visual zoom with `HtmlRenderConfig.zoom`. Use
  `HtmlZoomController` to read or reset the scale. Set
  `HtmlZoomConfig.doubleTapScale` to `null` if link taps should fire without
  waiting for the double-tap timeout.
- Use `captureImageTiles()` for image export or print. The controller disposes
  each tile after the awaited callback. For small captures,
  `captureImages()` returns images the caller owns and must dispose. A capture
  is as wide as the view: columns that a wide table scrolls to are not in the
  image. To export a message whole, show it with
  `HtmlOverflowStrategy.fitToWidth`, and lower `fitToWidthMinScale` when its
  content is more than twice as wide as the view.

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

An offset the view opens at (`ScrollController.initialScrollOffset`, or one
restored from `PageStorage`) is kept while the message is awaited.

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

Use `HtmlRemoteImagePolicy` for app-managed allowlists or an image proxy.
A custom `HtmlImageResolver.resolveRequest(HtmlImageRequest)` controls
its own fetches and caching. Use `blockedImageInfoBuilder` for a custom
placeholder and `onImageInfoTap` for an image viewer.

| Platform | Built-in transport after consent |
| --- | --- |
| Android, iOS, Linux, macOS, Windows | The native client enforces response size, redirects, private-network filtering, timeouts, and concurrency limits. |
| Web | The browser loads approved sources, with an image-element fallback for some non-CORS images. Use a host-controlled proxy if you require server-side bounds. Use a no-referrer policy on the host page. |

`HtmlRenderConfig` bounds HTML, DOM nodes and nesting, CSS size and rule
count, selector work, and layout nesting. Define `contentLimitBuilder` and
`onRenderReport` to surface limits in the UI.

The default image resolver bounds inline payloads, decoded dimensions
(`maxDecodedImageDimension`, `maxDecodedImagePixels`), and the size of the
source (`maxSourceImagePixels`, 64 megapixels by default). An animated image
above the decoded limits shows its first frame. An image above the source
limit fails with `HtmlImageLoadFailure.tooLarge` before its pixels are
decoded. A JPEG that is not progressive may have four times as many pixels.

The default `HtmlSanitizer` is meant for native rendering. Use
`HtmlSanitizer.forSerialization()` when preparing HTML to serialize in a reply
or pass to a browser. It also removes comments, including Outlook conditional
blocks, and replaces `<noscript>` with its content, because a serializer would
write that text back as markup.

Installed and app-bundled fonts work by default. A `fontLoader` lets the host
opt in to trusted `@font-face` sources. Remote fonts require consent and the
bounded built-in remote font transport is available on native platforms.

## Appearance, selection, and accessibility

| Setting on `HtmlRenderConfig` | Behavior |
| --- | --- |
| `colorMode: HtmlEmailColorMode.auto` | Follows brightness, honors author schemes, and adapts simple messages in dark appearance. |
| `colorMode: HtmlEmailColorMode.original` | Uses the light media query and preserves author colors. |
| `colorMode: HtmlEmailColorMode.dark` | Requests dark author styles and otherwise adapts message colors while preserving image pixels. |
| `brightness`, `darkBackgroundColor` | Match the host theme and dark canvas. Pass the app theme brightness when it differs from platform brightness. |
| `overflow: HtmlOverflowStrategy.adaptive` | The default. Reflows the message to the width of the view and keeps words and numbers whole. A table, `<pre>` line, or fixed-width block that still does not fit scrolls sideways on its own. |
| `overflow: HtmlOverflowStrategy.clip` | Reflows the same way, breaks words in tables that are too wide, and clips what does not fit. |
| `overflow: HtmlOverflowStrategy.fitToWidth` | Scales the whole message down after responsive styles apply. `fitToWidthMinScale` controls the readability floor. A sliver lays the message out as one chunk. |
| `overflow: HtmlOverflowStrategy.horizontalScroll`, `scrollableBlocks` | Keep authored widths and pan the whole message, or each wide block. |
| `fallbackHorizontalPadding` | Adds padding to sides without an authored text gutter. The default is zero. |
| `selection`, `accessibility`, `localizations` | Configure selection controls, keyboard behavior, motion preferences, and localized message UI. |

The box and scrolling views use Flutter's `SelectableRegion`. Register
Flutter's `GlobalWidgetsLocalizations.delegate` for localized selection menus.
Use `HtmlSelectionConfig(enabled: false)` to disable selection. A host
`PageView` around the message gets horizontal touch swipes only then.

Under `adaptive`, a box with a fixed width and `max-width: 100%` fits the view
together with its padding, and a table grows up to the width of the view for a
line that does not wrap before that line scrolls. The sliver views build a
message inside a body or wrapper with a fixed width that does not fit as one
piece, so a very long one opens more slowly than under `clip`, about three times
for 150 KB. Scrolling stays smooth.

Text follows the system text size from `MediaQuery.textScalerOf`. CSS lengths
such as padding, margins, and widths keep their size. An image in a line of
text grows with that line, and an image displayed as a block does not.

## Analysis and custom rendering

`analyzeHtmlEmail()`, `analyzeHtmlEmailInIsolate()`, and
`analyzeParsedEmail()` return message data such as preview text, links,
resource references, suspected trackers, quotes, signatures, and unsupported
features. Pass the message's subject as `HtmlAnalysisOptions.messageSubject` so
that the analysis tells Outlook forwards from replies as the view does. Use
`extractHtmlPlainText()` for text extraction.
`estimateHtmlDocumentInsets()` reports per-side spacing estimates, with
`null` for an unknown side. `hasNoHtmlPageLayout()` helps hosts identify
messages that may benefit from host-owned spacing. Pass the render width and
matching config to layout-aware analysis.

`onRenderReport` reports layout timings, content limits, image and color
decisions, and sliver chunk counts. `HtmlRenderReport.wideContent` lists the
tables, preformatted text, and blocks that are wider than their space, with
their natural and available widths. `HtmlMemoryBudget` tunes retained sliver
chunks. `HtmlImageLoading` configures image loading and memory use.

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
| Responsive layout | Width and color-scheme media queries, floats and clearing (including `::before` and `::after` clearfixes; other generated content is not rendered), and flex row and column directions, wrapping, gaps, order, and alignment. |
| Grid and container queries | Explicit column tracks with row-by-row placement and width-based container queries when layout can resolve the container width. Named areas, manual placement and auto-fill grids use block flow. |
| Position and paint | Relative offsets, a subset of absolute positioning and translations, backgrounds, gradients (also through text with `background-clip: text`), `-webkit-text-fill-color`, borders, and opacity. |
| Images | Raster images, `data:` and `cid:` sources, `picture`, `srcset`, `object-fit`, and optional inline SVG. |

The renderer targets static mail. JavaScript, form submission, plugins, iframes,
CSS animation, external stylesheets, and Outlook VML are outside its scope.
Flutter and browser text shaping and layout can differ. Use the
`unsupportedFeatures` fields on `HtmlEmailAnalysis` and `HtmlRenderReport`
to inspect which features a message uses.
