import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'compare.dart' show compareRuns;

String _row(
  int id, {
  List<String> issues = const [],
  int taps = 2,
  Map<String, Object> fields = const {},
}) => jsonEncode({
  'id': id,
  'group': 'private',
  'width': 320,
  'textScale': 1,
  'outcome': 'rendered',
  'linksSampled': 2,
  'linksTapped': taps,
  'issues': issues,
  ...fields,
});

void main() {
  test('pairs by ID and reports new issues even when totals stay flat', () {
    final report = compareRuns(
      [
        _row(1, issues: ['tiny', 'shrink']),
        _row(2),
        _row(3),
      ],
      [
        _row(3, taps: 1),
        _row(2, issues: ['tiny', 'pan', 'private']),
        _row(1),
      ],
    );
    final issues = report['issues']! as Map<String, Object>;
    expect(issues['tiny'], {
      'before': 1,
      'after': 1,
      'resolved': 1,
      'added': 1,
      'addedIds': [2],
    });
    expect(report['linksTappedBefore'], 6);
    expect(report['linksTappedAfter'], 5);
    expect(report['fewerTapsIds'], [3]);
    expect(report['reviewIds'], [2, 3]);
    expect(jsonEncode(report), isNot(contains('private')));
  });

  test('rejects empty, duplicate, unmatched and inconsistent reports', () {
    final row = _row(1);
    final wide = _row(1, fields: {'width': 390});
    for (final (before, after) in <(List<String>, List<String>)>[
      ([], []),
      ([row, row], [row]),
      ([row], [row, _row(2)]),
      ([row], [_row(2)]),
      ([row], [wide]),
      ([wide, _row(2)], [wide, _row(2)]),
      ([row], [_row(1, taps: 3)]),
      for (final fields in <Map<String, Object>>[
        {'group': 'other'},
        {'textScale': 2},
        {'id': '1'},
        {
          'issues': [1],
        },
      ])
        ([row], [_row(1, fields: fields)]),
    ]) {
      expect(() => compareRuns(before, after), throwsFormatException);
    }
  });

  test('losing the render report does not count as fixing clipping', () {
    final report = compareRuns(
      [
        _row(1, issues: ['clipped']),
      ],
      [
        jsonEncode({
          'id': 1,
          'group': 'private',
          'width': 320,
          'textScale': 1,
          'outcome': 'noReport',
          'issues': ['noReport'],
        }),
      ],
    );
    final issues = report['issues']! as Map<String, Object>;
    expect(issues['clipped'], containsPair('resolved', 0));
    expect(issues['failure'], containsPair('addedIds', [1]));
    expect(report['reviewIds'], [1]);
  });
}
