import 'package:shared_preferences/shared_preferences.dart';

import '../domain/timesheet_email_settings.dart';

const _hrEmailKey = 'oktaponto.timesheet.hr_email';
const _microsoftClientIdKey = 'oktaponto.timesheet.microsoft_client_id';

final class PrefsTimesheetEmailSettingsStore
    implements TimesheetEmailSettingsStore {
  const PrefsTimesheetEmailSettingsStore();

  @override
  Future<TimesheetEmailSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return TimesheetEmailSettings(
      hrEmail: prefs.getString(_hrEmailKey) ?? defaultHrEmail,
      microsoftClientId: prefs.getString(_microsoftClientIdKey) ?? '',
    );
  }

  @override
  Future<void> save(TimesheetEmailSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_hrEmailKey, settings.hrEmail.trim());
    await prefs.setString(
      _microsoftClientIdKey,
      settings.microsoftClientId.trim(),
    );
  }

  @override
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_hrEmailKey);
    await prefs.remove(_microsoftClientIdKey);
  }
}
