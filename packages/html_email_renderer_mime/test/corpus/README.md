# Offline email corpus

Use this opt-in check to find messages worth inspecting in the native box
reader. The widget tests use Flutter Test on the host, bundled Roboto,
a 480 logical pixel tall viewport, original author colors, `fitToWidth`
and selection disabled. They do not measure device fonts, TalkBack, the
scrolling sliver reader or Android WebView.

## Inputs

Put **copies** of approved `.eml`, `.htm` or `.html` files under
`build/reader-corpus/input/` at the repository root, or prepare the public
sample below. This directory is ignored by Git and disposable on a clean
build. The reader accepts files up to 32 MiB each. It uses the companion
parser's normal body selection, MIME charset and transfer decoding,
Content-Location and local inline resources. It skips decoding file
attachments. Standalone HTML is decoded with the same charset detection.

The directory is local. Keep original messages, URLs, sender metadata,
debug logs and screenshots out of Git and external reports. Do not copy
real messages to the [browser comparison](../../../reader_parity/README.md)
or the public gallery. The runner uses no browser, no font loader from
email, no external link handler and the default remote-image block.
The tap callback only records destinations in memory. The normal MIME
test suite discovers the synthetic tests here, never the corpus entry point.

### Reproduce the public sample

Fetch these three sources separately. Keep the source files under the
repository's ignored `build/corpus-public` directory.

