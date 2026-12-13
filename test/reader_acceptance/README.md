# Message reader acceptance tests

Run `flutter test --no-pub test/reader_acceptance` from the repository root.
The normal CI test job also picks up this suite.

The matrix exercises `HtmlEmailView` and `HtmlEmailScrollView` with
`fitToWidth` at 320, 360, 390, 430 and 680 logical pixels. It uses synthetic
mail, Flutter's block test glyphs and bundled fonts. The results measure these reader actions.
They cannot estimate compatibility across a real inbox or establish pixel
parity with a platform WebView.

For device runs using the synthetic HTML fixtures, see the
[Android WebView and WKWebView comparison](../../packages/reader_parity/README.md).

| Message | Required behavior |
| --- | --- |
| Sign-in | Find the full code across inline elements and resolve a relative link. |
| Receipt | Keep the invoice number, date and amount accessible. Preserve the PDF query string. |
| Appointment | Show Arabic text alongside a booking ID and time. Activate the correct link. |
| Boarding pass | Reveal text across a wide layout and tap the action in the last paragraph. At 360 px, also reach it with Tab and activate it with Enter. |
| Replies | Find text at multiple quotation depths. |
| Newsletter | Find multilingual text and open the intended HTTPS and mail links. |
| Buttons | Activate each button independently. |
| Image invitation | Decode the local CID attachment, keep its image within the viewport and follow its link. |
| Shop offer | Stack the products at phone widths, show both columns at 680 px and retain both query parameters on the offer link. |
| Project thread | Reveal terms at multiple reply depths and activate the draft link below the first screen. |
| Japanese payment | Keep the total beside its row label and open the Japanese receipt. |
| Hebrew delivery | Preserve the left-to-right tracking ID in Hebrew text, find the time and activate the shipment link. |

The nine platform samples also exercise both readers with 200% text
scaling in a 320 × 480 viewport. The tests check individual word boxes
against the viewport and the clipping rectangles reported by ancestors.
This excludes trailing spaces at line breaks. Each fragment of a link
label must independently activate the expected URL.

## Layout and readability

[structural_layout_test.dart](structural_layout_test.dart) adds 28 focused
checks across both readers. They cover adjacent buttons, a mobile table
cell whose text grows above another action at 200% scale, RTL order, a
two-line confirmation above a cancel action, image-only tickets, inline
logos and buttons next to enlarged text, and
fixed tables whose first column asks for most or all of the width.
They check separation and hit targets across different text sizes.

[order_actions_test.dart](order_actions_test.dart) uses the bundled Roboto
font and a synthetic Russian order confirmation. Eight checks cover both
readers at 320 px with 100% and 200% text, 390 px with 200% text and
680 px with 100% text. The ID and price must share a row, the last four
digits must stay together and all four links must work. To visually
inspect the box reader's full message at those sizes, run

```sh
flutter test --no-pub --dart-define=HTML_EMAIL_RENDERER_ORDER_PREVIEWS=true test/reader_acceptance/order_actions_test.dart
```

This writes four PNG previews under `build/order-*.png`. The assertions
use visible text, relative positions and actual actions. They allow
changes in font rasterization and line breaks.

[nested_tables_test.dart](nested_tables_test.dart) adds 18 focused checks
for nested payments, merged cells, long references, linked images and the
text size around fluid banners. It also runs a concert ticket through both
readers at the same four sizes as the order confirmation. The ticket
combines `rowspan`, `colspan`, a nested button and a mobile layout for
the secondary links. The tests find the full ticket number and tap its
fragments, the button label and padding, the map and the calendar link.
To write the four box reader captures under `build/ticket-*.png`, run

```sh
flutter test --no-pub --dart-define=HTML_EMAIL_RENDERER_TICKET_PREVIEWS=true test/reader_acceptance/nested_tables_test.dart
```

[responsive_cells_test.dart](responsive_cells_test.dart) adds 20 checks
for the default link policy and `buttonCells` on desktop and mobile.
It checks the URL dispatched from labels and padding, gaps between
buttons and the order of RTL cells.

## Images and backgrounds

[responsive_images_test.dart](responsive_images_test.dart) checks a
banner and an inline logo through consent, delayed decoding, failure,
retry and a missing CID attachment. It covers compact and hidden
placeholders, height limits, borders and an incorrect authored ratio.
[image_focus_test.dart](image_focus_test.dart) checks the visible
regions of a three-colour image and the diagnostics for unsupported
positions. [backgrounds_test.dart](backgrounds_test.dart) samples a
fallback gradient on both sides of tile joins with a blocked photo.

[lake_route_test.dart](lake_route_test.dart) renders a newsletter at
320 px with 100% and 200% text and at 390 and 680 px with 100% text.
A local illustration stands in for the remote image. The tests tap the
same spot before and after consent, check that the headline stays in
place and follow the map link. To capture the blocked and loaded states
of the box reader under `build/lake-*.png`, run

```sh
flutter test --no-pub --dart-define=HTML_EMAIL_RENDERER_LAKE_PREVIEWS=true test/reader_acceptance/lake_route_test.dart
```

## Additional fixtures

[fixture_coverage_test.dart](fixture_coverage_test.dart) runs eight
synthetic and four calibration fixtures through the same five widths
and both readers. They exercise hidden preheaders, responsive columns,
tables, dark themes, bidirectional text, combining marks, emoji and
font stacks. These and the preceding suites cover 27 templates in 284
cases, plus 107 focused checks.

