# HTML Email Renderer

[![pub.dev](https://img.shields.io/pub/v/html_email_renderer.svg)](https://pub.dev/packages/html_email_renderer)
[![CI](https://github.com/dealnotedev/html_email_renderer/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/dealnotedev/html_email_renderer/actions/workflows/ci.yml)

Render decoded HTML and plain-text email bodies as Flutter widgets. Use it in
an embedded reader, a scrollable message view, or a thread with one sliver per
message. The package runs without a WebView and supports Android, iOS, Linux,
macOS, Windows, and the web.

- Renders common email HTML and CSS, including responsive tables, inline
  styles, embedded stylesheets, and dark-mode media queries.
- Supports text selection, find in message, inline attachments, and zoom.
- Blocks remote images by default. The host app decides whether to load them
  and how to handle external links.

[Try the web demo](https://dealnotedev.github.io/html_email_renderer/) ·
[API reference](https://pub.dev/documentation/html_email_renderer/latest/)

## Screenshots

| Twitch notification | Google Photos storage alert |
| --- | --- |
| ![Twitch follower notification showing the original avatar and profile button](https://raw.githubusercontent.com/dealnotedev/html_email_renderer/main/doc/screenshots/twitch-follower-original.webp) | ![Google Photos storage alert showing a usage bar and storage buttons](https://raw.githubusercontent.com/dealnotedev/html_email_renderer/main/doc/screenshots/google-photos-original.webp) |

## Installation

Requires Flutter 3.47.0 or later and Dart 3.12.2 or later within Dart 3.x.

```sh
flutter pub add html_email_renderer
```

To develop against a local checkout, add a path dependency to it.

```yaml
dependencies:
  html_email_renderer:
    path: ../html_email_renderer
```

## Usage

Place `HtmlEmailView` in a width-bounded parent such as a vertical scroll view.

```dart
import 'package:flutter/widgets.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

Widget emailBody(String decodedHtml, void Function(Uri) onExternalLink) {
  return SingleChildScrollView(
    padding: const EdgeInsets.all(16),
    child: HtmlEmailView(
      html: decodedHtml,
      config: HtmlRenderConfig(
        links: HtmlLinkCallbacks(
          onTap: (link) {
            final uri = link.uri;
            if (uri != null && uri.scheme == 'https') onExternalLink(uri);
          },
        ),
      ),
    ),
  );
}
```

For link callbacks, remote image consent, and rendering options, see the
[API guide](doc/api-guide.md).

Messages reflow to the width of the view. One that still does not fit, such as
a newsletter with a fixed desktop layout, is scaled down as a whole.
`HtmlRenderConfig.overflow` offers other strategies.

Use `HtmlEmailScrollView` for a self-scrolling reader or `SliverHtmlEmail`
inside a `CustomScrollView`. Each supports decoded plain text with a
`.plainText` constructor. For raw `.eml` messages, the optional
[MIME companion](https://github.com/dealnotedev/html_email_renderer/tree/main/packages/html_email_renderer_mime)
is available as a path dependency in the source checkout.

## Documentation and example

- [API guide](doc/api-guide.md) covers views, configuration, resource policies,
  controllers, preparation, analysis, and supported HTML and CSS.
- [Runnable Flutter example](example/README.md) renders a synthetic email and
  demonstrates in-message anchors and host-owned link handling.

## Development

Run the renderer checks from the repository root:

```sh
flutter pub get --no-example
dart format --output=none --set-exit-if-changed lib test example/lib packages/html_email_renderer_mime
flutter analyze --no-pub --fatal-infos
flutter test --no-pub --exclude-tags 'perf || golden || web'
flutter test --no-pub --platform chrome test/web
dart doc
flutter pub publish --dry-run
```

Run `flutter pub get` and `flutter test` in `packages/html_email_renderer_mime`
to check the companion. The renderer suite uses synthetic messages. See
[renderer tests](test/README.md) for visual, performance, and fuzz checks.

## License

[MIT](LICENSE)
