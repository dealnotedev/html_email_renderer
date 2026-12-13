import 'dart:async';
import 'dart:ui' show Offset, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:material_ui/material_ui.dart' show RawImage;

import '../support/fake_images.dart';
import '../support/hosts.dart';

const _action = 'https://shop.example.test/sale';

class _DelayedImages extends HtmlImageResolver {
  final gate = Completer<void>();

  @override
  HtmlImageResolution resolveRequest(HtmlImageRequest request) =>
      HtmlImageResolution.image(CountingImageProvider(request.src, gate: gate));
}

String _banner(String src) =>
    '<a href="$_action"><img src="$src" width="600" height="300" alt="Sale" '
    'style="display:block;width:100%;height:auto"></a><div>After</div>';

void main() {
  setUpAll(FakeImages.init);
  tearDownAll(FakeImages.dispose);

  late HtmlEmailController controller;
  late List<String> taps;
  setUp(() {
    controller = HtmlEmailController();
    taps = [];
    CountingImageProvider.reset();
    FlakyImageProvider.reset();
  });
  tearDown(() => controller.dispose());

  for (final scroll in [false, true]) {
    final reader = scroll ? 'HtmlEmailScrollView' : 'HtmlEmailView';

    Future<void> render(
      WidgetTester tester,
      String html, {
      double width = 320,
      double? maxImageHeight,
      HtmlImageResolver resolver = const FakeRemoteResolver(),
      HtmlBlockedImagePlaceholder mode =
          HtmlBlockedImagePlaceholder.declaredBox,
    }) async {
      final config = HtmlRenderConfig(
        overflow: HtmlOverflowStrategy.fitToWidth,
        imageResolver: resolver,
        maxImageHeight: maxImageHeight,
        blockedImagePlaceholder: mode,
        links: HtmlLinkCallbacks(onTap: (link) => taps.add(link.url)),
      );
      await tester.pumpWidget(
        htmlEmailTestHost(
          scroll
              ? HtmlEmailScrollView(
                  html: html,
                  controller: controller,
                  config: config,
                )
              : HtmlEmailView(
                  html: html,
                  controller: controller,
                  config: config,
                ),
          width: width,
          scrollable: !scroll,
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('$reader reserves the responsive banner before consent', (
      tester,
    ) async {
      await render(
        tester,
        _banner('https://img.example.test/$reader/hero.png'),
      );
      final after = textRect(tester, 'After');
      expect(CountingImageProvider.totalLoads, 0);
      expect(after.top, closeTo(160, .1));
      await tester.tapAt(const Offset(160, 130));
      await tester.pumpAndSettle();
      expect(taps, [_action]);
      expect(controller.loadRemoteImages(), isTrue);
      await tester.pumpAndSettle();
      expect(CountingImageProvider.totalLoads, 1);
      expect(tester.getSize(find.byType(RawImage)), const Size(320, 160));
      expect(textRect(tester, 'After'), after);
      await tester.tapAt(const Offset(160, 130));
      await tester.pumpAndSettle();
      expect(taps, [_action, _action]);
    });

    testWidgets('$reader keeps the banner and nearby links in place on retry', (
      tester,
    ) async {
      final src = 'https://img.example.test/flaky/$reader/hero.png';
      await render(tester, _banner(src));
      final after = textRect(tester, 'After');
      expect(FlakyImageProvider.attempts[src], 1);
      expect(after.top, closeTo(160, .1));
      await tester.tapAt(const Offset(160, 130));
      await tester.pumpAndSettle();
      expect(taps, [_action]);
      expect(controller.retryFailedImages(), 1);
      await tester.pumpAndSettle();
      expect(FlakyImageProvider.attempts[src], 2);
      expect(tester.getSize(find.byType(RawImage)), const Size(320, 160));
      expect(textRect(tester, 'After'), after);
      await tester.tapAt(const Offset(160, 130));
      await tester.pumpAndSettle();
      expect(taps, [_action, _action]);
    });

    for (final cap in ['CSS', 'host']) {
      testWidgets(
        '$reader centres a proportional logo under a $cap height cap',
        (tester) async {
          final css = cap == 'CSS' ? 'max-height:72px;' : '';
          await render(
            tester,
            '<img src="https://img.example.test/$reader/$cap.png" alt="Logo" '
            'width="600" height="300" style="display:block;margin:0 auto;'
            'width:100%;height:auto;$css"><div>After</div>',
            maxImageHeight: cap == 'host' ? 72 : null,
          );
          final after = textRect(tester, 'After');
          expect(after.top, closeTo(72, .1));
          expect(controller.loadRemoteImages(), isTrue);
          await tester.pumpAndSettle();
          final logo = tester.getRect(find.byType(RawImage));
          expect(logo.height, closeTo(72, .1));
          expect(logo.width, closeTo(144, .1));
          expect(logo.center.dx, closeTo(160, .1));
          expect(textRect(tester, 'After'), after);
        },
      );
    }

    testWidgets('$reader holds an inline logo width beside the inbox link', (
      tester,
    ) async {
      await render(
        tester,
        '<div><img src="https://img.example.test/$reader/logo.png" '
        'width="240" height="120" alt="L" style="width:auto;height:48px;vertical-align:middle">'
        '<a href="$_action">Inbox</a></div>',
      );
      final inbox = textRect(tester, 'Inbox');
      expect(inbox.left, closeTo(96, .1));
      await checkLinkFragments(tester, [inbox], taps, _action);
      expect(controller.loadRemoteImages(), isTrue);
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(RawImage)), const Size(96, 48));
      expect(textRect(tester, 'Inbox'), inbox);
      await checkLinkFragments(tester, [inbox], taps, _action);
    });

    testWidgets('$reader reserves the logo until the first image frame', (
      tester,
    ) async {
      final resolver = _DelayedImages();
      await render(
        tester,
        '<div><img src="cid:delayed-$reader" width="240" height="120" alt="L" '
        'style="width:auto;height:48px;vertical-align:middle">'
        '<a href="$_action">Inbox</a></div>',
        resolver: resolver,
      );
      final before = textRect(tester, 'Inbox');
      resolver.gate.complete();
      await tester.pumpAndSettle();
      final logo = tester.getRect(find.byType(RawImage));
      expect(logo.size, const Size(96, 48));
      expect(before.left, closeTo(logo.right, .1));
      expect(textRect(tester, 'Inbox'), before);
      await checkLinkFragments(tester, [before], taps, _action);
    });

    testWidgets('$reader keeps the inline logo width if decoding fails', (
      tester,
    ) async {
      final src = 'https://img.example.test/flaky/$reader/logo.png';
      await render(
        tester,
        '<div><img src="$src" width="240" height="120" alt="L" '
        'style="width:auto;height:48px;vertical-align:middle">'
        '<a href="$_action">Inbox</a></div>',
      );
      expect(FlakyImageProvider.attempts[src], 1);
      final before = textRect(tester, 'Inbox');
      expect(before.left, closeTo(96, .1));
      await checkLinkFragments(tester, [before], taps, _action);
      expect(controller.retryFailedImages(), 1);
      await tester.pumpAndSettle();
      expect(textRect(tester, 'Inbox'), before);
      await checkLinkFragments(tester, [before], taps, _action);
    });

    testWidgets('$reader keeps the banner frame outside the photo ratio', (
      tester,
    ) async {
      await render(
        tester,
        '<img src="https://img.example.test/$reader/frame.png" width="600" height="300" '
        'alt="Sale" style="display:block;width:100%;height:auto;box-sizing:border-box;'
        'padding:6px;border:2px solid #123"><div>After</div>',
      );
      final before = textRect(tester, 'After');
      expect(controller.loadRemoteImages(), isTrue);
      await tester.pumpAndSettle();
      final photo = tester.getRect(find.byType(RawImage));
      expect(photo.topLeft, const Offset(8, 8));
      expect(photo.size, const Size(304, 152));
      expect(textRect(tester, 'After').top, closeTo(photo.bottom + 8, .1));
      expect(before, textRect(tester, 'After'));
    });

    testWidgets('$reader applies the host height cap to the framed logo', (
      tester,
    ) async {
      await render(
        tester,
        '<img src="https://img.example.test/$reader/capped.png" alt="Logo" '
        'width="600" height="300" style="display:block;width:100%;height:auto;'
        'padding:6px;border:2px solid #123;margin:auto"><div>After</div>',
        maxImageHeight: 88,
      );
      final before = textRect(tester, 'After');
      expect(before.top, closeTo(88, .1));
      expect(controller.loadRemoteImages(), isTrue);
      await tester.pumpAndSettle();
      final logo = tester.getRect(find.byType(RawImage));
      expect(logo.size, const Size(144, 72));
      expect(logo.center.dx, closeTo(160, .1));
      expect(textRect(tester, 'After'), before);
    });

    testWidgets('$reader keeps the linked area of a missing CID banner', (
      tester,
    ) async {
      await render(
        tester,
        _banner('cid:missing@example.test'),
        resolver: const DefaultHtmlImageResolver(),
        width: 390,
      );
      expect(textRect(tester, 'After').top, closeTo(195, .1));
      await tester.tapAt(const Offset(180, 150));
      await tester.pumpAndSettle();
      expect(taps, [_action]);
      expect(controller.retryFailedImages(), 0);
    });

    for (final mode in [
      HtmlBlockedImagePlaceholder.compact,
      HtmlBlockedImagePlaceholder.hidden,
    ]) {
      testWidgets('$reader respects the ${mode.name} policy until consent', (
        tester,
      ) async {
        await render(
          tester,
          _banner('https://img.example.test/$reader/${mode.name}.png'),
          mode: mode,
        );
        final after = textRect(tester, 'After');
        expect(CountingImageProvider.totalLoads, 0);
        expect(
          after.top,
          mode == HtmlBlockedImagePlaceholder.hidden
              ? 0
              : inExclusiveRange(0, 50),
        );
        expect(controller.loadRemoteImages(), isTrue);
        await tester.pumpAndSettle();
        expect(CountingImageProvider.totalLoads, 1);
        expect(textRect(tester, 'After').top, closeTo(160, .1));
      });
    }

    testWidgets(
      '$reader uses the decoded aspect when the declared one is wrong',
      (tester) async {
        final resolver = _DelayedImages();
        await render(
          tester,
          '<img src="cid:ratio-$reader" width="600" height="200" '
          'style="width:100%;height:auto;display:block"><div>After</div>',
          resolver: resolver,
          width: 390,
        );
        final provisional = textRect(tester, 'After');
        resolver.gate.complete();
        await tester.pumpAndSettle();
        expect(provisional.top, closeTo(130, .1));
        expect(tester.getSize(find.byType(RawImage)), const Size(390, 195));
        expect(textRect(tester, 'After').top, closeTo(195, .1));
      },
    );
  }
}
