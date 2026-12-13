// Run from the repository root. Platform scaffolding stays in ignored build/.
import 'dart:io';

import '../../test/reader_acceptance/extended_samples.dart';
import 'inbox_paths.dart';

Future<void> main() async {
  const target = 'build/reader_parity';
  const source = 'packages/reader_parity';
  const fixtures = 'test/fixtures/reader_acceptance';
  if (!File('$source/pubspec.yaml').existsSync()) {
    throw StateError('Run from the html_email_renderer repository root.');
  }
  if (!Directory('$target/android').existsSync() ||
      !Directory('$target/ios').existsSync()) {
    final process = await Process.start(
      'flutter',
      [
        'create',
        '--no-pub',
        '--empty',
        '--platforms=android,ios',
        '--org',
        'dev.readercheck',
        '--project-name',
        'reader_parity',
        target,
      ],
      runInShell: Platform.isWindows,
      mode: ProcessStartMode.inheritStdio,
    );
    if (await process.exitCode != 0) {
      throw StateError('Unable to create the comparison app.');
    }
  }
  await Directory('$target/integration_test').create(recursive: true);
  // The Windows Pub cache and project can live on different drives.
  // Kotlin's incremental cache cannot relativize those plugin paths.
  if (Platform.isWindows) {
    final file = File('$target/android/gradle.properties');
    if (!(await file.readAsString()).contains('kotlin.incremental=')) {
      await file.writeAsString(
        '\nkotlin.incremental=false\n',
        mode: FileMode.append,
      );
    }
  }
  await Directory('$target/fixtures').create(recursive: true);
  for (final path in [
    'pubspec.yaml',
    'inbox_paths.dart',
    'integration_test/platform_reader.dart',
    'integration_test/inbox_test.dart',
    'integration_test/preview_android.dart',
    'integration_test/reader_parity_test.dart',
  ]) {
    await File('$source/$path').copy('$target/$path');
  }
  // Copy only reviewed synthetic inputs. Never bundle a mailbox or a whole
  // user-selected directory in a test app.
  for (final name in [
    'sign_in_code',
    'receipt',
    'appointment_rtl',
    'boarding_pass',
    'image_invitation',
    ...extendedSamples.keys,
  ]) {
    await File('$fixtures/$name.html').copy('$target/fixtures/$name.html');
  }
  for (final path in inboxPaths) {
    final id = path.split('/').last;
    await File(
      'test/fixtures/inbox/$path.html',
    ).copy('$target/fixtures/$id.html');
  }
  stdout.writeln('Test app ready in $target. Run flutter pub get there.');
}
