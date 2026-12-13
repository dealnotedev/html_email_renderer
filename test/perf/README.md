# Profiling the scrolling reader

Run this optional profile on an idle host, with the same Flutter SDK and
the same test assets for each revision. The file is outside default test
discovery. Save the output before the next run.

```sh
flutter test --no-pub --concurrency=1 test/perf/reader_profile.dart
flutter test --no-pub --concurrency=1 --plain-name thread test/perf/reader_profile.dart
```

The first command measures three synthetic messages in a 375 × 600
logical pixel viewport. All use `HtmlEmailScrollView` and the default
overflow mode. The second command isolates scrolling from JIT warm-up
by the digest and fixed-block scenarios. Each command overwrites
`build/reader-profile.json` with just the scenarios it ran.

| Scenario | Workload |
| --- | --- |
| `digest` | 400 linked cards inside nested block wrappers |
| `fixed` | 5,000 adjacent fixed-height blocks below the first screen |
| `thread` | 5,000 paragraphs and quotes, with links |

Each opening uses a fresh view. After one warm-up, `openUs` is the median
elapsed time of five initial `pumpWidget` calls. `buildUs` is the median
build phase reported by the renderer. `renderObjects` includes the test
host and `paragraphs` counts mounted `RichText` widgets, including offscreen
ones. `initialAlive` only counts chunks tracked by a lazy plan. These
counts describe the widget tree after settling, not heap size.

The thread measures 70 jumps of 120 logical pixels, first without a query
and then with the highlights for `paragraph` already active. After ten
warm-up jumps, `medianUs` and `p95Us` describe one jump and pump. Each
`samplesUs` array contains the measurements used for its summary.
`peakCached` includes the warm-up jumps. Repeat in alternating revision
order to check variability. Flutter Test timings include debug work and
host scheduling. Measure frame deadlines, raster time and process memory
on a device in profile mode.

## Regression checks

```sh
flutter test --no-pub test/sliver_newsletter_test.dart test/sliver_find_scroll_test.dart test/sliver_chunk_identity_test.dart test/image_scroll_budget_test.dart test/table_row_positions_test.dart --exclude-tags perf
flutter test --no-pub --concurrency=1 --tags perf test/sliver_newsletter_test.dart test/table_row_positions_test.dart
```

The first command checks layout, navigation, work per scroll and the
Flutter image cache after a one-pixel scroll with a full decoded image
budget. The second compares planning 3,000 and 15,000 fixed-height blocks
and relayout of a sparse table with 2,000 and 10,000 spacer rows. These
checks use growth ratios. The optional profile does not set CI thresholds.
