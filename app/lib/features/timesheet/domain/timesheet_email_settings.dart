const defaultHrEmail = 'henrique.goes@okta7.com.br';

final class TimesheetEmailSettings {
  const TimesheetEmailSettings({
    this.hrEmail = defaultHrEmail,
    this.microsoftClientId = '',
  });

  final String hrEmail;
  final String microsoftClientId;
}

abstract interface class TimesheetEmailSettingsStore {
  Future<TimesheetEmailSettings> load();

  Future<void> save(TimesheetEmailSettings settings);

  Future<void> clear();
}
