// Local, opt-in entry point. Default test discovery must never read mail.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';

import 'audit.dart';
import 'input.dart';

const _width = int.fromEnvironment('CORPUS_WIDTH', defaultValue: 320);
const _scale = int.fromEnvironment('CORPUS_SCALE', defaultValue: 1);
const _selection = String.fromEnvironment('CORPUS_IDS');
const _root = '../../build/reader-corpus';

Future<void> _loadFonts() async {
  final font = FontLoader(corpusFont);
  for (final face in ['regular', 'bold', 'italic', 'bolditalic']) {
    font.addFont(
      File(
        '../../test/fonts/roboto-$face.ttf',
      ).readAsBytes().then(ByteData.sublistView),
    );
  }
  await font.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final folder = Directory('$_root/input');
  if (!folder.existsSync()) {
    throw StateError(
      'Create build/reader-corpus/input at the repository root first.',
    );
  }
  final files = corpusFiles(folder);
  final ids = _selection.isEmpty
      ? <int>{}
      : _selection.split(',').map(int.parse).toSet();
  if (files.isEmpty ||
      ids.any((id) => id < 1 || id > files.length) ||
      _width < 200 ||
      _width > 2048 ||
      ![1, 2].contains(_scale)) {
    throw StateError('Check corpus inputs, numeric IDs, width and text scale.');
  }
  const suffix = _selection == '' ? '' : '-selected';
  final path = '$_root/results-$_width-${_scale}x$suffix';
  final rows = File('$path.jsonl');
  final summary = File('$path.json');
  setUpAll(_loadFonts);
  testWidgets('offline mail corpus', (tester) async {
    final counts = <String, int>{};
    final groups = <String, int>{};
    var total = 0;
    var flagged = 0;
    var failures = 0;
    var sampled = 0;
    var successes = 0;
    summary.writeAsStringSync('{"complete":false}');
    final output = rows.openSync(mode: FileMode.write);
    try {
      for (final source in files) {
        if (ids.isNotEmpty && !ids.contains(source.id)) continue;
        final result = await _measure(tester, source);
        final issues = result['issues']! as List<String>;
        total++;
        if (issues.isNotEmpty) flagged++;
        if (result['outcome'] != 'rendered' ||
            issues.contains('frameworkError')) {
          failures++;
        }
        groups.update(source.group, (n) => n + 1, ifAbsent: () => 1);
        sampled += result['linksSampled'] as int? ?? 0;
        successes += result['linksTapped'] as int? ?? 0;
        for (final issue in issues) {
          counts.update(issue, (n) => n + 1, ifAbsent: () => 1);
        }
        output.writeStringSync(
          '${jsonEncode({'id': source.id, 'group': source.group, ...result})}\n',
        );
        if (total % 50 == 0) debugPrint('Measured $total messages');
      }
    } finally {
      output.closeSync();
    }
    final totals = {
      'complete': true,
      'width': _width,
      'textScale': _scale,
      'messages': total,
      'groups': groups,
      'failures': failures,
      'flagged': flagged,
      'linksSampled': sampled,
      'linksTapped': successes,
      'issues': counts,
    };
    summary.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(totals)}\n',
    );
    debugPrint(jsonEncode(totals));
    expect(
      failures,
      0,
      reason: 'Review failed inputs and framework errors in the local report.',
    );
  }, timeout: const Timeout(Duration(minutes: 45)));
}

// Flutter diagnostics can contain the source URL or whole paragraphs. Keep
// counts instead and still fail the run after recording all remaining cases.
Future<Map<String, Object>> _measure(
  WidgetTester tester,
  CorpusFile source,
) async {
  final original = FlutterError.onError;
  final log = debugPrint;
  var errors = 0;
  FlutterError.onError = (_) => errors++;
  debugPrint = (String? _, {int? wrapWidth}) {};
  Map<String, Object> result;
  try {
    final email = source.read();
    result = await auditMessage(
      tester,
      email,
      width: _width,
      textScale: _scale,
    );
  } on MimeEmailLimitException {
    result = {
      'outcome': 'tooLarge',
      'issues': ['tooLarge'],
    };
  } on FileSystemException {
    result = {
      'outcome': 'readError',
      'issues': ['readError'],
    };
  } catch (_) {
    result = {
      'outcome': 'exception',
      'issues': ['exception'],
    };
  } finally {
    FlutterError.onError = original;
    debugPrint = log;
  }
  if (errors > 0) {
    result['frameworkErrors'] = errors;
    (result['issues']! as List<String>).add('frameworkError');
  }
  return result;
}
