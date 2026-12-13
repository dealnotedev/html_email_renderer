import 'package:flutter/foundation.dart' show SynchronousFuture, internal;
import 'package:flutter/widgets.dart';

/// Strings spoken by the message and its accessibility nodes.
///
/// Extend this class and override the strings you translate. An override on
/// the render config takes priority over an ambient Flutter delegate.
abstract class HtmlEmailLocalizations {
  /// The English strings are available to subclasses as defaults.
  const HtmlEmailLocalizations();

  /// Reveals folded quoted history.
  String get showQuotedText => 'Show quoted text';

  /// Hides expanded quoted history.
  String get hideQuotedText => 'Hide quoted text';

  /// Reveals a folded signature.
  String get showSignature => 'Show signature';

  /// Hides an expanded signature.
  String get hideSignature => 'Hide signature';

  /// Announces entry into a quotation.
  String get quote => 'Quote';

  /// Introduces a message rejected by the content limits.
  String get contentTooLarge => 'Email content is too large to render.';

  /// Describes the reason a remote image is absent.
  String get imageBlocked => 'Image blocked';

  /// Describes an image load failure.
  String get imageNotLoaded => 'Image could not be loaded';

  /// Copies the address of a web link.
  String get copyLinkAddress => 'Copy link address';

  /// Copies the recipients of an email link.
  String get copyEmailAddress => 'Copy email address';

  /// Copies the number of a telephone link.
  String get copyPhoneNumber => 'Copy phone number';

  /// Resolves the nearest message override, then the Flutter delegate, then
  /// the default English strings.
  static HtmlEmailLocalizations of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<HtmlEmailLocalizationsScope>()
          ?.strings ??
      Localizations.of<HtmlEmailLocalizations>(
        context,
        HtmlEmailLocalizations,
      ) ??
      const DefaultHtmlEmailLocalizations();
}

/// Built-in message strings. Register [delegate] with a Flutter app or set
/// `HtmlRenderConfig.localizations` for an individual reader.
class DefaultHtmlEmailLocalizations extends HtmlEmailLocalizations {
  /// Creates the default English strings.
  const DefaultHtmlEmailLocalizations();

  /// Resolves a language, using English for an unsupported locale.
  factory DefaultHtmlEmailLocalizations.forLocale(Locale locale) =>
      switch (locale.languageCode) {
        'ru' => const _Russian(),
        'uk' => const _Ukrainian(),
        'ar' => const _Arabic(),
        _ => const DefaultHtmlEmailLocalizations(),
      };

  /// Languages translated by the built-in delegate.
  static const supportedLocales = [
    Locale('en'),
    Locale('ru'),
    Locale('uk'),
    Locale('ar'),
  ];

  /// Supplies localized message strings through Flutter's localization API.
  static const LocalizationsDelegate<HtmlEmailLocalizations> delegate =
      _DefaultDelegate();
}

class _DefaultDelegate extends LocalizationsDelegate<HtmlEmailLocalizations> {
  const _DefaultDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<HtmlEmailLocalizations> load(Locale locale) =>
      SynchronousFuture(DefaultHtmlEmailLocalizations.forLocale(locale));

  @override
  bool shouldReload(_DefaultDelegate old) => false;
}

class _Russian extends DefaultHtmlEmailLocalizations {
  const _Russian();

  @override
  String get showQuotedText => 'Показать цитируемый текст';
  @override
  String get hideQuotedText => 'Скрыть цитируемый текст';
  @override
  String get showSignature => 'Показать подпись';
  @override
  String get hideSignature => 'Скрыть подпись';
  @override
  String get quote => 'Цитата';
  @override
  String get contentTooLarge => 'Письмо слишком большое для отображения.';
  @override
  String get imageBlocked => 'Изображение заблокировано';
  @override
  String get imageNotLoaded => 'Не удалось загрузить изображение';
  @override
  String get copyLinkAddress => 'Скопировать адрес ссылки';
  @override
  String get copyEmailAddress => 'Скопировать адрес электронной почты';
  @override
  String get copyPhoneNumber => 'Скопировать номер телефона';
}

class _Ukrainian extends DefaultHtmlEmailLocalizations {
  const _Ukrainian();

  @override
  String get showQuotedText => 'Показати цитований текст';
  @override
  String get hideQuotedText => 'Приховати цитований текст';
  @override
  String get showSignature => 'Показати підпис';
  @override
  String get hideSignature => 'Приховати підпис';
  @override
  String get quote => 'Цитата';
  @override
  String get contentTooLarge => 'Лист завеликий для відображення.';
  @override
  String get imageBlocked => 'Зображення заблоковано';
  @override
  String get imageNotLoaded => 'Не вдалося завантажити зображення';
  @override
  String get copyLinkAddress => 'Скопіювати адресу посилання';
  @override
  String get copyEmailAddress => 'Скопіювати адресу електронної пошти';
  @override
  String get copyPhoneNumber => 'Скопіювати номер телефону';
}

class _Arabic extends DefaultHtmlEmailLocalizations {
  const _Arabic();

  @override
  String get showQuotedText => 'إظهار النص المقتبس';
  @override
  String get hideQuotedText => 'إخفاء النص المقتبس';
  @override
  String get showSignature => 'إظهار التوقيع';
  @override
  String get hideSignature => 'إخفاء التوقيع';
  @override
  String get quote => 'اقتباس';
  @override
  String get contentTooLarge => 'حجم الرسالة كبير جدًا ولا يمكن عرضها.';
  @override
  String get imageBlocked => 'تم حظر الصورة';
  @override
  String get imageNotLoaded => 'تعذّر تحميل الصورة';
  @override
  String get copyLinkAddress => 'نسخ عنوان الرابط';
  @override
  String get copyEmailAddress => 'نسخ عنوان البريد الإلكتروني';
  @override
  String get copyPhoneNumber => 'نسخ رقم الهاتف';
}

@internal
class HtmlEmailLocalizationsScope extends InheritedWidget {
  const HtmlEmailLocalizationsScope({
    super.key,
    required this.strings,
    required super.child,
  });

  final HtmlEmailLocalizations? strings;

  @override
  bool updateShouldNotify(HtmlEmailLocalizationsScope oldWidget) =>
      oldWidget.strings != strings;
}
