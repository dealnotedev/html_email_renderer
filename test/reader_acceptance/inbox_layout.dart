import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:html_email_renderer/html_email_renderer.dart';

/// Shared structural checks for a laid-out inbox sample, before search moves
/// the viewport. Each host provides its own text selection bounds.
void checkInboxLayout(
  Rect Function(String) bounds,
  String id,
  double width,
  HtmlEmailController controller,
) {
  void row(String left, String right, {int stackAt = 0}) {
    final a = bounds(left);
    final b = bounds(right);
    final reason = '$id at $width px, $left / $right';
    if (width <= stackAt) {
      expect(b.top, greaterThanOrEqualTo(a.bottom), reason: reason);
    } else {
      expect(a.right, lessThanOrEqualTo(b.left), reason: reason);
      expect(a.top, lessThan(b.bottom), reason: reason);
      expect(b.top, lessThan(a.bottom), reason: reason);
    }
  }

  // A forced break must move the following text down even when fallback
  // glyphs extend above or below the normal line box.
  void lineBreak(String first, String next) {
    final a = bounds(first);
    final b = bounds(next);
    expect(
      b.top,
      greaterThan(a.center.dy),
      reason: '$id at $width px, expected "$next" below "$first"',
    );
  }

  switch (id) {
    case 'gift_card':
      final label = bounds('Применить');
      final body = bounds('Номер');
      expect(label.height, closeTo(body.height, 1));
      lineBreak('карты', '0418');
    case 'current_account':
      row('End balance', r'$2,610.71');
    case 'timesheet':
      row('Всего часов', '38');
    case 'device_notice':
      row('Device', 'Linux laptop');
    case 'renewal_options':
      row('5 users', '1 user');
      row('€15', '€6');
    case 'rail_ticket':
      row('07:10', '09:35');
      expect(bounds('07:10').height, greaterThan(18));
    case 'hotel_voucher':
      row('Arrival', 'Departure', stackAt: 440);
    case 'book_digest':
      row('В архиве', 'За кадром', stackAt: 480);
    case 'book_receipt':
      row('Итого', '1 045 ₽');
    case 'split_dispatch':
      row('Сегодня', 'В пятницу', stackAt: 520);
    case 'ceramic_market':
      row('Tea cup', 'Bud vase', stackAt: 500);
      row('Bud vase', 'Oil jug', stackAt: 500);
    case 'weekly_tasks':
      row('Due soon', 'Done', stackAt: 480);
    case 'calendar_invite':
      row('Принять', 'Возможно', stackAt: 440);
      row('Возможно', 'Отклонить', stackAt: 440);
    case 'club_poll':
      row('В субботу', 'В воскресенье', stackAt: 500);
    case 'grocery_swap':
      row('Согласен', 'Убрать', stackAt: 400);
    case 'studio_invoice':
      expect(controller.layoutPlainText.contains('Hours'), width > 420);
      row('Editing', r'$260');
      row('Total', r'$420');
      expect(bounds(r'$260').right, closeTo(bounds(r'$420').right, .5));
    case 'maintenance_notice':
      lineBreak('часов', 'Пройдите');
      expect(
        controller.layoutPlainText,
        isNot(contains('Только для предпросмотра')),
      );
    case 'server_maintenance':
      row('UTC', '06:00');
      row('09:00', '09:30');
    case 'race_results':
      row('26:04', '5:13');
      row('25:36', '5:07');
  }
}
