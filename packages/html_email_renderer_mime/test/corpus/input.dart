import 'dart:io';

import 'package:html_email_renderer_mime/html_email_renderer_mime.dart';

// Never derive a report label from a sender, file name or arbitrary subfolder.
const _categories = {
  'subscriptions',
  'campaigns',
  'travel',
  'commerce',
  'banking',
  'receipts',
  'work',
  'personal',
  'malformed',
};

/// A local source, identified in reports by its one-based position only.
class CorpusFile {
  CorpusFile._(this.id, this.group, this._file);

  /// Position in the sorted list of supported relative paths.
  final int id;

  /// One of the known categories or 'other'.
  final String group;
  final File _file;

  /// Bound the read itself, including if the file grows after opening.
  MimeEmail read({
    int maxBytes = MimeEmailParseOptions.defaultMaxMessageBytes,
  }) {
    final input = _file.openSync();
    try {
      final length = input.lengthSync();
      if (length > maxBytes) {
        throw MimeEmailLimitException(
          MimeEmailLimit.messageBytes,
          observed: length,
          allowed: maxBytes,
        );
      }
      final bytes = input.readSync(length);
      if (bytes.length != length) throw const FileSystemException('Short read');
      return _file.path.toLowerCase().endsWith('.eml')
          ? parseMimeEmail(
              bytes,
              options: const MimeEmailParseOptions(decodeAttachments: false),
            )
          : MimeEmail.fromBodies(html: decodeMimeEmailHtml(bytes));
    } finally {
      input.closeSync();
    }
  }
}

/// Collect only ordinary EML/HTML files. Do not traverse symbolic links.
List<CorpusFile> corpusFiles(Directory root) {
  final suffix = RegExp(r'\.(eml|html?)$', caseSensitive: false);
  final files =
      root
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .where((file) => suffix.hasMatch(file.path))
          .toList()
        ..sort((a, b) => a.uri.path.compareTo(b.uri.path));
  return [
    for (final (i, file) in files.indexed)
      CorpusFile._(i + 1, _category(root, file), file),
  ];
}

String _category(Directory root, File file) {
  final folder = file.uri.path.substring(root.uri.path.length).split('/').first;
  return _categories.contains(folder) ? folder : 'other';
}
