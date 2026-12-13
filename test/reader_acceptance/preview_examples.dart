import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Brightness, Size;

import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter/widgets.dart' show RawImage;
import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

import '../support/fixtures.dart';
import '../support/hosts.dart';
import '../support/test_fonts.dart';
import '../support/test_images.dart';
import 'inbox_samples.dart';
import 'preview.dart';
import 'preview_titles.dart';

// Optional local faces for scripts outside the bundled Roboto test fonts.
// Only the rendered message is exported. No font files leave the machine.
const _fontDir = String.fromEnvironment('HTML_EMAIL_RENDERER_PREVIEW_FONT_DIR');
const _faces = {
  'PreviewArabicHebrew': ['arial.ttf', 'arialbd.ttf'],
  'PreviewJapanese': ['YuGothM.ttc', 'YuGothB.ttc'],
  'PreviewEmoji': ['seguiemj.ttf'],
};

Future<void> _loadFallbacks() async {
  for (final face in _faces.entries) {
    final loader = FontLoader(face.key);
    for (final name in face.value) {
      final file = File('$_fontDir/$name');
      loader.addFont(file.readAsBytes().then(ByteData.sublistView));
    }
    await loader.load();
  }
}

// Explicitly run flutter test test/reader_acceptance/preview_examples.dart
// to export previews. Regular acceptance runs never load host fonts.
void main() {
  if (_fontDir.isNotEmpty) setUpAll(_loadFallbacks);
  final titles = {
    for (final sample in inboxSamples()) sample.path: sample.title,
    ...exampleTitles,
  };
  final captures = <String, List<File>>{};
  tearDownAll(() {
    if (captures.length != titles.length * inboxSizes.length) return;
    final data = [
      for (final entry in titles.entries)
        {
          'path': entry.key,
          'title': entry.value,
          'shots': [
            for (final (width, scale) in inboxSizes)
              {
                'width': width,
                'scale': scale,
                'tiles': [
                  for (final file
                      in captures['inbox-${entry.key.split('/').last}-$width-${scale}x']!)
                    base64Encode(file.readAsBytesSync()),
                ],
              },
          ],
        },
    ];
    final template = File(
      'test/reader_acceptance/gallery.html',
    ).readAsStringSync();
    File('build/reader-gallery.html').writeAsStringSync(
      template.replaceFirst(
        '/*CAPTURES*/',
        jsonEncode(data).replaceAll('<', r'\u003c'),
      ),
    );
  });
  for (final path in titles.keys) {
    final id = path.split('/').last;
    final html = readFixture('$path.html');
    final dark = path.startsWith('synthetic/dark_');
    final config = HtmlRenderConfig(
      defaultFontFamily: htmlTestSans,
      userStyleSheet: _fontDir.isEmpty
          ? inboxFonts
          : '$inboxFonts [lang=ja], [lang=ja] * {font-family: PreviewJapanese !important}',
      fontFamilyFallback: [
        htmlTestSans,
        if (_fontDir.isNotEmpty) ..._faces.keys,
      ],
      overflow: HtmlOverflowStrategy.fitToWidth,
      colorMode: dark ? HtmlEmailColorMode.auto : HtmlEmailColorMode.original,
      imageResolver: DefaultHtmlImageResolver(
        inlineAttachments: {
          if (id == 'image_invitation')
            'invitation@example.test': base64Decode(
              kEncoded4By2Png.split(',').last,
            ),
        },
      ),
    );
    for (final (width, scale) in inboxSizes) {
      final name = 'inbox-$id-$width-${scale}x';
      testWidgets(name, (tester) async {
        await tester.binding.setSurfaceSize(Size(width.toDouble(), 480));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final controller = HtmlEmailController();
        addTearDown(controller.dispose);
        await pumpHtmlEmail(
          tester,
          html,
          width: width.toDouble(),
          textScale: scale.toDouble(),
          brightness: dark ? Brightness.dark : Brightness.light,
          controller: controller,
          config: config,
        );
        if (id == 'image_invitation' || id == 'cta_emoji_cell_geometry') {
          await settle(tester);
          final images = tester.widgetList<RawImage>(find.byType(RawImage));
          expect(images, hasLength(id == 'image_invitation' ? 1 : 2));
          for (final image in images) {
            expect(image.image, isNotNull);
          }
        }
        await tester.pumpAndSettle();
        captures[name] = await writeReaderPreview(tester, controller, name);
      });
    }
  }
}
