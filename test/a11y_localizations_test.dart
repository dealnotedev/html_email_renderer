import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:html_email_renderer/html_email_renderer.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/semantics.dart';

class _Strings extends DefaultHtmlEmailLocalizations {
  const _Strings();

  @override
  String get contentTooLarge => 'Die Nachricht ist zu gross.';

  @override
  String get quote => 'Zitat';

  @override
  String get imageBlocked => 'Bild blockiert';
}

class _Delegate extends LocalizationsDelegate<HtmlEmailLocalizations> {
  const _Delegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<HtmlEmailLocalizations> load(Locale locale) => SynchronousFuture(
    locale.languageCode == 'de'
        ? const _Strings()
        : const DefaultHtmlEmailLocalizations(),
  );

  @override
  bool shouldReload(_Delegate old) => false;
}

class _MenuWidgetsStrings extends DefaultWidgetsLocalizations {
  const _MenuWidgetsStrings({
    required this.copyButtonLabel,
    required this.selectAllButtonLabel,
    required this.shareButtonLabel,
    required this.textDirection,
  });

  @override
  final String copyButtonLabel;

  @override
  final String selectAllButtonLabel;

  @override
  final String shareButtonLabel;

  @override
  final TextDirection textDirection;
}

const _german = _MenuWidgetsStrings(
  copyButtonLabel: 'Kopieren',
  selectAllButtonLabel: 'Alles auswählen',
  shareButtonLabel: 'Teilen',
  textDirection: TextDirection.ltr,
);

const _arabic = _MenuWidgetsStrings(
  copyButtonLabel: 'نسخ',
  selectAllButtonLabel: 'اختيار الكل',
  shareButtonLabel: 'مشاركة',
  textDirection: TextDirection.rtl,
);

class _MenuWidgetsDelegate extends LocalizationsDelegate<WidgetsLocalizations> {
  const _MenuWidgetsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'de' || locale.languageCode == 'ar';

  @override
  Future<WidgetsLocalizations> load(Locale locale) =>
      SynchronousFuture(locale.languageCode == 'ar' ? _arabic : _german);

  @override
  bool shouldReload(_MenuWidgetsDelegate old) => false;
}

