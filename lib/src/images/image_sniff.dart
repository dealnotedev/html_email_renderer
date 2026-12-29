import 'dart:convert';
import 'dart:typed_data';

/// The image type [bytes] start with, from their magic number: PNG, JPEG,
/// GIF, WebP, BMP, ICO, SVG text, HEIC or AVIF. Null when unknown.
String? htmlSniffImageType(Uint8List bytes) {
  bool startsWith(List<int> magic, [int offset = 0]) {
    if (bytes.length < offset + magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (bytes[offset + i] != magic[i]) return false;
    }
    return true;
  }

  if (startsWith(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
    return 'image/png';
  }
  if (startsWith(const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
  if (startsWith(ascii.encode('GIF87a')) ||
      startsWith(ascii.encode('GIF89a'))) {
    return 'image/gif';
  }
  if (startsWith(ascii.encode('RIFF')) && startsWith(ascii.encode('WEBP'), 8)) {
    return 'image/webp';
  }
  if (startsWith(ascii.encode('BM'))) return 'image/bmp';
  if (startsWith(const [0x00, 0x00, 0x01, 0x00])) return 'image/x-icon';
  if (startsWith(ascii.encode('ftyp'), 4) && bytes.length >= 12) {
    final brand = ascii.decode(bytes.sublist(8, 12), allowInvalid: true);
    if (brand == 'avif' || brand == 'avis') return 'image/avif';
    if (const {
      'heic',
      'heix',
      'hevc',
      'heim',
      'heis',
      'mif1',
      'msf1',
    }.contains(brand)) {
      return 'image/heic';
    }
  }
  if (htmlLooksLikeSvg(bytes)) return 'image/svg+xml';
  return null;
}

/// Whether [bytes] are an image the platform decodes at a reduced size
/// without holding all of its pixels first: a JPEG whose one scan has all of
/// its components. A progressive one, and one with a scan per component, is
/// held whole while it decodes, like the images of every other format.
bool htmlDecodesReduced(Uint8List bytes) {
  if (htmlSniffImageType(bytes) != 'image/jpeg') return false;
  int? components;
  var i = 2;
  while (i + 4 < bytes.length && bytes[i] == 0xFF) {
    final marker = bytes[i + 1];
    if (marker == 0xFF) {
      i++; // A fill byte.
      continue;
    }
    // The start of the scan, with its number of components.
    if (marker == 0xDA) return bytes[i + 4] == components;
    // A frame header: 0xC0 and 0xC1 are sequential, 0xC4 (Huffman tables)
    // and 0xCC (arithmetic coding) are other segments.
    if (marker == 0xC0 || marker == 0xC1) {
      if (i + 9 >= bytes.length) return false;
      components = bytes[i + 9];
    } else if (marker >= 0xC2 &&
        marker <= 0xCF &&
        marker != 0xC4 &&
        marker != 0xCC) {
      return false;
    }
    final length = bytes[i + 2] << 8 | bytes[i + 3];
    if (length < 2) return false;
    i += 2 + length;
  }
  return false;
}

/// Whether [bytes] (or the declared [contentType]) are SVG markup: an
/// optional byte order mark and whitespace, then `<svg`, or an XML
/// declaration (with comments or a doctype) followed by `<svg`.
bool htmlLooksLikeSvg(Uint8List bytes, {String? contentType}) {
  if (contentType != null &&
      contentType.toLowerCase().split(';').first.trim() == 'image/svg+xml') {
    return true;
  }
  var i = 0;
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    i = 3;
  }
  while (i < bytes.length && _isSpace(bytes[i])) {
    i++;
  }
  final end = bytes.length < i + 4096 ? bytes.length : i + 4096;
  final head = latin1
      .decode(bytes.sublist(i, end), allowInvalid: true)
      .toLowerCase();
  if (_svgStart.hasMatch(head)) return true;
  if (!head.startsWith('<?xml') && !head.startsWith('<!--')) {
    return head.startsWith('<!doctype svg') && head.contains('<svg');
  }
  // Skip the prolog: the declaration, comments, a doctype and whitespace.
  var rest = head;
  while (true) {
    rest = rest.trimLeft();
    if (rest.startsWith('<?')) {
      final close = rest.indexOf('?>');
      if (close < 0) return false;
      rest = rest.substring(close + 2);
    } else if (rest.startsWith('<!--')) {
      final close = rest.indexOf('-->');
      if (close < 0) return false;
      rest = rest.substring(close + 3);
    } else if (rest.startsWith('<!doctype')) {
      final close = rest.indexOf('>');
      if (close < 0) return false;
      rest = rest.substring(close + 1);
    } else {
      return _svgStart.hasMatch(rest);
    }
  }
}

final _svgStart = RegExp(r'^<svg[\s>/]');

bool _isSpace(int byte) =>
    byte == 0x20 ||
    byte == 0x09 ||
    byte == 0x0A ||
    byte == 0x0D ||
    byte == 0x0C;

/// The usual file extension of an image media type.
String htmlImageExtension(String? mimeType) => switch (mimeType) {
  'image/png' => 'png',
  'image/jpeg' || 'image/jpg' || 'image/pjpeg' => 'jpg',
  'image/gif' => 'gif',
  'image/webp' => 'webp',
  'image/bmp' || 'image/x-ms-bmp' => 'bmp',
  'image/x-icon' || 'image/vnd.microsoft.icon' => 'ico',
  'image/svg+xml' => 'svg',
  'image/heic' || 'image/heif' => 'heic',
  'image/avif' => 'avif',
  _ => 'bin',
};
