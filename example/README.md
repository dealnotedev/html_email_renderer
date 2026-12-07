# HTML email reader example

Run the example in Chrome from the repository checkout.

```sh
cd example
flutter pub get
flutter run -d chrome
```

The app shows a synthetic email with embedded CSS and a schedule table. Select
text, follow the schedule link inside the message, or click **Workshop details**
to see the external URL in a snackbar. The example uses the default image
policy, which blocks network images.

To try it in another Flutter app, copy [lib/main.dart](lib/main.dart) and add
`html_email_renderer`, `material_ui`, and `cupertino_icons` to the app's dependencies.