To write a per-case report for the 120 additional cases, run

```sh
flutter test --no-pub --dart-define=HTML_EMAIL_RENDERER_FIXTURE_REPORT=true test/reader_acceptance/fixture_coverage_test.dart
```

`build/reader-fixtures.jsonl` contains fixture IDs, progress, action
counts and render diagnostics. It omits HTML, message text and URLs.
These fixtures must also render without reported limits or unsupported
features. The RTL fixture checks the position of the first table cell
inside the section's logical padding.

## Inbox examples

[inbox_test.dart](inbox_test.dart) adds 432 cases across 54 more templates.
The [mobile comparison](../../packages/reader_parity/README.md#reading-the-additional-inbox-templates)
uses the same templates and layout checks with device fonts. It checks
secondary actions as well as the primary links.
The complete reader suite covers 81 templates and 865 tests. Each of
[commerce](../fixtures/inbox/commerce), [work](../fixtures/inbox/work)
and [life](../fixtures/inbox/life) has 18 synthetic messages. Examples
include card statements, marketplace orders, code reviews, meeting
requests, forwarded mail, long replies, tickets and newsletters.

Both readers run at 320, 390 and 680 logical pixels with 100% text and
at 320 with 200% text. These templates must fit without global shrinkage
or horizontal panning. Each test searches for the text markers, verifies
that the words are visible inside a 480 px high viewport and taps every
fragment of the main link. Selected cases also check relative positions
of columns, totals, labels and controls in the fully built box reader.

To add an inbox example, use a unique filename in one of the three
directories. Start the file with a single line in this format.

```html
<!-- {"title":"Счёт за май","markers":["Invoice 42","Due in May"],"action":"View invoice"} -->
```

Use unique, case-sensitive markers in separate parts of the message.
The action must point to `https://example.test/<filename-without-extension>`.
Use fictional data throughout. The gallery includes the filename and
title, and stores the visible contents as images.

## Typography, dark mode and conversations

These 42 checks run on the same public views as the inbox examples.

- [Typography](typography_test.dart) covers inline icons beside large
  numbers, zero-font wrappers, spacer heights, line breaks, signature
  links and a tracking number that remains searchable after wrapping.
- [Dark mode](dark_readability_test.dart) samples painted pixels at
  three positions along gradient labels, checks both placements of a
  transparent image, and verifies an author's own dark button colors.
- [Conversations](thread_reading_test.dart) checks the visible reply
  after scrolling or searching, changes above the viewport, accessible
  toggles and deeply nested quotes, including RTL text at 200%.

For eight screenshots of a pickup notice and a conversation at 320 px,
run the optional export below. It writes `build/reading-*.png` with
both color schemes, two text sizes for the notice and both fold states
for the conversation. These illustrations are outside the inbox count.

```sh
flutter test --no-pub test/reader_acceptance/preview_reading.dart
```

## Offline gallery

From the repository root run the optional export and open
`build/reader-gallery.html`. This command runs separately from CI.

```sh
flutter test --no-pub test/reader_acceptance/preview_examples.dart
```

The export captures `HtmlEmailView` in four configurations per sample.
Its 336 views cover all 81 templates plus three reduced mail fragments
from [emails](../fixtures/emails). Remote images stay blocked. Each
view includes all vertical capture tiles. The intentionally wide boarding
pass shows its initial horizontal position. Search, categories and
side-by-side views work offline. The gallery embeds PNGs and has no
live email links.

The gallery and inbox checks use a test stylesheet to select the bundled
Roboto and Roboto Mono. For additional script coverage on Windows, add
`--dart-define=HTML_EMAIL_RENDERER_PREVIEW_FONT_DIR=C:/Windows/Fonts`
to the export command. The optional directory must contain the Arial,
Yu Gothic and Segoe UI Emoji files listed in [preview_examples.dart](preview_examples.dart).
Only screenshots are embedded. Missing glyphs are possible without
these fonts. See the [screenshot audit](../golden/README.md) for the
separate golden tests.

## Extending the matrix

1. Put an approved, sanitized HTML sample under `test/fixtures/reader_acceptance/`.
   Replace addresses, identifiers, tracking parameters and tokens with
   fictional equivalents. Keep word lengths, direction, CSS and image sizes
   representative. Use local image bytes and reserved example domains.
2. For a single text link, add a record to
   [extended_samples.dart](extended_samples.dart) and any layout assertions to
   [extended_messages_test.dart](extended_messages_test.dart). Use
   `_messages` in [message_actions_test.dart](message_actions_test.dart) for
   messages with multiple links. Choose unique markers and link labels,
   with the expected final URL for each label. Use a dedicated test when
   the action has no text label. The platform comparison also loads the
   entries in `extended_samples.dart` with a browser probe. Only add reviewed
   synthetic messages there.
3. Run the suite. Each text marker must be found once and its glyphs must
   fit on screen after search. Each tap must deliver exactly one expected
   URL. For a failure, keep the original width and reader in the regression
   test while reducing the fixture.

Count distinct templates separately from width and reader combinations.
For a release evaluation, keep a separate set of unseen examples and record
results by message category and platform.
