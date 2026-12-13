import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final sliver in [false, true]) {
    Widget reader(
      HtmlEmailController controller,
      Future<PreparedHtmlEmail> future, {
      WidgetBuilder? placeholder,
    }) => MaterialApp(
      home: sliver
          ? CustomScrollView(
              slivers: [
                SliverHtmlEmail.future(
                  future: future,
                  controller: controller,
                  placeholderBuilder: placeholder,
                ),
              ],
            )
          : HtmlEmailView.future(
              future: future,
              controller: controller,
              placeholderBuilder: placeholder,
            ),
    );

    testWidgets(
      'cancelled preparation releases layout requests (sliver: $sliver)',
      (tester) async {
        final controller = HtmlEmailController();
        addTearDown(controller.dispose);
        final source = Completer<PreparedHtmlEmail>();
        await tester.pumpWidget(
          reader(
            controller,
            source.future,
            placeholder: (_) => const Text('Waiting'),
          ),
        );

        Future<void> checkRequests({required bool cancel}) async {
          bool? laidOut;
          bool? navigated;
          HtmlFindResult? found;
          controller.waitForLayout().then((value) => laidOut = value);
          controller.find('text').then((value) => found = value);
          controller
              .scrollToFragment('item')
              .then((value) => navigated = value);
          if (cancel) {
            await tester.pumpAndSettle();
            expect(laidOut, isNull);
            expect(found, isNull);
            expect(navigated, isNull);
            source.completeError(const HtmlPreparationCancelledException());
          }
          await tester.pumpAndSettle();
          expect(laidOut, isFalse);
          expect(found, HtmlFindResult.none);
          expect(navigated, isFalse);
          expect(controller.isLaidOut, isFalse);
          expect(find.text('Waiting'), findsOneWidget);
        }

        await checkRequests(cancel: true);
        await checkRequests(cancel: false);

        final next = Completer<PreparedHtmlEmail>();
        await tester.pumpWidget(reader(controller, next.future));
        final layout = controller.waitForLayout();
        final result = controller.find('text');
        next.complete(prepareHtmlEmailSync('<p>New text</p>'));
        await tester.pumpAndSettle();
        expect(await layout, isTrue);
        expect((await result).matchCount, 1);
      },
    );

    testWidgets(
      'waits for layout and cancels on replacement (sliver: $sliver)',
      (tester) async {
        final controller = HtmlEmailController();
        addTearDown(controller.dispose);
        Future<void> show(Future<PreparedHtmlEmail> future) =>
            tester.pumpWidget(reader(controller, future));

        expect(await controller.waitForLayout(), isFalse);
        final old = Completer<PreparedHtmlEmail>();
        await show(old.future);
        expect(controller.isLaidOut, isFalse);
        final oldLayout = controller.waitForLayout();
        final oldFragment = controller.scrollToFragment('item');
        final active = Completer<PreparedHtmlEmail>();
        await show(active.future);
        expect(await oldLayout, isFalse);
        expect(await oldFragment, isFalse);

        final layout = controller.waitForLayout();
        old.complete(prepareHtmlEmailSync('<p>Stale message</p>'));
        active.complete(prepareHtmlEmailSync('<p>Current message</p>'));
        await tester.pumpAndSettle();
        expect(await layout, isTrue);
        expect(controller.isLaidOut, isTrue);
        expect(find.text('Current message'), findsOneWidget);
        expect(find.text('Stale message'), findsNothing);

        final pending = Completer<PreparedHtmlEmail>();
        await show(pending.future);
        final detached = controller.waitForLayout();
        final detachedFragment = controller.scrollToFragment('item');
        await tester.pumpWidget(const SizedBox());
        expect(await detached, isFalse);
        expect(await detachedFragment, isFalse);
      },
    );
  }

  testWidgets('a rejected prepared view completes pending layout operations', (
    tester,
  ) async {
    final controller = HtmlEmailController();
    addTearDown(controller.dispose);
    final source = Completer<PreparedHtmlEmail>();
    await tester.pumpWidget(
      MaterialApp(
        home: HtmlEmailView.future(
          future: source.future,
          controller: controller,
        ),
      ),
    );
    final layout = controller.waitForLayout();
    final findResult = controller.find('Missing message');
    source.completeError(
      const HtmlContentLimitException(
        HtmlContentLimit.htmlCharacters,
        observed: 4,
        allowed: 3,
      ),
    );
    await tester.pumpAndSettle();
    expect(await layout, isTrue);
    expect((await findResult).matchCount, 0);
  });
}
