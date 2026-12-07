import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(const EmailRendererExample());

class EmailRendererExample extends StatelessWidget {
  const EmailRendererExample({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        brightness: Brightness.dark,
      ),
      home: const _WorkshopEmail(),
    );
  }
}

class _WorkshopEmail extends StatelessWidget {
  const _WorkshopEmail();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Workshop reminder')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: HtmlEmailScrollView(
            html: _message,
            config: HtmlRenderConfig(
              brightness: Theme.of(context).brightness,
              fallbackHorizontalPadding: 16,
              overflow: HtmlOverflowStrategy.fitToWidth,
              links: HtmlLinkCallbacks(
                onActivate: (link) {
                  if (link.hasFragmentTarget) return false;

                  final uri = link.uri;
                  if (uri == null) return false;

                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(SnackBar(content: Text('Link: $uri')));
                  return true;
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _message = '''
<!doctype html>
<html lang="en">
  <head>
    <style>
      body { font: 16px sans-serif; }
      table { width: 100%; border-collapse: collapse; }
      th, td { text-align: left; padding: 8px; border: 1px solid #8a93a8; }
    </style>
  </head>
  <body>
    <h1>Bring a small project</h1>
    <p>We'll compare notes and work through a few examples together.</p>
    <p><a href="#schedule">See the schedule</a></p>
    <h2 id="schedule">Schedule</h2>
    <table>
      <thead><tr><th>Time</th><th>Session</th></tr></thead>
      <tbody>
        <tr><td>10:00</td><td>Welcome and setup</td></tr>
        <tr><td>10:30</td><td>Project workshop</td></tr>
      </tbody>
    </table>
    <p><a href="https://example.com/workshop">Workshop details</a></p>
  </body>
</html>
''';
