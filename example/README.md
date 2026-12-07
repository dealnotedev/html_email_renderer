# HTML email reader example

Try the [live demo](https://dealnotedev.github.io/html_email_renderer/) or run
the example in Chrome from the repository checkout.

```sh
cd example
flutter pub get
flutter run -d chrome
```

Choose **Field notes** to see the newsletter columns reflow as the preview
width changes. Use the theme button to see the email's light and dark styles.
Choose **Workshop reminder** to try selecting text, following an in-message
anchor, or opening the link details in a snackbar. Both emails are synthetic,
and the default image policy blocks network images.

To try it in another Flutter app, copy [lib/main.dart](lib/main.dart) and add
`html_email_renderer`, `material_ui`, and `cupertino_icons` to the app's dependencies.
