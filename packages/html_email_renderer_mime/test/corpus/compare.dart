// dart test/corpus/compare.dart before.jsonl after.jsonl
import 'dart:convert';
import 'dart:io';

const _issues = [
  'tiny',
  'shrink',
  'pan',
  'clipped',
  'overlaps',
  'gap',
  'linksMissing',
  'linksUnreachable',
  'linksWrongTarget',
  'blank',
  'partial',
  'limit',
  'analysis',
  'failure',
];

class _Run {
  final groups = <int, String>{};
  late final (int, int) viewport;
  final flags = {for (final issue in _issues) issue: <int>{}};
  final taps = <int, int>{};
  int sampled = 0;
  int tapped = 0;

  _Run(Iterable<String> lines) {
    for (final line in lines) {
      final Object? row = jsonDecode(line);
      if (row is! Map<String, Object?>) throw const FormatException();
      final id = row['id'];
      final group = row['group'];
      final width = row['width'];
      final scale = row['textScale'];
      final issues = row['issues'];
      final outcome = row['outcome'];
      if (id is! int ||
          id < 1 ||
          groups.containsKey(id) ||
          group is! String ||
          group.isEmpty ||
          width is! int ||
          width < 1 ||
          scale is! int ||
          scale < 1 ||
          issues is! List<Object?> ||
          outcome is! String) {
        throw const FormatException();
      }
      if (groups.isEmpty) viewport = (width, scale);
      if (viewport != (width, scale)) throw const FormatException();
      groups[id] = group;
      for (final issue in issues) {
        if (issue is! String) throw const FormatException();
        flags[issue]?.add(id);
      }
      if (outcome != 'rendered' || issues.contains('frameworkError')) {
        flags['failure']!.add(id);
      }
      final fallback = outcome == 'rendered' ? null : 0;
      final count = row['linksSampled'] ?? fallback;
      final successes = row['linksTapped'] ?? fallback;
      if (count is! int ||
          successes is! int ||
          successes < 0 ||
          successes > count) {
        throw const FormatException();
      }
      sampled += count;
      taps[id] = successes;
      tapped += successes;
    }
    if (groups.isEmpty) throw const FormatException();
  }
}

/// Compare two JSONL reports using the flags recorded by the corpus audit.
/// Only fixed keys, counts and numeric IDs may leave the comparison.
Map<String, Object> compareRuns(
  Iterable<String> before,
  Iterable<String> after,
) {
  final a = _Run(before);
  final b = _Run(after);
  if (a.viewport != b.viewport ||
      a.groups.length != b.groups.length ||
      a.groups.keys.any((id) => a.groups[id] != b.groups[id])) {
    throw const FormatException();
  }
  final fewerTaps =
      a.taps.keys.where((id) => b.taps[id]! < a.taps[id]!).toList()..sort();
  final review = fewerTaps.toSet();
  final changes = <String, Object>{};
  for (final issue in _issues) {
    final old = a.flags[issue]!;
    final current = b.flags[issue]!;
    final added = current.difference(old);
    review.addAll(added);
    changes[issue] = {
      'before': old.length,
      'after': current.length,
      // A failed render provides no evidence that an issue was fixed.
      'resolved': old
          .difference(current)
          .difference(b.flags['failure']!)
          .length,
      'added': added.length,
      'addedIds': added.toList()..sort(),
    };
  }
  return {
    'messages': a.groups.length,
    'width': a.viewport.$1,
    'textScale': a.viewport.$2,
    'issues': changes,
    'linksSampledBefore': a.sampled,
    'linksSampledAfter': b.sampled,
    'linksTappedBefore': a.tapped,
    'linksTappedAfter': b.tapped,
    'fewerTapsIds': fewerTaps,
    'reviewIds': review.toList()..sort(),
  };
}

void main(List<String> args) {
  if (args.length != 2) {
    stderr.writeln(
      'Usage: dart test/corpus/compare.dart before.jsonl after.jsonl',
    );
    exitCode = 64;
    return;
  }
  try {
    final report = compareRuns(
      File(args.first).readAsLinesSync(),
      File(args.last).readAsLinesSync(),
    );
    stdout.writeln(jsonEncode(report));
  } catch (_) {
    // Decoding and file system errors can include private data.
    stderr.writeln(
      'Cannot compare reports. Check files, IDs, groups, width and text scale.',
    );
    exitCode = 1;
  }
}
