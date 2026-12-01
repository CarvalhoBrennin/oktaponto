import 'package:flutter_test/flutter_test.dart';
import 'package:oktaponto/features/reminders/domain/month_close_reminders.dart';

void main() {
  test('encontra a última sexta mesmo quando o mês termina em outro dia', () {
    expect(lastFridayOfMonth(DateTime(2026, 9)), DateTime(2026, 9, 25));
    expect(lastFridayOfMonth(DateTime(2026, 2)), DateTime(2026, 2, 27));
    expect(lastFridayOfMonth(DateTime(2026, 12)), DateTime(2026, 12, 25));
  });

  test('agenda um aviso na quinta e outro na última sexta, às 9h', () {
    final occurrences = upcomingMonthCloseReminders(
      now: DateTime(2026, 9, 20),
      months: 1,
    );

    expect(occurrences.map((item) => item.at), [
      DateTime(2026, 9, 24, 9),
      DateTime(2026, 9, 25, 9),
    ]);
    expect(occurrences.map((item) => item.slot), [0, 1]);
    expect(occurrences.every((item) => item.message.trim().isNotEmpty), isTrue);
  });

  test('não reagenda horários que já passaram e cobre os próximos meses', () {
    final occurrences = upcomingMonthCloseReminders(
      now: DateTime(2026, 9, 25, 18),
      months: 3,
    );

    expect(
      occurrences.any((item) => item.at.month == 9),
      isFalse,
      reason: 'os dois avisos de setembro já venceram',
    );
    expect(occurrences.map((item) => item.at).toSet(), {
      DateTime(2026, 10, 29, 9),
      DateTime(2026, 10, 30, 9),
      DateTime(2026, 11, 26, 9),
      DateTime(2026, 11, 27, 9),
    });
  });

  test('os identificadores são estáveis e não colidem com outras faixas', () {
    final first = upcomingMonthCloseReminders(
      now: DateTime(2026, 9, 20),
      months: 3,
    );
    final second = upcomingMonthCloseReminders(
      now: DateTime(2026, 9, 20),
      months: 3,
    );

    expect(
      first.map(monthCloseNotificationId).toList(),
      second.map(monthCloseNotificationId).toList(),
    );
    final ids = first.map(monthCloseNotificationId).toList();
    expect(ids.toSet().length, ids.length);
    expect(ids.every((id) => id >= 850000 && id < 900000), isTrue);
  });
}
