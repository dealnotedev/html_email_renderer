# Mobile email reader comparison

The local integration tests open nine reference messages and 54 additional
inbox templates in a platform WebView and in both Flutter readers. All
inputs are reviewed and synthetic. A local PNG stands in for an attachment.
Remote photos stay blocked. The WebView dependency belongs to this test
app only.

## Run

Use a tablet or simulator with at least 680 × 480 logical pixels of
available space, default font settings and a system WebView. For iOS, use
macOS with Xcode and an iPad simulator. From the repository root run

```sh
dart packages/reader_parity/prepare.dart
cd build/reader_parity
flutter pub get
flutter devices
flutter test --no-pub --reporter expanded -d DEVICE_ID integration_test/reader_parity_test.dart
flutter test --no-pub --reporter expanded -d DEVICE_ID integration_test/inbox_test.dart
```

Replace `DEVICE_ID` with the chosen device. The preparation script creates
the Android and iOS projects under the ignored `build/reader_parity`
directory. Rerun it from the repository root after changing the harness
or fixture HTML. Keep this directory inside the checkout. The test shares
its local PNG with the widget tests.

On a phone with at least 390 × 480 logical pixels, add
`--dart-define=READER_PHONE=true` to each test command to skip widths above
390 px. For a focused inbox run add, for example,
`--dart-define=READER_SAMPLES=calendar_invite,rail_ticket`.

On macOS, boot an iPad simulator in Xcode and run
`dart packages/reader_parity/run_ipad.dart` from the repository root
to prepare the project, fetch its dependencies and run the WKWebView
comparison. If several iPads are booted, append the simulator UDID.
The runner leaves the simulator running.

## Reading the additional inbox templates

The [allowlist](inbox_paths.dart) covers 18 commerce, 18 work and 18
everyday messages. The test reads their checkpoints from the same HTML
headers as the widget suite. It measures each WebView at 320, 390 and
680 CSS pixels. At 320 px it repeats the Flutter checks with 200% text,
using the original WebView for content and URL checks. This scales Flutter
text in the test host. It does not modify Android accessibility settings.

Each browser run checks the visible text, resolves every anchor and calls
`elementFromPoint` on its text fragments after scrolling it into view.
Each Flutter reader must reveal each checkpoint and link, keep the words
inside the viewport and all ancestor clips, and dispatch exactly the
corresponding URL for each tapped fragment. The 54 templates must fit
without horizontal panning or reducing the overall scale. The readers also
share structural checks for columns, line breaks and hidden text with the
[widget tests](../../test/reader_acceptance/inbox_layout.dart).

The `READER_INBOX` JSON lines include the sample, reader, width, Flutter
text multiplier, link count, number of taps and blocked images. `webOverflow`
measures the extra scrollable width of the browser document. `webTop`
and `flutterTop` are the initial vertical positions of the primary action
(anchor box and text selection respectively). These positions are for
triage. Different fonts, text scaling, wrapping and image placeholders
can move them without harming usability. Search for `READER_FAILED` to
locate any failed checks.

For a visual review on a wide Android emulator with at least 656 × 1048
logical pixels of usable space, run the following in the prepared app.

```sh
flutter test --no-pub --reporter expanded -d DEVICE_ID integration_test/preview_android.dart
```

This displays 16 pairs at 320 px per pane, with WebView on the left and
`HtmlEmailScrollView` on the right. Capture the screen between
`READER_PREVIEW <id>` and `READER_PREVIEW_END <id>`. Each pair remains
visible for 2.2 seconds once both sides are ready.

## Nine reference messages

At widths of 320, 360, 390, 430 and 680 CSS pixels and a height of 480,
the test checks the browser viewport, text markers, link URL and a DOM
hit test after revealing the action. Flutter must render the message
without a partial fallback, find and reveal each marker on both axes,
and dispatch the same URL on a tap. The image-only invitation must decode
on both sides. The boarding pass exercises horizontal panning at the
minimum fit scale. The project thread exercises vertical scrolling.

The browser runs a fixed DOM probe with JavaScript enabled. Never put user
mail in this test. The browser receives the synthetic source with the CID
replaced by a data URI. Flutter applies its normal message sanitization
and resolves the CID through the attachment map. The probe does not open
the target URL.

### Android device matrix

Both runs used fresh x86_64 emulators, default Android font settings
and a 1080 × 2400 display. Each reading case is one template in one
Flutter reader at one width and text size. The two suites use the same
WebView reference for both Flutter readers. The tap count includes each
word fragment of the additional templates' links.

