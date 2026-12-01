/// Microsoft device authorization details shown only during the first sign-in.
final class MicrosoftDeviceCodePrompt {
  const MicrosoftDeviceCodePrompt({
    required this.userCode,
    required this.verificationUri,
    required this.deviceCode,
    required this.expiresInSeconds,
    required this.intervalSeconds,
  });

  final String userCode;
  final Uri verificationUri;
  final String deviceCode;
  final int expiresInSeconds;
  final int intervalSeconds;
}

abstract interface class TimesheetEmailSender {
  Future<bool> sendTimesheet({
    required String filePath,
    required String monthYear,
    required String recipient,
    required String microsoftClientId,
    required Future<bool> Function(MicrosoftDeviceCodePrompt prompt)
    authorizeMicrosoftAccount,
  });

  Future<bool> hasMicrosoftAccount();

  Future<void> disconnectMicrosoftAccount();
}