| Source | Local path relative to that directory | Selection |
| --- | --- | --- |
| [Princeton CITP public mailbox](https://github.com/citp/email_tracking#mailbox) ([archive](https://webtransparency.cs.princeton.edu/email_tracking/mailbox.tar.bz2)) | `mailbox.tar.bz2` | Largest EML up to 256 KiB with an HTML body per exact From domain. Take 900 domains in SHA-256 order. |
| [FiveThirtyEight](https://github.com/fivethirtyeight/candidate-emails/tree/94aa00dd05aa9afe70b8549f99932bf915008e97) | `five/emails/` | Longest HTML file after line-ending normalization in each of 22 list directories. |
| [Partiu fixtures](https://github.com/thiagodsti/partiu/tree/af0e786c4926197cdbab25cfb37ac7133afce241/backend/tests/fixtures) | `partiu/*_anonymized.eml` | All 11 anonymized travel examples. Preserve original bytes, including line endings. |

From the repository root, run
`python3 packages/html_email_renderer_mime/test/corpus/sample_public.py`
with Python 3.13 or later (`py -3` on Windows). The script checks source
digests, reads the archive as a stream and refuses to overwrite existing
input. It removes top-level headers except those needed for MIME and
assigns numeric file names. Bodies and inline parts can still contain
identifiers, tracking tokens and original links. Keep the source and
selected mail local. Only numeric diagnostics and synthetic reproductions
should leave this directory.

These are 933 distinct files, heavily weighted toward older promotional
mail. Template reuse, selecting larger examples and grouping by domain
bias the sample. Add a separate set of recent statements, receipts,
enterprise correspondence and conversation threads before making an
inbox-wide estimate.

## Run the three configurations

From `packages/html_email_renderer_mime`, after `flutter pub get`, run

```sh
flutter test --no-pub --reporter expanded test/corpus/run.dart
flutter test --no-pub --reporter expanded --dart-define=CORPUS_WIDTH=390 test/corpus/run.dart
flutter test --no-pub --reporter expanded --dart-define=CORPUS_SCALE=2 test/corpus/run.dart
```

Each run writes a summary and one JSON line per message under
`build/reader-corpus/results-<width>-<scale>x.{json,jsonl}` at the repository
root. The summary starts with `complete: false` and changes to true only
after all rows have been written. A non-rendered case or Flutter error
fails the test after the full batch. Other flags are review candidates.

IDs are one-based positions in the sorted list of relative URI paths.
Keep the input unchanged when comparing runs. Only the allowlisted top
directory names in [input.dart](input.dart) become categories. Other
names become `other`. To repeat selected cases without overwriting a
full report, use the numeric IDs and the same width and scale. For example

```sh
flutter test --no-pub --dart-define=CORPUS_IDS=11,35,568 test/corpus/run.dart
flutter test --no-pub --dart-define=CORPUS_IDS=382 --dart-define=CORPUS_SCALE=2 test/corpus/run.dart
```

## Comparing runs

Before changing the renderer, save the completed JSONL files in a
separate directory under `build/reader-corpus`. Repeat the same runs with
the same files, fonts and SDK. For example, with a copy in `baseline`,
run this from `packages/html_email_renderer_mime`.

```sh
dart test/corpus/compare.dart ../../build/reader-corpus/baseline/results-320-1x.jsonl ../../build/reader-corpus/results-320-1x.jsonl
```

The command emits counts, IDs with newly reported issues, and IDs with
fewer confirmed taps. A failed render cannot resolve a warning. It rejects
mismatched viewports, text scales, groups and ID sets. Numeric IDs refer
to file order, so the comparison cannot detect a change of content at
the same path.

## Interpreting the output

- Check `outcome`, `frameworkErrors`, `partial`, `limit` and `analysis`
  first. The runner withholds exception strings and framework diagnostics
  because they can quote the input. `noBody` includes encrypted messages.
  `blank` and `imagesOnly` separate zero-word layouts by image availability.
- `clipped` counts word boxes extending over a clip or horizontal edge by
  more than 1 px and text truncated by the paragraph. An ellipsis or a
  scrollable wide document can trigger it. `overlaps` counts fragments
  intersecting text from another paragraph by more than 2 px horizontally
  and 40% of the shorter height. These are layout boxes, not pixel coverage.
  A 1 × 1 ancestor clip usually hides an alternative deliberately.
- `shrink` marks a fit scale below 75%. `tiny` marks at least a quarter of
  words with selection boxes below 9 logical px. `pan` marks more than
  1 px of horizontal scrolling. `gap` means at least 480 px before or
  between visible text, which can include artwork or blocked images.
- `linksSampled` covers up to eight evenly spaced distinct destinations
  among visible links in the sanitized analysis. The probe excludes local
  fragments, locates text or image targets, reveals them and compares the
  actual callback with the expected URL. The four outcomes are `linksTapped`
  (exactly one matching callback), `linksMissing` (no matching target),
  `linksUnreachable` (no usable hit or callback) and `linksWrongTarget`
  (different or multiple callbacks). `linksImageOnlyMissing` is a subset
  of `linksMissing`. Repeated labels, hidden alternatives, links lost
  before analysis and remote images without a box limit what can be inferred.

For each confirmed defect, reduce the message to synthetic HTML with
fictional text and example domains. Verify the failure and its fix at
the same width and text scale in a regular widget test. The first public
batch yielded the following reduced test cases.

| ID | Failure | Regression |
| --- | --- | --- |
| 11 | Percentage columns ignored their minimum widths and overlapped on a phone. | [Column wrapping](../../../../test/fit_width_constraints_test.dart) |
| 35 | A mobile table inside a zero-width float lost the width and hit areas of its cells. | [Table hit areas](../../../../test/link_hit_area_test.dart) |
| 382 | At 200% text, a fixed-height mobile cell put a link on the next action. | [Action separation](../../../../test/reader_acceptance/structural_layout_test.dart) |
| 568 | An empty inline run next to a float broke layout of the whole message. | [Float wrapping](../../../../test/float_text_wrap_test.dart) |

## Public sample after the four fixes

Flutter 3.47.1 on Windows, 933 files per configuration. All 2,799 layouts
reported a rendered body without a framework error. No sampled action
dispatched a different URL. These figures describe this particular batch.

| Width and text | Shrink | Tiny | Clipped | Overlap | Gap | Pan | Correct callbacks / sampled |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 320 px, 100% | 393 | 313 | 15 | 1 | 128 | 17 | 6,663 / 6,801 |
| 390 px, 100% | 365 | 207 | 13 | 1 | 142 | 2 | 6,671 / 6,801 |
| 320 px, 200% | 294 | 1 | 40 | 12 | 169 | 35 | 6,656 / 6,801 |

Layout columns count messages with a signal and can overlap. Of 413
unconfirmed actions, 251 had no matching target (240 were image-only)
and 162 had no usable hit or callback. A successful render alone cannot
establish readability. Inspect fixed desktop layouts and links on
blocked images first.

## Same sample after adaptive layout

The same files, SDK, fonts, link sample and warning thresholds were used.
Both runs completed all 2,799 layouts without a framework error.

| Width and text | Shrink | Tiny | Clipped | Overlap | Gap | Pan | Correct callbacks / sampled |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 320 px, 100% | 147 | 99 | 15 | 1 | 143 | 4 | 6,663 / 6,801 |
| 390 px, 100% | 112 | 58 | 14 | 1 | 159 | 1 | 6,671 / 6,801 |
| 320 px, 200% | 76 | 1 | 40 | 9 | 182 | 14 | 6,659 / 6,801 |

No message lost confirmed taps. Three more actions reached their intended
targets, with zero wrong destinations. No new messages triggered the tiny,
pan or overlap checks. The gap check fired more often as the reader kept
images and their reserved spaces larger. In case 708 a table kept a
600 px height after its banner shrank to 300 px. The [banner tests](../../../../test/fit_width_images_test.dart)
cover this case and clicks near a scaled image's edge.

Of the newly flagged clipping cases, 599, 773, 211, 358 and 733 involved
first-line selection boxes extending just above the viewport. A local
raster check found no ink above it. Case 78 still needs attention at
200% text. One link's word box crosses the right edge by about 6 px.
The [adaptive layout tests](../../../../test/adaptive_email_layout_test.dart)
cover the underlying table, typography, resize and hit-testing rules
using synthetic examples.
