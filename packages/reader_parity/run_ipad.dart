import 'dart:convert';
import 'dart:io';

import 'prepare.dart' as prepare;

const _usage = '''dart packages/reader_parity/run_ipad.dart [UDID]

Run the WKWebView comparison from the repository root on macOS.
Boot an iPad simulator in Xcode first. With several iPads running,
pass one full simulator UDID. The runner leaves simulators running.''';

final _udid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);

String _selectIPad(String inventory, String? requested) {
  final result = jsonDecode(inventory);
  if (result is! Map || result['devices'] is! Map) {
    throw const FormatException('Expected the device list from simctl.');
  }
  final devices = result['devices'] as Map;
  // Simulator names are user-editable. Only the device type identifies iPads.
  const iPadType = 'com.apple.CoreSimulator.SimDeviceType.iPad';
  final ids = [
    for (final runtime in devices.values.whereType<List>())
      for (final device in runtime)
        if (device case {
          'isAvailable': true,
          'state': 'Booted',
          'deviceTypeIdentifier': String type,
          'udid': String id,
        } when type.startsWith(iPadType) && _udid.hasMatch(id))
          id,
  ];
  if (ids.isEmpty) {
    throw StateError('Boot an iPad simulator in Xcode and try again.');
  }
  if (requested == null) {
    if (ids.length == 1) return ids.single;
  } else {
    for (final id in ids) {
      if (id.toUpperCase() == requested.toUpperCase()) return id;
    }
  }
  throw StateError('Pass one of the booted iPad UDIDs\n${ids.join('\n')}');
}

Future<int> _flutter(List<String> args) async {
  final process = await Process.start(
    'flutter',
    args,
    workingDirectory: 'build/reader_parity',
    mode: ProcessStartMode.inheritStdio,
  );
  return process.exitCode;
}

Future<void> main(List<String> args) async {
  if (args.length == 1 && const {'--help', '-h'}.contains(args.first)) {
    stdout.writeln(_usage);
    return;
  }
  if (args.length > 1 || args.isNotEmpty && !_udid.hasMatch(args.first)) {
    stderr.writeln(_usage);
    exitCode = 64;
    return;
  }
  if (!Platform.isMacOS) {
    stderr.writeln('WKWebView requires macOS, Xcode and an iPad simulator.');
    exitCode = 1;
    return;
  }
  try {
    const list = ['simctl', 'list', 'devices', 'booted', 'iOS', '--json'];
    final inventory = await Process.run('xcrun', list);
    if (inventory.exitCode != 0) {
      stderr.writeln('Could not list Xcode simulators. ${inventory.stderr}');
      exitCode = inventory.exitCode;
      return;
    }
    final id = _selectIPad(inventory.stdout as String, args.firstOrNull);
    stdout.writeln('Running WKWebView comparison on iPad simulator $id');
    await prepare.main();
    exitCode = await _flutter(['pub', 'get']);
    if (exitCode != 0) return;
    exitCode = await _flutter([
      'test',
      '--no-pub',
      '--reporter',
      'expanded',
      '-d',
      id,
      'integration_test/reader_parity_test.dart',
    ]);
  } catch (error) {
    stderr.writeln(error);
    exitCode = 1;
  }
}
