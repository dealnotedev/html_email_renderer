# Renderer tests

Run the main suite with `flutter test --exclude-tags 'perf || golden || web'`.
Run browser tests with `flutter test --platform chrome test/web`. Fixtures
contain synthetic messages. The test-only Roboto assets have their own
[license notice](fonts/roboto_license.txt).

Use `flutter test --update-goldens test/golden test/snapshot` to update the
visual and text baselines after an intentional rendering change. Review the
resulting diffs. The default golden tolerance is 0.5% of pixels. Override it
with `--dart-define=HTML_EMAIL_RENDERER_GOLDEN_TOLERANCE=0.005`.

Run `flutter test --tags perf` for performance checks. Tune shared-runner time
budgets with `--dart-define=HTML_EMAIL_RENDERER_PERF_BUDGET_SCALE=2` or capture JSON lines with
`--dart-define=HTML_EMAIL_RENDERER_PERF_REPORT=build/perf.jsonl`. Enable leak tracking with
`--dart-define=HTML_EMAIL_RENDERER_LEAK_TRACKING=true`.

See [profiling the scrolling reader](perf/README.md) for a local comparison
of opening, scrolling, searching and decoded image memory on long messages.

The [offline corpus runner](../packages/html_email_renderer_mime/test/corpus/README.md)
checks local EML and HTML files in the native Flutter reader. Its public
sample is separate from the synthetic fixtures used by CI and the browser.

Repeat a fuzz seed with
`flutter test --dart-define=HTML_EMAIL_RENDERER_FUZZ_SEED=51 test/fuzz/html_fuzz_test.dart`.
Use `HTML_EMAIL_RENDERER_FUZZ_SEEDS` and `HTML_EMAIL_RENDERER_FUZZ_MAX_BYTES` to configure the number and size
of cases through `--dart-define`.
