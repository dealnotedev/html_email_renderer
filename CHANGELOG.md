# Changelog

## Unreleased

Behavior changes:

- Make `HtmlOverflowStrategy.fitToWidth` the default. A message that does not
  fit the view is shown whole and smaller, like in a mobile mail client,
  instead of cut off at the right. Messages that fit look as before, except
  that columns can share their width differently around buttons, whose labels
  now wrap. Set `HtmlOverflowStrategy.clip` for the previous behavior.
- Place blocks as browsers do: CSS `text-align` no longer moves fixed-width
  blocks, blocks with only a `max-width` start at the edge of their container,
  and `<center>` and `align` center blocks of any width.
- Keep forwarded messages visible when quote folding is on, and keep answers
  written between or below quoted text visible and in previews. Set the new
  `messageSubject` on `HtmlQuotedTextConfig` and `HtmlAnalysisOptions` to tell
  Outlook replies and forwards apart. A custom detector whose markup does not
  tell them apart sets `HtmlSectionMatch.isAmbiguous`.
- Start another message shown in the same `HtmlEmailScrollView` at the top and
  clear the selection.
- Scale text in inline buttons, badges, superscripts, and inline-block columns
  once with the system text size. CSS lengths inside them keep their size.

Fixes:

- Scale a message under `HtmlOverflowStrategy.fitToWidth` only for what does
  not fit. Cells with a `width` around the whole message, boxes with
  `max-width: 100%` or `calc(100% - 20px)`, flex items that shrink, hidden
  preview lines, lines that end in an ellipsis, and runs of invisible
  characters no longer make it smaller, and columns that add up to more than
  their table share its width.
- Keep Chinese, Japanese, Korean, and Thai text at its size under
  `fitToWidth`. A paragraph without spaces counted as one long word and could
  halve the message.
- Wrap the label of an `inline-block` link between its words under
  `fitToWidth`, as browsers do, instead of making the message smaller.
- Make a message smaller for the words of `table-layout: fixed` tables too
  under `fitToWidth`. A button in a narrow column could break after every
  letter. A word much wider than its column still breaks.
- Show long messages that fit in parts under `fitToWidth` too, so
  `HtmlEmailScrollView` and `SliverHtmlEmail` open them about as fast as under
  `clip`.
- Show the whole first line of Word and Outlook list items (negative
  `text-indent`), which lost its last characters.
- Keep floated text and images visible when they reach below their block, and
  support `::before`/`::after` clearfix rules.
- Keep the reader's paragraph in place when a message is built again or its
  images load, and keep `initialScrollOffset`, `jumpTo`, and offsets restored
  from `PageStorage`.
- Keep content that is scrolled sideways from overwriting the scroll offset
  stored under the host's `PageStorageKey`.
- Lay a message under `HtmlOverflowStrategy.horizontalScroll` out again for the
  new width after a rotation. Its text stayed where the old width put it. A
  table with `max-width: 100%` no longer makes the message pan.
- Keep links tappable where a block with a fixed width shows past a narrower
  cell, flex item, or other box around it.
- Wrap Foundation for Emails menus and other inline-blocks in tables on narrow
  screens. The table around them could become as wide as their unwrapped
  content and cut off the message. A table whose cells are all
  `display: inline-block` is as wide as its content.
- Show aligned tables with `float: none`, such as the social icons of MJML
  templates, in their order. They floated and came out reversed.
- Keep `inline-block` links around `display: block` pictures, such as rows of
  social icons and centered logos, as wide as their picture. Each one took a
  line of its own at the left.
- Keep pictures with a percentage `width` or `max-width` above a label or other
  content in an `inline-block` box at their size. They could shrink to the
  width of the label or vanish.
- Make `inline-block` boxes around a grid with `fr` or percentage columns as
  wide as its items, and keep their `min-width` when they also have a
  `max-width`. The columns could be 0 px wide.
- Resolve `vw`, `vmin`, and `vmax` lengths again when the view changes its
  width, such as after a rotation. Fallback gutters and the choice of dark
  theme colors follow them too.
- Keep text above a floated table, picture, or box that is too wide to fit
  beside it. The text moved below the float.
- Show text with a font size of its own in a `font-size: 0` block, such as the
  names beside the icons of a social row.
- Paint `background-clip: text` headings, which disappeared, and support
  `-webkit-text-fill-color`. `HtmlStyle.textColor` gives custom handlers the
  color text is drawn in.
- Draw the background and border of an inline element that wraps line by line,
  not as one block over the text beside it.
- Fix previews and `plainTextWithoutQuotes` on the web, which kept the quoted
  history.
- Find signatures when a plain-text message is analyzed, and report its quotes
  as those of `HtmlQuoteDetector.plainText`.

Security and limits:

- Lay out nested CSS grids and clean inline SVG, `srcset`, and other hostile
  markup in linear time, so a small message can no longer freeze the reader.
- Limit the memory images need: add
  `DefaultHtmlImageResolver.maxSourceImagePixels` (64 megapixels by default)
  and show the first frame of animations above the decoded limits. A subclass
  that overrides `copyWith` has to add the parameter.
- `HtmlSanitizer.forSerialization()` removes comments and replaces
  `<noscript>` with its sanitized content, so escaped text can no longer come
  back as markup. SVG addresses written with CSS escapes are removed.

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
