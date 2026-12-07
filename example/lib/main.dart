import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(const EmailRendererExample());

class EmailRendererExample extends StatefulWidget {
  const EmailRendererExample({super.key});

  @override
  State<EmailRendererExample> createState() => _EmailRendererExampleState();
}

class _EmailRendererExampleState extends State<EmailRendererExample> {
  _DemoEmail _email = _DemoEmail.newsletter;
  _PreviewWidth _width = _PreviewWidth.wide;
  ThemeMode _theme = ThemeMode.system;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        brightness: Brightness.dark,
      ),
      themeMode: _theme,
      home: Builder(builder: _buildReader),
    );
  }

  Widget _buildReader(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('HTML Email Renderer'),
        actions: [
          IconButton(
            tooltip: isDark ? 'Use light theme' : 'Use dark theme',
            icon: Icon(
              isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            ),
            onPressed: () => setState(() {
              _theme = isDark ? ThemeMode.light : ThemeMode.dark;
            }),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Wrap(
                spacing: 16,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  DropdownMenu<_DemoEmail>(
                    label: const Text('Message'),
                    initialSelection: _email,
                    dropdownMenuEntries: [
                      for (final email in _DemoEmail.values)
                        DropdownMenuEntry(value: email, label: email.title),
                    ],
                    onSelected: (email) {
                      if (email != null) setState(() => _email = email);
                    },
                  ),
                  SegmentedButton<_PreviewWidth>(
                    segments: const [
                      ButtonSegment(
                        value: _PreviewWidth.mobile,
                        icon: Icon(Icons.smartphone),
                        label: Text('390 px'),
                        tooltip: 'Mobile preview',
                      ),
                      ButtonSegment(
                        value: _PreviewWidth.wide,
                        icon: Icon(Icons.desktop_windows),
                        label: Text('680 px'),
                        tooltip: 'Wide preview',
                      ),
                    ],
                    selected: {_width},
                    onSelectionChanged: (value) => setState(() {
                      _width = value.single;
                    }),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: _width.pixels),
                  child: HtmlEmailScrollView(
                    key: ValueKey(_email),
                    html: _email.html,
                    config: HtmlRenderConfig(
                      brightness: brightness,
                      fallbackHorizontalPadding: 16,
                      overflow: HtmlOverflowStrategy.fitToWidth,
                      links: HtmlLinkCallbacks(
                        onActivate: (link) {
                          if (link.hasFragmentTarget) return false;

                          final uri = link.uri;
                          if (uri == null) return false;

                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              SnackBar(content: Text('Link: $uri')),
                            );
                          return true;
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _DemoEmail {
  newsletter('Field notes', _newsletter),
  workshop('Workshop reminder', _workshop);

  const _DemoEmail(this.title, this.html);

  final String title;
  final String html;
}

enum _PreviewWidth {
  mobile(390),
  wide(680);

  const _PreviewWidth(this.pixels);

  final double pixels;
}

const _newsletter = '''
<!doctype html>
<html lang="en">
  <head>
    <meta name="color-scheme" content="light dark">
    <style>
      :root {
        color-scheme: light dark;
        --text: #202941;
        --intro: #e6edff;
        --panel: #edf5f3;
        --link: #284ba6;
      }
      @media (prefers-color-scheme: dark) {
        :root {
          --text: #eef1fa;
          --intro: #26365d;
          --panel: #223d37;
          --link: #b5caff;
        }
      }
      body { margin: 0; padding: 16px; color: var(--text); font: 16px/1.5 sans-serif; }
      h1, h2 { margin: 0 0 8px; }
      h2 { font-size: 18px; }
      p { margin: 0 0 10px; }
      a { color: var(--link); }
      .intro, .columns section { padding: 16px; border-radius: 12px; }
      .intro { background: var(--intro); }
      .columns { display: flex; gap: 12px; margin-top: 12px; }
      .columns section { flex: 1; background: var(--panel); }
      @media (max-width: 480px) {
        .columns { flex-direction: column; }
      }
    </style>
  </head>
  <body>
    <div class="intro">
      <h1>Field notes</h1>
      <p>Two things to try on your next walk around the neighborhood.</p>
    </div>
    <div class="columns">
      <section>
        <h2>Take a new route</h2>
        <p>Pick a street you rarely take and make a note of something worth finding again.</p>
        <a href="https://example.com/walk">See the route</a>
      </section>
      <section>
        <h2>Pack a notebook</h2>
        <p>Sketch a landmark, write down a detail, or collect a question to look up later.</p>
        <a href="https://example.com/notebook">Get the checklist</a>
      </section>
    </div>
  </body>
</html>
''';

const _workshop = '''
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
