# Changelog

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