| Android | System WebView | Density | Reference cases | Inbox cases | Flutter taps |
| --- | --- | ---: | ---: | ---: | ---: |
| 14 (API 34) | 113.0.5672.136 | 420 dpi | 54 | 324 | 690 |
| 16 (API 36) | 133.0.6943.137 | 240 dpi | 90 | 432 | 938 |

All 900 reading cases passed. The 54 inbox templates fit at full scale
in both Flutter readers. At 320 and 390 px, the WebView documents for
`rail_ticket`, `library_due` and `data_balance` needed horizontal scrolling
to see all content. The Flutter layouts reflowed the fixed-width tables.
In `price_watch`, Flutter reserved the blocked photo's declared space.
The WebView collapsed the photo to its alternative text. Both readers
kept the action reachable. The existing boarding pass still exercises
intentional horizontal scrolling.

The test checks the Flutter host dimensions exactly and the WebView CSS
layout viewport within one CSS pixel. The `READER_VIEWPORT` lines record
the first sample's browser layout width, visual width and scale at each
requested width. On Android 14 at a device pixel ratio of 2.625, the
390 px host reported a 391 px CSS layout viewport and a 391.24 px visual
viewport. A media query on that exact boundary may differ.

## Geometry

Each successful case prints a `READER_PARITY` JSON row with the sample
ID, reader, viewport width, fit scale and geometry arrays in the order
`[left, top, width, height]`. The initial Flutter box is divided by the
fit scale to compare document coordinates before search or scrolling.
`delta` is Flutter minus browser in CSS pixels, rounded after subtraction.
For text, Flutter measures selection boxes and the browser measures a
DOM Range around the link's contents. Both measure the image itself for
the invitation. Selection heights can vary with font fallback.

For text links, `highlight` is the union of the active search fragments
reported by `currentMatchRects`, converted back to document coordinates.
The test compares its horizontal edges with the Flutter text selection.
For a standalone link it also checks the highlight stays inside its
paragraph vertically.

When a paragraph contains only the text link, the test also records
`platformParagraph`, `flutterParagraph` and `paragraphDelta` in the
order `[top, height]`. The test requires those paragraph heights to agree
within 0.5 px. It also checks the horizontal position of the project
thread link and the vertical position of the Japanese receipt link
within 1 px. The bold total and regular receipt number must occupy
equally tall lines.

### Logical sizes and edges

A separate synthetic document places a left-to-right receipt above a
right-to-left delivery card and a final line. At 320 px the cards use
90% of the viewport. At 680 px the 480 px cap applies. The test measures
how the padding, margins and competing logical and physical borders
position each line.

For both Flutter readers, the test compares each paragraph box with the
browser's `getBoundingClientRect()` within 0.5 CSS px per coordinate.
These four cases produce 12 `READER_LOGICAL` rows. Each records the
line, viewport width, reader, `platformBox`, `flutterBox` and `delta` in
the same coordinate order as the link measurements.

### Android reference run

Android 36 x86_64 emulator, 1080 × 2400 at 240 dpi, WebView
133.0.6943.137, Flutter 3.47.1, `webview_flutter` 4.14.1. All 90 action
cases and four logical layout cases passed. Both readers produced the
same results. All 48 coordinates in the logical layout cases matched
the WebView values at the recorded precision. The table gives link
selection or image differences in CSS pixels. The shop offer's second
value is for the two-column layout at 680 px.

| Sample | Δ left | Δ top | Δ width | Δ height |
| --- | ---: | ---: | ---: | ---: |
| Sign-in code | 0 | −0.04 | 0 | +0.08 |
| Receipt | 0 | −0.04 | 0 | +0.08 |
| Arabic appointment | +0.01 | −2.29 | −0.01 | +8.58 |
| Boarding pass | 0 | −0.04 | 0 | +0.08 |
| Image invitation | 0 | 0 | 0 | 0 |
| Shop offer | 0 | −0.53 / −0.28 | 0 | +0.08 |
| Project thread | 0 | +1.46 | 0 | +0.08 |
| Japanese payment | 0 | −1.08 | 0 | −0.17 |
| Hebrew delivery | +0.01 | −2.29 | −0.01 | +3.12 |

All measured standalone action paragraphs were 20 px high in both
engines. Their top offsets differed by 0.01 px for Arabic, Hebrew and
the Japanese receipt, and 1.50 px for the thread. The Japanese offset
had been 3.34 px before accounting for the bold amount and snapping
the collapsed borders to the pixel grid. Search highlights measured
20 px in Arabic, Hebrew and Japanese. Raw Flutter selection heights
were 27.24, 21.79 and 23.17 px respectively.

This reference run covers one actionable link per template. It does not
measure real-world inbox coverage or WKWebView behavior.
