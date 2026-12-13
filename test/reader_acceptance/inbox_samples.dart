import 'dart:convert';
import 'dart:io';

import '../support/fixtures.dart';
import '../support/test_fonts.dart';

const inboxSizes = [(320, 1), (320, 2), (390, 1), (680, 1)];

// Flutter's test engine substitutes block glyphs for platform font names.
// Keep text and code readable even when the sender requests Arial or serif.
const inboxFonts =
    '* {font-family: $htmlTestSans !important}'
    'pre, code, kbd, samp {font-family: $htmlTestMono !important}';

/// Each reviewed sample carries its own visible checkpoints and main link.
typedef InboxSample = ({
  String path,
  String title,
  List<String> markers,
  String action,
});

Iterable<InboxSample> inboxSamples() sync* {
  final root = Directory('test/fixtures/inbox');
  final prefix = Directory('test/fixtures').uri.path;
  final paths =
      root
          .listSync(recursive: true)
          .whereType<File>()
          .map((file) => file.uri.path)
          .where((path) => path.endsWith('.html'))
          .map(
            (path) =>
                path.substring(prefix.length, path.length - '.html'.length),
          )
          .toList()
        ..sort();
  if (paths.isEmpty) throw StateError('Missing inbox examples');
  final ids = <String>{};
  for (final path in paths) {
    if (!ids.add(path.split('/').last)) {
      throw FormatException('Duplicate sample name in $path');
    }
    final header = readFixture('$path.html').split('\n').first;
    if (!header.startsWith('<!-- ') || !header.endsWith(' -->')) {
      throw FormatException('Expected sample metadata in $path');
    }
    final data = jsonDecode(header.substring(5, header.length - 4)) as Map;
    yield (
      path: path,
      title: data['title'] as String,
      markers: (data['markers'] as List).cast<String>(),
      action: data['action'] as String,
    );
  }
}
