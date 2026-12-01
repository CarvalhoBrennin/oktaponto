/// Lembretes automáticos de fechamento do timesheet.
///
/// A última sexta de cada mês cai em datas diferentes, então uma recorrência
/// semanal ou mensal fixa não serve. Cada disparo é agendado como ocorrência
/// pontual e a janela é reconstruída quando o app abre ou volta do background.
library;

/// Horário do aviso em cada dia.
const monthCloseReminderMinute = 9 * 60;

/// Quantos meses à frente ficam agendados de uma vez.
///
/// O app reconcilia ao abrir e ao voltar do background, mas o usuário pode
/// passar algum tempo sem abrir; três meses garantem cobertura sem criar dezenas
/// de alarmes.
const monthCloseReminderHorizonMonths = 3;

/// Faixa própria, entre os avisos da jornada e os dinâmicos (de fim de intervalo).
const monthCloseNotificationBase = 850000;

final class MonthCloseReminderOccurrence {
  const MonthCloseReminderOccurrence({required this.slot, required this.at});

  /// 0 = quinta-feira, 1 = sexta-feira.
  final int slot;
  final DateTime at;

  String get message => switch (slot) {
    0 => 'Amanhã é a última sexta do mês. Revise seu timesheet.',
    _ => 'Hoje é a última sexta do mês. Gere seu timesheet.',
  };
}

/// Última sexta-feira do mês de [date].
DateTime lastFridayOfMonth(DateTime date) {
  final lastDay = DateTime(date.year, date.month + 1, 0);
  final daysBack = (lastDay.weekday - DateTime.friday + 7) % 7;
  return DateTime(date.year, date.month, lastDay.day - daysBack);
}

/// Ocorrências futuras dos dois avisos (quinta e sexta, às 9h).
///
/// A ordem é cronológica e os horários que já passaram ficam de fora para que
/// o plugin não dispare um lembrete atrasado ao reagendar.
List<MonthCloseReminderOccurrence> upcomingMonthCloseReminders({
  required DateTime now,
  int months = monthCloseReminderHorizonMonths,
}) {
  final occurrences = <MonthCloseReminderOccurrence>[];
  for (var offset = 0; offset < months; offset++) {
    final month = DateTime(now.year, now.month + offset);
    final friday = lastFridayOfMonth(month);
    final thursday = friday.subtract(const Duration(days: 1));
    final week = <(int, DateTime)>[(0, thursday), (1, friday)];
    for (final (slot, date) in week) {
      final at = DateTime(
        date.year,
        date.month,
        date.day,
        monthCloseReminderMinute ~/ 60,
        monthCloseReminderMinute % 60,
      );
      if (!at.isAfter(now)) continue;
      occurrences.add(MonthCloseReminderOccurrence(slot: slot, at: at));
    }
  }
  return List.unmodifiable(occurrences);
}

/// Identificador estável de uma ocorrência entre reagendamentos.
int monthCloseNotificationId(MonthCloseReminderOccurrence occurrence) {
  final monthsSinceBase =
      (occurrence.at.year - 2026) * 12 + (occurrence.at.month - 1);
  return monthCloseNotificationBase + monthsSinceBase * 2 + occurrence.slot;
}
