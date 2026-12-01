import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:oktaponto/features/timesheet/data/microsoft_graph_timesheet_email_sender.dart';
import 'package:oktaponto/features/timesheet/domain/timesheet_email_sender.dart';

final class _MemoryRefreshTokens implements MicrosoftRefreshTokenStore {
  _MemoryRefreshTokens([this.value]);

  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String token) async => value = token;

  @override
  Future<void> clear() async => value = null;
}

void main() {
  test('signs in once and sends the XLSX through Graph', () async {
    final directory = await Directory.systemTemp.createTemp('graph_email_');
    addTearDown(() => directory.delete(recursive: true));
    final attachment = File(
      '${directory.path}${Platform.pathSeparator}timesheet.xlsx',
    );
    final attachmentBytes = <int>[0x50, 0x4b, 0x03, 0x04, 1, 2, 3];
    await attachment.writeAsBytes(attachmentBytes);
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/devicecode')) {
        return http.Response(
          jsonEncode({
            'device_code': 'device-code',
            'user_code': 'ABCD-EFGH',
            'verification_uri': 'https://microsoft.com/devicelogin',
            'expires_in': 600,
            'interval': 1,
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/token')) {
        return http.Response(
          jsonEncode({
            'access_token': 'access-token',
            'refresh_token': 'next-refresh',
          }),
          200,
        );
      }
      if (request.url.path == '/v1.0/me/sendMail') {
        return http.Response('', 202);
      }
      return http.Response('not found', 404);
    });
    final tokens = _MemoryRefreshTokens();
    final sender = MicrosoftGraphTimesheetEmailSender(
      tokens: tokens,
      client: client,
      delay: (_) async {},
    );
    var authorizationRequested = false;

    final sent = await sender.sendTimesheet(
      filePath: attachment.path,
      monthYear: 'SETEMBRO 2026',
      recipient: 'henrique.goes@okta7.com.br',
      microsoftClientId: 'client-id',
      authorizeMicrosoftAccount: (prompt) async {
        authorizationRequested = true;
        expect(prompt.userCode, 'ABCD-EFGH');
        expect(prompt.verificationUri.host, 'microsoft.com');
        return true;
      },
    );

    expect(sent, isTrue);
    expect(authorizationRequested, isTrue);
    expect(tokens.value, 'next-refresh');
    expect(requests.map((request) => request.url.path), [
      '/organizations/oauth2/v2.0/devicecode',
      '/organizations/oauth2/v2.0/token',
      '/v1.0/me/sendMail',
    ]);
    final payload = jsonDecode(requests.last.body) as Map<String, dynamic>;
    final message = payload['message'] as Map<String, dynamic>;
    expect(message['subject'], 'Folha de ponto - SETEMBRO 2026');
    expect(
      (message['toRecipients'] as List<dynamic>)
          .single['emailAddress']['address'],
      'henrique.goes@okta7.com.br',
    );
    final fileAttachment = (message['attachments'] as List<dynamic>).single;
    expect(fileAttachment['name'], 'timesheet.xlsx');
    expect(fileAttachment['contentBytes'], base64Encode(attachmentBytes));
  });

  test('refreshes a stored token without opening sign-in', () async {
    final directory = await Directory.systemTemp.createTemp('graph_email_');
    addTearDown(() => directory.delete(recursive: true));
    final attachment = File(
      '${directory.path}${Platform.pathSeparator}timesheet.xlsx',
    );
    await attachment.writeAsBytes(const [0x50, 0x4b]);
    var authorizationRequested = false;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/token')) {
        return http.Response(
          jsonEncode({'access_token': 'refreshed-access'}),
          200,
        );
      }
      if (request.url.path == '/v1.0/me/sendMail') {
        expect(
          request.headers[HttpHeaders.authorizationHeader],
          'Bearer refreshed-access',
        );
        return http.Response('', 202);
      }
      return http.Response('not found', 404);
    });
    final tokens = _MemoryRefreshTokens('saved-refresh');
    final sender = MicrosoftGraphTimesheetEmailSender(
      tokens: tokens,
      client: client,
    );

    final sent = await sender.sendTimesheet(
      filePath: attachment.path,
      monthYear: 'MAIO 2026',
      recipient: 'henrique.goes@okta7.com.br',
      microsoftClientId: 'client-id',
      authorizeMicrosoftAccount: (_) async {
        authorizationRequested = true;
        return true;
      },
    );

    expect(sent, isTrue);
    expect(authorizationRequested, isFalse);
  });

  test('does not send when the user cancels first sign-in', () async {
    final directory = await Directory.systemTemp.createTemp('graph_email_');
    addTearDown(() => directory.delete(recursive: true));
    final attachment = File(
      '${directory.path}${Platform.pathSeparator}timesheet.xlsx',
    );
    await attachment.writeAsBytes(const [0x50, 0x4b]);
    var graphWasCalled = false;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/devicecode')) {
        return http.Response(
          jsonEncode({
            'device_code': 'device-code',
            'user_code': 'ABCD-EFGH',
            'verification_uri': 'https://microsoft.com/devicelogin',
            'expires_in': 600,
            'interval': 1,
          }),
          200,
        );
      }
      graphWasCalled = true;
      return http.Response('', 202);
    });
    final sender = MicrosoftGraphTimesheetEmailSender(
      tokens: _MemoryRefreshTokens(),
      client: client,
    );

    final sent = await sender.sendTimesheet(
      filePath: attachment.path,
      monthYear: 'MAIO 2026',
      recipient: 'henrique.goes@okta7.com.br',
      microsoftClientId: 'client-id',
      authorizeMicrosoftAccount: (_) async => false,
    );

    expect(sent, isFalse);
    expect(graphWasCalled, isFalse);
  });
}
