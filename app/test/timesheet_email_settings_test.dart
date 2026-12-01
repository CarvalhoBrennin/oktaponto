import 'package:flutter_test/flutter_test.dart';
import 'package:oktaponto/features/timesheet/data/prefs_timesheet_email_settings_store.dart';
import 'package:oktaponto/features/timesheet/domain/timesheet_email_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'uses the requested RH address by default and persists email setup',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      const store = PrefsTimesheetEmailSettingsStore();

      expect((await store.load()).hrEmail, 'henrique.goes@okta7.com.br');

      await store.save(
        const TimesheetEmailSettings(
          hrEmail: 'rh@empresa.com',
          microsoftClientId: 'client-id',
        ),
      );
      final saved = await store.load();
      expect(saved.hrEmail, 'rh@empresa.com');
      expect(saved.microsoftClientId, 'client-id');

      await store.clear();
      final cleared = await store.load();
      expect(cleared.hrEmail, defaultHrEmail);
      expect(cleared.microsoftClientId, isEmpty);
    },
  );
}