void main() {
  test('per-reader translations distinguish address and phone actions', () {
    String action(Locale locale, String href) =>
        HtmlAccessibilityConfig.defaultLinkActions(
          HtmlLinkInfo.fromHref(href, text: 'Contact'),
          DefaultHtmlEmailLocalizations.forLocale(locale),
        ).single.label;

    expect(
      action(const Locale('uk', 'UA'), 'mailto:team@example.test'),
      'Скопіювати адресу електронної пошти',
    );
    expect(
      action(const Locale('ru'), 'tel:+12025550108'),
      'Скопировать номер телефона',
    );
    expect(
      action(const Locale('ar'), 'https://example.test/'),
      'نسخ عنوان الرابط',
    );
    expect(
      action(const Locale('fr'), 'https://example.test/'),
      'Copy link address',
    );
  });

  for (final scroll in [false, true]) {
    testWidgets('built-in labels follow the app locale (scroll: $scroll)', (
      tester,
    ) async {
      const html =
          '<blockquote><p>Past reply</p></blockquote>'
          '<img src="https://example.test/p.png" alt="Photo" width="200" height="80">';
      final reader = scroll
          ? const HtmlEmailScrollView(html: html)
          : const SingleChildScrollView(child: HtmlEmailView(html: html));
      for (final (locale, quote, blocked) in [
        (const Locale('ru', 'RU'), 'Цитата', 'Изображение заблокировано'),
        (const Locale('uk', 'UA'), 'Цитата', 'Зображення заблоковано'),
        (const Locale('ar', 'EG'), 'اقتباس', 'تم حظر الصورة'),
        (const Locale('fr'), 'Quote', 'Image blocked'),
      ]) {
        await tester.pumpWidget(
          WidgetsApp(
            color: const Color(0xff000000),
            builder: (context, _) => Localizations.override(
              context: context,
              locale: locale,
              delegates: const [DefaultHtmlEmailLocalizations.delegate],
              child: reader,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(nodeLabelled('Photo').getSemanticsData().hint, blocked);
        expect(nodeLabelled(quote).label, quote);
      }
    });
  }

  for (final (sliver, locale, strings) in [
    (false, const Locale('de'), _german),
    (true, const Locale('ar'), _arabic),
  ]) {
    testWidgets('selection menu uses the route locale (sliver: $sliver)', (
      tester,
    ) async {
      final clipboard = <Object?>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') clipboard.add(call.arguments);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      const html = '<p>Message</p>';
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xff000000),
          locale: const Locale('en'),
          onGenerateRoute: (settings) => PageRouteBuilder<void>(
            pageBuilder: (context, _, _) => Localizations.override(
              context: context,
              locale: locale,
              delegates: const [_MenuWidgetsDelegate()],
              child: sliver
                  ? const HtmlEmailScrollView(html: html)
                  : const SingleChildScrollView(
                      child: HtmlEmailView(html: html),
                    ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final text = find.text('Message', findRichText: true);
      await tester.longPressAt(tester.getTopLeft(text) + const Offset(8, 8));
      await tester.pumpAndSettle();

      expect(find.text(strings.selectAllButtonLabel), findsOneWidget);
      expect(find.text(strings.shareButtonLabel), findsOneWidget);
      expect(find.text('Copy'), findsNothing);
      final copy = find.text(strings.copyButtonLabel);
      expect(Directionality.of(tester.element(copy)), strings.textDirection);
      expect(
        find.ancestor(
          of: copy,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.localeForSubtree == locale,
          ),
        ),
        findsOneWidget,
      );
      await tester.tap(copy);
      expect(clipboard, [
        {'text': 'Message'},
      ]);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets(
    'the message localizes rejection notices and honors custom text',
    (tester) async {
      Widget message(HtmlRenderConfig config) => MaterialApp(
        home: Scaffold(
          body: HtmlEmailView(html: '<p>More than eight</p>', config: config),
        ),
      );
      const config = HtmlRenderConfig(
        maxHtmlCharacters: 8,
        localizations: _Strings(),
      );
      await tester.pumpWidget(message(config));
      expect(find.text('Die Nachricht ist zu gross.'), findsOneWidget);
      await tester.pumpWidget(
        message(config.copyWith(contentLimitMessage: 'Text unavailable')),
      );
      expect(find.text('Text unavailable'), findsOneWidget);
    },
  );

  testWidgets('quote and placeholder strings follow the message override', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HtmlEmailView(
              html:
                  '<blockquote><p>Past reply</p></blockquote>'
                  '<img src="https://example.test/p.png" alt="Photo" width="200" height="80">',
              config: const HtmlRenderConfig(localizations: _Strings()),
            ),
          ),
        ),
      );
      expect(nodeLabelled('Zitat').getSemanticsData().label, 'Zitat');
      expect(nodeLabelled('Photo').getSemanticsData().hint, 'Bild blockiert');
    } finally {
      handle.dispose();
    }
  });

  testWidgets(
    'an ambient locale change relabels without rebuilding the document',
    (tester) async {
      final handle = tester.ensureSemantics();
      try {
        Widget host(Locale locale) => MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Localizations.override(
                context: context,
                locale: locale,
                delegates: const [_Delegate()],
                child: const HtmlEmailView(
                  html: '<blockquote>Previous message</blockquote>',
                  config: HtmlRenderConfig(
                    selection: HtmlSelectionConfig(enabled: false),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpWidget(host(const Locale('en')));
        expect(nodeLabelled('Quote').label, 'Quote');
        final builds = HtmlEmailView.debugDocumentBuildCount;
        await tester.pumpWidget(host(const Locale('de')));
        await tester.pump();
        expect(nodeLabelled('Zitat').label, 'Zitat');
        expect(HtmlEmailView.debugDocumentBuildCount, builds);
      } finally {
        handle.dispose();
      }
    },
  );
}
