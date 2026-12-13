# Email screenshot audit

Run `flutter test --no-pub --reporter expanded test/golden` separately.
The [CI workflow](../../.github/workflows/ci.yml) excludes the `golden` tag.
The [comparator](../support/golden.dart) allows 0.5% differing pixels by
default. For each failure named in the current log compare
`failures/<name>_masterImage.png` and `failures/<name>_testImage.png`
against the [fixture](../fixtures/synthetic/) and its
[test configuration](fixture_golden_test.dart). Older failure images can
remain in the directory after a passing run.

## Windows review, 2026-12-13

Flutter 3.47.1, Dart 3.13.1. The run following the responsive image changes
passed 11 of 55 cases. All 44 remaining failures already appeared in the
0.1.2 run (`3b44886`) with the same reported percentages and size mismatches.
The earlier log had four additional failures for `block_box_model` and
`rtl_document` at both widths. Those four references had already changed
before this audit. Matching log entries alone cannot establish identical
images. We inspected all 44 current pairs side by side and checked their
pixel differences. No pair showed a newly missing section, reordered column
or overlapping action.

Each name below denotes a golden basename. “Both” means the 375 and 680 px
versions. The groups are disjoint.

| Cases | Basenames | Finding |
| ---: | --- | --- |
| 22 | Both of `blocked_images`, `flexbox`, `floats_and_position`, `international_text`, `legacy_attributes`, `preheader_and_hr`, `responsive_columns`. Also `borders_all_styles_375`, `borders_dpr_2`, `borders_dpr_3`, `bulletproof_buttons_375`, `lists_375`, `quotes_and_replies_375`, `tables_layout_375`, `mixed_direction`. | Every changed pixel had the same colour within one row in the other image in both directions. The responsive cards still stack at 375 and sit side by side at 680. |
| 2 | `backgrounds_and_gradients_375`, `tables_layout_680` | The same check held within one level per 8-bit colour channel. The gradient sample differed only on rows 42 and 80. |
| 10 | Both and the `_dark` variants of `dark_author_theme`, `dark_light_newsletter`, `newsletter_full`, plus `forced_dark` | Text edges differ, including heading antialiasing. Panel colours, wrapping and button locations are visually stable. The full newsletter is 1209 px tall in both mobile captures and 1057 px at 680. |
| 4 | Both of `tables_collapsed_borders`, plus `privacy_everything_375` and `tables_layout_scale_13` | Text edges and cell labels differ. The table and caption remain aligned. Both collapsed table pairs have 824 changed pixels each. The dashed rule below “Eighteen” still occupies rows 54–56. |
| 2 | Both of `inline_text_decoration` | Flutter reports 100% when the canvas changes size. Heights increased from 96 to 97 and 75 to 76 px. The three and two lines respectively retained their breaks and decorations. |
| 3 | `inline_text_decoration_scale_13`, `inline_text_decoration_scale_20`, `inline_text_real_glyphs` | Same canvas sizes and line breaks. The real font case differs by 9.751% across two text bands. The highlighted text, superscript, subscript and decorations are visible in both. |
| 1 | `fit_to_width` | Both 375 × 8 captures show very small text. All seven ink rows match exactly after moving the reference down by one pixel. Only rows 0 and 7 differ, 116 pixels each. The 800 px table warrants a separate readability check even if this comparison passes. |

The row check uses zero-based coordinates. At each changed pixel, look for
the same RGBA value in the opposite image at the same x and at y, y − 1 or
y + 1, ignoring candidates outside the image. Repeat with the images
reversed. This local check helps identify narrow edge differences. It does
not test legibility or replace the comparator. The audit retained the
references and tolerance.

Most fixtures use Flutter's block test glyphs. Only `inline_text_real_glyphs`
explicitly selects the bundled sans face. The [image stub](../support/fake_images.dart)
supplies a 40 × 20 test image, so blank banner areas need a separate
loaded-image check. This review cannot identify a particular operating
system as the cause or verify device font fallback. Use the
[reader tests](../reader_acceptance/README.md) to check visible content,
large text and hit targets alongside these comparisons.

## Follow-up after the layout checks

Three reviewed references changed after the audit. The comparison above
describes the original pairs. The comparator and tolerance stayed the same.

| Reference | Reason for the change |
| --- | --- |
| `fit_to_width` | The 800 px layout table has two flexible text columns. Its row now occupies 16 px instead of 8 px at a width of 375. [Width tests](../fit_width_constraints_test.dart) check scale and separation. |
| `inline_text_decoration_scale_13`, `inline_text_decoration_scale_20` | Flutter enlarged the complete inline box a second time. Subscripts and superscripts now retain their smaller font and baseline shift. The screenshots shrink from 154 to 144 px and from 347 to 248 px in height. [Text scaling tests](../a11y_text_scale_test.dart) check both sizes and positions. |

On the same Windows setup, 14 of 55 cases passed after these changes.
The other 41 reported the same differences as before, including the two
one-pixel height changes. No additional case failed.
